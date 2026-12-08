require "lucid/tenancy"
require "lucid/backoffice"
require "lucid/backoffice/tenancy"

module Lucid
  module Backoffice
    module Adapters
      # Reads tenants and their schemas through Lucid::Tenancy's public API only.
      class LucidTenancy
        def tenants(include_archived: false)
          visible(tenant_class.all, include_archived).sort_by { |tenant| identifier(tenant).to_s }
        end

        # @return [Array] the tenants whose name or identifier contains +query+ (case-insensitive), ordered by identifier
        def search(query, limit:, offset: 0, include_archived: false)
          visible(matching(query), include_archived).order(tenant_class.tenant_identifier).limit(limit).offset(offset).to_a
        end

        # @return [Integer] how many tenants +search+ walks for +query+
        def count(query, include_archived: false)
          visible(matching(query), include_archived).count
        end

        def find(identifier)
          Lucid::Tenancy.tenant_class.find_by_tenancy_identifier(identifier)
        end

        def identifier(tenant)
          tenant.tenant_identifier.to_s
        end

        def label(tenant)
          tenant.respond_to?(:name) ? tenant.name.to_s : identifier(tenant)
        end

        def health(tenant)
          Lucid::Tenancy.health(tenant)
        end

        def multi_tenant? = true

        # @return [Tenancy::TenantTable] the table of the tenants, so a row of it can lead to its tenant
        def tenant_table
          Tenancy::TenantTable.new(table: tenant_class.table_name.to_s.split(".").last, identifier_column: tenant_class.tenant_identifier.to_s)
        end

        def with(tenant, &block)
          Lucid::Tenancy.with(tenant: tenant, &block)
        end

        def shared_schema
          Lucid::Tenancy.configuration.shared_schema
        end

        def schema_for(tenant)
          tenant ? tenant.schema_name : shared_schema
        end

        private

        def tenant_class
          Lucid::Tenancy.tenant_class
        end

        def visible(scope, include_archived)
          return scope if include_archived

          column = Tenancy.archived_resource(self)&.archived_column
          column && tenant_class.column_names.include?(column) ? scope.where(column => nil) : scope
        end

        def matching(query)
          scope = tenant_class.all
          term = query.to_s.strip
          return scope if term.empty?

          pattern = "%#{tenant_class.sanitize_sql_like(term)}%"
          table = tenant_class.arel_table
          condition = table[tenant_class.tenant_identifier].matches(pattern)
          condition = condition.or(table[:name].matches(pattern)) if tenant_class.column_names.include?("name")
          scope.where(condition)
        end
      end
    end
  end
end
