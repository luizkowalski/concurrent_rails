# frozen_string_literal: true

require "test_helper"

class CombinatorTest < ActiveSupport::TestCase
  test "zip resolves when all futures are fulfilled" do
    a = ConcurrentRails::Promises.future { 1 }
    b = ConcurrentRails::Promises.future { 2 }

    result = ConcurrentRails::Promises.zip(a, b).value

    assert_equal([1, 2], result)
  end

  test "flat rejects a zipped array of promises" do
    nested = ConcurrentRails::Promises.fulfilled_future(ConcurrentRails::Promises.fulfilled_future(1))
    zipped = ConcurrentRails::Promises.zip(nested, nested)

    assert_raises(TypeError) { zipped.flat.value!(2) }
  end

  test "flat preserves rejection of the nested promise" do
    error = RuntimeError.new("failed")
    inner = ConcurrentRails::Promises.rejected_future(error)
    outer = ConcurrentRails::Promises.fulfilled_future(inner)

    assert_same(error, outer.flat.reason(2))
  end

  test "flat preserves rejection of the outer promise" do
    error = RuntimeError.new("failed")
    outer = ConcurrentRails::Promises.rejected_future(error)

    assert_same(error, outer.flat.reason(2))
  end

  test "rescue receives one reason per zipped input" do
    success = ConcurrentRails::Promises.fulfilled_future(42)
    error = RuntimeError.new("failed")
    failed = ConcurrentRails::Promises.rejected_future(error)
    recovered = ConcurrentRails::Promises.zip(success, failed).rescue { |*reasons| reasons }

    assert_equal([nil, error], recovered.value!(2))
  end

  test "any_resolved_future accepts the first rejection" do
    slow = ConcurrentRails::Promises.delay { 42 }
    error = RuntimeError.new("boom")
    failed = ConcurrentRails::Promises.rejected_future(error)

    assert_same(error, ConcurrentRails::Promises.any_resolved_future(slow, failed).reason(2))
  end

  test "any_fulfilled_future waits for success after a rejection" do
    failed = ConcurrentRails::Promises.rejected_future(RuntimeError.new)
    success = ConcurrentRails::Promises.delay { 42 }

    assert_equal(42, ConcurrentRails::Promises.any_fulfilled_future(failed, success).value!(2))
  end

  test "a race requires a participant" do
    assert_raises(ArgumentError) { ConcurrentRails::Promises.any_resolved_future }
    assert_raises(ArgumentError) { ConcurrentRails::Promises.any_fulfilled_future }
  end

  test "zip uses the requested executor for continuations" do
    input = ConcurrentRails::Promises.fulfilled_future(1)
    result = ConcurrentRails::Promises.zip(input, executor: :immediate).then { Thread.current }

    assert_same(Thread.current, result.value!(2))
  end

  test "fulfilled_future returns an already-fulfilled promise" do
    result = ConcurrentRails::Promises.fulfilled_future(42)

    assert_predicate(result, :fulfilled?)
    assert_equal(42, result.value)
  end

  test "rejected_future returns an already-rejected promise" do
    reason = RuntimeError.new("boom")
    result = ConcurrentRails::Promises.rejected_future(reason)

    assert_predicate(result, :rejected?)
    assert_equal(reason, result.reason)
  end
end
