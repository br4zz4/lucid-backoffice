require "data_helper"

module ArchivedResources
end

class ArchivedTest < DataTest
  Resource = Lucid::Backoffice::Resource
  Records = Lucid::Backoffice::Records
  Conflict = Lucid::Backoffice::Error::ConfigurationConflict

  def setup
    super
    Resource.reset!
    Lucid::Backoffice::Diagnostics.reset!
    connection.execute("ALTER TABLE public.students ADD COLUMN deactivated_at timestamp")
    write_classification("students:\n  id: public\n  name: public\n  status: public\n  deactivated_at: financial\n")
  end

  def teardown
    ArchivedResources.constants.each { |name| ArchivedResources.send(:remove_const, name) }
    Resource.reset!
    Lucid::Backoffice::Diagnostics.reset!
    super
  end

  def build(column: :deactivated_at, label: "Deactivated", &block)
    Class.new(Resource) do
      table :students
      archived(column, label: label) if column
      class_eval(&block) if block
    end
  end

  def list(resource: build, **options)
    Records.list(schema: "public", table: "students", resource: resource, **options)
  end

  def names(page) = page.rows.map { |row| cell(row, "name").value }

  def seed
    insert_student(name: "Ativa 1")
    insert_student(name: "Ativa 2")
    insert_student(name: "Velha 1", deactivated_at: "2026-01-01 10:00:00")
    insert_student(name: "Velha 2", deactivated_at: "2026-02-01 10:00:00")
  end

  def test_declaration_stores_column_and_label_as_strings
    # arrange
    resource = build

    # act
    declared = resource.archived

    # assert
    assert_equal({ column: "deactivated_at", label: "Deactivated" }, declared)
    assert_equal "deactivated_at", resource.archived_column
    assert_equal "Deactivated", resource.archived_label
    assert resource.archived?
  end

  def test_declaration_accepts_a_string_column_and_symbol_label
    # arrange
    resource = build(column: "deactivated_at", label: :Closed)

    # act
    declared = resource.archived

    # assert
    assert_equal({ column: "deactivated_at", label: "Closed" }, declared)
  end

  def test_without_declaration_readers_are_nil_and_not_archived
    # arrange
    resource = build(column: nil)

    # act
    readers = [resource.archived, resource.archived_column, resource.archived_label, resource.archived?]

    # assert
    assert_equal [nil, nil, nil, false], readers
  end

  def test_blank_labels_are_a_configuration_conflict
    # arrange
    labels = [nil, "", "   "]

    # act
    errors = labels.map { |label| assert_raises(Conflict) { build(label: label) } }

    # assert
    errors.each { |error| assert_includes error.message, "archived needs a label" }
  end

  def test_declaration_is_per_resource
    # arrange
    archived = build
    plain = Class.new(Resource) { table :guardians }

    # act
    flags = [archived.archived?, plain.archived?]

    # assert
    assert_equal [true, false], flags
  end

  def test_list_hides_archived_records_by_default
    # arrange
    seed

    # act
    page = list

    # assert
    assert_equal ["Ativa 1", "Ativa 2"], names(page).sort
    assert_equal 2, page.total
    assert_equal [false, false], page.archived_flags
  end

  def test_list_with_include_archived_shows_everything_and_flags_the_archived_rows
    # arrange
    seed

    # act
    page = list(include_archived: true)
    flags = page.rows.each_index.to_h { |index| [cell(page.rows[index], "name").value, page.archived_at?(index)] }

    # assert
    assert_equal 4, page.total
    assert_equal({ "Ativa 1" => false, "Ativa 2" => false, "Velha 1" => true, "Velha 2" => true }, flags)
  end

  def test_archived_count_is_the_number_of_hidden_records
    # arrange
    seed

    # act
    hidden = list
    shown = list(include_archived: true)

    # assert
    assert_equal 2, hidden.archived_count
    assert_equal 2, shown.archived_count
  end

  def test_archived_count_follows_search_and_filters
    # arrange
    seed
    insert_student(name: "Velha 3", status: "inactive", deactivated_at: "2026-03-01 10:00:00")
    query = Records::Query.new(search: "Velha")
    filtered = Records::Query.new(filters: { "status" => "inactive" })

    # act
    searched = list(query: query)
    narrowed = list(query: filtered)

    # assert
    assert_equal 3, searched.archived_count
    assert_equal 0, searched.total
    assert_equal 1, narrowed.archived_count
    assert_equal 0, narrowed.total
  end

  def test_search_hides_archived_matches_unless_included
    # arrange
    seed
    query = Records::Query.new(search: "1")

    # act
    hidden = list(query: query)
    shown = list(query: query, include_archived: true)

    # assert
    assert_equal ["Ativa 1"], names(hidden)
    assert_equal ["Ativa 1", "Velha 1"], names(shown).sort
  end

  def test_total_and_pagination_respect_the_toggle
    # arrange
    configure_minimal { |config| config.page_size = 2 }
    write_classification("students:\n  id: public\n  name: public\n  deactivated_at: financial\n")
    5.times { |n| insert_student(name: "Ativa #{n}") }
    3.times { |n| insert_student(name: "Velha #{n}", deactivated_at: "2026-01-01 10:00:00") }

    # act
    hidden = list
    shown = list(include_archived: true)
    last = list(include_archived: true, page: 4)

    # assert
    assert_equal [5, 3], [hidden.total, hidden.pages]
    assert_equal [8, 4], [shown.total, shown.pages]
    assert_equal 2, last.rows.size
    assert_equal [false, false], hidden.rows.each_index.map { |index| hidden.archived_at?(index) }
  end

  def test_sorting_keeps_the_flags_aligned_with_the_rows
    # arrange
    seed
    query = Records::Query.new(sort: "name", dir: "desc")

    # act
    page = list(query: query, include_archived: true)
    pairs = page.rows.each_index.map { |index| [cell(page.rows[index], "name").value, page.archived_at?(index)] }

    # assert
    assert_equal [["Velha 2", true], ["Velha 1", true], ["Ativa 2", false], ["Ativa 1", false]], pairs
  end

  def test_masked_archived_column_does_not_leak_its_value
    # arrange
    seed
    write_classification("students:\n  id: public\n  name: public\n")

    # act
    page = list(include_archived: true)
    serialized = page.rows.flatten.map { |entry| entry.value.to_s }.join(" ")

    # assert
    assert_equal 2, page.archived_flags.count(true)
    refute_includes serialized, "2026-01-01"
    refute_includes serialized, "2026-02-01"
    refute_includes page.rows.first.map { |entry| entry.column.name }, Records::ARCHIVED_FLAG
  end

  def test_hidden_archived_column_does_not_leak_its_value_but_still_filters
    # arrange
    seed
    resource = build { hide :deactivated_at }

    # act
    hidden = list(resource: resource)
    shown = list(resource: resource, include_archived: true)

    # assert
    refute_includes hidden.columns.map(&:name), "deactivated_at"
    refute_includes shown.columns.map(&:name), "deactivated_at"
    assert_equal 2, hidden.total
    assert_equal 4, shown.total
    assert_equal [true, true], shown.archived_flags.select { |flag| flag }
  end

  def test_without_declaration_list_is_unchanged
    # arrange
    seed
    plain = build(column: nil)

    # act
    page = list(resource: plain)
    without_resource = Records.list(schema: "public", table: "students")

    # assert
    assert_equal 4, page.total
    assert_equal 4, without_resource.total
    assert_equal [false, false, false, false], page.archived_flags
    assert_equal 0, page.archived_count
    refute page.archived_at?(0)
  end

  def test_page_defaults_for_archived_attributes
    # arrange and act
    page = Records::Page.new(columns: [], rows: [], page: 1, pages: 1, total: 0, ignored_filters: [])

    # assert
    assert_equal [], page.archived_flags
    assert_equal 0, page.archived_count
    refute page.archived_at?(3)
  end

  def test_missing_archived_column_is_a_configuration_conflict_at_runtime
    # arrange
    resource = build(column: :gone_at)

    # act
    error = assert_raises(Conflict) { list(resource: resource) }

    # assert
    assert_includes error.message, "gone_at"
    assert_includes error.message, "students"
  end

  def test_only_is_null_and_is_not_null_are_asked_of_the_archived_column
    # arrange
    seed

    # act
    statements = capture_sql { list(include_archived: true) }
    touching = statements.grep(/deactivated_at/)

    # assert
    refute_empty touching
    touching.each { |sql| assert_match(/deactivated_at"? IS (NOT )?NULL/i, sql) }
  end

  def test_diagnostics_reports_a_missing_archived_column_with_a_suggestion
    # arrange
    build(column: :deactivated_att)
    ArchivedResources.const_set(:Students, Resource.for("students"))

    # act
    problems = Lucid::Backoffice::Diagnostics.check

    # assert
    assert_equal 1, problems.size
    assert_equal :name, problems.first.kind
    assert_match(/archived :deactivated_att/, problems.first.subject)
    assert_equal "column not found in students", problems.first.message
  end

  def test_diagnostics_is_silent_for_an_existing_archived_column
    # arrange
    build
    ArchivedResources.const_set(:Students, Resource.for("students"))

    # act
    problems = Lucid::Backoffice::Diagnostics.check

    # assert
    assert_empty problems
  end
end
