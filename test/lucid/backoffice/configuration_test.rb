require "test_helper"

class ConfigurationTest < BackofficeTest
  def test_configure_fails_without_current_operator
    # arrange
    # act
    error = assert_raises(Lucid::Backoffice::Error::ConfigurationConflict) do
      Lucid::Backoffice.configure { |config| config.authenticate = ->(_request) { true } }
    end

    # assert
    assert_includes error.message, "current_operator"
  end

  def test_configure_fails_without_authenticate
    # arrange
    # act
    error = assert_raises(Lucid::Backoffice::Error::ConfigurationConflict) do
      Lucid::Backoffice.configure { |config| config.current_operator = ->(_request) { :operator } }
    end

    # assert
    assert_includes error.message, "authenticate"
  end

  def test_configure_fails_when_current_operator_is_not_callable
    # arrange
    # act
    error = assert_raises(Lucid::Backoffice::Error::ConfigurationConflict) do
      Lucid::Backoffice.configure do |config|
        config.current_operator = :operator
        config.authenticate = ->(_request) { true }
      end
    end

    # assert
    assert_includes error.message, "current_operator"
  end

  def test_configure_returns_configuration_when_valid
    # arrange
    # act
    result = configure_minimal

    # assert
    assert_same Lucid::Backoffice.configuration, result
  end

  def test_authorize_denies_everything_by_default
    # arrange
    configure_minimal

    # act
    allowed = Lucid::Backoffice.configuration.authorize.call(:operator, :browse, nil)

    # assert
    assert_equal false, allowed
  end

  def test_authorize_accepts_a_callable
    # arrange
    configure_minimal { |config| config.authorize = ->(_operator, permission, _context) { permission == :browse } }

    # act
    allowed = Lucid::Backoffice.configuration.authorize.call(:operator, :browse, nil)
    denied = Lucid::Backoffice.configuration.authorize.call(:operator, :reveal, nil)

    # assert
    assert_equal true, allowed
    assert_equal false, denied
  end

  def test_authorize_rejects_a_non_callable
    # arrange
    config = Lucid::Backoffice::Configuration.new

    # act
    error = assert_raises(Lucid::Backoffice::Error::ConfigurationConflict) { config.authorize = "allow" }

    # assert
    assert_includes error.message, "authorize"
  end

  def test_configure_fails_when_classification_path_does_not_exist
    # arrange
    missing = File.join(Dir.mktmpdir, "missing.yml")

    # act
    error = assert_raises(Lucid::Backoffice::Error::ConfigurationConflict) do
      configure_minimal { |config| config.classification_path = missing }
    end

    # assert
    assert_includes error.message, "classification_path"
  end

  def test_configure_fails_when_categories_lack_public
    # arrange
    # act
    error = assert_raises(Lucid::Backoffice::Error::ConfigurationConflict) do
      configure_minimal { |config| config.categories = %w[contact unclassified] }
    end

    # assert
    assert_includes error.message, "categories"
  end

  def test_configure_fails_when_categories_lack_unclassified
    # arrange
    # act
    error = assert_raises(Lucid::Backoffice::Error::ConfigurationConflict) do
      configure_minimal { |config| config.categories = %w[public contact] }
    end

    # assert
    assert_includes error.message, "categories"
  end

  def test_configure_fails_naming_the_key_of_an_unknown_category_in_the_yaml
    # arrange
    path = write_yaml("students:\n  cpf: documentos\n")

    # act
    error = assert_raises(Lucid::Backoffice::Error::ConfigurationConflict) do
      configure_minimal { |config| config.classification_path = path }
    end

    # assert
    assert_includes error.message, "students.cpf"
  end

  def test_configure_accepts_a_custom_category_present_in_the_yaml
    # arrange
    path = write_yaml("students:\n  cpf: documentos\n")

    # act
    configure_minimal do |config|
      config.categories = %w[public documentos unclassified]
      config.classification_path = path
    end

    # assert
    assert_equal "documentos", Lucid::Backoffice::Classification.category_for("students", "cpf")
  end

  def test_defaults
    # arrange
    # act
    config = Lucid::Backoffice::Configuration.new

    # assert
    assert_equal :none, config.tenancy
    assert_equal 25, config.page_size
    assert_equal :get, config.sign_out_method
    assert_includes config.categories, "public"
    assert_includes config.categories, "unclassified"
  end

  def conflict = Lucid::Backoffice::Error::ConfigurationConflict

  def test_appearance_defaults
    # arrange
    # act
    config = Lucid::Backoffice::Configuration.new

    # assert
    assert_nil config.brand_color
    assert_equal({}, config.theme)
    assert_equal :default, config.stylesheet
    assert_empty config.extra_stylesheets
  end

  def test_brand_color_accepts_hex_and_nil
    # arrange
    config = Lucid::Backoffice::Configuration.new

    # act
    config.brand_color = "#abc"
    short = config.brand_color
    config.brand_color = "#AABBCC"
    long = config.brand_color
    config.brand_color = nil

    # assert
    assert_equal "#abc", short
    assert_equal "#AABBCC", long
    assert_nil config.brand_color
  end

  def test_brand_color_rejects_invalid_values
    # arrange
    config = Lucid::Backoffice::Configuration.new
    invalid = ["red", "#ggg", "#12345", "ff0066", "#fff;}", 123, ""]

    # act
    results = invalid.map { |value| assert_raises(conflict) { config.brand_color = value }.message }

    # assert
    assert(results.all? { _1.include?("brand_color") })
    assert_nil config.brand_color
  end

  def test_theme_setter_stores_normalized_tokens
    # arrange
    config = Lucid::Backoffice::Configuration.new

    # act
    config.theme = { "bg" => "#111", radius: 4 }

    # assert
    assert_equal({ bg: "#111", radius: "4" }, config.theme)
  end

  def test_theme_setter_rejects_unknown_tokens_and_keeps_previous_value
    # arrange
    config = Lucid::Backoffice::Configuration.new
    config.theme = { bg: "#111" }

    # act
    error = assert_raises(conflict) { config.theme = { bg: "#222", nope: "1px" } }

    # assert
    assert_includes error.message, "nope"
    assert_equal({ bg: "#111" }, config.theme)
  end

  def test_theme_setter_rejects_non_hash
    # arrange
    config = Lucid::Backoffice::Configuration.new

    # act
    error = assert_raises(conflict) { config.theme = "bg" }

    # assert
    assert_includes error.message, "Hash"
  end

  def test_theme_setter_rejects_unsafe_values
    # arrange
    config = Lucid::Backoffice::Configuration.new

    # act
    # assert
    assert_raises(conflict) { config.theme = { bg: "red;}</style><script>" } }
    assert_raises(conflict) { config.theme = { bg: "url(http://x)" } }
  end

  def test_color_schemes_default_to_dark_and_light
    # arrange
    # act
    config = Lucid::Backoffice::Configuration.new

    # assert
    assert_equal %i[dark light], config.color_schemes
  end

  def test_color_schemes_normalizes_strings_to_symbols
    # arrange
    config = Lucid::Backoffice::Configuration.new

    # act
    config.color_schemes = %w[light dark]
    both = config.color_schemes
    config.color_schemes = ["dark"]

    # assert
    assert_equal %i[light dark], both
    assert_equal [:dark], config.color_schemes
  end

  def test_color_schemes_rejects_unknown_scheme_citing_it
    # arrange
    config = Lucid::Backoffice::Configuration.new

    # act
    error = assert_raises(conflict) { config.color_schemes = [:sepia] }

    # assert
    assert_includes error.message, "sepia"
    assert_equal %i[dark light], config.color_schemes
  end

  def test_color_schemes_rejects_empty_and_duplicate_lists
    # arrange
    config = Lucid::Backoffice::Configuration.new

    # act
    # assert
    assert_raises(conflict) { config.color_schemes = [] }
    assert_raises(conflict) { config.color_schemes = %i[dark dark] }
    assert_equal %i[dark light], config.color_schemes
  end

  def test_theme_accepts_nested_scheme_hashes
    # arrange
    config = Lucid::Backoffice::Configuration.new

    # act
    config.theme = { radius: "6px", light: { bg: "#fafafa" }, "dark" => { bg: "#101010" } }

    # assert
    assert_equal "6px", config.theme[:radius]
    assert_equal({ bg: "#fafafa" }, config.theme[:light])
    assert_equal({ bg: "#101010" }, config.theme[:dark])
  end

  def test_theme_rejects_unknown_token_inside_a_scheme
    # arrange
    config = Lucid::Backoffice::Configuration.new

    # act
    error = assert_raises(conflict) { config.theme = { light: { foo: "x" } } }

    # assert
    assert_includes error.message, "foo"
    assert_equal({}, config.theme)
  end

  def test_theme_rejects_unsafe_value_inside_a_scheme
    # arrange
    config = Lucid::Backoffice::Configuration.new

    # act
    # assert
    assert_raises(conflict) { config.theme = { dark: { bg: "red;}</style><script>" } } }
  end

  def test_stylesheet_accepts_default_nil_path_url_and_list
    # arrange
    config = Lucid::Backoffice::Configuration.new

    # act
    config.stylesheet = "/mine.css"
    path = config.stylesheet
    config.stylesheet = ["/a.css", "https://cdn.example/b.css"]
    list = config.stylesheet
    config.stylesheet = nil
    none = config.stylesheet
    config.stylesheet = :default

    # assert
    assert_equal "/mine.css", path
    assert_equal ["/a.css", "https://cdn.example/b.css"], list
    assert_nil none
    assert_equal :default, config.stylesheet
  end

  def test_stylesheet_resets_to_default
    # arrange
    config = Lucid::Backoffice::Configuration.new
    config.stylesheet = "/mine.css"

    # act
    config.stylesheet = :default

    # assert
    assert_equal :default, config.stylesheet
  end

  def test_stylesheet_rejects_mixing_default_with_paths
    # arrange
    config = Lucid::Backoffice::Configuration.new

    # act
    error = assert_raises(conflict) { config.stylesheet = [:default, "/mine.css"] }

    # assert
    assert_includes error.message, "default"
    assert_equal :default, config.stylesheet
  end

  def test_stylesheet_rejects_bad_references
    # arrange
    config = Lucid::Backoffice::Configuration.new
    bad = ["javascript:alert(1)", "x.css", "/a b.css", "/a\"onload=x.css", "data:text/css,a{}", 5]

    # act
    # assert
    bad.each do |reference|
      assert_raises(conflict, reference.inspect) { config.stylesheet = reference }
      assert_raises(conflict, reference.inspect) { config.extra_stylesheets = [reference] }
    end
  end

  def test_extra_stylesheets_setter_wraps_single_value_and_resets
    # arrange
    config = Lucid::Backoffice::Configuration.new

    # act
    config.extra_stylesheets = "/extra.css"
    single = config.extra_stylesheets
    config.extra_stylesheets = nil

    # assert
    assert_equal ["/extra.css"], single
    assert_empty config.extra_stylesheets
  end

  def test_stylesheet_urls_for_default_replacement_and_none
    # arrange
    config = Lucid::Backoffice::Configuration.new
    config.extra_stylesheets = ["/extra.css"]

    # act
    default = config.stylesheet_urls("/gem.css")
    config.stylesheet = ["/a.css", "/b.css"]
    replaced = config.stylesheet_urls("/gem.css")
    config.stylesheet = nil
    none = config.stylesheet_urls("/gem.css")

    # assert
    assert_equal ["/gem.css", "/extra.css"], default
    assert_equal ["/a.css", "/b.css", "/extra.css"], replaced
    assert_equal ["/extra.css"], none
  end

  def test_stylesheet_rejects_protocol_relative_urls
    # arrange
    config = Lucid::Backoffice::Configuration.new
    reference = "//evil.example/x.css"

    # act
    stylesheet_error = assert_raises(conflict) { config.stylesheet = reference }
    list_error = assert_raises(conflict) { config.stylesheet = ["/ok.css", reference] }
    extra_error = assert_raises(conflict) { config.extra_stylesheets = [reference] }

    # assert
    [stylesheet_error, list_error, extra_error].each { assert_includes _1.message, reference }
    assert_equal :default, config.stylesheet
    assert_empty config.extra_stylesheets
  end

  def test_raise_render_errors_defaults_to_true_in_the_test_environment
    # arrange
    # act
    config = Lucid::Backoffice::Configuration.new

    # assert
    assert_equal Rails.env.test?, config.raise_render_errors
    assert_equal true, config.raise_render_errors
  end

  def test_raise_render_errors_can_be_turned_off
    # arrange
    config = Lucid::Backoffice::Configuration.new

    # act
    config.raise_render_errors = false

    # assert
    assert_equal false, config.raise_render_errors
  end

  def test_tenant_color_defaults_to_nil
    # arrange
    # act
    config = configure_minimal

    # assert
    assert_nil config.tenant_color
  end

  def test_tenant_color_accepts_a_callable
    # arrange
    callable = ->(_tenant) { :magenta }

    # act
    config = configure_minimal { |c| c.tenant_color = callable }

    # assert
    assert_same callable, config.tenant_color
    assert_equal :magenta, config.tenant_color.call(:any)
  end

  def test_dashboard_activity_defaults_to_true
    # arrange
    # act
    config = configure_minimal

    # assert
    assert_equal true, config.dashboard_activity
  end

  def test_dashboard_activity_can_be_turned_off
    # arrange
    config = Lucid::Backoffice::Configuration.new

    # act
    config.dashboard_activity = false

    # assert
    assert_equal false, config.dashboard_activity
  end


  def test_diagnostic_defaults
    # arrange
    # act
    config = Lucid::Backoffice::Configuration.new

    # assert
    assert_respond_to config.diagnostics, :call
    assert_equal Rails.env.development?, config.diagnostics.call
    assert_equal false, config.diagnostic_events
    assert_equal 200, config.slow_query_ms
    assert_equal 5, config.n_plus_one_threshold
    assert_equal 50, config.query_count_threshold
  end

  def test_diagnostics_accepts_a_callable
    # arrange
    config = Lucid::Backoffice::Configuration.new

    # act
    config.diagnostics = -> { true }

    # assert
    assert_equal true, config.diagnostics.call
  end

  def test_validate_rejects_diagnostics_that_is_not_callable
    # arrange
    config = valid_config
    config.diagnostics = true

    # act
    error = assert_raises(conflict) { config.validate! }

    # assert
    assert_includes error.message, "diagnostics"
  end

  def test_validate_rejects_limits_that_are_not_positive_integers
    # arrange
    # act
    # assert
    %i[slow_query_ms n_plus_one_threshold query_count_threshold].each do |limit|
      [0, -1, 1.5, "10", nil].each do |value|
        config = valid_config
        config.public_send(:"#{limit}=", value)

        error = assert_raises(conflict, "#{limit} = #{value.inspect}") { config.validate! }

        assert_includes error.message, limit.to_s
      end
    end
  end

  def test_validate_rejects_diagnostic_events_that_is_not_a_boolean
    # arrange
    config = valid_config
    config.diagnostic_events = "yes"

    # act
    error = assert_raises(conflict) { config.validate! }

    # assert
    assert_includes error.message, "diagnostic_events"
  end

  def test_validate_accepts_custom_diagnostic_settings
    # arrange
    config = valid_config
    config.diagnostics = -> { Rails.env.development? || Rails.env.staging? }
    config.diagnostic_events = true
    config.slow_query_ms = 50
    config.n_plus_one_threshold = 3
    config.query_count_threshold = 10

    # act
    result = config.validate!

    # assert
    assert_same config, result
  end

  def valid_config
    config = Lucid::Backoffice::Configuration.new
    config.current_operator = ->(_request) { :operator }
    config.authenticate = ->(_request) { true }
    config
  end

  def build_config(value)
    config = Lucid::Backoffice::Configuration.new
    config.require_reason = value
    config
  end

  def required_kinds(config)
    %i[reveal action impersonation].select { |kind| config.reason_required?(kind) }
  end

  def test_reason_disabled_constant
    # arrange
    # act
    value = Lucid::Backoffice::REASON_DISABLED

    # assert
    assert_equal "reason disabled", value
  end

  def test_require_reason_defaults_to_every_kind
    # arrange
    config = Lucid::Backoffice::Configuration.new

    # act
    kinds = required_kinds(config)

    # assert
    assert_equal %i[reveal action impersonation], kinds
  end

  def test_require_reason_false_disables_every_kind
    # arrange
    # act
    config = build_config(false)

    # assert
    assert_empty required_kinds(config)
  end

  def test_require_reason_true_requires_every_kind
    # arrange
    # act
    config = build_config(true)

    # assert
    assert_equal %i[reveal action impersonation], required_kinds(config)
  end

  def test_require_reason_hash_disables_only_the_given_kind
    # arrange
    # act
    config = build_config(action: false)

    # assert
    assert_equal %i[reveal impersonation], required_kinds(config)
  end

  def test_require_reason_hash_accepts_string_keys
    # arrange
    # act
    config = build_config("reveal" => false, "impersonation" => false)

    # assert
    assert_equal %i[action], required_kinds(config)
  end

  def test_require_reason_hash_missing_key_is_true
    # arrange
    # act
    config = build_config(reveal: true)

    # assert
    assert_equal %i[reveal action impersonation], required_kinds(config)
  end

  def test_require_reason_unknown_key_is_a_configuration_conflict_citing_it
    # arrange
    config = Lucid::Backoffice::Configuration.new

    # act
    error = assert_raises(Lucid::Backoffice::Error::ConfigurationConflict) { config.require_reason = { revel: false } }

    # assert
    assert_includes error.message, "revel"
  end

  def test_require_reason_non_boolean_value_is_a_configuration_conflict_citing_it
    # arrange
    config = Lucid::Backoffice::Configuration.new

    # act
    error = assert_raises(Lucid::Backoffice::Error::ConfigurationConflict) { config.require_reason = { action: "no" } }

    # assert
    assert_includes error.message, "no"
  end

  def test_require_reason_other_types_are_a_configuration_conflict
    # arrange
    config = Lucid::Backoffice::Configuration.new

    # act
    errors = [nil, "yes", 1, [:reveal]].map do |value|
      assert_raises(Lucid::Backoffice::Error::ConfigurationConflict) { config.require_reason = value }
    end

    # assert
    assert_equal 4, errors.size
  end

  def test_configure_block_with_invalid_require_reason_fails
    # arrange
    # act
    error = assert_raises(Lucid::Backoffice::Error::ConfigurationConflict) do
      configure_minimal { |config| config.require_reason = { revel: false } }
    end

    # assert
    assert_includes error.message, "revel"
  end

  def test_resolve_reason_strips_a_typed_reason
    # arrange
    config = build_config(true)

    # act
    reason = config.resolve_reason(:action, "  cliente pediu estorno  ")

    # assert
    assert_equal "cliente pediu estorno", reason
  end

  def test_resolve_reason_keeps_a_typed_reason_when_the_kind_is_disabled
    # arrange
    config = build_config(false)

    # act
    reason = config.resolve_reason(:action, " cliente pediu estorno ")

    # assert
    assert_equal "cliente pediu estorno", reason
  end

  def test_resolve_reason_blank_with_the_kind_disabled_is_reason_disabled
    # arrange
    config = build_config(action: false)

    # act
    reasons = [nil, "", "   "].map { |value| config.resolve_reason(:action, value) }

    # assert
    assert_equal ["reason disabled"] * 3, reasons
  end

  def test_resolve_reason_blank_with_the_kind_required_stays_blank
    # arrange
    config = build_config(action: false)

    # act
    reasons = [nil, "", "   "].map { |value| config.resolve_reason(:reveal, value) }

    # assert
    assert_equal [""] * 3, reasons
  end

  def test_resolve_reason_with_the_kind_required_treats_reason_disabled_as_blank
    # arrange
    config = build_config(true)

    # act
    reasons = ["reason disabled", "  Reason Disabled  ", "REASON DISABLED"].map { |value| config.resolve_reason(:action, value) }

    # assert
    assert_equal [""] * 3, reasons
  end

  def test_resolve_reason_with_the_kind_waived_keeps_a_typed_reason_disabled_text
    # arrange
    config = build_config(false)

    # act
    reason = config.resolve_reason(:action, "reason disabled")

    # assert
    assert_equal "reason disabled", reason
  end

  def test_app_link_hosts_accepts_strings_and_regexps
    # arrange
    # act
    config = configure_minimal { |c| c.app_link_hosts = ["app.test", /\.app\.test\z/] }

    # assert
    assert_equal ["app.test", /\.app\.test\z/], config.app_link_hosts
  end

  def test_app_link_hosts_rejects_a_non_array
    # arrange
    # act
    error = assert_raises(Lucid::Backoffice::Error::ConfigurationConflict) do
      configure_minimal { |c| c.app_link_hosts = "app.test" }
    end

    # assert
    assert_includes error.message, "app_link_hosts"
  end

  def test_app_link_hosts_rejects_other_entries
    # arrange
    # act
    error = assert_raises(Lucid::Backoffice::Error::ConfigurationConflict) do
      configure_minimal { |c| c.app_link_hosts = ["app.test", :sym] }
    end

    # assert
    assert_includes error.message, "app_link_hosts"
  end

  def test_shared_app_link_accepts_http_strings_and_callables
    # arrange
    # act
    https = configure_minimal { |c| c.shared_app_link = "https://shared.test" }.shared_app_link
    http = configure_minimal { |c| c.shared_app_link = "http://shared.test" }.shared_app_link
    callable = configure_minimal { |c| c.shared_app_link = -> { "https://x.test" } }.shared_app_link

    # assert
    assert_equal "https://shared.test", https
    assert_equal "http://shared.test", http
    assert callable.respond_to?(:call)
  end

  def test_shared_app_link_rejects_other_values
    # arrange
    # act
    errors = ["/relative", "ftp://x.test", "javascript:alert(1)", :sym].map do |value|
      assert_raises(Lucid::Backoffice::Error::ConfigurationConflict) { configure_minimal { |c| c.shared_app_link = value } }
    end

    # assert
    errors.each { |error| assert_includes error.message, "shared_app_link" }
  end

  def test_tenant_app_link_accepts_a_callable
    # arrange
    # act
    config = configure_minimal { |c| c.tenant_app_link = ->(tenant) { "https://#{tenant}.test" } }

    # assert
    assert config.tenant_app_link.respond_to?(:call)
  end

  def test_tenant_app_link_rejects_a_non_callable
    # arrange
    # act
    error = assert_raises(Lucid::Backoffice::Error::ConfigurationConflict) do
      configure_minimal { |c| c.tenant_app_link = "https://x.test" }
    end

    # assert
    assert_includes error.message, "tenant_app_link"
  end

  def test_resolve_reason_required_override_keeps_blank_when_kind_is_waived
    # arrange
    config = build_config(false)

    # act
    blank = config.resolve_reason(:action, "  ", required: true)
    fixed = config.resolve_reason(:action, "reason disabled", required: true)
    typed = config.resolve_reason(:action, " motivo ", required: true)

    # assert
    assert_equal ["", "", "motivo"], [blank, fixed, typed]
  end

  def test_resolve_reason_not_required_override_returns_reason_disabled_when_blank
    # arrange
    config = Lucid::Backoffice::Configuration.new

    # act
    blank = config.resolve_reason(:action, "", required: false)

    # assert
    assert_equal "reason disabled", blank
  end
end
