# frozen_string_literal: true

require "test_helper"

class PromisesTest < ActiveSupport::TestCase
  test "should return value as expected" do
    future = ConcurrentRails::Promises.future { 42 }

    assert_equal(42, future.value)
  end

  test "should return `resolved?` with successful operation" do
    future = ConcurrentRails::Promises.future { 42 }
    future.value

    assert_predicate(future, :resolved?)
  end

  test "should return `resolved?` with failed operation" do
    future = ConcurrentRails::Promises.future { 2 / 0 }
    future.value

    assert_predicate(future, :resolved?)
  end

  test "should chain futures with `then`" do
    future = ConcurrentRails::Promises.future { 42 }.then { |v| v * 2 }

    assert_equal(84, future.value)
  end

  test "`then` returns a new promise without mutating the receiver" do
    root = ConcurrentRails::Promises.future { 42 }
    doubled = root.then { |v| v * 2 }
    tripled = root.then { |v| v * 3 }

    refute_same(root, doubled)
    assert_equal(84, doubled.value)
    assert_equal(126, tripled.value)
  end

  test "should chain futures with `chain`" do
    future = ConcurrentRails::Promises.future { 42 }.chain do |_fulfilled, value, _reason|
      value * 2
    end

    assert_equal(84, future.value)
  end

  test "should chain futures with `chain` and `then`" do
    future = ConcurrentRails::Promises.future { 42 }.
             chain { |_fulfilled, value, _reason| value * 2 }.
             then { |v| v - 2 }

    assert_equal(82, future.value)
  end

  test "should chain futures with `then` and args" do
    future = ConcurrentRails::Promises.
             future { 42 }.
             then(4) { |v, args| (v * 2) - args }

    assert_equal(80, future.value)
  end

  test "should accept `then` argument" do
    future = ConcurrentRails::Promises.
             future { 42 }.
             then(2) { |v, arg| (v * 2) + arg }

    assert_equal(86, future.value!)
  end

  test "should accept `future` argument" do
    future = ConcurrentRails::Promises.
             future(2) { |v| v * 3 }.
             then { |v| v * 2 }

    assert_equal(12, future.value!)
  end

  test "should accept `future` and `then` argument" do
    future = ConcurrentRails::Promises.
             future(2) { |v| v * 2 }.
             then(5) { |v, arg| v * arg }

    assert_equal(20, future.value!)
  end

  test "should execute ActiveRecord queries inside the future" do
    future = ConcurrentRails::Promises.future { User.count }

    assert_kind_of(Integer, future.value)
  end

  test "should return timeout value when future expires" do
    timeout_string = "timeout"
    value = ConcurrentRails::Promises.future { sleep 0.2 }.
            value(0.1, timeout_string)

    assert_equal(value, timeout_string)
  end

  test "rescue recovers a rejected promise inside the Rails executor" do
    promise = ConcurrentRails::Promises.future { raise "boom" }
    recovered = promise.rescue { |error| [Rails.application.executor.active?, error.message] }

    assert_equal([true, "boom"], recovered.value!(2))
    assert_predicate(promise, :rejected?)
  end

  test "flat resolves a nested delayed promise on a single worker" do
    pool = Concurrent::FixedThreadPool.new(1)
    nested = ConcurrentRails::Promises.future_on(pool) do
      ConcurrentRails::Promises.delay_on(pool) { 42 }
    end

    assert_equal(42, nested.flat.value!(2))
  ensure
    pool.shutdown
    pool.wait_for_termination(2)
  end

  test "missing tasks fail when registered" do
    assert_raises(ArgumentError) { ConcurrentRails::Promises.delay }
    assert_raises(ArgumentError) { ConcurrentRails::Promises.fulfilled_future(1).then }
    assert_raises(ArgumentError) { ConcurrentRails::Promises.fulfilled_future(1).on_resolution! }
  end
end
