require "action_helper"

class ActionDisplayOrderTest < ActionTest
  def setup
    super
    Action.reset!
  end

  def teardown
    Action.reset!
    super
  end

  def test_display_rank_of_a_highlighted_action_is_zero
    # arrange
    action_class = build_action("ResendInvite") { on :accounts; highlight :attention }

    # act
    rank = action_class.display_rank

    # assert
    assert_equal 0, rank
  end

  def test_display_rank_of_a_danger_high_action_is_zero_because_it_is_the_principal
    # arrange
    action_class = build_action("ResetPassword") { on :accounts; danger :high }

    # act
    rank = action_class.display_rank

    # assert
    assert_equal 0, rank
  end

  def test_display_rank_of_an_edit_action_is_one
    # arrange
    action_class = build_action("EditAccount") { on :accounts }

    # act
    rank = action_class.display_rank

    # assert
    assert_equal 1, rank
  end

  def test_display_rank_of_a_highlighted_edit_action_is_zero
    # arrange
    action_class = build_action("EditAccount") { on :accounts; highlight :lime }

    # act
    rank = action_class.display_rank

    # assert
    assert_equal 0, rank
  end

  def test_display_rank_of_a_plain_action_is_two
    # arrange
    action_class = build_action("ResendInvite") { on :accounts }

    # act
    rank = action_class.display_rank

    # assert
    assert_equal 2, rank
  end

  def test_display_rank_of_a_low_danger_action_is_three_and_it_asks_no_confirmation
    # arrange
    action_class = build_action("ArchiveAccount") { on :accounts; danger :low }
    account = create_account

    # act
    rank = action_class.display_rank
    expected = action_class.expected_confirmation(account, nil)

    # assert
    assert_equal 3, rank
    assert_nil expected
  end

  def test_display_rank_of_a_destroy_action_is_four
    # arrange
    action_class = build_action("DestroyAccount") { on :accounts; danger :high }

    # act
    rank = action_class.display_rank

    # assert
    assert_equal 4, rank
  end

  def test_display_rank_of_a_destroy_action_is_four_even_without_danger
    # arrange
    action_class = build_action("DestroyAccount") { on :accounts }

    # act
    rank = action_class.display_rank

    # assert
    assert_equal 4, rank
  end

  def test_display_rank_of_a_destroy_action_ignores_highlight
    # arrange
    action_class = build_action("DestroyAccount") { on :accounts; highlight :attention }

    # act
    rank = action_class.display_rank

    # assert
    assert_equal 4, rank
  end

  def test_display_rank_of_an_edit_action_with_danger_high_is_zero
    # arrange
    action_class = build_action("EditAccount") { on :accounts; danger :high }

    # act
    rank = action_class.display_rank

    # assert
    assert_equal 0, rank
  end

  def test_for_target_orders_principal_edit_plain_low_danger_and_destroy
    # arrange
    destroy = build_action("DestroyAccount") { on :accounts; danger :high }
    low = build_action("ArchiveAccount") { on :accounts; danger :low }
    plain = build_action("ResendInvite") { on :accounts }
    edit = build_action("EditAccount") { on :accounts }
    principal = build_action("ResetPassword") { on :accounts; danger :high }

    # act
    ordered = Action.for_target(:accounts)

    # assert
    assert_equal [principal, edit, plain, low, destroy], ordered
  end

  def test_for_target_keeps_the_declaration_order_among_equal_ranks
    # arrange
    destroy = build_action("DestroyAccount") { on :accounts; danger :high }
    second_plain = build_action("SendNotice") { on :accounts }
    low = build_action("ArchiveAccount") { on :accounts; danger :low }
    first_plain = build_action("ResendInvite") { on :accounts }
    high = build_action("ResetPassword") { on :accounts; danger :high }
    attention = build_action("Review") { on :accounts; highlight :attention }
    edit = build_action("EditAccount") { on :accounts }

    # act
    ordered = Action.for_target(:accounts)

    # assert
    assert_equal [high, attention, edit, second_plain, first_plain, low, destroy], ordered
  end

  def test_for_target_only_returns_the_actions_of_the_target
    # arrange
    build_action("DestroyAccount") { on :accounts }
    other = build_action("EditPart") { on :parts }
    account_edit = build_action("EditAccount") { on :accounts }

    # act
    ordered = [Action.for_target(:parts), Action.for_target("accounts").first]

    # assert
    assert_equal [[other], account_edit], ordered
  end
end
