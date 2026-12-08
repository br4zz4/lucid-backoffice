require "did_you_mean"
require "lucid/backoffice/diagnostics/request"

module Lucid
  module Backoffice
    # What the panel finds wrong in how the app declared it: names that do not exist, missing indexes and
    # missing partials. Needs the catalog only, never table data.
    module Diagnostics
      Problem = Data.define(:kind, :subject, :message, :location, :suggestion)

      LOCK = Monitor.new

      module_function

      # @return [Array<Problem>]
      def check
        Checker.new.run
      end

      # @return [Array<Problem>] the result of {check}, kept until {reset!}
      def cached
        LOCK.synchronize { @cached ||= check }
      end

      def reset!
        LOCK.synchronize do
          @cached = nil
          @warned = false
        end
      end

      # Logs once per process a summary of configuration problems when the diagnostics are off in production.
      def warn_once
        return if !Rails.env.production? || Lucid::Backoffice.configuration.diagnostics.call

        problems = LOCK.synchronize do
          next nil if @warned

          @warned = true
          cached
        end
        return unless problems
        return if problems.empty?

        Rails.logger.warn("[lucid-backoffice] #{problems.size} configuration problems: #{problems.map(&:subject).join(", ")}")
      end

      def format(problem)
        line = "#{problem.subject} — #{problem.message}"
        line += " (did you mean #{problem.suggestion}?)" if problem.suggestion
        line += " [#{problem.location}]" if problem.location
        line
      end

      # Walks every declaration of Resources, Registry entries and Pages against the catalog.
      class Checker
        def initialize
          adapter = Tenancy.adapter
          tenant = adapter.multi_tenant? ? adapter.tenants.first : nil
          @schemas = [adapter.shared_schema, (adapter.schema_for(tenant) if tenant)].compact.uniq
          @problems = []
        end

        def run
          Resource.registry.each { |resource| check_resource(resource) }
          check_cards
          check_menu
          check_partials
          @problems
        end

        private

        def tables = (@tables ||= @schemas.flat_map { |schema| Catalog.tables(schema) }.uniq)
        def table?(table) = tables.include?(table.to_s)

        def columns_of(table)
          @columns ||= {}
          @columns[table.to_s] ||= @schemas.flat_map { |schema| Catalog.column_names(schema, table) }.uniq
        end

        def indexed_of(table)
          @indexed ||= {}
          @indexed[table.to_s] ||= @schemas.flat_map { |schema| Catalog.indexed_columns(schema, table) }.uniq
        end

        def add(kind, subject, message, location, suggestion = nil)
          @problems << Problem.new(kind: kind, subject: subject, message: message, location: location, suggestion: suggestion)
        end

        def suggest(name, dictionary)
          DidYouMean::SpellChecker.new(dictionary: dictionary).correct(name.to_s).first
        end

        def check_resource(resource)
          label = resource.name || resource.table.to_s
          location = resource.name && source_of(resource.name)
          unless table?(resource.table)
            add(:name, "#{label} table :#{resource.table}", "table not found", location, suggest(resource.table, tables))
            return
          end

          declared = {
            columns: resource.columns, detail: resource.detail, hide: resource.hidden, column: resource.display.keys,
            search: resource.searchable, filter: resource.filters, editable: (resource.editable_through_command? ? [] : resource.editable_columns),
            creatable: (resource.creatable_through_command? ? [] : resource.creatable_columns),
            label: [resource.label && resource.label[:from]].compact, app_link: resource.app_link&.columns || [],
            archived: [resource.archived_column].compact
          }
          declared.each { |kind, names| Array(names).each { |name| check_column(label, kind, resource.table, name, location) } }
          resource.filters.each { |name| check_index(label, :filter, resource.table, name, location) }
          resource.associations.each { |association| check_association(label, association, location) }
          resource.references.each { |name, declaration| check_reference(label, name, declaration, location) }
          (resource.cards + resource.record_cards).each { |card| check_link(card, label, location) }
        end

        def check_column(label, kind, table, name, location)
          return if columns_of(table).include?(name.to_s)

          add(:name, "#{label} #{kind} :#{name}", "column not found in #{table}", location, suggest(name, columns_of(table)))
        end

        def check_index(label, kind, table, name, location)
          return unless columns_of(table).include?(name.to_s)
          return if indexed_of(table).include?(name.to_s)

          add(:index, "#{label} #{kind} :#{name}", "no index on #{table}.#{name}", location)
        end

        def check_reference(label, name, declaration, location)
          subject = "#{label} column :#{name} reference"
          table = declaration[:table]
          return add(:name, "#{subject} table :#{table}", "table not found", location, suggest(table, tables)) unless table?(table)

          check_column(subject, :show, table, declaration[:show], location)
        end

        def check_association(label, association, location)
          subject = "#{label} association :#{association.name}"
          return add(:name, "#{subject} table :#{association.table}", "table not found", location, suggest(association.table, tables)) unless table?(association.table)

          unless columns_of(association.table).include?(association.foreign_key)
            return add(:name, subject, "column not found in #{association.table}", location, suggest(association.foreign_key, columns_of(association.table)))
          end

          check_index(label, "association :#{association.name} foreign_key", association.table, association.foreign_key, location)
        end

        def check_cards
          Registry.cards(on: :dashboard).each { |card| check_link(card, "card", card.location) }
          Registry.cards(on: :tenant).each { |card| check_link(card, "card", card.location) }
          Registry.pages.flat_map(&:cards).each { |card| check_link(card, "card", card.location) }
        end

        def check_link(card, label, location)
          link = card.link
          return unless link.is_a?(Hash) && link.key?(:table)

          table = link[:table]
          subject = "#{label} :#{card.key} link"
          location = card.location || location
          return add(:name, "#{subject} table :#{table}", "table not found", location, suggest(table, tables)) unless table?(table)

          (link[:filter] || {}).each_key do |column|
            check_column(subject, :filter, table, column, location)
            check_index(subject, :filter, table, column, location)
          end
        end

        def check_menu
          Registry.menu_items.select(&:table).each do |item|
            next if table?(item.table)

            add(:name, "menu #{item.label.inspect} table :#{item.table}", "table not found", item.location, suggest(item.table, tables))
          end
        end

        def check_partials
          lookup = ActionController::Base.new.lookup_context
          partials = []
          cards = Registry.cards(on: :dashboard) + Registry.cards(on: :tenant) + Registry.pages.flat_map(&:cards) +
                  Resource.registry.flat_map { |resource| resource.cards + resource.record_cards }
          cards.select(&:partial).each { |card| partials << ["card :#{card.key}", card.partial, card.location] }
          sections = Registry.sections(on: :dashboard) + Registry.sections(on: :tenant) + Registry.pages.flat_map(&:sections)
          sections.each { |section| partials << ["section :#{section.key}", section.partial, section.location] }
          Registry.menu_items.select { |item| item.icon.is_a?(String) }.each { |item| partials << ["menu #{item.label.inspect} icon", item.icon, item.location] }
          partials.each do |subject, partial, location|
            add(:partial, "#{subject} partial #{partial.inspect}", "partial not found", location) unless lookup.exists?(partial, [], true)
          end
        end

        def source_of(name)
          file, line = Object.const_source_location(name)
          file && "#{file}:#{line}"
        end
      end
    end
  end
end
