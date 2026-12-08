require "integration_helper"
require "action_helper"

class RecordRefreshIntegrationTest < PanelTest
  def setup
    super
    Lucid::Backoffice::Resource.reset!
    Account.delete_all
    path = write_yaml(ActionTest::CLASSIFICATION)
    configure_panel(permissions: { 1 => %i[browse reveal] }) { |config| config.classification_path = path }
  end

  def teardown
    Lucid::Backoffice::Resource.reset!
    Account.delete_all
    super
  end

  def create_account(nickname) = Account.create!(role: "teacher", nickname: nickname, level: 1)

  def declare(&block)
    Class.new(Lucid::Backoffice::Resource) do
      table :accounts
      class_eval(&block) if block
    end
  end

  def refresh_node = dom.at_css("[data-lb-refresh]")

  def test_show_of_a_record_that_satisfies_while_has_the_refresh_attribute
    # arrange
    declare { refresh every: 15, while: ->(row) { row["nickname"] != "succeeded" } }
    account = create_account("running")

    # act
    get "/backoffice/data/accounts/#{account.id}", headers: as(1)

    # assert
    assert_response :ok
    assert_equal "15", refresh_node["data-lb-refresh"]
  end

  def test_show_of_a_record_that_does_not_satisfy_while_has_no_refresh_attribute
    # arrange
    declare { refresh every: 15, while: ->(row) { row["nickname"] != "succeeded" } }
    account = create_account("succeeded")

    # act
    get "/backoffice/data/accounts/#{account.id}", headers: as(1)

    # assert
    assert_response :ok
    assert_nil refresh_node
  end

  def test_show_without_while_always_has_the_refresh_attribute
    # arrange
    declare { refresh every: 30 }
    account = create_account("succeeded")

    # act
    get "/backoffice/data/accounts/#{account.id}", headers: as(1)

    # assert
    assert_equal "30", refresh_node["data-lb-refresh"]
  end

  def test_show_of_a_resource_without_refresh_has_no_refresh_attribute
    # arrange
    declare
    account = create_account("running")

    # act
    get "/backoffice/data/accounts/#{account.id}", headers: as(1)

    # assert
    assert_response :ok
    assert_nil refresh_node
  end

  def test_show_without_a_resource_has_no_refresh_attribute
    # arrange
    account = create_account("running")

    # act
    get "/backoffice/data/accounts/#{account.id}", headers: as(1)

    # assert
    assert_response :ok
    assert_nil refresh_node
  end

  def test_show_still_renders_when_while_raises
    # arrange
    declare { refresh every: 15, while: ->(_row) { raise "boom" } }
    account = create_account("running")

    # act
    get "/backoffice/data/accounts/#{account.id}", headers: as(1)

    # assert
    assert_response :ok
    assert_nil refresh_node
  end

  def test_list_never_has_the_refresh_attribute
    # arrange
    declare { refresh every: 15 }
    account = create_account("running")

    # act
    get "/backoffice/data/accounts", headers: as(1)

    # assert
    assert_response :ok
    assert_nil refresh_node
  end

  def test_the_refresh_attribute_is_only_the_number_of_seconds
    # arrange
    declare { refresh every: 15.seconds, while: ->(_row) { true } }
    account = create_account("running")

    # act
    get "/backoffice/data/accounts/#{account.id}", headers: as(1)

    # assert
    assert_match(/\A\d+\z/, refresh_node["data-lb-refresh"])
  end
end
