require "data_helper"

class RecordsTest < DataTest
  Records = Lucid::Backoffice::Records

  def teardown
    I18n.backend.reload!
    super
  end

  def list(**options)
    Records.list(schema: "public", table: "students", **options)
  end

  def find(id, **options)
    Records.find(schema: "public", table: "students", id: id, **options)
  end

  def test_unknown_table_is_not_found
    # arrange
    configure_minimal

    # act
    error = assert_raises(Records::NotFound) { Records.list(schema: "public", table: "nope") }

    # assert
    assert_kind_of Lucid::Backoffice::Error, error
  end

  def test_malicious_and_internal_table_names_are_not_found_without_sql_using_the_name
    # arrange
    configure_minimal
    names = ["users;drop", "pg_shadow", "schema_migrations", "students; DROP TABLE students", "public.students\"", "../students"]

    # act
    statements = capture_sql do
      names.each { |name| assert_raises(Records::NotFound, name) { Records.list(schema: "public", table: name) } }
    end

    # assert
    assert_empty statements.grep(/users;drop|pg_shadow|schema_migrations|DROP TABLE|\.\.\//i)
    assert_empty statements.grep(/\ASELECT .* FROM "?public"?\."?(users|pg_shadow|schema_migrations)/i)
    assert_equal 1, connection.select_value("SELECT COUNT(*) FROM information_schema.tables WHERE table_name = 'students'").to_i
  end

  def test_find_in_a_table_outside_the_catalog_is_not_found
    # arrange
    configure_minimal

    # act
    statements = capture_sql { assert_raises(Records::NotFound) { Records.find(schema: "public", table: "pg_shadow", id: 1) } }

    # assert
    assert_empty statements.grep(/pg_shadow/)
  end

  def test_hidden_table_is_not_found
    # arrange
    configure_minimal { |config| config.hidden_tables = ["students"] }

    # act and assert
    assert_raises(Records::NotFound) { list }
  end

  def test_unclassified_columns_are_masked
    # arrange
    configure_minimal
    insert_student(born_on: "2020-01-02", score: 7, active: true, notes: "x" * 41, status: nil)

    # act
    row = list.rows.first

    # assert
    assert_equal "•••••", cell(row, "cpf").value
    assert_equal "•••••", cell(row, "name").value
    assert_equal "—", cell(row, "status").value
    assert_equal "••/••/••••", cell(row, "born_on").value
    assert_equal "•••", cell(row, "score").value
    assert_equal "•••", cell(row, "active").value
    assert_equal "[texto, 41 caracteres]", cell(row, "notes").value
    assert row.reject { |entry| entry.column.category == "public" }.all?(&:masked)
  end

  def test_long_string_column_is_masked_without_its_length
    # arrange
    configure_minimal
    insert_student(name: "x" * 60)

    # act
    row = list.rows.first

    # assert
    assert_equal "•••••", cell(row, "name").value
  end

  def test_public_columns_are_in_the_clear
    # arrange
    configure_minimal
    insert_student(guardian_id: 9, owner_type: "Guardian")

    # act
    row = list.rows.first

    # assert
    assert_equal 9, cell(row, "guardian_id").value
    assert_equal "Guardian", cell(row, "owner_type").value
    assert_kind_of Integer, cell(row, "id").value
    refute cell(row, "id").masked
    refute cell(row, "guardian_id").masked
  end

  def test_secret_columns_are_not_returned_even_revealed
    # arrange
    configure_minimal
    insert_student
    connection.execute("UPDATE public.students SET password_digest = 'abc', api_token = 'tok'")

    # act
    page = list(revealed: Lucid::Backoffice.configuration.categories)

    # assert
    assert_empty page.columns.map(&:name).grep(SECRET_PATTERN)
    assert_empty page.rows.first.map { |entry| entry.value.to_s }.grep(/\A(abc|tok)\z/)
  end

  def test_reveal_opens_only_the_chosen_category
    # arrange
    write_classification("students:\n  email: contact\n  cpf: documents\n")
    insert_student

    # act
    row = list(revealed: ["contact"]).rows.first

    # assert
    assert_equal "maria@example.com", cell(row, "email").value
    refute cell(row, "email").masked
    assert_equal "•••••", cell(row, "cpf").value
    assert cell(row, "cpf").masked
    assert_equal "•••••", cell(row, "name").value
  end

  def test_filter_by_id_applies
    # arrange
    configure_minimal
    3.times { insert_student }
    target = connection.select_value("SELECT id FROM public.students ORDER BY id OFFSET 1 LIMIT 1")

    # act
    page = list(filters: { "id" => target.to_s })

    # assert
    assert_equal [target], page.rows.map { |row| cell(row, "id").value }
    assert_equal 1, page.total
    assert_empty page.ignored_filters
  end

  def test_filter_by_foreign_key_applies
    # arrange
    configure_minimal
    insert_student(guardian_id: 1)
    insert_student(guardian_id: 2)
    insert_student(guardian_id: 2)

    # act
    page = list(filters: { guardian_id: 2 })

    # assert
    assert_equal 2, page.total
    assert_equal [2, 2], page.rows.map { |row| cell(row, "guardian_id").value }
  end

  def test_filter_by_masked_column_is_ignored
    # arrange
    configure_minimal
    insert_student(name: "Maria")
    insert_student(name: "Joao")

    # act
    statements = capture_sql { @page = list(filters: { "name" => "Maria", "cpf" => "111" }) }

    # assert
    assert_equal 2, @page.total
    assert_equal %w[name cpf], @page.ignored_filters
    assert_empty statements.grep_v(/information_schema/).grep(/WHERE/i)
  end

  def test_filter_with_a_non_integer_value_is_ignored
    # arrange
    configure_minimal
    insert_student

    # act
    statements = capture_sql { @page = list(filters: { "id" => "1 OR 1=1", "guardian_id" => "abc" }) }

    # assert
    assert_equal 1, @page.total
    assert_equal %w[id guardian_id], @page.ignored_filters
    assert_empty statements.grep_v(/information_schema/).grep(/OR 1=1|WHERE/i)
  end

  def test_filter_on_an_unknown_column_is_ignored
    # arrange
    configure_minimal
    insert_student

    # act
    page = list(filters: { "ghost_id" => "1", "password_digest" => "1" })

    # assert
    assert_equal 1, page.total
    assert_equal %w[ghost_id password_digest], page.ignored_filters
  end

  def test_paginates_sixty_rows_in_three_pages
    # arrange
    configure_minimal { |config| config.page_size = 25 }
    connection.execute("INSERT INTO public.students (name) SELECT 'n' || g FROM generate_series(1, 60) g")

    # act
    pages = (1..3).map { |number| list(page: number) }

    # assert
    assert_equal [25, 25, 10], pages.map { |page| page.rows.size }
    assert_equal [3, 3, 3], pages.map(&:pages)
    assert_equal [60, 60, 60], pages.map(&:total)
    ids = pages.flat_map { |page| page.rows.map { |row| cell(row, "id").value } }
    assert_equal ids.sort, ids
    assert_equal 60, ids.uniq.size
  end

  def test_page_below_one_is_the_first_page
    # arrange
    configure_minimal
    insert_student

    # act
    page = list(page: 0)

    # assert
    assert_equal 1, page.page
    assert_equal 1, page.rows.size
  end

  def test_empty_table_has_one_page
    # arrange
    configure_minimal

    # act
    page = list

    # assert
    assert_equal 1, page.pages
    assert_equal 0, page.total
    assert_empty page.rows
  end

  def test_list_issues_only_reads_and_never_mentions_secret_columns
    # arrange
    configure_minimal
    insert_student

    # act
    statements = capture_sql { list(filters: { "id" => "1" }, revealed: ["contact"]) }.reject { |sql| sql.match?(/information_schema/) }

    # assert
    refute_empty statements
    assert statements.all? { |sql| sql.match?(/\A\s*SELECT\b/i) }, statements.inspect
    assert_empty statements.grep(WRITE_PATTERN)
    assert_empty statements.grep(SECRET_PATTERN)
  end

  def test_list_never_orders_by_a_masked_column
    # arrange
    configure_minimal
    insert_student

    # act
    statements = capture_sql { list }

    # assert
    orders = statements.grep(/ORDER BY/).map { |sql| sql[/ORDER BY.*?(LIMIT|\z)/m] }
    assert_equal 1, orders.grep(/ORDER BY "id"/).size
    assert_empty orders.grep(/"(cpf|name|email|status|notes)"/)
  end

  def test_find_returns_masked_cells
    # arrange
    configure_minimal
    insert_student
    id = connection.select_value("SELECT id FROM public.students").to_i

    # act
    row = find(id)

    # assert
    assert_equal id, cell(row, "id").value
    assert_equal "•••••", cell(row, "cpf").value
    assert cell(row, "cpf").masked
    assert_empty row.map { |entry| entry.column.name }.grep(SECRET_PATTERN)
  end

  def test_find_reveals_only_the_chosen_category
    # arrange
    write_classification("students:\n  email: contact\n")
    insert_student
    id = connection.select_value("SELECT id FROM public.students").to_i

    # act
    row = find(id.to_s, revealed: ["contact"])

    # assert
    assert_equal "maria@example.com", cell(row, "email").value
    assert_equal "•••••", cell(row, "name").value
  end

  def test_find_with_a_missing_or_non_integer_id_is_not_found
    # arrange
    configure_minimal
    insert_student

    # act
    statements = capture_sql do
      [0, 999_999, "abc", "1 OR 1=1", "1; DROP TABLE students", nil, ""].each do |id|
        assert_raises(Records::NotFound, id.inspect) { find(id) }
      end
    end

    # assert
    assert_empty statements.grep(/OR 1=1|DROP TABLE/)
  end

  def test_find_is_read_only_and_never_orders_by_masked_columns
    # arrange
    configure_minimal
    insert_student
    id = connection.select_value("SELECT id FROM public.students").to_i

    # act
    statements = capture_sql { find(id) }.reject { |sql| sql.match?(/information_schema/) }

    # assert
    assert statements.all? { |sql| sql.match?(/\A\s*SELECT\b/i) }
    assert_empty statements.grep(WRITE_PATTERN)
    assert_empty statements.grep(SECRET_PATTERN)
    assert_empty statements.grep(/ORDER BY "(cpf|name|email)"/)
  end

  def test_find_in_a_table_without_id_is_not_found
    # arrange
    configure_minimal
    connection.execute("CREATE TABLE public.bo_no_id (label varchar)")

    # act
    error = assert_raises(Records::NotFound) { Records.find(schema: "public", table: "bo_no_id", id: 1) }
    connection.execute("DROP TABLE public.bo_no_id")

    # assert
    assert_kind_of Lucid::Backoffice::Error, error
  end

  def test_resource_shapes_the_visible_columns
    # arrange
    configure_minimal
    insert_student
    resource = Class.new(Lucid::Backoffice::Resource) do
      table :students
      columns :name, :id
    end

    # act
    page = list(resource: resource)

    # assert
    assert_equal %w[name id], page.columns.map(&:name)
    assert_equal 2, page.rows.first.size
  end

  def ids(page) = page.rows.map { |row| cell(row, "id").value }

  def query(**options) = Records::Query.new(**options)

  def test_filter_by_a_public_text_column_returns_only_matching_rows
    # arrange
    write_classification("students:\n  status: public\n")
    insert_student(status: "teacher")
    insert_student(status: "director")
    insert_student(status: "teacher")

    # act
    page = list(query: query(filters: { "status" => "teacher" }))

    # assert
    assert_equal 2, page.total
    assert_equal %w[teacher teacher], page.rows.map { |row| cell(row, "status").value }
    assert_empty page.ignored_filters
  end

  def test_filter_by_a_masked_column_is_ignored_and_not_used_in_sql
    # arrange
    configure_minimal
    insert_student(email: "a@x.test")
    insert_student(email: "b@x.test")

    # act
    statements = capture_sql { @page = list(query: query(filters: { "email" => "a@x.test" })) }

    # assert
    assert_equal 2, @page.total
    assert_equal %w[email], @page.ignored_filters
    assert_empty statements.grep_v(/information_schema/).grep(/a@x\.test|WHERE/i)
  end

  def test_filter_by_a_revealed_column_applies
    # arrange
    write_classification("students:\n  email: contact\n")
    insert_student(email: "a@x.test")
    insert_student(email: "b@x.test")

    # act
    page = list(query: query(filters: { "email" => "a@x.test" }), revealed: ["contact"])

    # assert
    assert_equal 1, page.total
    assert_empty page.ignored_filters
  end

  def test_search_is_case_insensitive_over_revealed_columns
    # arrange
    write_classification("students:\n  name: contact\n  email: contact\n")
    insert_student(name: "Maria Silva", email: "x@x.test")
    insert_student(name: "Joao", email: "MARIA@x.test")
    insert_student(name: "Pedro", email: "p@x.test")

    # act
    page = list(query: query(search: "maria"), revealed: ["contact"])

    # assert
    assert_equal 2, page.total
    assert_equal [1, 2], ids(page)
  end

  def test_search_does_not_cover_masked_columns_that_were_not_revealed
    # arrange
    write_classification("students:\n  name: contact\n  email: documents\n")
    insert_student(name: "Maria", email: "zed@x.test")
    insert_student(name: "Joao", email: "maria@x.test")

    # act
    page = list(query: query(search: "maria"), revealed: ["contact"])
    nothing = list(query: query(search: "zed"), revealed: ["contact"])

    # assert
    assert_equal [1], ids(page)
    assert_equal 0, nothing.total
  end

  def test_search_without_any_usable_column_matches_nothing
    # arrange
    configure_minimal
    insert_student(name: "Maria")

    # act
    page = list(query: query(search: "maria"))

    # assert
    assert_equal 0, page.total
    assert_empty page.rows
  end

  def test_search_treats_like_wildcards_literally
    # arrange
    write_classification("students:\n  name: contact\n")
    insert_student(name: "100% real")
    insert_student(name: "1000 real")
    insert_student(name: "a_b")
    insert_student(name: "axb")

    # act
    percent = list(query: query(search: "100%"), revealed: ["contact"])
    underscore = list(query: query(search: "a_b"), revealed: ["contact"])

    # assert
    assert_equal [1], ids(percent)
    assert_equal [3], ids(underscore)
  end

  def test_search_with_a_resource_covers_only_its_declared_columns
    # arrange
    write_classification("students:\n  name: contact\n  email: contact\n")
    insert_student(name: "Maria", email: "x@x.test")
    insert_student(name: "Joao", email: "maria@x.test")
    resource = Class.new(Lucid::Backoffice::Resource) do
      table :students
      search :email
    end

    # act
    page = list(query: query(search: "maria"), revealed: ["contact"], resource: resource)

    # assert
    assert_equal [2], ids(page)
  end

  def test_search_never_uses_hidden_columns
    # arrange
    configure_minimal
    insert_student
    connection.execute("UPDATE public.students SET password_digest = 'zzz', api_token = 'zzz'")

    # act
    page = list(query: query(search: "zzz"), revealed: Lucid::Backoffice.configuration.categories)

    # assert
    assert_equal 0, page.total
  end

  def test_search_and_filter_combine
    # arrange
    write_classification("students:\n  name: contact\n  status: public\n")
    insert_student(name: "Maria", status: "teacher")
    insert_student(name: "Maria", status: "director")

    # act
    page = list(query: query(search: "maria", filters: { "status" => "director" }), revealed: ["contact"])

    # assert
    assert_equal [2], ids(page)
  end

  def test_sort_by_a_visible_column_orders_ascending_and_descending
    # arrange
    write_classification("students:\n  status: public\n")
    insert_student(status: "b")
    insert_student(status: "c")
    insert_student(status: "a")

    # act
    asc = list(query: query(sort: "status", dir: "asc"))
    desc = list(query: query(sort: "status", dir: "desc"))

    # assert
    assert_equal [3, 1, 2], ids(asc)
    assert_equal [2, 1, 3], ids(desc)
    assert_empty asc.ignored_filters
  end

  def test_sort_by_a_revealed_column_applies
    # arrange
    write_classification("students:\n  name: contact\n")
    insert_student(name: "b")
    insert_student(name: "a")

    # act
    page = list(query: query(sort: "name"), revealed: ["contact"])

    # assert
    assert_equal [2, 1], ids(page)
  end

  def test_sort_by_a_masked_column_is_ignored_and_reported
    # arrange
    configure_minimal
    insert_student(name: "b")
    insert_student(name: "a")

    # act
    statements = capture_sql { @page = list(query: query(sort: "name", dir: "desc")) }

    # assert
    assert_equal [1, 2], ids(@page)
    assert_equal %w[name], @page.ignored_filters
    assert_empty statements.grep(/ORDER BY.*"name"/)
  end

  def test_sort_by_an_unknown_or_hidden_column_is_ignored
    # arrange
    configure_minimal
    insert_student

    # act
    unknown = list(query: query(sort: "ghost"))
    hidden = list(query: query(sort: "password_digest"))

    # assert
    assert_equal %w[ghost], unknown.ignored_filters
    assert_equal %w[password_digest], hidden.ignored_filters
  end

  def test_sort_direction_defaults_to_ascending_when_invalid
    # arrange
    write_classification("students:\n  status: public\n")
    insert_student(status: "b")
    insert_student(status: "a")

    # act
    page = list(query: query(sort: "status", dir: "sideways; DROP TABLE students"))

    # assert
    assert_equal [2, 1], ids(page)
  end

  def test_sort_breaks_ties_by_id
    # arrange
    write_classification("students:\n  status: public\n")
    3.times { insert_student(status: "same") }

    # act
    page = list(query: query(sort: "status", dir: "desc"))

    # assert
    assert_equal [1, 2, 3], ids(page)
  end

  def test_no_sql_names_a_hidden_or_unrevealed_masked_column_in_where_or_order_by
    # arrange
    write_classification("students:\n  status: public\n  email: contact\n")
    insert_student
    criteria = query(filters: { "password_digest" => "x", "api_token" => "x", "cpf" => "1", "email" => "m", "status" => "active" },
                     search: "maria", sort: "cpf")

    # act
    statements = capture_sql { list(query: criteria) }.reject { |sql| sql.match?(/information_schema/) }
    clauses = statements.flat_map { |sql| sql.scan(/\b(?:WHERE|ORDER BY)\b.*?(?=\bLIMIT\b|\z)/mi) }

    # assert
    refute_empty clauses
    assert_empty clauses.grep(SECRET_PATTERN)
    assert_empty clauses.grep(/"(cpf|name|email|notes)"/)
  end

  def test_no_sql_names_a_hidden_column_even_when_everything_is_revealed
    # arrange
    configure_minimal
    insert_student
    criteria = query(filters: { "password_digest" => "x", "otp_secret" => "x" }, search: "maria", sort: "encrypted_phone")

    # act
    statements = capture_sql { list(query: criteria, revealed: Lucid::Backoffice.configuration.categories) }
    clauses = statements.flat_map { |sql| sql.scan(/\b(?:WHERE|ORDER BY)\b.*?(?=\bLIMIT\b|\z)/mi) }

    # assert
    assert_empty clauses.grep(SECRET_PATTERN)
  end

  def test_filters_argument_and_query_filters_are_merged
    # arrange
    write_classification("students:\n  status: public\n")
    insert_student(guardian_id: 1, status: "a")
    insert_student(guardian_id: 2, status: "a")
    insert_student(guardian_id: 2, status: "b")

    # act
    page = list(filters: { "guardian_id" => "2" }, query: query(filters: { "status" => "a" }))

    # assert
    assert_equal [2], ids(page)
  end

  def test_foreign_key_cell_carries_a_link_to_the_target
    # arrange
    configure_minimal
    insert_student(guardian_id: 9)

    # act
    row = list.rows.first

    # assert
    assert_equal({ table: "guardians", id: 9 }, cell(row, "guardian_id").link)
    assert_nil cell(row, "id").link
    assert_nil cell(row, "owner_type").link
  end

  def test_foreign_key_link_is_also_present_on_the_record
    # arrange
    configure_minimal
    insert_student(guardian_id: 9)

    # act
    link = cell(find(1), "guardian_id").link

    # assert
    assert_equal({ table: "guardians", id: 9 }, link)
  end

  def test_null_foreign_key_has_no_link
    # arrange
    configure_minimal
    insert_student(guardian_id: nil)

    # act
    row = list.rows.first

    # assert
    assert_nil cell(row, "guardian_id").link
  end

  def test_masked_foreign_key_has_no_link
    # arrange
    configure_minimal
    write_classification("students:\n  mentor_ref: contact\n")
    connection.execute("ALTER TABLE public.students ADD COLUMN mentor_ref bigint")
    connection.execute("ALTER TABLE public.students ADD CONSTRAINT fk_mentor FOREIGN KEY (mentor_ref) REFERENCES public.guardians (id)")
    connection.execute("INSERT INTO public.guardians (id, name) VALUES (9, 'g')")
    insert_student(mentor_ref: 9)

    # act
    row = list.rows.first

    # assert
    assert cell(row, "mentor_ref").masked
    assert_nil cell(row, "mentor_ref").link
  end

  def test_revealed_foreign_key_has_a_link
    # arrange
    write_classification("students:\n  mentor_ref: contact\n")
    connection.execute("ALTER TABLE public.students ADD COLUMN mentor_ref bigint")
    connection.execute("ALTER TABLE public.students ADD CONSTRAINT fk_mentor FOREIGN KEY (mentor_ref) REFERENCES public.guardians (id)")
    connection.execute("INSERT INTO public.guardians (id, name) VALUES (9, 'g')")
    insert_student(mentor_ref: 9)

    # act
    row = list(revealed: ["contact"]).rows.first

    # assert
    assert_equal({ table: "guardians", id: 9 }, cell(row, "mentor_ref").link)
  end

  def test_related_counts_rows_pointing_at_the_record
    # arrange
    configure_minimal
    connection.execute("INSERT INTO public.guardians (id, name) VALUES (1, 'a'), (2, 'b')")
    connection.execute("ALTER TABLE public.students ADD CONSTRAINT fk_guardian FOREIGN KEY (guardian_id) REFERENCES public.guardians (id)")
    insert_student(guardian_id: 1)
    insert_student(guardian_id: 1)
    insert_student(guardian_id: 2)

    # act
    related = Records.related(schema: "public", table: "guardians", id: 1)

    # assert
    assert_equal [Records::Related.new(table: "students", column: "guardian_id", count: 2)], related
  end

  def test_related_omits_tables_with_zero_rows
    # arrange
    configure_minimal
    connection.execute("INSERT INTO public.guardians (id, name) VALUES (1, 'a'), (2, 'b')")
    connection.execute("ALTER TABLE public.students ADD CONSTRAINT fk_guardian FOREIGN KEY (guardian_id) REFERENCES public.guardians (id)")
    insert_student(guardian_id: 1)

    # act
    related = Records.related(schema: "public", table: "guardians", id: 2)

    # assert
    assert_empty related
  end

  class EnumStudent < ActiveRecord::Base
    self.table_name = "students"
    enum :score, { low: 1, high: 2 }
  end

  def test_public_enum_column_shows_the_label_in_list_and_find
    # arrange
    write_classification("students:\n  score: public\n")
    insert_student(score: 2)

    # act
    listed = cell(list.rows.first, "score")
    found = cell(find(1), "score")

    # assert
    assert_equal ":high", listed.value
    assert_equal ":high", found.value
    refute listed.masked
    refute found.masked
  end

  def test_public_enum_column_with_an_unmapped_value_keeps_the_raw_value
    # arrange
    write_classification("students:\n  score: public\n")
    insert_student(score: 9)

    # act
    row = list.rows.first

    # assert
    assert_equal 9, cell(row, "score").value
  end

  def test_masked_enum_column_does_not_show_the_label
    # arrange
    configure_minimal
    insert_student(score: 2)

    # act
    listed = cell(list.rows.first, "score")
    found = cell(find(1), "score")

    # assert
    assert listed.masked
    assert found.masked
    assert_equal "•••", listed.value
    assert_equal "•••", found.value
  end

  def test_revealed_enum_column_shows_the_label
    # arrange
    write_classification("students:\n  score: contact\n")
    insert_student(score: 1)

    # act
    row = list(revealed: ["contact"]).rows.first

    # assert
    assert_equal ":low", cell(row, "score").value
  end

  def test_table_without_a_model_keeps_the_raw_value
    # arrange
    write_classification("guardians:\n  status: public\n")
    connection.execute("INSERT INTO public.guardians (id, status) VALUES (1, 'low')")

    # act
    page = Records.list(schema: "public", table: "guardians")
    record = Records.find(schema: "public", table: "guardians", id: 1)

    # assert
    assert_equal "low", cell(page.rows.first, "status").value
    assert_equal "low", cell(record, "status").value
  end

  def test_related_with_a_non_numeric_id_is_empty
    # arrange
    configure_minimal

    # act
    related = Records.related(schema: "public", table: "guardians", id: "1;drop")

    # assert
    assert_empty related
  end

  SIGNAL_TONES = { low: :warn, high: :ok }.freeze
  SIGNAL_VALUES = { 1 => "low", 2 => "high" }.freeze

  def signal_resource(**options)
    tones = options.delete(:tones) { SIGNAL_TONES }
    Class.new(Lucid::Backoffice::Resource) do
      table :students
      column :score, :signal, tones: tones, values: SIGNAL_VALUES, **options
    end
  end

  def test_signal_cell_carries_key_tone_pulse_and_label
    # arrange
    write_classification("students:\n  score: public\n")
    insert_student(score: 2)
    resource = signal_resource(pulse: %i[high], label: ->(key) { "Rotulo #{key}" })

    # act
    listed = cell(list(resource: resource).rows.first, "score")
    found = cell(find(1, resource: resource), "score")

    # assert
    expected = { key: "high", tone: :ok, pulse: true, label: "Rotulo high" }
    assert_equal expected, listed.signal.to_h
    assert_equal expected, found.signal.to_h
  end

  def test_signal_cell_without_pulse_does_not_pulse
    # arrange
    write_classification("students:\n  score: public\n")
    insert_student(score: 1)
    resource = signal_resource(pulse: %i[high])

    # act
    signal = cell(list(resource: resource).rows.first, "score").signal

    # assert
    assert_equal "low", signal.to_h[:key]
    assert_equal :warn, signal.to_h[:tone]
    assert_equal false, signal.to_h[:pulse]
  end

  def test_signal_label_comes_from_i18n_by_table_column_and_key
    # arrange
    write_classification("students:\n  score: public\n")
    insert_student(score: 2)
    I18n.backend.store_translations(:en, lucid_backoffice: { values: { students: { score: { high: "Alta" } } } })

    # act
    signal = cell(list(resource: signal_resource).rows.first, "score").signal

    # assert
    assert_equal "Alta", signal.to_h[:label]
  end

  def test_signal_label_without_translation_and_without_label_is_the_colon_key
    # arrange
    write_classification("students:\n  score: public\n")
    insert_student(score: 1)

    # act
    signal = cell(list(resource: signal_resource).rows.first, "score").signal

    # assert
    assert_equal ":low", signal.to_h[:label]
  end

  def test_signal_cell_is_nil_when_masked
    # arrange
    configure_minimal
    insert_student(score: 2)
    resource = signal_resource

    # act
    listed = cell(list(resource: resource).rows.first, "score")
    found = cell(find(1, resource: resource), "score")

    # assert
    assert listed.masked
    assert_nil listed.signal
    assert_nil found.signal
    assert_equal "•••", listed.value
  end

  def test_signal_cell_is_present_once_the_category_is_revealed
    # arrange
    write_classification("students:\n  score: contact\n")
    insert_student(score: 2)

    # act
    signal = cell(list(resource: signal_resource, revealed: ["contact"]).rows.first, "score").signal

    # assert
    assert_equal "high", signal.to_h[:key]
  end

  def test_signal_cell_is_nil_for_an_unknown_value
    # arrange
    write_classification("students:\n  score: public\n")
    insert_student(score: 9)

    # act
    row = cell(list(resource: signal_resource).rows.first, "score")

    # assert
    assert_nil row.signal
    assert_equal 9, row.value
  end

  def test_signal_cell_is_nil_for_a_null_value
    # arrange
    write_classification("students:\n  score: public\n")
    insert_student(score: nil)

    # act
    row = cell(list(resource: signal_resource).rows.first, "score")

    # assert
    assert_nil row.signal
  end

  def test_cells_without_a_signal_declaration_have_no_signal
    # arrange
    write_classification("students:\n  score: public\n")
    insert_student(score: 2)

    # act
    row = list.rows.first

    # assert
    assert row.all? { |entry| entry.signal.nil? }
  end

  def badge_resource(**options)
    Class.new(Lucid::Backoffice::Resource) do
      table :students
      column :status, :badge, **options
    end
  end

  def test_badge_cell_uses_the_declared_tone_and_the_raw_value_as_label
    # arrange
    write_classification("students:\n  status: public\n")
    insert_student(status: "teacher")
    resource = badge_resource(tones: { teacher: :indigo })

    # act
    listed = cell(list(resource: resource).rows.first, "status")
    found = cell(find(1, resource: resource), "status")

    # assert
    expected = { key: "teacher", tone: :indigo, label: "teacher" }
    assert_equal expected, { key: listed.badge.key, tone: listed.badge.tone, label: listed.badge.label }
    assert_equal expected, { key: found.badge.key, tone: found.badge.tone, label: found.badge.label }
  end

  def test_badge_cell_without_declared_tone_uses_the_stable_tone_for_the_key
    # arrange
    write_classification("students:\n  status: public\n")
    insert_student(status: "director")

    # act
    badge = cell(list(resource: badge_resource).rows.first, "status").badge

    # assert
    assert_equal Lucid::Backoffice::Theme.tone_for("director"), badge.tone
  end

  def test_badge_label_comes_from_i18n_by_table_column_and_key
    # arrange
    write_classification("students:\n  status: public\n")
    insert_student(status: "teacher")
    I18n.backend.store_translations(:en, lucid_backoffice: { values: { students: { status: { teacher: "Professor" } } } })

    # act
    badge = cell(list(resource: badge_resource).rows.first, "status").badge

    # assert
    assert_equal "Professor", badge.label
  end

  def test_badge_label_uses_the_label_callable
    # arrange
    write_classification("students:\n  status: public\n")
    insert_student(status: "teacher")
    resource = badge_resource(label: ->(key) { "Rotulo #{key}" })

    # act
    badge = cell(list(resource: resource).rows.first, "status").badge

    # assert
    assert_equal "Rotulo teacher", badge.label
  end

  def test_badge_cell_is_nil_when_masked
    # arrange
    configure_minimal
    insert_student(status: "teacher")
    resource = badge_resource

    # act
    listed = cell(list(resource: resource).rows.first, "status")
    found = cell(find(1, resource: resource), "status")

    # assert
    assert listed.masked
    assert_nil listed.badge
    assert_nil found.badge
  end

  def test_badge_cell_is_present_once_the_category_is_revealed
    # arrange
    write_classification("students:\n  status: contact\n")
    insert_student(status: "teacher")

    # act
    badge = cell(list(resource: badge_resource, revealed: ["contact"]).rows.first, "status").badge

    # assert
    assert_equal "teacher", badge.key
  end

  def test_cells_without_a_badge_declaration_have_no_badge
    # arrange
    write_classification("students:\n  status: public\n")
    insert_student(status: "teacher")

    # act
    row = list.rows.first

    # assert
    assert row.all? { |entry| entry.badge.nil? }
  end

  def test_filter_by_the_raw_value_still_works_on_a_signal_column
    # arrange
    write_classification("students:\n  score: public\n")
    insert_student(score: 1)
    insert_student(score: 2)
    insert_student(score: 2)

    # act
    page = list(resource: signal_resource, query: query(filters: { "score" => "2" }))

    # assert
    assert_equal 2, page.total
    assert_equal %w[high high], page.rows.map { |row| cell(row, "score").signal.to_h[:key] }
    assert_empty page.ignored_filters
  end

  def classify_staff(yaml = "students:\n  name: staff\n  email: staff\n  cpf: documents\n  status: public\n")
    path = write_yaml(yaml)
    configure_minimal do |config|
      config.classification_path = path
      config.categories = %w[public staff contact documents unclassified]
    end
  end

  def test_readable_column_is_in_the_clear_without_being_revealed
    # arrange
    classify_staff
    insert_student(name: "Maria", email: "maria@x.test")

    # act
    row = list(readable: ["staff"]).rows.first

    # assert
    assert_equal "maria@x.test", cell(row, "email").value
    assert_equal "Maria", cell(row, "name").value
    refute cell(row, "email").masked
    refute cell(row, "email").revealed
  end

  def test_readable_column_in_find_is_in_the_clear_and_not_revealed
    # arrange
    classify_staff
    insert_student(email: "maria@x.test")

    # act
    row = find("1", readable: ["staff"])

    # assert
    assert_equal "maria@x.test", cell(row, "email").value
    refute cell(row, "email").revealed
  end

  def test_readable_does_not_open_other_categories
    # arrange
    classify_staff
    insert_student(cpf: "111.222.333-44")

    # act
    row = list(readable: ["staff"]).rows.first

    # assert
    assert_equal "•••••", cell(row, "cpf").value
    assert cell(row, "cpf").masked
  end

  def test_without_readable_the_column_stays_masked
    # arrange
    classify_staff
    insert_student(email: "maria@x.test")

    # act
    row = list.rows.first

    # assert
    assert_equal "•••••", cell(row, "email").value
    assert cell(row, "email").masked
  end

  def test_revealed_marks_the_cell_but_readable_does_not
    # arrange
    classify_staff("students:\n  name: staff\n  email: contact\n")
    insert_student

    # act
    row = list(readable: ["staff"], revealed: ["contact"]).rows.first

    # assert
    assert cell(row, "email").revealed
    refute cell(row, "name").revealed
  end

  def test_secret_columns_stay_hidden_with_readable
    # arrange
    classify_staff
    insert_student(password_digest: "HASH")

    # act
    row = list(readable: %w[staff contact documents]).rows.first

    # assert
    assert_nil cell(row, "password_digest")
  end

  def test_readable_column_is_filterable
    # arrange
    classify_staff
    insert_student(email: "a@x.test")
    insert_student(email: "b@x.test")

    # act
    page = list(query: query(filters: { "email" => "a@x.test" }), readable: ["staff"])

    # assert
    assert_equal [1], ids(page)
    assert_empty page.ignored_filters
  end

  def test_readable_column_is_searchable
    # arrange
    classify_staff
    insert_student(name: "Zed", email: "maria@x.test")
    insert_student(name: "Joao", email: "joao@x.test")

    # act
    page = list(query: query(search: "maria"), readable: ["staff"])

    # assert
    assert_equal [1], ids(page)
  end

  def test_readable_column_is_sortable
    # arrange
    classify_staff
    insert_student(name: "b")
    insert_student(name: "a")

    # act
    page = list(query: query(sort: "name"), readable: ["staff"])

    # assert
    assert_equal [2, 1], ids(page)
    assert_empty page.ignored_filters
  end

  def test_without_readable_search_filter_and_sort_ignore_the_column
    # arrange
    classify_staff
    insert_student(name: "Zed", email: "maria@x.test")

    # act
    searched = list(query: query(search: "maria"))
    filtered = list(query: query(filters: { "email" => "maria@x.test" }))
    sorted = list(query: query(sort: "name"))

    # assert
    assert_equal 0, searched.total
    assert_equal %w[email], filtered.ignored_filters
    assert_equal %w[name], sorted.ignored_filters
  end

  def test_readable_and_revealed_combine_in_search
    # arrange
    classify_staff("students:\n  name: staff\n  email: contact\n")
    insert_student(name: "Zed", email: "maria@x.test")
    insert_student(name: "Maria", email: "p@x.test")
    insert_student(name: "Joao", email: "j@x.test")

    # act
    page = list(query: query(search: "maria"), readable: ["staff"], revealed: ["contact"])

    # assert
    assert_equal [1, 2], ids(page)
  end

  class SharedSchemaTenancy
    def shared_schema = "bo_limit"
  end

  def reference_resource(**options)
    Class.new(Lucid::Backoffice::Resource) do
      table :students
      column :guardian_id, :reference, table: :guardians, show: :email, **options
    end
  end

  def insert_guardian(id, schema = "public", **values)
    row = { id: id, email: "g#{id}@example.com", name: "Guardian #{id}" }.merge(values)
    columns = row.keys.map { |name| connection.quote_column_name(name) }.join(", ")
    quoted = row.values.map { |value| connection.quote(value) }.join(", ")
    connection.execute("INSERT INTO #{schema}.guardians (#{columns}) VALUES (#{quoted})")
  end

  def create_shared_guardians
    connection.execute("CREATE SCHEMA bo_limit")
    connection.execute("CREATE TABLE bo_limit.guardians (id bigserial PRIMARY KEY, cpf varchar, name varchar, email varchar, status varchar)")
  end

  def test_reference_cell_shows_the_target_column_with_a_link_when_revealed
    # arrange
    write_classification("students:\n  guardian_id: public\nguardians:\n  email: public\n")
    insert_guardian(9)
    insert_student(guardian_id: 9)
    resource = reference_resource

    # act
    listed = cell(list(resource: resource).rows.first, "guardian_id")
    found = cell(find(1, resource: resource), "guardian_id")

    # assert
    [listed, found].each do |entry|
      assert_equal "g9@example.com", entry.value
      assert_equal({ table: "guardians", id: 9, shared: false }, entry.link)
      refute entry.masked
    end
  end

  def test_reference_cell_is_masked_by_the_category_of_the_target_column
    # arrange
    write_classification("students:\n  guardian_id: public\nguardians:\n  email: contact\n")
    insert_guardian(9)
    insert_student(guardian_id: 9)
    resource = reference_resource

    # act
    listed = cell(list(resource: resource).rows.first, "guardian_id")
    found = cell(find(1, resource: resource), "guardian_id")

    # assert
    [listed, found].each do |entry|
      assert entry.masked
      refute_includes entry.value.to_s, "g9@example.com"
      assert_equal({ table: "guardians", id: 9, shared: false }, entry.link)
      refute entry.revealed
    end
  end

  def test_reference_cell_shows_the_value_once_the_target_category_is_revealed
    # arrange
    write_classification("students:\n  guardian_id: public\nguardians:\n  email: contact\n")
    insert_guardian(9)
    insert_student(guardian_id: 9)
    resource = reference_resource

    # act
    listed = cell(list(resource: resource, revealed: ["contact"]).rows.first, "guardian_id")
    found = cell(find(1, resource: resource, revealed: ["contact"]), "guardian_id")

    # assert
    [listed, found].each do |entry|
      assert_equal "g9@example.com", entry.value
      refute entry.masked
      assert entry.revealed
    end
  end

  def test_reference_cell_shows_the_value_when_the_target_category_is_readable
    # arrange
    classify_staff("students:\n  guardian_id: public\nguardians:\n  email: staff\n")
    insert_guardian(9)
    insert_student(guardian_id: 9)

    # act
    entry = cell(list(resource: reference_resource, readable: ["staff"]).rows.first, "guardian_id")

    # assert
    assert_equal "g9@example.com", entry.value
    refute entry.masked
    refute entry.revealed
  end

  def test_reference_with_a_missing_target_record_keeps_the_raw_id
    # arrange
    write_classification("students:\n  guardian_id: public\nguardians:\n  email: public\n")
    insert_guardian(9)
    insert_student(guardian_id: 5)

    # act
    entry = cell(list(resource: reference_resource).rows.first, "guardian_id")

    # assert
    assert_equal 5, entry.value
    assert_equal({ table: "guardians", id: 5 }, entry.link)
  end

  def test_null_reference_has_no_link_and_no_lookup
    # arrange
    write_classification("students:\n  guardian_id: public\nguardians:\n  email: public\n")
    insert_student(guardian_id: nil)

    # act
    statements = capture_sql { @entry = cell(list(resource: reference_resource).rows.first, "guardian_id") }

    # assert
    assert_nil @entry.value
    assert_nil @entry.link
    assert_empty statements.grep(/SELECT id, "email"/)
  end

  def test_reference_runs_one_query_per_column_for_the_whole_page
    # arrange
    write_classification("students:\n  guardian_id: public\nguardians:\n  email: public\n")
    insert_guardian(1)
    insert_guardian(2)
    3.times { |index| insert_student(guardian_id: index.even? ? 1 : 2) }

    # act
    statements = capture_sql { @page = list(resource: reference_resource) }

    # assert
    assert_equal 1, statements.grep(/SELECT id, "email" FROM/).size
    assert_equal %w[g1@example.com g2@example.com g1@example.com], @page.rows.map { |row| cell(row, "guardian_id").value }
  end

  def test_reference_with_an_unknown_target_table_falls_back_to_the_foreign_key
    # arrange
    write_classification("students:\n  guardian_id: public\n")
    insert_student(guardian_id: 9)
    resource = Class.new(Lucid::Backoffice::Resource) do
      table :students
      column :guardian_id, :reference, table: :ghosts, show: :email
    end

    # act
    entry = cell(list(resource: resource).rows.first, "guardian_id")

    # assert
    assert_equal 9, entry.value
    assert_equal({ table: "guardians", id: 9 }, entry.link)
  end

  def test_reference_with_an_unknown_show_column_falls_back_to_the_foreign_key
    # arrange
    write_classification("students:\n  guardian_id: public\n")
    insert_guardian(9)
    insert_student(guardian_id: 9)
    resource = Class.new(Lucid::Backoffice::Resource) do
      table :students
      column :guardian_id, :reference, table: :guardians, show: :ghost
    end

    # act
    entry = cell(list(resource: resource).rows.first, "guardian_id")

    # assert
    assert_equal 9, entry.value
    assert_equal({ table: "guardians", id: 9 }, entry.link)
  end

  def test_shared_reference_reads_the_target_from_the_shared_schema_of_the_adapter
    # arrange
    write_classification("students:\n  guardian_id: public\nguardians:\n  email: public\n")
    create_shared_guardians
    insert_guardian(9, "bo_limit", email: "shared@example.com")
    insert_guardian(9, "public", email: "tenant@example.com")
    insert_student(guardian_id: 9)
    configure_minimal { |config| config.tenancy = SharedSchemaTenancy.new }

    # act
    entry = cell(list(resource: reference_resource(shared: true)).rows.first, "guardian_id")

    # assert
    assert_equal "shared@example.com", entry.value
    assert_equal({ table: "guardians", id: 9, shared: true }, entry.link)
  end

  def test_shared_reference_without_the_table_in_the_shared_schema_falls_back_to_the_foreign_key
    # arrange
    write_classification("students:\n  guardian_id: public\nguardians:\n  email: public\n")
    connection.execute("CREATE SCHEMA bo_limit")
    insert_guardian(9, "public")
    insert_student(guardian_id: 9)
    configure_minimal { |config| config.tenancy = SharedSchemaTenancy.new }

    # act
    entry = cell(list(resource: reference_resource(shared: true)).rows.first, "guardian_id")

    # assert
    assert_equal 9, entry.value
    assert_equal({ table: "guardians", id: 9 }, entry.link)
  end

  def test_without_a_resource_there_is_no_reference_lookup
    # arrange
    write_classification("students:\n  guardian_id: public\nguardians:\n  email: public\n")
    insert_guardian(9)
    insert_student(guardian_id: 9)

    # act
    entry = cell(list.rows.first, "guardian_id")

    # assert
    assert_equal 9, entry.value
  end
end
