require "test_helper"

class ThemeTest < BackofficeTest
  Theme = Lucid::Backoffice::Theme

  def conflict = Lucid::Backoffice::Error::ConfigurationConflict

  def config_with(**attrs)
    config = Lucid::Backoffice::Configuration.new
    attrs.each { |name, value| config.public_send("#{name}=", value) }
    config
  end

  def block(css, header)
    start = css.index(header)
    return unless start

    css[start..][/\A[^{]*\{([^{}]*)\}/, 1]
  end

  def dark_block(css) = block(css, ".lb{")
  def light_block(css) = block(css, '.lb[data-lb-scheme="light"]{')

  def test_default_tokens_use_distinct_dark_layers_and_the_indigo_accent
    # arrange
    config = Lucid::Backoffice::Configuration.new

    # act
    tokens = Theme.tokens(config)

    # assert
    assert_equal "#11131c", tokens[:bg]
    assert_equal "#191c28", tokens[:surface]
    assert_equal "#222637", tokens[:raised]
    assert_equal "#4f46e5", tokens[:accent]
    assert_equal "#fff", tokens[:on_accent]
    assert_equal Theme::COMMON.merge(Theme::SCHEMES[:dark]), tokens
    assert_equal Theme::COMMON.keys + Theme::SCHEMES[:dark].keys, Theme::TOKENS
  end

  def test_defaults_constant_is_gone
    # arrange
    # act
    # assert
    refute Theme.const_defined?(:DEFAULTS)
  end

  def test_light_tokens_use_the_light_scheme
    # arrange
    config = Lucid::Backoffice::Configuration.new

    # act
    tokens = Theme.tokens(config, scheme: :light)

    # assert
    assert_equal "#f5f6fa", tokens[:bg]
    assert_equal "#ffffff", tokens[:surface]
    assert_equal "#151826", tokens[:text]
    assert_equal "#4f46e5", tokens[:accent]
  end

  def test_palette_and_tones
    # arrange
    # act
    # assert
    assert_equal %i[indigo orange yellow lime magenta], Theme::PALETTE
    assert_equal %i[ok warn danger neutral] + Theme::PALETTE, Theme::TONES
  end

  def test_brand_color_sets_accent_and_contrast
    # arrange
    config = config_with(brand_color: "#3300cc")

    # act
    tokens = Theme.tokens(config)

    # assert
    assert_equal "#3300cc", tokens[:accent]
    assert_equal "#fff", tokens[:on_accent]
  end

  def test_theme_overrides_come_after_brand_color
    # arrange
    config = config_with(brand_color: "#ff0066", theme: { accent: "#123456", on_accent: "#eee", radius: "2px" })

    # act
    tokens = Theme.tokens(config)

    # assert
    assert_equal "#123456", tokens[:accent]
    assert_equal "#eee", tokens[:on_accent]
    assert_equal "2px", tokens[:radius]
    assert_equal "#11131c", tokens[:bg]
  end

  def test_scheme_theme_overrides_come_after_the_flat_theme
    # arrange
    config = config_with(theme: { radius: "6px", bg: "#222222", light: { bg: "#fafafa" } })

    # act
    dark = Theme.tokens(config, scheme: :dark)
    light = Theme.tokens(config, scheme: :light)

    # assert
    assert_equal "6px", dark[:radius]
    assert_equal "6px", light[:radius]
    assert_equal "#222222", dark[:bg]
    assert_equal "#fafafa", light[:bg]
  end

  def test_css_has_distinct_dark_layers_and_no_black_background
    # arrange
    config = Lucid::Backoffice::Configuration.new

    # act
    css = Theme.css(config)
    dark = dark_block(css)

    # assert
    assert_includes dark, "--lb-bg:#11131c"
    assert_includes dark, "--lb-surface:#191c28"
    assert_includes dark, "--lb-raised:#222637"
    refute_match(/--lb-(bg|surface|raised):#000/, dark)
  end

  def test_css_follows_the_system_when_both_schemes_are_enabled
    # arrange
    config = Lucid::Backoffice::Configuration.new

    # act
    css = Theme.css(config)

    # assert
    assert css.start_with?(".lb{")
    assert_includes css, "@media (prefers-color-scheme: light)"
    assert_includes css, '.lb:not([data-lb-scheme="dark"])'
    assert_includes css, '.lb[data-lb-scheme="light"]'
    assert_includes light_block(css), "--lb-bg:#f5f6fa"
  end

  def test_css_declares_color_scheme_per_block
    # arrange
    config = Lucid::Backoffice::Configuration.new

    # act
    css = Theme.css(config)

    # assert
    assert_includes dark_block(css), "color-scheme:dark"
    assert_includes light_block(css), "color-scheme:light"
  end

  def test_css_declares_extra_tokens_as_custom_properties
    # arrange
    config = config_with(theme: { font_sans: "Arial, sans-serif" })

    # act
    css = Theme.css(config)

    # assert
    assert_includes dark_block(css), "--lb-font-sans:Arial, sans-serif"
    assert_includes dark_block(css), "--lb-on-accent:#fff"
  end

  def test_css_is_independent_of_the_order_of_color_schemes
    # arrange
    config = config_with(color_schemes: %i[light dark])

    # act
    css = Theme.css(config)

    # assert
    assert css.start_with?(".lb{")
    assert_includes dark_block(css), "--lb-bg:#11131c"
    assert_includes css, "@media (prefers-color-scheme: light)"
  end

  def test_indigo_accent_by_default_and_brand_color_in_both_schemes
    # arrange
    default = Theme.css(Lucid::Backoffice::Configuration.new)
    branded = Theme.css(config_with(brand_color: "#c6ff00"))

    # act
    # assert
    assert_includes dark_block(default), "--lb-accent:#4f46e5"
    assert_includes dark_block(default), "--lb-on-accent:#fff"
    assert_includes dark_block(branded), "--lb-accent:#c6ff00"
    assert_includes dark_block(branded), "--lb-on-accent:#000"
    assert_includes light_block(branded), "--lb-accent:#c6ff00"
    assert_includes light_block(branded), "--lb-on-accent:#000"
  end

  def test_theme_per_scheme_css
    # arrange
    config = config_with(theme: { radius: "6px", light: { bg: "#fafafa" } })

    # act
    css = Theme.css(config)

    # assert
    assert_includes dark_block(css), "--lb-radius:6px"
    assert_includes light_block(css), "--lb-radius:6px"
    assert_includes light_block(css), "--lb-bg:#fafafa"
    refute_includes dark_block(css), "#fafafa"
  end

  def test_palette_tokens_are_in_the_css
    # arrange
    css = Theme.css(Lucid::Backoffice::Configuration.new)

    # act
    dark = dark_block(css)

    # assert
    assert_includes dark, "--lb-indigo:#6366f1"
    %w[orange yellow lime magenta].each { assert_includes dark, "--lb-#{_1}:" }
    assert_includes dark, "--lb-ok:#22c55e"
  end

  def test_theme_overrides_a_palette_color
    # arrange
    config = config_with(theme: { magenta: "#ff00aa" })

    # act
    css = Theme.css(config)

    # assert
    assert_includes dark_block(css), "--lb-magenta:#ff00aa"
    assert_includes light_block(css), "--lb-magenta:#ff00aa"
  end

  def test_single_dark_scheme_emits_no_light_tokens
    # arrange
    config = config_with(color_schemes: [:dark])

    # act
    css = Theme.css(config)

    # assert
    assert css.start_with?(".lb{")
    assert_includes css, "--lb-bg:#11131c"
    refute_includes css, "@media"
    refute_includes css, "data-lb-scheme"
    refute_includes css, "#f5f6fa"
    assert_includes css, "color-scheme:dark"
  end

  def test_single_light_scheme_emits_only_light_tokens
    # arrange
    config = config_with(color_schemes: [:light])

    # act
    css = Theme.css(config)

    # assert
    assert css.start_with?(".lb{")
    assert_includes css, "--lb-bg:#f5f6fa"
    refute_includes css, "#11131c"
    refute_includes css, "@media"
  end

  def test_tone_for_is_deterministic_and_in_the_palette
    # arrange
    keys = %w[alfa beta gama escola-1 escola-2] + [:sym, 42]

    # act
    first = keys.map { Theme.tone_for(_1) }
    second = keys.map { Theme.tone_for(_1) }

    # assert
    assert_equal first, second
    first.each { assert_includes Theme::PALETTE, _1 }
    assert_equal Theme::PALETTE[Zlib.crc32("alfa") % 5], Theme.tone_for("alfa")
    assert_equal Theme.tone_for("sym"), Theme.tone_for(:sym)
  end

  def test_digest_is_stable_and_changes_with_configuration
    # arrange
    first = Lucid::Backoffice::Configuration.new
    same = Lucid::Backoffice::Configuration.new
    branded = Lucid::Backoffice::Configuration.new
    branded.brand_color = "#ff0066"
    themed = Lucid::Backoffice::Configuration.new
    themed.theme = { radius: "0" }
    single = Lucid::Backoffice::Configuration.new
    single.color_schemes = [:dark]

    # act
    digests = [first, same, branded, themed, single].map { Theme.digest(_1) }

    # assert
    assert_equal digests[0], digests[1]
    assert_equal 4, digests.uniq.size
    assert_match(/\A\h{12}\z/, digests[0])
  end

  def test_tokens_default_to_the_global_configuration
    # arrange
    configure_minimal { |config| config.brand_color = "#ff0066" }

    # act
    tokens = Theme.tokens

    # assert
    assert_equal "#ff0066", tokens[:accent]
    assert_equal Theme.css(Lucid::Backoffice.configuration), Theme.css
  end

  def test_contrast_for
    # arrange
    cases = { "#c6ff00" => "#000", "#000" => "#fff", "#000000" => "#fff", "#fff" => "#000", "#ffffff" => "#000",
              "#ff0066" => "#000", "#3300cc" => "#fff", "#0a0" => "#000", "#123" => "#fff", "#FFF" => "#000" }

    # act
    results = cases.keys.to_h { [_1, Theme.contrast_for(_1)] }

    # assert
    assert_equal cases, results
  end

  def test_validate_token_accepts_plain_values
    # arrange
    values = { bg: "#111", border: "rgb(255 255 255 / .1)", radius: "12px", font_sans: '"Inter Variable", Inter, sans-serif', text: "red" }

    # act
    # assert
    values.each { |token, value| assert_nil Theme.validate_token!(token, value) }
  end

  def test_validate_token_rejects_unknown_token
    # arrange
    # act
    error = assert_raises(conflict) { Theme.validate_token!(:nope, "1px") }

    # assert
    assert_includes error.message, "nope"
    assert_raises(conflict) { Theme.validate_token!("bg", "#000") }
  end

  def test_validate_token_rejects_injection_attempts
    # arrange
    attacks = ["red;}</style><script>", "url(http://x)", "URL(http://x)", "red; color: blue", "a{b:c}", "<script>", "expression(alert(1))",
               "@import 'x'", "javascript:alert(1)", "a\\", "", nil]

    # act
    # assert
    attacks.each { |value| assert_raises(conflict, value.inspect) { Theme.validate_token!(:bg, value) } }
  end

  def test_validate_color
    # arrange
    # act
    # assert
    ["#fff", "#FFFFFF", "#c6ff00"].each { assert_nil Theme.validate_color!(_1) }
    ["fff", "#ffff", "red", nil, :red, "#fff;", "#fff}"].each { |value| assert_raises(conflict, value.inspect) { Theme.validate_color!(value) } }
  end

  def test_validate_token_rejects_line_breaks_and_tabs
    # arrange
    values = ["red\nblue", "red\r\nblue", "red\tblue", "\nred"]

    # act
    # assert
    values.each { |value| assert_raises(conflict, value.inspect) { Theme.validate_token!(:bg, value) } }
  end
end
