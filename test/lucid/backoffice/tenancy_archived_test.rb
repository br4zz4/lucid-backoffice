require "data_helper"

class TenancyArchivedTest < DataTest
  Tenancy = Lucid::Backoffice::Tenancy
  Resource = Lucid::Backoffice::Resource

  class TableTenancy
    def initialize(table) = @table = table
    def tenant_table = Tenancy::TenantTable.new(table: @table, identifier_column: "name")
  end

  def setup
    super
    Resource.reset!
    configure_minimal
  end

  def teardown
    Resource.reset!
    super
  end

  def declare(table, archived: true)
    Class.new(Resource) do
      self.table table
      archived(:deactivated_at, label: "Deactivated") if archived
    end
  end

  def test_null_tenants_accept_include_archived
    # arrange
    adapter = Tenancy::Null.new

    # act
    results = [adapter.tenants, adapter.tenants(include_archived: true), adapter.tenants(include_archived: false)]

    # assert
    assert_equal [[], [], []], results
  end

  def test_archived_resource_is_the_resource_of_the_tenant_table_when_it_declares_archived
    # arrange
    resource = declare("guardians")
    adapter = TableTenancy.new("guardians")

    # act
    found = Tenancy.archived_resource(adapter)

    # assert
    assert_same resource, found
  end

  def test_archived_resource_is_nil_when_the_resource_does_not_declare_archived
    # arrange
    declare("guardians", archived: false)

    # act
    found = Tenancy.archived_resource(TableTenancy.new("guardians"))

    # assert
    assert_nil found
  end

  def test_archived_resource_is_nil_without_resource_or_tenant_table
    # arrange
    adapters = [TableTenancy.new("guardians"), Tenancy::Null.new, Object.new]

    # act
    found = adapters.map { |adapter| Tenancy.archived_resource(adapter) }

    # assert
    assert_equal [nil, nil, nil], found
  end

  def test_archived_resource_defaults_to_the_configured_adapter
    # arrange
    resource = declare("guardians")
    configure_minimal { |config| config.tenancy = TableTenancy.new("guardians") }

    # act
    found = Tenancy.archived_resource

    # assert
    assert_same resource, found
  end

  def test_archived_options_carry_the_flag_only_when_archived_was_declared
    # arrange
    declare("guardians")
    declared = TableTenancy.new("guardians")
    undeclared = TableTenancy.new("students")

    # act
    results = [Tenancy.archived_options(true, declared), Tenancy.archived_options(false, declared),
               Tenancy.archived_options(true, undeclared), Tenancy.archived_options(true, Tenancy::Null.new)]

    # assert
    assert_equal [{ include_archived: true }, { include_archived: false }, {}, {}], results
  end
end
