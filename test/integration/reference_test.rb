require "integration_helper"

class ReferenceIntegrationTest < PanelTest
  Resource = Lucid::Backoffice::Resource

  def setup
    super
    Resource.reset!
    create_tenant_schemas
    connection.execute("INSERT INTO public.guardians (id, email) VALUES (5, 'shared@example.com')")
    connection.execute("INSERT INTO alfa.guardians (id, email) VALUES (5, 'tenant@example.com')")
    connection.execute("UPDATE alfa.students SET guardian_id = 5")
    path = write_yaml("students:\n  guardian_id: public\n  name: public\nguardians:\n  email: public\n")
    configure_panel(permissions: { 1 => %i[browse view_dashboard view_tenant] }, tenancy: FakeTenancy.new) { |config| config.classification_path = path }
  end

  def teardown
    Resource.reset!
    super
  end

  def declare(**options)
    Class.new(Resource) do
      table :students
      column :guardian_id, :reference, table: :guardians, show: :email, **options
    end
  end

  def link_to_target
    dom.css("a.lb-fk").find { |anchor| anchor.text.include?("@example.com") }
  end

  def test_shared_reference_links_to_the_shared_record_from_a_tenant_table
    # arrange
    declare(shared: true)

    # act
    get "/backoffice/tenants/alfa/data/students", headers: as(1)

    # assert
    assert_response :ok
    assert_equal "shared@example.com", link_to_target.text.strip
    assert_equal "/backoffice/data/guardians/5", link_to_target["href"]
  end

  def test_tenant_reference_links_to_the_record_of_the_tenant
    # arrange
    declare

    # act
    get "/backoffice/tenants/alfa/data/students", headers: as(1)

    # assert
    assert_response :ok
    assert_equal "tenant@example.com", link_to_target.text.strip
    assert_equal "/backoffice/tenants/alfa/data/guardians/5", link_to_target["href"]
  end

  def test_shared_reference_link_also_leaves_the_tenant_on_the_record_page
    # arrange
    declare(shared: true)
    id = connection.select_value("SELECT id FROM alfa.students LIMIT 1")

    # act
    get "/backoffice/tenants/alfa/data/students/#{id}", headers: as(1)

    # assert
    assert_response :ok
    assert_equal "/backoffice/data/guardians/5", link_to_target["href"]
  end
end
