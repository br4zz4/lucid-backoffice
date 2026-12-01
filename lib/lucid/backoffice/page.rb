module Lucid
  module Backoffice
    # A screen the app declares inside the panel, made of cards and sections.
    #
    #   r.page(:billing, label: "Billing", permission: :view_billing) do |p|
    #     p.card :mrr, label: "MRR", format: :currency, value: ->(ctx) { Invoice.paid.sum(:amount) }
    #     p.section :invoices, partial: "backoffice/billing/invoices"
    #   end
    Page = Data.define(:key, :label, :context, :permission, :cards, :sections, :location)

    class Page
      CONTEXTS = %i[shared tenant any].freeze

      # Collects what one +page+ block declares.
      class Builder
        attr_reader :cards, :sections

        def initialize(key)
          @key = key
          @cards = []
          @sections = []
        end

        def card(key, label:, permission: nil, **options)
          @cards << Card.build(key, label: label, permission: permission, on: :page, **options)
        end

        def section(key, partial:, permission: nil)
          site = caller_locations(1, 1).first
          @sections << Registry::Section.new(key: key.to_sym, partial: partial, permission: permission, on: :page, location: "#{site.path}:#{site.lineno}")
        end
      end

      def self.build(key, label:, context: :shared, permission: :view_dashboard, &block)
        raise Error::ConfigurationConflict, "page #{key.inspect} context #{context.inspect} must be one of #{CONTEXTS.inspect}" unless CONTEXTS.include?(context)

        builder = Builder.new(key)
        block&.call(builder)
        site = caller_locations(2, 1).first
        new(key: key.to_sym, label: label, context: context, permission: permission, cards: builder.cards.freeze,
            sections: builder.sections.freeze, location: "#{site.path}:#{site.lineno}")
      end

      def tenant? = %i[tenant any].include?(context)
      def shared? = %i[shared any].include?(context)
    end
  end
end
