module Lucid
  module Backoffice
    # Options of the back office, set with {Lucid::Backoffice.configure}.
    class Configuration
      DEFAULT_CATEGORIES = %w[public contact documents minors financial free_text unclassified].freeze
      DEFAULT_SECRET_COLUMNS = /password|token|secret|digest|otp|encrypted/i

      # Integration with the host app.
      attr_accessor :current_operator, :authenticate, :sign_out_path, :sign_out_method, :operator_label, :current_actor
      attr_reader :authorize

      # Data.
      attr_accessor :tenancy, :classification_path, :hidden_tables, :secret_columns, :page_size, :resources_path
      attr_reader :categories

      # Reveals.
      attr_accessor :reveal_duration, :reveal_reason_min
      attr_reader :require_reason

      # App links: the base URL of a tenant (+->(tenant) { }+, defaults to +impersonation.entry_url+), of the shared
      # context (a String or a callable) and the hosts an absolute App link may point to (Strings or Regexps; none
      # means any).
      attr_accessor :tenant_app_link, :shared_app_link, :app_link_hosts

      # Whether a card or section that fails to render raises (default in test) or shows a dash and is reported.
      attr_writer :raise_render_errors

      # Whether the dashboard lists the latest activity events (to operators who may view activity).
      attr_accessor :dashboard_activity

      # Diagnostics: who sees them (a callable, default development only), whether they are also emitted as
      # +diagnostic.lucid_backoffice+ events, and the limits that make a query or a page a problem.
      attr_accessor :diagnostics, :diagnostic_events, :slow_query_ms, :n_plus_one_threshold, :query_count_threshold

      # Whether the app can send email: a callable, or nil to read the ActionMailer settings.
      attr_writer :email_available

      # Activity trail.
      attr_accessor :activity_retention, :activity_purge_batch

      # Impersonation hooks and limits. The app supplies how to find and sign in a user.
      Impersonation = Struct.new(:find_user, :sign_in, :sign_out, :entry_url, :return_url, :duration, :tenant_for_request, :read_only_except)

      # Appearance.
      attr_accessor :title, :layout, :terms, :tenant_color
      attr_reader :brand_color, :theme, :stylesheet, :extra_stylesheets, :color_schemes

      STYLESHEET_REFERENCE = %r{\A(/(?!/)|https?://)[^\s"'<>\\]*\z}

      # @return [Boolean] whether Actions may offer to send an email
      def email_available?
        @email_available.respond_to?(:call) ? !!@email_available.call : Mail.available?
      end

      def raise_render_errors
        @raise_render_errors.nil? ? (defined?(Rails) && Rails.respond_to?(:env) && Rails.env.test?) || false : @raise_render_errors
      end

      def impersonation
        @impersonation ||= Impersonation.new(nil, nil, nil, nil, nil, 30 * 60, nil, [])
      end

      def initialize
        @sign_out_method = :get
        @authorize = ->(_operator, _permission, _context) { false }
        @tenancy = :none
        @categories = DEFAULT_CATEGORIES.dup
        @hidden_tables = []
        @secret_columns = DEFAULT_SECRET_COLUMNS
        @page_size = 25
        @dashboard_activity = true
        @diagnostics = -> { Rails.env.development? }
        @diagnostic_events = false
        @slow_query_ms = 200
        @n_plus_one_threshold = 5
        @query_count_threshold = 50
        @reveal_duration = 15 * 60
        @reveal_reason_min = 10
        @require_reason = REASON_KINDS.to_h { |kind| [kind, true] }
        @activity_retention = 6 * 30 * 24 * 3600
        @activity_purge_batch = 1000
        @title = "Back office"
        @terms = {}
        @theme = {}
        @color_schemes = Theme::SCHEME_NAMES.dup.freeze
        @stylesheet = :default
        @extra_stylesheets = []
      end

      # The accent color of the panel, +#rgb+ or +#rrggbb+; the text over it is chosen for contrast.
      def brand_color=(color)
        Theme.validate_color!(color) unless color.nil?
        @brand_color = color
      end

      # Overrides of the design tokens (see {Theme::TOKENS}), e.g. +{ bg: "#111", radius: "4px" }+; the keys
      # +light:+ and +dark:+ hold overrides of one color scheme only.
      def theme=(tokens)
        raise Error::ConfigurationConflict, "config.theme must be a Hash" unless tokens.respond_to?(:to_h)

        normalized = tokens.to_h.transform_keys { |key| key.to_s.to_sym }
        @theme = normalized.to_h do |token, value|
          next [token, scheme_tokens(token, value)] if Theme::SCHEME_NAMES.include?(token)

          Theme.validate_token!(token, value)
          [token, value.to_s]
        end
      end

      # Whether an operator must justify a Reveal, an Action or an Impersonation: +true+/+false+ for all three, or
      # +{ reveal: true, action: false }+ (a missing kind stays required). A waived reason is recorded as
      # {REASON_DISABLED}.
      def require_reason=(setting)
        @require_reason = case setting
                          when true, false then REASON_KINDS.to_h { |kind| [kind, setting] }
                          when Hash then reason_settings(setting)
                          else raise Error::ConfigurationConflict, "config.require_reason takes true, false or a Hash, got #{setting.inspect}"
                          end
      end

      def reason_required?(kind)
        @require_reason.fetch(kind.to_sym)
      end

      # @return [String] the reason to record: what the operator wrote, or {REASON_DISABLED} when blank and waived.
      #   When the kind is required, the fixed text itself is not a reason (it would fake a waiver in the trail) and counts as blank.
      def resolve_reason(kind, reason, required: reason_required?(kind))
        text = reason.to_s.strip
        return text.empty? ? REASON_DISABLED : text unless required

        text.casecmp?(REASON_DISABLED) ? "" : text
      end

      # @return [Array<Symbol>] the kinds whose reason is waived
      def reasons_disabled
        REASON_KINDS.reject { |kind| reason_required?(kind) }
      end

      # The color schemes the panel offers: +%i[dark light]+ (default, the operator toggles) or only one of them.
      def color_schemes=(schemes)
        list = Array(schemes).map { |scheme| scheme.to_s.to_sym }
        invalid = list - Theme::SCHEME_NAMES
        raise Error::ConfigurationConflict, "config.color_schemes takes #{Theme::SCHEME_NAMES.inspect}, got #{invalid.first.inspect}" if invalid.any?
        raise Error::ConfigurationConflict, "config.color_schemes needs at least one scheme" if list.empty?
        raise Error::ConfigurationConflict, "config.color_schemes has a repeated scheme" if list.uniq.size != list.size

        @color_schemes = list.freeze
      end

      # +:default+ serves the gem's CSS; a path or URL (or a list of them) replaces it entirely; +nil+ serves none.
      def stylesheet=(reference)
        references = Array(reference)
        references.each { |item| validate_stylesheet!(:stylesheet, item) unless item == :default }
        raise Error::ConfigurationConflict, "config.stylesheet :default cannot be mixed with paths" if references.include?(:default) && references.size > 1

        @stylesheet = reference.is_a?(Array) ? references.freeze : reference
      end

      # Stylesheets loaded after the default (or replacement) one; the place for small adjustments.
      def extra_stylesheets=(references)
        list = Array(references)
        list.each { |item| validate_stylesheet!(:extra_stylesheets, item) }
        @extra_stylesheets = list.freeze
      end

      # @return [Array<String>] the stylesheet URLs of the layout, in order, given the engine's own routes
      def stylesheet_urls(default_url)
        base = stylesheet == :default ? [default_url] : Array(stylesheet)
        base + extra_stylesheets
      end

      # @param callable [#call] +->(operator, permission, context) { }+; the default denies everything
      def authorize=(callable)
        raise Error::ConfigurationConflict, "authorize must respond to call" unless callable.respond_to?(:call)

        @authorize = callable
      end

      def categories=(list)
        @categories = Array(list).map(&:to_s)
      end

      # @raise [Error::ConfigurationConflict] naming the key that is missing or inconsistent
      def validate!
        %i[current_operator authenticate].each do |key|
          raise Error::ConfigurationConflict, "config.#{key} is required" unless public_send(key).respond_to?(:call)
        end
        if classification_path && !File.file?(classification_path.to_s)
          raise Error::ConfigurationConflict, "config.classification_path #{classification_path.inspect} does not exist"
        end
        validate_tenancy_search!
        validate_diagnostics!
        validate_app_links!
        raise Error::ConfigurationConflict, "config.categories must include public and unclassified" unless (%w[public unclassified] - categories).empty?

        self
      end

      private

      def validate_app_links!
        if tenant_app_link && !tenant_app_link.respond_to?(:call)
          raise Error::ConfigurationConflict, "config.tenant_app_link must respond to call"
        end
        if shared_app_link && !shared_app_link.respond_to?(:call) && !(shared_app_link.is_a?(String) && shared_app_link.match?(AppLink::ABSOLUTE))
          raise Error::ConfigurationConflict, "config.shared_app_link must be an http(s) URL or respond to call, got #{shared_app_link.inspect}"
        end
        return if app_link_hosts.nil?

        valid = app_link_hosts.is_a?(Array) && app_link_hosts.all? { |host| host.is_a?(String) || host.is_a?(Regexp) }
        raise Error::ConfigurationConflict, "config.app_link_hosts must be an Array of Strings or Regexps, got #{app_link_hosts.inspect}" unless valid
      end

      def validate_diagnostics!
        raise Error::ConfigurationConflict, "config.diagnostics must respond to call" unless diagnostics.respond_to?(:call)
        raise Error::ConfigurationConflict, "config.diagnostic_events must be true or false" unless [true, false].include?(diagnostic_events)

        %i[slow_query_ms n_plus_one_threshold query_count_threshold].each do |key|
          value = public_send(key)
          raise Error::ConfigurationConflict, "config.#{key} must be a positive Integer, got #{value.inspect}" unless value.is_a?(Integer) && value.positive?
        end
      end

      def reason_settings(setting)
        resolved = REASON_KINDS.to_h { |kind| [kind, true] }
        setting.each do |kind, value|
          key = kind.to_s.to_sym
          raise Error::ConfigurationConflict, "config.require_reason has no kind #{kind.inspect}; known: #{REASON_KINDS.join(", ")}" unless REASON_KINDS.include?(key)
          raise Error::ConfigurationConflict, "config.require_reason[#{key.inspect}] must be true or false, got #{value.inspect}" unless [true, false].include?(value)

          resolved[key] = value
        end
        resolved
      end

      def validate_tenancy_search!
        return if [:none, nil, :lucid_tenancy].include?(tenancy)

        offered = %i[search count].select { |method| tenancy.respond_to?(method) }
        return if offered.empty? || offered.size == 2

        raise Error::ConfigurationConflict, "config.tenancy adapter must implement both search and count (only #{offered.first} found)"
      end

      def scheme_tokens(scheme, value)
        raise Error::ConfigurationConflict, "config.theme[#{scheme.inspect}] must be a Hash of tokens" unless value.respond_to?(:to_h)

        value.to_h.to_h do |token, token_value|
          key = token.to_s.to_sym
          Theme.validate_token!(key, token_value)
          [key, token_value.to_s]
        end
      end

      def validate_stylesheet!(key, reference)
        return if reference.is_a?(String) && reference.match?(STYLESHEET_REFERENCE)

        raise Error::ConfigurationConflict, "config.#{key} takes a path starting with / or an http(s) URL, got #{reference.inspect}"
      end
    end
  end
end
