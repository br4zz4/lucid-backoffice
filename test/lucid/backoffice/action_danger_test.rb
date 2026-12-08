require "action_helper"

class ActionDangerTest < ActionTest
  def confirm_action(&extra)
    role_action do
      danger :high, confirm: :nickname
      class_eval(&extra) if extra
    end
  end

  def test_confirm_column_is_nil_by_default
    # arrange
    action_class = role_action

    # act
    column = action_class.confirm_column

    # assert
    assert_nil column
  end

  def test_confirm_column_is_nil_for_danger_without_confirm
    # arrange
    action_class = role_action { danger :high }

    # act
    values = [action_class.danger, action_class.confirm_column]

    # assert
    assert_equal [:high, nil], values
  end

  def test_danger_with_confirm_keeps_the_level_and_stores_the_column
    # arrange
    action_class = confirm_action

    # act
    values = [action_class.danger, action_class.confirm_column]

    # assert
    assert_equal [:high, :nickname], values
  end

  def test_expected_confirmation_is_nil_for_normal_danger
    # arrange
    configure_actions
    account = create_account

    # act
    expected = role_action.expected_confirmation(account, nil)

    # assert
    assert_nil expected
  end

  def test_expected_confirmation_is_the_column_value_with_confirm
    # arrange
    configure_actions
    account = create_account(nickname: "escola-alfa")

    # act
    expected = confirm_action.expected_confirmation(account, nil)

    # assert
    assert_equal "escola-alfa", expected.to_s
  end

  def test_expected_confirmation_follows_the_current_value_of_the_column
    # arrange
    configure_actions
    account = create_account(nickname: "antes")
    action_class = confirm_action
    account.update!(nickname: "depois")

    # act
    expected = action_class.expected_confirmation(account.reload, nil)

    # assert
    assert_equal "depois", expected.to_s
  end

  def test_expected_confirmation_for_a_column_missing_in_the_record_is_a_configuration_conflict
    # arrange
    configure_actions
    account = create_account
    action_class = role_action { danger :high, confirm: :subdomain }

    # act
    error = assert_raises(Lucid::Backoffice::Error::ConfigurationConflict) { action_class.expected_confirmation(account, nil) }

    # assert
    assert_includes error.message, "subdomain"
  end

  def test_expected_confirmation_without_confirm_is_the_record_id
    # arrange
    configure_actions
    account = create_account
    action_class = role_action { danger :high }

    # act
    expected = action_class.expected_confirmation(account, nil)

    # assert
    assert_equal account.id.to_s, expected.to_s
  end

  def test_expected_confirmation_without_confirm_on_a_tenant_is_the_tenant_identifier
    # arrange
    configure_actions
    Lucid::Backoffice.configuration.tenancy = TenantAdapter.new
    action_class = build_action("DropSchema") { on :tenant; danger :high; perform { :done } }

    # act
    expected = action_class.expected_confirmation(nil, { slug: "school_a" })

    # assert
    assert_equal "school_a", expected.to_s
  end

  def test_runner_runs_when_the_confirmation_is_the_column_value
    # arrange
    configure_actions
    account = create_account(nickname: "escola-alfa")

    # act
    result = run_action(confirm_action, record: account, params: { role: "coordinator" }, confirmation: "escola-alfa")

    # assert
    assert_equal [:ok, "coordinator"], [result.status, account.reload.role]
  end

  def test_runner_refuses_the_record_id_when_confirm_is_a_column
    # arrange
    configure_actions
    account = create_account(nickname: "escola-alfa")

    # act
    result = run_action(confirm_action, record: account, params: { role: "coordinator" }, confirmation: account.id.to_s)

    # assert
    assert_equal [:invalid, "confirmation does not match", "teacher", 0], [result.status, result.message, account.reload.role, action_events.size]
  end

  def test_runner_refuses_another_text_and_a_blank_confirmation
    # arrange
    configure_actions
    account = create_account(nickname: "escola-alfa")
    action_class = confirm_action

    # act
    results = ["escola-beta", ""].map { |text| run_action(action_class, record: account, params: { role: "coordinator" }, confirmation: text) }

    # assert
    assert_equal [:invalid, :invalid], results.map(&:status)
    assert_equal ["teacher", 0], [account.reload.role, action_events.size]
  end

  def test_runner_refuses_when_the_column_is_blank_even_with_a_blank_confirmation
    # arrange
    configure_actions
    account = create_account(nickname: "")

    # act
    result = run_action(confirm_action, record: account, params: { role: "coordinator" }, confirmation: "")

    # assert
    assert_equal [:invalid, "teacher"], [result.status, account.reload.role]
  end

  def test_runner_without_confirm_still_requires_the_record_id
    # arrange
    configure_actions
    account = create_account(nickname: "escola-alfa")
    action_class = role_action { danger :high }

    # act
    wrong = run_action(action_class, record: account, params: { role: "coordinator" }, confirmation: "escola-alfa")
    right = run_action(action_class, record: account, params: { role: "coordinator" }, confirmation: account.id.to_s)

    # assert
    assert_equal [:invalid, :ok], [wrong.status, right.status]
  end
end
