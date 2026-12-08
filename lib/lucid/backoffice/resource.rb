module Lucid
  module Backoffice
    # Optional fine tuning of one table. Without a declaration a table already works, fully masked;
    # a Resource only adjusts what is shown.
    #
    #   class Purchases < Lucid::Backoffice::Resource
    #     table :purchases
    #     group :billing
    #     columns :id, :email, :status
    #     column :status, :badge
    #     search :id
    #     label(from: :email) { |row| row["email"] }
    #   end
    class Resource
      Association = Data.define(:name, :table, :foreign_key)

      class << self
        def inherited(subclass)
          super
          Resource.registry << subclass
        end

        def registry
          @registry ||= []
        end

        def for(table)
          registry.find { |resource| resource.table == table.to_s }
        end

        def reset!
          registry.clear
        end

        def table(name = nil)
          name ? @table = name.to_s : @table
        end

        # The sidebar group of the table. +color+ is the tone of the group's marker (see {Theme::TONES}); without it
        # the tone is derived from the group name.
        def group(name = nil, color: nil)
          return @group unless name

          @group = name.to_sym
          declare_group_color!(@group, color.to_sym) if color
          @group
        end

        def group_color(group = nil)
          return @group_color if group.nil?

          Resource.registry.find { |resource| resource.group == group.to_sym && resource.group_color }&.group_color
        end

        def columns(*names)
          names.any? ? @columns = names.map(&:to_s) : @columns
        end

        def detail(*names)
          names.any? ? @detail = names.map(&:to_s) : @detail
        end

        def hide(*names)
          @hidden = (hidden + names.map(&:to_s)).uniq
        end

        def hidden
          @hidden ||= []
        end

        def column(name, type = nil, render: nil, from: nil, **options)
          return signal_column(name, **options) if type == :signal
          return badge_column(name, **options) if type == :badge
          return reference_column(name, **options) if type == :reference

          raise ArgumentError, "unknown keywords: #{options.keys.map(&:inspect).join(", ")}" if options.any?

          display[name.to_s] = { type: type, render: render, from: from&.to_s }
        end

        SIGNAL_TONES = Theme::TONES

        # A status shown as a colored dot and a label. +tones+ maps each value key to :ok, :warn, :danger or :neutral;
        # +pulse+ lists the keys that blink (work in progress). The keys come from the model's enum (Rails or enumerize)
        # unless +values+ maps the stored value to a key. +label+ is a callable (+key+) overriding the I18n lookup
        # lucid_backoffice.values.<table>.<column>.<key>, which falls back to ":key".
        def signal_column(name, tones:, pulse: [], values: nil, label: nil)
          mapping = (values || derive_signal_values(name)).transform_values(&:to_s)
          raise Error::ConfigurationConflict, "#{self.name || self}: signal #{name.inspect} needs an enum or values:" if mapping.empty?

          tones = tones.to_h { |key, tone| [key.to_sym, tone.to_sym] }
          pulse = Array(pulse).map(&:to_s)
          verify_signal!(name, mapping.values, tones.transform_keys(&:to_s), pulse)
          display[name.to_s] = { type: :signal, render: nil, from: nil, values: mapping, tones: tones, pulse: pulse, label: label }
        end

        # A value shown as a colored badge. +tones+ maps a value key to a tone (see {Theme::TONES}); a value without
        # a tone gets a palette tone derived from the value. The keys come from the model's enum unless +values+
        # maps the stored value to a key; without either, the stored value is the key.
        def badge_column(name, tones: {}, values: nil, label: nil)
          mapping = (values || derive_signal_values(name)).transform_values(&:to_s)
          tones = tones.to_h { |key, tone| [key.to_sym, tone.to_sym] }
          where = "#{self.name || self}: badge #{name.inspect}"
          invalid = tones.values - SIGNAL_TONES
          raise Error::ConfigurationConflict, "#{where} tone #{invalid.first.inspect} must be one of #{SIGNAL_TONES.inspect}" if invalid.any?

          unknown = tones.keys.map(&:to_s) - mapping.values
          raise Error::ConfigurationConflict, "#{where} cites #{unknown.first.inspect}, which is not a value" if mapping.any? && unknown.any?

          display[name.to_s] = { type: :badge, render: nil, from: nil, values: mapping, tones: tones, label: label }
        end

        # A foreign key shown as a column of the record it points to, linking to that record. +table+ is the target
        # table and +show+ its column; +shared: true+ looks the target up in the shared schema (the record of a tenant
        # pointing at a shared table). The shown value is masked by the category of +show+ in the target table.
        def reference_column(name, table:, show:, shared: false)
          display[name.to_s] = { type: :reference, render: nil, from: nil, table: table.to_s, show: show.to_s, shared: shared ? true : false }
        end

        def reference(name)
          declaration = display[name.to_s]
          declaration if declaration && declaration[:type] == :reference
        end

        def references
          display.select { |_name, declaration| declaration[:type] == :reference }
        end

        def badge(name)
          declaration = display[name.to_s]
          declaration if declaration && declaration[:type] == :badge
        end

        def signal_values(name)
          display.dig(name.to_s, :values)
        end

        def signal(name)
          declaration = display[name.to_s]
          declaration if declaration && declaration[:type] == :signal
        end

        def display
          @display ||= {}
        end

        # Columns the text search covers. A hidden column can never be searched; a masked one is searched
        # only while the operator has revealed its category.
        def search(*names)
          names.each do |name|
            next unless hidden.include?(name.to_s) || name.to_s.match?(Lucid::Backoffice.configuration.secret_columns) ||
                        Classification.category_for(table, name) == "secret"

            raise Error::ConfigurationConflict, "#{self.name}: search #{name.inspect} is a hidden column and cannot be searched"
          end
          @search = names.map(&:to_s)
        end

        def searchable
          @search || []
        end

        MIN_REFRESH_SECONDS = 5

        # Reloads the record page every +every+ seconds (an Integer or a Duration, at least 5) while the lambda
        # +while:+ answers true for the row (the raw columns of the record, string keys); without +while:+ it never stops.
        def refresh(every:, while: nil)
          seconds = every.to_i
          raise Error::ConfigurationConflict, "#{name || self}: refresh every: must be at least #{MIN_REFRESH_SECONDS} seconds" if seconds < MIN_REFRESH_SECONDS

          @refresh = { every: seconds, while: binding.local_variable_get(:while) }
        end

        def refresh_config
          @refresh
        end

        # @return [Integer, nil] the seconds until the next reload of the record page, nil when it should not reload
        def refresh_seconds(row)
          return nil unless @refresh

          condition = @refresh[:while]
          return @refresh[:every] if condition.nil? || condition.call(row)

          nil
        rescue StandardError => e
          Rails.error.report(e, handled: true)
          nil
        end

        # Marks the records the app keeps out of use: a record is archived while +column+ is not null. Lists and
        # tenant pickers hide them until the operator asks to see them; only +IS NULL+ is ever asked of the column,
        # so its value is never shown. +label+ names them in the toggle and in the badge of each row.
        #
        #   archived :deactivated_at, label: "Deactivated"
        def archived(column = nil, label: nil)
          return @archived if column.nil?

          raise Error::ConfigurationConflict, "#{name || self}: archived needs a label" if label.to_s.strip.empty?

          @archived = { column: column.to_s, label: label.to_s }
        end

        # @return [String, nil] the column that marks a record as archived
        def archived_column
          @archived&.fetch(:column)
        end

        # @return [String, nil] how the archived records are called
        def archived_label
          @archived&.fetch(:label)
        end

        def archived?
          !@archived.nil?
        end

        def filter(name)
          (@filters ||= []) << name.to_sym
        end

        def filters
          @filters || []
        end

        # Adds an "Edit" action over these columns and nothing else. +with:+ routes the write through a
        # Command, so its guards, validations and events apply.
        def editable(*names, with: nil, &block)
          resource_table = table
          fields = names.map(&:to_sym)
          reject_hidden!(:editable, fields)
          types = editable_types(resource_table, fields)
          @editable_columns = fields.map(&:to_s)
          @editable_through_command = !with.nil?
          klass = action_class("edit_#{resource_table}", "Edit")
          klass.on(resource_table)
          klass.label(-> { I18n.t("lucid_backoffice.edit") })
          klass.permission(:update_record)
          fields.each { |field| klass.field(field, types.fetch(field, :string), required: false) }
          if with
            klass.perform(with: with)
          else
            klass.perform { record.update!(self.class.fields.keys.to_h { |field| [field, public_send(field)] }) }
          end
          klass.class_eval(&block) if block
          @editable = klass
        end

        def editable_columns
          @editable_columns || []
        end

        def creatable_columns
          @creatable_columns || []
        end

        # The fields of an +editable+ or +creatable+ declared with +with:+ are attributes of the Command, which
        # need not be columns of the table, so they are not checked against it.
        def editable_through_command?
          @editable_through_command == true
        end

        def creatable_through_command?
          @creatable_through_command == true
        end

        def editable_action
          @editable
        end

        # Adds a "New record" action over these columns, on the table as a whole. By default it runs
        # +Model.create!+; +with:+ routes it through a Command. Hidden columns cannot be fields.
        def creatable(*names, with: nil, &block)
          resource_table = table
          fields = names.map(&:to_sym)
          model = record_model!(:creatable)
          reject_hidden!(:creatable, fields)
          types = editable_types(resource_table, fields)
          @creatable_columns = fields.map(&:to_s)
          @creatable_through_command = !with.nil?
          klass = action_class("create_#{resource_table}", "Create")
          klass.on(resource_table, collection: true)
          klass.label(-> { I18n.t("lucid_backoffice.new_record") })
          klass.permission(:create_record)
          klass.landing(:record)
          fields.each { |field| klass.field(field, types.fetch(field, :string), required: false) }
          klass.preview { |p| p.list(I18n.t("lucid_backoffice.new_record"), self.class.fields.keys.map { |field| "#{field}: #{public_send(field)}" }) }
          if with
            klass.perform(with: with)
          else
            klass.perform do
              values = self.class.fields.keys.to_h { |field| [field, public_send(field)] }
              model.create!(values)
            rescue ActiveRecord::RecordInvalid => e
              Action::Failure.new(type: :invalid, errors: [e.record.errors.full_messages.to_sentence])
            end
          end
          klass.class_eval(&block) if block
          @creatable = klass
        end

        def creatable_action
          @creatable
        end

        # Adds a "Delete record" action (danger high, typing the record id). +with:+ routes it through a Command.
        def destroyable(with: nil, &block)
          resource_table = table
          record_model!(:destroyable)
          klass = action_class("destroy_#{resource_table}", "Destroy")
          klass.on(resource_table)
          klass.label(-> { I18n.t("lucid_backoffice.destroy_record") })
          klass.danger(:high)
          klass.permission(:destroy_record)
          klass.landing(:list)
          if with
            klass.perform(with: with)
          else
            klass.perform do
              record.destroy ? record : Action::Failure.new(type: :not_destroyed, errors: [record.errors.full_messages.to_sentence])
            end
          end
          klass.class_eval(&block) if block
          @destroyable = klass
        end

        def destroyable_action
          @destroyable
        end

        # Adds a "View as this user" action: starts an Impersonation of the record and sends the operator to the
        # app, at +landing:+ (a path) or, by default, at the App link of the record. Needs +config.impersonation+
        # (find_user and sign_in) and the permission +:impersonate+; +danger: :high+ asks to type the id.
        def impersonatable(landing: nil, danger: nil, &block)
          resource_table = table
          settings = Lucid::Backoffice.configuration.impersonation
          unless settings.find_user.respond_to?(:call) && settings.sign_in.respond_to?(:call)
            raise Error::ConfigurationConflict, "#{name || self}: impersonatable needs config.impersonation.find_user and sign_in"
          end

          if landing && !landing.to_s.match?(AppLink::RELATIVE)
            raise Error::ConfigurationConflict, "#{name || self}: impersonatable landing #{landing.inspect} must be a path starting with / (not //)"
          end

          record_model!(:impersonatable)
          klass = action_class("impersonate_#{resource_table}", "Impersonate")
          klass.on(resource_table)
          klass.label(-> { I18n.t("lucid_backoffice.impersonate") })
          klass.permission(:impersonate)
          klass.reason_kind(:impersonation)
          klass.featured
          klass.icon(:log_in)
          klass.danger(danger) if danger
          klass.preview do |p|
            minutes = Lucid::Backoffice.configuration.impersonation.duration.to_i / 60
            label = tenant ? Tenancy.adapter.label(tenant) : I18n.t("lucid_backoffice.shared")
            p.list(I18n.t("lucid_backoffice.impersonate"), [I18n.t("lucid_backoffice.impersonate_preview", id: record.id, tenant: label, minutes: minutes)])
          end
          klass.perform do
            Impersonation.start(operator: Current.actor, tenant: tenant, user_id: record.id, reason: reason, landing: landing || app_link_path)
          end
          klass.redirect_to { |(_impersonation, url)| url }
          klass.class_eval(&block) if block
          @impersonatable = klass
        end

        def impersonatable_action
          @impersonatable
        end

        def action_class(key, prefix)
          resource_table = table
          klass = Class.new(Action)
          klass.define_singleton_method(:key) { key }
          klass.define_singleton_method(:name) { "Lucid::Backoffice::#{prefix}#{resource_table.to_s.camelize}" }
          klass
        end

        def declare_group_color!(group, color)
          raise Error::ConfigurationConflict, "#{self.name || self}: group color #{color.inspect} must be one of #{Theme::TONES.inspect}" unless Theme::TONES.include?(color)

          other = Resource.registry.find { |resource| !resource.equal?(self) && resource.group == group && resource.group_color && resource.group_color != color }
          raise Error::ConfigurationConflict, "group #{group.inspect} has two colors: #{other.group_color.inspect} and #{color.inspect}" if other

          @group_color = color
        end

        def derive_signal_values(name)
          model = table.to_s.classify.safe_constantize
          return {} unless model

          enum = model.respond_to?(:defined_enums) ? model.defined_enums[name.to_s] : nil
          return enum.to_h { |key, value| [value, key.to_s] } if enum

          attributes = model.respond_to?(:enumerized_attributes) ? model.enumerized_attributes : nil
          attribute = attributes && (attributes[name.to_s] || attributes[name.to_sym])
          attribute ? attribute.values.to_h { |value| [value.value, value.to_s] } : {}
        end

        def verify_signal!(name, keys, tones, pulse)
          label = "#{self.name || self}: signal #{name.inspect}"
          unknown = (tones.keys + pulse) - keys
          raise Error::ConfigurationConflict, "#{label} cites #{unknown.first.inspect}, which is not a value" if unknown.any?

          missing = keys - tones.keys
          raise Error::ConfigurationConflict, "#{label} has no tone for #{missing.first.inspect}" if missing.any?

          invalid = tones.values - SIGNAL_TONES
          raise Error::ConfigurationConflict, "#{label} tone #{invalid.first.inspect} must be one of #{SIGNAL_TONES.inspect}" if invalid.any?
        end

        def record_model!(kind)
          model = table.to_s.classify.safe_constantize
          return model if model && model < ActiveRecord::Base

          raise Error::ConfigurationConflict, "#{name || self}: #{kind} needs an ActiveRecord model for table #{table.inspect}"
        end

        def reject_hidden!(kind, fields)
          fields.each do |field|
            next unless hidden.include?(field.to_s) || field.to_s.match?(Lucid::Backoffice.configuration.secret_columns) ||
                        Classification.category_for(table, field) == "secret"

            raise Error::ConfigurationConflict, "#{name || self}: #{kind} #{field.inspect} is a hidden column"
          end
        end

        def editable_types(table, fields)
          columns = Catalog.columns(Tenancy.adapter.shared_schema, table).to_h { |column| [column.name.to_sym, column.type] }
          fields.to_h { |field| [field, { integer: :integer, boolean: :boolean, date: :date, text: :text }.fetch(columns[field], :string)] }
        rescue ActiveRecord::ActiveRecordError
          {}
        end

        # A card above the table's list.
        def card(key, label:, permission: nil, **options)
          (@cards ||= []) << Card.build(key, label: label, permission: permission, on: :table, **options)
        end

        # A card above one record's details; +ctx.record+ is the record.
        def record_card(key, label:, permission: nil, **options)
          record_model!(:record_card)
          (@record_cards ||= []) << Card.build(key, label: label, permission: permission, on: :record, **options)
        end

        def cards
          @cards || []
        end

        def record_cards
          @record_cards || []
        end

        # Where the record lives in the host app: a path (or http(s) URL) with +{column}+ placeholders read from the
        # row and escaped, joined to the base of the context. +tenant:+ names the column holding the identifier of the
        # tenant whose base to use. A block (+from:+ lists the columns it reads) receives the row and the tenant.
        # The link is offered only while every column it depends on is public or revealed.
        #
        #   app_link "/schools/{id}"
        #   app_link "/billing", tenant: :org_subdomain
        def app_link(template = nil, tenant: nil, from: nil, &block)
          return @app_link if template.nil? && block.nil? && tenant.nil? && from.nil?

          where = "#{name || self}: app_link"
          raise Error::ConfigurationConflict, "#{where} takes a template or a block, not both" if template && block
          raise Error::ConfigurationConflict, "#{where} needs a template or a block" unless template || block
          raise Error::ConfigurationConflict, "#{where} with a block needs from:" if block && from.nil?
          if template && !AppLink.valid_template?(template)
            raise Error::ConfigurationConflict, "#{where} #{template.inspect} must be a path starting with / (not //) or an http(s) URL"
          end

          declaration = AppLink::Declaration.new(template: template, tenant_column: tenant&.to_s, from: Array(from).map(&:to_s), block: block)
          reject_hidden!(:app_link, declaration.columns)
          @app_link = declaration
        end

        def app_link_declaration
          @app_link
        end

        # A button in the panel that leads to another screen of the panel: on the record, next to the actions, and at
        # the end of each row. +path+ starts with one +/+ and is relative to the panel root, with +{column}+
        # placeholders read from the row and escaped. It is offered only while every column it reads is public or
        # revealed and the operator has +permission+ (default +:browse+) in the context of the table.
        #
        #   link_button :enter, label: "Enter school", icon: :log_in, path: "/tenants/{subdomain}"
        def link_button(key, label:, path:, icon: nil, permission: :browse)
          where = "#{name || self}: link_button #{key.inspect}"
          raise Error::ConfigurationConflict, "#{where} path #{path.inspect} must start with one / (not //)" unless path.is_a?(String) && path.match?(AppLink::RELATIVE)

          button = LinkButton.new(key: key.to_sym, label: label, icon: icon, permission: permission,
                                  declaration: AppLink::Declaration.new(template: path, tenant_column: nil, from: [], block: nil))
          reject_hidden!(:link_button, button.declaration.columns)
          (@link_buttons ||= []).reject! { |existing| existing.key == button.key }
          @link_buttons << button
        end

        def link_buttons
          @link_buttons || []
        end

        def association(name, table:, foreign_key:)
          (@associations ||= []) << Association.new(name: name.to_sym, table: table.to_s, foreign_key: foreign_key.to_s)
        end

        def associations
          @associations || []
        end

        def label(from: nil, &block)
          return @label unless block

          @label = { block: block, from: from&.to_s }
        end

        # @return [String, nil] the column the +label+ reads from
        def label_from
          @label&.dig(:from)
        end

        # @return [String] the label of a row, masked by the category of the column it came from
        def label_for(row, revealed: [])
          return row["id"].to_s unless @label

          category = @label[:from] ? Classification.category_for(table, @label[:from]) : Classification::UNCLASSIFIED
          value = @label[:block].call(row)
          Mask.call(value: value, category: category, column_type: :string, revealed: revealed.include?(category))
        end

        # @return [Array<Catalog::Column>] +columns+ without hidden ones, in the declared order
        def visible_columns(columns, order: @columns)
          shown = columns.reject { |column| hidden.include?(column.name) }
          return shown unless order

          order.filter_map { |name| shown.find { |column| column.name == name } }
        end
      end
    end
  end
end
