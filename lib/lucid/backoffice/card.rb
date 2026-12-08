module Lucid
  module Backoffice
    # A block on a panel page: a figure the app computes or an app-rendered fragment.
    #
    #   r.card(:mrr, label: "MRR", format: :currency, trend: true, value: ->(ctx) { Invoice.paid.where(paid_at: ctx.range).sum(:amount) })
    #   r.card(:failed, label: "Failed", value: ->(ctx) { Job.failed.count }, tone: ->(n) { n.zero? ? :neutral : :danger },
    #                   link: { table: :jobs, filter: { status: "failed" } })
    #   r.card(:risk, label: "Risk", partial: "backoffice/cards/risk")
    Card = Data.define(:key, :label, :value, :partial, :format, :permission, :on, :tone, :color, :link, :trend, :category, :location)

    class Card
      FORMATS = %i[number currency percent text].freeze
      PLACES = %i[dashboard tenant].freeze
      RESOURCE_PLACES = %i[table record page].freeze
      BLANK = "—".freeze
      MINUS = "−".freeze
      GEM_ROOT = File.expand_path("..", __dir__)

      # What a card is evaluated against; +range+ and +key+ delegate to the period so +->(period) { period.range }+ still works.
      Context = Data.define(:period, :tenant, :table, :record) do
        def range = period.range
        def key = period.key
        def with_period(other) = with(period: other)
      end

      # The outcome of evaluating a card: what to show, how, where it leads, and the error that replaced it, if any.
      Result = Data.define(:card, :display, :error, :tone, :href, :trend, :masked) do
        def initialize(card:, display:, error: nil, tone: nil, href: nil, trend: nil, masked: false) = super
      end

      class << self
        def build(key, label:, value: nil, partial: nil, format: :number, permission: :view_dashboard, on: :dashboard,
                  tone: nil, color: nil, link: nil, trend: false, category: nil, **options)
          name = "card #{key.inspect}"
          raise Error::ConfigurationConflict, "#{name} takes value: or partial:, not both" if value && partial
          raise Error::ConfigurationConflict, "#{name} needs value: or partial:" unless value || partial
          raise Error::ConfigurationConflict, "#{name} format #{format.inspect} must be one of #{FORMATS.inspect}" unless FORMATS.include?(format)
          raise Error::ConfigurationConflict, "#{name} on: #{on.inspect} must be one of #{PLACES.inspect}" unless (PLACES + RESOURCE_PLACES).include?(on)
          raise Error::ConfigurationConflict, "#{name} has unknown options #{options.keys.inspect}" if options.any?

          raise Error::ConfigurationConflict, "#{name} category needs value:, a partial renders HTML the panel cannot mask" if category && partial

          verify_tone!(name, tone)
          verify_color!(name, color)
          verify_link!(name, link)
          verify_trend!(name, trend, partial, format)
          new(key: key.to_sym, label: label, value: value, partial: partial, format: format, permission: permission, on: on,
              tone: tone, color: color&.to_sym, link: link, trend: trend ? true : false, category: category&.to_s, location: declaration_site)
        end

        def evaluate(card, ctx, revealed: [])
          return Result.new(card: card, display: nil, href: href_for(card, ctx)) if card.partial

          diagnostics = Current.diagnostics_request
          origin = "card :#{card.key}"
          diagnostics ? diagnostics.with_origin(origin) { compute(card, ctx, revealed, diagnostics) } : compute(card, ctx, revealed, nil)
        rescue StandardError => e
          Rails.error.report(e, context: { card: card.key })
          Current.diagnostics_request&.record_error("card :#{card.key}", e, location: card.location)
          raise if Lucid::Backoffice.configuration.raise_render_errors

          Result.new(card: card, display: BLANK, error: e)
        end

        private

        def compute(card, ctx, revealed, diagnostics)
          raw = Tenancy.adapter.with(ctx.tenant) { card.value.call(ctx) }
          return masked_result(card, ctx, raw) if card.category && !revealed.map(&:to_s).include?(card.category)

          tone = tone_for(card, raw)
          declared = tone.nil? && declared_tone(card, raw)
          diagnostics&.record_problem(:invalid_tone, "card :#{card.key}", detail: "tone #{declared.inspect}") if declared
          Result.new(card: card, display: card.formatted(raw), tone: tone, href: href_for(card, ctx), trend: trend_for(card, ctx, raw))
        end

        def declared_tone(card, raw)
          card.tone.respond_to?(:call) ? card.tone.call(raw) : card.tone
        end

        def masked_result(card, ctx, raw)
          shown = Mask.call(value: raw, category: card.category, column_type: :string, revealed: false)
          Result.new(card: card, display: shown, href: href_for(card, ctx), masked: true)
        end

        def tone_for(card, raw)
          chosen = card.tone.respond_to?(:call) ? card.tone.call(raw) : card.tone
          chosen = chosen&.to_sym
          Theme::TONES.include?(chosen) ? chosen : nil
        end

        def href_for(card, ctx)
          link = card.link
          return nil unless link
          return link if link.key?(:table)

          path = link[:path]
          path.respond_to?(:call) ? path.call(ctx) : path
        end

        def trend_for(card, ctx, raw)
          return nil unless card.trend && raw.is_a?(Numeric)

          earlier = Tenancy.adapter.with(ctx.tenant) { card.value.call(ctx.with_period(ctx.period.previous)) }
          return nil unless earlier.is_a?(Numeric)

          delta = raw - earlier
          return "0" if delta.zero?

          "#{delta.positive? ? "+" : MINUS}#{card.formatted(delta.abs)}"
        end

        def verify_tone!(name, tone)
          return if tone.nil? || tone.respond_to?(:call) || (tone.respond_to?(:to_sym) && Theme::TONES.include?(tone.to_sym))

          raise Error::ConfigurationConflict, "#{name} tone #{tone.inspect} must be one of #{Theme::TONES.inspect} or a callable"
        end

        def verify_color!(name, color)
          return if color.nil? || (color.respond_to?(:to_sym) && Theme::PALETTE.include?(color.to_sym))

          raise Error::ConfigurationConflict, "#{name} color #{color.inspect} must be one of #{Theme::PALETTE.inspect}"
        end

        def verify_link!(name, link)
          return if link.nil?

          valid = link.is_a?(Hash) && ((link.keys - %i[table filter] == [] && link.key?(:table)) ||
                                       (link.keys == [:path] && (link[:path].is_a?(String) || link[:path].respond_to?(:call))))
          raise Error::ConfigurationConflict, "#{name} link must be { table:, filter: } or { path: String | callable }" unless valid
        end

        def verify_trend!(name, trend, partial, format)
          return unless trend

          raise Error::ConfigurationConflict, "#{name} trend needs value:, not partial:" if partial
          raise Error::ConfigurationConflict, "#{name} trend does not apply to format :text" if format == :text
        end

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
