module Lucid
  module Backoffice
    # A button declared by a Resource that leads to another screen of the panel (+Resource.link_button+).
    LinkButton = Data.define(:key, :label, :icon, :permission, :declaration) do
      # @return [String]
      def text
        label.respond_to?(:call) ? label.call.to_s : label.to_s
      end
    end
  end
end
