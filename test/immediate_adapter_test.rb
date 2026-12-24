# frozen_string_literal: true

require "test_helper"

class ImmediateAdapterTest < ActiveSupport::TestCase
  test "should override :io executor when using `immediate`" do
    result = ConcurrentRails::Testing.immediate do
      ConcurrentRails::Promises.future { 42 }
    end

    assert_equal(:immediate, result.executor)
    assert_instance_of(ConcurrentRails::Promises, result)
  end

  test "should not return a promise when using `fake`" do
    result = ConcurrentRails::Testing.fake do
      ConcurrentRails::Promises.future { 42 }
    end

    assert_equal(42, result)
    assert_instance_of(Integer, result)
  end

  test "real? returns true after a scoped mode block exits" do
    ConcurrentRails::Testing.immediate { ConcurrentRails::Promises.future { 42 } }

    assert_predicate(ConcurrentRails::Testing, :real?)
  end

  test "real? returns true after a scoped mode block raises" do
    assert_raises(RuntimeError) do
      ConcurrentRails::Testing.immediate { raise "boom" }
    end

    assert_predicate(ConcurrentRails::Testing, :real?)
  end

  test "immediate applies to `delay`" do
    result = ConcurrentRails::Testing.immediate do
      ConcurrentRails::Promises.delay { 42 }
    end

    assert_equal(:immediate, result.executor)
    assert_equal(42, result.value)
  end

  test "fake applies to `delay`" do
    result = ConcurrentRails::Testing.fake do
      ConcurrentRails::Promises.delay { 42 }
    end

    assert_equal(42, result)
  end

  test "fake applies to `schedule`" do
    result = ConcurrentRails::Testing.fake do
      ConcurrentRails::Promises.schedule(60) { 42 }
    end

    assert_equal(42, result)
  end

  test "immediate! sets the default mode until reset" do
    ConcurrentRails::Testing.immediate!
    result = ConcurrentRails::Promises.future { 42 }

    assert_equal(:immediate, result.executor)
  ensure
    ConcurrentRails::Testing.real!
  end

  test "immediate scheduling skips the timer and passes arguments on the caller thread" do
    result = ConcurrentRails::Testing.immediate do
      ConcurrentRails::Promises.schedule(60, 42) { |value| [Thread.current, value] }
    end

    assert_equal([Thread.current, 42], result.value!(0))
  end

  test "immediate mode keeps continuations on the caller after combining inline promises" do
    ConcurrentRails::Testing.immediate do
      input = ConcurrentRails::Promises.future { 42 }
      combined = [
        ConcurrentRails::Promises.zip(input),
        ConcurrentRails::Promises.any_resolved_future(input),
        ConcurrentRails::Promises.any_fulfilled_future(input),
        ConcurrentRails::Promises.fulfilled_future(42),
        ConcurrentRails::Promises.rejected_future(RuntimeError.new)
      ]

      combined.each do |promise|
        assert_same(Thread.current, promise.chain { Thread.current }.value!(2))
      end
    end
  end

  test "fake inputs combine with real promises without discarding rejections" do
    ConcurrentRails::Testing.fake do
      input = ConcurrentRails::Promises.future { 42 }
      failed = ConcurrentRails::Promises.rejected_future(RuntimeError.new)
      raw = Concurrent::Promises.fulfilled_future(1)

      assert_equal([42, 1], ConcurrentRails::Promises.zip(input, raw).value!(0))
      assert_predicate(ConcurrentRails::Promises.any_resolved_future(failed, input), :rejected?)
      assert_equal(42, ConcurrentRails::Promises.any_fulfilled_future(failed, input).value!(0))
    end
  end

  test "an explicit executor takes precedence over immediate mode" do
    ConcurrentRails::Testing.immediate do
      promise = ConcurrentRails::Promises.future_on(:io) { Thread.current }

      refute_same(Thread.current, promise.value!(2, Thread.current))
    end
  end
end
