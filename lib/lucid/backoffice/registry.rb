module Lucid
  module Backoffice
    # What the app and plugins add to the panel: menu items, dashboard cards, tenant sections, permissions.
    module Registry
      MenuItem = Data.define(:label, :table, :page, :path, :icon, :group, :context, :permission, :location)
      Section = Data.define(:key, :partial, :permission, :on, :location)
      Period = Data.define(:key, :range) do
        def self.for(key)
          days = key.to_s == "month" ? 30 : 7
          new(key: days == 30 ? "month" : "week", range: (Time.current - days.days)..Time.current)
        end

        # @return [Period] the same length, ending where this one starts
        def previous
          length = range.end - range.begin
          Period.new(key: key, range: (range.begin - length)..range.begin)
        end
      end

      # Collects the declarations of one +register+ block.
      class Collector
        attr_reader :menu_items, :cards, :sections, :permissions, :pages

        def initialize
          @menu_items = []
          @cards = []
          @sections = []
          @permissions = []
          @pages = []
        end

        def menu(label:, table: nil, page: nil, path: nil, icon: nil, group: nil, context: nil, permission: nil)
          name = "menu #{label.inspect}"
          targets = { table: table, page: page, path: path }.compact
          raise Error::ConfigurationConflict, "#{name} takes exactly one of table:, page: or path:" unless targets.size == 1
          raise Error::ConfigurationConflict, "#{name} context #{context.inspect} must be one of #{Page::CONTEXTS.inspect}" if context && !Page::CONTEXTS.include?(context)

          if icon.is_a?(Symbol) && !Icons::NAMES.include?(icon)
            raise Error::ConfigurationConflict, "#{name} icon #{icon.inspect} is not one of #{Icons::NAMES.inspect}"
          end

          site = caller_locations(1, 1).first
          @menu_items << MenuItem.new(label: label, table: table&.to_s, page: page&.to_sym, path: path, icon: icon, group: group, context: context,
                                      permission: permission, location: "#{site.path}:#{site.lineno}")
        end

        def card(key, label:, on: :dashboard, **options)
          raise Error::ConfigurationConflict, "card #{key.inspect} on: #{on.inspect} must be one of #{Card::PLACES.inspect}" unless Card::PLACES.include?(on)

          @cards << Lucid::Backoffice::Card.build(key, label: label, on: on, **options)
        end

        SECTION_PERMISSIONS = { dashboard: :view_dashboard, tenant: :view_tenant }.freeze

        def section(name, partial:, on: :dashboard, permission: nil)
          raise Error::ConfigurationConflict, "section #{name.inspect} on: #{on.inspect} must be one of #{SECTION_PERMISSIONS.keys.inspect}" unless SECTION_PERMISSIONS.key?(on)

          site = caller_locations(1, 1).first
          @sections << Section.new(key: name.to_sym, partial: partial, permission: permission || SECTION_PERMISSIONS.fetch(on), on: on,
                                   location: "#{site.path}:#{site.lineno}")
        end

        def tenant_section(name, partial:, permission: :view_tenant)
          section(name, partial: partial, on: :tenant, permission: permission)
        end

        def page(key, label:, **options, &block)
          @pages << Lucid::Backoffice::Page.build(key, label: label, **options, &block)
        end

        def permission(name)
          @permissions << name.to_sym
        end
      end

      module_function

      def register(name, &block)
        collector = Collector.new
        block.call(collector)
        entries[name.to_sym] = collector
      end

      def entries
        @entries ||= {}
      end

      def menu_items = entries.values.flat_map(&:menu_items)
      def cards(on: :dashboard) = entries.values.flat_map(&:cards).select { |card| card.on == on }
      def sections(on: :tenant) = entries.values.flat_map(&:sections).select { |section| section.on == on }
      def permissions = entries.values.flat_map(&:permissions)
      def pages = entries.values.flat_map(&:pages)
      def page(key) = pages.find { |found| found.key == key.to_sym }

      def reset!
        @entries = {}
      end

      # @raise [Error::ConfigurationConflict] when the declarations contradict each other
      def validate!
        Card::PLACES.each do |place|
          duplicate = cards(on: place).group_by(&:key).find { |_key, found| found.size > 1 }
          raise Error::ConfigurationConflict, "card #{duplicate.first.inspect} is declared twice on #{place.inspect}" if duplicate
        end
        menu_items.select(&:page).each do |item|
          raise Error::ConfigurationConflict, "menu #{item.label.inspect} points to page #{item.page.inspect}, which is not declared" unless page(item.page)
        end
        duplicate = pages.group_by(&:key).find { |_key, found| found.size > 1 }
        raise Error::ConfigurationConflict, "page #{duplicate.first.inspect} is declared twice" if duplicate
        known = Lucid::Backoffice.configuration.categories
        resource_cards = Resource.registry.flat_map { |resource| resource.cards + resource.record_cards }
        (entries.values.flat_map(&:cards) + pages.flat_map(&:cards) + resource_cards).each do |card|
          next if card.category.nil? || known.include?(card.category)

          raise Error::ConfigurationConflict, "card #{card.key.inspect} category #{card.category.inspect} is not in config.categories"
        end
        self
      end
    end
  end
end
