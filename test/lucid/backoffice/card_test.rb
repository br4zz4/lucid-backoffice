require "test_helper"

class CardTest < BackofficeTest
  Card = Lucid::Backoffice::Card
  Period = Lucid::Backoffice::Registry::Period

  class ErrorSink
    attr_reader :reports

    def initialize = @reports = []

    def report(error, handled:, severity:, context:, source: nil)
      @reports << { error: error, context: context }
    end
  end

  def conflict = Lucid::Backoffice::Error::ConfigurationConflict

  def period = Period.new(key: "week", range: (7.days.ago..Time.current))

  def context(**overrides)
    Card::Context.new(period: period, tenant: nil, table: nil, record: nil, **overrides)
  end

  def build(**options) = Card.build(:mrr, label: "MRR", value: ->(_ctx) { 1 }, **options)

  def evaluate(value, format: :number, ctx: context)
    Card.evaluate(Card.build(:mrr, label: "MRR", value: ->(_ctx) { value }, format: format), ctx)
  end

  def capture_reports
    sink = ErrorSink.new
    Rails.error.subscribe(sink)
    yield
    sink.reports
  ensure
    Rails.error.unsubscribe(sink)
  end

  def test_build_returns_a_card_with_defaults
    # arrange
    value = ->(_ctx) { 1 }

    # act
    card = Card.build(:mrr, label: "MRR", value: value)

    # assert
    assert_equal :mrr, card.key
    assert_equal "MRR", card.label
    assert_same value, card.value
    assert_nil card.partial
    assert_equal :number, card.format
    assert_equal :view_dashboard, card.permission
  end

  def test_build_accepts_a_partial_instead_of_a_value
    # arrange
    # act
    card = Card.build(:risk, label: "Risk", partial: "backoffice/cards/risk")

    # assert
    assert_equal "backoffice/cards/risk", card.partial
    assert_nil card.value
  end

  def test_build_records_where_the_card_was_declared
    # arrange
    # act
    card = build

    # assert
    assert_includes card.location.to_s, "card_test.rb"
  end

  def test_build_rejects_value_and_partial_together_citing_the_card_and_the_option
    # arrange
    # act
    error = assert_raises(conflict) { build(partial: "backoffice/cards/risk") }

    # assert
    assert_includes error.message, "mrr"
    assert_includes error.message, "partial"
  end

  def test_build_rejects_a_card_without_value_and_partial
    # arrange
    # act
    error = assert_raises(conflict) { Card.build(:mrr, label: "MRR") }

    # assert
    assert_includes error.message, "mrr"
    assert_includes error.message, "value"
  end

  def test_build_rejects_an_unknown_format_citing_the_card_and_the_option
    # arrange
    # act
    error = assert_raises(conflict) { build(format: :money) }

    # assert
    assert_includes error.message, "mrr"
    assert_includes error.message, "format"
    assert_includes error.message, "money"
  end

  def test_build_accepts_every_known_format
    # arrange
    # act
    formats = %i[number currency percent text].map { build(format: _1).format }

    # assert
    assert_equal %i[number currency percent text], formats
  end

  def test_build_rejects_an_unknown_location_citing_the_card_and_the_option
    # arrange
    # act
    error = assert_raises(conflict) { build(on: :sidebar) }

    # assert
    assert_includes error.message, "mrr"
    assert_includes error.message, "on"
    assert_includes error.message, "sidebar"
  end

  def test_build_accepts_dashboard_and_tenant_locations
    # arrange
    # act
    cards = %i[dashboard tenant].map { build(on: _1) }

    # assert
    assert_equal 2, cards.size
  end

  def test_context_delegates_range_and_key_to_the_period
    # arrange
    ctx = context

    # act
    # assert
    assert_same ctx.period.range, ctx.range
    assert_equal "week", ctx.key
  end

  def test_context_exposes_tenant_table_and_record
    # arrange
    ctx = context(tenant: :acme, table: "jobs", record: :row)

    # act
    # assert
    assert_equal [:acme, "jobs", :row], [ctx.tenant, ctx.table, ctx.record]
  end

  def test_evaluate_formats_number_with_delimiter
    # arrange
    # act
    result = I18n.with_locale(:en) { evaluate(1234567, format: :number) }

    # assert
    assert_equal "1,234,567", result.display
    assert_nil result.error
  end

  def test_evaluate_formats_currency
    # arrange
    # act
    result = I18n.with_locale(:en) { evaluate(1234.5, format: :currency) }

    # assert
    assert_equal "$1,234.50", result.display
  end

  def test_evaluate_formats_percent_with_one_decimal
    # arrange
    # act
    result = I18n.with_locale(:en) { evaluate(12.345, format: :percent) }

    # assert
    assert_equal "12.3%", result.display
  end

  def test_evaluate_formats_text_with_to_s
    # arrange
    # act
    result = evaluate(:pending, format: :text)

    # assert
    assert_equal "pending", result.display
  end

  def test_evaluate_shows_a_dash_for_nil_in_every_format
    # arrange
    # act
    displays = %i[number currency percent text].map { evaluate(nil, format: _1).display }

    # assert
    assert_equal ["—"] * 4, displays
  end

  def test_evaluate_returns_a_result_pointing_at_its_card
    # arrange
    card = Card.build(:mrr, label: "MRR", value: ->(_ctx) { 3 })

    # act
    result = Card.evaluate(card, context)

    # assert
    assert_instance_of Card::Result, result
    assert_same card, result.card
  end

  def test_evaluate_passes_the_context_to_the_lambda
    # arrange
    received = []
    card = Card.build(:mrr, label: "MRR", value: ->(ctx) { received << ctx && 1 })
    ctx = context(tenant: :acme)

    # act
    Card.evaluate(card, ctx)

    # assert
    assert_same ctx, received.sole
  end

  def test_evaluate_keeps_working_with_a_lambda_that_reads_range_and_key_like_a_period
    # arrange
    ctx = context
    card = Card.build(:legacy, label: "Legacy", value: ->(period) { [period.key, period.range.begin].hash && 7 })

    # act
    result = Card.evaluate(card, ctx)

    # assert
    assert_equal "7", result.display
  end

  def test_evaluate_a_partial_card_returns_no_display
    # arrange
    card = Card.build(:risk, label: "Risk", partial: "backoffice/cards/risk")

    # act
    result = Card.evaluate(card, context)

    # assert
    assert_nil result.display
    assert_nil result.error
  end

  def test_evaluate_reports_the_failure_with_the_card_key
    # arrange
    boom = RuntimeError.new("boom")
    card = Card.build(:flaky, label: "Flaky", value: ->(_ctx) { raise boom })
    Lucid::Backoffice.configuration.raise_render_errors = false

    # act
    reports = capture_reports { Card.evaluate(card, context) }

    # assert
    assert_equal 1, reports.size
    assert_same boom, reports.first[:error]
    assert_equal :flaky, reports.first[:context][:card]
  end

  def test_evaluate_returns_an_error_result_when_raising_is_off
    # arrange
    boom = RuntimeError.new("boom")
    card = Card.build(:flaky, label: "Flaky", value: ->(_ctx) { raise boom })
    Lucid::Backoffice.configuration.raise_render_errors = false

    # act
    result = Card.evaluate(card, context)

    # assert
    assert_same boom, result.error
    assert_equal "—", result.display
  end

  def test_evaluate_reports_and_reraises_when_raising_is_on
    # arrange
    card = Card.build(:flaky, label: "Flaky", value: ->(_ctx) { raise "boom" })
    Lucid::Backoffice.configuration.raise_render_errors = true
    raised = nil

    # act
    reports = capture_reports { raised = assert_raises(RuntimeError) { Card.evaluate(card, context) } }

    # assert
    assert_equal "boom", raised.message
    assert_equal [:flaky], reports.map { _1[:context][:card] }
  end

  def test_collector_card_registers_a_card_object_on_the_dashboard
    # arrange
    Lucid::Backoffice.register(:app) do |panel|
      panel.card(:mrr, label: "MRR", format: :currency, value: ->(_ctx) { 1 })
      panel.card(:tenant_jobs, label: "Jobs", on: :tenant, value: ->(_ctx) { 1 })
    end

    # act
    dashboard = Lucid::Backoffice::Registry.cards(on: :dashboard)
    tenant = Lucid::Backoffice::Registry.cards(on: :tenant)

    # assert
    assert_equal [:mrr], dashboard.map(&:key)
    assert_instance_of Card, dashboard.first
    assert_equal :currency, dashboard.first.format
    assert_equal [:tenant_jobs], tenant.map(&:key)
  end

  def test_registry_cards_defaults_to_the_dashboard
    # arrange
    Lucid::Backoffice.register(:app) do |panel|
      panel.card(:mrr, label: "MRR", value: ->(_ctx) { 1 })
      panel.card(:tenant_jobs, label: "Jobs", on: :tenant, value: ->(_ctx) { 1 })
    end

    # act
    cards = Lucid::Backoffice::Registry.cards

    # assert
    assert_equal [:mrr], cards.map(&:key)
  end

  def test_collector_card_rejects_an_invalid_declaration
    # arrange
    # act
    error = assert_raises(conflict) do
      Lucid::Backoffice.register(:app) { |panel| panel.card(:mrr, label: "MRR", format: :money, value: ->(_ctx) { 1 }) }
    end

    # assert
    assert_includes error.message, "mrr"
    assert_includes error.message, "format"
  end

  def test_collector_card_rejects_value_and_partial_together
    # arrange
    # act
    error = assert_raises(conflict) do
      Lucid::Backoffice.register(:app) do |panel|
        panel.card(:mrr, label: "MRR", value: ->(_ctx) { 1 }, partial: "backoffice/cards/risk")
      end
    end

    # assert
    assert_includes error.message, "mrr"
  end

  def test_collector_card_rejects_an_unknown_location
    # arrange
    # act
    error = assert_raises(conflict) do
      Lucid::Backoffice.register(:app) { |panel| panel.card(:mrr, label: "MRR", on: :sidebar, value: ->(_ctx) { 1 }) }
    end

    # assert
    assert_includes error.message, "on"
  end
end
