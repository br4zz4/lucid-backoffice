require "integration_helper"

class ArchivedTenancy < FakeTenancy
  def rows(include_archived)
    everything = include_archived || Lucid::Backoffice::Tenancy.archived_resource(self).nil?
    sql = "SELECT subdomain FROM public.organizations#{everything ? "" : " WHERE deactivated_at IS NULL"} ORDER BY subdomain"
    ActiveRecord::Base.lease_connection.select_values(sql).map { |code| Tenant.new(code) }
  end

  def tenants(include_archived: false) = rows(include_archived)
  def find(identifier) = rows(true).find { |tenant| tenant.code == identifier }
  def schema_for(tenant) = tenant ? (%w[alfa beta].include?(tenant.code) ? tenant.code : "alfa") : "public"
  def tenant_table = Lucid::Backoffice::Tenancy::TenantTable.new(table: "organizations", identifier_column: "subdomain")
end

class ArchivedSearchableTenancy < ArchivedTenancy
  def search(query, limit:, offset: 0, include_archived: false)
    term = query.to_s.strip.downcase
    rows(include_archived).select { |tenant| term.empty? || tenant.code.include?(term) }.drop(offset).first(limit)
  end

  def count(query, include_archived: false) = search(query, limit: 1_000, include_archived: include_archived).size
end

class ArchivedIntegrationTest < PanelTest
  Resource = Lucid::Backoffice::Resource
  PERMISSIONS = { 1 => %i[browse view_dashboard view_tenant], 2 => %i[browse] }.freeze
  TABLE = "/backoffice/data/students".freeze

  def setup
    super
    Resource.reset!
    connection.execute("ALTER TABLE public.students ADD COLUMN deactivated_at timestamp")
    connection.execute("DROP TABLE IF EXISTS public.organizations CASCADE")
    connection.execute("CREATE TABLE public.organizations (id bigserial PRIMARY KEY, subdomain varchar, name varchar, deactivated_at timestamp)")
    create_tenant_schemas
    connection.execute("ALTER TABLE beta.students ADD COLUMN deactivated_at timestamp")
    connection.execute("ALTER TABLE alfa.students ADD COLUMN deactivated_at timestamp")
  end

  def teardown
    connection.execute("DROP TABLE IF EXISTS public.organizations CASCADE")
    Resource.reset!
    super
  end

  def declare(table = :students, label: "Deactivated")
    Class.new(Resource) do
      self.table table
      archived(:deactivated_at, label: label)
    end
  end

  def panel(tenancy: FakeTenancy.new, &block)
    path = write_yaml("students:\n  id: public\n  name: public\n  deactivated_at: financial\norganizations:\n  subdomain: public\n  name: public\n")
    configure_panel(permissions: PERMISSIONS, tenancy: tenancy) do |config|
      config.classification_path = path
      block&.call(config)
    end
  end

  def seed_students(schema = "public")
    insert_student(schema, name: "Ativa 1")
    insert_student(schema, name: "Ativa 2")
    insert_student(schema, name: "Velha 1", deactivated_at: "2026-01-01 10:00:00")
    insert_student(schema, name: "Velha 2", deactivated_at: "2026-02-01 10:00:00")
  end

  def insert_org(code, archived: false)
    connection.execute("INSERT INTO public.organizations (subdomain, name, deactivated_at) VALUES (#{connection.quote(code)}, #{connection.quote("Escola #{code}")}, " \
                       "#{archived ? "'2026-01-01 00:00:00'" : "NULL"})")
  end

  def seed_orgs
    insert_org("alfa")
    insert_org("beta", archived: true)
    insert_org("gama")
    insert_org("delta", archived: true)
  end

  def names = dom.css("tbody tr").map { |tr| tr.css("td").map { |td| td.text.squish }.join(" ") }
  def toggle = dom.at_css("p.lb-archived-toggle")
  def toggle_link = toggle&.at_css("a")
  def rows = dom.css("table.lb-table tbody tr")
  def archived_rows = dom.css("table.lb-table tbody tr[data-lb-archived]")
  def tenant_codes = dom.css("table.lb-table tbody tr .lb-id").map(&:text)

  def test_list_hides_archived_records_and_offers_the_toggle_with_the_count
    # arrange
    panel
    declare
    seed_students

    # act
    get TABLE, headers: as(1)

    # assert
    assert_response :ok
    assert_equal 2, rows.size
    assert_empty archived_rows
    refute_includes response.body, "Velha"
    assert_equal "Show deactivated (2)", toggle_link.text.squish
    assert_equal "#{TABLE}?archived=1", toggle_link["href"]
  end

  def test_archived_param_shows_every_record_with_marked_rows_and_a_badge
    # arrange
    panel
    declare
    seed_students

    # act
    get TABLE, params: { archived: 1 }, headers: as(1)
    badges = archived_rows.map { |row| row.css(".lb-badge").map { |badge| badge.text.squish } }

    # assert
    assert_equal 4, rows.size
    assert_equal 2, archived_rows.size
    assert_equal [["Deactivated"], ["Deactivated"]], badges
    assert_empty rows.reject { |row| row["data-lb-archived"] }.flat_map { |row| row.css(".lb-badge").to_a }
  end

  def test_badge_sits_in_the_label_cell_when_the_resource_declares_a_label_column
    # arrange
    panel
    declare.label(from: :name) { |row| row["name"] }
    seed_students

    # act
    get TABLE, params: { archived: 1 }, headers: as(1)
    cells = archived_rows.map { |row| row.at_css("td.lb-label-cell") }

    # assert
    assert_equal 2, cells.size
    cells.each { |cell| assert cell.at_css(".lb-badge"), "badge expected in the label cell" }
  end

  def test_with_the_toggle_on_the_link_hides_them_again
    # arrange
    panel
    declare
    seed_students

    # act
    get TABLE, params: { archived: 1 }, headers: as(1)

    # assert
    assert_equal "Hide deactivated", toggle_link.text.squish
    assert_equal TABLE, toggle_link["href"]
  end

  def test_toggle_is_absent_when_nothing_is_archived
    # arrange
    panel
    declare
    insert_student(name: "Ativa 1")

    # act
    get TABLE, headers: as(1)

    # assert
    assert_nil toggle
  end

  def test_toggle_stays_with_the_toggle_on_even_when_nothing_is_archived
    # arrange
    panel
    declare
    insert_student(name: "Ativa 1")

    # act
    get TABLE, params: { archived: 1 }, headers: as(1)

    # assert
    assert_equal "Hide deactivated", toggle_link.text.squish
  end

  def test_toggle_count_follows_the_search
    # arrange
    panel
    declare
    seed_students
    post "#{TABLE}/query", params: { criteria: { search: "Velha 1" }, archived: 1 }, headers: as(1)
    token = Rack::Utils.parse_query(URI(response.location).query)["q"]

    # act
    get TABLE, params: { q: token }, headers: as(1)

    # assert
    assert_equal "Show deactivated (1)", toggle_link.text.squish
    refute_includes response.body, "Velha 1</"
  end

  def test_sort_links_search_form_and_redirect_keep_the_toggle
    # arrange
    panel
    declare
    seed_students

    # act
    get TABLE, params: { archived: 1 }, headers: as(1)
    sort_hrefs = dom.css("thead th a").map { |a| a["href"] }
    forms = dom.css(".lb-query form").map { |form| form["action"] }
    post "#{TABLE}/query?archived=1", params: { criteria: { search: "Velha" } }, headers: as(1)

    # assert
    refute_empty sort_hrefs
    sort_hrefs.each { |href| assert_includes href, "archived=1" }
    forms.each { |action| assert_includes action, "archived=1" }
    assert_includes response.location, "archived=1"
  end

  def test_without_the_toggle_sort_links_and_forms_carry_no_archived_param
    # arrange
    panel
    declare
    seed_students

    # act
    get TABLE, headers: as(1)
    hrefs = dom.css("thead th a").map { |a| a["href"] } + dom.css(".lb-query form").map { |form| form["action"] }

    # assert
    refute_empty hrefs
    hrefs.each { |href| refute_includes href, "archived" }
  end

  def test_archived_column_value_is_not_in_the_page
    # arrange
    panel
    declare
    seed_students

    # act
    get TABLE, params: { archived: 1 }, headers: as(1)

    # assert
    refute_includes response.body, "2026-01-01 10:00"
    refute_includes response.body, "2026-02-01 10:00"
  end

  def test_resource_without_archived_is_unchanged
    # arrange
    panel
    Class.new(Resource) { table :students }
    seed_students

    # act
    get TABLE, params: { archived: 1 }, headers: as(1)

    # assert
    assert_equal 4, rows.size
    assert_empty archived_rows
    assert_nil toggle
    assert_empty dom.css(".lb-badge")
  end

  def test_table_without_a_resource_is_unchanged
    # arrange
    panel
    seed_students

    # act
    get TABLE, headers: as(1)

    # assert
    assert_equal 4, rows.size
    assert_nil toggle
  end

  def test_tenant_table_list_honours_the_toggle_inside_the_tenant
    # arrange
    panel(tenancy: ArchivedTenancy.new)
    declare
    insert_org("alfa")
    seed_students("alfa")

    # act
    get "/backoffice/tenants/alfa/data/students", headers: as(1)
    hidden = rows.size
    link = toggle_link["href"]
    get "/backoffice/tenants/alfa/data/students", params: { archived: 1 }, headers: as(1)

    # assert
    assert_equal 3, hidden
    assert_equal "/backoffice/tenants/alfa/data/students?archived=1", link
    assert_equal 5, rows.size
    assert_equal 2, archived_rows.size
  end

  def test_dashboard_lists_active_tenants_with_the_toggle_and_count
    # arrange
    panel(tenancy: ArchivedTenancy.new)
    declare(:organizations)
    seed_orgs

    # act
    get "/backoffice", headers: as(1)

    # assert
    assert_response :ok
    assert_equal %w[alfa gama], tenant_codes
    assert_equal "Show deactivated (2)", toggle_link.text.squish
    assert_equal "/backoffice/?archived=1", toggle_link["href"]
  end

  def test_dashboard_with_archived_param_lists_everything
    # arrange
    panel(tenancy: ArchivedTenancy.new)
    declare(:organizations)
    seed_orgs

    # act
    get "/backoffice", params: { archived: 1 }, headers: as(1)

    # assert
    assert_equal %w[alfa beta delta gama], tenant_codes
    assert_equal "Hide deactivated", toggle_link.text.squish
    assert_equal "/backoffice/", toggle_link["href"]
  end

  def test_dashboard_without_archived_tenants_has_no_toggle
    # arrange
    panel(tenancy: ArchivedTenancy.new)
    declare(:organizations)
    insert_org("alfa")

    # act
    get "/backoffice", headers: as(1)

    # assert
    assert_nil toggle
    assert_equal %w[alfa], tenant_codes
  end

  def test_dashboard_without_archived_declaration_lists_all_tenants_as_before
    # arrange
    panel(tenancy: ArchivedTenancy.new)
    seed_orgs

    # act
    get "/backoffice", headers: as(1)

    # assert
    assert_equal %w[alfa beta delta gama], tenant_codes
    assert_nil toggle
  end

  def test_searchable_dashboard_hides_archived_and_shows_them_on_demand
    # arrange
    panel(tenancy: ArchivedSearchableTenancy.new)
    declare(:organizations)
    seed_orgs

    # act
    get "/backoffice", headers: as(1)
    hidden = tenant_codes
    hidden_toggle = toggle_link.text.squish
    get "/backoffice", params: { archived: 1 }, headers: as(1)
    hidden_field = dom.at_css("form.lb-query-form input[name=archived]")

    # assert
    assert_equal %w[alfa gama], hidden
    assert_equal "Show deactivated (2)", hidden_toggle
    assert_equal %w[alfa beta delta gama], tenant_codes
    assert_equal "1", hidden_field["value"]
  end

  def test_searchable_dashboard_toggle_count_follows_the_search
    # arrange
    panel(tenancy: ArchivedSearchableTenancy.new)
    declare(:organizations)
    seed_orgs

    # act
    get "/backoffice", params: { q: "bet" }, headers: as(1)

    # assert
    assert_empty tenant_codes
    assert_equal "Show deactivated (1)", toggle_link.text.squish
    assert_includes toggle_link["href"], "archived=1"
    assert_includes toggle_link["href"], "q=bet"
  end

  def test_searchable_dashboard_pagination_preserves_the_toggle
    # arrange
    panel(tenancy: ArchivedSearchableTenancy.new) { |config| config.page_size = 2 }
    declare(:organizations)
    seed_orgs

    # act
    get "/backoffice", params: { archived: 1 }, headers: as(1)
    hrefs = dom.css(".lb-pager a").map { |a| a["href"] }

    # assert
    assert_equal 2, tenant_codes.size
    refute_empty hrefs
    hrefs.each { |href| assert_includes href, "archived=1" }
  end

  def test_sidebar_switcher_hides_archived_tenants
    # arrange
    panel(tenancy: ArchivedTenancy.new)
    declare(:organizations)
    seed_orgs

    # act
    get "/backoffice/tenants/alfa", headers: as(1)
    links = dom.css("aside.lb-sidebar details.lb-switcher li a").map { |a| a["href"] }

    # assert
    assert_includes links, "/backoffice/tenants/gama"
    refute_includes links, "/backoffice/tenants/beta"
    refute_includes links, "/backoffice/tenants/delta"
  end

  def test_context_tenants_search_hides_archived_and_accepts_the_param
    # arrange
    panel(tenancy: ArchivedSearchableTenancy.new)
    declare(:organizations)
    seed_orgs

    # act
    get "/backoffice/context/tenants", params: { q: "" }, headers: as(1)
    hidden = Nokogiri::HTML.fragment(response.body).css("li a").map { |a| a["href"] }
    get "/backoffice/context/tenants", params: { q: "", archived: 1 }, headers: as(1)
    shown = Nokogiri::HTML.fragment(response.body).css("li a").map { |a| a["href"] }

    # assert
    assert_equal %w[alfa gama].map { |code| "/backoffice/tenants/#{code}" }, hidden
    assert_equal %w[alfa beta delta gama].map { |code| "/backoffice/tenants/#{code}" }, shown
  end

  def test_empty_context_search_links_to_the_archived_dashboard
    # arrange
    panel(tenancy: ArchivedSearchableTenancy.new)
    declare(:organizations, label: "Deactivated")
    seed_orgs

    # act
    get "/backoffice/context/tenants", params: { q: "beta" }, headers: as(1)
    link = Nokogiri::HTML.fragment(response.body).at_css("[data-lb-switcher-empty] a")

    # assert
    assert_equal "Show deactivated", link.text.squish
    assert_equal "/backoffice?archived=1", link["href"]
  end

  def test_empty_context_search_has_no_link_without_archived_declaration
    # arrange
    panel(tenancy: ArchivedSearchableTenancy.new)
    seed_orgs

    # act
    get "/backoffice/context/tenants", params: { q: "nada-existe" }, headers: as(1)
    fragment = Nokogiri::HTML.fragment(response.body)

    # assert
    assert fragment.at_css("[data-lb-switcher-empty]")
    assert_nil fragment.at_css("[data-lb-switcher-empty] a")
  end

  def test_direct_link_to_an_archived_tenant_still_opens
    # arrange
    panel(tenancy: ArchivedTenancy.new)
    declare(:organizations)
    seed_orgs

    # act
    get "/backoffice/tenants/beta", headers: as(1)
    get "/backoffice/tenants/beta/data/students", headers: as(1)

    # assert
    assert_response :ok
  end
end
