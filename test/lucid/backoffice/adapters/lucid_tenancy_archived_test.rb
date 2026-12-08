require "data_helper"
require "lucid/backoffice/adapters/lucid_tenancy"

class LucidTenancyArchivedTest < DataTest
  TEMPLATE = "bo_arch_template".freeze
  ORGANIZATIONS = "bo_arch_organizations".freeze
  DUMP = <<~RUBY.freeze
    ActiveRecord::Schema[7.2].define(version: 1) do
      create_table :students do |t|
        t.string :name
      end
    end
  RUBY

  def setup
    super
    @schemas = []
    @dirs = []
    Lucid::Backoffice::Resource.reset!
    Lucid::Tenancy.reset_configuration!
    Lucid::Tenancy::State.tenant = nil
    connection.execute("DROP TABLE IF EXISTS public.#{ORGANIZATIONS}")
    connection.execute("CREATE TABLE public.#{ORGANIZATIONS} (id bigserial PRIMARY KEY, subdomain text UNIQUE, name text, deactivated_at timestamp)")
    Object.send(:remove_const, :BoArchOrganization) if Object.const_defined?(:BoArchOrganization)
    organization = Class.new(ActiveRecord::Base)
    organization.table_name = ORGANIZATIONS
    Object.const_set(:BoArchOrganization, organization)
    organization.include(Lucid::Tenancy::Tenant)
    dir = Dir.mktmpdir("bo_arch_tenancy")
    @dirs << dir
    path = File.join(dir, "tenant_schema.rb")
    File.write(path, DUMP)
    Lucid::Tenancy.configure do |config|
      config.tenant_model = "BoArchOrganization"
      config.template_schema = TEMPLATE
      config.tenant_schema_path = path
    end
    @schemas << TEMPLATE
    Lucid::Tenancy::Template.create!
    Lucid::Tenancy::Schema.with_path(TEMPLATE) { Lucid::Tenancy::Provisioner.load_dump(path) }
    configure_minimal { |config| config.tenancy = :lucid_tenancy }
    @adapter = Lucid::Backoffice::Tenancy.adapter
  end

  def teardown
    Lucid::Tenancy::State.tenant = nil
    connection.schema_search_path = '"public"'
    @schemas.each { |schema| connection.execute(%(DROP SCHEMA IF EXISTS "#{schema}" CASCADE)) }
    connection.execute("DROP TABLE IF EXISTS public.#{ORGANIZATIONS}")
    Object.send(:remove_const, :BoArchOrganization) if Object.const_defined?(:BoArchOrganization)
    @dirs.each { |dir| FileUtils.remove_entry(dir) if File.exist?(dir) }
    Lucid::Backoffice::Resource.reset!
    Lucid::Tenancy.reset_configuration!
    super
  end

  def declare(column: :deactivated_at)
    Class.new(Lucid::Backoffice::Resource) do
      table ORGANIZATIONS
      archived(column, label: "Deactivated")
    end
  end

  def provision(subdomain, archived: false, name: subdomain.capitalize)
    tenant = BoArchOrganization.create!(subdomain: subdomain, name: name, deactivated_at: (archived ? Time.utc(2026, 1, 1) : nil))
    @schemas << tenant.schema_name
    tenant.provision
    tenant
  end

  def seed
    provision("alfa")
    provision("beta", archived: true)
    provision("gama")
    provision("delta", archived: true)
  end

  def ids(list) = list.map { |tenant| @adapter.identifier(tenant) }

  def test_tenants_hide_archived_by_default_when_the_resource_declares_archived
    # arrange
    declare
    seed

    # act
    found = ids(@adapter.tenants)

    # assert
    assert_equal %w[alfa gama], found
  end

  def test_tenants_with_include_archived_return_all_sorted
    # arrange
    declare
    seed

    # act
    found = ids(@adapter.tenants(include_archived: true))

    # assert
    assert_equal %w[alfa beta delta gama], found
  end

  def test_search_hides_archived_by_default_and_includes_them_on_demand
    # arrange
    declare
    seed

    # act
    hidden = ids(@adapter.search("", limit: 50))
    shown = ids(@adapter.search("", limit: 50, include_archived: true))
    narrowed = ids(@adapter.search("beta", limit: 50, include_archived: true))
    narrowed_hidden = ids(@adapter.search("beta", limit: 50))

    # assert
    assert_equal %w[alfa gama], hidden
    assert_equal %w[alfa beta delta gama], shown
    assert_equal %w[beta], narrowed
    assert_empty narrowed_hidden
  end

  def test_search_pagination_counts_only_visible_tenants
    # arrange
    declare
    seed

    # act
    first = ids(@adapter.search("", limit: 1, offset: 0))
    second = ids(@adapter.search("", limit: 1, offset: 1))
    third = ids(@adapter.search("", limit: 1, offset: 2))

    # assert
    assert_equal [%w[alfa], %w[gama], []], [first, second, third]
  end

  def test_count_follows_the_same_visibility
    # arrange
    declare
    seed

    # act
    counts = [@adapter.count(""), @adapter.count("", include_archived: true), @adapter.count("beta"), @adapter.count("beta", include_archived: true)]

    # assert
    assert_equal [2, 4, 0, 1], counts
  end

  def test_without_archived_declaration_nothing_is_hidden
    # arrange
    seed

    # act
    found = [ids(@adapter.tenants), ids(@adapter.search("", limit: 50)), @adapter.count("")]

    # assert
    assert_equal [%w[alfa beta delta gama], %w[alfa beta delta gama], 4], found
  end

  def test_archived_column_missing_from_the_tenant_table_hides_nothing
    # arrange
    declare(column: :gone_at)
    seed

    # act
    found = [ids(@adapter.tenants), @adapter.count("")]

    # assert
    assert_equal [%w[alfa beta delta gama], 4], found
  end

  def test_find_still_resolves_an_archived_tenant
    # arrange
    declare
    seed

    # act
    found = @adapter.find("beta")

    # assert
    assert_equal "beta", @adapter.identifier(found)
  end

  def test_archived_resource_and_options_use_the_tenant_table_resource
    # arrange
    resource = declare
    seed
    tenancy = Lucid::Backoffice::Tenancy

    # act
    found = tenancy.archived_resource(@adapter)
    options = [tenancy.archived_options(true, @adapter), tenancy.archived_options(false, @adapter)]

    # assert
    assert_same resource, found
    assert_equal [{ include_archived: true }, { include_archived: false }], options
  end
end
