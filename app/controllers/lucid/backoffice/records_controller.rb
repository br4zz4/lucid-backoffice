module Lucid
  module Backoffice
    class RecordsController < ApplicationController
      before_action :load_scope

      def tables
        authorize!(:browse, { tenant: current_tenant })
        @tables = Catalog.tables(@schema)
      end

      def index
        authorize!(:browse, { tenant: current_tenant, table: params[:table], model: model })
        columns = Records.visible(@schema, params[:table], resource)
        @query, url_ignored = build_query(columns)
        PanelActivity.browse(table: params[:table], tenant: current_tenant, criteria: criteria_names(@query, columns))
        @page = Records.list(schema: @schema, table: params[:table], query: @query, page: params[:page], revealed: revealed, readable: readable, resource: resource,
                              include_archived: archived_shown?)
        @archived_shown = archived_shown?
        @ignored = (@page.ignored_filters + url_ignored).uniq
        @revealed = visible_categories
        @shown = revealed
        @query_path = query_path
        @label_column = label_column(@page.columns)
        @period = Registry::Period.for(params[:period])
        @ctx = Card::Context.new(period: @period, tenant: current_tenant, table: params[:table], record: nil)
        @cards = lb_card_results(resource&.cards || [], @ctx, { tenant: current_tenant, table: params[:table] })
      end

      def query
        authorize!(:browse, { tenant: current_tenant, table: params[:table], model: model })
        Records.visible(@schema, params[:table], resource)
        token = SecureRandom.urlsafe_base64(12)
        criteria = params.fetch(:criteria, {}).permit(:search, :sort, :dir, filters: {}).to_h
        sort, direction = params[:sort_toggle].to_s.split(":", 2)
        criteria.merge!("sort" => sort, "dir" => direction) if sort.present?
        criteria["filters"] = criteria.fetch("filters", {}).merge(params[:filter_column].to_s => params[:filter_value].to_s) if params[:filter_column].present?
        store_query(token, criteria)
        redirect_to index_path(q: token)
      end

      def show
        authorize!(:browse, { tenant: current_tenant, table: params[:table], model: model })
        PanelActivity.view(table: params[:table], id: params[:id].to_i, tenant: current_tenant)
        @cells = Records.find(schema: @schema, table: params[:table], id: params[:id], revealed: revealed, readable: readable, resource: resource)
        @related = Records.related(schema: @schema, table: params[:table], id: params[:id])
                          .select { |item| allowed?(:browse, { tenant: current_tenant, table: item.table }) }
        @record = model && model < ActiveRecord::Base ? tenancy.with(current_tenant) { model.find_by(id: params[:id]) } : nil
        @refresh_seconds = resource&.refresh_seconds(@record ? @record.attributes : @cells.to_h { |cell| [cell.column.name, cell.value] })
        @ctx = Card::Context.new(period: Registry::Period.for(nil), tenant: current_tenant, table: params[:table], record: @record)
        @cards = @record ? lb_card_results(resource&.record_cards || [], @ctx, { tenant: current_tenant, table: params[:table] }) : []
      end

      private

      MAX_STORED_QUERIES = 20
      MAX_STORED_BYTES = 1500
      MAX_TEXT_LENGTH = 100
      MAX_FILTERS = 4

      def store_query(token, criteria)
        store = (session[:lb_queries] || {}).dup
        filters = criteria.fetch("filters", {}).reject { |_name, value| value.to_s.strip.empty? }.first(MAX_FILTERS)
                          .to_h { |name, value| [name.to_s[0, MAX_TEXT_LENGTH], value.to_s[0, MAX_TEXT_LENGTH]] }
        store[token] = { "table" => params[:table], "tenant" => Current.tenant_identifier.to_s, "filters" => filters,
                         "search" => criteria["search"].to_s[0, MAX_TEXT_LENGTH], "sort" => criteria["sort"].to_s[0, MAX_TEXT_LENGTH],
                         "dir" => criteria["dir"].to_s[0, 4] }
        store.delete(store.keys.first) while store.size > 1 && (store.size > MAX_STORED_QUERIES || store.to_json.bytesize > MAX_STORED_BYTES)
        session[:lb_queries] = store
      end

      def stored_query
        entry = session.dig(:lb_queries, params[:q].to_s)
        return nil unless entry && entry["table"] == params[:table] && entry["tenant"] == Current.tenant_identifier.to_s

        Records::Query.new(filters: entry["filters"], search: entry["search"], sort: entry["sort"], dir: entry["dir"])
      end

      def build_query(columns)
        stored = stored_query
        url = Records::Query.new(filters: params.fetch(:filter, {}).to_unsafe_h, sort: params[:sort], dir: params[:dir])
        safe, ignored = url_criteria(url, columns)
        query = Records::Query.new(filters: (stored&.filters || {}).merge(safe[:filters]), search: stored&.search,
                                   sort: safe[:sort] || stored&.sort, dir: safe[:sort] ? url.dir : stored&.dir)
        [query, ignored]
      end

      def url_criteria(url, columns)
        public_names = columns.select { |column| column.category == Classification::PUBLIC }.map(&:name)
        filters = url.filters.slice(*public_names)
        ignored = url.filters.keys - filters.keys
        sort = url.sort if public_names.include?(url.sort)
        ignored << url.sort if url.sort && sort.nil?
        [{ filters: filters, sort: sort }, ignored]
      end

      def criteria_names(query, columns)
        searched = query.search ? query.searchable_columns(columns, visible_categories, declared: resource&.searchable.presence).map(&:name) : []
        applied = query.filters.keys.select { |name| query.applicable_filter?(name, columns, visible_categories) }
        applied + (query.sortable?(columns, visible_categories) ? [query.sort] : []) + searched
      end

      helper_method :sort_header

      def sort_header(column)
        return column.name unless Records::Query.usable?(column, @revealed)

        direction = @query.sort == column.name && @query.dir == "asc" ? "desc" : "asc"
        mark = @query.sort == column.name ? (@query.dir == "asc" ? " ▲" : " ▼") : ""
        return view_context.link_to("#{column.name}#{mark}", index_path(q: params[:q], sort: column.name, dir: direction)) if column.category == Classification::PUBLIC

        view_context.button_tag("#{column.name}#{mark}", type: "submit", form: "lb-sort-form", name: "sort_toggle", value: "#{column.name}:#{direction}", class: "lb-sort")
      end

      def archived_shown?
        params[:archived].to_s == "1"
      end

      def label_column(columns)
        declared = resource&.label_from
        return declared if declared && columns.any? { |column| column.name == declared }

        after_id = columns.drop_while { |column| column.name != "id" }.drop(1)
        (after_id.empty? ? columns : after_id).find { |column| column.name != "id" && %i[string text].include?(column.type) }&.name
      end

      def index_path(**options)
        options = { archived: 1 }.merge(options) if archived_shown?
        current_tenant ? tenant_table_path(tenant_id: tenancy.identifier(current_tenant), table: params[:table], **options) : table_path(table: params[:table], **options)
      end

      def query_path
        extra = archived_shown? ? { archived: 1 } : {}
        current_tenant ? tenant_table_query_path(tenant_id: tenancy.identifier(current_tenant), table: params[:table], **extra) : table_query_path(table: params[:table], **extra)
      end

      def load_scope
        Current.tenant_identifier = current_tenant && tenancy.identifier(current_tenant)
        @schema = tenancy.schema_for(current_tenant)
      end

      def resource
        Resource.for(params[:table])
      end

      def model
        params[:table].to_s.classify.safe_constantize if Catalog.table?(@schema, params[:table])
      end

      def revealed
        Reveal.categories_for(operator: current_operator, tenant: current_tenant)
      end

      def readable
        Visibility.readable(operator: current_operator, tenant: current_tenant)
      end

      def visible_categories
        revealed | readable
      end
    end
  end
end
