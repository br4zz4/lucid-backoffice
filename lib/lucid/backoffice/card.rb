module Lucid
  module Backoffice
    # A block on a panel page: a figure the app computes or an app-rendered fragment.
    #
    #   r.card(:mrr, label: "MRR", format: :currency, value: ->(ctx) { Invoice.paid.sum(:amount) })
    #   r.card(:risk, label: "Risk", partial: "backoffice/cards/risk")
    Card = Data.define(:key, :label, :value, :partial, :format, :permission, :on, :location)

    class Card
      FORMATS = %i[number currency percent text].freeze
      PLACES = %i[dashboard tenant].freeze
      BLANK = "—".freeze
      GEM_ROOT = File.expand_path("..", __dir__)

      # What a card is evaluated against; +range+ and +key+ delegate to the period so +->(period) { period.range }+ still works.
      Context = Data.define(:period, :tenant, :table, :record) do
        def range = period.range
        def key = period.key
      end

      # The outcome of evaluating a card: the text to show, or the error that replaced it.
      Result = Data.define(:card, :display, :error)

      class << self
        def build(key, label:, value: nil, partial: nil, format: :number, permission: :view_dashboard, on: :dashboard, **options)
          name = "card #{key.inspect}"
          raise Error::ConfigurationConflict, "#{name} takes value: or partial:, not both" if value && partial
          raise Error::ConfigurationConflict, "#{name} needs value: or partial:" unless value || partial
          raise Error::ConfigurationConflict, "#{name} format #{format.inspect} must be one of #{FORMATS.inspect}" unless FORMATS.include?(format)
          raise Error::ConfigurationConflict, "#{name} on: #{on.inspect} must be one of #{PLACES.inspect}" unless PLACES.include?(on)
          raise Error::ConfigurationConflict, "#{name} has unknown options #{options.keys.inspect}" if options.any?

          new(key: key.to_sym, label: label, value: value, partial: partial, format: format, permission: permission, on: on,
              location: declaration_site)
        end

        def evaluate(card, ctx, revealed: [])
          return Result.new(card: card, display: nil, error: nil) if card.partial

          raw = Tenancy.adapter.with(ctx.tenant) { card.value.call(ctx) }
          Result.new(card: card, display: card.formatted(raw), error: nil)
        rescue StandardError => e
          Rails.error.report(e, context: { card: card.key })
          raise if Lucid::Backoffice.configuration.raise_render_errors

          Result.new(card: card, display: BLANK, error: e)
        end

        private

        def declaration_site
          frame = caller_locations(2, 12).find { |location| !location.path.start_with?(GEM_ROOT) }
          frame && "#{frame.path}:#{frame.lineno}"
        end
      end

      def formatted(raw)
        return BLANK if raw.nil?

        helper = ActiveSupport::NumberHelper
        case format
        when :number then helper.number_to_delimited(raw)
        when :currency then helper.number_to_currency(raw)
        when :percent then helper.number_to_percentage(raw, precision: 1)
        else raw.to_s
        end
      end
    end
  end
end
