module Lucid
  module Backoffice
    # Base of every back office screen. Apps inherit from it to add their own screens inside the same
    # layout, authentication, authorization and activity context.
    class ApplicationController < ActionController::Base
      include Lucid::Backoffice::Context

      protect_from_forgery with: :exception
      self.per_form_csrf_tokens = false
      layout -> { Lucid::Backoffice.configuration.layout || "lucid/backoffice/application" }

      before_action :lucid_backoffice_authenticate
      before_action :lb_remember_tenant
      before_action { Diagnostics.warn_once }
      around_action :lb_diagnose

      rescue_from Lucid::Backoffice::Error::Forbidden do
        render plain: "Forbidden", status: :forbidden
      end
      rescue_from Lucid::Backoffice::Records::NotFound, ActiveRecord::RecordNotFound do
        render plain: "Not found", status: :not_found
      end

      helper_method :current_operator, :allowed?, :lucid_backoffice_menu, :tenancy, :current_tenant, :lb_routes,
                    :lb_root_path, :lb_context_crumbs, :current_reveals, :context_label, :context_schema, :context_tables, :context_switch_tenants, :table_link, :lb_current?, :revealable_categories, :lb_card_href, :lb_page_path, :lb_menu_href, :lb_menu_groups, :lb_diagnostics_visible?, :lb_diagnostics, :lb_scheme, :lb_back_url, :lb_initials, :lb_tenant_tone, :lb_app_link_offered?, :lb_record_app_link_path, :lb_link_buttons, :lb_tenant_app_link_path, :context_table_groups, :lb_group_tone, :recent_tenants

      private

      def lb_initials(label)
        words = label.to_s.split
        letters = words.size > 1 ? words.first(2).map { |word| word[0] }.join : words.first.to_s[0, 2]
        letters.upcase
      end

      def lb_tenant_tone(tenant)
        declared = begin
          Lucid::Backoffice.configuration.tenant_color&.call(tenant)
        rescue StandardError
          nil
        end
        tone = declared.to_s.to_sym
        Theme::TONES.include?(tone) ? tone : Theme.tone_for(tenancy.identifier(tenant))
      end

      def lb_group_tone(group)
        Resource.group_color(group) || Theme.tone_for(group)
      end

      def lb_diagnostics_visible?
        return @lb_diagnostics_visible if defined?(@lb_diagnostics_visible)

        @lb_diagnostics_visible = Lucid::Backoffice.configuration.diagnostics.call &&
                                  (Rails.env.development? || allowed?(:view_diagnostics)) ? true : false
      end

      def lb_diagnostics = @lb_diagnostics

      def lb_diagnose
        return yield unless lb_diagnostics_visible? || Lucid::Backoffice.configuration.diagnostic_events

        @lb_diagnostics = Diagnostics::Request.new(redact: !Rails.env.development?)
        Current.diagnostics_request = @lb_diagnostics
        collector = @lb_diagnostics
        subscriber = ->(name, start, finish, id, payload) { collector.call(name, start, finish, id, payload) }
        ActiveSupport::Notifications.subscribed(subscriber, "sql.active_record") { yield }
        lb_emit_diagnostics if Lucid::Backoffice.configuration.diagnostic_events
      end

      def lb_emit_diagnostics
        @lb_diagnostics.problems.each do |issue|
          ActiveSupport::Notifications.instrument("diagnostic.lucid_backoffice", kind: issue.kind, origin: issue.origin, fingerprint: issue.fingerprint,
                                                  duration_ms: issue.duration_ms, count: issue.count, controller: "#{controller_name}##{action_name}",
                                                  table: params[:table], page: params[:page_key])
        end
      end

      def lb_remember_tenant
        return unless params[:tenant_id].present? && current_tenant

        session[:lb_recent_tenants] = ([tenancy.identifier(current_tenant)] + Array(session[:lb_recent_tenants])).uniq.first(5)
      end

      def recent_tenants
        Array(session[:lb_recent_tenants]).filter_map do |identifier|
          tenant = tenancy.find(identifier)
          tenant if tenant && allowed?(:view_tenant, { tenant: tenant })
        end
      end

      def lb_back_url
        referer = request.referer.to_s
        return lb_root_path if referer.empty?

        uri = URI.parse(referer)
        uri.is_a?(URI::HTTP) && uri.host == request.host ? referer : lb_root_path
      rescue URI::InvalidURIError
        lb_root_path
      end

      def lb_scheme
        schemes = Lucid::Backoffice.configuration.color_schemes
        return schemes.first if schemes.size == 1

        chosen = cookies[:lb_theme].to_s.to_sym
        chosen if schemes.include?(chosen)
      end

      def lucid_backoffice_authenticate
        Lucid::Backoffice.configuration.authenticate.call(self)
      end

      def current_operator
        @current_operator ||= Lucid::Backoffice.configuration.current_operator.call(self)
      end

      def lb_routes
        Lucid::Backoffice::Engine.routes.url_helpers
      end

      def tenancy
        Lucid::Backoffice::Tenancy.adapter
      end

      def allowed?(permission, context = {})
        Lucid::Backoffice::Authorization.allowed?(current_operator, permission, context)
      end

      def authorize!(permission, context = {})
        Lucid::Backoffice::Authorization.authorize!(current_operator, permission, context)
      end

      def lucid_backoffice_menu
        Lucid::Backoffice::Registry.menu_items.select { |item| lb_menu_visible?(item) }
      end

      def lb_menu_visible?(item)
        page = item.page && Registry.page(item.page)
        return false if item.page && page.nil?

        context = item.context || (page ? page.context : (item.table ? :any : :shared))
        return false unless lb_context_fits?(context)

        if item.table
          context_tables.include?(item.table) && allowed?(item.permission || :browse, { tenant: current_tenant, table: item.table })
        else
          allowed?(item.permission || page&.permission || :view_dashboard, { tenant: current_tenant })
        end
      end

      def lb_context_fits?(context)
        { shared: current_tenant.nil?, tenant: !current_tenant.nil?, any: true }.fetch(context)
      end

      def lb_menu_href(item)
        return table_link(item.table) if item.table
        return lb_page_path(Registry.page(item.page)) if item.page

        item.path.respond_to?(:call) ? item.path.call(current_tenant) : item.path
      end

      def lb_menu_groups
        grouped = lucid_backoffice_menu.group_by(&:group)
        ungrouped = grouped.delete(nil) || []
        [[nil, nil, ungrouped]] + grouped.map { |group, items| [group, t("lucid_backoffice.groups.#{group}", default: group.to_s.humanize), items] }
      end

      def lb_root_path
        lb_routes.root_path.sub(%r{/\z}, "").presence || "/"
      end

      def current_reveals
        @current_reveals ||= Reveal.active.where(operator_type: current_operator.class.name, operator_id: current_operator.id,
                                                 tenant_identifier: Reveal.tenant_identifier(current_tenant)).to_a
      end

      def lb_context_crumbs
        shared = Lucid::Backoffice.configuration.terms.fetch(:shared, I18n.t("lucid_backoffice.shared"))
        crumbs = [[shared, lb_root_path]]
        crumbs << [tenancy.label(current_tenant), lb_routes.tenant_path(tenant_id: tenancy.identifier(current_tenant))] if current_tenant
        crumbs
      end

      def revealable_categories
        (Lucid::Backoffice.configuration.categories - [Classification::PUBLIC]).select do |category|
          allowed?(:reveal, { tenant: current_tenant, category: category })
        end
      end

      def context_label
        return tenancy.label(current_tenant) if current_tenant

        Lucid::Backoffice.configuration.terms.fetch(:shared, I18n.t("lucid_backoffice.shared"))
      end

      def context_schema
        tenancy.schema_for(current_tenant)
      end

      def context_tables
        return [] unless allowed?(:browse, { tenant: current_tenant })

        Catalog.tables(context_schema)
      end

      def context_switch_tenants
        tenancy.tenants(**Lucid::Backoffice::Tenancy.archived_options(false)).select { |tenant| allowed?(:view_tenant, { tenant: tenant }) }
      end

      def context_table_groups
        grouped = context_tables.group_by { |table| Resource.for(table)&.group }
        groups = grouped.except(nil).map do |group, tables|
          [group, t("lucid_backoffice.groups.#{group}", default: group.to_s.humanize), tables]
        end.sort_by { |_group, title, _tables| title.downcase }
        groups << [nil, t("lucid_backoffice.data"), grouped[nil]] if grouped[nil]
        groups
      end

      def table_link(table)
        return lb_routes.table_path(table: table) unless current_tenant

        lb_routes.tenant_table_path(tenant_id: tenancy.identifier(current_tenant), table: table)
      end

      def lb_card_href(result)
        href = result.href
        return href unless href.is_a?(Hash)

        base = table_link(href[:table].to_s)
        href[:filter].present? ? "#{base}?#{{ filter: href[:filter] }.to_query}" : base
      end

      # Evaluates +cards+ the operator may see, in +ctx+; a card with a permission needs it in the page's context.
      def lb_card_results(cards, ctx, permission_context = {})
        cards.select { |card| card.permission.nil? || allowed?(card.permission, permission_context) }
             .map { |card| Card.evaluate(card, ctx, revealed: lb_visible_categories) }
      end

      def lb_page_path(page)
        return lb_routes.page_path(page_key: page.key) unless current_tenant && page.tenant?

        lb_routes.tenant_page_path(tenant_id: tenancy.identifier(current_tenant), page_key: page.key)
      end

      def lb_visible_categories
        Visibility.visible(operator: current_operator, tenant: current_tenant)
      end

      # Whether the App link of +table+ is offered to the operator in the current context (declared, allowed, readable).
      def lb_app_link_offered?(table)
        AppLink.offered?(table: table.to_s, tenant: current_tenant, operator: current_operator, revealed: lb_visible_categories)
      end

      def lb_record_app_link_path(table, id)
        return lb_routes.record_app_link_path(table: table, id: id) unless current_tenant

        lb_routes.tenant_record_app_link_path(tenant_id: tenancy.identifier(current_tenant), table: table, id: id)
      end

      # The link buttons of +table+ the operator may follow here, as +[button, path]+ pairs for the record +id+.
      def lb_link_buttons(table, id)
        resource = Resource.for(table.to_s)
        return [] unless resource

        resource.link_buttons.select do |button|
          allowed?(button.permission, { tenant: current_tenant, table: table.to_s }) && AppLink.visible?(table.to_s, button.declaration, lb_visible_categories)
        end.map do |button|
          path = current_tenant ? lb_routes.tenant_record_link_button_path(tenant_id: tenancy.identifier(current_tenant), table: table, id: id, button_key: button.key) : lb_routes.record_link_button_path(table: table, id: id, button_key: button.key)
          [button, path]
        end
      end

      # The App link of the home of +tenant+, nil when the operator may not follow it or the app gave no base.
      def lb_tenant_app_link_path(tenant)
        return nil unless tenant && AppLink.tenant_offered?(tenant: tenant, operator: current_operator)

        lb_routes.tenant_app_link_path(tenant_id: tenancy.identifier(tenant))
      rescue StandardError => e
        Rails.error.report(e, handled: true, context: { app_link: "tenant_base" })
        raise if Lucid::Backoffice.configuration.raise_render_errors

        nil
      end

      def lb_current?(path, prefix: false)
        current = request.path.sub(%r{/\z}, "")
        target = path.sub(%r{/\z}, "")
        prefix ? (current == target || current.start_with?("#{target}/")) : current == target
      end

      def current_tenant
        return @current_tenant if defined?(@current_tenant)

        @current_tenant = params[:tenant_id].presence ? (tenancy.find(params[:tenant_id]) || raise(Lucid::Backoffice::Records::NotFound, "no tenant")) : nil
      end
    end
  end
end
