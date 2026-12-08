require "data_helper"

class ResourceRefreshTest < DataTest
  Resource = Lucid::Backoffice::Resource

  def build(&block)
    Class.new(Resource) do
      table :students
      class_eval(&block) if block
    end
  end

  def test_refresh_config_is_nil_without_the_dsl
    # arrange
    resource = build

    # act
    config = resource.refresh_config

    # assert
    assert_nil config
  end

  def test_refresh_seconds_is_nil_without_the_dsl
    # arrange
    resource = build

    # act
    seconds = resource.refresh_seconds({ "status" => "running" })

    # assert
    assert_nil seconds
  end

  def test_refresh_stores_the_configuration
    # arrange
    resource = build { refresh every: 15 }

    # act
    config = resource.refresh_config

    # assert
    refute_nil config
  end

  def test_refresh_accepts_a_duration
    # arrange
    resource = build { refresh every: 15.seconds }

    # act
    seconds = resource.refresh_seconds({})

    # assert
    assert_equal 15, seconds
  end

  def test_refresh_accepts_the_lower_bound_of_five_seconds
    # arrange
    resource = build { refresh every: 5 }

    # act
    seconds = resource.refresh_seconds({})

    # assert
    assert_equal 5, seconds
  end

  def test_refresh_below_five_seconds_is_a_configuration_conflict
    # arrange
    # act
    errors = [4, 1, 0, 4.9].map { |every| assert_raises(Lucid::Backoffice::Error::ConfigurationConflict) { build { refresh every: every } } }

    # assert
    assert errors.all? { |error| error.message.include?("5") }
  end

  def test_refresh_below_five_seconds_as_a_duration_is_a_configuration_conflict
    # arrange
    # act
    # assert
    assert_raises(Lucid::Backoffice::Error::ConfigurationConflict) { build { refresh every: 2.seconds } }
  end

  def test_refresh_without_while_always_refreshes
    # arrange
    resource = build { refresh every: 15 }

    # act
    seconds = resource.refresh_seconds({ "status" => "succeeded" })

    # assert
    assert_equal 15, seconds
  end

  def test_refresh_while_true_returns_the_interval
    # arrange
    resource = build { refresh every: 15, while: ->(row) { row["status"] != "succeeded" } }

    # act
    seconds = resource.refresh_seconds({ "status" => "running" })

    # assert
    assert_equal 15, seconds
  end

  def test_refresh_while_false_returns_nil
    # arrange
    resource = build { refresh every: 15, while: ->(row) { row["status"] != "succeeded" } }

    # act
    seconds = resource.refresh_seconds({ "status" => "succeeded" })

    # assert
    assert_nil seconds
  end

  def test_refresh_while_nil_result_returns_nil
    # arrange
    resource = build { refresh every: 15, while: ->(_row) { nil } }

    # act
    seconds = resource.refresh_seconds({})

    # assert
    assert_nil seconds
  end

  def test_refresh_while_receives_the_row
    # arrange
    seen = []
    resource = build { refresh every: 15, while: ->(row) { seen << row } }
    row = { "id" => 7, "status" => "running" }

    # act
    resource.refresh_seconds(row)

    # assert
    assert_equal [row], seen
  end

  def test_refresh_while_raising_returns_nil_instead_of_breaking_the_page
    # arrange
    resource = build { refresh every: 15, while: ->(_row) { raise "boom" } }

    # act
    seconds = resource.refresh_seconds({})

    # assert
    assert_nil seconds
  end

  def test_refresh_is_not_shared_between_resources
    # arrange
    with = build { refresh every: 15 }
    without = build

    # act
    values = [with.refresh_seconds({}), without.refresh_seconds({})]

    # assert
    assert_equal [15, nil], values
  end
end
