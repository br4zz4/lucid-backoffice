require "integration_helper"

class PanelIntegrationTest < PanelTest
  Plugin = Struct.new(:cards)

  def setup
    super
    @periods = []
  end

  def register_app(permission: :view_dashboard)
    periods = @periods
    Lucid::Backoffice.register(:app) do |panel|
      panel.card(:students_total, label: "Alunos", permission: permission, value: lambda { |period|
        periods << period
        connection_count = ActiveRecord::Base.lease_connection.select_value(
          "SELECT COUNT(*) FROM students WHERE created_at BETWEEN #{ActiveRecord::Base.connection.quote(period.range.begin)} " \
          "AND #{ActiveRecord::Base.connection.quote(period.range.end)}"
        )
        connection_count.to_i
      })
      panel.menu(label: "Escolas", path: "/backoffice-app/organizations", permission: :manage_organizations)
    end
  end

  def register_plugin
    Lucid::Backoffice.register(:errors) do |panel|
      panel.permission :view_errors
      panel.menu(label: "Erros", path: "/backoffice/errors", permission: :view_errors)
      panel.card(:errors_total, label: "Erros", permission: :view_errors, value: ->(_period) { 5 })
      panel.tenant_section(:errors, partial: "plugin_errors/section", permission: :view_errors)
    end
  end

  def card_texts = dom.css(".lb-card").map { |card| card.text.squish }
  def nav_labels = dom.css("aside.lb-sidebar nav a:not(.lb-nav-table)").map { |a| a.text.strip }

  def test_dashboard_card_value_receives_week_period_by_default
    # arrange
    configure_panel(permissions: { 1 => %i[view_dashboard] })
    register_app
    insert_student(created_at: 2.days.ago)
    insert_student(created_at: 20.days.ago)

    # act
    get "/backoffice", headers: as(1)

    # assert
    assert_equal ["Alunos 1"], card_texts
    assert_equal "week", @periods.sole.key
    assert_in_delta 7.days.to_f, @periods.sole.range.end - @periods.sole.range.begin, 5
  end

  def test_dashboard_period_toggle_changes_the_range
    # arrange
    configure_panel(permissions: { 1 => %i[view_dashboard] })
    register_app
    insert_student(created_at: 2.days.ago)
    insert_student(created_at: 20.days.ago)

    # act
    get "/backoffice", params: { period: "month" }, headers: as(1)

    # assert
    assert_equal ["Alunos 2"], card_texts
    assert_equal "month", @periods.sole.key
    assert_in_delta 30.days.to_f, @periods.sole.range.end - @periods.sole.range.begin, 5
    assert_equal "lb-active", dom.css("p.lb-period a")[1]["class"]
    assert_equal ["period=week", "period=month"], dom.css("p.lb-period a").map { |a| URI(a["href"]).query }
  end

  def test_dashboard_header_uses_the_configured_title_and_only_the_context_in_the_topbar
    # arrange
    configure_panel(permissions: { 1 => %i[view_dashboard] }) { |config| config.title = "Luneta Ops" }

    # act
    get "/backoffice", headers: as(1)

    # assert
    assert_equal "Luneta Ops", dom.at_css(".lb-page-head h1").text.strip
    assert_empty dom.css("header.lb-topbar .lb-crumbs a")
    assert_empty dom.css("header.lb-topbar .lb-crumbs .lb-crumb-sep")
  end

  def test_dashboard_lists_tenants_in_a_table_with_clickable_rows_and_search
    # arrange
    configure_panel(permissions: { 1 => %i[view_dashboard view_tenant] }, tenancy: FakeTenancy.new)

    # act
    get "/backoffice", headers: as(1)
    rows = dom.css("table.lb-table tr[data-lb-href]")

    # assert
    assert_equal ["/backoffice/tenants/alfa", "/backoffice/tenants/beta"], rows.map { |tr| tr["data-lb-href"] }
    assert dom.at_css("input[type=search][data-lb-filter-rows]")
    assert_empty dom.css(".lb-enter")
    assert_empty dom.css("ul.lb-list")
    cells = rows.first.css("td")
    assert_equal "/backoffice/tenants/alfa", cells[0].at_css("a")["href"]
    assert_includes cells[0].text, "Escola alfa"
    assert cells[0].at_css(".lb-avatar")
    assert_equal "alfa", cells[1].text.strip
    assert cells[1].at_css(".lb-id") || cells[1]["class"].to_s.include?("lb-id")
    assert_equal "alfa", cells[2].text.strip
  end

  def test_dashboard_card_is_hidden_without_its_permission
    # arrange
    configure_panel(permissions: { 1 => %i[view_dashboard] })
    register_app(permission: :view_students_total)

    # act
    get "/backoffice", headers: as(1)

    # assert
    assert_response :ok
    assert_empty card_texts
    assert_empty @periods
  end

  def test_dashboard_card_is_shown_with_its_permission
    # arrange
    configure_panel(permissions: { 1 => %i[view_dashboard view_students_total] })
    register_app(permission: :view_students_total)

    # act
    get "/backoffice", headers: as(1)

    # assert
    assert_equal ["Alunos 0"], card_texts
  end

  def test_dashboard_lists_tenants_with_label_only_with_view_tenant
    # arrange
    configure_panel(permissions: { 1 => %i[view_dashboard view_tenant], 2 => %i[view_dashboard] }, tenancy: FakeTenancy.new)

    # act
    get "/backoffice", headers: as(1)
    with = dom.css("table.lb-table tr[data-lb-href]").map { |tr| tr.css("td").first.text.squish }
    get "/backoffice", headers: as(2)

    # assert
    assert_equal 2, with.size
    assert_includes with.first, "Escola alfa"
    assert_includes with.last, "Escola beta"
    assert_empty dom.css("tr[data-lb-href]")
    assert_nil dom.at_css("input[data-lb-filter-rows]")
  end

  def test_menu_item_shows_only_with_permission
    # arrange
    configure_panel(permissions: { 1 => %i[view_dashboard manage_organizations], 2 => %i[view_dashboard] })
    register_app

    # act
    get "/backoffice", headers: as(1)
    allowed = nav_labels
    get "/backoffice", headers: as(2)

    # assert
    assert_includes allowed, "Escolas"
    refute_includes nav_labels, "Escolas"
  end

  def test_nav_shows_data_and_activity_only_with_permissions
    # arrange
    configure_panel(permissions: { 1 => %i[view_dashboard browse view_activity], 2 => %i[view_dashboard] })

    # act
    get "/backoffice", headers: as(1)
    full = [nav_labels, dom.css("aside.lb-sidebar .lb-nav-data").size]
    get "/backoffice", headers: as(2)

    # assert
    assert_includes full.first, "Activity"
    assert_equal 1, full.last
    refute_includes nav_labels, "Activity"
    assert_nil dom.at_css("aside.lb-sidebar .lb-nav-data")
  end

  def test_plugin_menu_card_and_section_appear_for_operator_with_permission
    # arrange
    create_tenant_schemas
    configure_panel(permissions: { 1 => %i[view_dashboard view_tenant view_errors] }, tenancy: FakeTenancy.new)
    register_plugin

    # act
    get "/backoffice", headers: as(1)
    dashboard_menu = nav_labels
    dashboard_cards = card_texts
    get "/backoffice/tenants/alfa", headers: as(1)

    # assert
    assert_includes dashboard_menu, "Erros"
    assert_equal ["Erros 5"], dashboard_cards
    assert_equal "Erros de alfa", dom.at_css("#errors-section").text
    assert_includes Lucid::Backoffice::Registry.permissions, :view_errors
  end

  def test_plugin_pieces_are_hidden_without_the_permission
    # arrange
    create_tenant_schemas
    configure_panel(permissions: { 1 => %i[view_dashboard view_tenant] }, tenancy: FakeTenancy.new)
    register_plugin

    # act
    get "/backoffice", headers: as(1)
    menu = nav_labels
    cards = card_texts
    get "/backoffice/tenants/alfa", headers: as(1)

    # assert
    refute_includes menu, "Erros"
    assert_empty cards
    assert_nil dom.at_css("#errors-section")
  end

  def test_app_screen_inherits_layout_authentication_and_authorization
    # arrange
    configure_panel(permissions: { 1 => %i[manage_organizations view_dashboard], 2 => %i[view_dashboard] })
    register_app

    # act
    get "/backoffice-app/organizations"
    anonymous = [response.status, @authenticate_calls]
    get "/backoffice-app/organizations", headers: as(2)
    denied = response.status
    get "/backoffice-app/organizations", headers: as(1)

    # assert
    assert_equal [302, 1], anonymous
    assert_equal 403, denied
    assert_response :ok
    assert_equal "Escolas", dom.at_css("main.lb-main h1").text
    assert dom.at_css("aside.lb-sidebar .lb-brand")
    assert dom.at_css("link[href^='/backoffice/assets/lucid_backoffice.css']")
    assert_includes nav_labels, "Escolas"
  end

  def test_config_layout_overrides_the_layout
    # arrange
    configure_panel(permissions: { 1 => %i[view_dashboard] }) { |config| config.layout = "dummy_layout" }

    # act
    get "/backoffice", headers: as(1)

    # assert
    assert dom.at_css("#custom")
    assert_nil dom.at_css("nav.lb-nav")
  end

  def test_app_view_path_overrides_the_gem_partial
    # arrange
    configure_panel(permissions: { 1 => %i[view_dashboard] })
    register_plugin
    override = File.expand_path("../dummy/override_views", __dir__)
    original = ActionController::Base.view_paths
    ActionController::Base.prepend_view_path(override)
    Lucid::Backoffice.register(:errors) { |panel| panel.card(:errors_total, label: "Erros", value: ->(_period) { 5 }) }

    # act
    begin
      get "/backoffice", headers: as(1)
    ensure
      ActionController::Base.view_paths = original
    end

    # assert
    assert_equal ["Erros=5"], dom.css(".app-card").map(&:text)
    assert_empty dom.css(".lb-card")
  end

  def test_gem_partial_is_used_without_the_override
    # arrange
    configure_panel(permissions: { 1 => %i[view_dashboard] })
    Lucid::Backoffice.register(:errors) { |panel| panel.card(:errors_total, label: "Erros", value: ->(_period) { 5 }) }

    # act
    get "/backoffice", headers: as(1)

    # assert
    assert_empty dom.css(".app-card")
    assert_equal 1, dom.css(".lb-card").size
  end

  def test_css_asset_is_served_without_authentication
    # arrange
    path = "/backoffice/assets/lucid_backoffice.css"

    # act
    get path

    # assert
    assert_response :ok
    assert_equal "text/css", response.media_type
    assert_includes response.body, "--lb-brand"
    refute_match(/tailwind|stimulus/i, response.body)
  end

  def test_js_asset_is_served_without_authentication
    # arrange
    path = "/backoffice/assets/lucid_backoffice.js"

    # act
    get path

    # assert
    assert_response :ok
    assert_match(%r{javascript}, response.media_type)
    refute_match(/tailwind|stimulus/i, response.body)
  end

  def test_other_asset_names_are_not_served
    # arrange
    paths = ["/backoffice/assets/other.css", "/backoffice/assets/..%2Fengine.rb", "/backoffice/assets/lucid_backoffice.css.rb"]

    # act
    results = paths.map do
      begin
        get _1
        response.status
      rescue ActionController::RoutingError
        404
      end
    end

    # assert
    assert_equal [404] * 3, results
  end

  def test_brand_color_and_title_come_from_configuration
    # arrange
    configure_panel(permissions: { 1 => %i[view_dashboard] }) do |config|
      config.brand_color = "#3300cc"
      config.title = "Luneta Ops"
    end

    # act
    get "/backoffice", headers: as(1)
    title = dom.at_css("title").text
    stylesheet = dom.at_css("link[href^='/backoffice/assets/theme.css']")["href"]
    get stylesheet

    # assert
    assert_equal "Luneta Ops", title
    assert_nil dom.at_css("style")
    assert_response :ok
    assert_includes response.body, "--lb-accent:#3300cc"
    assert_includes response.body, "--lb-on-accent:#fff"
  end

  def test_layout_uses_no_tailwind_or_stimulus
    # arrange
    configure_panel(permissions: { 1 => %i[view_dashboard browse] })

    # act
    get "/backoffice", headers: as(1)

    # assert
    refute_match(/tailwind|stimulus|data-controller/i, response.body)
  end

  def test_sign_out_link_uses_configured_path
    # arrange
    configure_panel(permissions: { 1 => %i[view_dashboard] }) { |config| config.sign_out_path = -> { "/logout" } }

    # act
    get "/backoffice", headers: as(1)

    # assert
    assert_equal "/logout", dom.at_css("a.lb-signout")["href"]
  end

  def test_sign_out_defaults_to_a_get_link_without_form
    # arrange
    configure_panel(permissions: { 1 => %i[view_dashboard] }) { |config| config.sign_out_path = -> { "/logout" } }

    # act
    get "/backoffice", headers: as(1)

    # assert
    link = dom.at_css("a.lb-signout")
    assert_equal "/logout", link["href"]
    assert_equal "Sign out", link.text.strip
    assert_empty dom.css("form.lb-signout-form")
    assert_empty dom.css("[type=submit].lb-signout")
  end

  def test_sign_out_with_delete_renders_a_form_button
    # arrange
    configure_panel(permissions: { 1 => %i[view_dashboard] }) do |config|
      config.sign_out_path = -> { "/logout" }
      config.sign_out_method = :delete
    end

    # act
    with_forgery_protection { get "/backoffice", headers: as(1) }

    # assert
    form = dom.at_css("form.lb-signout-form")
    assert_equal "post", form["method"]
    assert_equal "/logout", form["action"]
    assert_equal "delete", form.at_css("input[name=_method]")["value"]
    assert_predicate form.at_css("input[name=authenticity_token]")["value"], :present?
    button = form.at_css(".lb-signout[type=submit]")
    assert_equal "Sign out", button["value"] || button.text.strip
    assert_empty dom.css("a.lb-signout")
  end

  def test_sign_out_renders_nothing_without_a_path
    # arrange
    configure_panel(permissions: { 1 => %i[view_dashboard] }) { |config| config.sign_out_method = :delete }

    # act
    get "/backoffice", headers: as(1)

    # assert
    assert_empty dom.css(".lb-signout")
    assert_empty dom.css("form.lb-signout-form")
  end

  def test_pt_br_locale_translates_the_panel
    # arrange
    configure_panel(permissions: { 1 => %i[view_dashboard browse view_activity] })
    register_app

    # act
    I18n.with_locale(:"pt-BR") { get "/backoffice", headers: as(1) }

    # assert
    assert_includes dom.at_css("aside.lb-sidebar .lb-nav-data").text, "Dados"
    assert_includes nav_labels, "Atividade"
    assert_equal ["Semana", "Mês"], dom.css("p.lb-period a").map(&:text)
    assert_equal "pt-BR", dom.at_css("html")["lang"]
  end

  def test_activity_screen_renders_in_pt_br_without_extra_gems
    # arrange
    configure_panel(permissions: { 1 => %i[view_activity] })
    Lucid::Backoffice::Activity::Event.create!(name: "x.y", actor_type: "System", occurred_at: Time.current)

    # act
    I18n.with_locale(:"pt-BR") { get "/backoffice/activity", headers: as(1) }

    # assert
    assert_response :ok
    assert_includes response.body, "x.y"
  end

  def test_activity_screen_renders_in_en
    # arrange
    configure_panel(permissions: { 1 => %i[view_activity] })
    Lucid::Backoffice::Activity::Event.create!(name: "x.y", actor_type: "System", occurred_at: Time.current)

    # act
    I18n.with_locale(:en) { get "/backoffice/activity", headers: as(1) }

    # assert
    assert_response :ok
    assert_includes nav_labels, "Activity"
  end

  def test_en_and_pt_br_define_the_same_keys
    # arrange
    flatten = lambda do |hash, prefix = nil|
      hash.flat_map { |key, value| value.is_a?(Hash) ? flatten.call(value, [prefix, key].compact.join(".")) : [[prefix, key].compact.join(".")] }
    end

    # act
    translations = I18n.backend.translations(do_init: true)
    en = flatten.call(translations[:en][:lucid_backoffice])
    pt = flatten.call(translations[:"pt-BR"][:lucid_backoffice])

    # assert
    assert_empty en - pt
    assert_empty pt - en
    assert_operator en.size, :>, 10
  end

  def head_links = dom.css("head link[rel=stylesheet]").map { _1["href"] }

  def test_default_page_links_default_css_theme_css_and_js_in_order
    # arrange
    configure_panel(permissions: { 1 => %i[view_dashboard] })

    # act
    get "/backoffice", headers: as(1)

    # assert
    hrefs = head_links
    assert_equal 2, hrefs.size
    assert hrefs[0].start_with?("/backoffice/assets/lucid_backoffice.css?v=#{Lucid::Backoffice::VERSION}")
    assert hrefs[1].start_with?("/backoffice/assets/theme.css?v=#{Lucid::Backoffice::Theme.digest}")
    assert dom.at_css("head script[src^='/backoffice/assets/lucid_backoffice.js?v='][defer]")
    assert_equal "#11131c", dom.at_css("meta[name='theme-color']")["content"]
  end

  def test_replaced_stylesheet_drops_the_gem_css_and_keeps_theme_and_custom
    # arrange
    configure_panel(permissions: { 1 => %i[view_dashboard] }) { |config| config.stylesheet = ["/mine.css", "https://cdn.example/x.css"] }

    # act
    get "/backoffice", headers: as(1)

    # assert
    hrefs = head_links
    assert_equal 3, hrefs.size
    assert hrefs[0].start_with?("/backoffice/assets/theme.css")
    assert_equal ["/mine.css", "https://cdn.example/x.css"], hrefs.drop(1)
    refute(hrefs.any? { _1.include?("lucid_backoffice.css") })
  end

  def test_extra_stylesheets_come_after_the_default
    # arrange
    configure_panel(permissions: { 1 => %i[view_dashboard] }) { |config| config.extra_stylesheets = ["/extra.css"] }

    # act
    get "/backoffice", headers: as(1)

    # assert
    hrefs = head_links
    assert_equal 3, hrefs.size
    assert hrefs[0].include?("lucid_backoffice.css")
    assert hrefs[1].include?("theme.css")
    assert_equal "/extra.css", hrefs[2]
  end

  def test_extra_stylesheets_come_after_a_replacement
    # arrange
    configure_panel(permissions: { 1 => %i[view_dashboard] }) do |config|
      config.stylesheet = "/mine.css"
      config.extra_stylesheets = ["/extra.css"]
    end

    # act
    get "/backoffice", headers: as(1)

    # assert
    assert_equal ["/mine.css", "/extra.css"], head_links.drop(1)
  end

  def test_nil_stylesheet_links_only_the_theme
    # arrange
    configure_panel(permissions: { 1 => %i[view_dashboard] }) { |config| config.stylesheet = nil }

    # act
    get "/backoffice", headers: as(1)

    # assert
    hrefs = head_links
    assert_equal 1, hrefs.size
    assert hrefs[0].start_with?("/backoffice/assets/theme.css")
  end

  def test_theme_css_is_served_with_content_type_and_nosniff
    # arrange
    configure_panel { |config| config.brand_color = "#ff0066" }

    # act
    get "/backoffice/assets/theme.css"

    # assert
    assert_response :ok
    assert_equal "text/css", response.media_type
    assert_equal "nosniff", response.headers["X-Content-Type-Options"]
    assert_equal Lucid::Backoffice::Theme.css, response.body
    assert response.headers["ETag"]
  end

  def test_theme_css_answers_304_for_a_matching_etag
    # arrange
    configure_panel
    get "/backoffice/assets/theme.css"
    etag = response.headers["ETag"]

    # act
    get "/backoffice/assets/theme.css", headers: { "If-None-Match" => etag }

    # assert
    assert_response :not_modified
  end

  def test_theme_css_etag_changes_with_the_configuration
    # arrange
    configure_panel
    get "/backoffice/assets/theme.css"
    before = response.headers["ETag"]
    Lucid::Backoffice.configuration.brand_color = "#ff0066"

    # act
    get "/backoffice/assets/theme.css", headers: { "If-None-Match" => before }

    # assert
    assert_response :ok
    refute_equal before, response.headers["ETag"]
  end

  def test_static_assets_carry_nosniff_etag_and_answer_304
    # arrange
    path = "/backoffice/assets/lucid_backoffice.css"
    get path
    etag = response.headers["ETag"]
    nosniff = response.headers["X-Content-Type-Options"]

    # act
    get path, headers: { "If-None-Match" => etag }

    # assert
    assert_equal "nosniff", nosniff
    assert etag
    assert_response :not_modified
    assert_equal "nosniff", response.headers["X-Content-Type-Options"]
  end

  def test_unknown_asset_name_is_not_found
    # arrange
    configure_panel

    # act
    status = begin
      get "/backoffice/assets/unknown.css"
      response.status
    rescue ActionController::RoutingError
      404
    end

    # assert
    assert_equal 404, status
  end

  def test_custom_layout_can_render_the_head_partial
    # arrange
    configure_panel(permissions: { 1 => %i[view_dashboard] }) { |config| config.layout = "dummy_head_layout" }

    # act
    get "/backoffice", headers: as(1)

    # assert
    assert dom.at_css("#custom-head")
    assert_nil dom.at_css("nav.lb-nav")
    assert_equal 2, head_links.size
    assert head_links[1].start_with?("/backoffice/assets/theme.css")
    assert dom.at_css("script[src^='/backoffice/assets/lucid_backoffice.js']")
  end

  def static_css
    get "/backoffice/assets/lucid_backoffice.css"
    response.body
  end

  def css_rules(css, selector_pattern)
    css.scan(/([^{}]*#{selector_pattern}[^{}]*)\{([^}]*)\}/m).map { |selector, body| [selector.strip, body] }
  end

  def test_static_css_hard_codes_neither_a_black_background_nor_the_lime_accent
    # arrange
    css = nil

    # act
    css = static_css

    # assert
    refute_includes css, "--lb-bg: #000"
    refute_includes css, "--lb-accent: #c6ff00"
    refute_match(/#c6ff00/i, css)
    refute_match(/background(-color)?:\s*#000\b/i, css)
  end

  def test_static_css_paints_the_current_sidebar_item_with_the_accent_and_no_shadow
    # arrange
    css = static_css

    # act
    rules = css_rules(css, 'aria-current="page"').select { |selector, _| selector.include?("lb-nav") }
    body = rules.map(&:last).join(" ")

    # assert
    refute_empty rules, "missing aria-current rule for the sidebar nav"
    assert_includes body, "var(--lb-accent)"
    assert_includes body, "var(--lb-on-accent)"
    refute_includes body, "box-shadow"
  end

  def test_static_css_cards_have_a_tinted_background_and_a_full_border_without_a_top_strip
    # arrange
    css = static_css

    # act
    card = css[/\.lb-card\s*\{[^}]*\}/m]

    # assert
    assert card, "missing .lb-card rule"
    assert_includes card, "border: 1px solid var(--lb-tone)"
    assert_match(/color-mix\([^)]*var\(--lb-tone\)\s*10%/, card)
    refute_match(/\.lb-card::before/, css)
  end

  def test_static_css_scopes_the_nav_data_heading_under_lb_with_the_small_font
    # arrange
    css = static_css

    # act
    rules = css_rules(css, "lb-nav-data h3").reject { |selector, _| selector.include?("::before") }
    scoped = rules.select { |selector, _| selector.split(",").any? { |part| part.strip == ".lb .lb-nav-data h3" } }

    # assert
    assert scoped.any? { |_, body| body.include?("font-size: .68rem") }, "missing .lb .lb-nav-data h3 with .68rem"
    refute_match(/(\A|\})\s*(\.lb-nav-main h3,\s*)?\.lb-nav-data h3\s*\{/, css)
    refute_match(/(\A|[},])\s*\.lb-nav-data h3\s*\{/, css)
  end

  def test_static_css_flash_has_no_thick_left_border
    # arrange
    css = static_css

    # act
    flash = css_rules(css, '\.lb-flash\b').map(&:last).join(" ")

    # assert
    refute_empty flash
    refute_includes flash, "border-left-width"
  end

  def test_static_css_defines_the_button_hierarchy
    # arrange
    css = static_css

    # act
    missing = %w[lb-button-primary lb-button-secondary lb-button-danger lb-button-ghost].reject { |name| css.include?(".#{name}") }

    # assert
    assert_empty missing
  end

  def test_static_css_toggles_the_scheme_icon_by_the_scheme_attribute
    # arrange
    css = static_css

    # act
    rules = css_rules(css, '\.lb-scheme')

    # assert
    refute_empty rules, "missing .lb-scheme rules"
    assert rules.any? { |selector, _| selector.include?("data-lb-scheme") }, "icon toggle must depend on [data-lb-scheme]"
  end
end

class TenantSearchIntegrationTest < PanelTest
  ALL = %i[view_dashboard view_tenant].freeze

  class SearchableTenancy < FakeTenancy
    class << self
      attr_accessor :codes
    end

    def tenants = self.class.codes.map { |code| Tenant.new(code) }
    def schema_for(tenant) = tenant ? "alfa" : "public"

    def search(query, limit:, offset:)
      term = query.to_s.strip.downcase
      matching = tenants.select { |tenant| term.empty? || tenant.code.downcase.include?(term) }
      matching.sort_by(&:code).drop(offset).first(limit)
    end

    def count(query) = search(query, limit: tenants.size, offset: 0).size
  end

  class PlainTenancy < FakeTenancy
    def tenants = (1..30).map { |n| Tenant.new(format("p%02d", n)) }
    def schema_for(tenant) = tenant ? "alfa" : "public"
  end

  def setup
    super
    create_tenant_schemas
    SearchableTenancy.codes = (1..300).map { |n| format("t%03d", n) }
  end

  def shared(key) = I18n.t("lucid_backoffice.#{key}", raise: true)
  def switcher = dom.at_css("aside.lb-sidebar details.lb-switcher[data-lb-switcher]")
  def list_links = switcher.css("ul[data-lb-switcher-list] li a").map { |a| a["href"] }
  def fragment = Nokogiri::HTML.fragment(response.body)
  def fragment_links = fragment.css("li a").map { |a| a["href"] }
  def tenant_path(code) = "/backoffice/tenants/#{code}"
  def visit(*codes) = codes.each { |code| get tenant_path(code), headers: as(1) }

  def configure_searchable(permissions: { 1 => ALL, 2 => %i[view_dashboard] }, &block)
    configure_panel(permissions: permissions, tenancy: SearchableTenancy.new, &block)
  end

  def test_switcher_lists_only_the_recents_under_the_recent_heading
    # arrange
    configure_searchable

    # act
    visit("t010", "t020")
    get tenant_path("t030"), headers: as(1)

    # assert
    assert_equal %w[t030 t020 t010].map { |code| tenant_path(code) }, list_links
    assert switcher.css(".lb-switcher-pop small").any? { |node| node.text.squish == shared(:recent_tenants) }
  end

  def test_switcher_html_does_not_carry_the_other_tenants
    # arrange
    configure_searchable

    # act
    visit("t010", "t020")
    get tenant_path("t030"), headers: as(1)

    # assert
    refute_includes response.body, "t150"
    refute_includes response.body, "t299"
    refute_includes response.body, "t001"
  end

  def test_switcher_recents_are_limited_to_five_without_duplicates
    # arrange
    configure_searchable

    # act
    visit("t001", "t002", "t003", "t004", "t005", "t006", "t007")
    get tenant_path("t003"), headers: as(1)

    # assert
    assert_equal %w[t003 t007 t006 t005 t004].map { |code| tenant_path(code) }, list_links
  end

  def test_switcher_search_input_points_at_the_remote_search_and_links_to_see_all
    # arrange
    configure_searchable

    # act
    visit("t010")
    get tenant_path("t010"), headers: as(1)
    pop = switcher.at_css(".lb-switcher-pop")
    see_all = pop.css("a").find { |a| a.text.squish == shared(:all_tenants) }

    # assert
    assert_equal "/backoffice/context/tenants", pop.at_css("input[data-lb-switcher-search]")["data-lb-switcher-url"]
    assert see_all
    assert_equal "/backoffice", see_all["href"]
  end

  def test_switcher_without_search_keeps_the_full_list_of_version_0_7_0
    # arrange
    configure_panel(permissions: { 1 => ALL }, tenancy: PlainTenancy.new)

    # act
    get tenant_path("p05"), headers: as(1)
    pop = switcher.at_css(".lb-switcher-pop")

    # assert
    assert_equal 30, list_links.size
    assert_nil pop.at_css("input[data-lb-switcher-search]")["data-lb-switcher-url"]
    assert_empty pop.css("a").select { |a| a.text.squish == shared(:all_tenants) }
    assert_empty pop.css("small").select { |node| node.text.include?(shared(:recent_tenants)) }
  end

  def test_search_endpoint_returns_matching_items_case_insensitive_ordered_by_identifier
    # arrange
    SearchableTenancy.codes = %w[Blue-2 blue-1 azul red-blue zulu]
    configure_searchable

    # act
    get "/backoffice/context/tenants", params: { q: "BLUE" }, headers: as(1)

    # assert
    assert_response :ok
    assert_equal %w[Blue-2 blue-1 red-blue].sort.map { |code| tenant_path(code) }, fragment_links
  end

  def test_search_endpoint_returns_at_most_twenty_items
    # arrange
    configure_searchable

    # act
    get "/backoffice/context/tenants", params: { q: "t" }, headers: as(1)

    # assert
    assert_equal 20, fragment_links.size
    assert_equal (1..20).map { |n| tenant_path(format("t%03d", n)) }, fragment_links
  end

  def test_search_endpoint_with_empty_query_lists_the_first_twenty
    # arrange
    configure_searchable

    # act
    get "/backoffice/context/tenants", headers: as(1)

    # assert
    assert_response :ok
    assert_equal 20, fragment_links.size
  end

  def test_search_endpoint_without_results_renders_the_empty_marker
    # arrange
    configure_searchable

    # act
    get "/backoffice/context/tenants", params: { q: "nada-existe" }, headers: as(1)

    # assert
    assert_response :ok
    assert_empty fragment_links
    assert fragment.at_css("p[data-lb-switcher-empty]")
  end

  def test_search_endpoint_is_a_fragment_that_is_never_cached
    # arrange
    configure_searchable

    # act
    get "/backoffice/context/tenants", params: { q: "t00" }, headers: as(1)

    # assert
    assert_includes response.headers["Cache-Control"].to_s, "no-store"
    refute_includes response.body, "<html"
    refute_includes response.body, "lb-sidebar"
  end

  def test_search_endpoint_is_forbidden_without_the_global_view_tenant_permission
    # arrange
    configure_searchable

    # act
    get "/backoffice/context/tenants", params: { q: "a" }, headers: as(2)

    # assert
    assert_response :forbidden
  end

  def test_search_endpoint_hides_tenants_denied_for_the_operator
    # arrange
    SearchableTenancy.codes = %w[publico secreto aberto]
    configure_searchable do |config|
      config.authorize = lambda do |_operator, permission, context|
        tenant = context && context[:tenant]
        next false if tenant && tenant.code == "secreto"

        ALL.include?(permission)
      end
    end

    # act
    get "/backoffice/context/tenants", params: { q: "" }, headers: as(1)

    # assert
    assert_response :ok
    assert_equal %w[aberto publico].map { |code| tenant_path(code) }, fragment_links
    refute_includes response.body, "secreto"
  end

  def test_search_endpoint_is_not_found_when_the_adapter_has_no_search
    # arrange
    configure_panel(permissions: { 1 => ALL }, tenancy: PlainTenancy.new)

    # act
    get "/backoffice/context/tenants", params: { q: "p" }, headers: as(1)

    # assert
    assert_response :not_found
  end

  def dashboard_codes = dom.css("table.lb-table tr[data-lb-href]").map { |tr| tr.css("td")[1].text.strip }
  def pager_hrefs = dom.css("nav.lb-pager a").map { |a| a["href"] }

  def test_dashboard_with_search_shows_only_the_first_page_ordered_by_identifier
    # arrange
    configure_searchable { |config| config.page_size = 10 }

    # act
    get "/backoffice", headers: as(1)

    # assert
    assert_response :ok
    assert_equal (1..10).map { |n| format("t%03d", n) }, dashboard_codes
    refute_includes response.body, "t011"
  end

  def test_dashboard_with_search_renders_a_get_form_with_the_q_input_and_submit
    # arrange
    configure_searchable { |config| config.page_size = 10 }

    # act
    get "/backoffice", params: { q: "t05" }, headers: as(1)
    form = dom.css("form").find { |node| node.at_css("input[name=q]") }

    # assert
    assert form, "missing search form"
    assert_equal "get", form["method"].to_s.downcase
    assert_equal "t05", form.at_css("input[name=q]")["value"]
    assert_nil form.at_css("input[name=q]")["data-lb-filter-rows"]
    assert_nil dom.at_css("input[data-lb-filter-rows]")
    assert form.at_css("button[type=submit], input[type=submit]")
    assert_includes form.text + form.css("input[type=submit]").map { |n| n["value"] }.join, shared(:search)
  end

  def test_dashboard_with_search_filters_on_the_server
    # arrange
    SearchableTenancy.codes = %w[blue-1 blue-2 azul red-blue zulu]
    configure_searchable

    # act
    get "/backoffice", params: { q: "blue" }, headers: as(1)

    # assert
    assert_equal %w[blue-1 blue-2 red-blue], dashboard_codes
    refute_includes response.body, "zulu"
  end

  def test_dashboard_with_search_paginates_on_the_server
    # arrange
    configure_searchable { |config| config.page_size = 10 }

    # act
    get "/backoffice", params: { page: 2 }, headers: as(1)

    # assert
    assert_equal (11..20).map { |n| format("t%03d", n) }, dashboard_codes
  end

  def test_dashboard_with_search_clamps_the_page_to_the_valid_range
    # arrange
    configure_searchable { |config| config.page_size = 10 }

    # act
    get "/backoffice", params: { page: 9999 }, headers: as(1)
    last = dashboard_codes
    get "/backoffice", params: { page: 0 }, headers: as(1)
    first = dashboard_codes

    # assert
    assert_equal (291..300).map { |n| format("t%03d", n) }, last
    assert_equal (1..10).map { |n| format("t%03d", n) }, first
  end

  def test_dashboard_pager_keeps_the_query_and_shows_the_total
    # arrange
    SearchableTenancy.codes = (1..30).map { |n| format("blue-%02d", n) } + %w[zulu]
    configure_searchable { |config| config.page_size = 10 }

    # act
    get "/backoffice", params: { q: "blue" }, headers: as(1)

    # assert
    assert pager_hrefs.any?
    assert pager_hrefs.all? { |href| href.include?("q=blue") }
    assert pager_hrefs.any? { |href| href.include?("page=2") }
    assert_includes dom.at_css(".lb-pager-range").text, "30"
  end

  def test_dashboard_heading_count_is_the_search_total
    # arrange
    SearchableTenancy.codes = (1..12).map { |n| format("blue-%02d", n) } + %w[zulu azul]
    configure_searchable { |config| config.page_size = 5 }

    # act
    get "/backoffice", params: { q: "blue" }, headers: as(1)
    headings = dom.css("h1, h2, h3").map { |node| node.text.squish }

    # assert
    assert headings.any? { |text| text.include?("Tenants") && text.include?("12") }, headings.inspect
  end

  def test_dashboard_with_search_hides_tenants_denied_for_the_operator
    # arrange
    SearchableTenancy.codes = %w[publico secreto aberto]
    configure_searchable do |config|
      config.authorize = lambda do |_operator, permission, context|
        tenant = context && context[:tenant]
        next false if tenant && tenant.code == "secreto"

        ALL.include?(permission)
      end
    end

    # act
    get "/backoffice", headers: as(1)

    # assert
    assert_equal %w[aberto publico], dashboard_codes
    refute_includes response.body, "secreto"
  end

  def test_dashboard_without_search_keeps_the_client_filter_and_all_tenants
    # arrange
    configure_panel(permissions: { 1 => ALL }, tenancy: PlainTenancy.new)

    # act
    get "/backoffice", headers: as(1)

    # assert
    assert dom.at_css("input[type=search][data-lb-filter-rows]")
    assert_equal 30, dashboard_codes.size
    assert_empty dom.css("form").select { |node| node.at_css("input[name=q]") }
  end

  def recent_heading = switcher.at_css("small[data-lb-switcher-heading]")

  def test_dashboard_switcher_hides_the_recent_heading_when_there_are_no_recents
    # arrange
    configure_searchable

    # act
    get "/backoffice", headers: as(1)

    # assert
    assert_response :ok
    assert recent_heading
    assert recent_heading.has_attribute?("hidden")
    assert_empty list_links
    refute_includes response.body, shared(:no_tenant_found)
  end

  def test_dashboard_switcher_shows_the_recent_heading_with_recents
    # arrange
    configure_searchable

    # act
    visit("t010")
    get "/backoffice", headers: as(1)

    # assert
    refute recent_heading.has_attribute?("hidden")
    assert_equal [tenant_path("t010")], list_links
  end

  def test_dashboard_search_without_match_shows_the_empty_state_and_keeps_the_form
    # arrange
    configure_searchable

    # act
    get "/backoffice", params: { q: "zzzz" }, headers: as(1)
    form = dom.css("form").find { |node| node.at_css("input[name=q]") }

    # assert
    assert_response :ok
    assert_includes dom.at_css(".lb-empty").text, shared(:no_tenant_found)
    assert form
    assert_equal "zzzz", form.at_css("input[name=q]")["value"]
  end

  def test_dashboard_page_with_every_tenant_denied_still_renders_the_table_and_the_pager
    # arrange
    SearchableTenancy.codes = (1..30).map { |n| format("t%03d", n) }
    configure_searchable do |config|
      config.page_size = 25
      config.authorize = lambda do |_operator, permission, context|
        next false if context && context[:tenant]

        ALL.include?(permission)
      end
    end

    # act
    get "/backoffice", headers: as(1)

    # assert
    assert_response :ok
    assert_empty dashboard_codes
    assert dom.at_css("table.lb-table")
    assert dom.at_css(".lb-tenants-head")
    assert dom.at_css("nav.lb-pager")
    assert dom.at_css(".lb-pager-range")
  end

  def test_javascript_debounces_encodes_and_discards_stale_responses
    # arrange
    path = "/backoffice/assets/lucid_backoffice.js"

    # act
    get path
    body = response.body

    # assert
    assert_includes body, "data-lb-switcher-url"
    assert_includes body, "250"
    assert_includes body, "encodeURIComponent"
    assert_match(/seq|latest|sequence/i, body)
  end
end

class CardsIntegrationTest < PanelTest
  class ErrorSink
    attr_reader :reports

    def initialize = @reports = []

    def report(error, handled:, severity:, context:, source: nil)
      @reports << { error: error, context: context }
    end
  end

  def setup
    super
    configure_panel(permissions: { 1 => %i[view_dashboard] })
  end

  def card_nodes = dom.css(".lb-card")
  def card_value(index = 0) = card_nodes[index].at_css(".lb-card-value").text.squish
  def card_label(index = 0) = card_nodes[index].at_css(".lb-card-label").text.squish

  def register_card(key = :mrr, **options)
    Lucid::Backoffice.register(:app) { |panel| panel.card(key, label: "MRR", **options) }
  end

  def capture_reports
    sink = ErrorSink.new
    Rails.error.subscribe(sink)
    yield
    sink.reports
  ensure
    Rails.error.unsubscribe(sink)
  end

  def test_dashboard_card_formats_a_currency_value
    # arrange
    register_card(format: :currency, value: ->(_ctx) { 1234.5 })

    # act
    I18n.with_locale(:en) { get "/backoffice", headers: as(1) }

    # assert
    assert_equal "MRR", card_label
    assert_equal "$1,234.50", card_value
  end

  def test_dashboard_card_formats_percent_number_and_text
    # arrange
    Lucid::Backoffice.register(:app) do |panel|
      panel.card(:rate, label: "Rate", format: :percent, value: ->(_ctx) { 12.345 })
      panel.card(:big, label: "Big", format: :number, value: ->(_ctx) { 1234567 })
      panel.card(:state, label: "State", format: :text, value: ->(_ctx) { :healthy })
    end

    # act
    I18n.with_locale(:en) { get "/backoffice", headers: as(1) }

    # assert
    assert_equal ["12.3%", "1,234,567", "healthy"], 3.times.map { card_value(_1) }
  end

  def test_dashboard_card_shows_a_dash_for_nil
    # arrange
    register_card(value: ->(_ctx) { nil })

    # act
    get "/backoffice", headers: as(1)

    # assert
    assert_equal "—", card_value
    assert_empty dom.css(".lb-card-error")
  end

  def test_dashboard_card_with_a_legacy_period_lambda_follows_the_month_toggle
    # arrange
    seen = []
    register_card(:users, value: lambda { |period|
      seen << period.key
      ActiveRecord::Base.lease_connection.select_value(
        "SELECT COUNT(*) FROM students WHERE created_at BETWEEN #{ActiveRecord::Base.connection.quote(period.range.begin)} " \
        "AND #{ActiveRecord::Base.connection.quote(period.range.end)}"
      ).to_i
    })
    insert_student(created_at: 2.days.ago)
    insert_student(created_at: 20.days.ago)

    # act
    get "/backoffice", params: { period: "month" }, headers: as(1)

    # assert
    assert_equal "2", card_value
    assert_equal ["month"], seen
  end

  def test_dashboard_card_with_a_partial_renders_the_app_html_inside_the_frame
    # arrange
    Lucid::Backoffice.register(:app) { |panel| panel.card(:risk, label: "Risk", partial: "backoffice/cards/risk") }

    # act
    get "/backoffice", params: { period: "week" }, headers: as(1)

    # assert
    assert_response :ok
    assert_equal 1, card_nodes.size
    assert_equal "Risk", card_label
    body = card_nodes.first.at_css("#risk-body")
    assert body
    assert_equal "risk", body["data-card"]
    assert_equal "week", body["data-period"]
    assert_includes body.text, "Risco Risk week"
  end

  def test_dashboard_survives_a_card_whose_partial_raises_when_raising_is_off
    # arrange
    Lucid::Backoffice.register(:app) do |panel|
      panel.card(:boom, label: "Boom", partial: "backoffice/cards/boom")
      panel.card(:fine, label: "Fine", value: ->(_ctx) { 5 })
    end
    Lucid::Backoffice.configuration.raise_render_errors = false

    # act
    get "/backoffice", headers: as(1)

    # assert
    assert_response :ok
    assert_equal 2, card_nodes.size
    assert_includes card_nodes[0]["class"].split, "lb-card-error"
    assert_equal "—", card_nodes[0].at_css(".lb-card-body").text.squish
    assert_equal "5", card_value(1)
    refute_includes card_nodes[1]["class"].split, "lb-card-error"
  end

  def test_dashboard_reports_the_card_whose_partial_raises_to_rails_error
    # arrange
    Lucid::Backoffice.register(:app) { |panel| panel.card(:boom, label: "Boom", partial: "backoffice/cards/boom") }
    Lucid::Backoffice.configuration.raise_render_errors = false

    # act
    reports = capture_reports { get "/backoffice", headers: as(1) }

    # assert
    assert_equal ["boom partial"], reports.map { _1[:error].message }.uniq
    assert_equal [:boom], reports.map { _1[:context][:card] }.uniq
  end

  def test_dashboard_raises_when_a_card_partial_raises_and_raising_is_on
    # arrange
    Lucid::Backoffice.register(:app) { |panel| panel.card(:boom, label: "Boom", partial: "backoffice/cards/boom") }
    Lucid::Backoffice.configuration.raise_render_errors = true

    # act
    error = assert_raises(StandardError) { get "/backoffice", headers: as(1) }

    # assert
    assert_includes error.message, "boom partial"
  end

  %w[ok danger neutral].each do |tone|
    define_method("test_text_card_with_#{tone}_tone_renders_a_status_dot_without_pulse") do
      # arrange
      register_card(:status, format: :text, value: ->(_ctx) { "Active" }, tone: tone.to_sym)

      # act
      get "/backoffice", headers: as(1)

      # assert
      assert_response :success
      value = card_nodes.first.at_css("p.lb-card-value.lb-card-status")
      assert_equal "Active", value.text.squish
      assert value.at_css("span.lb-signal.lb-signal-#{tone} span.lb-signal-dot")
      assert_nil value.at_css(".lb-signal-pulse")
      assert_empty tone_classes(card_nodes.first)
    end
  end

  def test_text_card_with_a_status_tone_and_a_color_gets_only_the_color_class
    # arrange
    register_card(:status, format: :text, value: ->(_ctx) { "Active" }, tone: :ok, color: :magenta)

    # act
    get "/backoffice", headers: as(1)

    # assert
    assert_response :success
    assert_equal ["lb-tone-magenta"], tone_classes(card_nodes.first)
    assert card_nodes.first.at_css("span.lb-signal.lb-signal-ok span.lb-signal-dot")
  end

  def test_text_card_with_a_color_and_no_tone_gets_the_color_class
    # arrange
    register_card(:status, format: :text, value: ->(_ctx) { "Active" }, color: :lime)

    # act
    get "/backoffice", headers: as(1)

    # assert
    assert_equal ["lb-tone-lime"], tone_classes(card_nodes.first)
  end

  def test_number_card_with_a_tone_and_a_color_keeps_the_tone_class
    # arrange
    register_card(value: ->(_ctx) { 3 }, tone: :danger, color: :indigo)

    # act
    get "/backoffice", headers: as(1)

    # assert
    assert_equal ["lb-tone-danger"], tone_classes(card_nodes.first)
  end

  def test_number_card_with_only_a_color_gets_the_color_class
    # arrange
    register_card(value: ->(_ctx) { 3 }, color: :orange)

    # act
    get "/backoffice", headers: as(1)

    # assert
    assert_equal ["lb-tone-orange"], tone_classes(card_nodes.first)
  end

  def test_text_card_with_warn_tone_renders_a_pulsing_status_dot
    # arrange
    register_card(:status, format: :text, value: ->(_ctx) { "Late" }, tone: :warn)

    # act
    get "/backoffice", headers: as(1)

    # assert
    assert_response :success
    value = card_nodes.first.at_css("p.lb-card-value.lb-card-status")
    assert_equal "Late", value.text.squish
    assert value.at_css("span.lb-signal.lb-signal-warn.lb-signal-pulse span.lb-signal-dot")
  end

  def test_number_card_with_a_status_tone_renders_no_dot
    # arrange
    register_card(:count, format: :number, value: ->(_ctx) { 5 }, tone: :ok)

    # act
    get "/backoffice", headers: as(1)

    # assert
    assert_response :success
    value = card_nodes.first.at_css("p.lb-card-value")
    assert_equal "5", value.text.squish
    assert_not_includes value["class"], "lb-card-status"
    assert_nil value.at_css(".lb-signal-dot")
  end

  def test_text_card_without_tone_renders_no_dot
    # arrange
    register_card(:status, format: :text, value: ->(_ctx) { "Active" })

    # act
    get "/backoffice", headers: as(1)

    # assert
    assert_response :success
    value = card_nodes.first.at_css("p.lb-card-value")
    assert_equal "Active", value.text.squish
    assert_not_includes value["class"], "lb-card-status"
    assert_nil value.at_css(".lb-signal-dot")
  end

  def test_stat_card_partial_without_a_result_renders_a_simple_card_with_a_delimited_number
    # arrange
    # act
    html = I18n.with_locale(:en) do
      ActionController::Base.render(partial: "lucid/backoffice/ui/stat_card", locals: { label: "Students", value: 12_345 })
    end
    node = Nokogiri::HTML5.fragment(html)

    # assert
    assert_equal "Students", node.at_css(".lb-card .lb-card-label").text.squish
    assert_equal "12,345", node.at_css(".lb-card .lb-card-value").text.squish
  end

  def test_stat_card_partial_without_a_result_shows_a_dash_for_nil
    # arrange
    # act
    html = ActionController::Base.render(partial: "lucid/backoffice/ui/stat_card", locals: { label: "Students", value: nil })
    node = Nokogiri::HTML5.fragment(html)

    # assert
    assert_equal "—", node.at_css(".lb-card .lb-card-value").text.squish
  end

  def test_dashboard_survives_a_failing_card_when_raising_is_off
    # arrange
    Lucid::Backoffice.register(:app) do |panel|
      panel.card(:flaky, label: "Flaky", value: ->(_ctx) { raise "boom" })
      panel.card(:fine, label: "Fine", value: ->(_ctx) { 5 })
    end
    Lucid::Backoffice.configuration.raise_render_errors = false

    # act
    get "/backoffice", headers: as(1)

    # assert
    assert_response :ok
    assert_equal 2, card_nodes.size
    assert_includes card_nodes[0]["class"].split, "lb-card-error"
    assert_equal "—", card_value(0)
    assert_equal "5", card_value(1)
    refute_includes card_nodes[1]["class"].split, "lb-card-error"
  end

  def test_dashboard_reports_the_failing_card_to_rails_error
    # arrange
    register_card(:flaky, value: ->(_ctx) { raise "boom" })
    Lucid::Backoffice.configuration.raise_render_errors = false

    # act
    reports = capture_reports { get "/backoffice", headers: as(1) }

    # assert
    assert_equal ["boom"], reports.map { _1[:error].message }
    assert_equal [:flaky], reports.map { _1[:context][:card] }
  end

  def test_dashboard_raises_the_card_failure_when_raising_is_on
    # arrange
    register_card(:flaky, value: ->(_ctx) { raise "boom" })
    Lucid::Backoffice.configuration.raise_render_errors = true

    # act
    error = assert_raises(RuntimeError) { get "/backoffice", headers: as(1) }

    # assert
    assert_equal "boom", error.message
  end

  def tone_classes(node) = node["class"].split.grep(/\Alb-tone-/)

  def test_dashboard_card_with_a_declared_tone_gets_the_tone_class
    # arrange
    Lucid::Backoffice.register(:app) do |panel|
      panel.card(:failed, label: "Failed", value: ->(_ctx) { 3 }, tone: ->(value) { value.zero? ? :neutral : :danger })
      panel.card(:plain, label: "Plain", value: ->(_ctx) { 3 })
    end

    # act
    get "/backoffice", headers: as(1)

    # assert
    assert_equal ["lb-tone-danger"], tone_classes(card_nodes[0])
    assert_empty tone_classes(card_nodes[1])
  end

  def test_dashboard_card_with_a_symbol_tone_gets_the_tone_class
    # arrange
    register_card(value: ->(_ctx) { 3 }, tone: :ok)

    # act
    get "/backoffice", headers: as(1)

    # assert
    assert_equal ["lb-tone-ok"], tone_classes(card_nodes.first)
  end

  def test_dashboard_card_with_a_tone_outside_the_theme_has_no_tone_class
    # arrange
    register_card(value: ->(_ctx) { 3 }, tone: ->(_value) { :sepia })

    # act
    get "/backoffice", headers: as(1)

    # assert
    assert_response :ok
    assert_empty tone_classes(card_nodes.first)
    assert_equal "3", card_value
  end

  def test_dashboard_card_with_a_table_link_goes_to_the_filtered_list
    # arrange
    register_card(value: ->(_ctx) { 3 }, link: { table: :students, filter: { status: "failed" } })

    # act
    get "/backoffice", headers: as(1)

    # assert
    link = dom.at_css("a.lb-card.lb-card-link")
    assert link
    assert_equal "/backoffice/data/students?filter[status]=failed", CGI.unescape(link["href"])
  end

  def test_dashboard_card_with_a_callable_path_link_goes_to_that_path
    # arrange
    register_card(value: ->(_ctx) { 3 }, link: { path: ->(_ctx) { "/backoffice/pages/billing" } })

    # act
    get "/backoffice", headers: as(1)

    # assert
    assert_equal "/backoffice/pages/billing", dom.at_css("a.lb-card.lb-card-link")["href"]
  end

  def test_dashboard_card_with_a_string_path_link_goes_to_that_path
    # arrange
    register_card(value: ->(_ctx) { 3 }, link: { path: "/backoffice/pages/billing" })

    # act
    get "/backoffice", headers: as(1)

    # assert
    assert_equal "/backoffice/pages/billing", dom.at_css("a.lb-card.lb-card-link")["href"]
  end

  def test_dashboard_card_without_link_is_not_an_anchor
    # arrange
    register_card(value: ->(_ctx) { 3 })

    # act
    get "/backoffice", headers: as(1)

    # assert
    assert_empty dom.css("a.lb-card-link")
    assert_equal 1, card_nodes.size
  end

  def test_dashboard_card_shows_the_trend_against_the_previous_period
    # arrange
    current_start = nil
    register_card(trend: true, value: lambda { |ctx|
      current_start ||= ctx.range.begin
      ctx.range.begin == current_start ? 40 : 28
    })

    # act
    get "/backoffice", params: { period: "week" }, headers: as(1)

    # assert
    assert card_value.start_with?("40"), card_value
    assert_equal "+12", card_nodes.first.at_css("span.lb-card-trend").text.squish
  end

  def test_dashboard_card_shows_a_drop_with_the_unicode_minus_and_a_tie_as_zero
    # arrange
    Lucid::Backoffice.register(:app) do |panel|
      %i[drop tie].each do |key|
        seen = nil
        panel.card(key, label: key.to_s, trend: true, value: lambda { |ctx|
          seen ||= ctx.range.begin
          current = ctx.range.begin == seen
          key == :drop ? (current ? 20 : 28) : 28
        })
      end
    end

    # act
    get "/backoffice", headers: as(1)

    # assert
    assert_equal "−8", card_nodes[0].at_css(".lb-card-trend").text.squish
    assert_equal "0", card_nodes[1].at_css(".lb-card-trend").text.squish
  end

  def test_dashboard_card_without_trend_has_no_trend_element
    # arrange
    register_card(value: ->(_ctx) { 3 })

    # act
    get "/backoffice", headers: as(1)

    # assert
    assert_empty dom.css(".lb-card-trend")
  end

  def test_dashboard_masks_a_card_with_a_category_until_the_operator_reveals_it
    # arrange
    register_card(:email, category: :contact, format: :text, tone: :danger, value: ->(_ctx) { "zef@secreto-exemplo.test" })

    # act
    get "/backoffice", headers: as(1)

    # assert
    assert_response :ok
    refute_includes response.body, "zef@secreto-exemplo.test"
    assert_equal Lucid::Backoffice::Mask.call(value: "zef@secreto-exemplo.test", category: "contact", column_type: :string, revealed: false), card_value
    assert_empty tone_classes(card_nodes.first)
    assert_empty dom.css(".lb-card-trend")
  end

  def test_dashboard_shows_a_category_card_after_the_operator_reveals_it
    # arrange
    register_card(:email, category: :contact, format: :text, value: ->(_ctx) { "zef@secreto-exemplo.test" })
    Lucid::Backoffice::Reveal.create!(operator_type: PanelOperator.name, operator_id: 1,
                                      tenant_identifier: Lucid::Backoffice::Reveal.tenant_identifier(nil), category: "contact",
                                      reason: "test reveal reason", expires_at: 1.hour.from_now)

    # act
    get "/backoffice", headers: as(1)

    # assert
    assert_equal "zef@secreto-exemplo.test", card_value
  end

  def test_dashboard_keeps_masking_a_category_card_when_another_category_was_revealed
    # arrange
    register_card(:email, category: :contact, format: :text, value: ->(_ctx) { "zef@secreto-exemplo.test" })
    Lucid::Backoffice::Reveal.create!(operator_type: PanelOperator.name, operator_id: 1,
                                      tenant_identifier: Lucid::Backoffice::Reveal.tenant_identifier(nil), category: "financial",
                                      reason: "test reveal reason", expires_at: 1.hour.from_now)

    # act
    get "/backoffice", headers: as(1)

    # assert
    refute_includes response.body, "zef@secreto-exemplo.test"
  end

  class SpyTenancy < FakeTenancy
    HealthStub = Struct.new(:provisioned?, :ok?)

    attr_reader :entered

    def initialize = @entered = []

    def with(tenant)
      @entered << tenant&.code
      yield
    end

    def health(_tenant) = HealthStub.new(true, true)
  end

  def configure_tenant_cards(permissions: %i[view_dashboard view_tenant])
    create_tenant_schemas
    @spy = SpyTenancy.new
    configure_panel(permissions: { 1 => permissions }, tenancy: @spy)
  end

  def test_tenant_card_runs_inside_the_tenant_with_the_tenant_in_the_context
    # arrange
    configure_tenant_cards
    seen = []
    Lucid::Backoffice.register(:app) do |panel|
      panel.card(:mrr, label: "MRR", on: :tenant, value: lambda { |ctx|
        seen << [ctx.tenant.code, ctx.table, ctx.record]
        42
      })
    end

    # act
    get "/backoffice/tenants/alfa", headers: as(1)

    # assert
    assert_response :ok
    assert_equal [["alfa", nil, nil]], seen
    assert_includes @spy.entered, "alfa"
    assert_equal "MRR", card_label
    assert_equal "42", card_value
  end

  def test_tenant_card_does_not_appear_on_the_dashboard
    # arrange
    configure_tenant_cards
    Lucid::Backoffice.register(:app) { |panel| panel.card(:mrr, label: "MRR", on: :tenant, value: ->(_ctx) { 1 }) }

    # act
    get "/backoffice", headers: as(1)

    # assert
    assert_empty card_nodes
  end

  def test_tenant_card_requires_view_dashboard_evaluated_with_the_tenant
    # arrange
    configure_tenant_cards(permissions: %i[view_tenant])
    called = false
    Lucid::Backoffice.register(:app) do |panel|
      panel.card(:mrr, label: "MRR", on: :tenant, value: ->(_ctx) { called = true })
    end

    # act
    get "/backoffice/tenants/alfa", headers: as(1)

    # assert
    assert_empty card_nodes
    refute called
  end

  def test_tenant_overview_shows_the_period_toggle_and_orders_header_cards_health
    # arrange
    configure_tenant_cards
    Lucid::Backoffice.register(:app) { |panel| panel.card(:mrr, label: "MRR", on: :tenant, value: ->(_ctx) { 1 }) }

    # act
    get "/backoffice/tenants/alfa", headers: as(1)
    hrefs = dom.css("p.lb-period a").map { |a| a["href"] }
    order = dom.css("h1, .lb-cards, section.lb-section").map { |node| node.name == "h1" ? :header : (node["class"].include?("lb-cards") ? :cards : :health) }

    # assert
    assert_equal ["?period=week", "?period=month"], hrefs.map { |href| href[/\?period=\w+/] }
    assert_equal %i[header cards health], order.first(3)
  end

  def test_tenant_overview_without_cards_has_no_cards_nor_period
    # arrange
    configure_tenant_cards

    # act
    get "/backoffice/tenants/alfa", headers: as(1)

    # assert
    assert_response :ok
    assert_empty dom.css(".lb-cards")
    assert_empty dom.css(".lb-period")
  end
end

class SectionsAndActivityIntegrationTest < PanelTest
  ALL_PERMISSIONS = %i[view_dashboard view_tenant view_activity].freeze

  class ErrorSink
    attr_reader :reports

    def initialize = @reports = []

    def report(error, handled:, severity:, context:, source: nil)
      @reports << { error: error, context: context }
    end
  end

  def setup
    super
    configure_panel(permissions: { 1 => ALL_PERMISSIONS, 2 => %i[view_dashboard] }, tenancy: FakeTenancy.new)
    create_tenant_schemas
  end

  def capture_reports
    sink = ErrorSink.new
    Rails.error.subscribe(sink)
    yield
    sink.reports
  ensure
    Rails.error.unsubscribe(sink)
  end

  def create_event(name, occurred_at)
    Lucid::Backoffice::Activity::Event.create!(name: name, actor_type: "System", occurred_at: occurred_at)
  end

  def index_of(selector, doc = dom) = doc.css("*").to_a.index(doc.at_css(selector))

  def test_section_defaults_to_the_dashboard_and_receives_ctx_and_nil_tenant
    # arrange
    Lucid::Backoffice.register(:app) { |panel| panel.section(:stats, partial: "backoffice/sections/stats") }

    # act
    get "/backoffice", headers: as(1)
    dashboard = dom.at_css("#stats-section")
    get "/backoffice/tenants/alfa", headers: as(1)

    # assert
    assert_equal "none", dashboard["data-tenant"]
    assert_equal "week", dashboard["data-ctx"]
    assert_nil dom.at_css("#stats-section")
  end

  def test_section_on_tenant_renders_only_in_the_tenant_view_with_tenant_and_ctx
    # arrange
    Lucid::Backoffice.register(:app) do |panel|
      panel.section(:stats, partial: "backoffice/sections/stats", on: :tenant)
    end

    # act
    get "/backoffice", headers: as(1)
    on_dashboard = dom.at_css("#stats-section")
    get "/backoffice/tenants/alfa", headers: as(1)
    node = dom.at_css("#stats-section")

    # assert
    assert_nil on_dashboard
    assert_equal "alfa", node["data-tenant"]
    assert_equal "week", node["data-ctx"]
  end

  def test_tenant_section_is_an_alias_for_a_tenant_located_section
    # arrange
    Lucid::Backoffice.register(:app) do |panel|
      panel.tenant_section(:stats, partial: "backoffice/sections/stats")
    end

    # act
    get "/backoffice", headers: as(1)
    on_dashboard = dom.at_css("#stats-section")
    get "/backoffice/tenants/alfa", headers: as(1)

    # assert
    assert_nil on_dashboard
    assert_equal "alfa", dom.at_css("#stats-section")["data-tenant"]
  end

  def test_registry_sections_filters_by_location_and_defaults_to_tenant
    # arrange
    Lucid::Backoffice.register(:app) do |panel|
      panel.section(:home, partial: "backoffice/sections/stats")
      panel.section(:detail, partial: "backoffice/sections/stats", on: :tenant)
      panel.tenant_section(:legacy, partial: "backoffice/sections/stats")
    end

    # act
    dashboard = Lucid::Backoffice::Registry.sections(on: :dashboard).map(&:key)
    tenant = Lucid::Backoffice::Registry.sections(on: :tenant).map(&:key)
    default = Lucid::Backoffice::Registry.sections.map(&:key)

    # assert
    assert_equal [:home], dashboard
    assert_equal %i[detail legacy], tenant
    assert_equal tenant, default
  end

  def test_section_with_an_unknown_location_is_a_configuration_conflict
    # arrange
    # act
    assert_raises(Lucid::Backoffice::Error::ConfigurationConflict) do
      Lucid::Backoffice.register(:app) { |panel| panel.section(:stats, partial: "backoffice/sections/stats", on: :page) }
    end
  end

  def test_dashboard_section_is_hidden_without_its_permission
    # arrange
    Lucid::Backoffice.register(:app) do |panel|
      panel.section(:stats, partial: "backoffice/sections/stats", permission: :view_stats)
    end

    # act
    get "/backoffice", headers: as(1)

    # assert
    assert_response :ok
    assert_nil dom.at_css("#stats-section")
  end

  def test_dashboard_section_is_shown_with_its_permission
    # arrange
    configure_panel(permissions: { 1 => %i[view_dashboard view_stats] })
    Lucid::Backoffice.register(:app) do |panel|
      panel.section(:stats, partial: "backoffice/sections/stats", permission: :view_stats)
    end

    # act
    get "/backoffice", headers: as(1)

    # assert
    assert dom.at_css("#stats-section")
  end

  def test_dashboard_section_defaults_to_the_view_dashboard_permission
    # arrange
    configure_panel(permissions: { 1 => %i[view_activity] })
    Lucid::Backoffice.register(:app) { |panel| panel.section(:stats, partial: "backoffice/sections/stats") }

    # act
    get "/backoffice", headers: as(1)

    # assert
    assert_nil dom.at_css("#stats-section")
  end

  def test_tenant_section_defaults_to_the_view_tenant_permission
    # arrange
    Lucid::Backoffice.register(:app) { |panel| panel.section(:stats, partial: "backoffice/sections/stats", on: :tenant) }

    # act
    get "/backoffice/tenants/alfa", headers: as(2)

    # assert
    assert_response :forbidden
  end

  def test_failing_section_raises_when_raising_is_on
    # arrange
    Lucid::Backoffice.register(:app) { |panel| panel.section(:flaky, partial: "backoffice/sections/boom") }
    Lucid::Backoffice.configuration.raise_render_errors = true

    # act
    error = assert_raises(StandardError) { get "/backoffice", headers: as(1) }

    # assert
    assert_includes error.message, "boom-section"
  end

  def test_failing_section_degrades_to_an_error_section_when_raising_is_off
    # arrange
    Lucid::Backoffice.register(:app) do |panel|
      panel.section(:flaky, partial: "backoffice/sections/boom")
      panel.section(:stats, partial: "backoffice/sections/stats")
    end
    Lucid::Backoffice.configuration.raise_render_errors = false

    # act
    reports = capture_reports { get "/backoffice", headers: as(1) }
    failed = dom.at_css("section.lb-section.lb-section-error")

    # assert
    assert_response :ok
    assert_equal "—", failed.text.strip
    assert dom.at_css("#stats-section")
    assert_equal ["boom-section"], reports.map { _1[:error].message }
    assert_equal [:flaky], reports.map { _1[:context][:section] }
  end

  def test_failing_tenant_section_degrades_when_raising_is_off
    # arrange
    Lucid::Backoffice.register(:app) { |panel| panel.tenant_section(:flaky, partial: "backoffice/sections/boom") }
    Lucid::Backoffice.configuration.raise_render_errors = false

    # act
    reports = capture_reports { get "/backoffice/tenants/alfa", headers: as(1) }

    # assert
    assert_response :ok
    assert_equal "—", dom.at_css("section.lb-section.lb-section-error").text.strip
    assert_equal [:flaky], reports.map { _1[:context][:section] }
  end

  def test_dashboard_shows_the_ten_most_recent_events_newest_first_with_a_link_to_all
    # arrange
    base = Time.current.change(usec: 0)
    12.times { |i| create_event("evt.n#{i}", base - i.minutes) }

    # act
    get "/backoffice", headers: as(1)
    rows = dom.css("section.lb-recent-activity .lb-recent-event")
    link = dom.css("section.lb-recent-activity a").find { _1["href"] == "/backoffice/activity" }

    # assert
    assert_equal (0..9).map { "evt.n#{_1}" }, rows.map { |row| row.text[/evt\.n\d+/] }
    assert link
  end

  def test_recent_activity_shows_the_outcome_of_each_event
    # arrange
    now = Time.current.change(usec: 0)
    Lucid::Backoffice::Activity::Event.create!(name: "evt.paid", actor_type: "System", outcome: "ok", occurred_at: now)
    Lucid::Backoffice::Activity::Event.create!(name: "evt.denied", actor_type: "System", outcome: "forbidden", occurred_at: now - 1.minute)

    # act
    get "/backoffice", headers: as(1)
    rows = dom.css("section.lb-recent-activity .lb-recent-event")
    paid = rows.find { _1.text.include?("evt.paid") }
    denied = rows.find { _1.text.include?("evt.denied") }

    # assert
    assert_match(/System\s*·\s*ok/, paid.text.squish)
    assert_match(/System\s*·\s*forbidden/, denied.text.squish)
  end

  def test_recent_activity_breaks_ties_by_id_descending
    # arrange
    moment = Time.current.change(usec: 0)
    create_event("evt.first", moment)
    create_event("evt.second", moment)

    # act
    get "/backoffice", headers: as(1)

    # assert
    assert_equal %w[evt.second evt.first], dom.css(".lb-recent-event").map { _1.text[/evt\.\w+/] }
  end

  def test_recent_activity_is_hidden_without_view_activity
    # arrange
    configure_panel(permissions: { 1 => %i[view_dashboard] })
    create_event("evt.one", Time.current)

    # act
    get "/backoffice", headers: as(1)

    # assert
    assert_response :ok
    assert_nil dom.at_css("section.lb-recent-activity")
  end

  def test_recent_activity_is_hidden_when_dashboard_activity_is_off
    # arrange
    Lucid::Backoffice.configuration.dashboard_activity = false
    create_event("evt.one", Time.current)

    # act
    get "/backoffice", headers: as(1)

    # assert
    assert_response :ok
    assert_nil dom.at_css("section.lb-recent-activity")
  end

  def test_home_orders_period_cards_sections_activity_and_tenants
    # arrange
    Lucid::Backoffice.register(:app) do |panel|
      panel.card(:total, label: "Total", value: ->(_ctx) { 1 })
      panel.section(:stats, partial: "backoffice/sections/stats")
    end
    create_event("evt.one", Time.current)

    # act
    get "/backoffice", headers: as(1)
    doc = dom
    order = ["p.lb-period", ".lb-cards", "#stats-section", "section.lb-recent-activity", "table.lb-table"].map { index_of(_1, doc) }

    # assert
    refute_includes order, nil
    assert_equal order.sort, order
  end
end

class AppLinkUiIntegrationTest < PanelTest
  Resource = Lucid::Backoffice::Resource
  ENTRY = ->(tenant) { "https://#{tenant.code}.entry.test" }
  ICON = "a.lb-icon-button.lb-app-link".freeze
  OPEN = %i[view_dashboard view_tenant browse open_app_link].freeze
  VIEW = %i[view_dashboard view_tenant browse].freeze

  def setup
    super
    Resource.reset!
    connection.execute("DROP TABLE IF EXISTS public.organizations CASCADE")
    connection.execute("CREATE TABLE public.organizations (id bigserial PRIMARY KEY, subdomain varchar, name varchar)")
    connection.execute("CREATE TABLE public.plans (id bigserial PRIMARY KEY, code varchar, tenant_code varchar)")
    create_tenant_schemas
  end

  def teardown
    connection.execute("DROP TABLE IF EXISTS public.organizations CASCADE")
    connection.execute("DROP TABLE IF EXISTS public.plans CASCADE")
    Resource.reset!
    super
  end

  def configure_links(classification: "organizations:\n  subdomain: public\nplans:\n  code: public\n", entry: true, &block)
    path = write_yaml(classification)
    configure_panel(permissions: { 1 => OPEN, 2 => VIEW }, tenancy: AppLinkTenancy.new) do |config|
      config.classification_path = path
      config.impersonation.entry_url = ENTRY if entry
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

  def header_cells = dom.css("table.lb-table thead tr th")
  def row_links = dom.css("table.lb-table tbody tr td.lb-row-links")

  def test_tenant_home_icon_is_in_the_tenant_overview_header
    # arrange
    configure_links

    # act
    get "/backoffice/tenants/alfa", headers: as(1)

    # assert
    icon = dom.at_css(".lb-page-head #{ICON}")
    refute_nil icon
    assert_equal "/backoffice/tenants/alfa/app", icon["href"]
    assert_equal "_blank", icon["target"]
    assert_equal "noopener noreferrer", icon["rel"]
  end

  def test_tenant_home_icon_is_in_the_last_column_of_the_dashboard_tenants_table
    # arrange
    configure_links

    # act
    get "/backoffice", headers: as(1)
    rows = dom.css("table.lb-table tbody tr[data-lb-href]")

    # assert
    assert_equal ["/backoffice/tenants/alfa/app", "/backoffice/tenants/beta/app"], rows.map { |tr| tr.css("td").last.at_css(ICON)["href"] }
    assert_equal rows.first.css("td").size, header_cells.size
    assert_equal "", header_cells.last.text.strip
  end

  def test_tenant_home_icon_is_absent_without_permission
    # arrange
    configure_links

    # act
    get "/backoffice/tenants/alfa", headers: as(2)
    get "/backoffice", headers: as(2)

    # assert
    assert_empty dom.css(ICON)
  end

  def test_tenant_home_icon_is_absent_without_a_base
    # arrange
    configure_links(entry: false)

    # act
    get "/backoffice/tenants/alfa", headers: as(1)
    overview = dom.css(ICON)
    get "/backoffice", headers: as(1)

    # assert
    assert_empty overview
    assert_empty dom.css(ICON)
  end

  def test_tenant_home_icon_appears_with_an_explicit_tenant_app_link_and_no_entry_url
    # arrange
    configure_links(entry: false) { |config| config.tenant_app_link = ->(tenant) { "https://#{tenant.code}.explicit.test" } }

    # act
    get "/backoffice/tenants/alfa", headers: as(1)

    # assert
    assert_equal "/backoffice/tenants/alfa/app", dom.at_css(".lb-page-head #{ICON}")["href"]
  end

  def test_dashboard_tenants_table_keeps_its_columns_without_permission
    # arrange
    configure_links
    get "/backoffice", headers: as(2)
    baseline = header_cells.size

    # act
    get "/backoffice", headers: as(1)

    # assert
    assert_equal baseline + 1, header_cells.size
    assert_equal baseline, dom.css("table.lb-table tbody tr").first.css("td").size - 1
  end

  def test_show_has_the_icon_in_the_page_actions_for_the_tenant_class_table
    # arrange
    configure_links
    id = insert("public.organizations", subdomain: "beta", name: "Beta")

    # act
    get "/backoffice/data/organizations/#{id}", headers: as(1)

    # assert
    icon = dom.at_css(".lb-page-actions #{ICON}")
    refute_nil icon
    assert_equal "/backoffice/data/organizations/#{id}/app", icon["href"]
    assert_equal "_blank", icon["target"]
    assert_equal "noopener noreferrer", icon["rel"]
  end

  def test_list_has_the_icon_in_the_last_column_and_an_empty_header
    # arrange
    configure_links
    first = insert("public.organizations", subdomain: "alfa", name: "Alfa")
    second = insert("public.organizations", subdomain: "beta", name: "Beta")

    # act
    get "/backoffice/data/organizations", headers: as(1)
    rows = dom.css("table.lb-table tbody tr")

    # assert
    assert_equal ["/backoffice/data/organizations/#{first}/app", "/backoffice/data/organizations/#{second}/app"],
                 rows.map { |tr| tr.css("td").last.at_css(ICON)["href"] }
    assert rows.all? { |tr| tr.css("td").last["class"].to_s.split.include?("lb-row-links") }
    assert_equal "", header_cells.last.text.strip
    assert_equal rows.first.css("td").size, header_cells.size
  end

  def test_list_icon_lives_inside_the_clickable_row
    # arrange
    configure_links
    insert("public.organizations", subdomain: "alfa", name: "Alfa")

    # act
    get "/backoffice/data/organizations", headers: as(1)
    row = dom.at_css("table.lb-table tbody tr[data-lb-href]")

    # assert
    refute_nil row
    refute_nil row.at_css("td.lb-row-links a.lb-app-link")
  end

  def test_declared_template_shows_the_icon_in_a_tenant_scoped_list_and_show
    # arrange
    configure_links
    declare(:students) { app_link "/students/{id}" }
    id = connection.select_value("SELECT id FROM alfa.students LIMIT 1").to_i

    # act
    get "/backoffice/tenants/alfa/data/students", headers: as(1)
    list_href = dom.at_css("table.lb-table tbody tr td.lb-row-links #{ICON.delete_prefix('a')}")
    get "/backoffice/tenants/alfa/data/students/#{id}", headers: as(1)
    show_href = dom.at_css(".lb-page-actions #{ICON}")

    # assert
    assert_equal "/backoffice/tenants/alfa/data/students/#{id}/app", list_href["href"]
    assert_equal "/backoffice/tenants/alfa/data/students/#{id}/app", show_href["href"]
  end

  def test_no_icon_without_permission_and_same_number_of_columns
    # arrange
    configure_links
    insert("public.organizations", subdomain: "alfa", name: "Alfa")
    id = connection.select_value("SELECT id FROM public.organizations LIMIT 1").to_i
    get "/backoffice/data/organizations", headers: as(1)
    with_icon = header_cells.size

    # act
    get "/backoffice/data/organizations", headers: as(2)
    list_icons = dom.css(ICON)
    list_row_links = row_links
    list_columns = header_cells.size
    get "/backoffice/data/organizations/#{id}", headers: as(2)

    # assert
    assert_empty list_icons
    assert_empty list_row_links
    assert_equal with_icon - 1, list_columns
    assert_empty dom.css(ICON)
  end

  def test_no_icon_without_declaration_and_no_extra_column
    # arrange
    configure_links
    insert("public.plans", code: "p1")
    id = connection.select_value("SELECT id FROM public.plans LIMIT 1").to_i

    # act
    get "/backoffice/data/plans", headers: as(1)
    list_icons = dom.css(ICON)
    list_row_links = row_links
    list_columns = header_cells.size
    get "/backoffice/data/plans/#{id}", headers: as(1)

    # assert
    assert_empty list_icons
    assert_empty list_row_links
    assert_equal 3, list_columns
    assert_empty dom.css(ICON)
  end

  def test_masked_dependent_column_hides_the_icon_everywhere
    # arrange
    configure_links(classification: "plans:\n  code: contact\n")
    declare(:plans) { app_link "/plans/{code}" }
    id = insert("public.plans", code: "p1")

    # act
    get "/backoffice/data/plans", headers: as(1)
    list_icons = dom.css(ICON)
    list_row_links = row_links
    list_columns = header_cells.size
    get "/backoffice/data/plans/#{id}", headers: as(1)

    # assert
    assert_empty list_icons
    assert_empty list_row_links
    assert_equal 3, list_columns
    assert_empty dom.css(ICON)
  end

  def test_revealed_dependent_column_shows_the_icon
    # arrange
    configure_links(classification: "plans:\n  code: contact\n")
    declare(:plans) { app_link "/plans/{code}" }
    id = insert("public.plans", code: "p1")
    Lucid::Backoffice::Reveal.create!(operator_type: PanelOperator.name, operator_id: 1,
                                      tenant_identifier: Lucid::Backoffice::Reveal.tenant_identifier(nil), category: "contact",
                                      reason: "test reveal reason", expires_at: 1.hour.from_now)

    # act
    get "/backoffice/data/plans", headers: as(1)

    # assert
    assert_equal "/backoffice/data/plans/#{id}/app", dom.at_css("table.lb-table tbody tr td.lb-row-links #{ICON.delete_prefix('a')}")["href"]
  end

  def test_final_url_never_appears_in_the_html
    # arrange
    configure_links { |config| config.shared_app_link = "https://shared.test" }
    declare(:plans) { app_link "/plans/{code}" }
    id = insert("public.plans", code: "p1")
    bodies = []

    # act
    get "/backoffice", headers: as(1)
    bodies << response.body
    get "/backoffice/tenants/alfa", headers: as(1)
    bodies << response.body
    get "/backoffice/data/plans", headers: as(1)
    bodies << response.body
    get "/backoffice/data/plans/#{id}", headers: as(1)
    bodies << response.body

    # assert
    bodies.each do |body|
      refute_includes body, "entry.test"
      refute_includes body, "shared.test"
      refute_includes body, "/plans/p1"
    end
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

  def test_dashboard_renders_without_the_icon_and_reports_when_tenant_app_link_raises
    # arrange
    configure_links { |config| config.tenant_app_link = ->(_tenant) { raise "boom" } }
    Lucid::Backoffice.configuration.raise_render_errors = false

    # act
    reports = capture_reports { get "/backoffice", headers: as(1) }

    # assert
    assert_response :ok
    assert_empty dom.css(ICON)
    assert_equal 2, dom.css("table.lb-table tbody tr[data-lb-href]").size
    refute_empty reports
  end

  def test_dashboard_raises_when_tenant_app_link_raises_and_render_errors_are_raised
    # arrange
    configure_links { |config| config.tenant_app_link = ->(_tenant) { raise "boom" } }
    Lucid::Backoffice.configuration.raise_render_errors = true

    # act
    error = assert_raises(StandardError) { get "/backoffice", headers: as(1) }

    # assert
    assert_includes error.message, "boom"
  end
end
