# Changelog

## 0.10.0

### Upgrading from 0.9.0

- **Rails 8.0 or later is required.** Rails 7.2 support ended. The minimum Ruby version remains 3.3.
- **Observer errors now go to `Rails.error`.** Callbacks report `StandardError` and `ScriptError` with source `concurrent_rails.callback`. This keeps a failing observer from leaving other branches pending. If the caller needs to see a failure, use `then` or `chain` and call `value!` on the returned promise.
- **Immediate scheduling skips the timer.** In `Testing.immediate`, `schedule` runs inline and passes its arguments to the block. Use `Testing.real` to test timing.
- Missing task blocks and races with no inputs now fail at registration.

### Promises

- Reading a settled promise with `value`, `value!` or `wait` no longer starts a Rails execution that can clear the caller's `Current` attributes or release its database connection.
- `reason` now accepts a timeout and fallback. `result` returns the full outcome. `wait!` raises on rejection.
- `rescue` recovers from a rejected stage. `flat` follows one nested future without blocking a worker.
- `any_fulfilled_future` waits for the first success. `zip` and both race methods accept `executor:` for subsequent stages.

### Testing and loading

- Combinators and settled factories use the inline executor in immediate and fake modes unless you specify an executor. Fake mode also accepts raw values as fulfilled inputs to combinators.
- `Testing.immediate!`, `fake!` and `real!` now set defaults shared by threads in the current Ractor only.
- The gem now uses `require_relative` to load its constants and drops its direct Zeitwerk dependency. Fake tasks can run in a secondary Ractor. Real futures still depend on concurrent-ruby's Ractor support.

## 0.9.0

- **Breaking**: `then` and `chain` now return a new `ConcurrentRails::Promises` instance instead of mutating the receiver, matching `Concurrent::Promises` immutability. Chained call styles (`future { }.then { }.value`) keep working; branching multiple chains off the same future now works correctly instead of silently chaining off the previous `then`'s result
- Replaced all usage of concurrent-ruby private APIs (`wait_until_resolved`, `add_callback`) with public equivalents (`wait`, `on_fulfillment!`/`on_rejection!`/`on_resolution!`), removing breakage risk on concurrent-ruby upgrades
- `ConcurrentRails::Testing` modes now also apply to `delay` and `schedule` (previously only `future`)
- `ConcurrentRails::Testing` block forms are now thread-isolated (via `ActiveSupport::IsolatedExecutionState`), restore the previous mode on exit even when the block raises, and no longer clobber a global mode set with `immediate!`/`fake!`
- Declared `concurrent-ruby` as an explicit gem dependency
- Removed empty `ConcurrentRails::Railtie`
- README rewritten to drop the long-removed `ConcurrentRails::Future` and `ConcurrentRails::Multi`, document combinators/`schedule`, fix the swapped bang/non-bang callback description, and add caveats about `CurrentAttributes` and blocking waits

## 0.8.0

- Task blocks (futures, delays, `then`, `chain`, and all callbacks) are now wrapped in `Rails.application.executor.wrap` at execution time, not just at scheduling time. This ensures ActiveRecord connections are properly returned to the pool after each task runs on a thread pool thread.
- Added `zip` and `any_resolved_future` combinators to `ConcurrentRails::Promises`
- Added `fulfilled_future` and `rejected_future` factory methods to `ConcurrentRails::Promises`
- Added `schedule` and `schedule_on` for timed future execution
- Removed `permit_concurrent_loads`. Rails 8.0 yields to compatible loads, while Rails 8.1 makes this method a no-op.
- Fixed `ConcurrentRails::Testing` block forms (`immediate {}`, `fake {}`, `real {}`) incorrectly resetting `execution_mode` to the symbol `:real` instead of the string `"real"`, causing `real?` to always return `false` after a scoped block

## 0.7.1

- Minimum Rails version bumped to 7.2

## 0.7.0

- Minimum Rails version bumped to 7.0
- Marked as Rails 8 compatible

## 0.6.1

- Fixed missing `ConcurrentRails` module definition

## 0.6.0

- Added tests for Rails 7.2
- Removed deprecated `ConcurrentRails::Future` class and `ConcurrentRails::Multi`. Use `ConcurrentRails::Promises` instead.

## 0.5.1

- Yanked 0.5.0

## 0.5.0

- Dropped support for Rails 5.2

## 0.4.1

- The gem no longer depends on `rails`. Instead, it depends on `railties`.

## 0.4.0

- Dropped support to Ruby 2.6 as it reached EOL 6 months ago.

## 0.3.0

- Updated dependencies
- Added Rails 7 to the test matrix
- Changed `ConcurrentRails::Testing` behavior: methods with bang now set the strategy globally while methods without bang will set the strategy just for the given block
- Enforcing `Style/ClassAndModuleChildren` rule to compact

## 0.2.1

- Added `ConcurrentRails::Testing` tool
- Dropped support for Ruby 2.5
- Added deprecation warning for `ConcurrentRails::Future`
- Wrapped `touch` and `wait` on Rails' executor as well

## 0.2.0

- Added delayed futures
- Added support for callbacks
- Code re-organization

## 0.1.8

- Use the same executor for all `Promises` chaining methods
- Update development dependencies

## 0.1.7

- Added `chain` method to promises
- Fixed wrong method forwarding to `Promises`: `resolved?` instead of `complete?`

## 0.1.6

- Added support for `timeout` and `timeout_value` on `Promises#value`
- Added `future_on` on `Promises`, allowing the user to pass a custom executor
- Default executor for `Future` is now `:fast` instead of `:io`
- Code cleanup

## 0.1.5

- Added `value!` to `ConcurrentRails::Future`
- Updated development dependencies

## 0.1.4

- Fixed `ConcurrentRails::Promises`'s `future` factory so it handles parameters and blocks correctly

## 0.1.3

- Dropped support for Ruby and Rails versions that reached EOL

## 0.1.2

- Fixed dependencies for development

## 0.1.1

- Hello world
