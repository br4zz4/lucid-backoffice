require "test_helper"
require "open3"

class ActionModalJsTest < Minitest::Test
  JS = File.expand_path("../../../app/assets/lucid_backoffice.js", __dir__)
  BINDERS = %w[lbBindActionForms lbBindCopy lbBindLockedFields lbBindConfirmDialogs].freeze

  def source = @source ||= File.read(JS)

  def test_defines_the_binders_reapplied_on_injected_content
    # arrange
    # act
    missing = BINDERS.reject { |name| source.match?(/function\s+#{name}\b|(?:const|let|var)\s+#{name}\b|#{name}\s*=/) }

    # assert
    assert_empty missing
  end

  def test_calls_each_binder_more_than_once_so_injected_content_is_bound
    # arrange
    # act
    counts = BINDERS.to_h { |name| [name, source.scan(/\b#{name}\s*\(/).size] }

    # assert
    assert counts.values.all? { |count| count >= 2 }, counts.inspect
  end

  def test_the_confirm_dialog_binder_runs_on_load_and_on_injected_content
    # arrange
    on_load = source[/DOMContentLoaded[^\n]*lbBindConfirmDialogs\(document\)/]
    fetch_body = source[/function lbModalFetch\b.*?\n\}/m].to_s

    # act
    # assert
    assert on_load
    assert_match(/lbBindConfirmDialogs\(/, fetch_body)
  end

  def test_intercepts_the_links_marked_for_the_modal
    # arrange
    # act
    # assert
    assert_includes source, "a[data-lb-modal]"
    assert_includes source, "data-lb-action-dialog"
    assert_includes source, "data-lb-action-dialog-body"
    assert_includes source, "showModal"
    assert_includes source, "data-lb-modal-close"
  end

  def test_sends_the_modal_header_and_follows_the_location_header
    # arrange
    # act
    # assert
    assert_includes source, "X-Lucid-Modal"
    assert_includes source, "X-Lucid-Location"
    assert_match(/location\.(assign|href)/, source)
  end

  def test_auto_refresh_reads_the_attribute_and_waits_for_a_visible_tab_and_no_open_dialog
    # arrange
    # act
    # assert
    assert_includes source, "data-lb-refresh"
    assert_includes source, "visibilityState"
    assert_match(/dialog\[open\]/, source)
    assert_match(/location\.reload\(/, source)
  end

  def test_auto_refresh_only_reloads_when_visible_and_without_an_open_dialog
    # arrange
    block = source[/data-lb-refresh.*?location\.reload\(.*?\n\}/m].to_s
    before_reload = block[/\A.*?location\.reload\(/m].to_s

    # act
    # assert
    refute_empty block
    assert_includes before_reload, "visibilityState"
    assert_includes before_reload, "dialog[open]"
  end

  def test_the_asset_is_valid_javascript
    # arrange
    node = ENV["PATH"].to_s.split(File::PATH_SEPARATOR).map { |dir| File.join(dir, "node") }.find { |path| File.executable?(path) }
    skip "node not available" unless node

    # act
    output, status = Open3.capture2e(node, "--check", JS)

    # assert
    assert_predicate status, :success?, output
  end
end
