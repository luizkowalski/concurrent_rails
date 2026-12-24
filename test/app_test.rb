# frozen_string_literal: true

require "test_helper"
require "tmpdir"

class AppTest < ActiveSupport::TestCase
  self.use_transactional_tests = false

  class Record < ActiveRecord::Base
    self.abstract_class = true
  end

  setup do
    @directory = Dir.mktmpdir
    Record.establish_connection(adapter: "sqlite3", database: File.join(@directory, "test.sqlite3"), pool: 2)
  end

  teardown do
    Record.remove_connection
    FileUtils.remove_entry(@directory)
  end

  test "works with Rails" do
    response = DummyService.do_something

    assert_equal(42, response)
  end

  test "reading a finished promise preserves the caller's connection lease" do
    promise = ConcurrentRails::Promises.fulfilled_future(42)
    Record.lease_connection

    %i[value value! wait wait! result reason].each do |reader|
      promise.public_send(reader)

      assert_predicate(Record.connection_pool, :active_connection?, reader.to_s)
    end
  end

  test "a worker returns its lease on success" do
    success = ConcurrentRails::Promises.future { Record.lease_connection.select_value("SELECT 42") }

    assert_equal(42, success.value!(2))
    assert_equal(0, Record.connection_pool.stat[:busy])
  end

  test "a worker returns its lease on failure" do
    failure = ConcurrentRails::Promises.future do
      Record.lease_connection
      raise "failed"
    end

    assert_equal("failed", failure.reason(2).message)
    assert_equal(0, Record.connection_pool.stat[:busy])
  end

  test "a worker cannot see an uncommitted insert on another connection" do
    Record.with_connection do |connection|
      connection.execute("CREATE TABLE items (id INTEGER PRIMARY KEY)")
      connection.transaction do
        connection.execute("INSERT INTO items VALUES (1)")
        count = ConcurrentRails::Promises.future do
          Record.with_connection { |worker| worker.select_value("SELECT COUNT(*) FROM items") }
        end

        assert_equal(0, count.value!(2))
      end
    end
  end
end
