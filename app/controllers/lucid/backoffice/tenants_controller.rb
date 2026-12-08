module Lucid
  module Backoffice
    class TenantsController < ApplicationController
      SEARCH_LIMIT = 20

      def search
        return render(plain: "Not found", status: :not_found) unless Tenancy.searchable?(tenancy)

        authorize!(:view_tenant)
        found = tenancy.search(params[:q].to_s.first(100), limit: SEARCH_LIMIT, offset: 0, **Tenancy.archived_options(params[:archived].to_s == "1"))
        tenants = found.select { |tenant| allowed?(:view_tenant, { tenant: tenant }) }
        response.headers["Cache-Control"] = "no-store"
        render partial: "lucid/backoffice/tenants/switcher_items", locals: { tenants: tenants }, layout: false
      end

      def show
        authorize!(:view_tenant, { tenant: current_tenant })
        @tenant = current_tenant
        @health = tenancy.health(@tenant)
        @period = Registry::Period.for(params[:period])
        @ctx = Card::Context.new(period: @period, tenant: @tenant, table: nil, record: nil)
        @cards = lb_card_results(Registry.cards(on: :tenant), @ctx, { tenant: @tenant })
        @sections = Registry.sections(on: :tenant).select { |section| allowed?(section.permission, { tenant: @tenant }) }
      end
    end
  end
end
