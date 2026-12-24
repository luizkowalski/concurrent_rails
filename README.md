# ConcurrentRails

![status](https://github.com/luizkowalski/concurrent_rails/actions/workflows/ruby.yml/badge.svg?branch=main)

ConcurrentRails runs [concurrent-ruby promises](https://ruby-concurrency.github.io/concurrent-ruby/master/Concurrent/Promises.html) inside the [Rails executor](https://guides.rubyonrails.org/threading_and_code_execution.html). Rails can then manage query caching, return leased worker connections and coordinate code reloading.

**If your app uses database shards, roles or write prevention, set them inside each worker.** A worker can otherwise query a different database from the caller. See [Database access](#database-access).

## Usage

ConcurrentRails 0.10.0 requires Ruby 3.3 or later and Rails 8.0 or later. See the [upgrade notes](CHANGELOG.md#upgrading-from-090) for changes since 0.9.0.

### Promises

Use `ConcurrentRails::Promises.future` to start work on concurrent-ruby's shared I/O pool. Pass inputs as arguments. Use `future_on(pool, *args)` to choose a different executor.

```ruby
promise = ConcurrentRails::Promises.future(21) { |n| n * 2 }
doubled = promise.then { |value| value * 2 }
tripled = promise.then { |value| value * 3 }

doubled.value!(1, :timeout)
tripled.value!(1, :timeout)
```

In `value!(1, :timeout)`, `1` is the number of seconds to wait and `:timeout` is the value returned if the wait expires. If the promise finishes in time, `value!` returns its value or raises its error.

`then` runs on success, `rescue` runs on rejection and `chain` receives the outcome in either case as `|fulfilled, value, reason|`. Each returns a new promise on the original executor. A raised error rejects that new promise. Use `flat` to follow one nested future without blocking a worker. A different value, including a zipped array, rejects the new promise with `TypeError`.

Rails can report a worker exception as unhandled before a later `rescue` stage recovers. Handle expected errors inside the task if recovery should happen before Rails reports them.

```ruby
profile = ConcurrentRails::Promises.future { fetch_account_id }.
          then { |id| ConcurrentRails::Promises.future { fetch_profile(id) } }.
          flat.
          rescue { |error| cached_profile(error) }
```

### Reading results

| Method | On completion | On timeout |
| --- | --- | --- |
| `value(seconds, fallback)` | Value, usually `nil` on rejection | Fallback |
| `value!(seconds, fallback)` | Value or raises the rejection | Fallback |
| `reason(seconds, fallback)` | Rejection reason or `nil` on success | Fallback |
| `result(seconds)` | `[fulfilled, value, reason]` | `nil` |
| `wait(seconds)` | `true` with a timeout, otherwise the promise | `false` |
| `wait!(seconds)` | Same as `wait`, raises on rejection | `false` |

Arguments are optional. Omitting the timeout waits indefinitely. The default fallback is `nil`. A timeout stops the wait. **Work can still run and commit changes later.** Inline work can run before the timed wait starts. Use `state`, `resolved?`, `fulfilled?` or `rejected?` for a nonblocking check.

### Combinators and factories

```ruby
a = ConcurrentRails::Promises.future { 1 }
b = ConcurrentRails::Promises.future { 2 }

all = ConcurrentRails::Promises.zip(a, b)
first = ConcurrentRails::Promises.any_resolved_future(a, b)
success = ConcurrentRails::Promises.any_fulfilled_future(a, b)
```

* `zip` waits for all inputs in input order. If one fails, the combined promise rejects. For a success of 1 followed by an error, `value` returns `[1, nil]`, `reason` returns `[nil, error]` and `value!` raises. A zip passes separate arguments to `then` and `on_fulfillment` on success, or to `rescue` and `on_rejection` on failure. Use `rescue { |*reasons| reasons.compact.first }` to find the first error.
* `any_resolved_future` accepts the first completion, including rejection. `any_fulfilled_future` waits for a success or rejects with the last failure if all fail. Both require at least one input. Other running tasks continue.
* These methods accept `executor: pool` for subsequent work. The default is `:io`. Existing inputs keep their own executors.
* `fulfilled_future(value)` and `rejected_future(error)` create settled promises. An optional second positional argument sets the executor for later stages.

### Delayed and scheduled work

```ruby
lazy = ConcurrentRails::Promises.delay { expensive_query }
lazy.touch
scheduled = ConcurrentRails::Promises.schedule(10) { refresh_cache }
```

`delay` starts when you call `touch` or read a result, including `reason`. With the I/O pool, `touch` can return while the task is pending. When you combine delayed inputs, concurrent-ruby can start several of them when you touch just one. `schedule` uses an in-process timer. Work can be lost if the process exits. Use a durable job queue when delivery matters. Both methods have explicit executor variants, `delay_on` and `schedule_on`.

### Callbacks

Observers return the original promise. `on_fulfillment` receives the value, `on_rejection` receives the reason and `on_resolution` receives the full outcome. They use the promise's executor. The bang variants run inline during resolution, or on the registering thread if the promise has already settled.

**Waiting for a promise does not wait for its observers.** For a required side effect, wait on the returned stage instead.

```ruby
updated = ConcurrentRails::Promises.future { find_user_id }.
          then { |id| User.find(id).update!(name: "John Doe") }
updated.value!(2, :timeout)
```

Observers report `StandardError` and `ScriptError` through `Rails.error` with source `concurrent_rails.callback`. These errors leave the original outcome intact and let other callbacks run. Other exceptions can interrupt callback dispatch and leave branches pending. Use a stage such as `then` if the caller needs the error.

## Rails execution and limits

### Database access

[Active Record routing](https://guides.rubyonrails.org/active_record_multiple_databases.html) belongs to the current execution. Capture the intended settings on the abstract class that owns the connection. Enter that scope in every task or stage that needs it. Pass IDs and load records there.

```ruby
routing = {
  role: ApplicationRecord.current_role,
  shard: ApplicationRecord.current_shard,
  prevent_writes: ApplicationRecord.current_preventing_writes
}

ConcurrentRails::Promises.future(routing, user_id) do |options, id|
  ApplicationRecord.connected_to(**options) { User.find(id).name }
end
```

[Transactions belong to connections](https://api.rubyonrails.org/classes/ActiveRecord/Transactions/ClassMethods.html). A worker can miss uncommitted writes or commit independently of a caller's rollback. Start dependent work after commit. Never pass a live connection to another thread.

The I/O pool grows independently of the [database pool](https://api.rubyonrails.org/classes/ActiveRecord/ConnectionAdapters/ConnectionPool.html). Allow capacity for callers and workers. A caller that holds the last connection while waiting can cause a checkout timeout. Use `value!` to surface that failure.

### Request state

A fresh worker execution starts with its own `Current` defaults. Inline execution inside an active Rails executor reuses the caller's state. Outside an active executor, an inline task or late bang callback starts a new execution. Cleanup can clear the caller's `Current` attributes and release a leased connection. Wrap the whole unit of work in `Rails.application.executor.wrap` in custom workers. Pass required values explicitly. Scope changes with `Current.set`, `I18n.with_locale` and `Time.use_zone`. Assigning a locale or zone directly can affect later tasks on a reused thread.

### Blocking and pool saturation

* During a reload, a request can hold the shared lock that the reloader needs while a new worker waits behind the reloader. With `config.allow_concurrency = false`, a worker can also wait for the calling request to exit. Avoid blocking in those cases. Use a finite timeout and handle it when a result is required. In [Rails 8.0](https://guides.rubyonrails.org/v8.0/threading_and_code_execution.html), `permit_concurrent_loads` allows compatible loads but still blocks unloading. [Rails 8.1](https://github.com/rails/rails/blob/8-1-stable/activesupport/lib/active_support/dependencies/interlock.rb) makes this method a no-op.
* Avoid waiting for work queued to the same busy pool. Under saturation, concurrent-ruby 1.3.8 can leave a promise pending with `:discard`. With `:abort`, direct submission can raise `Concurrent::RejectedExecutionError` and a later continuation can remain pending. With `:caller_runs`, work can run inline and see caller state. Choose a [fallback policy](https://ruby-concurrency.github.io/concurrent-ruby/master/Concurrent/ThreadPoolExecutor.html) deliberately.

## Testing

```ruby
promise = ConcurrentRails::Testing.immediate do
  ConcurrentRails::Promises.schedule(60, 21) { |n| n * 2 }
end

promise.value!

value = ConcurrentRails::Testing.fake do
  ConcurrentRails::Promises.future { 42 }
end
```

* `immediate` returns promises. It skips the timer for `schedule`, keeps `delay` lazy and uses the inline executor for default factories and combinators. Inline work runs on the thread triggering it. An external input can still settle on another thread.
* `fake` executes `future`, `delay` and `schedule` directly, returns raw values and lets errors escape. Calling `then` on a raw result invokes Ruby's `Object#then`. Within fake mode, combinators treat raw values as fulfilled inputs. Combinators and settled factories still return promises and use the inline executor by default. Use immediate mode to test a full chain.
* Explicit executors take precedence in all modes. Block forms restore the prior mode on exit and follow Rails' thread or fiber isolation. `immediate!`, `fake!` and `real!` set a shared default in the current Ractor. Real concurrent-ruby futures may raise `Ractor::IsolationError` outside the main Ractor.
* Use `Testing.real` with separate database connections for concurrency tests. Transactional fixtures can pin a connection across threads. Immediate mode can hide database routing errors, missing commits and pool exhaustion.

## Installation

Add this line to your application's Gemfile:

```ruby
gem 'concurrent_rails', '~> 0.10.0'
```

And then execute:

```bash
bundle
```

Or install it yourself as:

```bash
gem install concurrent_rails
```

## Contributing

Pull requests are always welcome


## Updating Ruby or Rails versions using Appraisal

This gem uses Appraisal for multiple Ruby and Rails versions testing. To update the Ruby or Rails versions, you can run:

```bash
bundle exec appraisal install
```

and to run the tests for all versions, you can run:

```bash
bundle exec appraisal rake test
```

Check the [usage](https://github.com/thoughtbot/appraisal?tab=readme-ov-file#usage) section of the Appraisal gem for more information on how to use it.


## License

The gem is available as open source under the terms of the [MIT License](https://opensource.org/licenses/MIT).
