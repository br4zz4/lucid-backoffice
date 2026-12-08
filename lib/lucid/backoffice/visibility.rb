module Lucid
  module Backoffice
    # Which categories an operator may read in clear: the readable ones (permission +:read+) plus the revealed ones.
    module Visibility
      NEVER_READABLE = [Classification::PUBLIC, Classification::UNCLASSIFIED, "secret"].freeze

      module_function

      # @return [Array<String>] categories the app lets +operator+ read without a Reveal
      def readable(operator:, tenant: nil)
        return [] unless operator

        Current.readable_categories ||= (Lucid::Backoffice.configuration.categories.map(&:to_s) - NEVER_READABLE).select do |category|
          Authorization.allowed?(operator, :read, { tenant: tenant, category: category })
        end
      end

      # @return [Array<String>] readable categories plus the ones revealed
      def visible(operator:, tenant: nil)
        readable(operator: operator, tenant: tenant) | Reveal.categories_for(operator: operator, tenant: tenant)
      end
    end
  end
end
