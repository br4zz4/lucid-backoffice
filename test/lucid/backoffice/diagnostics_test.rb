require "dummy_app"
require "data_helper"
require "rake"
require "lucid/case"

module Resources
end

class User < ActiveRecord::Base
end

class DiagnosticsTenancy
  Tenant = Struct.new(:code)

  def tenants = [Tenant.new("diag_alfa"), Tenant.new("diag_beta")]
  def find(identifier) = tenants.find { |tenant| tenant.code == identifier }
  def identifier(tenant) = tenant.code
  def label(tenant) = tenant.code
  def health(_tenant) = nil
  def multi_tenant? = true
  def shared_schema = "public"
  def schema_for(tenant) = tenant ? tenant.code : "public"
  def with(_tenant) = yield
end

class DiagnosticsTest < DataTest
  Resource = Lucid::Backoffice::Resource
  RAKE_FILE = File.expand_path("../../../lib/tasks/lucid_backoffice.rake", __dir__)

  def setup
    super
    drop_diagnostic_tables
    Resource.reset!
    Lucid::Backoffice::Action.reset!
    Lucid::Backoffice::Diagnostics.reset!
    connection.execute("CREATE TABLE public.users (id bigserial PRIMARY KEY, email varchar, name varchar, status varchar, encrypted_password varchar)")
    connection.execute("CREATE INDEX idx_users_email ON public.users (email)")
    connection.execute("CREATE TABLE public.orders (id bigserial PRIMARY KEY, user_id bigint, status varchar, total integer)")
    connection.execute("CREATE INDEX idx_orders_total_status ON public.orders (total, status)")
    User.reset_column_information
    configure_minimal
  end

  def teardown
    drop_diagnostic_tables
    Resources.constants.each { |name| Resources.send(:remove_const, name) }
    Resource.reset!
    Lucid::Backoffice::Action.reset!
    Lucid::Backoffice::Diagnostics.reset!
    super
  end

  def drop_diagnostic_tables
    connection.execute("DROP TABLE IF EXISTS public.users CASCADE")
    connection.execute("DROP TABLE IF EXISTS public.orders CASCADE")
    %w[diag_alfa diag_beta].each { |schema| connection.execute("DROP SCHEMA IF EXISTS #{schema} CASCADE") }
  end

  def resource(name = "Users", table_name: :users, &block)
    klass = Class.new(Resource) do
      table table_name
      class_eval(&block) if block
    end
    Resources.const_set(name, klass)
  end

  def anonymous(table_name = :users, &block)
    Class.new(Resource) do
      table table_name
      class_eval(&block) if block
    end
  end

  def declare(&block) = Lucid::Backoffice.register(:app, &block)

  def problems = Lucid::Backoffice::Diagnostics.check
  def only_problem = problems.tap { |found| assert_equal 1, found.size, found.map(&:subject).inspect }.first
  def subjects = problems.map(&:subject)

  def test_check_is_empty_for_a_correct_configuration
    # arrange
    resource do
      columns :email, :name
      detail :email, :status
      hide :encrypted_password
      search :name
      filter :email
      label(from: :name) { |row| row["name"] }
    end

    # act
    found = problems

    # assert
    assert_empty found
  end

  def test_check_is_empty_without_declarations
    # arrange
    # act
    found = problems

    # assert
    assert_empty found
  end

  def test_problem_has_kind_subject_message_location_and_suggestion
    # arrange
    # act
    members = Lucid::Backoffice::Diagnostics::Problem.members

    # assert
    assert_equal %i[kind subject message location suggestion], members
  end

  def test_misspelled_column_has_a_suggestion_and_location
    # arrange
    resource { columns :emial }

    # act
    problem = only_problem

    # assert
    assert_equal :name, problem.kind
    assert_equal "Resources::Users columns :emial", problem.subject
    assert_equal "column not found in users", problem.message
    assert_equal "email", problem.suggestion
    assert_match(/diagnostics_test\.rb:\d+\z/, problem.location)
  end

  def test_column_without_a_close_name_has_no_suggestion
    # arrange
    resource { columns :zzzzzzzz }

    # act
    problem = only_problem

    # assert
    assert_nil problem.suggestion
  end

  def test_anonymous_resource_is_named_by_table_and_has_no_location
    # arrange
    anonymous { columns :emial }

    # act
    problem = only_problem

    # assert
    assert_equal "users columns :emial", problem.subject
    assert_nil problem.location
  end

  def test_each_declaration_is_checked
    # arrange
    resource do
      columns :emial
      detail :stauts
      hide :nmae
      column :emial2, :text
      search :nme
      filter :statu
      label(from: :nam) { |row| row["nam"] }
    end

    # act
    found = subjects

    # assert
    assert_includes found, "Resources::Users columns :emial"
    assert_includes found, "Resources::Users detail :stauts"
    assert_includes found, "Resources::Users hide :nmae"
    assert_includes found, "Resources::Users column :emial2"
    assert_includes found, "Resources::Users search :nme"
    assert_includes found, "Resources::Users filter :statu"
    assert_includes found, "Resources::Users label :nam"
  end

  def test_editable_and_creatable_positional_fields_are_checked
    # arrange
    resource do
      editable :emial
      creatable :nme
    end

    # act
    found = subjects

    # assert
    assert_includes found, "Resources::Users editable :emial"
    assert_includes found, "Resources::Users creatable :nme"
  end

  def test_editable_and_creatable_expose_the_declared_columns
    # arrange
    klass = resource do
      editable :email, :name
      creatable :name
    end

    # act
    # assert
    assert_equal %w[email name], klass.editable_columns.map(&:to_s)
    assert_equal %w[name], klass.creatable_columns.map(&:to_s)
  end

  def command
    Class.new(Lucid::Case::Command) do
      def self.name = "Diagnostics::Cmd"
      attributes :full_name, :contact
      act { success(resource: nil) }
    end
  end

  def test_creatable_with_a_command_does_not_check_fields_against_the_table
    # arrange
    cmd = command
    resource { creatable :full_name, :contact, with: cmd }

    # act
    found = problems

    # assert
    assert_empty found
  end

  def test_creatable_without_a_command_reports_fields_missing_from_the_table
    # arrange
    resource { creatable :full_name, :emial }

    # act
    found = problems

    # assert
    assert_equal ["Resources::Users creatable :full_name", "Resources::Users creatable :emial"], found.map(&:subject)
    assert_equal ["column not found in users"], found.map(&:message).uniq
    assert_equal "email", found.last.suggestion
  end

  def test_editable_with_a_command_does_not_check_fields_against_the_table
    # arrange
    cmd = command
    resource { editable :nome_inexistente, with: cmd }

    # act
    found = problems

    # assert
    assert_empty found
  end

  def test_editable_without_a_command_reports_fields_missing_from_the_table
    # arrange
    resource { editable :nome_inexistente }

    # act
    problem = only_problem

    # assert
    assert_equal "Resources::Users editable :nome_inexistente", problem.subject
    assert_equal "column not found in users", problem.message
  end

  def test_command_on_one_declaration_does_not_exempt_the_other
    # arrange
    cmd = command
    resource do
      editable :nome_inexistente, with: cmd
      creatable :full_name
    end

    # act
    problem = only_problem

    # assert
    assert_equal "Resources::Users creatable :full_name", problem.subject
  end

  def test_secret_columns_exist_and_are_not_reported
    # arrange
    resource do
      hide :encrypted_password
      columns :email, :encrypted_password
    end

    # act
    found = problems

    # assert
    assert_empty found
  end

  def test_missing_table_is_reported
    # arrange
    resource("Ghosts", table_name: :ghosts)

    # act
    problem = only_problem

    # assert
    assert_equal :name, problem.kind
    assert_equal "table not found", problem.message
    assert_includes problem.subject, "ghosts"
  end

  def test_association_table_and_foreign_key_are_checked
    # arrange
    resource do
      association :orders, table: :orders, foreign_key: :user_id
      association :ghosts, table: :ghosts, foreign_key: :user_id
      association :typo, table: :orders, foreign_key: :usr_id
    end

    # act
    found = problems.select { |problem| problem.kind == :name }

    # assert
    assert_equal 2, found.size
    ghosts = found.find { |problem| problem.subject.include?("association :ghosts") }
    typo = found.find { |problem| problem.subject.include?("association :typo") }
    assert_equal "table not found", ghosts.message
    assert_equal "column not found in orders", typo.message
    assert_equal "user_id", typo.suggestion
  end

  def test_reference_table_and_show_column_are_checked
    # arrange
    resource do
      column :id, :reference, table: :ghosts, show: :email
      column :name, :reference, table: :orders, show: :stauts
      column :email, :reference, table: :orders, show: :status
    end

    # act
    found = problems.select { |problem| problem.kind == :name }

    # assert
    assert_equal 2, found.size
    ghosts = found.find { |problem| problem.subject.include?("column :id reference") }
    typo = found.find { |problem| problem.subject.include?("column :name reference") }
    assert_equal "table not found", ghosts.message
    assert_includes ghosts.subject, "ghosts"
    assert_equal "column not found in orders", typo.message
    assert_equal "status", typo.suggestion
  end

  def test_registry_card_link_table_and_filter_columns_are_checked
    # arrange
    declare do |panel|
      panel.card(:mrr, label: "MRR", value: ->(_ctx) { 1 }, link: { table: :ghosts, filter: { status: "x" } })
      panel.card(:late, label: "Late", value: ->(_ctx) { 1 }, link: { table: :orders, filter: { stauts: "x" } })
    end

    # act
    found = problems.select { |problem| problem.kind == :name }

    # assert
    mrr = found.find { |problem| problem.subject.include?("mrr") }
    late = found.find { |problem| problem.subject.include?("late") }
    assert_equal "table not found", mrr.message
    assert_equal "column not found in orders", late.message
    assert_equal "status", late.suggestion
  end

  def test_resource_card_link_is_checked
    # arrange
    resource do
      card :recent, label: "Recent", value: ->(_ctx) { 1 }, link: { table: :orders, filter: { stauts: "x" } }
    end

    # act
    problem = problems.find { |found| found.kind == :name }

    # assert
    assert_includes problem.subject, "recent"
    assert_equal "column not found in orders", problem.message
  end

  def test_page_card_link_is_checked
    # arrange
    declare do |panel|
      panel.page(:billing, label: "Billing") do |page|
        page.card(:mrr, label: "MRR", value: ->(_ctx) { 1 }, link: { table: :orders, filter: { stauts: "x" } })
      end
    end

    # act
    problem = problems.find { |found| found.kind == :name }

    # assert
    assert_includes problem.subject, "mrr"
    assert_equal "column not found in orders", problem.message
    assert_equal "status", problem.suggestion
  end

  def test_card_link_with_a_path_is_not_checked
    # arrange
    declare { |panel| panel.card(:mrr, label: "MRR", value: ->(_ctx) { 1 }, link: { path: "/backoffice/anywhere" }) }

    # act
    found = problems

    # assert
    assert_empty found
  end

  def test_menu_table_must_exist
    # arrange
    declare do |panel|
      panel.menu(label: "Pedidos", table: :orders)
      panel.menu(label: "Fantasmas", table: :ghosts)
    end

    # act
    problem = only_problem

    # assert
    assert_equal :name, problem.kind
    assert_equal "table not found", problem.message
    assert_includes problem.subject, "ghosts"
    assert_match(/diagnostics_test\.rb:\d+\z/, problem.location)
  end

  def test_missing_card_partial_is_reported
    # arrange
    declare do |panel|
      panel.card(:risk, label: "Risk", partial: "backoffice/cards/risk")
      panel.card(:gone, label: "Gone", partial: "backoffice/cards/nope")
    end

    # act
    problem = only_problem

    # assert
    assert_equal :partial, problem.kind
    assert_equal "partial not found", problem.message
    assert_includes problem.subject, "gone"
  end

  def test_missing_section_partial_is_reported
    # arrange
    declare do |panel|
      panel.section(:stats, partial: "backoffice/sections/stats")
      panel.section(:nope, partial: "backoffice/sections/nope")
      panel.page(:billing, label: "Billing") { |page| page.section(:invoices, partial: "backoffice/sections/missing_invoices") }
    end

    # act
    found = problems

    # assert
    assert_equal [:partial, :partial], found.map(&:kind)
    assert_equal ["partial not found"], found.map(&:message).uniq
    assert(found.any? { |problem| problem.subject.include?("nope") })
    assert(found.any? { |problem| problem.subject.include?("invoices") })
  end

  def test_missing_string_icon_is_reported
    # arrange
    declare do |panel|
      panel.menu(label: "Pedidos", table: :orders, icon: "backoffice/icons/x")
      panel.menu(label: "Outros", table: :orders, icon: "backoffice/icons/nope")
    end

    # act
    problem = only_problem

    # assert
    assert_equal :partial, problem.kind
    assert_equal "partial not found", problem.message
  end

  def test_filter_without_an_index_is_reported
    # arrange
    resource { filter :status }

    # act
    problem = only_problem

    # assert
    assert_equal :index, problem.kind
    assert_equal "Resources::Users filter :status", problem.subject
    assert_equal "no index on users.status", problem.message
  end

  def test_filter_on_an_indexed_or_primary_key_column_is_not_reported
    # arrange
    resource do
      filter :email
      filter :id
    end

    # act
    found = problems

    # assert
    assert_empty found
  end

  def test_only_the_first_column_of_a_composite_index_counts
    # arrange
    resource("Orders", table_name: :orders) do
      filter :total
      filter :status
    end

    # act
    problem = only_problem

    # assert
    assert_equal "Resources::Orders filter :status", problem.subject
    assert_equal "no index on orders.status", problem.message
  end

  def test_search_is_not_checked_for_an_index
    # arrange
    resource { search :name }

    # act
    found = problems

    # assert
    assert_empty found
  end

  def test_association_foreign_key_without_an_index_is_reported
    # arrange
    resource { association :orders, table: :orders, foreign_key: :user_id }

    # act
    problem = only_problem

    # assert
    assert_equal :index, problem.kind
    assert_includes problem.subject, "association :orders"
    assert_equal "no index on orders.user_id", problem.message
  end

  def test_association_foreign_key_with_an_index_is_not_reported
    # arrange
    connection.execute("CREATE INDEX idx_orders_user_id ON public.orders (user_id)")
    resource { association :orders, table: :orders, foreign_key: :user_id }

    # act
    found = problems

    # assert
    assert_empty found
  end

  def test_card_link_filter_without_an_index_is_reported
    # arrange
    declare do |panel|
      panel.card(:late, label: "Late", value: ->(_ctx) { 1 }, link: { table: :orders, filter: { status: "late", total: 1 } })
    end

    # act
    problem = only_problem

    # assert
    assert_equal :index, problem.kind
    assert_includes problem.subject, "late"
    assert_equal "no index on orders.status", problem.message
  end

  def test_missing_column_is_not_also_reported_as_missing_index
    # arrange
    resource { filter :statuz }

    # act
    found = problems

    # assert
    assert_equal [:name], found.map(&:kind)
  end

  def test_multi_tenant_checks_the_shared_and_the_first_tenant_schema
    # arrange
    configure_minimal { |config| config.tenancy = DiagnosticsTenancy.new }
    connection.execute("CREATE SCHEMA diag_alfa")
    connection.execute("CREATE TABLE diag_alfa.invoices (id bigserial PRIMARY KEY, amount integer, number varchar)")
    connection.execute("CREATE INDEX idx_alfa_invoices_amount ON diag_alfa.invoices (amount)")
    resource("Invoices", table_name: :invoices) do
      columns :amount, :number
      filter :amount
    end
    resource { columns :email }
    declare { |panel| panel.menu(label: "Faturas", table: :invoices) }

    # act
    found = problems

    # assert
    assert_empty found
  end

  def test_multi_tenant_reports_a_table_missing_from_every_checked_schema
    # arrange
    configure_minimal { |config| config.tenancy = DiagnosticsTenancy.new }
    connection.execute("CREATE SCHEMA diag_alfa")
    connection.execute("CREATE SCHEMA diag_beta")
    connection.execute("CREATE TABLE diag_beta.invoices (id bigserial PRIMARY KEY)")
    resource("Invoices", table_name: :invoices)

    # act
    problem = only_problem

    # assert
    assert_equal "table not found", problem.message
  end

  def test_multi_tenant_reports_a_column_missing_from_every_checked_schema
    # arrange
    configure_minimal { |config| config.tenancy = DiagnosticsTenancy.new }
    connection.execute("CREATE SCHEMA diag_alfa")
    connection.execute("CREATE TABLE diag_alfa.invoices (id bigserial PRIMARY KEY, amount integer)")
    resource("Invoices", table_name: :invoices) { columns :amount, :amout }

    # act
    problem = only_problem

    # assert
    assert_equal "Resources::Invoices columns :amout", problem.subject
    assert_equal "column not found in invoices", problem.message
    assert_equal "amount", problem.suggestion
  end

  def test_multi_tenant_index_in_the_tenant_schema_counts
    # arrange
    configure_minimal { |config| config.tenancy = DiagnosticsTenancy.new }
    connection.execute("CREATE SCHEMA diag_alfa")
    connection.execute("CREATE TABLE diag_alfa.invoices (id bigserial PRIMARY KEY, amount integer, number varchar)")
    connection.execute("CREATE INDEX idx_alfa_invoices_amount ON diag_alfa.invoices (amount)")
    resource("Invoices", table_name: :invoices) do
      filter :amount
      filter :number
    end

    # act
    problem = only_problem

    # assert
    assert_equal :index, problem.kind
    assert_equal "no index on invoices.number", problem.message
  end

  def test_cached_memoizes_until_reset
    # arrange
    resource { columns :emial }
    first = Lucid::Backoffice::Diagnostics.cached
    resource("Orders", table_name: :orders) { columns :totl }

    # act
    second = Lucid::Backoffice::Diagnostics.cached
    Lucid::Backoffice::Diagnostics.reset!
    third = Lucid::Backoffice::Diagnostics.cached

    # assert
    assert_same first, second
    assert_equal 1, first.size
    assert_equal 2, third.size
  end

  def run_rake
    previous = Rake.application
    Rake.application = Rake::Application.new
    Rake::Task.define_task(:environment)
    load RAKE_FILE
    status = nil
    out, = capture_io do
      Rake::Task["lucid:backoffice:check"].invoke
    rescue SystemExit => e
      status = e.status
    end
    [out, status.nil? ? 0 : status]
  ensure
    Rake.application = previous
  end

  def test_rake_prints_each_problem_and_exits_with_one
    # arrange
    resource { columns :emial }
    resource("Orders", table_name: :orders) { columns :zzzzzzzz }

    # act
    out, status = run_rake

    # assert
    lines = out.lines.map(&:chomp)
    assert_equal 1, status
    assert_equal 2, lines.size
    assert_match(/\AResources::Users columns :emial — column not found in users \(did you mean email\?\) \[.+diagnostics_test\.rb:\d+\]\z/, lines[0])
    assert_match(/\AResources::Orders columns :zzzzzzzz — column not found in orders \[.+diagnostics_test\.rb:\d+\]\z/, lines[1])
  end

  def test_rake_omits_the_optional_parts
    # arrange
    anonymous { columns :zzzzzzzz }

    # act
    out, status = run_rake

    # assert
    assert_equal 1, status
    assert_equal "users columns :zzzzzzzz — column not found in users\n", out
  end

  def test_rake_without_problems_reports_and_exits_with_zero
    # arrange
    resource { columns :email }

    # act
    out, status = run_rake

    # assert
    assert_equal 0, status
    assert_includes out, "No configuration problems"
  end

  def test_app_link_placeholder_on_a_missing_column_has_suggestion_and_location
    # arrange
    resource { app_link "/users/{emial}" }

    # act
    problem = only_problem

    # assert
    assert_equal :name, problem.kind
    assert_match(/app_link/, problem.subject)
    assert_match(/emial/, problem.subject)
    assert_equal "column not found in users", problem.message
    assert_equal "email", problem.suggestion
    assert_match(/diagnostics_test\.rb:\d+\z/, problem.location)
  end

  def test_app_link_from_on_a_missing_column_is_reported
    # arrange
    resource { app_link(from: [:emial]) { |row, _tenant| "/u/#{row['emial']}" } }

    # act
    problem = only_problem

    # assert
    assert_equal "column not found in users", problem.message
    assert_equal "email", problem.suggestion
    assert_match(/diagnostics_test\.rb:\d+\z/, problem.location)
  end

  def test_app_link_tenant_on_a_missing_column_is_reported
    # arrange
    resource { app_link "/u", tenant: :emial }

    # act
    problem = only_problem

    # assert
    assert_equal "column not found in users", problem.message
    assert_equal "email", problem.suggestion
    assert_match(/diagnostics_test\.rb:\d+\z/, problem.location)
  end

  def test_app_link_on_existing_columns_is_not_reported
    # arrange
    resource { app_link "/users/{email}", tenant: :name }

    # act
    found = problems

    # assert
    assert_empty found
  end
end
