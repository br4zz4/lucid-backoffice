require "integration_helper"
require "action_helper"

class ActionsConfirmColumnTest < PanelTest
  ACTIONS = "/backoffice/actions".freeze
  REASON = "investigar chamado 123".freeze
  OPERATOR = { 1 => %i[run_action reveal browse view_dashboard view_tenant] }.freeze

  def setup
    super
    Lucid::Backoffice::Action.reset!
    Account.delete_all
  end

  def teardown
    Lucid::Backoffice::Action.reset!
    Account.delete_all
    super
  end

  def configure_actions(tenancy: nil)
    path = write_yaml(ActionTest::CLASSIFICATION)
    configure_panel(permissions: OPERATOR, tenancy: tenancy) { |config| config.classification_path = path }
    Lucid::Backoffice::Reveal.create!(operator_type: "PanelOperator", operator_id: 1, tenant_identifier: Lucid::Backoffice::Reveal.tenant_identifier(nil),
                                      category: "contact", reason: REASON, expires_at: 1.hour.from_now)
  end

  def define_action(name = "ChangeUserRole", &body)
    klass = Class.new(Lucid::Backoffice::Action)
    klass.define_singleton_method(:name) { name }
    klass.class_eval(&body)
    klass
  end

  def column_action(column: :nickname)
    define_action do
      on :accounts
      label "Corrigir papel"
      danger :high, confirm: column
      field :role, :select, choices: -> { %w[teacher coordinator director] }
      perform { record.update!(role: role) }
    end
  end

  def create_account(**attributes) = Account.create!({ role: "teacher", nickname: "escola-alfa", level: 1 }.merge(attributes))

  def snapshot_value = dom.at_css("input[name=snapshot]")&.[]("value")

  def alert_text = dom.at_css(".lb-flash-error")&.text.to_s

  def preview(account, headers: as(1))
    get "#{ACTIONS}/change_user_role/new", params: { record_id: account.id, fields: { role: "coordinator" }, unlocked: %w[role] }, headers: headers
  end

  def submission(account, snapshot, **overrides)
    { record_id: account.id, fields: { role: "coordinator" }, unlocked: %w[role], snapshot: snapshot, reason: REASON }.merge(overrides)
  end

  def test_preview_expects_the_value_of_the_column
    # arrange
    configure_actions
    column_action
    account = create_account(nickname: "escola-alfa")

    # act
    preview(account)

    # assert
    assert_response :ok
    assert_equal "escola-alfa", dom.at_css("form[data-lb-action-form]")["data-lb-expected"]
    assert dom.at_css("input[name=confirmation][data-lb-confirmation]")
  end

  def test_preview_label_shows_the_value_of_the_column_and_not_the_id
    # arrange
    configure_actions
    column_action
    account = create_account(nickname: "escola-alfa")

    # act
    preview(account)
    label = dom.css("dialog[data-lb-confirm-dialog] label").map(&:text).join(" ")

    # assert
    assert_includes label, "escola-alfa"
    refute_includes label, account.id.to_s
  end

  def test_preview_escapes_the_value_of_the_column
    # arrange
    configure_actions
    column_action
    account = create_account(nickname: "<i>x</i>")

    # act
    preview(account)

    # assert
    assert_equal "<i>x</i>", dom.at_css("form[data-lb-action-form]")["data-lb-expected"]
    assert_empty dom.css("dialog[data-lb-confirm-dialog] label i")
    refute_includes response.body, "<label><i>x</i>"
  end

  def test_execute_with_the_value_of_the_column_runs
    # arrange
    configure_actions
    column_action
    account = create_account(nickname: "escola-alfa")
    preview(account)
    snapshot = snapshot_value

    # act
    post "#{ACTIONS}/change_user_role", params: submission(account, snapshot, confirmation: "escola-alfa"), headers: as(1)

    # assert
    assert_response :redirect
    assert_equal "coordinator", account.reload.role
  end

  def test_execute_with_the_record_id_is_refused_and_nothing_changes
    # arrange
    configure_actions
    column_action
    account = create_account(nickname: "escola-alfa")
    preview(account)
    snapshot = snapshot_value

    # act
    post "#{ACTIONS}/change_user_role", params: submission(account, snapshot, confirmation: account.id.to_s), headers: as(1)

    # assert
    assert_response :unprocessable_entity
    assert_includes alert_text, "confirmation"
    assert_equal "teacher", account.reload.role
  end

  def test_execute_with_another_text_or_without_confirmation_is_refused
    # arrange
    configure_actions
    column_action
    account = create_account(nickname: "escola-alfa")
    preview(account)
    snapshot = snapshot_value

    # act
    statuses = [{ confirmation: "escola-beta" }, {}].map do |extra|
      post "#{ACTIONS}/change_user_role", params: submission(account, snapshot, **extra), headers: as(1)
      response.status
    end

    # assert
    assert_equal [422, 422], statuses
    assert_equal "teacher", account.reload.role
  end

  def test_execute_with_the_modal_header_and_the_right_value_is_204
    # arrange
    configure_actions
    column_action
    account = create_account(nickname: "escola-alfa")
    preview(account)
    snapshot = snapshot_value

    # act
    post "#{ACTIONS}/change_user_role", params: submission(account, snapshot, confirmation: "escola-alfa"), headers: as(1).merge("X-Lucid-Modal" => "1")

    # assert
    assert_response :no_content
    assert_equal "coordinator", account.reload.role
  end

  def test_danger_high_without_confirm_still_expects_the_record_id
    # arrange
    configure_actions
    define_action do
      on :accounts
      danger :high
      field :role, :select, choices: -> { %w[teacher coordinator director] }
      perform { record.update!(role: role) }
    end
    account = create_account(nickname: "escola-alfa")

    # act
    preview(account)
    expected = dom.at_css("form[data-lb-action-form]")["data-lb-expected"]
    snapshot = snapshot_value
    post "#{ACTIONS}/change_user_role", params: submission(account, snapshot, confirmation: "escola-alfa"), headers: as(1)
    refused = response.status
    post "#{ACTIONS}/change_user_role", params: submission(account, snapshot, confirmation: account.id.to_s), headers: as(1)

    # assert
    assert_equal account.id.to_s, expected
    assert_equal 422, refused
    assert_response :redirect
    assert_equal "coordinator", account.reload.role
  end

  def test_danger_high_on_a_tenant_without_confirm_still_expects_the_tenant_identifier
    # arrange
    configure_actions(tenancy: FakeTenancy.new)
    define_action("RebuildIndex") { on :tenant; danger :high; perform { nil } }

    # act
    get "#{ACTIONS}/rebuild_index/new", params: { tenant_id: "alfa" }, headers: as(1)

    # assert
    assert_equal "alfa", dom.at_css("form[data-lb-action-form]")["data-lb-expected"]
  end

  def test_normal_danger_has_no_confirmation
    # arrange
    configure_actions
    define_action do
      on :accounts
      field :role, :select, choices: -> { %w[teacher coordinator director] }
      perform { record.update!(role: role) }
    end
    account = create_account

    # act
    preview(account)

    # assert
    assert_nil dom.at_css("input[name=confirmation]")
    assert_empty dom.css("dialog[data-lb-confirm-dialog]")
  end
end
