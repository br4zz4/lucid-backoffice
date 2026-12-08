require "integration_helper"
require "action_helper"

class ActionsModalTest < PanelTest
  ACTIONS = "/backoffice/actions".freeze
  REASON = "investigar chamado 123".freeze
  SECRET = "SEGREDO-MODAL-7d1e".freeze
  MODAL = { "X-Lucid-Modal" => "1" }.freeze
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

  def create_account = Account.create!(role: "teacher", nickname: "Mia", level: 1)

  def modal(operator: 1, **extra) = as(operator).merge(MODAL).merge(extra)

  def alert_text = dom.at_css(".lb-flash-error")&.text.to_s

  def snapshot_value = dom.at_css("input[name=snapshot]")&.[]("value")

  def grant_contact_reveal
    Lucid::Backoffice::Reveal.create!(operator_type: "PanelOperator", operator_id: 1, tenant_identifier: Lucid::Backoffice::Reveal.tenant_identifier(nil),
                                      category: "contact", reason: REASON, expires_at: 1.hour.from_now)
  end

  def role_preview(account, headers: as(1))
    get "#{ACTIONS}/change_user_role/new", params: { record_id: account.id, fields: { role: "coordinator" }, unlocked: %w[role] }, headers: headers
    snapshot_value
  end

  def role_submission(account, snapshot, **overrides)
    { record_id: account.id, fields: { role: "coordinator" }, unlocked: %w[role], snapshot: snapshot, reason: REASON }.merge(overrides)
  end

  def prepare_role
    configure_actions
    grant_contact_reveal
    role_action
    account = create_account
    [account, role_preview(account)]
  end

  def refute_layout
    ["<html", "<head", "lb-main", "lb-topbar", "data-lb-action-dialog"].each { |marker| refute_includes response.body, marker }
  end

  def test_get_new_with_the_modal_header_renders_the_form_without_layout
    # arrange
    configure_actions
    role_action
    account = create_account

    # act
    get "#{ACTIONS}/change_user_role/new", params: { record_id: account.id }, headers: modal

    # assert
    assert_response :ok
    refute_layout
    assert dom.at_css("form[data-lb-action-form]")
    assert dom.at_css("select[name='fields[role]'], input#fields_role")
  end

  def test_get_new_without_the_header_keeps_the_layout
    # arrange
    configure_actions
    role_action
    account = create_account

    # act
    get "#{ACTIONS}/change_user_role/new", params: { record_id: account.id }, headers: as(1)

    # assert
    assert_response :ok
    assert_includes response.body, "<html"
    assert_includes response.body, "data-lb-action-dialog"
    assert dom.at_css("form[data-lb-action-form]")
  end

  def test_the_modal_form_has_the_same_content_as_the_page_form
    # arrange
    configure_actions
    role_action
    account = create_account
    params = { record_id: account.id, fields: { role: "coordinator" } }
    get "#{ACTIONS}/change_user_role/new", params: params, headers: as(1)
    page = dom.at_css("form[data-lb-action-form]").css("[name]").map { |node| node["name"] }.sort

    # act
    get "#{ACTIONS}/change_user_role/new", params: params, headers: modal
    inside = dom.at_css("form[data-lb-action-form]").css("[name]").map { |node| node["name"] }.sort

    # assert
    assert_equal page, inside
  end

  def test_post_preview_with_the_modal_header_renders_without_layout
    # arrange
    configure_actions
    role_action
    account = create_account

    # act
    post "#{ACTIONS}/change_user_role/preview", params: { record_id: account.id, fields: { role: "coordinator" } }, headers: modal

    # assert
    assert_response :ok
    refute_layout
    assert dom.at_css("form[data-lb-action-form]")
    assert_predicate snapshot_value, :present?
  end

  def test_cancel_link_closes_the_modal
    # arrange
    configure_actions
    role_action
    account = create_account

    # act
    get "#{ACTIONS}/change_user_role/new", params: { record_id: account.id }, headers: modal
    cancel = dom.css("form a").find { |node| node["class"].to_s.include?("lb-button-ghost") }

    # assert
    assert cancel
    assert cancel.key?("data-lb-modal-close")
  end

  def test_layout_has_a_single_action_dialog_with_a_body
    # arrange
    configure_actions

    # act
    get "/backoffice", headers: as(1)

    # assert
    assert_equal 1, dom.css("dialog[data-lb-action-dialog]").size
    assert_equal 1, dom.css("dialog[data-lb-action-dialog] [data-lb-action-dialog-body]").size
  end

  def test_success_with_the_modal_header_is_204_with_the_landing_location_and_the_notice
    # arrange
    account, snapshot = prepare_role

    # act
    post "#{ACTIONS}/change_user_role", params: role_submission(account, snapshot), headers: modal(
      "Referer" => "http://www.example.com/backoffice/data/accounts"
    )
    location = response.headers["X-Lucid-Location"]

    # assert
    assert_response :no_content
    assert_empty response.body
    assert_equal "http://www.example.com/backoffice/data/accounts", location
    assert_equal "coordinator", account.reload.role
    get location, headers: as(1)
    assert_equal I18n.t("lucid_backoffice.action_done"), flash[:notice]
  end

  def test_success_with_a_landing_record_sends_the_location_of_the_record
    # arrange
    configure_actions
    grant_contact_reveal
    define_action("CreateAccount") do
      on :accounts, collection: true
      landing :record
      perform { Account.create!(role: "teacher", nickname: "Nova", level: 1) }
    end
    get "#{ACTIONS}/create_account/new", headers: as(1)
    snapshot = snapshot_value

    # act
    post "#{ACTIONS}/create_account", params: { snapshot: snapshot, reason: REASON }, headers: modal

    # assert
    assert_response :no_content
    assert_equal "/backoffice/data/accounts/#{Account.sole.id}", response.headers["X-Lucid-Location"]
  end

  def test_success_with_a_landing_list_sends_the_location_of_the_list
    # arrange
    configure_actions
    define_action("CreateAccount") do
      on :accounts, collection: true
      landing :list
      perform { Account.create!(role: "teacher", nickname: "Nova", level: 1) }
    end
    get "#{ACTIONS}/create_account/new", headers: as(1)
    snapshot = snapshot_value

    # act
    post "#{ACTIONS}/create_account", params: { snapshot: snapshot, reason: REASON }, headers: modal

    # assert
    assert_response :no_content
    assert_equal "/backoffice/data/accounts", response.headers["X-Lucid-Location"]
  end

  def test_success_with_redirect_to_another_host_sends_it_as_the_location
    # arrange
    configure_actions
    grant_contact_reveal
    role_action { redirect_to { |_value| "https://escola-alfa.example.test/painel" } }
    account = create_account
    snapshot = role_preview(account)

    # act
    post "#{ACTIONS}/change_user_role", params: role_submission(account, snapshot), headers: modal

    # assert
    assert_response :no_content
    assert_equal "https://escola-alfa.example.test/painel", response.headers["X-Lucid-Location"]
  end

  def test_success_with_a_custom_notice_shows_it_after_following_the_location
    # arrange
    configure_actions
    grant_contact_reveal
    role_action do
      result { notice "feito pelo modal" }
      redirect_to { |_value| "/backoffice" }
    end
    account = create_account
    snapshot = role_preview(account)

    # act
    post "#{ACTIONS}/change_user_role", params: role_submission(account, snapshot), headers: modal
    get response.headers["X-Lucid-Location"], headers: as(1)

    # assert
    assert_includes dom.text, "feito pelo modal"
  end

  def test_success_without_the_header_still_redirects
    # arrange
    account, snapshot = prepare_role

    # act
    post "#{ACTIONS}/change_user_role", params: role_submission(account, snapshot), headers: as(1)

    # assert
    assert_response :redirect
    assert_nil response.headers["X-Lucid-Location"]
    assert_equal I18n.t("lucid_backoffice.action_done"), flash[:notice]
  end

  def test_failure_result_with_the_header_is_422_without_layout_and_keeps_the_fields
    # arrange
    configure_actions
    grant_contact_reveal
    failure = Struct.new(:type) { def failure? = true }
    role_action { perform { failure.new(:remote_down) } }
    account = create_account
    snapshot = role_preview(account)

    # act
    post "#{ACTIONS}/change_user_role", params: role_submission(account, snapshot), headers: modal

    # assert
    assert_response :unprocessable_entity
    refute_layout
    assert_predicate alert_text, :present?
    assert_equal "coordinator", dom.at_css("select[name='fields[role]'] option[selected]")&.[]("value")
    assert_nil response.headers["X-Lucid-Location"]
  end

  def test_wrong_confirmation_with_the_header_is_422_without_layout
    # arrange
    configure_actions
    grant_contact_reveal
    role_action { danger :high }
    account = create_account
    snapshot = role_preview(account)

    # act
    post "#{ACTIONS}/change_user_role", params: role_submission(account, snapshot, confirmation: "999999"), headers: modal

    # assert
    assert_response :unprocessable_entity
    refute_layout
    assert_includes alert_text, "confirmation"
    assert_equal "teacher", account.reload.role
  end

  def test_danger_high_preview_with_the_header_renders_the_confirm_dialog_without_layout
    # arrange
    configure_actions
    grant_contact_reveal
    role_action { danger :high }
    account = create_account

    # act
    get "#{ACTIONS}/change_user_role/new", params: { record_id: account.id, fields: { role: "coordinator" }, unlocked: %w[role] }, headers: modal
    confirm = dom.at_css("form[data-lb-action-form] dialog[data-lb-confirm-dialog]")

    # assert
    assert_response :ok
    refute_layout
    assert confirm
    assert confirm.at_css("[data-lb-confirmation]")
    assert_empty dom.css("dialog[data-lb-action-dialog]")
  end

  def test_stale_state_with_the_header_is_422_without_layout
    # arrange
    account, snapshot = prepare_role
    account.update_column(:role, "director")

    # act
    post "#{ACTIONS}/change_user_role", params: role_submission(account, snapshot), headers: modal

    # assert
    assert_response :unprocessable_entity
    refute_layout
    assert_equal I18n.t("lucid_backoffice.action_stale"), alert_text
    assert_equal "director", account.reload.role
  end

  def test_failure_without_the_header_keeps_the_layout
    # arrange
    account, snapshot = prepare_role
    account.update_column(:role, "director")

    # act
    post "#{ACTIONS}/change_user_role", params: role_submission(account, snapshot), headers: as(1)

    # assert
    assert_response :unprocessable_entity
    assert_includes response.body, "<html"
    assert_equal I18n.t("lucid_backoffice.action_stale"), alert_text
  end

  def secret_action
    define_action("IssueLink") do
      on :accounts
      label "Gerar link"
      field :role, :select, choices: -> { %w[teacher coordinator director] }
      perform { record.update!(role: role) && record.id }
      secret { |_value| SECRET }
    end
  end

  def secret_submission(account, headers)
    get "#{ACTIONS}/issue_link/new", params: { record_id: account.id, fields: { role: "coordinator" }, unlocked: %w[role] }, headers: headers
    params = { record_id: account.id, fields: { role: "coordinator" }, unlocked: %w[role], snapshot: snapshot_value, reason: REASON,
               nonce: dom.at_css("input[name=nonce]")&.[]("value") }.compact
    [params, ->(extra = headers) { post "#{ACTIONS}/issue_link", params: params, headers: extra }]
  end

  def test_secret_with_the_header_is_200_without_layout_and_not_cacheable
    # arrange
    configure_actions
    grant_contact_reveal
    secret_action
    _params, submit = secret_submission(create_account, modal)

    # act
    submit.call

    # assert
    assert_response :ok
    refute_layout
    assert_equal SECRET, dom.at_css("input[readonly]")["value"]
    assert_includes response.headers["Cache-Control"], "no-store"
    assert_nil response.headers["X-Lucid-Location"]
  end

  def test_nonce_replay_with_the_header_is_204_to_the_new_of_the_action
    # arrange
    configure_actions
    grant_contact_reveal
    secret_action
    account = create_account
    _params, submit = secret_submission(account, modal)
    submit.call

    # act
    submit.call

    # assert
    assert_response :no_content
    location = URI.parse(response.headers["X-Lucid-Location"])
    assert_equal "/backoffice/actions/issue_link/new", location.path
    assert_equal account.id.to_s, Rack::Utils.parse_query(location.query)["record_id"]
  end

  def test_nonce_replay_without_the_header_still_redirects
    # arrange
    configure_actions
    grant_contact_reveal
    secret_action
    _params, submit = secret_submission(create_account, as(1))
    submit.call

    # act
    submit.call

    # assert
    assert_response :redirect
    assert_includes response.headers["Location"], "/actions/issue_link/new"
  end

  def test_action_links_on_the_record_screen_open_in_a_modal
    # arrange
    configure_actions
    4.times do |index|
      define_action("RecordAction#{index}") { on :accounts; label "Ação #{index}"; perform { nil } }
    end
    account = create_account

    # act
    get "/backoffice/data/accounts/#{account.id}", headers: as(1)
    links = dom.css(".lb-actions a[href*='/actions/']")
    menu_links = dom.css("details.lb-menu .lb-menu-list a")

    # assert
    assert_equal 4, links.size
    assert_equal 3, menu_links.size
    assert links.all? { |link| link.key?("data-lb-modal") }
  end

  def test_collection_action_links_on_the_list_open_in_a_modal
    # arrange
    configure_actions
    define_action("ImportAccounts") { on :accounts, collection: true; label "Importar"; perform { nil } }

    # act
    get "/backoffice/data/accounts", headers: as(1)
    link = dom.at_css(".lb-page-actions a[href*='/actions/import_accounts/new']")

    # assert
    assert link
    assert link.key?("data-lb-modal")
  end
end

class Member < ActiveRecord::Base
end

class ActionsModalImpersonationTest < PanelTest
  KEY = "impersonate_members".freeze
  PERMISSIONS = %i[impersonate browse view_dashboard view_tenant].freeze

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
    Lucid::Backoffice::Resource.reset!
    Lucid::Backoffice::Action.reset!
    create_tenant_schemas
    connection.execute("CREATE TABLE alfa.members (id bigserial PRIMARY KEY, name varchar)")
    connection.execute("INSERT INTO alfa.members (id, name) VALUES (7, 'Zef')")
    ImpersonationOperator.delete_all
    ImpersonationOperator.create!(id: 1, name: "op1")
  end

  def teardown
    ImpersonationOperator.delete_all
    Lucid::Backoffice::Resource.reset!
    Lucid::Backoffice::Action.reset!
    super
  end

  def test_impersonate_icon_in_the_rows_opens_in_a_modal
    # arrange
    path = write_yaml("members:\n  name: public\n")
    configure_panel(permissions: { 1 => PERMISSIONS }, tenancy: SchemaTenancy.new) do |config|
      config.classification_path = path
      config.current_operator = ->(controller) { (id = controller.request.headers["X-Operator"]) && ImpersonationOperator.find_by(id: id) }
      config.impersonation.find_user = ->(_tenant, _id) { nil }
      config.impersonation.sign_in = ->(_controller, _user) { nil }
      config.impersonation.entry_url = ->(tenant) { "http://#{tenant.code}.example.test" }
      config.impersonation.tenant_for_request = ->(_request) { "alfa" }
    end
    Class.new(Lucid::Backoffice::Resource) do
      table :members
      impersonatable
    end

    # act
    get "/backoffice/tenants/alfa/data/members", headers: as(1)
    icon = dom.at_css("td.lb-row-links a.lb-impersonate")

    # assert
    assert icon
    assert icon.key?("data-lb-modal")
    assert_includes icon["href"], "/actions/#{KEY}/new"
  end
end
