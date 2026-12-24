# frozen_string_literal: true

require "test_helper"

class DelayTest < ActiveSupport::TestCase
  test "should be pending until touched" do
    delay_untouched = ConcurrentRails::Promises.delay { 42 }

    assert_equal(:pending, delay_untouched.state)
  end

  test "should run when touched" do
    touched_delay = ConcurrentRails::Promises.delay { 42 }

    assert_equal(:pending, touched_delay.state)

    touched_delay.touch

    assert_equal(42, touched_delay.value)
  end

  test "a delayed callback updates the user after touch" do
    user = User.create!(name: "old name")
    completed = Queue.new
    delay = ConcurrentRails::Promises.delay { User.find(user.id) }.
            on_fulfillment! do |record|
              record.update!(name: "new name")
              completed << true
            end

    assert_equal("old name", user.reload.name)
    delay.touch

    assert(completed.pop(timeout: 2))
    assert_equal("new name", user.reload.name)
  end

  test "rejection observers receive the error" do
    errors = Queue.new
    ConcurrentRails::Promises.delay { 2 / 0 }.
      on_rejection { |reason| errors << reason }.touch

    assert_instance_of(ZeroDivisionError, errors.pop(timeout: 2))
  end

  test "a successful delay only calls fulfillment observers" do
    events = []
    ConcurrentRails::Promises.delay_on(:immediate) { 42 }.
      on_fulfillment! { |value| events << value }.
      on_rejection! { |error| events << error }.touch

    assert_equal([42], events)
  end

  test "an asynchronous observer receives the chained value" do
    results = Queue.new
    ConcurrentRails::Promises.delay { 42 }.
      then { |value| value * 2 }.
      on_fulfillment { |value| results << value }.touch

    assert_equal(84, results.pop(timeout: 2))
  end

  test "a resolution observer receives the outcome" do
    results = Queue.new
    ConcurrentRails::Promises.delay { 42 }.on_resolution { |*outcome| results << outcome }.touch

    assert_equal([true, 42, nil], results.pop(timeout: 2))
  end

  test "should execute callback on_resolution!" do
    results = Queue.new
    ConcurrentRails::Promises.future { 42 }.
      then { |v| v * 2 }.
      on_resolution! { |_fulfilled, value, _reason| results.push(value) }

    assert_equal(84, results.pop(timeout: 2))
  end

  test "should execute callback on_rejection!" do
    results = Queue.new
    ConcurrentRails::Promises.future { 2 / 0 }.
      on_rejection! { |reason| results.push("Reason: #{reason}") }

    assert_equal("Reason: divided by 0", results.pop(timeout: 2))
  end

  test "should execute callback on_fulfillment!" do
    results = Queue.new
    ConcurrentRails::Promises.future { 42 }.
      then { |v| v * 2 }.
      on_fulfillment! { |value| results.push(value) }

    assert_equal(84, results.pop(timeout: 2))
  end

  test "a failing observer cannot strand another branch" do
    root = ConcurrentRails::Promises.delay { 1 }
    branch = root.then { |value| value + 1 }
    root.on_fulfillment! { raise "observer failed" }

    assert_equal(2, branch.value!(2))
  end

  test "a missing implementation in an observer leaves other branches usable" do
    root = ConcurrentRails::Promises.delay { 42 }
    branch = root.then { |value| value * 2 }
    root.on_resolution! { raise NotImplementedError }

    assert_equal(84, branch.value!(2))
  end

  test "late observer failures are reported to Rails" do
    promise = ConcurrentRails::Promises.fulfilled_future(1)

    report = assert_error_reported(RuntimeError) do
      promise.on_resolution! { raise "observer failed" }
    end

    assert_equal("observer failed", report.error.message)
  end
end
