require "integration_helper"

class PagesIntegrationTest < PanelTest
  def setup
    super
    create_tenant_schemas
    configure_panel(permissions: { 1 => %i[view_dashboard view_tenant view_billing], 2 => %i[view_dashboard view_tenant] }, tenancy: FakeTenancy.new)
    @seen = []
  end

  def shared_label = I18n.t("lucid_backoffice.shared")
  def crumbs = dom.css("header.lb-topbar .lb-crumbs a, header.lb-topbar .lb-crumbs b").map { |node| [node.name, node.text.strip, node["href"]] }
  def card_labels = dom.css(".lb-cards .lb-card .lb-card-label").map { |node| node.text.squish }

  def declare_billing
    seen = @seen
    Lucid::Backoffice.register(:app) do |panel|
      panel.page(:billing, label: "Billing", permission: :view_billing) do |page|
        page.card(:mrr, label: "MRR", value: ->(ctx) { seen << [ctx.tenant, ctx.table, ctx.record, ctx.period.key]; 7 })
        page.section(:invoices, partial: "backoffice/sections/stats")
      end
    end
  end

  def declare_usage(context)
    seen = @seen
    Lucid::Backoffice.register(:app) do |panel|
      panel.page(:usage, label: "Usage", context: context, permission: :view_dashboard) do |page|
        page.card(:calls, label: "Calls", value: ->(ctx) { seen << ctx.tenant&.code; 3 })
      end
    end
  end

  def test_shared_page_renders_header_crumbs_period_cards_and_section
    # arrange
    declare_billing

    # act
    get "/backoffice/pages/billing", headers: as(1)

    # assert
    assert_response :ok
    assert_equal "Billing", dom.at_css("h1").text.strip
    assert_equal [["a", shared_label, "/backoffice"], ["b", "Billing", nil]], crumbs
    assert_equal %w[period=week period=month], dom.css("p.lb-period a").map { |a| URI(a["href"]).query }
    assert_equal ["MRR"], card_labels
    assert_equal "7", dom.at_css(".lb-cards .lb-card-value").text.squish
    assert_equal "none", dom.at_css("#stats-section")["data-tenant"]
  end

  def test_shared_page_card_context_has_no_tenant_table_nor_record
    # arrange
    declare_billing

    # act
    get "/backoffice/pages/billing", headers: as(1)

    # assert
    assert_equal [[nil, nil, nil, "week"]], @seen
  end

  def test_page_period_param_is_applied_to_the_cards
    # arrange
    declare_billing

    # act
    get "/backoffice/pages/billing", params: { period: "month" }, headers: as(1)

    # assert
    assert_equal [[nil, nil, nil, "month"]], @seen
    assert_equal "lb-active", dom.css("p.lb-period a")[1]["class"]
  end

  def test_page_without_cards_has_no_period_nor_cards
    # arrange
    Lucid::Backoffice.register(:app) do |panel|
      panel.page(:billing, label: "Billing", permission: :view_billing) { |page| page.section(:invoices, partial: "backoffice/sections/stats") }
    end

    # act
    get "/backoffice/pages/billing", headers: as(1)

    # assert
    assert_response :ok
    assert_empty dom.css(".lb-period")
    assert_empty dom.css(".lb-cards")
    assert dom.at_css("#stats-section")
  end

  def test_operator_without_the_page_permission_is_forbidden
    # arrange
    declare_billing

    # act
    get "/backoffice/pages/billing", headers: as(2)

    # assert
    assert_response :forbidden
    assert_empty @seen
  end

  def test_unknown_page_is_not_found
    # arrange
    declare_billing

    # act
    get "/backoffice/pages/inexistente", headers: as(1)

    # assert
    assert_response :not_found
  end

  def test_unknown_page_in_the_tenant_route_is_not_found
    # arrange
    declare_billing

    # act
    get "/backoffice/tenants/alfa/pages/inexistente", headers: as(1)

    # assert
    assert_response :not_found
  end

  def test_tenant_page_runs_cards_inside_tenancy_with_the_route_tenant
    # arrange
    declare_usage(:tenant)
    inside = []
    tenancy = FakeTenancy.new
    tenancy.define_singleton_method(:with) { |tenant, &block| inside << tenant.code; block.call }
    Lucid::Backoffice.configuration.tenancy = tenancy

    # act
    get "/backoffice/tenants/alfa/pages/usage", headers: as(1)

    # assert
    assert_response :ok
    assert_equal ["alfa"], @seen
    assert_includes inside, "alfa"
    assert_equal "Usage", dom.at_css("h1").text.strip
    assert_equal [["a", shared_label, "/backoffice"], ["a", "Escola alfa", "/backoffice/tenants/alfa"], ["b", "Usage", nil]], crumbs
    assert_equal ["Calls"], card_labels
  end

  def test_tenant_page_section_receives_the_tenant
    # arrange
    Lucid::Backoffice.register(:app) do |panel|
      panel.page(:usage, label: "Usage", context: :tenant) { |page| page.section(:stats, partial: "backoffice/sections/stats") }
    end

    # act
    get "/backoffice/tenants/beta/pages/usage", headers: as(1)

    # assert
    assert_equal "beta", dom.at_css("#stats-section")["data-tenant"]
  end

  def test_tenant_page_is_not_found_in_the_shared_route
    # arrange
    declare_usage(:tenant)

    # act
    get "/backoffice/pages/usage", headers: as(1)

    # assert
    assert_response :not_found
    assert_empty @seen
  end

  def test_shared_page_is_not_found_in_the_tenant_route
    # arrange
    declare_billing

    # act
    get "/backoffice/tenants/alfa/pages/billing", headers: as(1)

    # assert
    assert_response :not_found
    assert_empty @seen
  end

  def test_any_page_responds_in_both_routes
    # arrange
    declare_usage(:any)

    # act
    get "/backoffice/pages/usage", headers: as(1)
    shared_status = response.status
    get "/backoffice/tenants/alfa/pages/usage", headers: as(1)

    # assert
    assert_equal 200, shared_status
    assert_response :ok
    assert_equal [nil, "alfa"], @seen
  end

  def test_tenant_page_with_an_unknown_tenant_is_not_found
    # arrange
    declare_usage(:tenant)

    # act
    get "/backoffice/tenants/zeta/pages/usage", headers: as(1)

    # assert
    assert_response :not_found
  end

  def test_page_permission_is_evaluated_with_the_tenant_in_the_context
    # arrange
    contexts = []
    Lucid::Backoffice.configuration.authorize = lambda do |_operator, permission, context|
      contexts << context if permission == :view_billing
      true
    end
    Lucid::Backoffice.register(:app) { |panel| panel.page(:billing, label: "Billing", context: :any, permission: :view_billing) }

    # act
    get "/backoffice/tenants/alfa/pages/billing", headers: as(1)

    # assert
    assert_response :ok
    assert_equal ["alfa"], contexts.map { |context| context[:tenant].code }
  end

  def test_card_with_its_own_permission_is_hidden_and_not_evaluated_when_denied
    # arrange
    called = false
    Lucid::Backoffice.register(:app) do |panel|
      panel.page(:billing, label: "Billing", permission: :view_billing) do |page|
        page.card(:secret, label: "Secret", permission: :reveal, value: ->(_ctx) { called = true })
        page.card(:open, label: "Open", value: ->(_ctx) { 5 })
      end
    end

    # act
    get "/backoffice/pages/billing", headers: as(1)

    # assert
    assert_equal ["Open"], card_labels
    refute called
  end

  def test_failing_card_is_reported_and_rendered_as_error_when_raising_is_off
    # arrange
    Lucid::Backoffice.register(:app) do |panel|
      panel.page(:billing, label: "Billing", permission: :view_billing) do |page|
        page.card(:flaky, label: "Flaky", value: ->(_ctx) { raise "boom" })
        page.card(:fine, label: "Fine", value: ->(_ctx) { 5 })
      end
    end
    Lucid::Backoffice.configuration.raise_render_errors = false

    # act
    get "/backoffice/pages/billing", headers: as(1)

    # assert
    assert_response :ok
    assert_equal 2, dom.css(".lb-cards .lb-card").size
    assert_includes dom.css(".lb-cards .lb-card")[0]["class"].split, "lb-card-error"
  end

  def test_failing_card_raises_when_raising_is_on
    # arrange
    Lucid::Backoffice.register(:app) do |panel|
      panel.page(:billing, label: "Billing", permission: :view_billing) { |page| page.card(:flaky, label: "Flaky", value: ->(_ctx) { raise "boom" }) }
    end
    Lucid::Backoffice.configuration.raise_render_errors = true

    # act
    error = assert_raises(RuntimeError) { get "/backoffice/pages/billing", headers: as(1) }

    # assert
    assert_equal "boom", error.message
  end

  def test_failing_section_follows_the_render_errors_rule
    # arrange
    Lucid::Backoffice.register(:app) do |panel|
      panel.page(:billing, label: "Billing", permission: :view_billing) { |page| page.section(:boom, partial: "backoffice/sections/boom") }
    end
    Lucid::Backoffice.configuration.raise_render_errors = false

    # act
    get "/backoffice/pages/billing", headers: as(1)

    # assert
    assert_response :ok
    assert_equal "Billing", dom.at_css("h1").text.strip
    assert_equal "—", dom.at_css("section.lb-section.lb-section-error").text.strip
  end

  def test_failing_section_raises_when_raising_is_on
    # arrange
    Lucid::Backoffice.register(:app) do |panel|
      panel.page(:billing, label: "Billing", permission: :view_billing) { |page| page.section(:boom, partial: "backoffice/sections/boom") }
    end
    Lucid::Backoffice.configuration.raise_render_errors = true

    # act
    error = assert_raises(StandardError) { get "/backoffice/pages/billing", headers: as(1) }

    # assert
    assert_includes error.message, "boom-section"
  end

  def test_pages_do_not_exist_without_declaration
    # arrange
    # act
    get "/backoffice/pages/billing", headers: as(1)

    # assert
    assert_response :not_found
  end

  def test_page_requires_an_operator
    # arrange
    declare_billing

    # act
    get "/backoffice/pages/billing"

    # assert
    assert_redirected_to "/login"
    assert_empty @seen
  end
end
