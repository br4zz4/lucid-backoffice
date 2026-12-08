require "integration_helper"

class LinkButtonIntegrationTest < PanelTest
  Resource = Lucid::Backoffice::Resource
  PUBLIC_CLASSIFICATION = "plans:\n  code: public\n  tenant_code: public\n".freeze

  def setup
    super
    Resource.reset!
    connection.execute("CREATE TABLE public.plans (id bigserial PRIMARY KEY, code varchar, tenant_code varchar, token varchar)")
  end

  def teardown
    connection.execute("DROP TABLE IF EXISTS public.plans CASCADE")
    Resource.reset!
    super
  end

  def configure_buttons(classification: PUBLIC_CLASSIFICATION)
    path = write_yaml(classification)
    configure_panel(permissions: { 1 => %i[browse enter_plan], 2 => %i[browse] }) { |config| config.classification_path = path }
  end

  def declare(&block)
    Class.new(Resource) do
      self.table :plans
      class_eval(&block)
    end
  end

  def insert_plan(code)
    quoted = connection.quote(code)
    connection.select_value("INSERT INTO public.plans (code) VALUES (#{quoted}) RETURNING id").to_i
  end

  def link_hrefs = dom.css("a.lb-link-button").map { |link| link["href"] }

  def test_invalid_declarations_raise_configuration_conflict
    # arrange
    paths = ["plans/{code}", "//evil.test/x", "/a\\b", "https://x.test/y", nil]

    # act
    raised = paths.map do |path|
      assert_raises(Lucid::Backoffice::Error::ConfigurationConflict) { declare { link_button :go, label: "Go", path: path } }
    end

    # assert
    assert_equal paths.size, raised.size
  end

  def test_placeholder_of_a_hidden_column_raises_configuration_conflict
    # arrange
    configure_buttons

    # act
    error = assert_raises(Lucid::Backoffice::Error::ConfigurationConflict) do
      declare do
        hide :code
        link_button :go, label: "Go", path: "/plans/{code}"
      end
    end

    # assert
    assert_includes error.message, "hidden"
  end

  def test_placeholder_of_a_secret_column_raises_configuration_conflict
    # arrange
    configure_buttons

    # act
    error = assert_raises(Lucid::Backoffice::Error::ConfigurationConflict) do
      declare { link_button :go, label: "Go", path: "/plans/{token}" }
    end

    # assert
    assert_includes error.message, "hidden"
  end

  def test_show_has_the_link_with_the_go_route_and_the_label
    # arrange
    configure_buttons
    declare { link_button :go, label: "Enter plan", path: "/plans/{code}" }
    id = insert_plan("p1")

    # act
    get "/backoffice/data/plans/#{id}", headers: as(1)

    # assert
    assert_response :success
    assert_equal ["/backoffice/data/plans/#{id}/go/go"], link_hrefs
    assert_includes dom.at_css("a.lb-link-button").text, "Enter plan"
    assert_includes dom.at_css("a.lb-link-button")["class"], "lb-button"
  end

  def test_list_has_one_link_per_row
    # arrange
    configure_buttons
    declare { link_button :go, label: "Enter plan", path: "/plans/{code}" }
    first = insert_plan("p1")
    second = insert_plan("p2")

    # act
    get "/backoffice/data/plans", headers: as(1)

    # assert
    assert_response :success
    assert_equal ["/backoffice/data/plans/#{first}/go/go", "/backoffice/data/plans/#{second}/go/go"], link_hrefs.sort
  end

  def test_go_redirects_to_the_panel_path_with_the_escaped_placeholder
    # arrange
    configure_buttons
    declare { link_button :go, label: "Enter plan", path: "/plans/{code}?from=list" }
    id = insert_plan("a b/c?d")

    # act
    get "/backoffice/data/plans/#{id}/go/go", headers: as(1)

    # assert
    assert_response :found
    assert_equal "/backoffice/plans/a%20b%2Fc%3Fd?from=list", URI.parse(response.headers["Location"]).request_uri
  end

  def test_without_the_permission_there_is_no_button_and_the_route_is_forbidden
    # arrange
    configure_buttons
    declare { link_button :go, label: "Enter plan", path: "/plans/{code}", permission: :enter_plan }
    id = insert_plan("p1")

    # act
    get "/backoffice/data/plans/#{id}", headers: as(2)
    hrefs = link_hrefs
    get "/backoffice/data/plans/#{id}/go/go", headers: as(2)

    # assert
    assert_empty hrefs
    assert_response :forbidden
  end

  def test_masked_column_hides_the_button_and_the_route_is_not_found
    # arrange
    configure_buttons(classification: "plans:\n  code: contact\n  tenant_code: public\n")
    declare { link_button :go, label: "Enter plan", path: "/plans/{code}" }
    id = insert_plan("p1")

    # act
    get "/backoffice/data/plans/#{id}", headers: as(1)
    hrefs = link_hrefs
    get "/backoffice/data/plans/#{id}/go/go", headers: as(1)

    # assert
    assert_empty hrefs
    assert_response :not_found
  end

  def test_unknown_button_key_is_not_found
    # arrange
    configure_buttons
    declare { link_button :go, label: "Enter plan", path: "/plans/{code}" }
    id = insert_plan("p1")

    # act
    get "/backoffice/data/plans/#{id}/go/missing", headers: as(1)

    # assert
    assert_response :not_found
  end

  def test_missing_record_is_not_found
    # arrange
    configure_buttons
    declare { link_button :go, label: "Enter plan", path: "/plans/{code}" }

    # act
    get "/backoffice/data/plans/999999/go/go", headers: as(1)

    # assert
    assert_response :not_found
  end
end
