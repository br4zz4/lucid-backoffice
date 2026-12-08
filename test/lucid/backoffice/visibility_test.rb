require "test_helper"

class VisibilityTest < BackofficeTest
  Visibility = Lucid::Backoffice::Visibility
  Reveal = Lucid::Backoffice::Reveal
  Authorization = Lucid::Backoffice::Authorization
  Operator = Struct.new(:id)

  CATEGORIES = %w[public staff contact secret unclassified].freeze

  def setup
    super
    Reveal.delete_all
    Lucid::Backoffice::Activity::Event.unscoped.delete_all
    Lucid::Backoffice::Current.reset
  end

  def teardown
    Reveal.delete_all
    Lucid::Backoffice::Current.reset
    super
  end

  def configure_read(&authorize)
    configure_minimal do |config|
      config.categories = CATEGORIES
      config.authorize = authorize
    end
  end

  def test_read_is_a_known_permission
    # arrange
    permissions = Authorization::PERMISSIONS

    # act
    known = permissions.include?(:read)

    # assert
    assert known
  end

  def test_read_is_denied_by_default
    # arrange
    configure_minimal

    # act
    allowed = Authorization.allowed?(Operator.new(1), :read, { tenant: nil, category: "staff" })

    # assert
    refute allowed
  end

  def test_readable_is_empty_without_an_operator
    # arrange
    configure_read { |*| true }

    # act
    readable = Visibility.readable(operator: nil)

    # assert
    assert_equal [], readable
  end

  def test_readable_is_empty_by_default
    # arrange
    configure_minimal { |config| config.categories = CATEGORIES }

    # act
    readable = Visibility.readable(operator: Operator.new(1))

    # assert
    assert_equal [], readable
  end

  def test_readable_lists_the_allowed_categories
    # arrange
    configure_read { |_operator, permission, context| permission == :read && context[:category] == "staff" }

    # act
    readable = Visibility.readable(operator: Operator.new(1))

    # assert
    assert_equal %w[staff], readable
  end

  def test_readable_never_includes_public_or_unclassified
    # arrange
    configure_read { |_operator, permission, _context| permission == :read }

    # act
    readable = Visibility.readable(operator: Operator.new(1))

    # assert
    refute_includes readable, "public"
    refute_includes readable, "unclassified"
    assert_includes readable, "staff"
    assert_includes readable, "contact"
  end

  def test_readable_asks_with_tenant_and_category_context
    # arrange
    received = []
    configure_read do |operator, permission, context|
      received << [operator, permission, context]
      false
    end
    operator = Operator.new(1)

    # act
    Visibility.readable(operator: operator, tenant: "alfa")

    # assert
    assert_includes received, [operator, :read, { tenant: "alfa", category: "staff" }]
    assert_includes received, [operator, :read, { tenant: "alfa", category: "contact" }]
  end

  def test_readable_defaults_the_tenant_to_nil
    # arrange
    received = []
    configure_read do |_operator, _permission, context|
      received << context
      false
    end

    # act
    Visibility.readable(operator: Operator.new(1))

    # assert
    assert_includes received, { tenant: nil, category: "staff" }
  end

  def test_readable_is_per_tenant_context
    # arrange
    configure_read { |_operator, permission, context| permission == :read && context[:tenant].nil? && context[:category] == "staff" }
    operator = Operator.new(1)

    # act
    outside = Visibility.readable(operator: operator)
    Lucid::Backoffice::Current.reset
    inside = Visibility.readable(operator: operator, tenant: "alfa")

    # assert
    assert_equal %w[staff], outside
    assert_equal [], inside
  end

  def test_readable_is_memoized_in_the_current_request
    # arrange
    calls = 0
    configure_read do |*|
      calls += 1
      true
    end
    operator = Operator.new(1)

    # act
    Visibility.readable(operator: operator)
    after_first = calls
    Visibility.readable(operator: operator)

    # assert
    assert_equal after_first, calls
    assert_equal Visibility.readable(operator: operator), Lucid::Backoffice::Current.readable_categories
  end

  def test_visible_is_the_union_of_readable_and_revealed
    # arrange
    configure_read { |_operator, permission, context| permission == :reveal || (permission == :read && context[:category] == "staff") }
    operator = Operator.new(1)
    Reveal.grant(operator: operator, category: "contact", reason: "support ticket 1234")
    Lucid::Backoffice::Current.reset

    # act
    visible = Visibility.visible(operator: operator)

    # assert
    assert_equal %w[contact staff], visible.sort
  end

  def test_visible_without_reveals_is_just_readable
    # arrange
    configure_read { |_operator, permission, context| permission == :read && context[:category] == "staff" }

    # act
    visible = Visibility.visible(operator: Operator.new(1))

    # assert
    assert_equal %w[staff], visible
  end

  def test_visible_without_read_is_just_revealed
    # arrange
    configure_read { |_operator, permission, _context| permission == :reveal }
    operator = Operator.new(1)
    Reveal.grant(operator: operator, category: "contact", reason: "support ticket 1234")
    Lucid::Backoffice::Current.reset

    # act
    visible = Visibility.visible(operator: operator)

    # assert
    assert_equal %w[contact], visible
  end

  def test_visible_has_no_duplicates
    # arrange
    configure_read { |*| true }
    operator = Operator.new(1)
    Reveal.grant(operator: operator, category: "staff", reason: "support ticket 1234")
    Lucid::Backoffice::Current.reset

    # act
    visible = Visibility.visible(operator: operator)

    # assert
    assert_equal visible.uniq, visible
  end

  def test_reading_does_not_create_a_reveal_or_an_event
    # arrange
    configure_read { |*| true }

    # act
    Visibility.visible(operator: Operator.new(1))

    # assert
    assert_equal 0, Reveal.count
    assert_equal 0, Lucid::Backoffice::Activity::Event.unscoped.count
  end

  def test_readable_never_includes_secret_even_if_everything_is_allowed
    # arrange
    configure_read { |*| true }

    # act
    readable = Visibility.readable(operator: Operator.new(1))

    # assert
    assert_equal %w[staff contact], readable
    assert_empty readable & %w[secret public unclassified]
  end

  def test_visible_never_includes_secret_through_readable
    # arrange
    configure_read { |_operator, permission, _context| permission == :read }

    # act
    visible = Visibility.visible(operator: Operator.new(1))

    # assert
    refute_includes visible, "secret"
  end
end
