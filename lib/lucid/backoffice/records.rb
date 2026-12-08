module Lucid
  module Backoffice
    # Read-only access to the rows of a catalog table. Identifiers always come from the catalog, never
    # from a parameter, and values leave already masked.
    module Records
      Page = Data.define(:columns, :rows, :page, :pages, :total, :ignored_filters, :archived_flags, :archived_count) do
        def initialize(columns:, rows:, page:, pages:, total:, ignored_filters:, archived_flags: [], archived_count: 0) = super

        def archived_at?(index)
          archived_flags[index] == true
        end
      end
      ARCHIVED_FLAG = "__lb_archived".freeze
      SignalState = Data.define(:key, :tone, :pulse, :label)
      BadgeState = Data.define(:key, :tone, :label)
      Cell = Data.define(:column, :value, :masked, :link, :revealed, :signal, :badge) do
        def initialize(column:, value:, masked:, link: nil, revealed: false, signal: nil, badge: nil) = super
      end
      Related = Data.define(:table, :column, :count)

      class NotFound < Error; end

      module_function

      # @param filters [Hash] equality filters, applied only to usable columns; the rest is ignored
      # @param query [Query, nil] filters, search and sort together; +filters+ are merged into it
      # @param revealed [#include?] categories the operator revealed (only they mark a cell revealed)
      # @param readable [#include?] categories the operator may read without a Reveal
      # @raise [NotFound] +table+ is not in the catalog of +schema+
      def list(schema:, table:, filters: {}, query: nil, page: 1, revealed: [], readable: [], resource: nil, include_archived: false)
        columns = visible(schema, table, resource)
        archived = archived_column(schema, table, resource)
        usable = revealed.to_a | readable.to_a
        query = Query.new(filters: filters.to_h.merge(query&.filters.to_h), search: query&.search, sort: query&.sort, dir: query&.dir)
        ignored = query.ignored(columns, usable)
        ignored << "search" if query.search && query.searchable_columns(columns, usable, declared: resource&.searchable.presence).empty?
        references = Catalog.references(schema, table)
        conditions = conditions_for(query, columns, usable, resource)
        archived_count = archived ? archived_total(schema, table, archived, conditions) : 0
        conditions += [null_condition(archived)] if archived && !include_archived
        per = Lucid::Backoffice.configuration.page_size
        total = connection.select_value("SELECT COUNT(*) FROM #{qualified(schema, table)}#{where(conditions)}").to_i
        page = [page.to_i, 1].max
        flag = archived ? ", (#{connection.quote_column_name(archived)} IS NOT NULL) AS #{connection.quote_column_name(ARCHIVED_FLAG)}" : ""
        rows = connection.select_all(
          "SELECT #{select_list(columns)}#{flag} FROM #{qualified(schema, table)}#{where(conditions)}#{order(columns, query, usable)} " \
          "LIMIT #{per} OFFSET #{(page - 1) * per}"
        ).to_a
        flags = rows.map { |row| archived ? row.delete(ARCHIVED_FLAG) == true : false }
        lookups = reference_lookups(schema, rows, resource)
        Page.new(columns: columns, rows: rows.map { |row| cells(row, columns, revealed, references, table: table, resource: resource, readable: readable, lookups: lookups) }, page: page,
                 pages: [(total / per.to_f).ceil, 1].max, total: total, ignored_filters: ignored, archived_flags: flags, archived_count: archived_count)
      end

      def archived_column(schema, table, resource)
        column = resource&.archived_column
        return nil unless column
        return column if Catalog.columns(schema, table).any? { |candidate| candidate.name == column }

        raise Error::ConfigurationConflict, "#{resource.name || resource}: archived #{column.to_sym.inspect} is not a column of #{table}"
      end

      def archived_total(schema, table, column, conditions)
        connection.select_value("SELECT COUNT(*) FROM #{qualified(schema, table)}#{where(conditions + [not_null_condition(column)])}").to_i
      end

      def null_condition(column)
        "#{connection.quote_column_name(column)} IS NULL"
      end

      def not_null_condition(column)
        "#{connection.quote_column_name(column)} IS NOT NULL"
      end

      # @raise [NotFound] the table or the record does not exist
      def find(schema:, table:, id:, revealed: [], readable: [], resource: nil)
        columns = visible(schema, table, resource)
        raise NotFound, "no such record" unless columns.any? { |column| column.name == "id" } && Integer(id, exception: false)

        row = connection.select_all("SELECT #{select_list(columns)} FROM #{qualified(schema, table)} WHERE id = #{Integer(id)} LIMIT 1").first
        raise NotFound, "no such record" unless row

        cells(row, columns, revealed, Catalog.references(schema, table), table: table, resource: resource, readable: readable,
                                                                         lookups: reference_lookups(schema, [row], resource))
      end

      ReferenceLookup = Data.define(:table, :shared, :column, :values)

      # Looks up, in one query per reference column, the shown column of every record the rows point to.
      def reference_lookups(schema, rows, resource)
        return {} unless resource

        resource.references.filter_map do |name, declaration|
          ids = rows.filter_map { |row| Integer(row[name].to_s, exception: false) }.uniq
          lookup = reference_lookup(schema, declaration, ids)
          [name, lookup] if lookup
        end.to_h
      end

      def reference_lookup(schema, declaration, ids)
        return nil if ids.empty?

        target_schema = declaration[:shared] ? Tenancy.adapter.shared_schema : schema
        return nil unless Catalog.table?(target_schema, declaration[:table])

        column = Catalog.columns(target_schema, declaration[:table]).find { |candidate| candidate.name == declaration[:show] }
        return nil unless column

        values = connection.select_rows(
          "SELECT id, #{connection.quote_column_name(column.name)} FROM #{qualified(target_schema, declaration[:table])} WHERE id IN (#{ids.join(', ')})"
        ).to_h { |id, value| [id.to_i, value] }
        ReferenceLookup.new(table: declaration[:table], shared: declaration[:shared], column: column, values: values)
      end

      # @return [Array<Related>] tables that point at the record, with how many rows do
      def related(schema:, table:, id:)
        id = Integer(id, exception: false)
        return [] unless id

        Catalog.referenced_by(schema, table).filter_map do |reference|
          count = connection.select_value(
            "SELECT COUNT(*) FROM #{qualified(schema, reference[:table])} WHERE #{connection.quote_column_name(reference[:column])} = #{id}"
          ).to_i
          Related.new(table: reference[:table], column: reference[:column], count: count) if count.positive?
        end
      end

      def visible(schema, table, resource)
        raise NotFound, "no such table" unless Catalog.table?(schema, table)

        columns = Catalog.columns(schema, table)
        resource ? resource.visible_columns(columns) : columns
      end

      def conditions_for(query, columns, revealed, resource)
        conditions = query.filters.filter_map do |name, value|
          column = columns.find { |candidate| candidate.name == name }
          next unless column && query.applicable_filter?(name, columns, revealed)

          equality(column, value)
        end
        conditions << search_condition(query, columns, revealed, resource)
        conditions.compact
      end

      def equality(column, value)
        quoted = connection.quote_column_name(column.name)
        return "#{quoted} = #{Integer(value.to_s)}" if column.type == :integer

        "CAST(#{quoted} AS text) = #{connection.quote(value.to_s)}"
      end

      def search_condition(query, columns, revealed, resource)
        return nil unless query.search

        searchable = query.searchable_columns(columns, revealed, declared: resource&.searchable.presence)
        return "FALSE" if searchable.empty?

        pattern = connection.quote("%#{ActiveRecord::Base.sanitize_sql_like(query.search)}%")
        "(" + searchable.map { |column| "CAST(#{connection.quote_column_name(column.name)} AS text) ILIKE #{pattern}" }.join(" OR ") + ")"
      end

      def enum_labels(table)
        model = ActiveRecord::Base.descendants.find { |klass| !klass.abstract_class? && klass.table_name == table.to_s }
        return {} unless model

        model.defined_enums.transform_values { |mapping| mapping.invert.transform_keys(&:to_s) }
      end

      def cells(row, columns, revealed, references = {}, table: nil, resource: nil, readable: [], lookups: {})
        enums = table ? enum_labels(table) : {}
        columns.map do |column|
          open = (revealed.to_a | readable.to_a).include?(column.category)
          value = Mask.call(value: row[column.name], category: column.category, column_type: column.type, revealed: open)
          masked = !open && column.category != Classification::PUBLIC
          label = enums.dig(column.name, row[column.name].to_s)
          value = ":#{label}" if label && !masked
          target = references[column.name]
          link = { table: target, id: row[column.name] } if target && !masked && !row[column.name].nil?
          reference = reference_cell(lookups[column.name], row[column.name], open: !masked, usable: revealed.to_a | readable.to_a, revealed: revealed.to_a)
          value, link, masked, shown = reference.values_at(:value, :link, :masked, :revealed) if reference
          signal = signal_state(resource, table, column.name, row[column.name]) unless masked
          badge = badge_state(resource, table, column.name, row[column.name]) unless masked
          shown = revealed.include?(column.category) && column.category != Classification::PUBLIC if shown.nil?
          Cell.new(column: column, value: value, masked: masked, link: link, revealed: shown, signal: signal, badge: badge)
        end
      end

      def reference_cell(lookup, raw, open:, usable:, revealed:)
        id = Integer(raw.to_s, exception: false)
        return nil unless lookup && open && id && lookup.values.key?(id)

        target = lookup.column
        visible = usable.include?(target.category)
        value = Mask.call(value: lookup.values[id], category: target.category, column_type: target.type, revealed: visible)
        { value: value, link: { table: lookup.table, id: id, shared: lookup.shared }, masked: !visible && target.category != Classification::PUBLIC,
          revealed: revealed.include?(target.category) && target.category != Classification::PUBLIC }
      end

      def signal_state(resource, table, name, raw)
        declaration = resource&.signal(name)
        return nil if declaration.nil? || raw.nil?

        key = declaration[:values].find { |stored, _key| stored.to_s == raw.to_s }&.last
        return nil unless key

        label = declaration[:label] ? declaration[:label].call(key).to_s : I18n.t("lucid_backoffice.values.#{table}.#{name}.#{key}", default: ":#{key}")
        SignalState.new(key: key, tone: declaration[:tones].fetch(key.to_sym), pulse: declaration[:pulse].include?(key), label: label)
      end

      def badge_state(resource, table, name, raw)
        declaration = resource&.badge(name)
        return nil if declaration.nil? || raw.nil?

        key = declaration[:values].empty? ? raw.to_s : declaration[:values].find { |stored, _key| stored.to_s == raw.to_s }&.last
        return nil unless key

        label = declaration[:label] ? declaration[:label].call(key).to_s : I18n.t("lucid_backoffice.values.#{table}.#{name}.#{key}", default: declaration[:values].empty? ? key : ":#{key}")
        BadgeState.new(key: key, tone: declaration[:tones][key.to_sym] || Theme.tone_for(key), label: label)
      end

      def qualified(schema, table)
        "#{connection.quote_table_name(schema)}.#{connection.quote_table_name(table)}"
      end

      def select_list(columns)
        columns.map { |column| connection.quote_column_name(column.name) }.join(", ")
      end

      def where(conditions)
        conditions.empty? ? "" : " WHERE #{conditions.join(' AND ')}"
      end

      def order(columns, query, revealed)
        terms = []
        terms << "#{connection.quote_column_name(query.sort)} #{query.dir.upcase}" if query.sortable?(columns, revealed)
        terms << "#{connection.quote_column_name('id')} ASC" if columns.any? { |column| column.name == "id" } && query.sort != "id"
        terms.empty? ? "" : " ORDER BY #{terms.join(', ')}"
      end

      def connection
        ActiveRecord::Base.lease_connection
      end
    end
  end
end
