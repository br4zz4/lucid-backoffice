require "data_helper"
require "lucid/case"

class SignalOrder < ActiveRecord::Base
  self.table_name = "signal_orders"
  enum :status, { pending: 1, succeeded: 2, failed: 3 }
end

class SignalAttribute
  Value = Struct.new(:value, :text) do
    def to_s = text
  end

  def values = [Value.new(1, "pending"), Value.new(2, "succeeded")]
end

class SignalDuck
  def self.enumerized_attributes
    { "status" => SignalAttribute.new }.tap { |all| all.default_proc = ->(hash, key) { hash[key.to_s] if key.is_a?(Symbol) } }
  end
end

class ResourceTest < DataTest
  Resource = Lucid::Backoffice::Resource

  def build(&block)
    Class.new(Resource) do
      table :students
      class_eval(&block) if block
    end
  end

  def reference_resource(**options)
    build { column :guardian_id, :reference, table: :guardians, show: :email, **options }
  end

  def test_reference_column_stores_its_declaration_in_display
    # arrange
    # act
    resource = reference_resource

    # assert
    expected = { type: :reference, render: nil, from: nil, table: "guardians", show: "email", shared: false }
    assert_equal expected, resource.display["guardian_id"]
  end

  def test_reference_column_stores_shared_as_a_boolean
    # arrange
    # act
    resource = reference_resource(shared: true)

    # assert
    assert_equal true, resource.reference("guardian_id")[:shared]
  end

  def test_reference_returns_nil_for_a_column_that_is_not_a_reference
    # arrange
    resource = build { column :status, :badge }

    # act
    declaration = resource.reference("status")

    # assert
    assert_nil declaration
    assert_nil resource.reference("missing")
  end

  def test_references_lists_only_the_reference_columns
    # arrange
    resource = build do
      column :status, :badge
      column :guardian_id, :reference, table: :guardians, show: :email
    end

    # act
    references = resource.references

    # assert
    assert_equal %w[guardian_id], references.keys
    assert_equal "guardians", references["guardian_id"][:table]
  end

  def test_reference_column_requires_table_and_show
    # arrange
    # act
    # assert
    assert_raises(ArgumentError) { build { column :guardian_id, :reference, table: :guardians } }
    assert_raises(ArgumentError) { build { column :guardian_id, :reference, show: :email } }
  end

  def test_group_is_stored_as_a_symbol
    # arrange
    resource = build { group "customers" }

    # act
    group = resource.group

    # assert
    assert_equal :customers, resource.group
    assert_equal :customers, group
  end

  def test_table_is_a_string
    # arrange
    resource = Class.new(Resource) { table :students }

    # act
    table = resource.table

    # assert
    assert_equal "students", table
  end

  def test_columns_choose_subset_and_order
    # arrange
    configure_minimal
    resource = build { columns :name, :id }
    columns = Lucid::Backoffice::Catalog.columns("public", "students")

    # act
    visible = resource.visible_columns(columns)

    # assert
    assert_equal %w[name id], visible.map(&:name)
    assert_equal %w[name id], resource.columns
  end

  def test_columns_naming_unknown_or_secret_columns_are_dropped
    # arrange
    configure_minimal
    resource = build { columns :id, :ghost, :password_digest, :name }
    columns = Lucid::Backoffice::Catalog.columns("public", "students")

    # act
    visible = resource.visible_columns(columns)

    # assert
    assert_equal %w[id name], visible.map(&:name)
  end

  def test_without_columns_everything_is_visible
    # arrange
    configure_minimal
    resource = build
    columns = Lucid::Backoffice::Catalog.columns("public", "students")

    # act
    visible = resource.visible_columns(columns)

    # assert
    assert_equal columns, visible
  end

  def test_hide_removes_columns
    # arrange
    configure_minimal
    resource = build { hide :email, "notes" }
    columns = Lucid::Backoffice::Catalog.columns("public", "students")

    # act
    visible = resource.visible_columns(columns).map(&:name)

    # assert
    refute_includes visible, "email"
    refute_includes visible, "notes"
    assert_includes visible, "name"
    assert_equal %w[email notes], resource.hidden
  end

  def test_hide_wins_over_columns
    # arrange
    configure_minimal
    resource = build do
      columns :id, :email
      hide :email
    end
    columns = Lucid::Backoffice::Catalog.columns("public", "students")

    # act
    visible = resource.visible_columns(columns)

    # assert
    assert_equal %w[id], visible.map(&:name)
  end

  def test_column_declares_display_type
    # arrange
    resource = build { column :status, :badge }

    # act
    display = resource.display["status"]

    # assert
    assert_equal :badge, display[:type]
  end

  def test_search_on_a_hidden_column_conflicts_naming_it
    # arrange
    configure_minimal

    # act
    error = assert_raises(Lucid::Backoffice::Error::ConfigurationConflict) do
      build do
        hide :cpf
        search :cpf
      end
    end

    # assert
    assert_match(/cpf/, error.message)
    assert_match(/hidden/, error.message)
  end

  def test_search_on_a_secret_named_column_conflicts_naming_it
    # arrange
    configure_minimal

    # act
    error = assert_raises(Lucid::Backoffice::Error::ConfigurationConflict) { build { search :password_digest } }

    # assert
    assert_match(/password_digest/, error.message)
  end

  def test_search_on_a_masked_column_is_accepted
    # arrange
    configure_minimal

    # act
    unclassified = build { search :cpf, :name }

    # assert
    assert_equal %w[cpf name], unclassified.searchable
  end

  def test_search_on_a_classified_masked_column_is_accepted
    # arrange
    write_classification("students:\n  email: contact\n")

    # act
    resource = build { search :id, :email }

    # assert
    assert_equal %w[id email], resource.searchable
  end

  def test_search_on_id_is_allowed
    # arrange
    configure_minimal

    # act
    resource = build { search :id }

    # assert
    assert_equal %w[id], resource.searchable
  end

  def test_search_on_a_column_classified_public_is_allowed
    # arrange
    write_classification("students:\n  status: public\n")

    # act
    resource = build { search :id, :status }

    # assert
    assert_equal %w[id status], resource.searchable
  end

  def test_searchable_is_empty_by_default
    # arrange
    resource = build

    # act
    searchable = resource.searchable

    # assert
    assert_empty searchable
  end

  def test_filter_collects_symbols
    # arrange
    resource = build do
      filter :status
      filter "kind"
    end

    # act
    filters = resource.filters

    # assert
    assert_equal %i[status kind], filters
  end

  def test_association_declares_the_link
    # arrange
    resource = build { association :guardian, table: :guardians, foreign_key: :guardian_id }

    # act
    association = resource.associations.first

    # assert
    assert_equal Resource::Association.new(name: :guardian, table: "guardians", foreign_key: "guardian_id"), association
  end

  def test_label_from_a_masked_column_is_masked
    # arrange
    write_classification("students:\n  email: contact\n")
    resource = build { label(from: :email) { |row| row["email"] } }
    row = { "id" => 1, "email" => "maria@example.com" }

    # act
    masked = resource.label_for(row)
    revealed = resource.label_for(row, revealed: ["contact"])
    other = resource.label_for(row, revealed: ["documents"])

    # assert
    assert_equal "•••••", masked
    assert_equal "maria@example.com", revealed
    assert_equal "•••••", other
  end

  def test_label_from_a_public_column_is_in_the_clear
    # arrange
    configure_minimal
    resource = build { label(from: :id) { |row| "Student ##{row['id']}" } }

    # act
    label = resource.label_for({ "id" => 5 })

    # assert
    assert_equal "Student #5", label
  end

  def test_label_without_from_is_unclassified_and_masked
    # arrange
    configure_minimal
    resource = build { label { |row| row["email"] } }

    # act
    label = resource.label_for({ "id" => 1, "email" => "maria@example.com" })

    # assert
    assert_equal "•••••", label
  end

  def test_label_without_from_opens_only_with_unclassified_revealed
    # arrange
    configure_minimal
    resource = build { label { |row| row["email"] } }

    # act
    label = resource.label_for({ "id" => 1, "email" => "maria@example.com" }, revealed: ["unclassified"])

    # assert
    assert_equal "maria@example.com", label
  end

  def test_label_without_a_declaration_is_the_id
    # arrange
    resource = build

    # act
    label = resource.label_for({ "id" => 7, "email" => "maria@example.com" })

    # assert
    assert_equal "7", label
  end

  def test_for_finds_the_resource_by_table
    # arrange
    resource = build

    # act
    found = Resource.for("students")
    symbol = Resource.for(:students)
    missing = Resource.for("guardians")

    # assert
    assert_same resource, found
    assert_same resource, symbol
    assert_nil missing
  end

  def test_reset_clears_the_registry
    # arrange
    build

    # act
    Resource.reset!

    # assert
    assert_nil Resource.for("students")
  end

  def test_declarations_do_not_leak_between_resources
    # arrange
    first = build do
      hide :email
      filter :status
    end

    # act
    second = Class.new(Resource) { table :guardians }

    # assert
    assert_equal %w[email], first.hidden
    assert_empty second.hidden
    assert_empty second.filters
  end

  def test_editable_and_creatable_through_command_are_true_only_with_a_command
    # arrange
    cmd = Class.new(Lucid::Case::Command) do
      def self.name = "Students::Cmd"
      attributes :name
      act { success(resource: nil) }
    end
    with_command = build { editable :name, with: cmd }
    without_command = build { editable :name }

    # act
    # assert
    assert with_command.editable_through_command?
    refute without_command.editable_through_command?
    refute build.editable_through_command?
    refute build.creatable_through_command?
  end

  def test_creatable_through_command_is_true_only_with_a_command
    # arrange
    cmd = Class.new(Lucid::Case::Command) do
      def self.name = "Students::CreateCmd"
      attributes :name
      act { success(resource: nil) }
    end
    defined_here = !Object.const_defined?(:Student)
    Object.const_set(:Student, Class.new(ActiveRecord::Base) { self.table_name = "students" }) if defined_here
    with_command = build { creatable :name, with: cmd }
    without_command = build { creatable :name }

    # act
    # assert
    assert with_command.creatable_through_command?
    refute without_command.creatable_through_command?
  ensure
    Object.send(:remove_const, :Student) if defined_here
  end

  def test_creatable_on_a_table_without_model_is_a_configuration_conflict
    # arrange
    resource = Class.new(Resource) { table :ghosts }

    # act
    error = assert_raises(Lucid::Backoffice::Error::ConfigurationConflict) { resource.creatable :name }

    # assert
    assert_includes error.message, "ghosts"
  end

  def test_destroyable_on_a_table_without_model_is_a_configuration_conflict
    # arrange
    resource = Class.new(Resource) { table :ghosts }

    # act
    error = assert_raises(Lucid::Backoffice::Error::ConfigurationConflict) { resource.destroyable }

    # assert
    assert_includes error.message, "ghosts"
  end

  SIGNAL_TONES = { pending: :neutral, succeeded: :ok, failed: :danger }.freeze

  def signal_resource(table, **options, &block)
    Class.new(Resource) do
      self.table(table)
      class_eval(&block) if block
      column :status, :signal, **options
    end
  end

  def test_signal_column_stores_its_declaration_in_display
    # arrange
    label = ->(key) { key.to_s.upcase }

    # act
    resource = signal_resource(:signal_orders, tones: SIGNAL_TONES, pulse: %i[pending], label: label)
    display = resource.display["status"]

    # assert
    assert_equal :signal, display[:type]
    assert_equal SIGNAL_TONES, display[:tones]
    assert_equal %w[pending], display[:pulse].map(&:to_s)
    assert_same label, display[:label]
  end

  def test_signal_values_come_from_the_rails_enum_without_values
    # arrange
    resource = signal_resource(:signal_orders, tones: SIGNAL_TONES)

    # act
    values = resource.signal_values("status")

    # assert
    assert_equal({ 1 => "pending", 2 => "succeeded", 3 => "failed" }, values)
  end

  def test_signal_values_come_from_a_model_that_responds_to_enumerized_attributes
    # arrange
    resource = signal_resource(:signal_ducks, tones: { pending: :neutral, succeeded: :ok })

    # act
    values = resource.signal_values("status")

    # assert
    assert_equal({ 1 => "pending", 2 => "succeeded" }, values)
  end

  def test_signal_values_prefer_the_explicit_values
    # arrange
    resource = signal_resource(:ghosts, tones: { off: :neutral, on: :ok }, values: { 0 => "off", 1 => "on" })

    # act
    values = resource.signal_values("status")

    # assert
    assert_equal({ 0 => "off", 1 => "on" }, values)
  end

  def test_signal_on_a_column_without_enum_and_without_values_is_a_configuration_conflict
    # arrange
    # act
    error = assert_raises(Lucid::Backoffice::Error::ConfigurationConflict) { signal_resource(:ghosts, tones: { on: :ok }) }

    # assert
    assert_match(/status/, error.message)
    assert_match(/enum or values/, error.message)
  end

  def test_signal_tone_naming_a_missing_key_is_a_configuration_conflict
    # arrange
    tones = SIGNAL_TONES.merge(ghost: :ok)

    # act
    error = assert_raises(Lucid::Backoffice::Error::ConfigurationConflict) { signal_resource(:signal_orders, tones: tones) }

    # assert
    assert_match(/ghost/, error.message)
  end

  def test_signal_value_without_a_tone_is_a_configuration_conflict
    # arrange
    tones = SIGNAL_TONES.except(:failed)

    # act
    error = assert_raises(Lucid::Backoffice::Error::ConfigurationConflict) { signal_resource(:signal_orders, tones: tones) }

    # assert
    assert_match(/failed/, error.message)
  end

  def test_signal_tone_outside_the_accepted_ones_is_a_configuration_conflict
    # arrange
    tones = SIGNAL_TONES.merge(failed: :purple)

    # act
    error = assert_raises(Lucid::Backoffice::Error::ConfigurationConflict) { signal_resource(:signal_orders, tones: tones) }

    # assert
    assert_match(/purple/, error.message)
  end

  def test_signal_pulse_naming_a_missing_key_is_a_configuration_conflict
    # arrange
    # act
    error = assert_raises(Lucid::Backoffice::Error::ConfigurationConflict) do
      signal_resource(:signal_orders, tones: SIGNAL_TONES, pulse: %i[ghost])
    end

    # assert
    assert_match(/ghost/, error.message)
  end

  def test_signal_accepts_the_four_tones
    # arrange
    tones = { a: :ok, b: :warn, c: :danger, d: :neutral }
    values = { 1 => "a", 2 => "b", 3 => "c", 4 => "d" }

    # act
    resource = signal_resource(:ghosts, tones: tones, values: values)

    # assert
    assert_equal tones, resource.display["status"][:tones]
  end

  def test_signal_accepts_every_palette_tone
    # arrange
    tones = Lucid::Backoffice::Theme::PALETTE.each_with_index.to_h { |tone, index| [:"v#{index}", tone] }
    values = tones.keys.each_with_index.to_h { |key, index| [index, key.to_s] }

    # act
    resource = signal_resource(:ghosts, tones: tones, values: values)

    # assert
    assert_equal tones, resource.display["status"][:tones]
  end

  def badge_resource(table, **options, &block)
    Class.new(Resource) do
      self.table(table)
      class_eval(&block) if block
      column :status, :badge, **options
    end
  end

  def test_badge_column_stores_its_declaration_in_display
    # arrange
    tones = { pending: :indigo, succeeded: :lime }

    # act
    resource = badge_resource(:signal_orders, tones: tones)
    display = resource.display["status"]

    # assert
    assert_equal :badge, display[:type]
    assert_equal tones, display[:tones]
    assert resource.badge("status")
  end

  def test_badge_returns_nil_for_a_column_that_is_not_a_badge
    # arrange
    resource = signal_resource(:signal_orders, tones: SIGNAL_TONES)

    # act
    declaration = resource.badge("status")

    # assert
    assert_nil declaration
    assert_nil resource.badge("missing")
  end

  def test_badge_without_enum_without_values_and_without_tones_is_valid
    # arrange
    # act
    resource = badge_resource(:ghosts)

    # assert
    assert resource.badge("status")
  end

  def test_badge_without_enum_accepts_tones_for_any_key
    # arrange
    tones = { anything: :magenta }

    # act
    resource = badge_resource(:ghosts, tones: tones)

    # assert
    assert_equal tones, resource.display["status"][:tones]
  end

  def test_badge_accepts_every_tone_of_the_theme
    # arrange
    tones = Lucid::Backoffice::Theme::TONES.each_with_index.to_h { |tone, index| [:"v#{index}", tone] }
    values = tones.keys.each_with_index.to_h { |key, index| [index, key.to_s] }

    # act
    resource = badge_resource(:ghosts, tones: tones, values: values)

    # assert
    assert_equal tones, resource.display["status"][:tones]
  end

  def test_badge_value_without_a_tone_is_valid
    # arrange
    tones = SIGNAL_TONES.except(:failed)

    # act
    resource = badge_resource(:signal_orders, tones: tones)

    # assert
    assert_equal tones, resource.display["status"][:tones]
  end

  def test_badge_tone_naming_a_missing_key_is_a_configuration_conflict
    # arrange
    tones = SIGNAL_TONES.merge(ghost: :ok)

    # act
    error = assert_raises(Lucid::Backoffice::Error::ConfigurationConflict) { badge_resource(:signal_orders, tones: tones) }

    # assert
    assert_match(/ghost/, error.message)
  end

  def test_badge_tone_outside_the_theme_is_a_configuration_conflict
    # arrange
    tones = SIGNAL_TONES.merge(failed: :purple)

    # act
    error = assert_raises(Lucid::Backoffice::Error::ConfigurationConflict) { badge_resource(:signal_orders, tones: tones) }

    # assert
    assert_match(/purple/, error.message)
  end

  def test_badge_tone_outside_the_theme_without_enum_is_a_configuration_conflict
    # arrange
    # act
    error = assert_raises(Lucid::Backoffice::Error::ConfigurationConflict) { badge_resource(:ghosts, tones: { on: :purple }) }

    # assert
    assert_match(/purple/, error.message)
  end

  def test_group_accepts_a_tone_color
    # arrange
    resource = build { group :colored_ok, color: :orange }

    # act
    group = resource.group

    # assert
    assert_equal :colored_ok, group
  end

  def test_group_rejects_a_color_outside_the_palette
    # arrange
    # act
    error = assert_raises(Lucid::Backoffice::Error::ConfigurationConflict) { build { group :colored_bad, color: :sepia } }

    # assert
    assert_includes error.message, "sepia"
  end

  def test_the_same_group_with_two_different_colors_across_resources_conflicts
    # arrange
    build { group :colored_clash, color: :orange }

    # act
    error = assert_raises(Lucid::Backoffice::Error::ConfigurationConflict) { build { group :colored_clash, color: :magenta } }

    # assert
    assert_includes error.message, "colored_clash"
  end

  def test_the_same_group_with_the_same_color_across_resources_is_fine
    # arrange
    build { group :colored_same, color: :lime }

    # act
    resource = build { group :colored_same, color: :lime }

    # assert
    assert_equal :colored_same, resource.group
  end

  def test_card_and_record_card_return_cards_for_table_and_record
    # arrange
    resource = Class.new(Resource) do
      table :widgets
      card :total, label: "Total", value: ->(_ctx) { 1 }, format: :number
      record_card :age, label: "Age", permission: :reveal, value: ->(_ctx) { 2 }
    end

    # act
    cards = resource.cards
    record_cards = resource.record_cards

    # assert
    assert_equal [:total], cards.map(&:key)
    assert_equal [:age], record_cards.map(&:key)
    assert_kind_of Lucid::Backoffice::Card, cards.first
    assert_equal :table, cards.first.on
    assert_equal :record, record_cards.first.on
    assert_nil cards.first.permission
    assert_equal :reveal, record_cards.first.permission
    assert_equal "Total", cards.first.label
  end

  def test_card_accepts_the_card_build_options
    # arrange
    resource = Class.new(Resource) do
      table :widgets
      card :risk, label: "Risk", partial: "backoffice/cards/risk"
      card :rate, label: "Rate", value: ->(_ctx) { 1 }, format: :percent, tone: :ok, link: { path: "/x" }, category: :contact
    end

    # act
    risk, rate = resource.cards

    # assert
    assert_equal "backoffice/cards/risk", risk.partial
    assert_nil risk.category
    assert_equal :percent, rate.format
    assert_equal :ok, rate.tone
    assert_equal "contact", rate.category
  end

  def test_card_with_a_partial_and_a_category_is_a_configuration_conflict
    # arrange
    resource = Class.new(Resource) { table :widgets }

    # act
    error = assert_raises(Lucid::Backoffice::Error::ConfigurationConflict) do
      resource.card :risk, label: "Risk", partial: "backoffice/cards/risk", category: :contact
    end

    # assert
    assert_includes error.message, "risk"
    assert_includes error.message, "category needs value:"
  end

  def test_record_card_with_a_partial_and_a_category_is_a_configuration_conflict
    # arrange
    resource = Class.new(Resource) { table :widgets }

    # act
    error = assert_raises(Lucid::Backoffice::Error::ConfigurationConflict) do
      resource.record_card :risk, label: "Risk", partial: "backoffice/cards/risk", category: :contact
    end

    # assert
    assert_includes error.message, "category needs value:"
  end

  def test_cards_default_to_empty_and_are_per_resource
    # arrange
    first = Class.new(Resource) { table :widgets; card :a, label: "A", value: ->(_ctx) { 1 } }

    # act
    second = Class.new(Resource) { table :guardians }

    # assert
    assert_equal 1, first.cards.size
    assert_empty second.cards
    assert_empty second.record_cards
    assert_empty first.record_cards
  end

  def test_record_card_on_a_table_without_model_is_a_configuration_conflict
    # arrange
    resource = Class.new(Resource) { table :ghosts }

    # act
    error = assert_raises(Lucid::Backoffice::Error::ConfigurationConflict) do
      resource.record_card :a, label: "A", value: ->(_ctx) { 1 }
    end

    # assert
    assert_includes error.message, "ghosts"
  end

  def test_card_on_a_table_without_model_is_allowed
    # arrange
    resource = Class.new(Resource) { table :ghosts }

    # act
    resource.card :a, label: "A", value: ->(_ctx) { 1 }

    # assert
    assert_equal [:a], resource.cards.map(&:key)
  end

  def conflict(&block)
    assert_raises(Lucid::Backoffice::Error::ConfigurationConflict) { build(&block) }
  end

  def test_app_link_stores_the_declaration
    # arrange
    configure_minimal
    write_classification("students:\n  name: public\n")

    # act
    resource = build { app_link "/students/{name}" }

    # assert
    refute_nil resource.app_link_declaration
  end

  def test_app_link_without_declaration_is_nil
    # arrange
    configure_minimal

    # act
    resource = build

    # assert
    assert_nil resource.app_link_declaration
  end

  def test_app_link_accepts_relative_and_absolute_templates
    # arrange
    configure_minimal
    write_classification("students:\n  name: public\n")

    # act
    relative = build { app_link "/students/{name}" }
    absolute = build { app_link "https://{name}.x.test/" }

    # assert
    refute_nil relative.app_link_declaration
    refute_nil absolute.app_link_declaration
  end

  def test_app_link_rejects_invalid_templates
    # arrange
    configure_minimal

    # act
    errors = ["schools/{id}", "javascript:alert(1)", "//evil.test/{id}"].map do |template|
      conflict { app_link template }
    end

    # assert
    assert_equal 3, errors.size
  end

  def test_app_link_over_a_secret_named_column_conflicts_naming_it
    # arrange
    configure_minimal

    # act
    error = conflict { app_link "/s/{password_digest}" }

    # assert
    assert_match(/password_digest/, error.message)
  end

  def test_app_link_over_a_hidden_column_conflicts_naming_it
    # arrange
    configure_minimal

    # act
    error = conflict do
      hide :cpf
      app_link "/s/{cpf}"
    end

    # assert
    assert_match(/cpf/, error.message)
  end

  def test_app_link_over_a_secret_category_column_conflicts_naming_it
    # arrange
    path = write_yaml("students:\n  notes: secret\n")
    configure_minimal do |config|
      config.categories = %w[public unclassified contact secret]
      config.secret_columns = /\Anever_matches\z/
      config.classification_path = path
    end

    # act
    error = conflict { app_link "/s/{notes}" }

    # assert
    assert_match(/notes/, error.message)
  end

  def test_app_link_from_a_hidden_column_conflicts_naming_it
    # arrange
    configure_minimal

    # act
    error = conflict do
      hide :cpf
      app_link(from: [:cpf]) { |row, _tenant| "/s/#{row['cpf']}" }
    end

    # assert
    assert_match(/cpf/, error.message)
  end

  def test_app_link_tenant_column_hidden_conflicts_naming_it
    # arrange
    configure_minimal

    # act
    error = conflict do
      hide :cpf
      app_link "/s", tenant: :cpf
    end

    # assert
    assert_match(/cpf/, error.message)
  end

  def test_app_link_with_a_block_needs_from
    # arrange
    configure_minimal

    # act
    error = conflict { app_link { |_row, _tenant| "/s" } }

    # assert
    assert_match(/app_link with a block needs from:/, error.message)
  end

  def test_app_link_with_a_block_accepts_an_empty_from
    # arrange
    configure_minimal

    # act
    resource = build { app_link(from: []) { |_row, _tenant| "/s" } }

    # assert
    refute_nil resource.app_link_declaration
  end

  def teardown
    super
    return unless @defined_student

    Object.send(:remove_const, :Student)
    @defined_student = false
  end

  def configure_impersonatable(find_user: true, sign_in: true)
    unless Object.const_defined?(:Student)
      Object.const_set(:Student, Class.new(ActiveRecord::Base) { self.table_name = "students" })
      @defined_student = true
    end
    configure_minimal do |config|
      config.impersonation.find_user = ->(_tenant, _id) { nil } if find_user
      config.impersonation.sign_in = ->(_controller, _user) { nil } if sign_in
    end
  end

  def impersonate_action(table = "students") = Lucid::Backoffice::Action.for_key("impersonate_#{table}")

  def with_clean_actions
    Lucid::Backoffice::Action.reset!
    yield
  ensure
    Lucid::Backoffice::Action.reset!
  end

  def test_impersonatable_registers_the_impersonate_action_of_the_table
    # arrange
    configure_impersonatable

    # act
    action = with_clean_actions do
      build { impersonatable }
      impersonate_action
    end

    # assert
    refute_nil action
    assert_equal "impersonate_students", action.key
  end

  def test_impersonatable_action_has_the_impersonation_defaults
    # arrange
    configure_impersonatable

    # act
    action = with_clean_actions do
      build { impersonatable }
      impersonate_action
    end

    # assert
    assert_equal "students", action.target
    assert_equal :impersonate, action.permission
    assert_equal :impersonation, action.reason_kind
    assert action.featured?
    assert_equal :log_in, action.icon
    assert_equal :normal, action.danger
  end

  def test_impersonatable_action_label_is_translated
    # arrange
    configure_impersonatable

    # act
    labels = with_clean_actions do
      build { impersonatable }
      { en: I18n.with_locale(:en) { impersonate_action.label }, pt: I18n.with_locale(:"pt-BR") { impersonate_action.label } }
    end

    # assert
    assert_equal "View as this user", labels[:en]
    assert_equal "Ver como este usuário", labels[:pt]
  end

  def test_impersonatable_with_danger_sets_the_danger_of_the_action
    # arrange
    configure_impersonatable

    # act
    action = with_clean_actions do
      build { impersonatable danger: :high }
      impersonate_action
    end

    # assert
    assert_equal :high, action.danger
  end

  def test_impersonatable_accepts_a_landing_and_a_block
    # arrange
    configure_impersonatable

    # act
    action = with_clean_actions do
      build { impersonatable(landing: "/painel") { nil } }
      impersonate_action
    end

    # assert
    refute_nil action
  end

  def test_impersonatable_exposes_its_action
    # arrange
    configure_impersonatable

    # act
    action = with_clean_actions do
      resource = build { impersonatable }
      [resource.impersonatable_action, impersonate_action]
    end

    # assert
    assert_same action.last, action.first
  end

  def test_impersonatable_without_find_user_conflicts
    # arrange
    configure_impersonatable(find_user: false)

    # act
    error = with_clean_actions { assert_raises(Lucid::Backoffice::Error::ConfigurationConflict) { build { impersonatable } } }

    # assert
    assert_includes error.message, "impersonatable needs config.impersonation.find_user and sign_in"
  end

  def test_impersonatable_without_sign_in_conflicts
    # arrange
    configure_impersonatable(sign_in: false)

    # act
    error = with_clean_actions { assert_raises(Lucid::Backoffice::Error::ConfigurationConflict) { build { impersonatable } } }

    # assert
    assert_includes error.message, "impersonatable needs config.impersonation.find_user and sign_in"
  end

  def test_impersonatable_registers_nothing_when_it_conflicts
    # arrange
    configure_impersonatable(sign_in: false)

    # act
    action = with_clean_actions do
      assert_raises(Lucid::Backoffice::Error::ConfigurationConflict) { build { impersonatable } }
      impersonate_action
    end

    # assert
    assert_nil action
  end

  def test_impersonatable_rejects_a_landing_that_is_not_a_local_path
    # arrange
    configure_impersonatable

    # act
    errors = ["https://x", "//x"].map do |landing|
      with_clean_actions { assert_raises(Lucid::Backoffice::Error::ConfigurationConflict) { build { impersonatable landing: landing } } }
    end

    # assert
    assert_equal 2, errors.size
  end

  def test_impersonatable_still_accepts_a_local_path_landing
    # arrange
    configure_impersonatable

    # act
    action = with_clean_actions do
      build { impersonatable landing: "/painel" }
      impersonate_action
    end

    # assert
    refute_nil action
  end
end
