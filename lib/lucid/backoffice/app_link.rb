module Lucid
  module Backoffice
    # A way out of the panel to the same thing in the host app. The app declares where each table lives
    # (+Resource.app_link+) and the base of each context (+config.tenant_app_link+, +config.shared_app_link+);
    # the URL is only resolved when the operator follows the link, never rendered in the page.
    module AppLink
      PLACEHOLDER = /\{([a-z_][a-z0-9_]*)\}/
      RELATIVE = %r{\A/(?![/\\])[^\s\\]*\z}
      ABSOLUTE = %r{\Ahttps?://\S+\z}

      # The URL cannot be trusted: wrong scheme, a host out of +config.app_link_hosts+ or a path that is not one.
      class Unsafe < Error
        attr_reader :host

        def initialize(message = nil, host: nil)
          super(message)
          @host = host
        end
      end

      Declaration = Data.define(:template, :tenant_column, :from, :block) do
        # @return [Array<String>] the columns the URL depends on
        def columns
          (template ? template.scan(PLACEHOLDER).flatten : []) | from.map(&:to_s) | [tenant_column&.to_s].compact
        end
      end

      module_function

      # @return [Boolean] whether +template+ is a path starting with one slash or an absolute http(s) URL
      def valid_template?(template)
        template.is_a?(String) && (template.match?(RELATIVE) || template.match?(ABSOLUTE))
      end

      # @return [Declaration, nil] the declared one, or the automatic one of the adapter's tenant table
      def declaration_for(table)
        declared = Resource.for(table)&.app_link
        return declared if declared

        tenant_table = Tenancy.tenant_table
        return nil unless tenant_table && tenant_table.table.to_s == table.to_s

        Declaration.new(template: "/", tenant_column: tenant_table.identifier_column, from: [], block: nil)
      end

      # @return [String] the base URL of the context ("" when the app configured none)
      def base(tenant)
        config = Lucid::Backoffice.configuration
        value = if tenant
                  config.tenant_app_link&.call(tenant) || config.impersonation.entry_url&.call(tenant)
                else
                  shared = config.shared_app_link
                  shared.respond_to?(:call) ? shared.call : shared
                end
        value.to_s.chomp("/")
      end

      # @return [Boolean] whether the tenant home can be offered: the operator may and the app gave a base
      def tenant_offered?(tenant:, operator:)
        base(tenant).present? && Authorization.allowed?(operator, :open_app_link, { tenant: tenant })
      end

      # @return [String] the validated URL of the home of +tenant+
      # @raise [Unsafe]
      def tenant_url(tenant)
        validate!("#{base(tenant)}/")
      end

      # @return [Boolean] whether the link of +table+ is offered in +tenant+: declared, allowed, and every
      #   column it depends on is public or revealed
      def offered?(table:, tenant:, operator:, revealed:)
        declaration = declaration_for(table)
        return false unless declaration
        return false unless Authorization.allowed?(operator, :open_app_link, { tenant: tenant, table: table.to_s })

        visible?(table, declaration, revealed)
      end

      def visible?(table, declaration, revealed)
        declaration.columns.all? do |column|
          category = Classification.category_for(table, column)
          !hidden?(table, column) && (category == Classification::PUBLIC || Array(revealed).include?(category))
        end
      end

      def hidden?(table, column)
        column.to_s.match?(Lucid::Backoffice.configuration.secret_columns) ||
          Resource.for(table)&.hidden&.include?(column.to_s) ||
          Classification.category_for(table, column) == "secret"
      end

      # @return [String, nil] the validated URL of a record, nil when it cannot be built (missing record,
      #   empty value, unknown tenant)
      # @raise [Unsafe]
      def resolve(table:, id:, tenant:, revealed:)
        declaration = declaration_for(table)
        return nil unless declaration && visible?(table, declaration, revealed)

        row = raw_row(table, declaration.columns, id, tenant)
        row && url_for(declaration, row, tenant)
      end

      # @return [String, nil] path (and query) of the record, without host; nil when it is not a plain
      #   path or a dependency is not public
      def path_for(table:, row:, tenant:)
        declaration = declaration_for(table)
        return nil unless declaration && declaration.tenant_column.nil?
        return nil unless declaration.columns.all? { |column| Classification.category_for(table, column) == Classification::PUBLIC && !hidden?(table, column) }

        path = build(declaration, row, tenant)
        path if path&.match?(RELATIVE)
      end

      def url_for(declaration, row, tenant)
        path = build(declaration, row, tenant)
        return nil if path.nil?
        raise Unsafe, "app link is neither a path nor an http(s) URL" unless path.match?(RELATIVE) || path.match?(ABSOLUTE)

        absolute = path.match?(ABSOLUTE)
        url = path
        unless absolute
          scope = declaration.tenant_column ? Tenancy.adapter.find(row[declaration.tenant_column.to_s].to_s) : tenant
          return nil if declaration.tenant_column && scope.nil?

          url = "#{base(scope)}#{path}"
        end
        validate!(url)
      end

      def build(declaration, row, tenant)
        return nil if declaration.columns.any? { |column| row[column].to_s.empty? }

        escaped = row.transform_values { |value| ERB::Util.url_encode(value.to_s) }
        return declaration.block.call(escaped, tenant).to_s.presence if declaration.block

        declaration.template.gsub(PLACEHOLDER) { escaped[Regexp.last_match(1)] }
      end

      # @raise [Unsafe]
      def validate!(url)
        return url if url.match?(RELATIVE)
        raise Unsafe, "app link is neither a path nor an http(s) URL" unless url.match?(ABSOLUTE)

        host = URI.parse(url).host
        raise Unsafe, "app link has no host" if host.nil?
        raise Unsafe.new("app link host is not allowed", host: host) unless host_allowed?(host)

        url
      rescue URI::InvalidURIError
        raise Unsafe, "app link is not a valid URL"
      end

      def host_allowed?(host)
        allowed = Lucid::Backoffice.configuration.app_link_hosts
        return true if allowed.nil? || allowed.empty?

        allowed.any? { |entry| entry.is_a?(Regexp) ? entry.match?(host) : entry.to_s == host }
      end

      def raw_row(table, columns, id, tenant)
        return nil unless id.to_s.match?(/\A\d+\z/)

        id = id.to_i

        schema = Tenancy.adapter.schema_for(tenant)
        return nil unless Catalog.table?(schema, table)

        connection = ActiveRecord::Base.lease_connection
        known = Catalog.column_names(schema, table)
        return nil unless known.include?("id") && columns.all? { |column| known.include?(column) }

        select = columns.empty? ? "1 AS one" : columns.map { |column| connection.quote_column_name(column) }.join(", ")
        connection.select_all("SELECT #{select} FROM #{connection.quote_table_name(schema)}.#{connection.quote_table_name(table)} WHERE id = #{id} LIMIT 1").first
      end
    end
  end
end
