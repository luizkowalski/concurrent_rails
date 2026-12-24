# frozen_string_literal: true

module ConcurrentRails
  class Promises
    module FactoryMethods
      def future(*args, &)
        return yield(*args) if Testing.fake?

        future_on(default_executor, *args, &)
      end

      def future_on(executor, *args, &task)
        new(executor, Concurrent::Promises.future_on(executor, *args, &wrap_task(task)))
      end

      def delay(*args, &)
        return yield(*args) if Testing.fake?

        delay_on(default_executor, *args, &)
      end

      def delay_on(executor, *args, &task)
        new(executor, Concurrent::Promises.delay_on(executor, *args, &wrap_task(task)))
      end

      def schedule(delay, *args, &)
        return future(*args, &) unless Testing.real?

        schedule_on(:io, delay, *args, &)
      end

      def schedule_on(executor, *args, &task)
        new(executor, Concurrent::Promises.schedule_on(executor, *args, &wrap_task(task)))
      end

      def zip(*promises, executor: default_executor)
        new(executor, Concurrent::Promises.zip_futures_on(executor, *unwrap(promises)))
      end

      def any_resolved_future(first, *others, executor: default_executor)
        new(executor, Concurrent::Promises.any_resolved_future_on(executor, *unwrap([first, *others])))
      end

      def any_fulfilled_future(first, *others, executor: default_executor)
        new(executor, Concurrent::Promises.any_fulfilled_future_on(executor, *unwrap([first, *others])))
      end

      def fulfilled_future(value, executor = default_executor)
        new(executor, Concurrent::Promises.fulfilled_future(value, executor))
      end

      def rejected_future(reason, executor = default_executor)
        new(executor, Concurrent::Promises.rejected_future(reason, executor))
      end

      def wrap_task(task)
        raise ArgumentError, "a block is required" unless task

        proc { |*args| Rails.application.executor.wrap { task.call(*args) } }
      end

      private

      def default_executor
        Testing.real? ? :io : :immediate
      end

      def unwrap(promises)
        promises.map do |promise|
          if promise.is_a?(Promises)
            promise.__send__(:instance)
          elsif Testing.fake? && !promise.is_a?(Concurrent::Promises::AbstractEventFuture)
            Concurrent::Promises.fulfilled_future(promise, :immediate)
          else
            promise
          end
        end
      end
    end

    extend FactoryMethods

    def initialize(executor, instance)
      @executor = executor
      @instance = instance
    end

    def value(timeout = nil, timeout_value = nil)
      instance.value(timeout, timeout_value)
    end

    def value!(timeout = nil, timeout_value = nil)
      instance.value!(timeout, timeout_value)
    end

    def reason(timeout = nil, timeout_value = nil)
      instance.reason(timeout, timeout_value)
    end

    def result(timeout = nil)
      instance.result(timeout)
    end

    def then(*args, &task)
      self.class.new(executor, instance.then_on(executor, *args, &self.class.wrap_task(task)))
    end

    def chain(*args, &task)
      self.class.new(executor, instance.chain_on(executor, *args, &self.class.wrap_task(task)))
    end

    def rescue(*args, &task)
      self.class.new(executor, instance.rescue_on(executor, *args, &self.class.wrap_task(task)))
    end

    def flat
      nested = instance.then_on(:immediate) do
        promise = instance.value
        promise.is_a?(Promises) ? promise.instance : promise
      end

      self.class.new(executor, nested.flat)
    end

    def touch
      instance.touch

      self
    end

    def wait(timeout = nil)
      result = instance.wait(timeout)

      timeout ? result : self
    end

    def wait!(timeout = nil)
      result = instance.wait!(timeout)

      timeout ? result : self
    end

    def on_fulfillment(*args, &callback_task)
      instance.on_fulfillment_using(executor, *args, &wrap_callback(callback_task))

      self
    end

    def on_fulfillment!(*args, &callback_task)
      instance.on_fulfillment!(*args, &wrap_callback(callback_task))

      self
    end

    def on_rejection(*args, &callback_task)
      instance.on_rejection_using(executor, *args, &wrap_callback(callback_task))

      self
    end

    def on_rejection!(*args, &callback_task)
      instance.on_rejection!(*args, &wrap_callback(callback_task))

      self
    end

    def on_resolution(*args, &callback_task)
      instance.on_resolution_using(executor, *args, &wrap_callback(callback_task))

      self
    end

    def on_resolution!(*args, &callback_task)
      instance.on_resolution!(*args, &wrap_callback(callback_task))

      self
    end

    def state      = instance.state
    def rejected?  = instance.rejected?
    def resolved?  = instance.resolved?
    def fulfilled? = instance.fulfilled?

    attr_reader :executor

    protected

    attr_reader :instance

    private

    def wrap_callback(callback)
      raise ArgumentError, "a block is required" unless callback

      proc do |*args|
        Rails.application.executor.wrap do
          Rails.error.handle(StandardError, ScriptError, source: "concurrent_rails.callback") do
            callback.call(*args)
          end
        end
      end
    end
  end
end
