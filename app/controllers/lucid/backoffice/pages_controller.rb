module Lucid
  module Backoffice
    class PagesController < ApplicationController
      def show
        page = Registry.page(params[:page_key])
        raise Records::NotFound, "no page" unless page

        authorize!(page.permission, { tenant: params[:tenant_id].present? ? tenancy.find(params[:tenant_id]) : nil })
        raise Records::NotFound, "no page" unless current_tenant ? page.tenant? : page.shared?

        @page = page
        @period = Registry::Period.for(params[:period])
        @ctx = Card::Context.new(period: @period, tenant: current_tenant, table: nil, record: nil)
        @cards = lb_card_results(page.cards, @ctx, { tenant: current_tenant })
        @sections = page.sections.select { |section| section.permission.nil? || allowed?(section.permission, { tenant: current_tenant }) }
      end
    end
  end
end
