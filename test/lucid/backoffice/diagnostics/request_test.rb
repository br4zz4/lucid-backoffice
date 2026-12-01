require "test_helper"
require "dummy_app"

class DiagnosticsFingerprintTest < Minitest::Test
  Fingerprint = Lucid::Backoffice::Diagnostics::Fingerprint

  def test_string_literals_become_placeholders
    # arrange
    sql = "SELECT * FROM students WHERE name = 'Zeferino' AND status = 'a''b'"

    # act
    result = Fingerprint.call(sql)

    # assert
    assert_equal "SELECT * FROM students WHERE name = ? AND status = ?", result
  end

  def test_loose_numbers_become_placeholders
    # arrange
    sql = "SELECT * FROM students WHERE id = 42 AND score > 3.5 LIMIT 10"

    # act
    result = Fingerprint.call(sql)

    # assert
    assert_equal "SELECT * FROM students WHERE id = ? AND score > ? LIMIT ?", result
  end

  def test_numbered_binds_become_placeholders
    # arrange
    sql = "SELECT * FROM students WHERE id = $1 AND status = $2"

    # act
    result = Fingerprint.call(sql)

    # assert
    assert_equal "SELECT * FROM students WHERE id = ? AND status = ?", result
  end

  def test_in_lists_collapse_to_a_single_placeholder
    # arrange
    sql = "SELECT * FROM students WHERE id IN (1, 2, 3) AND status IN ('a', 'b')"

    # act
    result = Fingerprint.call(sql)

    # assert
    assert_equal "SELECT * FROM students WHERE id IN (?) AND status IN (?)", result
  end

  def test_whitespace_is_compressed_and_stripped
    # arrange
    sql = "  SELECT *\n  FROM   students\tWHERE id = 1  "

    # act
    result = Fingerprint.call(sql)

    # assert
    assert_equal "SELECT * FROM students WHERE id = ?", result
  end

  def test_identifiers_with_digits_are_kept
    # arrange
    sql = "SELECT t1.id FROM table2 t1"

    # act
    result = Fingerprint.call(sql)

    # assert
    assert_equal "SELECT t1.id FROM table2 t1", result
  end

  def test_same_query_with_different_values_has_the_same_fingerprint
    # arrange
    first = "SELECT * FROM students WHERE id = 1"
    second = "SELECT * FROM students WHERE id = 99"

    # act
    result = [Fingerprint.call(first), Fingerprint.call(second)]

    # assert
    assert_equal 1, result.uniq.size
  end
end

class DiagnosticsRequestTest < Minitest::Test
  Request = Lucid::Backoffice::Diagnostics::Request

  def setup
    Lucid::Backoffice.reset_configuration!
    @now = Time.now
  end

  def teardown
    Lucid::Backoffice.reset_configuration!
  end

  def query(collector, sql, ms: 1, name: "Student Load", payload: {})
    collector.call("sql.active_record", @now, @now + (ms / 1000.0), "id", { sql: sql, name: name }.merge(payload))
  end

  def test_fast_unique_queries_are_not_problems
    # arrange
    collector = Request.new(redact: false)

    # act
    query(collector, "SELECT * FROM students WHERE id = 1")
    query(collector, "SELECT * FROM guardians WHERE id = 2")

    # assert
    assert_empty collector.problems
  end

  def test_ignores_cached_schema_cache_and_transaction_statements
    # arrange
    collector = Request.new(redact: false)
    Lucid::Backoffice.configuration.slow_query_ms = 1
    Lucid::Backoffice.configuration.n_plus_one_threshold = 2

    # act
    query(collector, "SELECT 1", ms: 500, payload: { cached: true })
    query(collector, "SELECT 2", ms: 500, name: "SCHEMA")
    query(collector, "SELECT 3", ms: 500, name: "CACHE")
    %w[BEGIN COMMIT ROLLBACK SAVEPOINT\ a RELEASE\ SAVEPOINT\ a].each { |sql| query(collector, sql, ms: 500) }

    # assert
    assert_empty collector.problems
  end

  def test_slow_query_at_the_threshold_is_a_problem
    # arrange
    Lucid::Backoffice.configuration.slow_query_ms = 200
    collector = Request.new(redact: false)

    # act
    query(collector, "SELECT * FROM students WHERE id = 7", ms: 350)
    query(collector, "SELECT * FROM guardians WHERE id = 7", ms: 199)
    query(collector, "SELECT * FROM students WHERE cpf = 'x'", ms: 200)

    # assert
    slow = collector.problems.select { _1.kind == :slow }
    assert_equal 2, slow.size
    first = slow.find { _1.sql == "SELECT * FROM students WHERE id = 7" }
    assert_in_delta 350, first.duration_ms, 1
    assert_equal "SELECT * FROM students WHERE id = ?", first.fingerprint
    assert_equal "page", first.origin
  end

  def test_repeated_query_in_the_same_origin_is_one_problem_with_the_count
    # arrange
    Lucid::Backoffice.configuration.n_plus_one_threshold = 5
    collector = Request.new(redact: false)

    # act
    collector.with_origin("card :mrr") { 8.times { |i| query(collector, "SELECT * FROM students WHERE id = #{i}") } }

    # assert
    repeated = collector.problems.select { _1.kind == :repeated }
    assert_equal 1, repeated.size
    assert_equal 8, repeated.first.count
    assert_equal "card :mrr", repeated.first.origin
    assert_equal "SELECT * FROM students WHERE id = ?", repeated.first.fingerprint
  end

  def test_repetitions_below_the_threshold_are_not_a_problem
    # arrange
    Lucid::Backoffice.configuration.n_plus_one_threshold = 5
    collector = Request.new(redact: false)

    # act
    4.times { |i| query(collector, "SELECT * FROM students WHERE id = #{i}") }

    # assert
    assert_empty collector.problems.select { _1.kind == :repeated }
  end

  def test_same_fingerprint_in_different_origins_is_counted_apart
    # arrange
    Lucid::Backoffice.configuration.n_plus_one_threshold = 5
    collector = Request.new(redact: false)

    # act
    collector.with_origin("card :a") { 3.times { |i| query(collector, "SELECT * FROM students WHERE id = #{i}") } }
    collector.with_origin("card :b") { 3.times { |i| query(collector, "SELECT * FROM students WHERE id = #{i}") } }

    # assert
    assert_empty collector.problems.select { _1.kind == :repeated }
  end

  def test_origin_returns_to_page_after_the_block
    # arrange
    Lucid::Backoffice.configuration.n_plus_one_threshold = 2
    collector = Request.new(redact: false)

    # act
    collector.with_origin("card :a") { query(collector, "SELECT * FROM students WHERE id = 1") }
    2.times { |i| query(collector, "SELECT * FROM guardians WHERE id = #{i}") }

    # assert
    repeated = collector.problems.select { _1.kind == :repeated }
    assert_equal ["page"], repeated.map(&:origin)
  end

  def test_too_many_queries_reports_the_total_and_the_most_repeated_fingerprint
    # arrange
    Lucid::Backoffice.configuration.query_count_threshold = 50
    Lucid::Backoffice.configuration.n_plus_one_threshold = 1000
    collector = Request.new(redact: false)

    # act
    80.times { |i| query(collector, "SELECT * FROM students WHERE id = #{i}") }
    7.times { |i| query(collector, "SELECT * FROM guardians WHERE id = #{i}") }

    # assert
    many = collector.problems.select { _1.kind == :too_many }
    assert_equal 1, many.size
    assert_equal 87, many.first.count
    assert_equal "SELECT * FROM students WHERE id = ?", many.first.fingerprint
  end

  def test_total_below_the_threshold_is_not_a_problem
    # arrange
    Lucid::Backoffice.configuration.query_count_threshold = 50
    Lucid::Backoffice.configuration.n_plus_one_threshold = 1000
    collector = Request.new(redact: false)

    # act
    49.times { |i| query(collector, "SELECT * FROM students WHERE id = #{i}") }

    # assert
    assert_empty collector.problems.select { _1.kind == :too_many }
  end

  def test_record_error_keeps_class_origin_location_and_cleaned_backtrace
    # arrange
    collector = Request.new(redact: false)
    error = begin
      raise "boom secreto"
    rescue => caught
      caught
    end

    # act
    collector.record_error("card :mrr", error, location: "app/plugins/billing.rb:12")

    # assert
    issue = collector.problems.find { _1.kind == :render_error }
    assert_equal "card :mrr", issue.origin
    assert_equal "RuntimeError", issue.error_class
    assert_equal "app/plugins/billing.rb:12", issue.location
    assert_equal "boom secreto", issue.message
    assert_equal Rails.backtrace_cleaner.clean(error.backtrace).first(5), issue.backtrace
  end

  def test_redacted_collector_drops_sql_and_message
    # arrange
    Lucid::Backoffice.configuration.slow_query_ms = 100
    collector = Request.new(redact: true)
    error = RuntimeError.new("boom secreto")
    error.set_backtrace(caller)

    # act
    query(collector, "SELECT * FROM students WHERE cpf = '987.654.321-00'", ms: 300)
    collector.record_error("card :mrr", error, location: "app/plugins/billing.rb:12")

    # assert
    slow = collector.problems.find { _1.kind == :slow }
    failure = collector.problems.find { _1.kind == :render_error }
    assert_nil slow.sql
    assert_equal "SELECT * FROM students WHERE cpf = ?", slow.fingerprint
    assert_nil failure.message
    assert_equal "RuntimeError", failure.error_class
    assert_equal "app/plugins/billing.rb:12", failure.location
  end

  def test_unredacted_collector_keeps_sql
    # arrange
    Lucid::Backoffice.configuration.slow_query_ms = 100
    collector = Request.new(redact: false)

    # act
    query(collector, "SELECT * FROM students WHERE cpf = '987.654.321-00'", ms: 300)

    # assert
    assert_equal "SELECT * FROM students WHERE cpf = '987.654.321-00'", collector.problems.first.sql
  end

  def test_can_be_used_as_a_sql_active_record_subscriber
    # arrange
    Lucid::Backoffice.configuration.slow_query_ms = 100
    collector = Request.new(redact: false)

    # act
    ActiveSupport::Notifications.subscribed(collector, "sql.active_record") do
      ActiveSupport::Notifications.publish("sql.active_record", @now, @now + 0.4, "id", { sql: "SELECT 9", name: "X" })
    end

    # assert
    assert_equal [:slow], collector.problems.map(&:kind)
  end
end
