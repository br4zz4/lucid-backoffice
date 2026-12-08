module Lucid
  module Backoffice
    # Follows a link button of a Resource: the operator is checked, the button must be offered, the path is built
    # from the row and the browser is sent to that screen of the panel.
    class LinkButtonsController < ApplicationController
      def show
        button = Resource.for(params[:table])&.link_buttons&.find { |candidate| candidate.key.to_s == params[:button_key] }
        raise Records::NotFound, "no link button" unless button

        authorize!(button.permission, { tenant: current_tenant, table: params[:table] })
        raise Records::NotFound, "no link button" unless AppLink.visible?(params[:table], button.declaration, lb_visible_categories)

        row = AppLink.raw_row(params[:table], button.declaration.columns, params[:id], current_tenant)
        path = row && AppLink.build(button.declaration, row, current_tenant)
        raise Records::NotFound, "no link button" unless path&.match?(AppLink::RELATIVE)

        redirect_to "#{request.script_name}#{path}"
      end
    end
  end
end
