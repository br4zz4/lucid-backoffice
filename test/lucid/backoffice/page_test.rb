require "test_helper"

class PageTest < BackofficeTest
  Registry = Lucid::Backoffice::Registry

  def conflict = Lucid::Backoffice::Error::ConfigurationConflict

  def declare(&block) = Lucid::Backoffice.register(:app, &block)

  def test_page_registers_with_defaults
    # arrange
    declare { |panel| panel.page(:billing, label: "Billing") { |page| page.card(:mrr, label: "MRR", value: ->(_ctx) { 1 }) } }

    # act
    page = Registry.page(:billing)

    # assert
    assert_instance_of Lucid::Backoffice::Page, page
    assert_equal [:billing], Registry.pages.map(&:key)
    assert_equal "Billing", page.label
    assert_equal :shared, page.context
    assert_equal :view_dashboard, page.permission
    assert_includes page.location.to_s, "page_test.rb"
  end

  def test_page_builder_collects_cards_and_sections
    # arrange
    declare do |panel|
      panel.page(:billing, label: "Billing", permission: :view_billing) do |page|
        page.card(:mrr, label: "MRR", format: :currency, value: ->(_ctx) { 1 })
        page.card(:churn, label: "Churn", permission: :view_churn, value: ->(_ctx) { 2 })
        page.section(:invoices, partial: "backoffice/sections/stats")
        page.section(:audit, partial: "backoffice/sections/stats", permission: :view_audit)
      end
    end

    # act
    page = Registry.page(:billing)

    # assert
    assert_equal :view_billing, page.permission
    assert_equal %i[mrr churn], page.cards.map(&:key)
    assert_instance_of Lucid::Backoffice::Card, page.cards.first
    assert_equal :currency, page.cards.first.format
    assert_equal :page, page.cards.first.on
    assert_nil page.cards.first.permission
    assert_equal :view_churn, page.cards.last.permission
    assert_equal %i[invoices audit], page.sections.map(&:key)
    assert_equal "backoffice/sections/stats", page.sections.first.partial
    assert_nil page.sections.first.permission
    assert_equal :view_audit, page.sections.last.permission
  end

  def test_page_without_block_has_no_cards_nor_sections
    # arrange
    declare { |panel| panel.page(:empty, label: "Empty") }

    # act
    page = Registry.page(:empty)

    # assert
    assert_empty page.cards
    assert_empty page.sections
  end

  def test_page_accepts_each_valid_context
    # arrange
    declare do |panel|
      panel.page(:a, label: "A", context: :shared)
      panel.page(:b, label: "B", context: :tenant)
      panel.page(:c, label: "C", context: :any)
    end

    # act
    contexts = Registry.pages.map(&:context)

    # assert
    assert_equal %i[shared tenant any], contexts
  end

  def test_page_rejects_an_unknown_context
    # arrange
    # act
    error = assert_raises(conflict) { declare { |panel| panel.page(:billing, label: "Billing", context: :global) } }

    # assert
    assert_includes error.message, "context"
    assert_includes error.message, "global"
  end

  def test_registry_page_returns_nil_for_an_unknown_key
    # arrange
    declare { |panel| panel.page(:billing, label: "Billing") }

    # act
    page = Registry.page(:nope)

    # assert
    assert_nil page
  end

  def test_page_card_failing_validation_raises_a_configuration_conflict
    # arrange
    # act
    error = assert_raises(conflict) do
      declare { |panel| panel.page(:billing, label: "Billing") { |page| page.card(:mrr, label: "MRR", tone: :sepia, value: ->(_ctx) { 1 }) } }
    end

    # assert
    assert_includes error.message, "sepia"
  end

  def test_validate_rejects_duplicate_pages_citing_the_key
    # arrange
    declare do |panel|
      panel.page(:billing, label: "Billing")
      panel.page(:billing, label: "Billing 2")
    end

    # act
    error = assert_raises(conflict) { Registry.validate! }

    # assert
    assert_includes error.message, "billing"
  end

  def test_validate_accepts_distinct_pages
    # arrange
    declare do |panel|
      panel.page(:billing, label: "Billing")
      panel.page(:usage, label: "Usage", context: :tenant)
    end

    # act
    # assert
    Registry.validate!
  end
end
