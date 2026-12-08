require "integration_helper"
require "action_helper"

class ActionTenancy < FakeTenancy
  def self.log = (@log ||= [])

  def with(tenant)
    self.class.log << "enter #{tenant&.code}"
    yield
  ensure
    self.class.log << "exit #{tenant&.code}"
  end
end

class Lesson < ActiveRecord::Base; end

class SchemaTenancy < FakeTenancy
  def with(tenant)
    connection = ActiveRecord::Base.lease_connection
    previous = connection.schema_search_path
    connection.schema_search_path = schema_for(tenant)
    yield
  ensure
    connection.schema_search_path = previous
  end
end

class ActionsIntegrationTest < PanelTest
  ACTIONS = "/backoffice/actions".freeze
  REASON = "investigar chamado 123".freeze
  OPERATOR = { 1 => %i[run_action browse view_dashboard view_tenant], 2 => %i[browse view_dashboard view_tenant] }.freeze
  REVEALING_OPERATOR = { 1 => %i[run_action reveal browse view_dashboard view_tenant], 2 => OPERATOR.fetch(2) }.freeze
  DEFAULT_CATEGORY_REVEAL = "contact".freeze

  def setup
    super
    Lucid::Backoffice::Action.reset!
    Account.delete_all
    ActionTenancy.log.clear
  end

  def teardown
    Lucid::Backoffice::Action.reset!
    Account.delete_all
    super
  end

  def configure_actions(permissions: OPERATOR, tenancy: nil)
    path = write_yaml(ActionTest::CLASSIFICATION)
    configure_panel(permissions: permissions, tenancy: tenancy) { |config| config.classification_path = path }
  end

  def define_action(name = "ChangeUserRole", &body)
    klass = Class.new(Lucid::Backoffice::Action)
    klass.define_singleton_method(:name) { name }
    klass.class_eval(&body)
    klass
  end

  def role_action(name = "ChangeUserRole", &extra)
    define_action(name) do
      on :accounts
      label "Corrigir papel"
      field :role, :select, choices: -> { %w[teacher coordinator director] }
      perform { record.update!(role: role) }
      class_eval(&extra) if extra
    end
  end

  def create_account(**attributes)
    Account.create!({ role: "teacher", nickname: "Mia", level: 1 }.merge(attributes))
  end

  def snapshot_value = dom.at_css("input[name=snapshot]")&.[]("value")
  def alert_text = dom.at_css(".lb-flash-error")&.text.to_s
  def preview_section = dom.at_css("section.lb-section")
  def disabled_action = dom.at_css(".lb-action span.lb-button[aria-disabled=true]")
  def disabled_pair = [disabled_action.text.strip, disabled_action["title"]]
  def direct_buttons = dom.css(".lb-actions a.lb-button").reject { |node| node.ancestors("details").any? }
  def menu_items = dom.css("details.lb-menu .lb-menu-list > *")
  def execute_button = dom.at_css("input[type=submit][data-lb-submit]")
  def confirm_dialog = dom.at_css("form[data-lb-action-form] dialog[data-lb-confirm-dialog]")
  def dialog_submit = confirm_dialog&.at_css("[data-lb-submit].lb-button-danger")
  def danger_role_preview
    configure_actions
    role_action { danger :high }
    account = create_account
    open_preview("change_user_role", { record_id: account.id, fields: { role: "coordinator" } })
    account
  end

  def open_preview(key, params, operator: 1)
    get "#{ACTIONS}/#{key}/new", params: params, headers: as(operator)
  end

  def submit_action(key, params, operator: 1)
    post "#{ACTIONS}/#{key}", params: params, headers: as(operator)
  end

  def role_preview(account, role: "coordinator", key: "change_user_role", unlocked: nil)
    params = { record_id: account.id, fields: { role: role } }
    params[:unlocked] = unlocked if unlocked
    open_preview(key, params)
    snapshot_value
  end

  def role_submission(account, snapshot, role: "coordinator", unlocked: nil, **overrides)
    params = { record_id: account.id, fields: { role: role }, snapshot: snapshot, reason: REASON }
    params[:unlocked] = unlocked if unlocked
    params.merge(overrides)
  end

  def action_events = events("backoffice.action.change_user_role")

  def grant_contact_reveal
    Lucid::Backoffice::Reveal.create!(operator_type: "PanelOperator", operator_id: 1, tenant_identifier: Lucid::Backoffice::Reveal.tenant_identifier(nil),
                                      category: DEFAULT_CATEGORY_REVEAL, reason: REASON, expires_at: 1.hour.from_now)
  end

  def valid_field_values
    { title: "t", body: "b", qty: "5", flag: "1", due: "2026-01-02", kind: "x", owner: "3", custom: "c" }
  end

  def everything_action
    define_action("Everything") do
      on :global
      field :title, :string
      field :body, :text
      field :qty, :integer
      field :flag, :boolean, required: false
      field :due, :date
      field :kind, :select, choices: -> { Account.order(:id).pluck(:role) }
      field :owner, :record, of: :accounts
      field :custom, :string, partial: "test_fields/custom"
      perform { nil }
    end
  end

  def test_new_shows_the_field_filled_with_the_current_value
    # arrange
    configure_actions
    define_action("ChangeNickname") do
      on :accounts
      field :nickname, :select, choices: -> { %w[Mia Zoe] }
      perform { record.update!(nickname: nickname) }
    end
    account = create_account(nickname: "Mia")

    # act
    open_preview("change_nickname", { record_id: account.id })

    # assert
    assert_response :ok
    assert_equal "Mia", dom.at_css("select[name='fields[nickname]'] option[selected]")["value"]
  end

  def test_new_renders_the_field_label_declared_with_label
    # arrange
    configure_actions
    define_action("SendNotice") do
      on :global
      field :email, :string, label: "E-mail"
      perform { nil }
    end

    # act
    open_preview("send_notice", {})
    label = dom.at_css("label[for=fields_email]")

    # assert
    assert_response :ok
    assert_equal "E-mail", label.text.strip
  end

  def test_new_shows_no_preview_until_values_are_submitted
    # arrange
    configure_actions
    role_action
    account = create_account(role: "teacher")

    # act
    open_preview("change_user_role", { record_id: account.id })

    # assert
    assert_nil snapshot_value
    assert_nil preview_section
    assert_nil execute_button
  end

  def test_preview_post_renders_the_same_page_as_get_new
    # arrange
    configure_actions
    role_action
    account = create_account
    params = { record_id: account.id, fields: { role: "coordinator" } }
    open_preview("change_user_role", params)
    from_get = [dom.at_css("form.lb-action-form").css("input[name]").map { |node| node["name"] }.sort, preview_section.text.squish]

    # act
    post "#{ACTIONS}/change_user_role/preview", params: params, headers: as(1)

    # assert
    assert_response :ok
    assert_equal from_get, [dom.at_css("form.lb-action-form").css("input[name]").map { |node| node["name"] }.sort, preview_section.text.squish]
    assert_predicate snapshot_value, :present?
  end

  def test_preview_post_without_the_permission_is_403
    # arrange
    configure_actions
    role_action
    account = create_account

    # act
    post "#{ACTIONS}/change_user_role/preview", params: { record_id: account.id, fields: { role: "coordinator" } }, headers: as(2)

    # assert
    assert_response :forbidden
  end

  def test_action_form_is_a_post_to_preview_with_no_manual_token_field
    # arrange
    configure_actions
    role_action
    account = create_account

    # act
    open_preview("change_user_role", { record_id: account.id })
    form = dom.at_css("form.lb-action-form")

    # assert
    assert_equal "post", form["method"].downcase
    assert form["action"].end_with?("/actions/change_user_role/preview")
    assert_empty form.css("input[name=authenticity_token]")
  end

  def test_new_with_values_shows_the_masked_preview
    # arrange
    configure_actions
    role_action
    account = create_account(role: "teacher")

    # act
    open_preview("change_user_role", { record_id: account.id, fields: { role: "coordinator" } })

    # assert
    assert_response :ok
    text = preview_section.text
    assert_includes text, MASKED
    refute_includes text, "teacher"
    refute_includes text, "coordinator"
  end

  def test_new_locks_a_field_over_a_masked_column_without_leaking_the_value
    # arrange
    configure_actions
    role_action
    account = create_account(role: "teacher")

    # act
    open_preview("change_user_role", { record_id: account.id })

    # assert
    assert_response :ok
    locked = dom.at_css("input#fields_role")
    refute_includes response.body, "teacher"
    assert_equal [MASKED, "disabled", nil], [locked["value"], locked["disabled"], locked["name"]]
    assert_nil dom.at_css("select[name='fields[role]']")
  end

  def test_new_keeps_the_field_locked_when_the_category_is_revealed
    # arrange
    configure_actions
    role_action
    account = create_account(role: "teacher")
    grant_contact_reveal

    # act
    open_preview("change_user_role", { record_id: account.id })

    # assert
    locked = dom.at_css("input#fields_role")
    refute_includes response.body, "teacher"
    assert_equal [MASKED, "disabled", nil], [locked["value"], locked["disabled"], locked["name"]]
    assert_nil dom.css("select[name='fields[role]']").find { |node| node.ancestors("template").none? }
  end

  def test_post_discards_the_value_sent_for_a_locked_field
    # arrange
    configure_actions
    role_action
    account = create_account(role: "teacher")
    snapshot = role_preview(account, role: "teacher")

    # act
    submit_action("change_user_role", role_submission(account, snapshot, role: "coordinator"))

    # assert
    assert_equal "teacher", account.reload.role
  end

  def test_new_with_values_reveals_the_preview_when_the_category_was_revealed_and_the_field_unlocked
    # arrange
    configure_actions(permissions: REVEALING_OPERATOR)
    role_action
    account = create_account(role: "teacher")
    grant_contact_reveal

    # act
    open_preview("change_user_role", { record_id: account.id, fields: { role: "coordinator" }, unlocked: %w[role] })

    # assert
    assert_includes preview_section.text, "teacher"
    assert_includes preview_section.text, "coordinator"
  end

  def configure_three_categories
    path = write_yaml("accounts:\n  role: contact\n  nickname: documents\n  level: public\n")
    configure_panel(permissions: OPERATOR) { |config| config.classification_path = path }
  end

  def mixed_preview_action
    role_action do
      preview do |p|
        p.change(record, :role, to: "coordinator")
        p.change(record, :nickname, to: "Zoe")
        p.change(record, :level, to: 2)
      end
    end
  end

  def preview_spans
    dom.css("section.lb-section p").to_h { |line| [line.at_css("strong").text.split.last, line.css("span.lb-value")] }
  end

  def test_preview_marks_revealed_values_and_masks_the_rest_by_their_real_state
    # arrange
    configure_three_categories
    grant_contact_reveal
    mixed_preview_action
    account = create_account(role: "teacher", nickname: "Mia", level: 1)

    # act
    open_preview("change_user_role", { record_id: account.id, fields: { role: "coordinator" } })
    spans = preview_spans

    # assert
    assert_equal 2, spans["role"].size
    assert spans["role"].all? { |span| span.key?("data-lb-revealed") && !span["class"].split.include?("lb-masked") }
    assert_equal 2, spans["nickname"].size
    assert spans["nickname"].all? { |span| span["class"].split.include?("lb-masked") && !span.key?("data-lb-revealed") }
    assert_equal 2, spans["level"].size
    assert spans["level"].all? { |span| !span["class"].split.include?("lb-masked") && !span.key?("data-lb-revealed") }
  end

  def test_preview_without_a_reveal_has_no_revealed_marks
    # arrange
    configure_three_categories
    mixed_preview_action
    account = create_account(role: "teacher", nickname: "Mia", level: 1)

    # act
    open_preview("change_user_role", { record_id: account.id, fields: { role: "coordinator" } })
    spans = preview_spans

    # assert
    assert_empty preview_section.css("[data-lb-revealed]")
    assert spans["role"].all? { |span| span["class"].split.include?("lb-masked") }
    assert spans["level"].none? { |span| span["class"].split.include?("lb-masked") }
  end

  def test_new_with_values_carries_the_snapshot_in_a_hidden_field
    # arrange
    configure_actions
    role_action
    account = create_account

    # act
    open_preview("change_user_role", { record_id: account.id, fields: { role: "coordinator" } })

    # assert
    assert_match(/\A\h{64}\z/, snapshot_value)
    assert_equal "hidden", dom.at_css("input[name=snapshot]")["type"]
  end

  def test_new_with_values_renders_execute_disabled_until_a_reason
    # arrange
    configure_actions
    role_action
    account = create_account

    # act
    open_preview("change_user_role", { record_id: account.id, fields: { role: "coordinator" } })

    # assert
    assert_equal "disabled", execute_button["disabled"]
    reason = dom.at_css("input[name=reason]")
    assert_equal ["required", Lucid::Backoffice.configuration.reveal_reason_min.to_s], [reason["required"], reason["minlength"]]
  end

  def test_preview_has_no_reason_field_and_execute_is_enabled_when_reason_is_disabled
    # arrange
    configure_actions
    Lucid::Backoffice.configuration.require_reason = false
    role_action
    account = create_account

    # act
    open_preview("change_user_role", { record_id: account.id, fields: { role: "coordinator" } })

    # assert
    assert_response :ok
    assert_empty dom.css("input[name=reason], textarea[name=reason], [data-lb-reason]")
    refute execute_button.key?("disabled")
  end

  def test_preview_without_reason_keeps_the_danger_confirmation_required_and_execute_disabled
    # arrange
    configure_actions
    Lucid::Backoffice.configuration.require_reason = false
    role_action { danger :high }
    account = create_account

    # act
    open_preview("change_user_role", { record_id: account.id, fields: { role: "coordinator" } })

    # assert
    assert_empty dom.css("input[name=reason]")
    assert dom.at_css("dialog[data-lb-confirm-dialog] input[name=confirmation][data-lb-confirmation]")
    assert_equal "disabled", dialog_submit["disabled"]
  end

  def test_require_reason_shows_the_reason_field_when_config_waives_it
    # arrange
    configure_actions
    Lucid::Backoffice.configuration.require_reason = false
    role_action { require_reason }
    account = create_account

    # act
    open_preview("change_user_role", { record_id: account.id, fields: { role: "coordinator" } })

    # assert
    reason = dom.at_css("input[name=reason]")
    assert_equal ["required", Lucid::Backoffice.configuration.reveal_reason_min.to_s], [reason["required"], reason["minlength"]]
    assert_equal "disabled", execute_button["disabled"]
  end

  def test_action_without_require_reason_keeps_the_field_hidden_when_config_waives_it
    # arrange
    configure_actions
    Lucid::Backoffice.configuration.require_reason = false
    role_action
    account = create_account

    # act
    open_preview("change_user_role", { record_id: account.id, fields: { role: "coordinator" } })

    # assert
    assert_empty dom.css("input[name=reason]")
  end

  def test_post_without_the_reason_param_runs_and_records_reason_disabled
    # arrange
    configure_actions
    Lucid::Backoffice.configuration.require_reason = false
    role_action
    account = create_account(role: "teacher")
    snapshot = role_preview(account)

    # act
    submit_action("change_user_role", role_submission(account, snapshot).except(:reason))

    # assert
    assert_response :redirect
    event = action_events.sole
    assert_equal ["ok", "reason disabled"], [event.outcome, event.reason]
  end

  def test_only_action_disabled_hides_the_field_for_an_action_and_keeps_it_for_the_default_kind
    # arrange
    configure_actions
    Lucid::Backoffice.configuration.require_reason = { reveal: false }
    role_action
    account = create_account

    # act
    open_preview("change_user_role", { record_id: account.id, fields: { role: "coordinator" } })

    # assert
    reason = dom.at_css("input[name=reason]")
    assert_equal ["required", Lucid::Backoffice.configuration.reveal_reason_min.to_s], [reason["required"], reason["minlength"]]
    assert_equal "disabled", execute_button["disabled"]
  end

  def test_action_following_impersonation_keeps_the_reason_field_required_when_action_is_disabled
    # arrange
    configure_actions
    Lucid::Backoffice.configuration.require_reason = { action: false }
    role_action { reason_kind :impersonation }
    account = create_account

    # act
    open_preview("change_user_role", { record_id: account.id, fields: { role: "coordinator" } })

    # assert
    reason = dom.at_css("input[name=reason]")
    assert reason
    assert_equal ["required", Lucid::Backoffice.configuration.reveal_reason_min.to_s], [reason["required"], reason["minlength"]]
  end

  def test_action_following_impersonation_hides_the_field_when_impersonation_is_disabled
    # arrange
    configure_actions
    Lucid::Backoffice.configuration.require_reason = { impersonation: false }
    role_action { reason_kind :impersonation }
    account = create_account

    # act
    open_preview("change_user_role", { record_id: account.id, fields: { role: "coordinator" } })

    # assert
    assert_empty dom.css("input[name=reason]")
    refute execute_button.key?("disabled")
  end

  def test_js_asset_tolerates_an_action_form_without_the_reason_field
    # arrange
    source = File.read(File.expand_path("../../app/assets/lucid_backoffice.js", __dir__))

    # act
    start = source.index("data-lb-action-form")

    # assert
    assert start
    assert_includes source[start..], "data-lb-confirmation"
    assert_match(/if \(!reason\b/, source)
  end

  def test_post_without_or_with_short_reason_is_rejected_and_writes_nothing
    # arrange
    configure_actions
    role_action
    account = create_account(role: "teacher")
    snapshot = role_preview(account)

    # act
    statuses = ["", "curto"].map do |reason|
      submit_action("change_user_role", role_submission(account, snapshot, reason: reason))
      [response.status, alert_text.include?("reason")]
    end

    # assert
    assert_equal [[422, true]] * 2, statuses
    assert_equal "teacher", account.reload.role
    assert_empty action_events
  end

  def test_post_with_reason_and_matching_snapshot_writes_and_records_the_event
    # arrange
    configure_actions(permissions: REVEALING_OPERATOR)
    grant_contact_reveal
    role_action
    account = create_account(role: "teacher")
    snapshot = role_preview(account, unlocked: %w[role])

    # act
    submit_action("change_user_role", role_submission(account, snapshot, unlocked: %w[role]))

    # assert
    assert_response :redirect
    assert_equal "coordinator", account.reload.role
    event = action_events.sole
    assert_equal ["ok", REASON, "PanelOperator", 1], [event.outcome, event.reason, event.actor_type, event.actor_id]
  end

  def test_post_success_redirects_with_the_default_notice
    # arrange
    configure_actions
    role_action
    account = create_account
    snapshot = role_preview(account)

    # act
    submit_action("change_user_role", role_submission(account, snapshot))

    # assert
    assert_response :redirect
    assert_equal I18n.t("lucid_backoffice.action_done"), flash[:notice]
  end

  def test_post_success_redirects_with_the_result_notice
    # arrange
    configure_actions
    role_action { result { notice "3 migrations aplicadas" } }
    account = create_account
    snapshot = role_preview(account)

    # act
    submit_action("change_user_role", role_submission(account, snapshot))

    # assert
    assert_response :redirect
    assert_equal "3 migrations aplicadas", flash[:notice]
  end

  def test_post_success_with_redirect_to_goes_to_the_url_with_the_notice
    # arrange
    configure_actions(permissions: REVEALING_OPERATOR)
    grant_contact_reveal
    role_action do
      result { notice "feito" }
      redirect_to { |_value| "/backoffice/records/destino" }
    end
    account = create_account
    snapshot = role_preview(account, unlocked: %w[role])

    # act
    submit_action("change_user_role", role_submission(account, snapshot, unlocked: %w[role]))

    # assert
    assert_redirected_to "/backoffice/records/destino"
    assert_equal "feito", flash[:notice]
    assert_equal "coordinator", account.reload.role
  end

  def test_post_success_with_redirect_to_another_host_is_followed
    # arrange
    configure_actions
    role_action { redirect_to { |_value| "https://escola-alfa.example.test/painel" } }
    account = create_account
    snapshot = role_preview(account)

    # act
    submit_action("change_user_role", role_submission(account, snapshot))

    # assert
    assert_redirected_to "https://escola-alfa.example.test/painel"
    assert_equal I18n.t("lucid_backoffice.action_done"), flash[:notice]
  end

  def test_post_success_redirect_uses_the_value_returned_by_perform
    # arrange
    configure_actions
    role_action do
      perform { { slug: "beta", id: record.id } }
      redirect_to { |value| "https://#{value[:slug]}.example.test/accounts/#{value[:id]}" }
    end
    account = create_account
    snapshot = role_preview(account)

    # act
    submit_action("change_user_role", role_submission(account, snapshot))

    # assert
    assert_redirected_to "https://beta.example.test/accounts/#{account.id}"
  end

  def test_post_success_without_redirect_to_goes_back_to_the_referer
    # arrange
    configure_actions
    role_action
    account = create_account
    snapshot = role_preview(account)

    # act
    post "#{ACTIONS}/change_user_role", params: role_submission(account, snapshot),
                                        headers: as(1).merge("Referer" => "http://www.example.com/backoffice/somewhere")

    # assert
    assert_redirected_to "http://www.example.com/backoffice/somewhere"
  end

  def test_post_failure_does_not_redirect_even_with_redirect_to
    # arrange
    configure_actions
    failure = Struct.new(:type) { def failure? = true }
    role_action do
      perform { failure.new(:remote_down) }
      redirect_to { |_value| "https://escola-alfa.example.test/painel" }
    end
    account = create_account
    snapshot = role_preview(account)

    # act
    submit_action("change_user_role", role_submission(account, snapshot))

    # assert
    assert_response :unprocessable_entity
    refute_predicate response, :redirect?
    assert_predicate alert_text, :present?
    assert_predicate dom.at_css("form"), :present?
  end

  def test_post_after_the_state_changed_is_stale_and_writes_nothing
    # arrange
    configure_actions
    role_action
    account = create_account(role: "teacher")
    snapshot = role_preview(account)
    account.update_column(:role, "director")

    # act
    submit_action("change_user_role", role_submission(account, snapshot))

    # assert
    assert_response :unprocessable_entity
    assert_equal I18n.t("lucid_backoffice.action_stale"), alert_text
    assert_equal "director", account.reload.role
    assert_empty action_events
  end

  def test_operator_without_the_permission_gets_403_on_get_and_post
    # arrange
    configure_actions
    role_action
    account = create_account(role: "teacher")

    # act
    get "#{ACTIONS}/change_user_role/new", params: { record_id: account.id, fields: { role: "coordinator" } }, headers: as(2)
    get_status = response.status
    submit_action("change_user_role", role_submission(account, "x"), operator: 2)

    # assert
    assert_equal 403, get_status
    assert_response :forbidden
    assert_equal "teacher", account.reload.role
    assert_empty action_events
  end

  def test_action_with_its_own_permission_requires_it
    # arrange
    configure_actions(permissions: { 1 => %i[run_action], 2 => %i[repair] })
    role_action { permission :repair }
    account = create_account

    # act
    open_preview("change_user_role", { record_id: account.id }, operator: 1)
    without = response.status
    open_preview("change_user_role", { record_id: account.id }, operator: 2)

    # assert
    assert_equal 403, without
    assert_response :ok
  end

  def test_unavailable_action_shows_the_explanation_instead_of_the_form
    # arrange
    configure_actions
    role_action { unavailable "Escola ficaria sem owner", if: -> { record.last_owner? } }
    account = create_account(role: "owner")

    # act
    open_preview("change_user_role", { record_id: account.id, fields: { role: "coordinator" } })

    # assert
    assert_response :ok
    assert_includes dom.at_css(".lb-flash-warn").text, "Escola ficaria sem owner"
    assert_nil snapshot_value
    assert_nil execute_button
  end

  def test_direct_post_to_an_unavailable_action_is_refused
    # arrange
    configure_actions
    role_action { unavailable "Escola ficaria sem owner", if: -> { record.last_owner? } }
    account = create_account(role: "owner")

    # act
    submit_action("change_user_role", role_submission(account, "qualquer"))

    # assert
    assert_response :unprocessable_entity
    assert_includes response.body, "Escola ficaria sem owner"
    assert_equal "owner", account.reload.role
    assert_empty action_events
  end

  def test_danger_high_shows_the_confirmation_with_the_expected_identifier
    # arrange
    configure_actions
    role_action { danger :high }
    account = create_account

    # act
    open_preview("change_user_role", { record_id: account.id, fields: { role: "coordinator" } })

    # assert
    assert_equal account.id.to_s, dom.at_css("form[data-lb-action-form]")["data-lb-expected"]
    assert dom.at_css("dialog[data-lb-confirm-dialog] input[name=confirmation][data-lb-confirmation]")
  end

  def test_danger_normal_has_no_confirmation_field
    # arrange
    configure_actions
    role_action
    account = create_account

    # act
    open_preview("change_user_role", { record_id: account.id, fields: { role: "coordinator" } })

    # assert
    assert_nil dom.at_css("input[name=confirmation]")
  end

  def test_danger_high_with_a_wrong_confirmation_is_refused
    # arrange
    configure_actions
    role_action { danger :high }
    account = create_account(role: "teacher")
    snapshot = role_preview(account)

    # act
    submit_action("change_user_role", role_submission(account, snapshot, confirmation: "999999"))

    # assert
    assert_response :unprocessable_entity
    assert_includes alert_text, "confirmation"
    assert_equal "teacher", account.reload.role
    assert_empty action_events
  end

  def test_danger_high_without_a_confirmation_is_refused
    # arrange
    configure_actions
    role_action { danger :high }
    account = create_account(role: "teacher")
    snapshot = role_preview(account)

    # act
    submit_action("change_user_role", role_submission(account, snapshot))

    # assert
    assert_response :unprocessable_entity
    assert_equal "teacher", account.reload.role
  end

  def test_danger_high_with_the_right_confirmation_passes
    # arrange
    configure_actions(permissions: REVEALING_OPERATOR)
    grant_contact_reveal
    role_action { danger :high }
    account = create_account(role: "teacher")
    snapshot = role_preview(account, unlocked: %w[role])

    # act
    submit_action("change_user_role", role_submission(account, snapshot, unlocked: %w[role], confirmation: account.id.to_s))

    # assert
    assert_response :redirect
    assert_equal "coordinator", account.reload.role
  end

  def test_danger_high_on_tenant_expects_the_tenant_identifier
    # arrange
    configure_actions(tenancy: ActionTenancy.new)
    define_action("RebuildIndex") { on :tenant; danger :high; perform { nil } }

    # act
    open_preview("rebuild_index", { tenant_id: "alfa" })

    # assert
    assert_equal "alfa", dom.at_css("form[data-lb-action-form]")["data-lb-expected"]
  end

  def test_danger_high_preview_opens_the_confirmation_in_a_closed_modal
    # arrange
    # act
    danger_role_preview

    # assert
    opener = dom.at_css("button[type=button][data-lb-confirm-open].lb-button-danger")
    assert opener
    refute opener.key?("disabled")
    assert_empty dom.css("input[name=reason], input[name=confirmation]").reject { |node| node.ancestors("dialog").any? }
    assert confirm_dialog
    refute confirm_dialog.key?("open")
    assert_equal "Corrigir papel", confirm_dialog.at_css("h2").text.strip
  end

  def test_danger_high_modal_puts_the_reason_before_the_confirmation_and_a_disabled_submit_to_the_run_route
    # arrange
    # act
    danger_role_preview

    # assert
    fields = confirm_dialog.css("input[name=reason], input[name=confirmation][data-lb-confirmation]").map { |node| node["name"] }
    assert_equal %w[reason confirmation], fields
    assert_equal "disabled", dialog_submit["disabled"]
    assert_equal "/backoffice/actions/change_user_role", dialog_submit["formaction"]
    assert confirm_dialog.at_css("[data-lb-confirm-cancel]")
  end

  def test_danger_high_modal_highlights_the_record_identifier
    # arrange
    # act
    account = danger_role_preview

    # assert
    word = confirm_dialog.at_css("strong.lb-confirm-word")
    assert word
    assert_equal account.id.to_s, word.text
  end

  def test_danger_high_modal_highlights_the_tenant_identifier_inside_a_tenant
    # arrange
    configure_actions(tenancy: ActionTenancy.new)
    define_action("RebuildIndex") { on :tenant; danger :high; perform { nil } }

    # act
    open_preview("rebuild_index", { tenant_id: "alfa" })

    # assert
    assert_equal "alfa", confirm_dialog.at_css("strong.lb-confirm-word").text
  end

  def test_type_to_confirm_html_escapes_the_expected_identifier
    # arrange
    view = ActionView::Base.empty

    # act
    html = view.t("lucid_backoffice.type_to_confirm_html", expected: "<i>x</i>")
    word = Nokogiri::HTML.fragment(html).at_css("strong.lb-confirm-word")

    # assert
    assert word
    assert_equal "&lt;i&gt;x&lt;/i&gt;", word.inner_html
  end

  def test_danger_high_modal_without_reason_has_only_the_confirmation_and_a_disabled_submit
    # arrange
    configure_actions
    Lucid::Backoffice.configuration.require_reason = false
    role_action { danger :high }
    account = create_account

    # act
    open_preview("change_user_role", { record_id: account.id, fields: { role: "coordinator" } })

    # assert
    assert_empty confirm_dialog.css("input[name=reason], [data-lb-reason]")
    assert confirm_dialog.at_css("input[name=confirmation][data-lb-confirmation]")
    assert_equal "disabled", dialog_submit["disabled"]
  end

  def test_danger_high_with_submit_options_has_one_opener_per_option_and_a_named_modal_submit
    # arrange
    configure_actions
    Lucid::Backoffice.configuration.email_available = -> { true }
    role_action do
      danger :high
      submit :screen, label: "Mostrar na tela"
      submit :email, label: "Enviar por e-mail"
    end
    account = create_account

    # act
    open_preview("change_user_role", { record_id: account.id, fields: { role: "coordinator" } })

    # assert
    openers = dom.css("form [data-lb-confirm-open].lb-button-danger").reject { |node| node.ancestors("dialog").any? }
    assert_equal %w[screen email], openers.map { |node| node["data-lb-submit-value"] }
    assert_equal "submit", dialog_submit["name"]
  end

  def test_danger_high_wrong_confirmation_rerenders_with_the_error_a_closed_modal_and_runs_nothing
    # arrange
    configure_actions
    role_action { danger :high }
    account = create_account(role: "teacher")
    snapshot = role_preview(account)

    # act
    submit_action("change_user_role", role_submission(account, snapshot, confirmation: "999999"))

    # assert
    assert_response :unprocessable_entity
    assert_includes alert_text, "confirmation"
    assert confirm_dialog
    refute confirm_dialog.key?("open")
    assert_equal "teacher", account.reload.role
    assert_empty action_events
  end

  def test_action_without_danger_high_has_no_modal_and_keeps_the_inline_reason_and_execute_button
    # arrange
    configure_actions
    role_action
    account = create_account

    # act
    open_preview("change_user_role", { record_id: account.id, fields: { role: "coordinator" } })

    # assert
    assert_nil dom.at_css("dialog[data-lb-confirm-dialog]")
    assert_nil dom.at_css("[data-lb-confirm-open]")
    assert dom.at_css("input[name=reason]")
    assert_equal "disabled", execute_button["disabled"]
  end

  def test_js_asset_drives_the_danger_confirmation_modal
    # arrange
    source = File.read(File.expand_path("../../app/assets/lucid_backoffice.js", __dir__))

    # act
    missing = %w[data-lb-confirm-dialog data-lb-confirm-open showModal data-lb-submit-value data-lb-confirm-cancel].reject { |token| source.include?(token) }

    # assert
    assert_empty missing
    assert_match(/addEventListener\(\s*["']close["']/, source)
  end

  def test_js_asset_confirms_on_enter_inside_the_danger_confirmation_modal
    # arrange
    source = File.read(File.expand_path("../../app/assets/lucid_backoffice.js", __dir__))

    # act
    block = source[/querySelectorAll\("\[data-lb-confirm-dialog\]"\).*?\n  \}\);/m].to_s

    # assert
    assert_includes block, "keydown"
    assert_includes block, '"Enter"'
  end

  def test_danger_high_with_submit_options_all_unavailable_renders_no_modal_and_no_button
    # arrange
    configure_actions
    Lucid::Backoffice.configuration.email_available = -> { false }
    role_action do
      danger :high
      submit :email, label: "Enviar por e-mail", if: -> { email_available? }
    end
    account = create_account

    # act
    open_preview("change_user_role", { record_id: account.id, fields: { role: "coordinator" } })

    # assert
    assert_response :ok
    assert_nil dom.at_css("dialog[data-lb-confirm-dialog]")
    assert_nil dom.at_css("[data-lb-confirm-open]")
    assert_nil dom.at_css("[data-lb-submit]")
  end

  def test_css_asset_styles_the_confirm_word_with_the_danger_color_and_keeps_its_case
    # arrange
    source = File.read(File.expand_path("../../app/assets/lucid_backoffice.css", __dir__))

    # act
    rule = source[/\.lb-confirm-word\s*\{[^}]*\}/m]

    # assert
    assert rule, "no .lb-confirm-word rule"
    assert_includes rule, "var(--lb-danger)"
    assert_includes rule, "text-transform: none"
  end

  def test_transaction_false_performs_outside_a_transaction_and_records_the_event_after
    # arrange
    configure_actions(permissions: REVEALING_OPERATOR)
    grant_contact_reveal
    seen = []
    role_action do
      transaction false
      perform { seen << ActiveRecord::Base.lease_connection.open_transactions; record.update!(role: role) }
    end
    account = create_account(role: "teacher")
    baseline = ActiveRecord::Base.lease_connection.open_transactions
    snapshot = role_preview(account, unlocked: %w[role])

    # act
    submit_action("change_user_role", role_submission(account, snapshot, unlocked: %w[role]))

    # assert
    assert_equal [baseline], seen
    assert_equal "coordinator", account.reload.role
    assert_equal ["ok", REASON], [action_events.sole.outcome, action_events.sole.reason]
  end

  def test_transaction_true_performs_inside_a_transaction
    # arrange
    configure_actions
    seen = []
    role_action { perform { seen << ActiveRecord::Base.lease_connection.open_transactions; record.update!(role: role) } }
    account = create_account(role: "teacher")
    baseline = ActiveRecord::Base.lease_connection.open_transactions
    snapshot = role_preview(account)

    # act
    submit_action("change_user_role", role_submission(account, snapshot))

    # assert
    assert_operator seen.sole, :>, baseline
  end

  def test_field_types_render_the_right_input
    # arrange
    configure_actions
    everything_action
    create_account(role: "x")
    create_account(role: "y")

    # act
    open_preview("everything", { fields: valid_field_values })

    # assert
    assert_response :ok
    assert_equal "text", dom.at_css("input[name='fields[title]']")["type"]
    assert_equal "b", dom.at_css("textarea[name='fields[body]']").text.strip
    assert_equal ["number", "5"], dom.at_css("input[name='fields[qty]']").then { |input| [input["type"], input["value"]] }
    assert dom.at_css("input[type=checkbox][name='fields[flag]'][checked]")
    assert_equal ["date", "2026-01-02"], dom.at_css("input[name='fields[due]']").then { |input| [input["type"], input["value"]] }
    assert_equal %w[x y], dom.css("select[name='fields[kind]'] option").map { |option| option["value"] }
    assert_equal "x", dom.at_css("select[name='fields[kind]'] option[selected]")["value"]
    assert_equal ["number", "3"], dom.at_css("input[name='fields[owner]']").then { |input| [input["type"], input["value"]] }
  end

  def test_own_partial_field_renders_the_test_partial
    # arrange
    configure_actions
    everything_action
    create_account(role: "x")

    # act
    open_preview("everything", { fields: valid_field_values })

    # assert
    custom = dom.at_css(".custom-field")
    assert_equal ["custom", "c", "everything"], [custom["data-name"], custom["data-value"], custom.text]
    assert dom.at_css("input.custom-input[name='fields[custom]']")
  end

  def test_invalid_values_come_back_as_invalid_on_get
    # arrange
    configure_actions
    everything_action
    create_account(role: "x")
    cases = { qty: ["abc", "qty must be an integer"], due: ["ontem", "due must be a date"], kind: ["zzz", "kind is not one of the choices"] }

    # act
    results = cases.map do |name, (value, message)|
      open_preview("everything", { fields: valid_field_values.merge(name => value) })
      [response.status, dom.at_css(".lb-flash-error")&.text.to_s.include?(message), snapshot_value]
    end

    # assert
    assert_equal [[200, true, nil]] * 3, results
  end

  def test_invalid_values_are_refused_on_post_and_nothing_is_recorded
    # arrange
    configure_actions
    everything_action
    create_account(role: "x")
    cases = { qty: ["abc", "qty must be an integer"], due: ["ontem", "due must be a date"], kind: ["zzz", "kind is not one of the choices"] }

    # act
    results = cases.map do |name, (value, message)|
      submit_action("everything", { fields: valid_field_values.merge(name => value), snapshot: "x", reason: REASON })
      [response.status, alert_text.include?(message)]
    end

    # assert
    assert_equal [[422, true]] * 3, results
    assert_empty events("backoffice.action.everything")
  end

  def test_post_without_csrf_token_is_rejected
    # arrange
    configure_actions
    role_action
    account = create_account(role: "teacher")

    # act
    with_forgery_protection do
      assert_raises(ActionController::InvalidAuthenticityToken) do
        submit_action("change_user_role", role_submission(account, "x"))
      end
    end

    # assert
    assert_equal "teacher", account.reload.role
    assert_empty action_events
  end

  def test_post_with_csrf_token_is_accepted
    # arrange
    configure_actions(permissions: REVEALING_OPERATOR)
    grant_contact_reveal
    role_action
    account = create_account(role: "teacher")

    # act
    with_forgery_protection do
      snapshot = role_preview(account, unlocked: %w[role])
      submit_action("change_user_role", role_submission(account, snapshot, unlocked: %w[role], authenticity_token: csrf_token))
    end

    # assert
    assert_response :redirect
    assert_equal "coordinator", account.reload.role
  end

  def test_record_screen_shows_the_action_only_to_the_operator_with_the_permission
    # arrange
    configure_actions
    role_action
    account = create_account

    # act
    get "/backoffice/data/accounts/#{account.id}", headers: as(1)
    allowed = dom.at_css("a[href*='/actions/change_user_role/new']")
    allowed_text = response.body.include?("Corrigir papel")
    get "/backoffice/data/accounts/#{account.id}", headers: as(2)

    # assert
    assert_equal "Corrigir papel", allowed.text.strip
    assert_includes allowed["href"], "record_id=#{account.id}"
    assert allowed_text
    assert_response :ok
    assert_nil dom.at_css("a[href*='/actions/']")
    refute_includes response.body, "Corrigir papel"
  end

  def test_record_screen_shows_unavailable_action_disabled_with_the_explanation
    # arrange
    configure_actions
    role_action { unavailable "Escola ficaria sem owner", if: -> { record.last_owner? } }
    account = create_account(role: "owner")

    # act
    get "/backoffice/data/accounts/#{account.id}", headers: as(1)

    # assert
    assert_equal ["Corrigir papel", "Escola ficaria sem owner"], disabled_pair
    assert_nil disabled_action.parent.at_css("small")
    assert_includes response.body, "Escola ficaria sem owner"
    assert_nil dom.at_css("a[href*='/actions/change_user_role/new']")
  end

  def test_record_screen_hides_an_action_whose_only_if_is_false
    # arrange
    configure_actions
    role_action { only_if { record.owner? } }
    account = create_account(role: "teacher")

    # act
    get "/backoffice/data/accounts/#{account.id}", headers: as(1)

    # assert
    assert_response :ok
    refute_includes response.body, "Corrigir papel"
  end

  def test_tenant_screen_shows_the_tenant_action_only_to_the_operator_with_the_permission
    # arrange
    configure_actions(tenancy: ActionTenancy.new)
    define_action("RebuildIndex") { on :tenant; label "Reconstruir índice"; perform { nil } }

    # act
    get "/backoffice/tenants/alfa", headers: as(1)
    allowed = dom.at_css("a[href*='/actions/rebuild_index/new']")
    get "/backoffice/tenants/alfa", headers: as(2)

    # assert
    assert_equal "Reconstruir índice", allowed.text.strip
    assert_includes allowed["href"], "tenant_id=alfa"
    assert_response :ok
    refute_includes response.body, "Reconstruir índice"
  end

  def test_tenant_screen_shows_unavailable_action_disabled_with_the_explanation
    # arrange
    configure_actions(tenancy: ActionTenancy.new)
    define_action("RebuildIndex") do
      on :tenant
      label "Reconstruir índice"
      unavailable "Fora do ar", if: -> { tenant.code == "alfa" }
      perform { nil }
    end

    # act
    get "/backoffice/tenants/alfa", headers: as(1)

    # assert
    assert_equal ["Reconstruir índice", "Fora do ar"], disabled_pair
    assert_nil dom.at_css("a[href*='/actions/rebuild_index/new']")
  end

  def test_dashboard_shows_the_global_action_only_to_the_operator_with_the_permission
    # arrange
    configure_actions
    define_action("PurgeCache") { on :global; label "Limpar cache"; perform { nil } }

    # act
    get "/backoffice", headers: as(1)
    allowed = dom.at_css("a[href*='/actions/purge_cache/new']")
    get "/backoffice", headers: as(2)

    # assert
    assert_equal "Limpar cache", allowed.text.strip
    assert_response :ok
    refute_includes response.body, "Limpar cache"
  end

  def test_dashboard_shows_unavailable_global_action_disabled_with_the_explanation
    # arrange
    configure_actions
    define_action("PurgeCache") { on :global; label "Limpar cache"; unavailable "Em manutenção", if: -> { true }; perform { nil } }

    # act
    get "/backoffice", headers: as(1)

    # assert
    assert_equal ["Limpar cache", "Em manutenção"], disabled_pair
    assert_nil dom.at_css("a[href*='/actions/purge_cache/new']")
  end

  def define_record_actions(count, unavailable: false)
    count.times do |index|
      define_action("RecordAction#{index}") do
        on :accounts
        label "Ação #{index}"
        unavailable "Motivo #{index}", if: -> { true } if unavailable
        perform { nil }
      end
    end
  end

  def test_record_actions_render_as_buttons_in_the_page_header
    # arrange
    configure_actions
    role_action
    account = create_account

    # act
    get "/backoffice/data/accounts/#{account.id}", headers: as(1)
    button = dom.at_css(".lb-page-head .lb-page-actions .lb-actions .lb-action a.lb-button")

    # assert
    assert_equal "Corrigir papel", button.text.strip
    assert_includes button["href"], "/actions/change_user_role/new"
    assert_includes button["href"], "record_id=#{account.id}"
  end

  def test_actions_have_no_section_or_heading_of_their_own
    # arrange
    configure_actions
    role_action
    account = create_account

    # act
    get "/backoffice/data/accounts/#{account.id}", headers: as(1)

    # assert
    assert_empty dom.css("h2").select { |heading| heading.text.strip == I18n.t("lucid_backoffice.actions") }
    assert_empty dom.css("section.lb-section")
  end

  def test_unavailable_action_is_a_disabled_span_with_the_reason_below
    # arrange
    configure_actions
    role_action { unavailable "Escola ficaria sem owner", if: -> { record.last_owner? } }
    account = create_account(role: "owner")

    # act
    get "/backoffice/data/accounts/#{account.id}", headers: as(1)

    # assert
    assert_equal "span", disabled_action.name
    assert_nil disabled_action["href"]
    assert_includes disabled_action["class"].split, "lb-button"
    assert_equal ["Corrigir papel", "Escola ficaria sem owner"], disabled_pair
    assert_nil disabled_action.parent.at_css("small")
    assert_empty dom.css(".lb-action a[href*='/actions/change_user_role']")
  end

  def test_high_danger_action_gets_the_danger_button_class
    # arrange
    configure_actions
    role_action { danger :high }
    account = create_account

    # act
    get "/backoffice/data/accounts/#{account.id}", headers: as(1)

    # assert
    assert_includes dom.at_css("a.lb-button[href*='change_user_role']")["class"].split, "lb-button-danger"
  end

  def test_normal_danger_action_has_no_danger_class
    # arrange
    configure_actions
    role_action
    account = create_account

    # act
    get "/backoffice/data/accounts/#{account.id}", headers: as(1)

    # assert
    refute_includes dom.at_css("a.lb-button[href*='change_user_role']")["class"].split, "lb-button-danger"
  end

  def define_collection_actions(count)
    count.times do |index|
      define_action("CollectionAction#{index}") do
        on :accounts, collection: true
        label "Coleção #{index}"
        perform { nil }
      end
    end
  end

  def test_first_collection_action_is_primary_and_the_next_is_secondary
    # arrange
    configure_actions
    define_collection_actions(2)

    # act
    get "/backoffice/data/accounts", headers: as(1)
    classes = dom.css(".lb-page-actions a.lb-button").map { |node| node["class"].split }

    # assert
    assert_equal 2, classes.size
    assert_includes classes[0], "lb-button-primary"
    refute_includes classes[0], "lb-button-secondary"
    assert_includes classes[1], "lb-button-secondary"
    refute_includes classes[1], "lb-button-primary"
  end

  def test_record_actions_are_secondary_and_high_danger_is_danger_instead
    # arrange
    configure_actions
    role_action
    define_action("Wipe") { on :accounts; label "Apagar"; danger :high; perform { nil } }
    account = create_account

    # act
    get "/backoffice/data/accounts/#{account.id}", headers: as(1)
    plain = dom.at_css("a.lb-button[href*='change_user_role']")["class"].split
    wipe = dom.at_css("a.lb-button[href*='wipe']")["class"].split

    # assert
    assert_includes plain, "lb-button-secondary"
    assert_includes wipe, "lb-button-danger"
    refute_includes wipe, "lb-button-secondary"
  end

  def test_more_actions_summary_is_a_secondary_button
    # arrange
    configure_actions
    define_record_actions(4)
    account = create_account

    # act
    get "/backoffice/data/accounts/#{account.id}", headers: as(1)
    classes = dom.at_css("details.lb-menu summary")["class"].to_s.split

    # assert
    assert_includes classes, "lb-button"
    assert_includes classes, "lb-button-secondary"
    assert_includes classes, "lb-menu-toggle"
  end

  def test_action_form_execute_is_primary_and_cancel_is_ghost
    # arrange
    configure_actions
    role_action
    account = create_account

    # act
    open_preview("change_user_role", { record_id: account.id, fields: { role: "coordinator" } })
    cancel = dom.css("form a, .lb-form-actions a, a.lb-button-ghost").find { |node| node["class"].to_s.include?("lb-button-ghost") }

    # assert
    assert_includes execute_button["class"].split, "lb-button-primary"
    assert cancel, "missing cancel link with lb-button-ghost"
    assert_includes cancel["class"].split, "lb-button"
  end

  def test_up_to_three_actions_are_all_direct_buttons
    # arrange
    configure_actions
    define_record_actions(3)
    account = create_account

    # act
    get "/backoffice/data/accounts/#{account.id}", headers: as(1)

    # assert
    assert_equal ["Ação 0", "Ação 1", "Ação 2"], direct_buttons.map { |node| node.text.strip }.sort
    assert_empty dom.css("details.lb-menu")
  end

  def test_more_than_three_actions_keep_the_first_as_a_button_and_fold_the_rest_into_a_menu
    # arrange
    configure_actions
    define_record_actions(4)
    account = create_account

    # act
    get "/backoffice/data/accounts/#{account.id}", headers: as(1)
    menu = dom.at_css("details.lb-menu")
    labels = (direct_buttons + menu.css(".lb-menu-list a")).map { |node| node.text.strip }

    # assert
    assert_equal 1, direct_buttons.size
    assert_empty menu.at_css("summary").text.strip
    assert menu.at_css("summary svg.lb-icon")
    assert_equal I18n.t("lucid_backoffice.more_actions"), menu.at_css("summary")["aria-label"]
    assert_equal I18n.t("lucid_backoffice.more_actions"), menu.at_css("summary")["title"]
    assert_equal 3, menu.css(".lb-menu-list a").size
    assert_equal ["Ação 0", "Ação 1", "Ação 2", "Ação 3"], labels.sort
    assert menu.css(".lb-menu-list a").all? { |link| link["href"].include?("/actions/") }
  end

  def test_hidden_actions_do_not_count_toward_the_menu_threshold
    # arrange
    configure_actions
    define_record_actions(3)
    define_action("Hidden") { on :accounts; label "Oculta"; only_if { false }; perform { nil } }
    account = create_account

    # act
    get "/backoffice/data/accounts/#{account.id}", headers: as(1)

    # assert
    assert_empty dom.css("details.lb-menu")
    assert_equal 3, direct_buttons.size
  end

  def test_unavailable_actions_in_the_menu_stay_disabled_with_their_reason
    # arrange
    configure_actions
    define_record_actions(4, unavailable: true)
    account = create_account

    # act
    get "/backoffice/data/accounts/#{account.id}", headers: as(1)
    menu = dom.at_css("details.lb-menu")
    items = menu.css(".lb-menu-list [aria-disabled=true]")

    # assert
    assert_equal 1, dom.css(".lb-actions span.lb-button[aria-disabled=true]").reject { |node| node.ancestors("details").any? }.size
    assert_equal 3, items.size
    assert items.all? { |item| item.name != "a" && item["href"].nil? }
    assert_empty menu.css("small")
    assert items.all? { |item| item["title"].to_s.strip != "" }
    assert_empty dom.css("a[href*='/actions/']")
  end

  def test_tenant_actions_render_in_the_tenant_page_header
    # arrange
    configure_actions(tenancy: ActionTenancy.new)
    define_action("RebuildIndex") { on :tenant; label "Reconstruir índice"; perform { nil } }

    # act
    get "/backoffice/tenants/alfa", headers: as(1)

    # assert
    assert_equal "Reconstruir índice", dom.at_css(".lb-page-head .lb-page-actions a.lb-button").text.strip
    assert_empty dom.css("h2").select { |heading| heading.text.strip == I18n.t("lucid_backoffice.actions") }
  end

  def test_dashboard_still_renders_global_actions_as_buttons_without_a_section
    # arrange
    configure_actions
    define_action("PurgeCache") { on :global; label "Limpar cache"; perform { nil } }

    # act
    get "/backoffice", headers: as(1)

    # assert
    assert_response :ok
    assert_equal "Limpar cache", dom.at_css(".lb-actions .lb-action a.lb-button").text.strip
    assert_equal "Limpar cache", dom.at_css(".lb-page-head .lb-page-actions a.lb-button").text.strip
    assert_empty dom.css("h2").select { |heading| heading.text.strip == I18n.t("lucid_backoffice.actions") }
  end

  def create_lesson_tables
    create_tenant_schemas
    connection.execute("CREATE TABLE alfa.lessons (id bigserial PRIMARY KEY)")
    connection.execute("CREATE TABLE alfa.rooms (id bigserial PRIMARY KEY)")
  end

  def test_record_action_guard_reading_a_tenant_table_is_evaluated_inside_the_tenant_schema
    # arrange
    create_lesson_tables
    connection.execute("INSERT INTO alfa.rooms DEFAULT VALUES")
    configure_actions(tenancy: SchemaTenancy.new)
    define_action("CloseStudent") do
      on :lessons
      label "Encerrar aluno"
      unavailable "Existem salas abertas", if: -> { ActiveRecord::Base.connection.select_value("SELECT count(*) FROM rooms").to_i.positive? }
      perform { nil }
    end
    lesson_id = connection.select_value("INSERT INTO alfa.lessons DEFAULT VALUES RETURNING id")

    # act
    get "/backoffice/tenants/alfa/data/lessons/#{lesson_id}", headers: as(1)

    # assert
    assert_response :ok
    assert_equal ["Encerrar aluno", "Existem salas abertas"], disabled_pair
    refute_equal "alfa", connection.select_value("SELECT current_schema()")
  end

  def test_record_action_guard_sees_the_tenant_schema_as_the_active_one
    # arrange
    create_lesson_tables
    seen = []
    configure_actions(tenancy: SchemaTenancy.new)
    define_action("CloseStudent") do
      on :lessons
      label "Encerrar aluno"
      unavailable "Bloqueado", if: -> { seen << ActiveRecord::Base.connection.select_value("SELECT current_schema()"); true }
      perform { nil }
    end
    lesson_id = connection.select_value("INSERT INTO alfa.lessons DEFAULT VALUES RETURNING id")

    # act
    get "/backoffice/tenants/alfa/data/lessons/#{lesson_id}", headers: as(1)

    # assert
    assert_response :ok
    assert_includes seen, "alfa"
    assert_equal ["alfa"], seen.uniq
  end

  def test_global_action_with_null_tenant_is_still_evaluated_and_rendered
    # arrange
    seen = []
    configure_actions(tenancy: SchemaTenancy.new)
    define_action("PurgeCache") do
      on :global
      label "Limpar cache"
      unavailable "Em manutenção", if: -> { seen << ActiveRecord::Base.connection.select_value("SELECT current_schema()"); true }
      perform { nil }
    end

    # act
    get "/backoffice", headers: as(1)

    # assert
    assert_response :ok
    assert_equal ["Limpar cache", "Em manutenção"], disabled_pair
    assert_equal ["public"], seen.uniq
  end

  def test_tenant_action_runs_inside_tenancy_with_the_tenant
    # arrange
    configure_actions(tenancy: ActionTenancy.new)
    define_action("RebuildIndex") { on :tenant; perform { ActionTenancy.log << "perform #{tenant.code}" } }
    open_preview("rebuild_index", { tenant_id: "beta" })
    snapshot = snapshot_value
    ActionTenancy.log.clear

    # act
    submit_action("rebuild_index", { tenant_id: "beta", snapshot: snapshot, reason: REASON })

    # assert
    assert_response :redirect
    assert_equal ["enter beta", "perform beta", "exit beta"], ActionTenancy.log
  end

  def test_tenant_action_preview_is_opened_inside_tenancy_with_the_tenant
    # arrange
    configure_actions(tenancy: ActionTenancy.new)
    define_action("RebuildIndex") { on :tenant; perform { nil } }

    # act
    open_preview("rebuild_index", { tenant_id: "alfa" })

    # assert
    assert_response :ok
    assert_equal ["enter alfa", "exit alfa"], ActionTenancy.log.first(2)
  end

  def test_unknown_action_is_404_on_get_and_post
    # arrange
    configure_actions

    # act
    open_preview("nope", {})
    get_status = response.status
    submit_action("nope", { reason: REASON })

    # assert
    assert_equal 404, get_status
    assert_response :not_found
  end

  def test_action_on_a_table_without_model_is_404_on_get_and_post
    # arrange
    configure_actions
    define_action("HauntGhost") { on :ghosts; perform { nil } }

    # act
    open_preview("haunt_ghost", { record_id: 1 })
    get_status = response.status
    submit_action("haunt_ghost", { record_id: 1, snapshot: "x", reason: REASON })

    # assert
    assert_equal 404, get_status
    assert_response :not_found
  end

  def test_action_on_a_missing_record_is_404_on_get_and_post
    # arrange
    configure_actions
    role_action

    # act
    open_preview("change_user_role", { record_id: 0 })
    get_status = response.status
    submit_action("change_user_role", { record_id: 0, fields: { role: "coordinator" }, snapshot: "x", reason: REASON })

    # assert
    assert_equal 404, get_status
    assert_response :not_found
  end

  def test_action_with_an_unknown_tenant_is_404
    # arrange
    configure_actions(tenancy: ActionTenancy.new)
    define_action("RebuildIndex") { on :tenant; perform { nil } }

    # act
    open_preview("rebuild_index", { tenant_id: "zzz" })

    # assert
    assert_response :not_found
  end

  def test_collection_action_shows_only_in_the_list_header_and_record_action_only_on_the_record
    # arrange
    configure_actions
    role_action
    define_action("ImportAccounts") do
      on :accounts, collection: true
      label "Importar contas"
      perform { nil }
    end
    account = create_account

    # act
    get "/backoffice/data/accounts", headers: as(1)
    on_list = dom.css(".lb-page-actions a").map { |node| node.text.strip }
    get "/backoffice/data/accounts/#{account.id}", headers: as(1)
    on_record = dom.css(".lb-page-actions a").map { |node| node.text.strip }

    # assert
    assert_equal ["Importar contas"], on_list
    assert_equal ["Corrigir papel"], on_record
  end

  def test_collection_action_opens_without_a_record_and_runs_without_one
    # arrange
    configure_actions
    define_action("ImportAccounts") do
      on :accounts, collection: true
      perform { Account.create!(role: "teacher", nickname: "Nova", level: 1) }
    end
    open_preview("import_accounts", {})
    snapshot = snapshot_value

    # act
    submit_action("import_accounts", { snapshot: snapshot, reason: REASON })

    # assert
    assert_response :redirect
    assert_equal ["Nova"], Account.pluck(:nickname)
  end

  def submit_action_definition(performed)
    define_action("SendReport") do
      on :global
      label "Enviar relatório"
      submit :screen, label: "Mostrar na tela"
      submit :email, label: "Enviar por e-mail", if: -> { email_available? }
      perform { performed << submitted }
    end
  end

  def final_buttons = dom.css("form [data-lb-submit]")

  def button_label(button) = button.name == "button" ? button.text.strip : button["value"]

  def test_final_step_offers_one_button_per_submit_option_when_email_is_available
    # arrange
    configure_actions
    Lucid::Backoffice.configuration.email_available = -> { true }
    submit_action_definition([])

    # act
    open_preview("send_report", {})

    # assert
    assert_response :ok
    assert_equal %w[screen email], final_buttons.map { |button| button["name"] == "submit" ? button["value"] : button["name"] }
  end

  def test_final_step_buttons_show_the_option_labels_and_no_generic_execute
    # arrange
    configure_actions
    Lucid::Backoffice.configuration.email_available = -> { true }
    submit_action_definition([])

    # act
    open_preview("send_report", {})

    # assert
    assert_equal ["Mostrar na tela", "Enviar por e-mail"], final_buttons.map { |button| button_label(button) }
    refute_includes final_buttons.map { |button| button_label(button) }, I18n.t("lucid_backoffice.execute")
  end

  def test_unavailable_option_disappears_from_the_final_step
    # arrange
    configure_actions
    Lucid::Backoffice.configuration.email_available = -> { false }
    submit_action_definition([])

    # act
    open_preview("send_report", {})

    # assert
    assert_equal [%w[submit screen]], final_buttons.map { |button| [button["name"], button["value"]] }
    assert_equal ["Mostrar na tela"], final_buttons.map { |button| button_label(button) }
    refute_includes response.body, "Enviar por e-mail"
  end

  def test_final_step_buttons_start_disabled_for_the_javascript_to_enable
    # arrange
    configure_actions
    Lucid::Backoffice.configuration.email_available = -> { true }
    submit_action_definition([])

    # act
    open_preview("send_report", {})

    # assert
    assert final_buttons.all? { |button| button["disabled"] }
    assert_equal 2, final_buttons.size
  end

  def test_post_with_an_unavailable_option_fails_as_invalid_and_runs_nothing
    # arrange
    configure_actions
    Lucid::Backoffice.configuration.email_available = -> { false }
    performed = []
    submit_action_definition(performed)
    open_preview("send_report", {})
    snapshot = snapshot_value

    # act
    submit_action("send_report", { snapshot: snapshot, reason: REASON, submit: "email" })

    # assert
    assert_response :unprocessable_entity
    assert_equal [], performed
    assert_empty events("backoffice.action.send_report")
    assert_includes alert_text, "submit option not available"
  end

  def test_post_without_an_option_fails_when_the_action_declares_submits
    # arrange
    configure_actions
    performed = []
    submit_action_definition(performed)
    open_preview("send_report", {})
    snapshot = snapshot_value

    # act
    submit_action("send_report", { snapshot: snapshot, reason: REASON })

    # assert
    assert_equal [[], 0], [performed, events("backoffice.action.send_report").size]
    assert_includes alert_text, "submit option not available"
  end

  def test_post_with_an_available_option_runs_it_and_records_the_event
    # arrange
    configure_actions
    Lucid::Backoffice.configuration.email_available = -> { true }
    performed = []
    submit_action_definition(performed)
    open_preview("send_report", {})
    snapshot = snapshot_value

    # act
    submit_action("send_report", { snapshot: snapshot, reason: REASON, submit: "email" })

    # assert
    assert_response :redirect
    assert_equal [[:email], 1], [performed, events("backoffice.action.send_report").size]
  end

  def test_action_without_submit_shows_the_single_execute_button
    # arrange
    configure_actions
    grant_contact_reveal
    role_action
    account = create_account
    role_preview(account)

    # act
    buttons = final_buttons

    # assert
    assert_equal [nil], buttons.map { |button| button["name"] }
    assert_equal [I18n.t("lucid_backoffice.execute")], buttons.map { |button| button_label(button) }
  end

  def test_action_without_submit_ignores_a_submit_param
    # arrange
    configure_actions(permissions: REVEALING_OPERATOR)
    grant_contact_reveal
    role_action
    account = create_account
    snapshot = role_preview(account, unlocked: %w[role])

    # act
    submit_action("change_user_role", role_submission(account, snapshot, unlocked: %w[role], submit: "email"))

    # assert
    assert_response :redirect
    assert_equal "coordinator", account.reload.role
  end

  def define_featured_actions(pinned:, others: 5)
    others.times do |index|
      define_action("Plain#{index}") { on :accounts; label "Comum #{index}"; perform { nil } }
    end
    pinned.each do |text|
      define_action(text.delete(" ")) { on :accounts; label text; featured; perform { nil } }
    end
  end

  def test_featured_action_stays_a_button_and_the_rest_fold_into_the_menu
    # arrange
    configure_actions
    define_featured_actions(pinned: ["Ver como"])
    account = create_account

    # act
    get "/backoffice/data/accounts/#{account.id}", headers: as(1)
    menu = dom.at_css("details.lb-menu")

    # assert
    assert_equal ["Ver como"], direct_buttons.map { |node| node.text.strip }
    assert_equal 5, menu.css(".lb-menu-list a").size
    refute_includes menu.css(".lb-menu-list a").map { |node| node.text.strip }, "Ver como"
  end

  def test_several_featured_actions_all_stay_visible
    # arrange
    configure_actions
    define_featured_actions(pinned: ["Ver como", "Reenviar"], others: 3)
    account = create_account

    # act
    get "/backoffice/data/accounts/#{account.id}", headers: as(1)

    # assert
    assert_equal ["Reenviar", "Ver como"], direct_buttons.map { |node| node.text.strip }.sort
    assert_equal 3, dom.css("details.lb-menu .lb-menu-list a").size
  end

  def test_without_featured_only_the_first_stays_visible_when_there_are_more_than_three
    # arrange
    configure_actions
    define_featured_actions(pinned: [], others: 5)
    account = create_account

    # act
    get "/backoffice/data/accounts/#{account.id}", headers: as(1)

    # assert
    assert_equal ["Comum 0"], direct_buttons.map { |node| node.text.strip }
    assert_equal 4, dom.css("details.lb-menu .lb-menu-list a").size
  end

  def test_featured_does_not_change_anything_with_up_to_three_actions
    # arrange
    configure_actions
    define_featured_actions(pinned: ["Ver como"], others: 2)
    account = create_account

    # act
    get "/backoffice/data/accounts/#{account.id}", headers: as(1)

    # assert
    assert_equal 3, direct_buttons.size
    assert_empty dom.css("details.lb-menu")
  end

  def boolean_action(received)
    define_action("ToggleFlag") do
      on :global
      field :flag, :boolean, required: false
      perform { received << flag }
    end
  end

  def test_boolean_only_form_renders_a_hidden_zero_before_the_checkbox
    # arrange
    configure_actions
    boolean_action([])

    # act
    open_preview("toggle_flag", {})
    inputs = dom.css("form.lb-action-form input[name='fields[flag]']")

    # assert
    assert_response :ok
    assert_equal %w[hidden checkbox], inputs.map { |node| node["type"] }
    assert_equal "0", inputs.first["value"]
    assert_nil inputs.first["id"]
    assert_equal "1", inputs.last["value"]
  end

  def test_boolean_only_unchecked_submission_renders_the_preview_with_snapshot
    # arrange
    configure_actions
    boolean_action([])

    # act
    post "#{ACTIONS}/toggle_flag/preview", params: { fields: { flag: "0" } }, headers: as(1)

    # assert
    assert_response :ok
    assert snapshot_value.present?
    assert preview_section
    assert execute_button
  end

  def test_boolean_only_checked_submission_renders_the_preview_with_snapshot
    # arrange
    configure_actions
    boolean_action([])

    # act
    post "#{ACTIONS}/toggle_flag/preview", params: { fields: { flag: "1" } }, headers: as(1)

    # assert
    assert_response :ok
    assert snapshot_value.present?
    assert preview_section
    assert execute_button
  end

  def test_boolean_zero_reaches_the_action_as_false
    # arrange
    configure_actions
    received = []
    boolean_action(received)
    post "#{ACTIONS}/toggle_flag/preview", params: { fields: { flag: "0" } }, headers: as(1)
    snapshot = snapshot_value

    # act
    submit_action("toggle_flag", { fields: { flag: "0" }, snapshot: snapshot, reason: REASON })

    # assert
    assert_equal [false], received
  end

  def test_boolean_one_reaches_the_action_as_true
    # arrange
    configure_actions
    received = []
    boolean_action(received)
    post "#{ACTIONS}/toggle_flag/preview", params: { fields: { flag: "1" } }, headers: as(1)
    snapshot = snapshot_value

    # act
    submit_action("toggle_flag", { fields: { flag: "1" }, snapshot: snapshot, reason: REASON })

    # assert
    assert_equal [true], received
  end

  def test_record_screen_orders_principal_edit_plain_low_danger_and_destroy_whatever_the_declaration_order
    # arrange
    configure_actions
    define_action("DestroyAccount") { on :accounts; label "Excluir"; danger :high; perform { nil } }
    define_action("ResetPassword") { on :accounts; label "Redefinir senha"; danger :high; perform { nil } }
    define_action("ArchiveAccount") { on :accounts; label "Arquivar"; danger :low; perform { nil } }
    define_action("ResendInvite") { on :accounts; label "Reenviar convite"; perform { nil } }
    define_action("EditAccount") { on :accounts; label "Editar"; perform { nil } }
    account = create_account

    # act
    get "/backoffice/data/accounts/#{account.id}", headers: as(1)
    labels = dom.css(".lb-page-actions .lb-actions a.lb-button, .lb-page-actions .lb-menu-list a").map { |node| node.text.strip }

    # assert
    assert_equal ["Redefinir senha", "Editar", "Reenviar convite", "Arquivar", "Excluir"], labels
  end

  def highlight_record_actions(tone)
    configure_actions
    define_action("Principal") { on :accounts; label "Principal"; highlight tone; perform { nil } }
    define_action("Common") { on :accounts; label "Comum"; perform { nil } }
    create_account
  end

  def test_inline_highlighted_attention_action_is_an_orange_highlight_button
    # arrange
    account = highlight_record_actions(:attention)

    # act
    get "/backoffice/data/accounts/#{account.id}", headers: as(1)
    principal = dom.at_css("a.lb-button[href*='/principal']")["class"].split
    common = dom.at_css("a.lb-button[href*='/common']")["class"].split

    # assert
    assert_includes principal, "lb-button-highlight"
    assert_includes principal, "lb-tone-orange"
    refute_includes principal, "lb-tone-attention"
    refute_includes principal, "lb-button-secondary"
    refute_includes common, "lb-button-highlight"
    refute_includes common.join, "lb-tone-"
  end

  def test_inline_highlighted_danger_action_is_a_danger_button
    # arrange
    account = highlight_record_actions(:danger)

    # act
    get "/backoffice/data/accounts/#{account.id}", headers: as(1)
    principal = dom.at_css("a.lb-button[href*='/principal']")["class"].split

    # assert
    assert_includes principal, "lb-button-danger"
    refute_includes principal, "lb-button-highlight"
    refute_includes principal, "lb-button-secondary"
  end

  def test_inline_highlighted_palette_action_uses_its_tone
    # arrange
    account = highlight_record_actions(:lime)

    # act
    get "/backoffice/data/accounts/#{account.id}", headers: as(1)
    principal = dom.at_css("a.lb-button[href*='/principal']")["class"].split

    # assert
    assert_includes principal, "lb-button-highlight"
    assert_includes principal, "lb-tone-lime"
  end

  def test_inline_action_without_highlight_has_no_highlight_classes
    # arrange
    account = highlight_record_actions(:attention)

    # act
    get "/backoffice/data/accounts/#{account.id}", headers: as(1)
    common = dom.at_css("a.lb-button[href*='/common']")["class"].split

    # assert
    assert_equal %w[lb-button lb-button-secondary], common
  end

  def menu_highlight_classes(tone)
    configure_actions
    define_action("Principal") { on :accounts; label "Principal"; highlight tone; perform { nil } }
    define_action("Menued") { on :accounts; label "Menued"; highlight tone; perform { nil } }
    %w[One Two Three].each { |name| define_action("Plain#{name}") { on :accounts; label "Plain#{name}"; perform { nil } } }
    account = create_account
    get "/backoffice/data/accounts/#{account.id}", headers: as(1)
    dom.css(".lb-menu-list a.lb-menu-item").to_h { |node| [node.text.strip, node["class"].split] }
  end

  def test_menu_item_of_an_attention_action_is_an_orange_highlight
    # arrange
    # act
    items = menu_highlight_classes(:attention)

    # assert
    assert_includes items["Menued"], "lb-menu-highlight"
    assert_includes items["Menued"], "lb-tone-orange"
    refute_includes items["Menued"], "lb-menu-danger"
  end

  def test_menu_item_of_a_danger_action_is_a_menu_danger
    # arrange
    # act
    items = menu_highlight_classes(:danger)

    # assert
    assert_includes items["Menued"], "lb-menu-danger"
    refute_includes items["Menued"], "lb-menu-highlight"
  end

  def test_menu_item_of_a_palette_action_uses_its_tone
    # arrange
    # act
    items = menu_highlight_classes(:lime)

    # assert
    assert_includes items["Menued"], "lb-menu-highlight"
    assert_includes items["Menued"], "lb-tone-lime"
  end

  def test_menu_item_without_highlight_has_only_the_item_class
    # arrange
    # act
    items = menu_highlight_classes(:attention)

    # assert
    assert_equal %w[lb-menu-item], items["PlainOne"]
  end
end

class Member < ActiveRecord::Base
end

class ImpersonatableIntegrationTest < PanelTest
  Resource = Lucid::Backoffice::Resource
  Action = Lucid::Backoffice::Action
  KEY = "impersonate_members".freeze
  REASON = "investigar chamado 123".freeze
  ALL = %i[impersonate browse view_dashboard view_tenant].freeze
  NONE = %i[browse view_dashboard view_tenant].freeze

  class SchemaTenancy < FakeTenancy
    def with(tenant)
      connection = ActiveRecord::Base.lease_connection
      previous = connection.schema_search_path
      connection.schema_search_path = "#{schema_for(tenant)}, public"
      yield
    ensure
      connection.schema_search_path = previous
    end
  end

  def setup
    super
    Resource.reset!
    Action.reset!
    create_tenant_schemas
    connection.execute("CREATE TABLE alfa.members (id bigserial PRIMARY KEY, name varchar)")
    connection.execute("INSERT INTO alfa.members (id, name) VALUES (7, 'Zef')")
    Member.reset_column_information
    @signed_in = []
    Lucid::Backoffice::Impersonation.delete_all
    ImpersonationOperator.delete_all
    [1, 2].each { |id| ImpersonationOperator.create!(id: id, name: "op#{id}") }
  end

  def teardown
    Lucid::Backoffice::Impersonation.delete_all
    ImpersonationOperator.delete_all
    Resource.reset!
    Action.reset!
    Member.reset_column_information
    super
  end

  def configure_impersonatable(permissions: { 1 => ALL, 2 => NONE }, classification: nil, &block)
    signed_in = @signed_in
    path = write_yaml(classification || "members:\n  name: public\n")
    configure_panel(permissions: permissions, tenancy: SchemaTenancy.new) do |config|
      config.classification_path = path
      config.current_operator = ->(controller) { (id = controller.request.headers["X-Operator"]) && ImpersonationOperator.find_by(id: id) }
      config.impersonation.find_user = ->(_tenant, id) { id.to_i == 7 ? ImpersonatedUser.new(7) : nil }
      config.impersonation.sign_in = ->(controller, user) { signed_in << user.id && controller.session[:signed_in_user] = user.id }
      config.impersonation.entry_url = ->(tenant) { "http://#{tenant.code}.example.test" }
      config.impersonation.tenant_for_request = ->(_request) { "alfa" }
      config.impersonation.duration = 30 * 60
      block&.call(config)
    end
  end

  def declare(&block)
    Class.new(Resource) do
      table :members
      class_eval(&block)
    end
  end

  def new_path(record_id: 7) = "/backoffice/actions/#{KEY}/new?record_id=#{record_id}&tenant_id=alfa"

  def impersonate_icon = dom.at_css("td.lb-row-links a.lb-icon-button.lb-impersonate")

  def preview_snapshot
    get new_path, headers: as(1)
    dom.at_css("input[name=snapshot]")["value"]
  end

  def execute(snapshot, **extra)
    post "/backoffice/actions/#{KEY}", params: { record_id: 7, tenant_id: "alfa", snapshot: snapshot, reason: REASON }.merge(extra), headers: as(1)
  end

  def token_payload
    token = Rack::Utils.parse_query(URI.parse(response.headers["Location"]).query).fetch("token")
    Rails.application.message_verifier(Lucid::Backoffice::Impersonation::PURPOSE).verify(token, purpose: Lucid::Backoffice::Impersonation::PURPOSE)
  end

  def test_list_shows_the_impersonate_icon_in_the_last_column
    # arrange
    configure_impersonatable
    declare { impersonatable }

    # act
    get "/backoffice/tenants/alfa/data/members", headers: as(1)
    icon = impersonate_icon
    cells = dom.css("table.lb-table tbody tr").first.css("td")

    # assert
    refute_nil icon
    assert_includes cells.last["class"].to_s.split, "lb-row-links"
    refute_nil cells.last.at_css("a.lb-impersonate")
    uri = URI.parse(icon["href"])
    assert_equal "/backoffice/actions/#{KEY}/new", uri.path
    assert_equal({ "record_id" => "7", "tenant_id" => "alfa" }, Rack::Utils.parse_query(uri.query))
    refute_nil icon.at_css("svg.lb-icon")
    assert_equal "", dom.css("table.lb-table thead tr th").last.text.strip
  end

  def test_list_icon_title_and_aria_label_are_translated
    # arrange
    configure_impersonatable
    declare { impersonatable }

    # act
    I18n.with_locale(:"pt-BR") { get "/backoffice/tenants/alfa/data/members", headers: as(1) }
    pt = impersonate_icon
    I18n.with_locale(:en) { get "/backoffice/tenants/alfa/data/members", headers: as(1) }
    en = impersonate_icon

    # assert
    assert_equal ["Ver como este usuário"] * 2, [pt["title"], pt["aria-label"]]
    assert_equal ["View as this user"] * 2, [en["title"], en["aria-label"]]
  end

  def test_list_shows_both_icons_when_the_operator_can_open_the_app_link
    # arrange
    configure_impersonatable(permissions: { 1 => ALL + %i[open_app_link], 2 => NONE }) do |config|
      config.shared_app_link = "https://shared.test"
      config.tenant_app_link = ->(tenant) { "https://#{tenant.code}.app.test" }
    end
    declare do
      app_link "/members/{id}"
      impersonatable
    end

    # act
    get "/backoffice/tenants/alfa/data/members", headers: as(1)
    links = dom.css("table.lb-table tbody tr").first.css("td.lb-row-links a")

    # assert
    assert_equal 2, links.size
    assert links.any? { |link| link["class"].to_s.include?("lb-app-link") }
    assert links.any? { |link| link["class"].to_s.include?("lb-impersonate") }
  end

  def test_list_without_the_impersonate_permission_has_no_icon_and_no_extra_column
    # arrange
    configure_impersonatable
    declare { impersonatable }
    get "/backoffice/tenants/alfa/data/members", headers: as(1)
    with_icon = dom.css("table.lb-table thead tr th").size

    # act
    get "/backoffice/tenants/alfa/data/members", headers: as(2)

    # assert
    assert_nil impersonate_icon
    assert_empty dom.css("td.lb-row-links")
    assert_equal with_icon - 1, dom.css("table.lb-table thead tr th").size
  end

  def test_table_without_impersonatable_has_no_impersonate_icon
    # arrange
    configure_impersonatable
    declare { columns :id, :name }

    # act
    get "/backoffice/tenants/alfa/data/members", headers: as(1)

    # assert
    assert_nil impersonate_icon
    assert_empty dom.css("td.lb-row-links")
  end

  def test_show_has_the_featured_button_with_icon_before_the_label
    # arrange
    configure_impersonatable
    declare { impersonatable }

    # act
    I18n.with_locale(:"pt-BR") { get "/backoffice/tenants/alfa/data/members/7", headers: as(1) }
    button = dom.at_css(".lb-page-actions a.lb-button[href*='#{KEY}']")

    # assert
    refute_nil button
    assert_equal "Ver como este usuário", button.text.strip
    assert_equal "svg", button.children.find(&:element?).name
    assert_includes button.at_css("svg")["class"], "lb-icon"
    assert_includes button["href"], "record_id=7"
  end

  def test_show_without_the_impersonate_permission_has_no_button
    # arrange
    configure_impersonatable
    declare { impersonatable }

    # act
    get "/backoffice/tenants/alfa/data/members/7", headers: as(2)

    # assert
    assert_response :ok
    assert_empty dom.css("a[href*='#{KEY}']")
  end

  def test_new_without_the_impersonate_permission_is_forbidden
    # arrange
    configure_impersonatable
    declare { impersonatable }

    # act
    get new_path, headers: as(2)

    # assert
    assert_response :forbidden
  end

  def test_preview_shows_the_user_the_tenant_and_the_duration_in_minutes
    # arrange
    configure_impersonatable
    declare { impersonatable }

    # act
    get new_path, headers: as(1)
    text = dom.at_css("section.lb-section")&.text.to_s.squish

    # assert
    assert_response :ok
    assert_includes text, "#7"
    assert_includes text, "Escola alfa"
    assert_includes text, "30"
  end

  def test_new_asks_for_a_reason_by_default
    # arrange
    configure_impersonatable
    declare { impersonatable }

    # act
    get new_path, headers: as(1)

    # assert
    refute_nil dom.at_css("[name=reason]")
  end

  def test_execute_starts_the_impersonation_and_redirects_to_the_entry_url
    # arrange
    configure_impersonatable
    declare { impersonatable }
    snapshot = preview_snapshot

    # act
    execute(snapshot)

    # assert
    assert_response :redirect
    assert response.headers["Location"].start_with?("http://alfa.example.test/lucid_backoffice/impersonation/enter?token=")
    impersonation = Lucid::Backoffice::Impersonation.last
    assert_equal ["ImpersonationOperator", 1, "alfa", 7], [impersonation.operator_type, impersonation.operator_id, impersonation.tenant_identifier, impersonation.user_id]
    assert_equal REASON, impersonation.reason
  end

  def test_execute_lands_on_the_root_without_an_app_link_or_landing
    # arrange
    configure_impersonatable
    declare { impersonatable }
    snapshot = preview_snapshot

    # act
    execute(snapshot)

    # assert
    assert_equal "/", token_payload["landing"].presence || "/"
  end

  def test_execute_lands_on_the_app_link_path_of_the_record
    # arrange
    configure_impersonatable
    declare do
      app_link "/members/{id}"
      impersonatable
    end
    snapshot = preview_snapshot

    # act
    execute(snapshot)

    # assert
    assert_equal "/members/7", token_payload["landing"]
  end

  def test_execute_lands_on_the_declared_landing_over_the_app_link
    # arrange
    configure_impersonatable
    declare do
      app_link "/members/{id}"
      impersonatable landing: "/painel"
    end
    snapshot = preview_snapshot

    # act
    execute(snapshot)

    # assert
    assert_equal "/painel", token_payload["landing"]
  end

  def test_entering_with_the_redirect_signs_in_and_goes_to_the_landing
    # arrange
    configure_impersonatable
    declare do
      app_link "/members/{id}"
      impersonatable
    end
    snapshot = preview_snapshot
    execute(snapshot)
    entry = URI.parse(response.headers["Location"])

    # act
    get "#{entry.path}?#{entry.query}"

    # assert
    assert_redirected_to "/members/7"
    assert_equal [7], @signed_in
  end

  def test_danger_high_requires_typing_a_confirmation
    # arrange
    configure_impersonatable
    declare { impersonatable danger: :high }
    snapshot = preview_snapshot
    expected = dom.at_css("form[data-lb-action-form]")["data-lb-expected"]

    # act
    execute(snapshot)
    without_confirmation = Lucid::Backoffice::Impersonation.count
    execute(snapshot, confirmation: expected)

    # assert
    assert_predicate expected, :present?
    assert_equal 0, without_confirmation
    assert_equal 1, Lucid::Backoffice::Impersonation.count
  end

  def test_normal_danger_has_no_confirmation_to_type
    # arrange
    configure_impersonatable
    declare { impersonatable }

    # act
    get new_path, headers: as(1)

    # assert
    assert_equal "", dom.at_css("form[data-lb-action-form]")["data-lb-expected"].to_s
  end

  def test_execute_without_the_impersonate_permission_is_forbidden_and_starts_nothing
    # arrange
    configure_impersonatable
    declare { impersonatable }
    snapshot = preview_snapshot

    # act
    post "/backoffice/actions/#{KEY}", params: { record_id: 7, tenant_id: "alfa", snapshot: snapshot, reason: REASON }, headers: as(2)

    # assert
    assert_response :forbidden
    assert_equal 0, Lucid::Backoffice::Impersonation.count
  end
end

class ActionIconIntegrationTest < PanelTest
  Action = Lucid::Backoffice::Action

  def setup
    super
    Action.reset!
    Account.delete_all
  end

  def teardown
    Action.reset!
    Account.delete_all
    super
  end

  def define_icon_actions(count, icon: :mail)
    count.times do |index|
      klass = Class.new(Action)
      klass.define_singleton_method(:name) { "IconAction#{index}" }
      klass.class_eval do
        on :accounts
        label "Ação #{index}"
        self.icon icon if icon
        perform { nil }
      end
    end
  end

  def configure_icons
    path = write_yaml(ActionTest::CLASSIFICATION)
    configure_panel(permissions: { 1 => %i[run_action browse view_dashboard view_tenant] }) { |config| config.classification_path = path }
  end

  def test_header_button_shows_the_icon_svg_before_the_label
    # arrange
    configure_icons
    define_icon_actions(1)
    account = Account.create!(role: "teacher", nickname: "Mia", level: 1)

    # act
    get "/backoffice/data/accounts/#{account.id}", headers: as(1)
    button = dom.at_css(".lb-page-actions a.lb-button")

    # assert
    refute_nil button
    assert_equal "svg", button.children.find(&:element?).name
    assert_includes button.at_css("svg")["class"], "lb-icon"
    assert_equal "Ação 0", button.text.strip
  end

  def test_menu_items_show_the_icon_svg_before_the_label
    # arrange
    configure_icons
    define_icon_actions(4)
    account = Account.create!(role: "teacher", nickname: "Mia", level: 1)

    # act
    get "/backoffice/data/accounts/#{account.id}", headers: as(1)
    items = dom.css("details.lb-menu .lb-menu-list a")

    # assert
    assert_equal 3, items.size
    items.each do |item|
      assert_equal "svg", item.children.find(&:element?).name
      assert_includes item.at_css("svg")["class"], "lb-icon"
    end
  end

  def test_action_without_icon_renders_no_svg
    # arrange
    configure_icons
    define_icon_actions(1, icon: nil)
    account = Account.create!(role: "teacher", nickname: "Mia", level: 1)

    # act
    get "/backoffice/data/accounts/#{account.id}", headers: as(1)

    # assert
    assert_empty dom.css(".lb-page-actions a.lb-button svg")
  end
end
