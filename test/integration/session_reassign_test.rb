require "integration_helper"
require "action_helper"

class SessionReassignIntegrationTest < PanelTest
  ACTIONS = "/backoffice/actions".freeze
  QUERY = "/backoffice/data/students/query".freeze
  LIST = "/backoffice/data/students".freeze
  REASON = "investigar chamado 123".freeze
  SECRET = "SEGREDO-UNICO-9f3a7c".freeze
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

  def configure_actions
    path = write_yaml(ActionTest::CLASSIFICATION)
    configure_panel(permissions: OPERATOR) { |config| config.classification_path = path }
    Lucid::Backoffice::Reveal.create!(operator_type: "PanelOperator", operator_id: 1, tenant_identifier: Lucid::Backoffice::Reveal.tenant_identifier(nil),
                                      category: "contact", reason: REASON, expires_at: 1.hour.from_now)
  end

  def define_secret_action
    klass = Class.new(Lucid::Backoffice::Action)
    klass.define_singleton_method(:name) { "IssueLink" }
    klass.class_eval do
      on :accounts
      label "Gerar link"
      field :role, :select, choices: -> { %w[teacher coordinator director] }
      perform { record.update!(role: role) }
      secret { |_value| SECRET }
    end
  end

  def open_preview(account)
    get "#{ACTIONS}/issue_link/new", params: { record_id: account.id, fields: { role: "coordinator" }, unlocked: %w[role] }, headers: as(1)
    snapshot = dom.at_css("input[name=snapshot]")["value"]
    nonce = dom.at_css("input[name=nonce]")["value"]
    { record_id: account.id, fields: { role: "coordinator" }, unlocked: %w[role], snapshot: snapshot, reason: REASON, nonce: nonce }
  end

  def create_account = Account.create!(role: "teacher", nickname: "Mia", level: 1)

  def test_nonce_of_the_second_preview_in_the_same_session_is_accepted
    # arrange
    configure_actions
    define_secret_action
    account = create_account
    open_preview(account)

    # act
    params = open_preview(account)
    post "#{ACTIONS}/issue_link", params: params, headers: as(1)

    # assert
    assert_response :success
    assert_includes response.body, SECRET
    assert_equal "coordinator", account.reload.role
  end

  def test_nonce_of_the_first_preview_survives_a_second_preview
    # arrange
    configure_actions
    define_secret_action
    account = create_account
    first = open_preview(account)
    open_preview(account)

    # act
    post "#{ACTIONS}/issue_link", params: first, headers: as(1)

    # assert
    assert_response :success
    assert_includes response.body, SECRET
  end

  def test_consumed_nonce_is_removed_from_the_session_and_cannot_be_reused
    # arrange
    configure_actions
    define_secret_action
    account = create_account
    open_preview(account)
    params = open_preview(account)
    post "#{ACTIONS}/issue_link", params: params, headers: as(1)
    assert_response :success
    account.reload.update!(role: "teacher")

    # act
    post "#{ACTIONS}/issue_link", params: params, headers: as(1)

    # assert
    assert_response :redirect
    refute_includes response.body, SECRET
    assert_equal "teacher", account.reload.role
  end

  def test_consuming_one_nonce_keeps_the_other_pending_nonce_valid
    # arrange
    configure_actions
    define_secret_action
    account = create_account
    other = Account.create!(role: "teacher", nickname: "Leo", level: 1)
    first = open_preview(account)
    second = open_preview(other)
    post "#{ACTIONS}/issue_link", params: second, headers: as(1)
    assert_response :success

    # act
    post "#{ACTIONS}/issue_link", params: first, headers: as(1)

    # assert
    assert_response :success
    assert_includes response.body, SECRET
  end

  def test_second_stored_query_in_the_same_session_is_persisted
    # arrange
    path = write_yaml("students:\n  email: contact\n  name: contact\n  cpf: documents\n")
    configure_panel(permissions: { 1 => %i[browse reveal view_activity] }) { |config| config.classification_path = path }
    Lucid::Backoffice::Reveal.grant(operator: PanelOperator.new(1), category: "contact", reason: REASON)
    insert_student(name: "Zeferino Distinto")
    post QUERY, params: { criteria: { search: "Zeferino" } }, headers: as(1)
    post QUERY, params: { criteria: { search: "Distinto" } }, headers: as(1)
    token = Rack::Utils.parse_query(URI(response.location).query)["q"]

    # act
    get LIST, params: { q: token }, headers: as(1)

    # assert
    assert_response :ok
    assert_equal "Distinto", dom.at_css(".lb-query input[type=search]")["value"]
  end
end
