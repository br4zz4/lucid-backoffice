require "integration_helper"
require "minitest/mock"

class RequestDiagnosticsIntegrationTest < PanelTest
  SLOW_SQL = "SELECT * FROM students WHERE cpf = '111.222.333-44' AND secret_flag = 7".freeze

  def setup
    super
    Lucid::Backoffice::Resource.reset!
    Lucid::Backoffice::Diagnostics.reset!
    configure_panel(permissions: { 1 => %i[view_dashboard view_diagnostics], 2 => %i[view_dashboard] })
    Lucid::Backoffice.configuration.raise_render_errors = false
  end

  def teardown
    Lucid::Backoffice::Resource.reset!
    Lucid::Backoffice::Diagnostics.reset!
    super
  end

  def development = ActiveSupport::EnvironmentInquirer.new("development")
  def production = ActiveSupport::EnvironmentInquirer.new("production")

  def sql_event(sql, ms: 1, name: "Student Load")
    now = Time.now
    ActiveSupport::Notifications.publish("sql.active_record", now, now + (ms / 1000.0), SecureRandom.hex(4), { sql: sql, name: name })
  end

  def declare_problem_cards
    Lucid::Backoffice.register(:app) do |panel|
      panel.card(:mrr, label: "MRR", value: lambda { |_ctx|
        sql_event(SLOW_SQL, ms: 350)
        8.times { |i| sql_event("SELECT * FROM guardians WHERE id = #{i}") }
        1
      })
      panel.card(:flaky, label: "Flaky", value: ->(_ctx) { raise "boom segredo-da-mensagem" })
    end
  end

  def button = dom.at_css("button[data-lb-diagnostics-open]")
  def dialog = dom.at_css("dialog.lb-diagnostics")
  def dialog_text = dialog.text.squish
  def tabs = dialog.css("[role=tab]")
  def items = dialog.css("[id^='lb-diagnostic-']")

  def fetch_dashboard(env: nil, as_operator: 1)
    if env
      Rails.stub(:env, env) { get "/backoffice", headers: as(as_operator) }
    else
      get "/backoffice", headers: as(as_operator)
    end
  end
end

class RequestDiagnosticsDevelopmentTest < RequestDiagnosticsIntegrationTest
  def test_button_counts_the_problems_of_the_page
    # arrange
    declare_problem_cards

    # act
    fetch_dashboard(env: development)

    # assert
    assert_response :ok
    assert_match(/\b3\b/, button.text.squish)
  end

  def test_button_counts_configuration_problems_too
    # arrange
    declare_problem_cards
    Class.new(Lucid::Backoffice::Resource) do
      table :students
      columns :emial
    end

    # act
    fetch_dashboard(env: development)

    # assert
    assert_match(/\b4\b/, button.text.squish)
  end

  def test_button_and_dialog_are_the_last_things_in_the_body
    # arrange
    declare_problem_cards

    # act
    fetch_dashboard(env: development)

    # assert
    body_children = dom.at_css("body").element_children
    assert_equal "dialog", body_children.last.name
    assert_equal "button", body_children[-2].name
    assert body_children.last.matches?("dialog.lb-diagnostics")
    assert body_children[-2].matches?("[data-lb-diagnostics-open]")
  end

  def test_dialog_has_the_configuration_and_this_page_tabs
    # arrange
    declare_problem_cards

    # act
    fetch_dashboard(env: development)

    # assert
    assert_equal [I18n.t("lucid_backoffice.diagnostics.configuration"), I18n.t("lucid_backoffice.diagnostics.this_page")], tabs.map { _1.text.squish }
    assert_equal 1, tabs.count { _1["aria-selected"] == "true" }
    assert(tabs.all? { _1.name == "button" })
  end

  def test_this_page_lists_the_slow_query_with_full_sql_and_duration
    # arrange
    declare_problem_cards

    # act
    fetch_dashboard(env: development)

    # assert
    assert_includes dialog_text, SLOW_SQL
    assert_match(/350\s*ms/, dialog_text)
  end

  def test_this_page_lists_the_repetition_with_its_origin
    # arrange
    declare_problem_cards

    # act
    fetch_dashboard(env: development)

    # assert
    assert_includes dialog_text, "×8"
    assert_includes dialog_text, "card :mrr"
  end

  def test_this_page_lists_the_card_failure_with_message
    # arrange
    declare_problem_cards

    # act
    fetch_dashboard(env: development)

    # assert
    item = dialog.at_css("#lb-diagnostic-card-flaky")
    assert item, "expected #lb-diagnostic-card-flaky"
    assert_includes item.text, "boom segredo-da-mensagem"
    assert_includes item.text, "RuntimeError"
  end

  def test_failing_card_links_to_its_dialog_item
    # arrange
    declare_problem_cards

    # act
    fetch_dashboard(env: development)

    # assert
    failing = dom.at_css(".lb-card[data-lb-diagnostic='card-flaky']")
    assert failing
    assert_includes failing["class"].split, "lb-card-error"
    assert_nil dom.at_css(".lb-card[data-lb-diagnostic='card-mrr']")
    assert dialog.at_css("#lb-diagnostic-card-flaky")
  end

  def test_card_whose_partial_raises_links_to_its_dialog_item
    # arrange
    Lucid::Backoffice.register(:app) do |panel|
      panel.card(:boom, label: "Boom", partial: "backoffice/cards/boom")
      panel.card(:fine, label: "Fine", value: ->(_ctx) { 5 })
    end

    # act
    fetch_dashboard(env: development)

    # assert
    assert_response :ok
    failing = dom.at_css(".lb-card[data-lb-diagnostic='card-boom']")
    assert failing
    assert_includes failing["class"].split, "lb-card-error"
    assert_nil dom.at_css(".lb-card[data-lb-diagnostic='card-fine']")
    assert dialog.at_css("#lb-diagnostic-card-boom")
  end

  def test_failing_section_links_to_its_dialog_item
    # arrange
    Lucid::Backoffice.register(:app) do |panel|
      panel.page(:billing, label: "Billing", permission: :view_dashboard) { |page| page.section(:boom, partial: "backoffice/sections/boom") }
    end

    # act
    Rails.stub(:env, development) { get "/backoffice/pages/billing", headers: as(1) }

    # assert
    assert dom.at_css("section.lb-section-error[data-lb-diagnostic='section-boom']")
    assert dialog.at_css("#lb-diagnostic-section-boom")
  end

  def test_invalid_tone_becomes_a_problem_with_the_card_origin
    # arrange
    Lucid::Backoffice.register(:app) do |panel|
      panel.card(:tinted, label: "Tinted", value: ->(_ctx) { 3 }, tone: ->(_value) { :sepia })
    end

    # act
    fetch_dashboard(env: development)

    # assert
    assert_match(/\b1\b/, button.text.squish)
    assert_includes dialog_text, "card :tinted"
    assert_includes dialog_text, "sepia"
  end

  def test_page_without_problems_has_no_button_nor_dialog
    # arrange
    Lucid::Backoffice.register(:app) { |panel| panel.card(:fine, label: "Fine", value: ->(_ctx) { 1 }) }

    # act
    fetch_dashboard(env: development)

    # assert
    assert_nil button
    assert_nil dialog
  end

  def test_query_excess_shows_the_total_and_the_most_repeated_fingerprint
    # arrange
    Lucid::Backoffice.configuration.query_count_threshold = 50
    Lucid::Backoffice.register(:app) do |panel|
      panel.card(:busy, label: "Busy", value: lambda { |_ctx|
        80.times { |i| sql_event("SELECT * FROM widgets WHERE id = #{i}") }
        7.times { |i| sql_event("SELECT * FROM gadgets WHERE id = #{i}") }
        1
      })
    end

    # act
    fetch_dashboard(env: development)

    # assert
    assert_match(/\b(8[7-9]|9\d) queries\b/, dialog_text)
    assert_includes dialog_text, "SELECT * FROM widgets WHERE id = ?"
    assert_match(/\b80\b/, dialog_text)
  end

  def test_operator_without_the_permission_still_sees_it_in_development
    # arrange
    declare_problem_cards

    # act
    fetch_dashboard(env: development, as_operator: 2)

    # assert
    assert button
    assert dialog
  end
end

class RequestDiagnosticsRedactionTest < RequestDiagnosticsIntegrationTest
  def setup
    super
    Lucid::Backoffice.configuration.diagnostics = -> { true }
  end

  def test_query_shows_only_the_fingerprint
    # arrange
    declare_problem_cards

    # act
    fetch_dashboard(env: production)

    # assert
    assert button
    assert_includes dialog_text, "SELECT * FROM students WHERE cpf = ? AND secret_flag = ?"
    refute_includes dialog_text, "111.222.333-44"
    refute_includes response.body.sub(%r{<script.*?</script>}m, ""), "111.222.333-44"
  end

  def test_card_failure_shows_class_and_location_without_the_message
    # arrange
    declare_problem_cards

    # act
    fetch_dashboard(env: production)

    # assert
    item = dialog.at_css("#lb-diagnostic-card-flaky")
    assert item, "expected #lb-diagnostic-card-flaky"
    assert_includes item.text, "RuntimeError"
    assert_includes item.text, "diagnostics_test.rb:"
    refute_includes response.body, "segredo-da-mensagem"
  end

  def test_card_failure_marker_is_present_on_the_card
    # arrange
    declare_problem_cards

    # act
    fetch_dashboard(env: production)

    # assert
    assert dom.at_css(".lb-card[data-lb-diagnostic='card-flaky']")
  end

  def test_operator_without_view_diagnostics_sees_no_button_nor_dialog
    # arrange
    declare_problem_cards

    # act
    fetch_dashboard(env: production, as_operator: 2)

    # assert
    assert_response :ok
    assert_nil button
    assert_nil dialog
    refute_includes response.body, "lb-diagnostic-card-flaky"
    assert_nil dom.at_css("[data-lb-diagnostic]")
  end
end

class RequestDiagnosticsDisabledTest < RequestDiagnosticsIntegrationTest
  def test_nothing_is_rendered_in_production_with_the_default
    # arrange
    declare_problem_cards

    # act
    fetch_dashboard(env: production)

    # assert
    assert_response :ok
    assert_nil button
    assert_nil dialog
    assert_nil dom.at_css("[data-lb-diagnostic]")
  end

  def test_no_sql_subscriber_is_registered_by_the_gem
    # arrange
    declare_problem_cards
    subscribed = []
    subscribe_spy = lambda do |*args, &block|
      subscribed << args
      block&.call
    end

    # act
    ActiveSupport::Notifications.stub(:subscribed, ->(*args, &block) { subscribe_spy.call(*args, &block) }) do
      fetch_dashboard(env: production)
    end

    # assert
    assert_empty(subscribed.select { |args| args.any? { _1.to_s.include?("sql.active_record") } })
  end

  def test_no_sql_subscribe_call_happens_during_the_request
    # arrange
    declare_problem_cards
    calls = []

    # act
    ActiveSupport::Notifications.stub(:subscribe, ->(*args, &block) { calls << args }) do
      fetch_dashboard(env: production)
    end

    # assert
    assert_empty(calls.select { |args| args.any? { _1.to_s.include?("sql.active_record") } })
  end
end

class RequestDiagnosticEventsTest < RequestDiagnosticsIntegrationTest
  def capture_events
    events = []
    handle = ActiveSupport::Notifications.subscribe("diagnostic.lucid_backoffice") { |*args| events << args.last }
    yield
    events
  ensure
    ActiveSupport::Notifications.unsubscribe(handle)
  end

  def slow_card
    Lucid::Backoffice.register(:app) do |panel|
      panel.card(:mrr, label: "MRR", value: lambda { |_ctx|
        sql_event(SLOW_SQL, ms: 350)
        1
      })
    end
  end

  def test_no_event_by_default
    # arrange
    slow_card

    # act
    events = capture_events { fetch_dashboard(env: development) }

    # assert
    assert_empty events
  end

  def test_event_per_problem_when_the_app_enables_them
    # arrange
    slow_card
    Lucid::Backoffice.configuration.diagnostic_events = true

    # act
    events = capture_events { fetch_dashboard(env: development) }

    # assert
    assert_equal 1, events.size
    payload = events.first
    assert_equal :slow, payload[:kind]
    assert_equal "card :mrr", payload[:origin]
    assert_equal "SELECT * FROM students WHERE cpf = ? AND secret_flag = ?", payload[:fingerprint]
    assert_in_delta 350, payload[:duration_ms], 1
    assert_equal "dashboard#show", payload[:controller]
    [:count, :table, :page].each { |key| assert payload.key?(key), "missing #{key}" }
  end

  def test_events_work_with_diagnostics_off_and_never_carry_values_or_messages
    # arrange
    Lucid::Backoffice.register(:app) do |panel|
      panel.card(:mrr, label: "MRR", value: lambda { |_ctx|
        sql_event(SLOW_SQL, ms: 350)
        1
      })
      panel.card(:flaky, label: "Flaky", value: ->(_ctx) { raise "boom segredo-da-mensagem" })
    end
    Lucid::Backoffice.configuration.diagnostic_events = true

    # act
    events = capture_events { fetch_dashboard(env: production) }

    # assert
    assert_equal %i[render_error slow], events.map { _1[:kind] }.sort
    assert_nil button
    assert_nil dialog
    dumped = events.map(&:inspect).join
    refute_includes dumped, "111.222.333-44"
    refute_includes dumped, "segredo-da-mensagem"
    refute(events.any? { _1.key?(:sql) || _1.key?(:message) })
  end
end
