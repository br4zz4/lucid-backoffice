require "integration_helper"

class LayoutIntegrationTest < PanelTest
  ALL = %i[view_dashboard view_tenant browse view_activity reveal view_errors].freeze

  def setup
    super
    create_tenant_schemas
  end

  def teardown
    I18n.backend.reload!
    super
  end

  def configure_multi(permissions: { 1 => ALL }, &block)
    configure_panel(permissions: permissions, tenancy: FakeTenancy.new) do |config|
      config.sign_out_path = -> { "/logout" }
      block&.call(config)
    end
  end

  def register_plugin
    Lucid::Backoffice.register(:errors) do |panel|
      panel.permission :view_errors
      panel.menu(label: "Erros", path: "/backoffice/errors", permission: :view_errors)
    end
  end

  def shared(key) = I18n.t("lucid_backoffice.#{key}", raise: true)
  def sidebar = dom.at_css("aside.lb-sidebar")
  def context = dom.at_css("aside.lb-sidebar details.lb-switcher > summary")
  def switcher = dom.at_css("aside.lb-sidebar details.lb-switcher[data-lb-switcher]")
  def tone_class(identifier) = "lb-tone-#{Lucid::Backoffice::Theme.tone_for(identifier)}"
  def avatar_text(node) = node.at_css(".lb-avatar").text.strip
  def table_links = dom.css("aside.lb-sidebar .lb-nav-data a.lb-nav-table").map { |a| [a.text.strip, a["href"]] }
  def nav_links = dom.css("aside.lb-sidebar nav a:not(.lb-nav-table)").map { |a| [a.text.strip, a["href"]] }
  def switch_items = dom.css("details.lb-switcher ul[data-lb-switcher-list] li a")
  def switch_links = switch_items.map { |a| [a["href"], a.text.squish] }

  class NamedTenancy < FakeTenancy
    def label(tenant) = tenant.code == "alfa" ? "Acme Corp" : "acme"
  end

  def css_block(source, header)
    start = source.index(header)
    return unless start

    depth = 0
    source[start..].each_char.with_index do |char, index|
      depth += 1 if char == "{"
      depth -= 1 if char == "}"
      return source[start..(start + index)] if depth.zero? && char == "}"
    end
  end

  CONTAINING_BLOCK_PROPERTIES = %w[backdrop-filter -webkit-backdrop-filter filter -webkit-filter transform perspective contain will-change].freeze
  SIDEBAR_ANCESTOR_SELECTOR = /\A(header)?\.lb-(topbar|topbar-right|sidebar-toggle)(\[[^\]]*\]|:[a-z-]+(\([^)]*\))?)*\z/

  def sidebar_ancestor_declarations
    source = File.read(File.expand_path("../../app/assets/lucid_backoffice.css", __dir__)).gsub(%r{/\*.*?\*/}m, "")
    source.scan(/([^{}]+)\{([^{}]*)\}/).flat_map do |selectors, body|
      next [] unless selectors.split(",").any? { |selector| selector.strip.match?(SIDEBAR_ANCESTOR_SELECTOR) }

      body.split(";").filter_map do |declaration|
        property = declaration.split(":", 2).first.to_s.strip.downcase
        "#{selectors.strip}: #{property}" if CONTAINING_BLOCK_PROPERTIES.include?(property)
      end
    end
  end

  def test_css_never_makes_a_sidebar_ancestor_a_containing_block_for_fixed_descendants
    # arrange
    offenders = nil

    # act
    offenders = sidebar_ancestor_declarations

    # assert
    assert_empty offenders, "the fixed sidebar lives inside .lb-topbar; these declarations turn the ancestor into its containing block"
  end

  def test_sidebar_is_rendered_inside_the_topbar
    # arrange
    configure_multi

    # act
    get "/backoffice", headers: as(1)

    # assert
    assert dom.at_css("header.lb-topbar aside.lb-sidebar"), "aside.lb-sidebar must be a descendant of header.lb-topbar"
    assert dom.at_css("header.lb-topbar details.lb-sidebar-toggle aside.lb-sidebar")
  end

  def test_shared_context_card_shows_shared_label_and_schema_name
    # arrange
    configure_multi

    # act
    get "/backoffice", headers: as(1)

    # assert
    assert_response :ok
    assert_includes context.text, shared(:shared)
    assert_equal "public", switcher.at_css(".lb-switcher-pop a[href='/backoffice'] small").text.strip
    assert_nil dom.at_css("a.lb-context-leave")
  end

  def test_shared_sidebar_lists_overview_activity_plugin_items_and_shared_tables
    # arrange
    configure_multi
    register_plugin

    # act
    get "/backoffice", headers: as(1)

    # assert
    hrefs = nav_links.map(&:last)
    assert_includes nav_links, [shared(:overview), "/backoffice"]
    assert_includes nav_links, [shared(:activity), "/backoffice/activity"]
    assert_includes nav_links, ["Erros", "/backoffice/errors"]
    assert_includes table_links, ["guardians", "/backoffice/data/guardians"]
    assert_includes table_links, ["students", "/backoffice/data/students"]
    assert_empty hrefs.grep(%r{/tenants/})
  end

  def test_shared_tables_exclude_hidden_and_internal_tables
    # arrange
    configure_multi { |config| config.hidden_tables = %w[guardians] }

    # act
    get "/backoffice", headers: as(1)

    # assert
    names = table_links.map(&:first)
    assert_includes names, "students"
    refute_includes names, "guardians"
    assert_empty names.grep(/\Alucid_backoffice_|\Aschema_migrations\z|\Aar_internal_metadata\z/)
  end

  def test_brand_title_stays_in_the_sidebar
    # arrange
    configure_multi { |config| config.title = "Luneta Ops" }

    # act
    get "/backoffice", headers: as(1)

    # assert
    assert_equal "Luneta Ops", sidebar.at_css(".lb-brand").text.strip
  end

  def test_old_top_nav_is_gone
    # arrange
    configure_multi

    # act
    get "/backoffice", headers: as(1)

    # assert
    assert_nil dom.at_css("nav.lb-nav")
    assert_nil dom.at_css(".lb-nav")
  end

  def test_current_page_item_has_aria_current_page
    # arrange
    configure_multi

    # act
    get "/backoffice/activity", headers: as(1)
    activity_current = dom.css("aside.lb-sidebar [aria-current=page]").map { |a| a["href"] }
    get "/backoffice", headers: as(1)
    root_current = dom.css("aside.lb-sidebar [aria-current=page]").map { |a| a["href"] }

    # assert
    assert_equal ["/backoffice/activity"], activity_current
    assert_equal ["/backoffice"], root_current
  end

  def test_current_table_item_has_aria_current_page
    # arrange
    configure_multi

    # act
    get "/backoffice/data/students", headers: as(1)

    # assert
    assert_equal ["/backoffice/data/students"], dom.css("aside.lb-sidebar [aria-current=page]").map { |a| a["href"] }
  end

  def test_topbar_has_breadcrumbs_then_sign_out
    # arrange
    configure_multi

    # act
    get "/backoffice", headers: as(1)

    # assert
    topbar = dom.at_css("header.lb-topbar")
    assert topbar.at_css(".lb-crumbs")
    assert_equal "/logout", topbar.at_css("a.lb-signout")["href"]
    assert_nil sidebar.at_css(".lb-signout")
    children = topbar.css(".lb-crumbs, .lb-signout").map { |node| node["class"].split.first }
    assert_equal %w[lb-crumbs lb-signout], children
  end

  def test_multi_tenant_shared_context_offers_entering_a_tenant
    # arrange
    configure_multi

    # act
    get "/backoffice", headers: as(1)

    # assert
    assert_equal ["/backoffice/tenants/alfa", "/backoffice/tenants/beta"], switch_links.map(&:first)
    assert_includes switch_links.first.last, "Escola alfa"
    assert_includes switch_links.last.last, "Escola beta"
  end

  def test_switch_lists_only_tenants_the_operator_may_view
    # arrange
    configure_multi do |config|
      config.authorize = lambda do |_operator, permission, context|
        next true unless permission == :view_tenant

        context[:tenant].nil? || context[:tenant].code == "alfa"
      end
    end

    # act
    get "/backoffice", headers: as(1)

    # assert
    assert_equal ["/backoffice/tenants/alfa"], switch_links.map(&:first)
  end

  def test_tenant_context_summary_shows_the_label_and_the_switcher_lists_the_tenants
    # arrange
    configure_multi

    # act
    get "/backoffice/tenants/alfa", headers: as(1)

    # assert
    assert_includes context.text, "Escola alfa"
    refute_includes context.text, shared(:shared)
    assert switcher
    assert_includes switch_links.map(&:first), "/backoffice/tenants/beta"
  end

  def test_context_switcher_has_search_shared_item_list_and_hidden_empty_state
    # arrange
    configure_multi

    # act
    get "/backoffice", headers: as(1)

    # assert
    pop = switcher.at_css(".lb-switcher-pop")
    assert pop
    assert_equal shared(:search_tenants), pop.at_css("input[data-lb-switcher-search]")["placeholder"]
    assert pop.at_css("a[href='/backoffice']")
    assert_includes pop.at_css("a[href='/backoffice']").text, shared(:shared)
    assert pop.at_css("ul[data-lb-switcher-list]")
    assert_equal shared(:no_tenant_found), pop.at_css("[data-lb-switcher-empty][hidden]").text.strip
    assert switcher.at_css("summary .lb-avatar")
    assert_empty switch_items.select { |a| a["aria-current"] == "true" }
  end

  def test_context_switcher_marks_the_current_tenant
    # arrange
    configure_multi

    # act
    get "/backoffice/tenants/alfa", headers: as(1)

    # assert
    current = switch_items.select { |a| a["aria-current"] == "true" }
    assert_equal ["/backoffice/tenants/alfa"], current.map { |a| a["href"] }
  end

  def test_leaving_the_tenant_goes_through_the_shared_item_of_the_switcher
    # arrange
    configure_multi

    # act
    get "/backoffice/tenants/alfa", headers: as(1)

    # assert
    shared_link = switcher.at_css(".lb-switcher-pop a[href='/backoffice']")
    assert shared_link
    assert_includes shared_link.text, shared(:shared)
    assert_nil dom.at_css("a.lb-context-leave")
    assert_nil dom.at_css(".lb-context-switch")
    assert_nil dom.at_css(".lb-enter")
  end

  def test_avatar_shows_initials_of_the_label
    # arrange
    Lucid::Backoffice.reset_configuration!
    configure_panel(permissions: { 1 => ALL }, tenancy: NamedTenancy.new) { |config| config.sign_out_path = -> { "/logout" } }

    # act
    get "/backoffice", headers: as(1)
    initials = switch_items.map { |a| avatar_text(a) }
    get "/backoffice/tenants/alfa", headers: as(1)

    # assert
    assert_equal %w[AC AC], initials
    assert_equal "AC", avatar_text(switcher.at_css("summary"))
  end

  def test_avatar_initials_of_a_two_word_label
    # arrange
    configure_multi

    # act
    get "/backoffice", headers: as(1)

    # assert
    assert_equal %w[EA EB], switch_items.map { |a| avatar_text(a) }
  end

  def test_avatar_tone_is_derived_from_the_tenant_identifier_and_stable_across_requests
    # arrange
    configure_multi

    # act
    get "/backoffice", headers: as(1)
    first = switch_items.map { |a| a.at_css(".lb-avatar")["class"].split }
    get "/backoffice", headers: as(1)
    second = switch_items.map { |a| a.at_css(".lb-avatar")["class"].split }
    get "/backoffice/tenants/alfa", headers: as(1)
    summary_classes = switcher.at_css("summary .lb-avatar")["class"].split

    # assert
    assert_equal first, second
    assert_includes first[0], tone_class("alfa")
    assert_includes first[1], tone_class("beta")
    assert_includes summary_classes, tone_class("alfa")
  end

  def test_javascript_has_the_context_switcher_and_row_filter_behaviour
    # arrange
    path = "/backoffice/assets/lucid_backoffice.js"

    # act
    get path
    source = response.body

    # assert
    %w[data-lb-switcher data-lb-switcher-search data-lb-filter-rows Escape Enter].each do |token|
      assert_includes source, token
    end
  end

  def test_tenant_sidebar_has_overview_activity_and_tenant_tables_only
    # arrange
    configure_multi
    register_plugin

    # act
    get "/backoffice/tenants/alfa", headers: as(1)

    # assert
    assert_includes nav_links, [shared(:tenant_overview), "/backoffice/tenants/alfa"]
    assert_includes nav_links, [shared(:activity), "/backoffice/tenants/alfa/activity"]
    assert_equal ["/backoffice/tenants/alfa/data/guardians", "/backoffice/tenants/alfa/data/students"], table_links.map(&:last).sort
    refute_includes nav_links.map(&:first), "Erros"
    refute_includes nav_links.map(&:last), "/backoffice/activity"
    refute_includes nav_links.map(&:last), "/backoffice"
  end

  def test_tenant_context_persists_on_nested_pages
    # arrange
    configure_multi

    # act
    get "/backoffice/tenants/alfa/data/students", headers: as(1)
    on_table = [switcher && true, context.text.include?("Escola alfa"), nav_links.map(&:last).include?("/backoffice/tenants/alfa/activity")]
    get "/backoffice/tenants/beta/activity", headers: as(1)

    # assert
    assert_equal [true, true, true], on_table
    assert_includes context.text, "Escola beta"
    assert_equal ["/backoffice/tenants/beta/activity"], dom.css("aside.lb-sidebar [aria-current=page]").map { |a| a["href"] }
  end

  def declare_group(table, group)
    Class.new(Lucid::Backoffice::Resource) do
      self.table(table)
      self.group(group)
    end
  end

  def group_titles = dom.css("aside.lb-sidebar h3").map { |h3| h3.text.strip }
  def group_heading(title) = dom.css("aside.lb-sidebar h3").find { |h3| h3.text.strip == title }

  def hrefs_under(title)
    heading = group_heading(title)
    hrefs = []
    node = heading.next_element
    while node && node.name != "h3"
      hrefs.concat(node.name == "a" ? [node["href"]] : node.css("a.lb-nav-table").map { |a| a["href"] })
      node = node.next_element
    end
    hrefs
  end

  def test_sidebar_groups_tables_by_resource_group_ordered_by_title_with_data_last
    # arrange
    configure_multi
    declare_group(:students, :billing)
    declare_group(:guardians, :academy)

    # act
    with_tables("loose") do
      get "/backoffice", headers: as(1)
    end

    # assert
    assert_equal ["Academy", "Billing", shared(:data)], group_titles
  end

  def test_sidebar_group_title_uses_the_translation_when_present
    # arrange
    configure_multi
    declare_group(:students, :billing)
    I18n.backend.store_translations(I18n.locale, lucid_backoffice: { groups: { billing: "Cobranca" } })

    # act
    get "/backoffice", headers: as(1)

    # assert
    assert_includes group_titles, "Cobranca"
    refute_includes group_titles, "Billing"
  end

  def test_sidebar_group_heading_carries_the_group_tone_and_data_has_none
    # arrange
    configure_multi
    declare_group(:students, :billing)

    # act
    with_tables("loose") do
      get "/backoffice", headers: as(1)
    end

    # assert
    assert_includes group_heading("Billing")["class"].to_s.split, tone_class(:billing)
    assert_empty group_heading(shared(:data))["class"].to_s.split.grep(/\Alb-tone-/)
  end

  def test_sidebar_lists_each_table_under_its_group_heading
    # arrange
    configure_multi
    declare_group(:students, :billing)

    # act
    get "/backoffice", headers: as(1)

    # assert
    billing = hrefs_under("Billing")
    assert_includes billing, "/backoffice/data/students"
    refute_includes billing, "/backoffice/data/guardians"
    assert_includes hrefs_under(shared(:data)), "/backoffice/data/guardians"
  end

  def test_sidebar_without_resource_groups_lists_everything_under_data
    # arrange
    configure_multi

    # act
    get "/backoffice", headers: as(1)

    # assert
    assert_equal [shared(:data)], group_titles
    assert_includes table_links, ["students", "/backoffice/data/students"]
  end

  def test_data_section_is_hidden_without_browse
    # arrange
    configure_multi(permissions: { 1 => %i[view_dashboard view_tenant view_activity] })

    # act
    get "/backoffice", headers: as(1)
    shared_data = dom.css(".lb-nav-data, a.lb-nav-table").size
    get "/backoffice/tenants/alfa", headers: as(1)

    # assert
    assert_equal 0, shared_data
    assert_equal 0, dom.css(".lb-nav-data, a.lb-nav-table").size
  end

  def test_activity_item_is_hidden_without_view_activity
    # arrange
    configure_multi(permissions: { 1 => %i[view_dashboard view_tenant browse] })

    # act
    get "/backoffice", headers: as(1)
    shared_hrefs = nav_links.map(&:last)
    get "/backoffice/tenants/alfa", headers: as(1)

    # assert
    refute_includes shared_hrefs, "/backoffice/activity"
    refute_includes nav_links.map(&:last), "/backoffice/tenants/alfa/activity"
  end

  def test_sidebar_activity_item_follows_the_per_tenant_authorization
    # arrange
    configure_multi do |config|
      config.authorize = lambda do |_operator, permission, context|
        next true unless permission == :view_activity

        context[:tenant]&.code != "beta"
      end
    end

    # act
    get "/backoffice/tenants/beta", headers: as(1)
    in_beta = nav_links.map(&:last)
    get "/backoffice/tenants/alfa", headers: as(1)
    in_alfa = nav_links.map(&:last)

    # assert
    refute_includes in_beta, "/backoffice/tenants/beta/activity"
    assert_includes in_alfa, "/backoffice/tenants/alfa/activity"
  end

  def with_tables(*names)
    names.each { |name| connection.execute("CREATE TABLE public.#{name} (id bigserial PRIMARY KEY)") }
    yield
  ensure
    names.each { |name| connection.execute("DROP TABLE IF EXISTS public.#{name}") }
  end

  def test_current_table_marker_does_not_leak_to_tables_sharing_a_prefix
    # arrange
    configure_multi

    # act
    with_tables("users", "user", "users_archive") do
      get "/backoffice/data/users", headers: as(1)
    end

    # assert
    assert_equal ["/backoffice/data/users"], dom.css("aside.lb-sidebar [aria-current=page]").map { |a| a["href"] }
    assert_equal %w[user users users_archive], table_links.map(&:first).grep(/\Auser/).sort
  end

  def test_current_marker_on_a_longer_table_does_not_mark_the_shorter_one
    # arrange
    configure_multi

    # act
    with_tables("users", "users_archive") do
      get "/backoffice/data/users_archive", headers: as(1)
    end

    # assert
    assert_equal ["/backoffice/data/users_archive"], dom.css("aside.lb-sidebar [aria-current=page]").map { |a| a["href"] }
  end

  def test_sidebar_table_links_carry_the_table_name_as_title
    # arrange
    configure_multi
    long = "registro_de_matriculas_historico_anual"

    # act
    with_tables(long) do
      get "/backoffice", headers: as(1)
    end

    # assert
    links = dom.css("aside.lb-sidebar a.lb-nav-table")
    assert_includes links.map { |a| a.text.strip }, long
    refute_empty links
    links.each { |a| assert_equal a.text.strip, a["title"] }
  end

  def lb_current(path_info, target, **options)
    controller = Lucid::Backoffice::ApplicationController.new
    controller.request = ActionDispatch::TestRequest.create("PATH_INFO" => path_info, "SCRIPT_NAME" => "")
    controller.send(:lb_current?, target, **options)
  end

  def test_overview_is_current_when_the_panel_is_mounted_at_the_root
    # arrange
    root = "/"

    # act
    current = lb_current(root, root)

    # assert
    assert current
  end

  def test_overview_is_not_current_on_another_path_when_mounted_at_the_root
    # arrange
    path = "/activity"

    # act
    current = lb_current(path, "/")

    # assert
    refute current
  end

  def test_overview_item_is_hidden_without_view_dashboard
    # arrange
    configure_multi(permissions: { 1 => %i[browse view_activity] })

    # act
    get "/backoffice/data", headers: as(1)

    # assert
    refute_includes nav_links.map(&:last), "/backoffice"
    assert_includes nav_links.map(&:last), "/backoffice/activity"
  end

  def test_plugin_item_is_hidden_without_its_permission
    # arrange
    configure_multi(permissions: { 1 => %i[view_dashboard browse] })
    register_plugin

    # act
    get "/backoffice", headers: as(1)

    # assert
    refute_includes nav_links.map(&:first), "Erros"
  end

  def test_panel_without_tenancy_shows_only_the_shared_context
    # arrange
    configure_panel(permissions: { 1 => %i[view_dashboard browse view_activity reveal] }) { |config| config.tenancy = :none }

    # act
    get "/backoffice", headers: as(1)

    # assert
    assert_includes sidebar.text, shared(:shared)
    assert_nil dom.at_css(".lb-switcher")
    assert_nil dom.at_css("[data-lb-switcher]")
    assert_nil dom.at_css(".lb-context-switch")
    assert_nil dom.at_css("a.lb-context-leave")
    assert_includes table_links.map(&:first), "guardians"
    assert_includes table_links.map(&:first), "students"
    assert_empty table_links.map(&:first).grep(/\Alucid_backoffice_|\Aschema_migrations\z|\Aar_internal_metadata\z/)
  end

  def test_panel_without_tenancy_never_mentions_tenant
    # arrange
    configure_panel(permissions: { 1 => %i[view_dashboard browse view_activity reveal] }) { |config| config.tenancy = :none }
    insert_student
    Lucid::Backoffice::Activity::Event.create!(name: "widget.created", actor_type: "System", occurred_at: Time.current)

    # act
    texts = %w[/backoffice /backoffice/data /backoffice/data/students /backoffice/activity].to_h do |path|
      get path, headers: as(1)
      [path, dom.text]
    end

    # assert
    texts.each { |path, text| refute_match(/tenant/i, text, "#{path} mentions tenant") }
  end

  def test_sidebar_is_wrapped_in_a_mobile_toggle_with_a_menu_summary
    # arrange
    configure_multi

    # act
    get "/backoffice", headers: as(1)

    # assert
    toggle = dom.at_css("details.lb-sidebar-toggle")
    assert toggle
    assert_equal shared(:menu), toggle.at_css("summary").text.strip
    assert toggle.at_css("aside.lb-sidebar")
  end

  def html_scheme = dom.at_css("html")["data-lb-scheme"]
  def theme_colors = dom.css("meta[name='theme-color']").map { |meta| [meta["media"], meta["content"]] }

  def test_html_has_no_scheme_attribute_without_the_cookie
    # arrange
    configure_multi

    # act
    get "/backoffice", headers: as(1)

    # assert
    assert_nil html_scheme
    assert_includes dom.at_css("html")["class"].split, "lb"
  end

  def test_saved_cookie_renders_the_scheme_on_the_server
    # arrange
    configure_multi
    cookies[:lb_theme] = "light"

    # act
    get "/backoffice", headers: as(1)

    # assert
    assert_equal "light", html_scheme
    assert_match(/<html[^>]*data-lb-scheme="light"/, response.body)
  end

  def test_invalid_cookie_is_ignored
    # arrange
    configure_multi
    cookies[:lb_theme] = "purple"

    # act
    get "/backoffice", headers: as(1)

    # assert
    assert_nil html_scheme
  end

  def test_single_scheme_forces_it_even_with_a_different_cookie
    # arrange
    configure_multi { |config| config.color_schemes = [:dark] }
    cookies[:lb_theme] = "light"

    # act
    get "/backoffice", headers: as(1)

    # assert
    assert_equal "dark", html_scheme
  end

  def test_single_scheme_forces_it_without_cookie
    # arrange
    configure_multi { |config| config.color_schemes = [:light] }

    # act
    get "/backoffice", headers: as(1)

    # assert
    assert_equal "light", html_scheme
  end

  def test_cookie_for_a_disabled_scheme_is_ignored
    # arrange
    configure_multi { |config| config.color_schemes = %i[dark light] }
    cookies[:lb_theme] = "sepia"

    # act
    get "/backoffice", headers: as(1)

    # assert
    assert_nil html_scheme
  end

  def test_theme_color_meta_per_scheme_with_media
    # arrange
    configure_multi

    # act
    get "/backoffice", headers: as(1)

    # assert
    assert_equal [["(prefers-color-scheme: dark)", "#11131c"], ["(prefers-color-scheme: light)", "#f5f6fa"]], theme_colors
  end

  def test_theme_color_meta_for_a_single_scheme_has_no_media
    # arrange
    configure_multi { |config| config.color_schemes = [:dark] }

    # act
    get "/backoffice", headers: as(1)

    # assert
    assert_equal [[nil, "#11131c"]], theme_colors
  end

  def test_theme_color_meta_follows_the_theme_bg_per_scheme
    # arrange
    configure_multi { |config| config.theme = { light: { bg: "#fafafa" } } }

    # act
    get "/backoffice", headers: as(1)

    # assert
    assert_equal "#fafafa", theme_colors.assoc("(prefers-color-scheme: light)").last
  end

  def scheme_toggle = dom.at_css("aside.lb-sidebar button[data-lb-scheme-toggle]")

  def test_sidebar_has_a_scheme_toggle_with_two_hidden_icons
    # arrange
    configure_multi

    # act
    get "/backoffice", headers: as(1)

    # assert
    assert scheme_toggle
    assert_equal 2, scheme_toggle.css("svg").size
    assert_equal "button", scheme_toggle["type"]
  end

  def test_scheme_toggle_has_the_hidden_attribute
    # arrange
    configure_multi

    # act
    get "/backoffice", headers: as(1)

    # assert
    assert scheme_toggle.has_attribute?("hidden")
  end

  def test_scheme_toggle_label_is_translated_in_english
    # arrange
    configure_multi

    # act
    I18n.with_locale(:en) { get "/backoffice", headers: as(1) }

    # assert
    assert_equal "Toggle light/dark theme", scheme_toggle["aria-label"]
  end

  def test_scheme_toggle_label_is_translated_in_portuguese
    # arrange
    configure_multi

    # act
    I18n.with_locale(:"pt-BR") { get "/backoffice", headers: as(1) }

    # assert
    assert_equal "Alternar tema claro/escuro", scheme_toggle["aria-label"]
  end

  def test_javascript_persists_the_scheme_in_a_lax_one_year_cookie
    # arrange
    path = "/backoffice/assets/lucid_backoffice.js"

    # act
    get path
    source = response.body

    # assert
    %w[lb_theme SameSite=Lax max-age=31536000 data-lb-scheme-toggle].each do |token|
      assert_includes source, token
    end
  end

  def test_single_scheme_app_has_no_scheme_toggle
    # arrange
    configure_multi { |config| config.color_schemes = [:dark] }

    # act
    get "/backoffice", headers: as(1)

    # assert
    assert_nil scheme_toggle
    assert_empty dom.css("[data-lb-scheme-toggle]")
  end

  def test_css_collapses_the_sidebar_behind_the_toggle_on_narrow_screens
    # arrange
    path = "/backoffice/assets/lucid_backoffice.css"

    # act
    get path
    block = css_block(response.body, "@media (max-width: 40rem)")

    # assert
    assert block, "missing @media (max-width: 40rem)"
    assert_includes block, ".lb-sidebar-toggle"
  end

  def declare_colored_group(table, group, color)
    Class.new(Lucid::Backoffice::Resource) do
      self.table(table)
      self.group(group, color: color)
    end
  end

  def test_sidebar_group_heading_uses_the_declared_color_instead_of_the_hash_tone
    # arrange
    configure_multi
    declare_colored_group(:students, :invoicing, :orange)

    # act
    get "/backoffice", headers: as(1)
    classes = group_heading("Invoicing")["class"].to_s.split

    # assert
    assert_includes classes, "lb-tone-orange"
    assert_equal ["lb-tone-orange"], classes.grep(/\Alb-tone-/)
  end

  class ManyTenancy < FakeTenancy
    CODES = %w[t1 t2 t3 t4 t5 t6 t7].freeze

    class << self
      attr_accessor :removed
    end

    def tenants = (CODES - Array(self.class.removed)).map { |code| Tenant.new(code) }
    def schema_for(tenant) = tenant ? "alfa" : "public"
  end

  def recents = session[:lb_recent_tenants]
  def visit(*codes) = codes.each { |code| get "/backoffice/tenants/#{code}", headers: as(1) }
  def helper_recents = @controller.send(:recent_tenants).map(&:code)

  def configure_many(&block)
    ManyTenancy.removed = nil
    configure_panel(permissions: { 1 => ALL }, tenancy: ManyTenancy.new) { |config| block&.call(config) }
  end

  def test_visiting_a_tenant_page_remembers_it_in_the_session
    # arrange
    configure_many

    # act
    visit("t1")

    # assert
    assert_equal %w[t1], recents
  end

  def test_recents_are_ordered_newest_first
    # arrange
    configure_many

    # act
    visit("t1", "t2", "t3")

    # assert
    assert_equal %w[t3 t2 t1], recents
  end

  def test_recents_are_limited_to_five
    # arrange
    configure_many

    # act
    visit(*ManyTenancy::CODES)

    # assert
    assert_equal %w[t7 t6 t5 t4 t3], recents
  end

  def test_returning_to_a_tenant_moves_it_first_without_duplicates
    # arrange
    configure_many

    # act
    visit(*ManyTenancy::CODES)
    visit("t5")

    # assert
    assert_equal %w[t5 t7 t6 t4 t3], recents
    assert_equal recents.uniq, recents
  end

  def test_revisiting_the_same_tenant_keeps_a_single_entry
    # arrange
    configure_many

    # act
    visit("t1", "t1", "t1")

    # assert
    assert_equal %w[t1], recents
  end

  def test_nested_tenant_pages_also_remember_the_tenant
    # arrange
    configure_many

    # act
    get "/backoffice/tenants/t2/data/students", headers: as(1)

    # assert
    assert_equal %w[t2], recents
  end

  def test_shared_pages_do_not_touch_the_recents
    # arrange
    configure_many
    visit("t1")

    # act
    get "/backoffice", headers: as(1)
    get "/backoffice/activity", headers: as(1)

    # assert
    assert_equal %w[t1], recents
  end

  def test_shared_pages_alone_leave_the_recents_empty
    # arrange
    configure_many

    # act
    get "/backoffice", headers: as(1)

    # assert
    assert_empty Array(recents)
  end

  def test_helper_returns_the_remembered_tenants_in_order
    # arrange
    configure_many
    visit("t1", "t2", "t3")

    # act
    found = helper_recents

    # assert
    assert_equal %w[t3 t2 t1], found
  end

  def test_helper_skips_a_tenant_that_no_longer_exists
    # arrange
    configure_many
    visit("t1", "t2", "t3")
    ManyTenancy.removed = %w[t2]

    # act
    get "/backoffice", headers: as(1)
    found = helper_recents

    # assert
    assert_response :ok
    assert_equal %w[t3 t1], found
  end

  def test_helper_skips_a_tenant_the_operator_may_no_longer_view
    # arrange
    denied = []
    configure_many do |config|
      config.authorize = lambda do |_operator, permission, context|
        next true unless permission == :view_tenant

        !denied.include?(context[:tenant]&.code)
      end
    end
    visit("t1", "t2", "t3")
    denied << "t2"

    # act
    get "/backoffice", headers: as(1)
    found = helper_recents

    # assert
    assert_response :ok
    assert_equal %w[t3 t1], found
  end

  def test_helper_is_empty_without_recents
    # arrange
    configure_many

    # act
    get "/backoffice", headers: as(1)
    found = helper_recents

    # assert
    assert_empty found
  end

  def tenant_avatar_classes
    switch_items.map { |a| a.at_css(".lb-avatar")["class"].split }
  end

  def test_tenant_color_callable_sets_the_avatar_tone
    # arrange
    configure_multi { |config| config.tenant_color = ->(_tenant) { :magenta } }

    # act
    get "/backoffice", headers: as(1)
    list = tenant_avatar_classes
    get "/backoffice/tenants/alfa", headers: as(1)
    summary = switcher.at_css("summary .lb-avatar")["class"].split

    # assert
    assert list.all? { |classes| classes.include?("lb-tone-magenta") }
    assert_includes summary, "lb-tone-magenta"
  end

  def test_tenant_color_receives_the_tenant_so_it_can_vary_per_tenant
    # arrange
    configure_multi { |config| config.tenant_color = ->(tenant) { tenant.code == "alfa" ? :lime : :orange } }

    # act
    get "/backoffice", headers: as(1)
    list = tenant_avatar_classes

    # assert
    assert_includes list[0], "lb-tone-lime"
    assert_includes list[1], "lb-tone-orange"
  end

  def test_tenant_color_returning_nil_falls_back_to_the_hash_tone
    # arrange
    configure_multi { |config| config.tenant_color = ->(_tenant) { nil } }

    # act
    get "/backoffice", headers: as(1)
    list = tenant_avatar_classes

    # assert
    assert_response :success
    assert_includes list[0], tone_class("alfa")
    assert_includes list[1], tone_class("beta")
  end

  def test_tenant_color_outside_the_palette_falls_back_to_the_hash_tone
    # arrange
    configure_multi { |config| config.tenant_color = ->(_tenant) { :sepia } }

    # act
    get "/backoffice", headers: as(1)
    list = tenant_avatar_classes

    # assert
    assert_response :success
    assert_includes list[0], tone_class("alfa")
    assert_includes list[1], tone_class("beta")
  end

  def test_tenant_color_that_raises_falls_back_to_the_hash_tone
    # arrange
    configure_multi { |config| config.tenant_color = ->(_tenant) { raise "boom" } }

    # act
    get "/backoffice", headers: as(1)
    list = tenant_avatar_classes

    # assert
    assert_response :success
    assert_includes list[0], tone_class("alfa")
    assert_includes list[1], tone_class("beta")
  end

  def declare_menu(&block) = Lucid::Backoffice.register(:menus, &block)

  def main_nav = dom.at_css("aside.lb-sidebar nav.lb-nav-main")
  def main_links = main_nav.css("a").map { |a| [a.text.strip, a["href"]] }
  def main_hrefs = main_links.map(&:last)
  def main_titles = main_nav.css("h3").map { |h3| h3.text.strip }
  def main_heading(title) = main_nav.css("h3").find { |h3| h3.text.strip == title }

  def main_hrefs_under(title)
    hrefs = []
    node = main_heading(title).next_element
    while node && node.name != "h3"
      hrefs.concat(node.name == "a" ? [node["href"]] : node.css("a").map { |a| a["href"] })
      node = node.next_element
    end
    hrefs
  end

  def with_tenant_only_table
    connection.execute("CREATE TABLE alfa.rooms (id bigserial PRIMARY KEY)")
    yield
  ensure
    connection.execute("DROP TABLE IF EXISTS alfa.rooms")
  end

  def declare_menu_page(key, context)
    Lucid::Backoffice.register(:pages) do |panel|
      panel.page(key, label: key.to_s.capitalize, context: context, permission: :view_dashboard) do |page|
        page.card(:calls, label: "Calls", value: ->(_ctx) { 1 })
      end
    end
  end

  def test_menu_item_pointing_to_a_table_shows_in_both_contexts_after_overview_and_activity
    # arrange
    configure_multi
    declare_menu { |panel| panel.menu(label: "Alunos", table: :students) }

    # act
    get "/backoffice", headers: as(1)
    shared_links = main_links
    get "/backoffice/tenants/alfa", headers: as(1)
    tenant_links = main_links

    # assert
    assert_equal [shared(:overview), shared(:activity), "Alunos"], shared_links.map(&:first)
    assert_equal "/backoffice/data/students", shared_links.last.last
    assert_equal [shared(:tenant_overview), shared(:activity), "Alunos"], tenant_links.map(&:first)
    assert_equal "/backoffice/tenants/alfa/data/students", tenant_links.last.last
  end

  def test_menu_item_pointing_to_a_table_missing_from_the_context_is_hidden
    # arrange
    configure_multi
    declare_menu { |panel| panel.menu(label: "Salas", table: :rooms) }

    # act
    with_tenant_only_table do
      get "/backoffice", headers: as(1)
      shared_labels = main_links.map(&:first)
      get "/backoffice/tenants/alfa", headers: as(1)
      tenant_links = main_links

      # assert
      refute_includes shared_labels, "Salas"
      assert_includes tenant_links, ["Salas", "/backoffice/tenants/alfa/data/rooms"]
    end
  end

  def test_menu_item_pointing_to_a_table_is_hidden_without_browse
    # arrange
    configure_multi(permissions: { 1 => ALL, 2 => %i[view_dashboard view_tenant view_activity] })
    declare_menu { |panel| panel.menu(label: "Alunos", table: :students) }

    # act
    get "/backoffice", headers: as(2)
    denied = main_links.map(&:first)
    get "/backoffice", headers: as(1)

    # assert
    refute_includes denied, "Alunos"
    assert_includes main_links.map(&:first), "Alunos"
  end

  def test_menu_table_permission_is_evaluated_with_the_tenant_and_the_table
    # arrange
    contexts = []
    configure_multi do |config|
      config.authorize = lambda do |_operator, permission, context|
        contexts << context if permission == :browse
        true
      end
    end
    declare_menu { |panel| panel.menu(label: "Alunos", table: :students) }

    # act
    get "/backoffice/tenants/alfa", headers: as(1)

    # assert
    assert contexts.any? { |context| context[:tenant]&.code == "alfa" && context[:table].to_s == "students" }
  end

  def test_menu_item_pointing_to_a_table_keeps_the_table_in_its_data_group
    # arrange
    configure_multi
    declare_menu { |panel| panel.menu(label: "Alunos", table: :students) }

    # act
    get "/backoffice", headers: as(1)

    # assert
    assert_includes table_links, ["students", "/backoffice/data/students"]
  end

  def test_menu_item_pointing_to_a_table_is_current_on_that_table
    # arrange
    configure_multi
    declare_menu { |panel| panel.menu(label: "Alunos", table: :students) }

    # act
    get "/backoffice/data/students", headers: as(1)

    # assert
    assert_includes main_nav.css("a[aria-current=page]").map { |a| a["href"] }, "/backoffice/data/students"
  end

  def test_menu_item_pointing_to_a_shared_page_shows_only_in_the_shared_context
    # arrange
    configure_multi
    declare_menu_page(:billing, :shared)
    declare_menu { |panel| panel.menu(label: "Billing", page: :billing) }

    # act
    get "/backoffice", headers: as(1)
    shared_links = main_links
    get "/backoffice/tenants/alfa", headers: as(1)

    # assert
    assert_includes shared_links, ["Billing", "/backoffice/pages/billing"]
    refute_includes main_links.map(&:first), "Billing"
  end

  def test_any_context_menu_item_pointing_to_a_shared_page_links_to_the_shared_route_inside_a_tenant
    # arrange
    configure_multi
    declare_menu_page(:billing, :shared)
    declare_menu { |panel| panel.menu(label: "Billing", page: :billing, context: :any) }

    # act
    get "/backoffice/tenants/alfa", headers: as(1)
    in_tenant = main_links
    get "/backoffice/pages/billing", headers: as(1)

    # assert
    assert_includes in_tenant, ["Billing", "/backoffice/pages/billing"]
    assert_response :ok
  end

  def test_menu_item_with_a_callable_path_returning_nil_is_omitted_without_error
    # arrange
    configure_multi
    declare_menu do |panel|
      panel.menu(label: "Vazio", path: ->(_tenant) { nil }, context: :tenant)
      panel.menu(label: "Painel", path: ->(tenant) { "/backoffice/ext/#{tenant.code}" }, context: :tenant)
    end

    # act
    get "/backoffice/tenants/alfa", headers: as(1)

    # assert
    assert_response :ok
    refute_includes main_links.map(&:first), "Vazio"
    assert_includes main_links, ["Painel", "/backoffice/ext/alfa"]
  end

  def test_menu_item_pointing_to_a_tenant_page_shows_only_inside_a_tenant
    # arrange
    configure_multi
    declare_menu_page(:usage, :tenant)
    declare_menu { |panel| panel.menu(label: "Usage", page: :usage) }

    # act
    get "/backoffice", headers: as(1)
    shared_labels = main_links.map(&:first)
    get "/backoffice/tenants/alfa", headers: as(1)

    # assert
    refute_includes shared_labels, "Usage"
    assert_includes main_links, ["Usage", "/backoffice/tenants/alfa/pages/usage"]
  end

  def test_menu_item_pointing_to_an_any_page_shows_in_both_contexts
    # arrange
    configure_multi
    declare_menu_page(:overall, :any)
    declare_menu { |panel| panel.menu(label: "Overall", page: :overall) }

    # act
    get "/backoffice", headers: as(1)
    shared_links = main_links
    get "/backoffice/tenants/alfa", headers: as(1)

    # assert
    assert_includes shared_links, ["Overall", "/backoffice/pages/overall"]
    assert_includes main_links, ["Overall", "/backoffice/tenants/alfa/pages/overall"]
  end

  def test_menu_item_pointing_to_a_page_follows_the_page_permission
    # arrange
    configure_multi(permissions: { 1 => ALL + %i[view_billing], 2 => %i[view_dashboard view_tenant] })
    Lucid::Backoffice.register(:pages) do |panel|
      panel.page(:billing, label: "Billing", permission: :view_billing) { |page| page.card(:mrr, label: "MRR", value: ->(_ctx) { 1 }) }
      panel.menu(label: "Billing", page: :billing)
    end

    # act
    get "/backoffice", headers: as(2)
    denied = main_links.map(&:first)
    get "/backoffice", headers: as(1)

    # assert
    refute_includes denied, "Billing"
    assert_includes main_links.map(&:first), "Billing"
  end

  def test_menu_item_pointing_to_a_page_is_current_on_that_page
    # arrange
    configure_multi
    declare_menu_page(:billing, :shared)
    declare_menu { |panel| panel.menu(label: "Billing", page: :billing) }

    # act
    get "/backoffice/pages/billing", headers: as(1)

    # assert
    assert_equal ["/backoffice/pages/billing"], dom.css("aside.lb-sidebar [aria-current=page]").map { |a| a["href"] }
  end

  def test_menu_item_with_a_path_defaults_to_the_shared_context
    # arrange
    configure_multi
    declare_menu { |panel| panel.menu(label: "Docs", path: "/backoffice/docs") }

    # act
    get "/backoffice", headers: as(1)
    shared_links = main_links
    get "/backoffice/tenants/alfa", headers: as(1)

    # assert
    assert_includes shared_links, ["Docs", "/backoffice/docs"]
    refute_includes main_links.map(&:first), "Docs"
  end

  def test_menu_item_with_a_callable_path_receives_the_current_tenant
    # arrange
    configure_multi
    declare_menu { |panel| panel.menu(label: "Painel", path: ->(tenant) { "/backoffice/ext/#{tenant.code}" }, context: :tenant) }

    # act
    get "/backoffice/tenants/alfa", headers: as(1)
    in_alfa = main_links
    get "/backoffice/tenants/beta", headers: as(1)

    # assert
    assert_includes in_alfa, ["Painel", "/backoffice/ext/alfa"]
    assert_includes main_links, ["Painel", "/backoffice/ext/beta"]
  end

  def test_menu_item_with_a_path_defaults_to_view_dashboard
    # arrange
    configure_multi(permissions: { 1 => ALL, 2 => %i[view_tenant view_activity] })
    declare_menu { |panel| panel.menu(label: "Docs", path: "/backoffice/docs") }

    # act
    get "/backoffice/activity", headers: as(2)
    denied = main_links.map(&:first)
    get "/backoffice", headers: as(1)

    # assert
    refute_includes denied, "Docs"
    assert_includes main_links.map(&:first), "Docs"
  end

  def test_menu_item_with_an_explicit_permission_is_hidden_without_it
    # arrange
    configure_multi
    declare_menu { |panel| panel.menu(label: "Secreto", path: "/backoffice/secreto", permission: :view_secret) }

    # act
    get "/backoffice", headers: as(1)

    # assert
    refute_includes main_links.map(&:first), "Secreto"
  end

  def test_menu_item_with_an_explicit_context_any_shows_everywhere
    # arrange
    configure_multi
    declare_menu { |panel| panel.menu(label: "Docs", path: "/backoffice/docs", context: :any) }

    # act
    get "/backoffice", headers: as(1)
    shared_labels = main_links.map(&:first)
    get "/backoffice/tenants/alfa", headers: as(1)

    # assert
    assert_includes shared_labels, "Docs"
    assert_includes main_links.map(&:first), "Docs"
  end

  def test_menu_item_with_a_symbol_icon_renders_an_inline_svg_inside_the_link
    # arrange
    configure_multi
    declare_menu { |panel| panel.menu(label: "Docs", path: "/backoffice/docs", icon: :book) }

    # act
    get "/backoffice", headers: as(1)
    link = main_nav.css("a").find { |a| a["href"] == "/backoffice/docs" }
    svg = link.at_css("svg")

    # assert
    assert svg
    assert_equal "true", svg["aria-hidden"]
    assert_includes response.body, 'viewBox="0 0 24 24"'
    assert_equal "0 0 24 24", svg["viewbox"]
    assert_equal "currentColor", svg["stroke"]
    assert_includes link.text, "Docs"
  end

  def test_menu_item_without_an_icon_has_no_svg
    # arrange
    configure_multi
    declare_menu { |panel| panel.menu(label: "Docs", path: "/backoffice/docs") }

    # act
    get "/backoffice", headers: as(1)
    link = main_nav.css("a").find { |a| a["href"] == "/backoffice/docs" }

    # assert
    assert_nil link.at_css("svg")
  end

  def test_menu_item_with_a_string_icon_renders_the_app_partial
    # arrange
    configure_multi
    declare_menu { |panel| panel.menu(label: "Docs", path: "/backoffice/docs", icon: "backoffice/icons/x") }

    # act
    get "/backoffice", headers: as(1)
    link = main_nav.css("a").find { |a| a["href"] == "/backoffice/docs" }

    # assert
    assert link.at_css("i.dummy-icon")
    assert_nil link.at_css("svg")
  end

  def test_menu_items_without_group_come_before_the_group_headings
    # arrange
    configure_multi
    declare_menu do |panel|
      panel.menu(label: "Agrupado", path: "/backoffice/a", group: :ops)
      panel.menu(label: "Solto", path: "/backoffice/s")
    end

    # act
    get "/backoffice", headers: as(1)
    hrefs = main_hrefs
    nav = main_nav
    first_heading_position = nav.children.index(nav.css("h3").find { |h3| h3.text.strip == "Ops" })
    loose_position = nav.children.index(nav.css("a").find { |a| a["href"] == "/backoffice/s" })

    # assert
    assert_operator hrefs.index("/backoffice/s"), :<, hrefs.index("/backoffice/a")
    assert_operator loose_position, :<, first_heading_position
  end

  def test_menu_groups_follow_the_order_of_first_declaration_with_items_under_each_heading
    # arrange
    configure_multi
    declare_menu do |panel|
      panel.menu(label: "Z1", path: "/backoffice/z1", group: :zeta)
      panel.menu(label: "A1", path: "/backoffice/a1", group: :alpha)
      panel.menu(label: "Z2", path: "/backoffice/z2", group: :zeta)
    end

    # act
    get "/backoffice", headers: as(1)

    # assert
    assert_equal %w[Zeta Alpha], main_titles
    assert_equal %w[/backoffice/z1 /backoffice/z2], main_hrefs_under("Zeta")
    assert_equal %w[/backoffice/a1], main_hrefs_under("Alpha")
  end

  def test_menu_group_title_uses_the_translation_when_present
    # arrange
    configure_multi
    I18n.backend.store_translations(I18n.locale, lucid_backoffice: { groups: { ops: "Operacao" } })
    declare_menu { |panel| panel.menu(label: "A", path: "/backoffice/a", group: :ops) }

    # act
    get "/backoffice", headers: as(1)

    # assert
    assert_equal ["Operacao"], main_titles
  end

  def test_menu_group_without_a_declared_color_uses_the_hash_tone
    # arrange
    configure_multi
    declare_menu { |panel| panel.menu(label: "A", path: "/backoffice/a", group: :ops) }

    # act
    get "/backoffice", headers: as(1)

    # assert
    assert_includes main_heading("Ops")["class"].to_s.split, tone_class(:ops)
  end

  def test_menu_group_shares_the_resource_group_color
    # arrange
    configure_multi
    declare_colored_group(:students, :billing, :orange)
    declare_menu { |panel| panel.menu(label: "Faturas", path: "/backoffice/faturas", group: :billing) }

    # act
    get "/backoffice", headers: as(1)
    classes = main_heading("Billing")["class"].to_s.split

    # assert
    assert_equal ["lb-tone-orange"], classes.grep(/\Alb-tone-/)
  end

  def test_menu_group_shares_the_resource_group_title_translation
    # arrange
    configure_multi
    declare_group(:students, :billing)
    I18n.backend.store_translations(I18n.locale, lucid_backoffice: { groups: { billing: "Cobranca" } })
    declare_menu { |panel| panel.menu(label: "Faturas", path: "/backoffice/faturas", group: :billing) }

    # act
    get "/backoffice", headers: as(1)

    # assert
    assert_equal ["Cobranca"], main_titles
    assert_includes group_titles, "Cobranca"
  end

  def test_menu_items_show_in_the_tenant_sidebar_with_groups
    # arrange
    configure_multi
    declare_menu { |panel| panel.menu(label: "Docs", path: "/backoffice/docs", context: :any, group: :ops) }

    # act
    get "/backoffice/tenants/alfa", headers: as(1)

    # assert
    assert_equal ["Ops"], main_titles
    assert_equal %w[/backoffice/docs], main_hrefs_under("Ops")
  end

  def test_panel_without_tenancy_shows_menu_items_in_the_shared_context
    # arrange
    configure_panel(permissions: { 1 => ALL }) { |config| config.tenancy = :none }
    declare_menu { |panel| panel.menu(label: "Alunos", table: :students) }

    # act
    get "/backoffice", headers: as(1)

    # assert
    assert_includes main_links, ["Alunos", "/backoffice/data/students"]
  end
end

class AppLinkIconLayoutTest < PanelTest
  def setup
    super
    Lucid::Backoffice::Resource.reset!
    create_tenant_schemas
  end

  def teardown
    Lucid::Backoffice::Resource.reset!
    I18n.backend.reload!
    super
  end

  def configure_icon
    configure_panel(permissions: { 1 => %i[view_dashboard view_tenant open_app_link] }, tenancy: FakeTenancy.new) do |config|
      config.impersonation.entry_url = ->(tenant) { "https://#{tenant.code}.entry.test" }
    end
  end

  def icon = dom.at_css("a.lb-icon-button.lb-app-link")

  def test_icon_title_and_aria_label_are_translated_to_portuguese
    # arrange
    configure_icon

    # act
    I18n.with_locale(:"pt-BR") { get "/backoffice/tenants/alfa", headers: as(1) }

    # assert
    assert_equal "Abrir no app", icon["title"]
    assert_equal "Abrir no app", icon["aria-label"]
  end

  def test_icon_title_and_aria_label_are_translated_to_english
    # arrange
    configure_icon

    # act
    I18n.with_locale(:en) { get "/backoffice/tenants/alfa", headers: as(1) }

    # assert
    assert_equal "Open in app", icon["title"]
    assert_equal "Open in app", icon["aria-label"]
  end

  def test_icon_contains_the_svg_with_the_icon_class
    # arrange
    configure_icon

    # act
    get "/backoffice/tenants/alfa", headers: as(1)

    # assert
    refute_nil icon.at_css("svg.lb-icon")
  end

  def test_icon_opens_in_a_new_tab_safely
    # arrange
    configure_icon

    # act
    get "/backoffice/tenants/alfa", headers: as(1)

    # assert
    assert_equal "_blank", icon["target"]
    assert_equal "noopener noreferrer", icon["rel"]
    assert_equal "/backoffice/tenants/alfa/app", icon["href"]
  end

  def test_dashboard_icon_sits_inside_the_clickable_tenant_row_cell
    # arrange
    configure_icon

    # act
    get "/backoffice", headers: as(1)
    document = dom
    row = document.at_css("table.lb-table tbody tr[data-lb-href]")
    link = row.at_css("a.lb-icon-button.lb-app-link")

    # assert
    refute_nil link
    assert_equal "td", link.parent.name
    assert_equal "tr", link.parent.parent.name
  end

  def test_no_icon_markup_or_extra_column_without_permission
    # arrange
    configure_panel(permissions: { 1 => %i[view_dashboard view_tenant] }, tenancy: FakeTenancy.new) do |config|
      config.impersonation.entry_url = ->(tenant) { "https://#{tenant.code}.entry.test" }
    end

    # act
    get "/backoffice", headers: as(1)

    # assert
    assert_nil icon
    assert_empty dom.css("td.lb-row-links")
    assert_equal 3, dom.css("table.lb-table tbody tr").first.css("td").size
  end
end
