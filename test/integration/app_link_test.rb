require "integration_helper"
require "minitest/mock"

module AppLinkProblemSpy
  def record_problem(kind, origin, detail: nil)
    Thread.current[:app_link_spy]&.push([kind, origin, detail])
    super
  end
end

Lucid::Backoffice::Diagnostics::Request.prepend(AppLinkProblemSpy)

class AppLinkIntegrationTest < PanelTest
  Resource = Lucid::Backoffice::Resource
  ENTRY = ->(tenant) { "https://#{tenant.code}.entry.test" }

  def setup
    super
    Resource.reset!
    Lucid::Backoffice::Diagnostics.reset!
    connection.execute("DROP TABLE IF EXISTS public.organizations CASCADE")
    connection.execute("CREATE TABLE public.organizations (id bigserial PRIMARY KEY, subdomain varchar, name varchar)")
    connection.execute("CREATE TABLE public.plans (id bigserial PRIMARY KEY, code varchar, tenant_code varchar)")
    create_tenant_schemas
  end

  def teardown
    connection.execute("DROP TABLE IF EXISTS public.organizations CASCADE")
    connection.execute("DROP TABLE IF EXISTS public.plans CASCADE")
    Resource.reset!
    Lucid::Backoffice::Diagnostics.reset!
    super
  end

  def configure_links(classification: "organizations:\n  subdomain: public\nplans:\n  code: public\n  tenant_code: public\n", tenancy: AppLinkTenancy.new, &block)
    path = write_yaml(classification)
    configure_panel(permissions: { 1 => %i[open_app_link], 2 => %i[browse] }, tenancy: tenancy) do |config|
      config.classification_path = path
      config.impersonation.entry_url = ENTRY
      block&.call(config)
    end
  end

  def declare(table, &block)
    Class.new(Resource) do
      self.table table
      class_eval(&block)
    end
  end

  def insert(table, **values)
    columns = values.keys.map { |name| connection.quote_column_name(name) }.join(", ")
    quoted = values.values.map { |value| connection.quote(value) }.join(", ")
    connection.select_value("INSERT INTO #{table} (#{columns}) VALUES (#{quoted}) RETURNING id").to_i
  end

  def open_events = events("backoffice.app_link.open")

  def reveal(category)
    Lucid::Backoffice::Reveal.create!(operator_type: PanelOperator.name, operator_id: 1,
                                      tenant_identifier: Lucid::Backoffice::Reveal.tenant_identifier(nil), category: category,
                                      reason: "test reveal reason", expires_at: 1.hour.from_now)
  end

  def assert_redirect_headers
    assert_equal "no-referrer", response.headers["Referrer-Policy"]
    assert_includes response.headers["Cache-Control"], "no-store"
  end

  def assert_relative_location(path)
    location = URI.parse(response.headers["Location"])
    assert_equal path, location.request_uri
    assert_includes [nil, request.host], location.host
  end

  def refute_url_in_events(url)
    events.each { |event| refute_includes [event.payload, event.subjects].to_json, url.to_s }
  end

  def capture_diagnostics
    found = []
    handle = ActiveSupport::Notifications.subscribe("diagnostic.lucid_backoffice") { |*args| found << args.last }
    yield
    found
  ensure
    ActiveSupport::Notifications.unsubscribe(handle)
  end

  def test_tenant_home_redirects_to_the_entry_url_with_root_path
    # arrange
    configure_links

    # act
    get "/backoffice/tenants/alfa/app", headers: as(1)

    # assert
    assert_response :found
    assert_equal "https://alfa.entry.test/", response.headers["Location"]
    assert_redirect_headers
  end

  def test_tenant_home_records_the_event_without_the_url
    # arrange
    configure_links

    # act
    get "/backoffice/tenants/alfa/app", headers: as(1)

    # assert
    event = open_events.sole
    assert_equal "alfa", event.tenant_identifier
    assert_equal "tenant", event.payload["target"]
    refute_url_in_events("alfa.entry.test")
  end

  def test_explicit_tenant_app_link_wins_over_the_entry_url
    # arrange
    configure_links { |config| config.tenant_app_link = ->(tenant) { "https://#{tenant.code}.explicit.test" } }

    # act
    get "/backoffice/tenants/beta/app", headers: as(1)

    # assert
    assert_equal "https://beta.explicit.test/", response.headers["Location"]
  end

  def test_tenant_home_of_an_unknown_tenant_is_not_found_without_event
    # arrange
    configure_links

    # act
    get "/backoffice/tenants/ghost/app", headers: as(1)

    # assert
    assert_response :not_found
    assert_empty open_events
  end

  def test_tenant_home_without_permission_is_forbidden_without_event
    # arrange
    configure_links

    # act
    get "/backoffice/tenants/alfa/app", headers: as(2)

    # assert
    assert_response :forbidden
    assert_empty open_events
  end

  def test_tenant_class_row_redirects_to_the_tenant_of_the_row
    # arrange
    configure_links
    id = insert("public.organizations", subdomain: "beta", name: "Beta")

    # act
    get "/backoffice/data/organizations/#{id}/app", headers: as(1)

    # assert
    assert_response :found
    assert_equal "https://beta.entry.test/", response.headers["Location"]
    assert_redirect_headers
  end

  def test_tenant_class_row_records_a_record_event_with_the_table_subject
    # arrange
    configure_links
    id = insert("public.organizations", subdomain: "beta", name: "Beta")

    # act
    get "/backoffice/data/organizations/#{id}/app", headers: as(1)

    # assert
    event = open_events.sole
    subject = event.subjects.sole
    assert_equal "Table", subject["type"]
    assert_equal "organizations", subject["name"]
    assert_equal id.to_s, subject["id"].to_s
    assert_equal "record", event.payload["target"]
    refute_url_in_events("beta.entry.test")
  end

  def test_declared_template_escapes_the_value
    # arrange
    configure_links { |config| config.shared_app_link = "https://shared.test" }
    declare(:plans) { app_link "/plans/{code}" }
    id = insert("public.plans", code: "a b/c")

    # act
    get "/backoffice/data/plans/#{id}/app", headers: as(1)

    # assert
    assert_response :found
    assert_equal "https://shared.test/plans/a%20b%2Fc", response.headers["Location"]
    refute_url_in_events("a%20b")
  end

  def test_tenant_scoped_record_uses_the_base_of_the_tenant
    # arrange
    configure_links
    declare(:students) { app_link "/students/{id}" }
    insert_student("alfa", name: "Zef")
    id = connection.select_value("SELECT id FROM alfa.students ORDER BY id DESC LIMIT 1").to_i

    # act
    get "/backoffice/tenants/alfa/data/students/#{id}/app", headers: as(1)

    # assert
    assert_response :found
    assert_equal "https://alfa.entry.test/students/#{id}", response.headers["Location"]
    event = open_events.sole
    assert_equal "alfa", event.tenant_identifier
    assert_equal "record", event.payload["target"]
  end

  def test_tenant_column_picks_the_base_of_that_tenant
    # arrange
    configure_links
    declare(:plans) { app_link "/plans/{code}", tenant: :tenant_code }
    id = insert("public.plans", code: "p1", tenant_code: "beta")

    # act
    get "/backoffice/data/plans/#{id}/app", headers: as(1)

    # assert
    assert_equal "https://beta.entry.test/plans/p1", response.headers["Location"]
  end

  def test_tenant_column_with_an_unknown_tenant_is_not_found_without_event
    # arrange
    configure_links
    declare(:plans) { app_link "/plans/{code}", tenant: :tenant_code }
    id = insert("public.plans", code: "p1", tenant_code: "ghost")

    # act
    get "/backoffice/data/plans/#{id}/app", headers: as(1)

    # assert
    assert_response :not_found
    assert_empty open_events
  end

  def test_shared_app_link_redirects_to_the_absolute_shared_base
    # arrange
    configure_links { |config| config.shared_app_link = -> { "https://shared.test" } }
    declare(:plans) { app_link "/plans/{id}" }
    id = insert("public.plans", code: "p1")

    # act
    get "/backoffice/data/plans/#{id}/app", headers: as(1)

    # assert
    assert_equal "https://shared.test/plans/#{id}", response.headers["Location"]
  end

  def test_without_any_base_the_redirect_is_relative
    # arrange
    configure_links
    declare(:plans) { app_link "/plans/{id}" }
    id = insert("public.plans", code: "p1")

    # act
    get "/backoffice/data/plans/#{id}/app", headers: as(1)

    # assert
    assert_response :found
    assert_relative_location "/plans/#{id}"
  end

  def test_table_without_declaration_is_not_found_without_event
    # arrange
    configure_links
    id = insert("public.plans", code: "p1")

    # act
    get "/backoffice/data/plans/#{id}/app", headers: as(1)

    # assert
    assert_response :not_found
    assert_empty open_events
  end

  def test_without_permission_is_forbidden_without_event
    # arrange
    configure_links
    declare(:plans) { app_link "/plans/{id}" }
    id = insert("public.plans", code: "p1")

    # act
    get "/backoffice/data/plans/#{id}/app", headers: as(2)

    # assert
    assert_response :forbidden
    assert_empty open_events
  end

  def test_permission_is_checked_before_the_record_is_resolved
    # arrange
    configure_links

    # act
    get "/backoffice/data/plans/999999/app", headers: as(2)

    # assert
    assert_response :forbidden
  end

  def test_masked_column_is_not_found_without_reveal
    # arrange
    configure_links(classification: "plans:\n  code: contact\n  tenant_code: public\n")
    declare(:plans) { app_link "/plans/{code}" }
    id = insert("public.plans", code: "p1")

    # act
    get "/backoffice/data/plans/#{id}/app", headers: as(1)

    # assert
    assert_response :not_found
    assert_empty open_events
  end

  def test_masked_column_redirects_after_reveal
    # arrange
    configure_links(classification: "plans:\n  code: contact\n  tenant_code: public\n")
    declare(:plans) { app_link "/plans/{code}" }
    id = insert("public.plans", code: "p1")
    reveal("contact")

    # act
    get "/backoffice/data/plans/#{id}/app", headers: as(1)

    # assert
    assert_response :found
    assert_relative_location "/plans/p1"
    refute_url_in_events("p1")
  end

  def test_empty_value_is_not_found_without_event
    # arrange
    configure_links
    declare(:plans) { app_link "/plans/{code}" }
    id = insert("public.plans", code: "")

    # act
    get "/backoffice/data/plans/#{id}/app", headers: as(1)

    # assert
    assert_response :not_found
    assert_empty open_events
  end

  def test_unknown_record_is_not_found
    # arrange
    configure_links
    declare(:plans) { app_link "/plans/{id}" }

    # act
    get "/backoffice/data/plans/999999/app", headers: as(1)

    # assert
    assert_response :not_found
    assert_empty open_events
  end

  def test_host_outside_the_allowlist_is_unprocessable_and_reported
    # arrange
    configure_links do |config|
      config.shared_app_link = "https://evil.test"
      config.app_link_hosts = ["good.test"]
    end
    declare(:plans) { app_link "/plans/{id}" }
    id = insert("public.plans", code: "p1")

    # act
    reports = capture_reports { get "/backoffice/data/plans/#{id}/app", headers: as(1) }

    # assert
    assert_response :unprocessable_entity
    assert_equal "App link unavailable", response.body
    assert_nil response.headers["Location"]
    assert_empty open_events
    assert_equal 1, reports.size
  end

  def test_unsafe_scheme_is_unprocessable
    # arrange
    configure_links { |config| config.shared_app_link = -> { "javascript:alert(1)" } }
    declare(:plans) { app_link "/plans/{id}" }
    id = insert("public.plans", code: "p1")

    # act
    get "/backoffice/data/plans/#{id}/app", headers: as(1)

    # assert
    assert_response :unprocessable_entity
    assert_equal "App link unavailable", response.body
    assert_empty open_events
  end

  def test_unsafe_link_records_the_app_link_host_diagnostic_without_the_host
    # arrange
    configure_links do |config|
      config.shared_app_link = "https://evil.test"
      config.app_link_hosts = ["good.test"]
      config.diagnostic_events = true
    end
    declare(:plans) { app_link "/plans/{id}" }
    id = insert("public.plans", code: "p1")

    # act
    found = capture_diagnostics { get "/backoffice/data/plans/#{id}/app", headers: as(1) }

    # assert
    problem = found.find { |payload| payload[:kind] == :app_link_host }
    refute_nil problem
    assert_equal "app_link", problem[:origin]
    refute_includes problem.to_s, "evil.test"
  end

  def test_event_failure_blocks_the_redirect
    # arrange
    configure_links
    declare(:plans) { app_link "/plans/{id}" }
    id = insert("public.plans", code: "p1")
    failing = ->(**) { raise "audit store down" }

    # act
    swapping_activity_record(failing) do
      begin
        get "/backoffice/data/plans/#{id}/app", headers: as(1)
      rescue RuntimeError
        nil
      end
    end

    # assert
    assert_nil response&.headers&.[]("Location")
  end

  def swapping_activity_record(replacement)
    original = Lucid::Backoffice::Activity.method(:record)
    Lucid::Backoffice::Activity.define_singleton_method(:record, &replacement)
    yield
  ensure
    Lucid::Backoffice::Activity.define_singleton_method(:record, original)
  end

  class ErrorSink
    attr_reader :reports

    def initialize = @reports = []

    def report(error, handled:, severity:, context:, source: nil) = @reports << error
  end

  def capture_reports
    sink = ErrorSink.new
    Rails.error.subscribe(sink)
    yield
    sink.reports
  ensure
    Rails.error.unsubscribe(sink)
  end

  def spy_problems
    Thread.current[:app_link_spy] = []
    yield
    Thread.current[:app_link_spy]
  ensure
    Thread.current[:app_link_spy] = nil
  end

  def development = ActiveSupport::EnvironmentInquirer.new("development")

  def unsafe_host_setup
    configure_links do |config|
      config.shared_app_link = "https://evil.test"
      config.app_link_hosts = ["good.test"]
      config.diagnostic_events = true
    end
    declare(:plans) { app_link "/plans/{id}" }
    insert("public.plans", code: "p1")
  end

  def test_block_result_that_changes_the_host_is_unprocessable_without_redirect_or_event
    # arrange
    configure_links { |config| config.shared_app_link = "https://alfa.app.test" }
    results = ["@evil.test/x", ".evil.test/"]
    statuses = results.map do |result|
      Resource.reset!
      declare(:plans) { app_link(from: []) { |_row, _tenant| result } }
      id = insert("public.plans", code: "p1")
      get "/backoffice/data/plans/#{id}/app", headers: as(1)
      [response.status, response.headers["Location"], response.body]
    end

    # act
    recorded = open_events

    # assert
    assert_equal [[422, nil, "App link unavailable"]] * 2, statuses
    assert_empty recorded
  end

  def test_non_decimal_ids_are_not_found_without_event
    # arrange
    configure_links { |config| config.shared_app_link = "https://shared.test" }
    declare(:plans) { app_link "/plans/{code}" }
    insert("public.plans", id: 16, code: "hex")
    insert("public.plans", id: 10, code: "underscore")

    # act
    statuses = %w[0x10 1_0].map do |bad|
      get "/backoffice/data/plans/#{bad}/app", headers: as(1)
      response.status
    end

    # assert
    assert_equal [404, 404], statuses
    assert_empty open_events
  end

  def test_valid_id_is_recorded_in_the_event_as_the_id_that_was_looked_up
    # arrange
    configure_links { |config| config.shared_app_link = "https://shared.test" }
    declare(:plans) { app_link "/plans/{code}" }
    insert("public.plans", id: 123, code: "p123")

    # act
    get "/backoffice/data/plans/123/app", headers: as(1)

    # assert
    assert_response :found
    assert_equal "https://shared.test/plans/p123", response.headers["Location"]
    assert_equal "123", open_events.sole.subjects.sole["id"].to_s
  end

  def test_not_offered_is_not_found_before_touching_the_catalog_or_reporting
    # arrange
    configure_links
    insert("public.plans", id: 5, code: "p1")
    catalog = /information_schema|pg_(class|attribute|catalog|index|namespace|constraint)|\bplans\b/

    # act
    statements = nil
    reports = capture_reports do
      statements = capture_sql { get "/backoffice/data/plans/5/app", headers: as(1) }
    end

    # assert
    assert_response :not_found
    assert_empty statements.grep(catalog)
    assert_empty reports
  end

  def test_masked_dependent_column_is_not_found_before_resolving_the_record
    # arrange
    configure_links(classification: "plans:\n  code: contact\n  tenant_code: public\n")
    declare(:plans) { app_link "/plans/{code}" }
    insert("public.plans", id: 5, code: "p1")

    # act
    statements = nil
    reports = capture_reports do
      statements = capture_sql { get "/backoffice/data/plans/5/app", headers: as(1) }
    end

    # assert
    assert_response :not_found
    assert_empty statements.grep(/SELECT.*FROM\s+"?public"?\."?plans"?/i)
    assert_empty reports
  end

  def test_unsafe_diagnostic_carries_the_host_only_in_development
    # arrange
    unsafe_host_setup
    id = connection.select_value("SELECT id FROM public.plans LIMIT 1").to_i

    # act
    outside = spy_problems { get "/backoffice/data/plans/#{id}/app", headers: as(1) }
    inside = spy_problems { Rails.stub(:env, development) { get "/backoffice/data/plans/#{id}/app", headers: as(1) } }

    # assert
    assert_equal [[:app_link_host, "app_link", nil]], outside
    assert_equal [[:app_link_host, "app_link", "evil.test"]], inside
  end
end
