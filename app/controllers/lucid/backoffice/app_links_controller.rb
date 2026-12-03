module Lucid
  module Backoffice
    # Follows an App link. The URL is resolved here, on the click, never rendered in a page: the operator is
    # checked, the link must be offered, the URL must be safe, the visit is recorded and only then redirected.
    class AppLinksController < ApplicationController
      before_action :load_scope

      def record
        authorize!(:open_app_link, { tenant: current_tenant, table: params[:table] })
        raise Records::NotFound, "no app link" unless params[:id].to_s.match?(/\A\d+\z/)

        id = params[:id].to_i
        raise Records::NotFound, "no app link" unless AppLink.offered?(table: params[:table], tenant: current_tenant, operator: current_operator, revealed: lb_revealed_categories)

        url = guarded { AppLink.resolve(table: params[:table], id: id, tenant: current_tenant, revealed: lb_revealed_categories) }
        return unless url

        PanelActivity.app_link(tenant: current_tenant, table: params[:table], id: id)
        leave(url)
      end

      def tenant
        authorize!(:open_app_link, { tenant: current_tenant })
        raise Records::NotFound, "no app link" unless current_tenant && AppLink.base(current_tenant).present?

        url = guarded { AppLink.tenant_url(current_tenant) }
        return unless url

        PanelActivity.app_link(tenant: current_tenant)
        leave(url)
      end

      private

      def guarded
        yield.tap { |url| raise Records::NotFound, "no app link" if url.nil? }
      rescue AppLink::Unsafe => e
        Rails.error.report(e, handled: true, context: { app_link: params[:table] || "tenant" })
        Current.diagnostics_request&.record_problem(:app_link_host, "app_link", detail: Rails.env.development? ? (e.host || e.message) : nil)
        render plain: "App link unavailable", status: :unprocessable_entity
        nil
      end

      def leave(url)
        response.headers["Referrer-Policy"] = "no-referrer"
        response.headers["Cache-Control"] = "no-store"
        redirect_to url, allow_other_host: true
      end

      def load_scope
        Current.tenant_identifier = current_tenant && tenancy.identifier(current_tenant)
      end
    end
  end
end
