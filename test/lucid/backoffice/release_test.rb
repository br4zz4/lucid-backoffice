require "test_helper"

class BackofficeReleaseTest < Minitest::Test
  ROOT = File.expand_path("../../..", __dir__)

  def test_version_is_semver_at_least_0_4_0
    # arrange
    # act
    version = Lucid::Backoffice::VERSION

    # assert
    assert_match(/\A\d+\.\d+\.\d+\z/, version)
    assert_operator Gem::Version.new(version), :>=, Gem::Version.new("0.4.0")
  end

  def test_version_is_0_15_0
    # arrange
    # act
    version = Lucid::Backoffice::VERSION

    # assert
<<<<<<< HEAD
    assert_equal "0.14.1", version
||||||| parent of 0a387c7 (feat: link_button in resources)
    assert_equal "0.14.0", version
=======
    assert_equal "0.15.0", version
>>>>>>> 0a387c7 (feat: link_button in resources)
  end

  def test_changelog_has_a_0_13_0_section_mentioning_the_refresh
    # arrange
    changelog = File.read(File.join(ROOT, "CHANGELOG.md"))

    # act
    section = changelog[/^## 0\.13\.0\n(.*?)(?=^## |\z)/m, 1]

    # assert
    assert section, "CHANGELOG.md has no section for 0.13.0"
    assert_includes section, "refresh every:"
    assert_operator changelog.index("## 0.13.0"), :<, changelog.index("## 0.12.0")
  end

  def test_changelog_0_12_0_section_mentions_the_confirmation_by_column
    # arrange
    changelog = File.read(File.join(ROOT, "CHANGELOG.md"))

    # act
    section = changelog[/^## 0\.12\.0\n(.*?)(?=^## |\z)/m, 1]

    # assert
    assert section, "CHANGELOG.md has no section for 0.12.0"
    assert_includes section, "danger :high, confirm:"
  end

  def test_changelog_has_a_0_12_0_section_mentioning_the_modal_and_the_renamed_i18n_key
    # arrange
    changelog = File.read(File.join(ROOT, "CHANGELOG.md"))

    # act
    section = changelog[/^## 0\.12\.0\n(.*?)(?=^## |\z)/m, 1]
    missing = %w[modal type_to_confirm_html].reject { |term| section.to_s.include?(term) }

    # assert
    assert section, "CHANGELOG.md has no section for 0.12.0"
    assert_empty missing
  end

  def test_changelog_has_a_0_10_1_section_mentioning_reason_disabled
    # arrange
    changelog = File.read(File.join(ROOT, "CHANGELOG.md"))

    # act
    section = changelog[/^## 0\.10\.1\n(.*?)(?=^## |\z)/m, 1]

    # assert
    assert section, "CHANGELOG.md has no section for 0.10.1"
    assert_includes section, "reason disabled"
  end

  def test_changelog_has_a_0_10_0_section_mentioning_pages_cards_and_the_check_task
    # arrange
    changelog = File.read(File.join(ROOT, "CHANGELOG.md"))

    # act
    section = changelog[/^## 0\.10\.0\n(.*?)(?=^## |\z)/m, 1]

    # assert
    assert section, "CHANGELOG.md has no section for 0.10.0"
    assert_includes section, "r.page"
    assert_includes section, "record_card"
    assert_includes section, "lucid:backoffice:check"
  end

  def test_changelog_keeps_the_0_9_0_section_mentioning_require_reason_after_the_bump
    # arrange
    changelog = File.read(File.join(ROOT, "CHANGELOG.md"))

    # act
    section = changelog[/^## 0\.9\.0\n(.*?)(?=^## |\z)/m, 1]

    # assert
    assert section, "CHANGELOG.md has no section for 0.9.0"
  end

  def test_notice_exists_and_is_packaged_in_the_gem
    # arrange
    spec = Gem::Specification.load(File.join(ROOT, "lucid-backoffice.gemspec"))

    # act
    exists = File.exist?(File.join(ROOT, "NOTICE"))

    # assert
    assert exists, "NOTICE is missing at the repo root"
    assert_includes spec.files, "NOTICE"
  end

  def test_diagnostics_doc_exists
    # arrange
    path = File.join(ROOT, "docs/diagnostics.md")

    # act
    exists = File.exist?(path)

    # assert
    assert exists, "docs/diagnostics.md is missing"
  end

  def test_changelog_has_a_0_9_0_section_mentioning_require_reason
    # arrange
    changelog = File.read(File.join(ROOT, "CHANGELOG.md"))

    # act
    section = changelog[/^## 0\.9\.0\n(.*?)(?=^## |\z)/m, 1]

    # assert
    assert section, "CHANGELOG.md has no section for 0.9.0"
    assert_includes section, "require_reason"
  end

  def test_docs_describe_the_optional_reason
    # arrange
    expectations = {
      "docs/configuration.md" => %w[require_reason],
      "docs/actions.md" => %w[reason_kind]
    }

    # act
    missing = expectations.flat_map do |path, terms|
      content = File.read(File.join(ROOT, path))
      terms.reject { |term| content.include?(term) }.map { |term| "#{path}: #{term}" }
    end

    # assert
    assert_empty missing
  end

  def test_changelog_has_a_0_8_0_section_mentioning_the_search_contract
    # arrange
    changelog = File.read(File.join(ROOT, "CHANGELOG.md"))

    # act
    section = changelog[/^## 0\.8\.0\n(.*?)(?=^## |\z)/m, 1]

    # assert
    assert section, "CHANGELOG.md has no section for 0.8.0"
    assert_includes section, "search(query, limit:, offset:)"
  end

  def test_docs_describe_the_tenant_search_contract
    # arrange
    content = File.read(File.join(ROOT, "docs/tenancy.md"))

    # act
    missing = %w[search count].reject { |term| content.include?(term) } + (content.match?(/recent tenants/i) ? [] : ["recent tenants"])

    # assert
    assert_empty missing
  end

  def test_changelog_has_a_0_6_0_section_mentioning_signal
    # arrange
    changelog = File.read(File.join(ROOT, "CHANGELOG.md"))

    # act
    section = changelog[/^## 0\.6\.0\n(.*?)(?=^## |\z)/m, 1]

    # assert
    assert section, "CHANGELOG.md has no section for 0.6.0"
    assert_includes section, ":signal"
  end

  def test_changelog_has_a_0_6_2_section_mentioning_lucid_case_2
    # arrange
    changelog = File.read(File.join(ROOT, "CHANGELOG.md"))

    # act
    section = changelog[/^## 0\.6\.2\n(.*?)(?=^## |\z)/m, 1]

    # assert
    assert section, "CHANGELOG.md has no section for 0.6.2"
    assert_includes section, "lucid-case 2.0"
  end

  def test_changelog_has_a_0_6_1_section_mentioning_result_error_messages
    # arrange
    changelog = File.read(File.join(ROOT, "CHANGELOG.md"))

    # act
    section = changelog[/^## 0\.6\.1\n(.*?)(?=^## |\z)/m, 1]

    # assert
    assert section, "CHANGELOG.md has no section for 0.6.1"
    assert_includes section, "Result::Error.messages"
  end

  def test_changelog_keeps_the_0_5_6_section_mentioning_enum
    # arrange
    changelog = File.read(File.join(ROOT, "CHANGELOG.md"))

    # act
    section = changelog[/^## 0\.5\.6\n(.*?)(?=^## |\z)/m, 1]

    # assert
    assert section, "CHANGELOG.md has no section for 0.5.6"
    assert_includes section, "enum"
  end

  def test_changelog_has_a_0_5_5_section_mentioning_activerecord_session_store
    # arrange
    changelog = File.read(File.join(ROOT, "CHANGELOG.md"))

    # act
    section = changelog[/^## 0\.5\.5\n(.*?)(?=^## |\z)/m, 1]

    # assert
    assert section, "CHANGELOG.md has no section for 0.5.5"
    assert_includes section, "activerecord-session_store"
  end

  def test_changelog_has_a_0_5_4_section_mentioning_per_form_csrf_tokens
    # arrange
    changelog = File.read(File.join(ROOT, "CHANGELOG.md"))

    # act
    section = changelog[/^## 0\.5\.4\n(.*?)(?=^## |\z)/m, 1]

    # assert
    assert section, "CHANGELOG.md has no section for 0.5.4"
    assert_includes section, "per_form_csrf_tokens"
  end

  def test_changelog_has_a_0_5_3_section_mentioning_label
    # arrange
    changelog = File.read(File.join(ROOT, "CHANGELOG.md"))

    # act
    section = changelog[/^## 0\.5\.3\n(.*?)(?=^## |\z)/m, 1]

    # assert
    assert section, "CHANGELOG.md has no section for 0.5.3"
    assert_includes section, "label"
  end

  def test_changelog_has_a_0_5_2_section_mentioning_backdrop_filter
    # arrange
    changelog = File.read(File.join(ROOT, "CHANGELOG.md"))

    # act
    section = changelog[/^## 0\.5\.2\n(.*?)(?=^## |\z)/m, 1]

    # assert
    assert section, "CHANGELOG.md has no section for 0.5.2"
    assert_includes section, "backdrop-filter"
  end

  def test_changelog_keeps_the_0_5_1_section_mentioning_preview
    # arrange
    changelog = File.read(File.join(ROOT, "CHANGELOG.md"))

    # act
    section = changelog[/^## 0\.5\.1\n(.*?)(?=^## |\z)/m, 1]

    # assert
    assert section, "CHANGELOG.md has no section for 0.5.1"
    assert_includes section, "preview"
  end

  def test_changelog_has_the_breaking_section_in_0_5_0_mentioning_unlocked
    # arrange
    changelog = File.read(File.join(ROOT, "CHANGELOG.md"))

    # act
    section = changelog[/^## 0\.5\.0\n(.*?)(?=^## |\z)/m, 1]
    breaking = section && section[/^### Breaking\n(.*?)(?=^### |\z)/m, 1]

    # assert
    assert section, "CHANGELOG.md has no section for 0.5.0"
    assert breaking, "0.5.0 has no ### Breaking section"
    assert_includes breaking, "unlocked"
  end

  def test_docs_describe_the_field_unlock
    # arrange
    expectations = {
      "docs/security.md" => ["POST /actions/:action_key/fields/:field/unlock"],
      "docs/masking-and-reveals.md" => %w[unlock countdown],
      "docs/actions.md" => %w[Unlock]
    }

    # act
    missing = expectations.flat_map do |path, terms|
      content = File.read(File.join(ROOT, path))
      terms.reject { |term| content.include?(term) }.map { |term| "#{path}: #{term}" }
    end

    # assert
    assert_empty missing
  end

  def test_changelog_has_the_breaking_section_in_0_4_0
    # arrange
    changelog = File.read(File.join(ROOT, "CHANGELOG.md"))

    # act
    section = changelog[/^## 0\.4\.0\n(.*?)(?=^## |\z)/m, 1]

    # assert
    assert section, "CHANGELOG.md has no section for 0.4.0"
    assert_match(/^### Breaking$/, section)
  end

  def test_docs_mention_the_record_management_features
    # arrange
    expectations = {
      "docs/resources.md" => %w[creatable destroyable],
      "docs/actions.md" => %w[submit secret email_available],
      "docs/configuration.md" => %w[email_available],
      "docs/security.md" => ["POST /data/:table/query"],
      "docs/masking-and-reveals.md" => ["What a reveal frees"]
    }

    # act
    missing = expectations.flat_map do |path, terms|
      content = File.read(File.join(ROOT, path))
      terms.reject { |term| content.include?(term) }.map { |term| "#{path}: #{term}" }
    end

    # assert
    assert_empty missing
  end

  def test_readme_mentions_creating_editing_and_deleting_records
    # arrange
    readme = File.read(File.join(ROOT, "README.md"))

    # act
    mentions = readme.match?(/create, edit or delete/i)

    # assert
    assert mentions
  end

  def test_changelog_documents_the_current_version
    # arrange
    changelog = File.read(File.join(ROOT, "CHANGELOG.md"))

    # act
    section = changelog[/^## #{Regexp.escape(Lucid::Backoffice::VERSION)}\n(.*?)(?=^## |\z)/m, 1]

    # assert
    assert section, "CHANGELOG.md has no section for #{Lucid::Backoffice::VERSION}"
  end

  def test_changelog_keeps_the_breaking_section_in_0_3_0
    # arrange
    changelog = File.read(File.join(ROOT, "CHANGELOG.md"))

    # act
    section = changelog[/^## 0\.3\.0\n(.*?)(?=^## |\z)/m, 1]

    # assert
    assert section, "CHANGELOG.md has no section for 0.3.0"
    assert_match(/^### Breaking$/, section)
  end

  def test_js_no_longer_carries_the_modal_reveal_handler
    # arrange
    source = File.read(File.join(ROOT, "app/assets/lucid_backoffice.js"))

    # act
    leftovers = %w[data-lb-reveal-open].select { |token| source.include?(token) }
    reveal_modals = source.lines.select { |line| line.include?("showModal") && line.match?(/reveal/i) }
    diagnostics_block = source[/querySelectorAll\("\[data-lb-diagnostics\]"\).*?\n  \}\);/m].to_s
    confirm_block = source[/querySelectorAll\("\[data-lb-confirm-dialog\]"\).*?\n  \}\);/m].to_s
    action_dialog = %w[lbActionDialog lbModalFetch lbOpenActionModal].sum { |name| source[/^function #{name}\b.*?\n\}/m].to_s.scan("showModal").size }

    # assert
    assert_empty leftovers
    assert_empty reveal_modals
    assert_operator action_dialog, :>, 0
    assert_equal source.scan("showModal").size - confirm_block.scan("showModal").size - action_dialog, diagnostics_block.scan("showModal").size
    assert_equal 1, confirm_block.scan("showModal").size
    assert_includes source, "data-lb-reason-form"
  end

  def test_every_doc_linked_in_the_readme_exists
    # arrange
    links = File.read(File.join(ROOT, "README.md")).scan(%r{\]\((docs/[^)#]+\.md)\)}).flatten

    # act
    missing = links.reject { |link| File.exist?(File.join(ROOT, link)) }

    # assert
    assert_includes links, "docs/actions.md"
    assert_includes links, "docs/impersonation.md"
    assert_empty missing
  end

  def test_changelog_has_a_0_7_0_section_with_breaking_mentioning_the_new_accent_and_color_schemes
    # arrange
    changelog = File.read(File.join(ROOT, "CHANGELOG.md"))

    # act
    section = changelog[/^## 0\.7\.0\n(.*?)(?=^## |\z)/m, 1]
    breaking = section && section[/^### Breaking\n(.*?)(?=^### |\z)/m, 1]

    # assert
    assert section, "CHANGELOG.md has no section for 0.7.0"
    assert breaking, "0.7.0 has no ### Breaking section"
    assert_includes breaking, "#4f46e5"
    assert_includes breaking, "color_schemes"
  end

  def test_docs_describe_the_ui_refresh
    # arrange
    expectations = {
      "docs/customization.md" => %w[color_schemes lb_theme],
      "docs/resources.md" => %w[tones color:],
      "docs/actions.md" => %w[featured],
      "docs/configuration.md" => %w[tenant_color color_schemes],
      "docs/tenancy.md" => %w[switcher]
    }

    # act
    missing = expectations.flat_map do |path, terms|
      content = File.read(File.join(ROOT, path))
      terms.reject { |term| content.include?(term) }.map { |term| "#{path}: #{term}" }
    end

    # assert
    assert_empty missing
  end

  def test_changelog_has_a_0_11_0_section_mentioning_the_app_link_features
    # arrange
    changelog = File.read(File.join(ROOT, "CHANGELOG.md"))

    # act
    section = changelog[/^## 0\.11\.0\n(.*?)(?=^## |\z)/m, 1]
    missing = %w[app_link impersonatable landing icon :open_app_link].reject { |term| section.to_s.include?(term) }

    # assert
    assert section, "CHANGELOG.md has no section for 0.11.0"
    assert_empty missing
  end

  def test_app_links_doc_exists_and_covers_the_security_terms
    # arrange
    path = File.join(ROOT, "docs/app-links.md")

    # act
    exists = File.exist?(path)
    content = exists ? File.read(path) : ""
    missing = %w[app_link_hosts noopener Referrer-Policy backoffice.app_link.open].reject { |term| content.include?(term) }

    # assert
    assert exists, "docs/app-links.md is missing"
    assert_empty missing
  end

  def test_docs_describe_the_app_link_features
    # arrange
    expectations = {
      "docs/configuration.md" => %w[tenant_app_link shared_app_link app_link_hosts],
      "docs/impersonation.md" => %w[landing impersonatable],
      "docs/resources.md" => %w[app_link impersonatable],
      "docs/actions.md" => %w[icon app_link_path],
      "docs/security.md" => %w[app_link open],
      "docs/tenancy.md" => %w[tenant_table]
    }

    # act
    missing = expectations.flat_map do |path, terms|
      content = File.read(File.join(ROOT, path))
      terms.reject { |term| content.include?(term) }.map { |term| "#{path}: #{term}" }
    end

    # assert
    assert_empty missing
  end

  def test_readme_links_the_app_links_doc
    # arrange
    links = File.read(File.join(ROOT, "README.md")).scan(%r{\]\((docs/[^)#]+\.md)\)}).flatten

    # act
    exists = File.exist?(File.join(ROOT, "docs/app-links.md"))

    # assert
    assert_includes links, "docs/app-links.md"
    assert exists
  end
end
