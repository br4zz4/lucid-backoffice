require "data_helper"

class AppLinkUnitTenancy
  Tenant = Struct.new(:code)
  TENANTS = [Tenant.new("alfa"), Tenant.new("beta")].freeze

  def tenants = TENANTS
  def find(identifier) = TENANTS.find { |tenant| tenant.code == identifier }
  def identifier(tenant) = tenant.code
  def label(tenant) = tenant.code
  def health(_tenant) = nil
  def multi_tenant? = true
  def shared_schema = "public"
  def schema_for(_tenant) = "public"
  def with(_tenant) = yield
end

class AppLinkTenantTableTenancy < AppLinkUnitTenancy
  def tenant_table = Lucid::Backoffice::Tenancy::TenantTable.new(table: "guardians", identifier_column: "name")
end

class AppLinkTest < DataTest
  AppLink = Lucid::Backoffice::AppLink
  Resource = Lucid::Backoffice::Resource
  ALFA = AppLinkUnitTenancy::Tenant.new("alfa")
  BETA = AppLinkUnitTenancy::Tenant.new("beta")

  def setup
    super
    Resource.reset!
  end

  def teardown
    Resource.reset!
    super
  end

  def operator = :operator

  def declare(table = :students, &block)
    Class.new(Resource) do
      table table
      class_eval(&block)
    end
  end

  def student_id
    connection.select_value("SELECT id FROM public.students ORDER BY id DESC LIMIT 1").to_i
  end

  def resolve(id: student_id, tenant: ALFA, revealed: [], table: "students")
    AppLink.resolve(table: table, id: id, tenant: tenant, revealed: revealed)
  end

  def configure_bases(tenant_link: nil, entry_url: nil, shared: nil, hosts: nil, tenancy: AppLinkUnitTenancy.new, &extra)
    configure_minimal do |config|
      config.tenancy = tenancy
      config.tenant_app_link = tenant_link if tenant_link
      config.impersonation.entry_url = entry_url if entry_url
      config.shared_app_link = shared if shared
      config.app_link_hosts = hosts if hosts
      extra&.call(config)
    end
  end

  def test_base_prefers_tenant_app_link_over_entry_url
    # arrange
    configure_bases(tenant_link: ->(tenant) { "https://#{tenant.code}.app.test" }, entry_url: ->(tenant) { "https://entry-#{tenant.code}.test" })

    # act
    base = AppLink.base(ALFA)

    # assert
    assert_equal "https://alfa.app.test", base
  end

  def test_base_falls_back_to_the_impersonation_entry_url
    # arrange
    configure_bases(entry_url: ->(tenant) { "https://entry-#{tenant.code}.test" })

    # act
    base = AppLink.base(BETA)

    # assert
    assert_equal "https://entry-beta.test", base
  end

  def test_base_without_tenant_uses_a_shared_string
    # arrange
    configure_bases(shared: "https://shared.test")

    # act
    base = AppLink.base(nil)

    # assert
    assert_equal "https://shared.test", base
  end

  def test_base_without_tenant_uses_a_shared_callable
    # arrange
    configure_bases(shared: -> { "https://callable.test" })

    # act
    base = AppLink.base(nil)

    # assert
    assert_equal "https://callable.test", base
  end

  def test_base_without_any_configuration_is_empty
    # arrange
    configure_bases

    # act
    bases = [AppLink.base(nil), AppLink.base(ALFA)]

    # assert
    assert_equal ["", ""], bases
  end

  def test_offered_is_false_without_declaration_or_tenant_table
    # arrange
    configure_bases { |config| config.authorize = ->(*) { true } }

    # act
    offered = AppLink.offered?(table: "students", tenant: ALFA, operator: operator, revealed: ["public"])

    # assert
    assert_equal false, offered
  end

  def test_offered_with_declaration_and_permission
    # arrange
    write_classification("students:\n  name: public\n")
    configure_bases { |config| config.authorize = ->(*) { true } }
    declare { app_link "/students/{name}" }

    # act
    offered = AppLink.offered?(table: "students", tenant: ALFA, operator: operator, revealed: [])

    # assert
    assert_equal true, offered
  end

  def test_offered_asks_for_open_app_link_with_tenant_and_table
    # arrange
    write_classification("students:\n  name: public\n")
    received = []
    configure_bases { |config| config.authorize = ->(op, permission, context) { received << [op, permission, context] && true } }
    declare { app_link "/students/{name}" }

    # act
    AppLink.offered?(table: "students", tenant: ALFA, operator: operator, revealed: [])

    # assert
    assert_includes received, [:operator, :open_app_link, { tenant: ALFA, table: "students" }]
  end

  def test_offered_is_false_when_the_permission_is_denied
    # arrange
    write_classification("students:\n  name: public\n")
    configure_bases
    declare { app_link "/students/{name}" }

    # act
    offered = AppLink.offered?(table: "students", tenant: ALFA, operator: operator, revealed: [])

    # assert
    assert_equal false, offered
  end

  def test_offered_is_false_when_a_dependent_column_is_masked
    # arrange
    write_classification("students:\n  email: contact\n")
    configure_bases { |config| config.authorize = ->(*) { true } }
    declare { app_link "/students/{email}" }

    # act
    offered = AppLink.offered?(table: "students", tenant: ALFA, operator: operator, revealed: [])

    # assert
    assert_equal false, offered
  end

  def test_offered_is_true_when_the_dependent_category_is_revealed
    # arrange
    write_classification("students:\n  email: contact\n")
    configure_bases { |config| config.authorize = ->(*) { true } }
    declare { app_link "/students/{email}" }

    # act
    offered = AppLink.offered?(table: "students", tenant: ALFA, operator: operator, revealed: ["contact"])

    # assert
    assert_equal true, offered
  end

  def test_offered_checks_the_tenant_and_from_columns_too
    # arrange
    write_classification("students:\n  email: contact\n  status: public\n")
    configure_bases { |config| config.authorize = ->(*) { true } }
    declare { app_link(from: [:status], tenant: :email) { |row, _tenant| "/s/#{row['status']}" } }

    # act
    masked = AppLink.offered?(table: "students", tenant: ALFA, operator: operator, revealed: [])

    # assert
    assert_equal false, masked
  end

  def test_offered_for_the_automatic_tenant_table
    # arrange
    write_classification("guardians:\n  name: public\n")
    configure_bases(tenancy: AppLinkTenantTableTenancy.new) { |config| config.authorize = ->(*) { true } }

    # act
    offered = AppLink.offered?(table: "guardians", tenant: nil, operator: operator, revealed: [])

    # assert
    assert_equal true, offered
  end

  def test_resolve_interpolates_and_escapes_the_value
    # arrange
    write_classification("students:\n  name: public\n")
    configure_bases(tenant_link: ->(tenant) { "https://#{tenant.code}.app.test" })
    declare { app_link "/students/{name}" }
    insert_student(name: "a b/c")

    # act
    url = resolve

    # assert
    assert_equal "https://alfa.app.test/students/a%20b%2Fc", url
  end

  def test_resolve_escapes_query_and_fragment_characters
    # arrange
    write_classification("students:\n  name: public\n")
    configure_bases(tenant_link: ->(_tenant) { "https://app.test" })
    declare { app_link "/s/{name}" }
    insert_student(name: "x?y#z%")

    # act
    url = resolve

    # assert
    assert_equal "https://app.test/s/x%3Fy%23z%25", url
  end

  def test_resolve_with_a_block_receives_row_and_tenant
    # arrange
    write_classification("students:\n  name: public\n")
    configure_bases(tenant_link: ->(_tenant) { "https://app.test" })
    declare { app_link(from: [:name]) { |row, tenant| "/#{tenant.code}/#{row['name']}" } }
    insert_student(name: "maria")

    # act
    url = resolve

    # assert
    assert_equal "https://app.test/alfa/maria", url
  end

  def test_resolve_with_tenant_column_uses_that_tenant_base
    # arrange
    write_classification("students:\n  name: public\n  status: public\n")
    configure_bases(tenant_link: ->(tenant) { "https://#{tenant.code}.app.test" })
    declare { app_link "/s/{name}", tenant: :status }
    insert_student(name: "maria", status: "beta")

    # act
    url = resolve(tenant: nil)

    # assert
    assert_equal "https://beta.app.test/s/maria", url
  end

  def test_resolve_with_tenant_column_of_an_unknown_tenant_is_nil
    # arrange
    write_classification("students:\n  name: public\n  status: public\n")
    configure_bases(tenant_link: ->(tenant) { "https://#{tenant.code}.app.test" })
    declare { app_link "/s/{name}", tenant: :status }
    insert_student(name: "maria", status: "ghost")

    # act
    url = resolve(tenant: nil)

    # assert
    assert_nil url
  end

  def test_resolve_for_the_automatic_tenant_table
    # arrange
    write_classification("guardians:\n  name: public\n")
    configure_bases(tenant_link: ->(tenant) { "https://#{tenant.code}.app.test" }, tenancy: AppLinkTenantTableTenancy.new)
    connection.execute("INSERT INTO public.guardians (name) VALUES ('beta')")
    id = connection.select_value("SELECT id FROM public.guardians").to_i

    # act
    url = AppLink.resolve(table: "guardians", id: id, tenant: nil, revealed: [])

    # assert
    assert_equal "https://beta.app.test/", url
  end

  def test_resolve_with_an_absolute_template_ignores_the_base
    # arrange
    write_classification("students:\n  name: public\n")
    configure_bases(tenant_link: ->(_tenant) { "https://base.test" })
    declare { app_link "https://{name}.x.test/home" }
    insert_student(name: "maria")

    # act
    url = resolve

    # assert
    assert_equal "https://maria.x.test/home", url
  end

  def test_resolve_with_a_relative_base_yields_the_path
    # arrange
    write_classification("students:\n  name: public\n")
    configure_bases
    declare { app_link "/students/{name}" }
    insert_student(name: "maria")

    # act
    url = resolve

    # assert
    assert_equal "/students/maria", url
  end

  def test_resolve_with_empty_or_nil_value_is_nil
    # arrange
    write_classification("students:\n  name: public\n")
    configure_bases
    declare { app_link "/students/{name}" }
    insert_student(name: "")
    empty = student_id
    insert_student(name: nil)
    missing = student_id

    # act
    results = [resolve(id: empty), resolve(id: missing)]

    # assert
    assert_equal [nil, nil], results
  end

  def test_resolve_reads_the_raw_value_even_when_masked
    # arrange
    write_classification("students:\n  email: contact\n")
    configure_bases
    declare { app_link "/students/{email}" }
    insert_student(email: "maria@example.com")

    # act
    url = resolve(revealed: ["contact"])

    # assert
    assert_equal "/students/maria%40example.com", url
  end

  def test_resolve_rejects_unsafe_base_schemes
    # arrange
    write_classification("students:\n  name: public\n")
    declare { app_link "/students/{name}" }
    insert_student(name: "maria")

    # act
    errors = ["ftp://x.test", "javascript:alert(1)"].map do |base|
      configure_bases(tenant_link: ->(_tenant) { base })
      assert_raises(AppLink::Unsafe) { resolve }
    end

    # assert
    assert_equal 2, errors.size
  end

  def test_resolve_enforces_the_host_allowlist_with_strings
    # arrange
    write_classification("students:\n  name: public\n")
    configure_bases(tenant_link: ->(_tenant) { "https://evil.test" }, hosts: ["alfa.app.test"])
    declare { app_link "/students/{name}" }
    insert_student(name: "maria")

    # act
    # assert
    assert_raises(AppLink::Unsafe) { resolve }
  end

  def test_resolve_accepts_a_host_in_the_string_allowlist
    # arrange
    write_classification("students:\n  name: public\n")
    configure_bases(tenant_link: ->(_tenant) { "https://alfa.app.test" }, hosts: ["alfa.app.test"])
    declare { app_link "/students/{name}" }
    insert_student(name: "maria")

    # act
    url = resolve

    # assert
    assert_equal "https://alfa.app.test/students/maria", url
  end

  def test_resolve_enforces_the_host_allowlist_with_regexp
    # arrange
    write_classification("students:\n  name: public\n")
    configure_bases(tenant_link: ->(_tenant) { "https://evil.test" }, hosts: [/\A[a-z]+\.app\.test\z/])
    declare { app_link "/students/{name}" }
    insert_student(name: "maria")

    # act
    # assert
    assert_raises(AppLink::Unsafe) { resolve }
  end

  def test_resolve_accepts_a_host_matching_the_regexp
    # arrange
    write_classification("students:\n  name: public\n")
    configure_bases(tenant_link: ->(_tenant) { "https://alfa.app.test" }, hosts: [/\A[a-z]+\.app\.test\z/])
    declare { app_link "/students/{name}" }
    insert_student(name: "maria")

    # act
    url = resolve

    # assert
    assert_equal "https://alfa.app.test/students/maria", url
  end

  def test_resolve_allowlist_applies_to_absolute_templates
    # arrange
    write_classification("students:\n  name: public\n")
    configure_bases(hosts: ["good.test"])
    declare { app_link "https://{name}.x.test/" }
    insert_student(name: "maria")

    # act
    # assert
    assert_raises(AppLink::Unsafe) { resolve }
  end

  def test_icons_include_external_link_and_log_in
    # arrange
    # act
    names = Lucid::Backoffice::Icons::NAMES.map(&:to_sym)

    # assert
    assert_includes names, :external_link
    assert_includes names, :log_in
  end

  def test_resolve_rejects_a_block_result_that_would_change_the_host
    # arrange
    write_classification("students:\n  name: public\n")
    configure_bases(tenant_link: ->(_tenant) { "https://alfa.app.test" })
    insert_student(name: "maria")

    # act
    errors = ["@evil.test/x", ".evil.test/"].map do |result|
      Resource.reset!
      declare { app_link(from: []) { |_row, _tenant| result } }
      assert_raises(AppLink::Unsafe) { resolve }
    end

    # assert
    assert_equal 2, errors.size
  end

  def test_resolve_hands_the_block_url_escaped_row_values
    # arrange
    write_classification("students:\n  name: public\n")
    configure_bases(tenant_link: ->(_tenant) { "https://alfa.app.test" })
    declare { app_link(from: [:name]) { |row, _tenant| "/s/#{row['name']}" } }
    insert_student(name: "x?admin=1#")

    # act
    url = resolve

    # assert
    assert_equal "https://alfa.app.test/s/x%3Fadmin%3D1%23", url
  end

  def test_unsafe_carries_the_host_outside_the_allowlist
    # arrange
    write_classification("students:\n  name: public\n")
    configure_bases(tenant_link: ->(_tenant) { "https://evil.test" }, hosts: ["good.test"])
    declare { app_link "/students/{name}" }
    insert_student(name: "maria")

    # act
    error = assert_raises(AppLink::Unsafe) { resolve }

    # assert
    assert_equal "evil.test", error.host
  end

  def test_offered_is_true_when_the_dependent_category_is_visible_through_read
    # arrange
    configure_bases do |config|
      config.classification_path = write_yaml("students:\n  email: staff\n")
      config.categories = %w[public staff contact unclassified]
      config.authorize = ->(*) { true }
    end
    declare { app_link "/students/{email}" }

    # act
    offered = AppLink.offered?(table: "students", tenant: ALFA, operator: operator, revealed: ["staff"])
    hidden = AppLink.offered?(table: "students", tenant: ALFA, operator: operator, revealed: [])

    # assert
    assert_equal true, offered
    assert_equal false, hidden
  end

  def test_resolve_builds_the_url_from_a_readable_category_column
    # arrange
    configure_bases do |config|
      config.classification_path = write_yaml("students:\n  email: staff\n")
      config.categories = %w[public staff contact unclassified]
      config.authorize = ->(*) { true }
    end
    declare { app_link "/students/{email}" }
    insert_student(email: "eq@x.test")

    # act
    url = resolve(revealed: ["staff"])

    # assert
    assert_equal "/students/eq%40x.test", url
  end
end
