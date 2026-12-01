require "digest"
require "zlib"

module Lucid
  module Backoffice
    # Design tokens of the panel. The default look is layered slate with an indigo accent, in a dark and a light
    # color scheme; every token is a CSS custom property (+--lb-<token>+) that an app overrides with +config.theme+
    # (plain, or per scheme under +light:+/+dark:+) and +config.brand_color+, or replaces together with the whole
    # stylesheet through +config.stylesheet+.
    module Theme
      COMMON = {
        accent: "#4f46e5",
        on_accent: "#fff",
        ok: "#22c55e",
        warn: "#f59e0b",
        danger: "#ef4444",
        indigo: "#6366f1",
        orange: "#fb923c",
        yellow: "#facc15",
        lime: "#a3e635",
        magenta: "#e879f9",
        font_sans: '"Inter Variable", Inter, ui-sans-serif, system-ui, -apple-system, "Segoe UI", sans-serif',
        font_mono: '"JetBrains Mono Variable", "JetBrains Mono", ui-monospace, "SF Mono", Menlo, monospace',
        radius: "12px"
      }.freeze

      SCHEMES = {
        dark: {
          bg: "#11131c",
          surface: "#191c28",
          raised: "#222637",
          border: "rgb(255 255 255 / .09)",
          border_strong: "rgb(255 255 255 / .18)",
          text: "#e8eaf2",
          muted: "#9096ab"
        }.freeze,
        light: {
          bg: "#f5f6fa",
          surface: "#ffffff",
          raised: "#eceef5",
          border: "rgb(15 23 42 / .1)",
          border_strong: "rgb(15 23 42 / .22)",
          text: "#151826",
          muted: "#5d6378"
        }.freeze
      }.freeze

      SCHEME_NAMES = SCHEMES.keys.freeze
      TOKENS = (COMMON.keys + SCHEMES[:dark].keys).freeze
      PALETTE = %i[indigo orange yellow lime magenta].freeze
      TONES = (%i[ok warn danger neutral] + PALETTE).freeze
      LINKS = {
        dark: "color-mix(in srgb, var(--lb-accent) 62%, var(--lb-text))",
        light: "var(--lb-accent)"
      }.freeze

      HEX_COLOR = /\A#(\h{3}|\h{6})\z/
      SAFE_VALUE = %r{\A[\w #%.,()/"'-]+\z}
      FORBIDDEN_FRAGMENTS = /url\(|expression\(|@import|javascript:/i
      CONTRAST_CROSSOVER = 0.179

      class << self
        # @raise [Error::ConfigurationConflict] when the token is unknown or the value could break out of a declaration
        def validate_token!(token, value)
          raise Error::ConfigurationConflict, "config.theme has no token #{token.inspect}; known: #{TOKENS.join(", ")}" unless TOKENS.include?(token)

          text = value.to_s
          return if text.match?(SAFE_VALUE) && !text.match?(FORBIDDEN_FRAGMENTS)

          raise Error::ConfigurationConflict, "config.theme[#{token.inspect}] #{value.inspect} is not a plain CSS value"
        end

        # @raise [Error::ConfigurationConflict] unless the color is +#rgb+ or +#rrggbb+
        def validate_color!(value)
          return if value.is_a?(String) && value.match?(HEX_COLOR)

          raise Error::ConfigurationConflict, "config.brand_color must be #rgb or #rrggbb, got #{value.inspect}"
        end

        # @return [Hash{Symbol=>String}] common tokens and the scheme's, then +brand_color+ (with a readable text
        #   color), then the plain +theme+, then the scheme's own overrides
        def tokens(configuration = Lucid::Backoffice.configuration, scheme: :dark)
          resolved = COMMON.merge(SCHEMES.fetch(scheme))
          if configuration.brand_color
            resolved[:accent] = configuration.brand_color
            resolved[:on_accent] = contrast_for(configuration.brand_color)
          end
          plain = configuration.theme.reject { |key, _| SCHEME_NAMES.include?(key) }
          resolved.merge(plain).merge(configuration.theme.fetch(scheme, {}))
        end

        # @return [String] the rules that set every token, for the schemes the app allows
        def css(configuration = Lucid::Backoffice.configuration)
          schemes = configuration.color_schemes
          return block(".lb", configuration, schemes.first) if schemes.size == 1

          [
            block(".lb", configuration, :dark),
            block('.lb[data-lb-scheme="light"]', configuration, :light),
            "@media (prefers-color-scheme: light){#{block('.lb:not([data-lb-scheme="dark"])', configuration, :light).chomp}}\n"
          ].join
        end

        def digest(configuration = Lucid::Backoffice.configuration)
          Digest::SHA256.hexdigest(css(configuration))[0, 12]
        end

        # @return [String] +#000+ or +#fff+, whichever reads better over the given hex color
        def contrast_for(hex)
          digits = hex.delete("#")
          digits = digits.chars.map { |char| char * 2 }.join if digits.length == 3
          red, green, blue = digits.scan(/../).map { |pair| linear(pair.hex / 255.0) }
          (0.2126 * red + 0.7152 * green + 0.0722 * blue) > CONTRAST_CROSSOVER ? "#000" : "#fff"
        end

        # @return [Symbol] a palette tone derived from the key, the same in every process and on every machine
        def tone_for(key)
          PALETTE[Zlib.crc32(key.to_s) % PALETTE.size]
        end

        private

        def block(selector, configuration, scheme)
          declarations = tokens(configuration, scheme: scheme).map { |token, value| "--lb-#{token.to_s.tr("_", "-")}:#{value}" }
          declarations << "--lb-link:#{LINKS.fetch(scheme)}"
          declarations << "color-scheme:#{scheme}"
          "#{selector}{#{declarations.join(";")}}\n"
        end

        def linear(channel)
          channel <= 0.03928 ? channel / 12.92 : ((channel + 0.055) / 1.055)**2.4
        end
      end
    end
  end
end
