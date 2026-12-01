module Lucid
  module Backoffice
    class DashboardController < ApplicationController
      def show
        authorize!(:view_dashboard)
        @period = Registry::Period.for(params[:period])
        ctx = Card::Context.new(period: @period, tenant: nil, table: nil, record: nil)
        @ctx = ctx
        @cards = Registry.cards(on: :dashboard).select { |card| allowed?(card.permission) }.map { |card| Card.evaluate(card, ctx, revealed: lb_revealed_categories) }
        @tenants = []
        @tenant_total = 0
        return unless allowed?(:view_tenant)

        if Tenancy.searchable?(tenancy)
          load_tenant_page
        else
          @tenants = tenancy.tenants
          @tenant_total = @tenants.size
        end
      end

      private

      def load_tenant_page
        per = Lucid::Backoffice.configuration.page_size
        @tenant_query = params[:q].to_s.strip.first(100)
        @tenant_total = tenancy.count(@tenant_query)
        @tenant_pages = [(@tenant_total / per.to_f).ceil, 1].max
        @tenant_page = params[:page].to_i.clamp(1, @tenant_pages)
        found = tenancy.search(@tenant_query, limit: per, offset: (@tenant_page - 1) * per)
        @tenants = found.select { |tenant| allowed?(:view_tenant, { tenant: tenant }) }
      end
    end
  end
end
