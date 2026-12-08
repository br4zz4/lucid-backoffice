require "lucid/backoffice/tenancy/null"

module Lucid
  module Backoffice
    # What the back office needs to know about tenants. An adapter answers: +tenants+, +find(identifier)+,
    # +identifier(tenant)+, +label(tenant)+, +schema_for(tenant)+ (nil means the shared schema),
    # +shared_schema+, +health(tenant)+ (nil hides the schema health section). An adapter may also answer
    # +search(query, limit:, offset:)+ and +count(query)+ (both or none) so the panel searches tenants on the server.
    # +tenants+, +search+ and +count+ take +include_archived:+ (default false): when the Resource of the tenant table
    # declares +archived+, archived tenants are left out unless it is true. Adapters that cannot tell ignore it.
    module Tenancy
      # The table whose rows are the tenants themselves, and the column holding each tenant's identifier.
      TenantTable = Data.define(:table, :identifier_column)

      module_function

      # @return [TenantTable, nil] what the adapter answers to the optional +tenant_table+
      def tenant_table(candidate = adapter)
        candidate.respond_to?(:tenant_table) ? candidate.tenant_table : nil
      end

      # @return [Resource, nil] the Resource of the tenant table when it declares +archived+
      def archived_resource(candidate = adapter)
        table = tenant_table(candidate)&.table
        resource = table && Resource.for(table)
        resource if resource&.archived?
      end

      # @return [Hash] +include_archived:+ for the adapter, only when archived tenants exist as a concept
      def archived_options(include_archived, candidate = adapter)
        archived_resource(candidate) ? { include_archived: include_archived } : {}
      end

      def adapter
        setting = Lucid::Backoffice.configuration.tenancy
        case setting
        when :none, nil then @null ||= Null.new
        when :lucid_tenancy
          unless defined?(Adapters::LucidTenancy)
            raise Error::ConfigurationConflict, "config.tenancy = :lucid_tenancy needs require \"lucid/backoffice/adapters/lucid_tenancy\""
          end

          @lucid_tenancy ||= Adapters::LucidTenancy.new
        else setting
        end
      end

      # @return [Boolean] whether the adapter offers the optional +search(query, limit:, offset:)+ and +count(query)+
      def searchable?(candidate = adapter)
        candidate.respond_to?(:search) && candidate.respond_to?(:count)
      end

      def reset!
        @null = @lucid_tenancy = nil
      end
    end
  end
end
