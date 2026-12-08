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

  def trend_card(format: :number, &block) = Card.build(:mrr, label: "MRR", value: block, format: format, trend: true)

  def trend_for(current, previous, format: :number)
    ctx = context
    card = trend_card(format: format) { |c| c.period.range.end > ctx.period.range.begin ? current : previous }
    I18n.with_locale(:en) { Card.evaluate(card, ctx) }
  end

  def test_build_accepts_a_symbol_tone_from_the_theme
    # arrange
    # act
    card = build(tone: :danger)

    # assert
    assert_equal :danger, card.tone
  end

  def test_build_accepts_a_callable_tone
    # arrange
    tone = ->(value) { value.zero? ? :neutral : :danger }

    # act
    card = build(tone: tone)

    # assert
    assert_same tone, card.tone
  end

  def test_build_rejects_an_unknown_tone_citing_the_card_and_the_option
    # arrange
    # act
    error = assert_raises(conflict) { build(tone: :sepia) }

    # assert
    assert_includes error.message, "mrr"
    assert_includes error.message, "tone"
    assert_includes error.message, "sepia"
  end

  def test_build_accepts_every_palette_color
    # arrange
    # act
    colors = %i[indigo orange yellow lime magenta].map { build(color: _1).color }

    # assert
    assert_equal %i[indigo orange yellow lime magenta], colors
  end

  def test_build_without_color_has_no_color
    # arrange
    # act
    card = build

    # assert
    assert_nil card.color
  end

  def test_build_rejects_an_unknown_color_citing_the_card_and_the_option
    # arrange
    # act
    error = assert_raises(conflict) { build(color: :sepia) }

    # assert
    assert_includes error.message, "mrr"
    assert_includes error.message, "color"
    assert_includes error.message, "sepia"
  end

  def test_build_accepts_a_table_link_and_a_path_link
    # arrange
    path = ->(_ctx) { "/backoffice/pages/billing" }

    # act
    table = build(link: { table: :jobs, filter: { status: "failed" } })
    callable = build(link: { path: path })
    plain = build(link: { path: "/backoffice/pages/billing" })

    # assert
    assert_equal({ table: :jobs, filter: { status: "failed" } }, table.link)
    assert_same path, callable.link[:path]
    assert_equal "/backoffice/pages/billing", plain.link[:path]
  end

  def test_build_rejects_a_link_with_unknown_keys_citing_the_card_and_the_option
    # arrange
    # act
    error = assert_raises(conflict) { build(link: { url: "/x" }) }

    # assert
    assert_includes error.message, "mrr"
    assert_includes error.message, "link"
  end

  def test_build_rejects_a_link_that_is_not_a_hash
    # arrange
    # act
    error = assert_raises(conflict) { build(link: "/backoffice/pages/billing") }

    # assert
    assert_includes error.message, "link"
  end

  def test_build_rejects_a_link_mixing_table_and_path
    # arrange
    # act
    error = assert_raises(conflict) { build(link: { table: :jobs, path: "/x" }) }

    # assert
    assert_includes error.message, "link"
  end

  def test_build_rejects_a_link_path_that_is_neither_string_nor_callable
    # arrange
    # act
    error = assert_raises(conflict) { build(link: { path: 12 }) }

    # assert
    assert_includes error.message, "link"
  end

  def test_build_rejects_a_trend_with_a_partial_citing_the_card_and_the_option
    # arrange
    # act
    error = assert_raises(conflict) { Card.build(:risk, label: "Risk", partial: "backoffice/cards/risk", trend: true) }

    # assert
    assert_includes error.message, "risk"
    assert_includes error.message, "trend"
  end

  def test_build_rejects_a_trend_with_the_text_format
    # arrange
    # act
    error = assert_raises(conflict) { build(trend: true, format: :text) }

    # assert
    assert_includes error.message, "mrr"
    assert_includes error.message, "trend"
  end

  def test_build_accepts_a_trend_with_a_value_and_a_numeric_format
    # arrange
    # act
    cards = %i[number currency percent].map { build(trend: true, format: _1) }

    # assert
    assert(cards.all?(&:trend))
  end

  def test_build_accepts_a_category_as_symbol_or_string
    # arrange
    # act
    cards = [build(category: :contact), build(category: "contact")]

    # assert
    assert_equal 2, cards.size
  end

  def test_build_rejects_a_partial_with_a_category_citing_the_card_and_the_reason
    # arrange
    # act
    error = assert_raises(conflict) { Card.build(:risk, label: "Risk", partial: "backoffice/cards/risk", category: :contact) }

    # assert
    assert_includes error.message, "risk"
    assert_includes error.message, "category needs value:"
  end

  def test_build_accepts_a_partial_without_a_category
    # arrange
    # act
    card = Card.build(:risk, label: "Risk", partial: "backoffice/cards/risk")

    # assert
    assert_nil card.category
  end

  def test_collector_card_rejects_a_partial_with_a_category
    # arrange
    # act
    error = assert_raises(conflict) do
      Lucid::Backoffice.register(:app) { |panel| panel.card(:risk, label: "Risk", partial: "backoffice/cards/risk", category: :contact) }
    end

    # assert
    assert_includes error.message, "category needs value:"
  end

  def with_isolated_resources
    saved = Lucid::Backoffice::Resource.registry.dup
    Lucid::Backoffice::Resource.registry.clear
    yield
  ensure
    Lucid::Backoffice::Resource.registry.replace(saved)
  end

  def test_validate_rejects_a_resource_card_with_an_unknown_category
    # arrange
    with_isolated_resources do
      Class.new(Lucid::Backoffice::Resource) { table :widgets; card :total, label: "Total", category: :desconhecida, value: ->(_ctx) { 1 } }

      # act
      error = assert_raises(conflict) { Lucid::Backoffice::Registry.validate! }

      # assert
      assert_includes error.message, "total"
      assert_includes error.message, "desconhecida"
    end
  end

  def test_validate_rejects_a_resource_record_card_with_an_unknown_category
    # arrange
    with_isolated_resources do
      Class.new(Lucid::Backoffice::Resource) { table :widgets; record_card :age, label: "Age", category: :desconhecida, value: ->(_ctx) { 1 } }

      # act
      error = assert_raises(conflict) { Lucid::Backoffice::Registry.validate! }

      # assert
      assert_includes error.message, "age"
      assert_includes error.message, "desconhecida"
    end
  end

  def test_validate_rejects_a_page_card_with_an_unknown_category
    # arrange
    Lucid::Backoffice.register(:app) do |panel|
      panel.page(:billing, label: "Billing") { |page| page.card(:mrr, label: "MRR", category: :desconhecida, value: ->(_ctx) { 1 }) }
    end

    # act
    error = assert_raises(conflict) { Lucid::Backoffice::Registry.validate! }

    # assert
    assert_includes error.message, "mrr"
    assert_includes error.message, "desconhecida"
  end

  def test_validate_accepts_resource_and_page_cards_with_a_configured_category
    # arrange
    Lucid::Backoffice.register(:app) do |panel|
      panel.page(:billing, label: "Billing") { |page| page.card(:mrr, label: "MRR", category: :contact, value: ->(_ctx) { 1 }) }
    end

    # act
    # assert
    with_isolated_resources do
      Class.new(Lucid::Backoffice::Resource) { table :widgets; card :total, label: "Total", category: :contact, value: ->(_ctx) { 1 }; record_card :age, label: "Age", category: :contact, value: ->(_ctx) { 1 } }
      Lucid::Backoffice::Registry.validate!
    end
  end

  def test_validate_rejects_a_card_with_an_unknown_category_citing_the_card_and_the_category
    # arrange
    Lucid::Backoffice.register(:app) { |panel| panel.card(:mrr, label: "MRR", category: :desconhecida, value: ->(_ctx) { 1 }) }

    # act
    error = assert_raises(conflict) { Lucid::Backoffice::Registry.validate! }

    # assert
    assert_includes error.message, "mrr"
    assert_includes error.message, "desconhecida"
  end

  def test_validate_accepts_a_card_with_a_configured_category
    # arrange
    Lucid::Backoffice.register(:app) { |panel| panel.card(:mrr, label: "MRR", category: :contact, value: ->(_ctx) { 1 }) }

    # act
    # assert
    Lucid::Backoffice::Registry.validate!
  end

  def test_collector_card_rejects_an_invalid_tone_link_and_trend
    # arrange
    # act
    errors = [
      { tone: :sepia },
      { link: { url: "/x" } },
      { trend: true, format: :text }
    ].map do |options|
      assert_raises(conflict) do
        Lucid::Backoffice.register(:app) { |panel| panel.card(:mrr, label: "MRR", value: ->(_ctx) { 1 }, **options) }
      end
    end

    # assert
    assert_equal %w[tone link trend], errors.map { |error| %w[tone link trend].find { error.message.include?(_1) } }
  end

  def test_period_previous_keeps_the_key_and_ends_where_the_current_starts
    # arrange
    current = period

    # act
    previous = current.previous

    # assert
    assert_equal current.key, previous.key
    assert_equal current.range.begin, previous.range.end
  end

  def test_period_previous_has_the_same_duration
    # arrange
    current = Period.new(key: "month", range: Time.utc(2026, 11, 1)..Time.utc(2026, 11, 30))

    # act
    previous = current.previous

    # assert
    assert_equal Time.utc(2026, 11, 1), previous.range.end
    assert_equal Time.utc(2026, 10, 3), previous.range.begin
  end

  def test_context_with_period_returns_a_copy_with_the_new_period
    # arrange
    ctx = context(tenant: :acme, table: "jobs", record: :row)
    other = Period.new(key: "month", range: 30.days.ago..Time.current)

    # act
    copy = ctx.with_period(other)

    # assert
    refute_same ctx, copy
    assert_same other, copy.period
    assert_equal [:acme, "jobs", :row], [copy.tenant, copy.table, copy.record]
    assert_same ctx.period.range, ctx.range
  end

  def test_evaluate_resolves_a_symbol_tone
    # arrange
    card = build(tone: :danger)

    # act
    result = Card.evaluate(card, context)

    # assert
    assert_equal :danger, result.tone
  end

  def test_evaluate_resolves_a_callable_tone_from_the_raw_value
    # arrange
    card = Card.build(:mrr, label: "MRR", value: ->(_ctx) { 3 }, tone: ->(value) { value.zero? ? :neutral : :danger })
    zero = Card.build(:mrr, label: "MRR", value: ->(_ctx) { 0 }, tone: ->(value) { value.zero? ? :neutral : :danger })

    # act
    results = [Card.evaluate(card, context), Card.evaluate(zero, context)]

    # assert
    assert_equal %i[danger neutral], results.map(&:tone)
  end

  def test_evaluate_drops_a_callable_tone_outside_the_theme
    # arrange
    card = Card.build(:mrr, label: "MRR", value: ->(_ctx) { 3 }, tone: ->(_value) { :sepia })

    # act
    result = Card.evaluate(card, context)

    # assert
    assert_nil result.tone
    assert_equal "3", result.display
  end

  def test_evaluate_without_tone_has_no_tone
    # arrange
    # act
    result = Card.evaluate(build, context)

    # assert
    assert_nil result.tone
  end

  def test_evaluate_resolves_a_table_link_as_a_hash
    # arrange
    card = build(link: { table: :jobs, filter: { status: "failed" } })

    # act
    result = Card.evaluate(card, context)

    # assert
    assert_equal({ table: :jobs, filter: { status: "failed" } }, result.href)
  end

  def test_evaluate_resolves_a_string_path_link
    # arrange
    card = build(link: { path: "/backoffice/pages/billing" })

    # act
    result = Card.evaluate(card, context)

    # assert
    assert_equal "/backoffice/pages/billing", result.href
  end

  def test_evaluate_resolves_a_callable_path_link_with_the_context
    # arrange
    card = build(link: { path: ->(ctx) { "/backoffice/pages/#{ctx.key}" } })

    # act
    result = Card.evaluate(card, context)

    # assert
    assert_equal "/backoffice/pages/week", result.href
  end

  def test_evaluate_without_link_has_no_href
    # arrange
    # act
    result = Card.evaluate(build, context)

    # assert
    assert_nil result.href
  end

  def test_evaluate_calls_the_lambda_twice_the_second_time_with_the_previous_period
    # arrange
    periods = []
    card = Card.build(:mrr, label: "MRR", value: ->(ctx) { periods << ctx.period && 1 }, trend: true)
    ctx = context

    # act
    Card.evaluate(card, ctx)

    # assert
    assert_equal 2, periods.size
    assert_same ctx.period, periods.first
    assert_equal ctx.period.previous, periods.last
    assert_equal ctx.period.range.begin, periods.last.range.end
  end

  def test_evaluate_does_not_call_the_lambda_twice_without_trend
    # arrange
    calls = 0
    card = Card.build(:mrr, label: "MRR", value: ->(_ctx) { calls += 1 })

    # act
    Card.evaluate(card, context)

    # assert
    assert_equal 1, calls
  end

  def test_evaluate_trend_is_positive_with_a_plus_sign
    # arrange
    # act
    result = trend_for(40, 28)

    # assert
    assert_equal "40", result.display
    assert_equal "+12", result.trend
  end

  def test_evaluate_trend_is_negative_with_the_unicode_minus
    # arrange
    # act
    result = trend_for(23, 28)

    # assert
    assert_equal "−5", result.trend
  end

  def test_evaluate_trend_is_a_plain_zero_on_a_tie
    # arrange
    # act
    result = trend_for(28, 28)

    # assert
    assert_equal "0", result.trend
  end

  def test_evaluate_trend_uses_the_card_format
    # arrange
    # act
    result = trend_for(1500.5, 1000, format: :currency)

    # assert
    assert_equal "+$500.50", result.trend
  end

  def test_evaluate_without_trend_has_no_trend
    # arrange
    # act
    result = Card.evaluate(build, context)

    # assert
    assert_nil result.trend
  end

  def test_evaluate_masks_a_card_with_a_category_not_revealed
    # arrange
    card = Card.build(:email, label: "Email", value: ->(_ctx) { "zef@x.test" }, category: :contact, tone: :danger, format: :text)
    expected = Lucid::Backoffice::Mask.call(value: "zef@x.test", category: "contact", column_type: :string, revealed: false)

    # act
    result = Card.evaluate(card, context)

    # assert
    assert result.masked
    assert_equal expected, result.display
    refute_includes result.display, "zef@x.test"
    assert_nil result.tone
    assert_nil result.trend
  end

  def test_evaluate_masks_a_long_text_card_without_its_length
    # arrange
    card = Card.build(:bio, label: "Bio", value: ->(_ctx) { "a" * 60 }, category: :contact, format: :text)

    # act
    result = Card.evaluate(card, context)

    # assert
    assert result.masked
    assert_equal Lucid::Backoffice::Mask::TEXT, result.display
    refute_match(/texto|caracteres/, result.display)
  end

  def test_evaluate_masks_a_numeric_card_without_trend
    # arrange
    card = Card.build(:mrr, label: "MRR", value: ->(_ctx) { 40 }, category: :financial, trend: true)

    # act
    result = Card.evaluate(card, context)

    # assert
    assert result.masked
    assert_nil result.trend
    assert_nil result.tone
  end

  def test_evaluate_shows_the_value_when_the_category_is_revealed
    # arrange
    card = Card.build(:email, label: "Email", value: ->(_ctx) { "zef@x.test" }, category: :contact, format: :text)

    # act
    result = Card.evaluate(card, context, revealed: ["contact"])

    # assert
    refute result.masked
    assert_equal "zef@x.test", result.display
  end

  def test_evaluate_keeps_masking_when_another_category_is_revealed
    # arrange
    card = Card.build(:email, label: "Email", value: ->(_ctx) { "zef@x.test" }, category: :contact, format: :text)

    # act
    result = Card.evaluate(card, context, revealed: ["financial"])

    # assert
    assert result.masked
  end

  def test_evaluate_without_category_is_never_masked
    # arrange
    # act
    result = Card.evaluate(build, context)

    # assert
    refute result.masked
  end

  def test_evaluate_shows_the_value_of_a_visible_readable_category_without_a_reveal_flag
    # arrange
    card = Card.build(:email, label: "Email", value: ->(_ctx) { "zef@x.test" }, category: :staff, format: :text)

    # act
    result = Card.evaluate(card, context, revealed: ["staff"])

    # assert
    refute result.masked
    assert_equal "zef@x.test", result.display
  end

  def test_evaluate_masks_a_staff_card_when_it_is_not_visible
    # arrange
    card = Card.build(:email, label: "Email", value: ->(_ctx) { "zef@x.test" }, category: :staff, format: :text)

    # act
    result = Card.evaluate(card, context, revealed: [])

    # assert
    assert result.masked
    refute_includes result.display, "zef@x.test"
  end
end
