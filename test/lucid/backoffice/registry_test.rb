require "test_helper"

class RegistryMenuTest < BackofficeTest
  Registry = Lucid::Backoffice::Registry

  ICON_NAMES = %i[activity alert archive bell book box building calendar card chart clipboard cog database external_link file folder globe home inbox key layers lock log_in menu mail rocket school shield tag user users wallet zap].freeze

  def conflict = Lucid::Backoffice::Error::ConfigurationConflict

  def declare(&block) = Lucid::Backoffice.register(:app, &block)

  def test_menu_accepts_a_table_target
    # arrange
    # act
    # assert
    declare { |panel| panel.menu(label: "Alunos", table: :students) }
  end

  def test_menu_accepts_a_page_target
    # arrange
    # act
    # assert
    declare { |panel| panel.menu(label: "Billing", page: :billing) }
  end

  def test_menu_accepts_a_string_path
    # arrange
    # act
    # assert
    declare { |panel| panel.menu(label: "Erros", path: "/backoffice/errors") }
  end

  def test_menu_accepts_a_callable_path
    # arrange
    # act
    # assert
    declare { |panel| panel.menu(label: "Erros", path: ->(tenant) { "/x/#{tenant&.code}" }, context: :tenant) }
  end

  def test_menu_without_a_target_is_rejected
    # arrange
    # act
    error = assert_raises(conflict) { declare { |panel| panel.menu(label: "Nada") } }

    # assert
    assert_kind_of Lucid::Backoffice::Error::ConfigurationConflict, error
  end

  def test_menu_with_two_targets_is_rejected
    # arrange
    # act
    # assert
    assert_raises(conflict) { declare { |panel| panel.menu(label: "Dois", table: :students, page: :billing) } }
    assert_raises(conflict) { declare { |panel| panel.menu(label: "Dois", table: :students, path: "/x") } }
    assert_raises(conflict) { declare { |panel| panel.menu(label: "Dois", page: :billing, path: "/x") } }
    assert_raises(conflict) { declare { |panel| panel.menu(label: "Tres", table: :students, page: :billing, path: "/x") } }
  end

  def test_menu_rejects_an_unknown_context
    # arrange
    # act
    # assert
    assert_raises(conflict) { declare { |panel| panel.menu(label: "X", path: "/x", context: :global) } }
  end

  def test_menu_accepts_every_declared_context
    # arrange
    # act
    # assert
    %i[shared tenant any].each { |context| declare { |panel| panel.menu(label: "X", path: "/x", context: context) } }
  end

  def test_menu_rejects_an_unknown_icon_symbol
    # arrange
    # act
    # assert
    assert_raises(conflict) { declare { |panel| panel.menu(label: "X", path: "/x", icon: :nao_existe) } }
  end

  def test_menu_accepts_every_known_icon_symbol_and_a_string_partial
    # arrange
    # act
    # assert
    ICON_NAMES.each { |name| declare { |panel| panel.menu(label: "X", path: "/x", icon: name) } }
    declare { |panel| panel.menu(label: "X", path: "/x", icon: "backoffice/icons/x") }
  end

  def test_icons_names_lists_the_bundled_icons
    # arrange
    # act
    names = Lucid::Backoffice::Icons::NAMES

    # assert
    assert_equal ICON_NAMES.sort, names.map(&:to_sym).sort
  end

  def test_validate_rejects_a_menu_pointing_to_a_missing_page_citing_the_page
    # arrange
    declare { |panel| panel.menu(label: "Sumiu", page: :nao_existe) }

    # act
    error = assert_raises(conflict) { Registry.validate! }

    # assert
    assert_includes error.message, "nao_existe"
  end

  def test_validate_accepts_a_menu_pointing_to_a_declared_page
    # arrange
    declare do |panel|
      panel.page(:billing, label: "Billing") { |page| page.card(:mrr, label: "MRR", value: ->(_ctx) { 1 }) }
      panel.menu(label: "Billing", page: :billing)
    end

    # act
    # assert
    Registry.validate!
  end

  def test_validate_accepts_menus_with_table_and_path_targets
    # arrange
    declare do |panel|
      panel.menu(label: "Alunos", table: :students)
      panel.menu(label: "Erros", path: "/backoffice/errors")
    end

    # act
    # assert
    Registry.validate!
  end

  def test_old_menu_signature_still_works
    # arrange
    # act
    # assert
    declare { |panel| panel.menu(label: "Erros", path: "/backoffice/errors", permission: :view_errors) }
    Registry.validate!
  end
end
