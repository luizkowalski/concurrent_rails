# frozen_string_literal: true

require "test_helper"

class ConcurrentRailsTest < ActiveSupport::TestCase
  test "it has a version number" do
    assert ConcurrentRails::VERSION
  end

  test "timed reads leave pending work available for a later result" do
    gate = Queue.new
    promise = ConcurrentRails::Promises.future { gate.pop }

    assert_equal(:timeout, promise.reason(0, :timeout))
    assert_nil(promise.result(0))

    gate << 42

    assert_equal([true, 42, nil], promise.result(2))
  ensure
    gate.close
  end

  test "wait! raises the original failure" do
    error = RuntimeError.new("failed")
    promise = ConcurrentRails::Promises.rejected_future(error)

    assert_same(error, assert_raises(RuntimeError) { promise.wait! })
  end

  test "wait! returns the receiver unless a timeout was supplied" do
    promise = ConcurrentRails::Promises.fulfilled_future(1)

    assert_same(promise, promise.wait!)
    assert(promise.wait!(0))
  end
end
