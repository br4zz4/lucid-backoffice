require "integration_helper"
require "minitest/mock"

class ConfigurationWarningTest < PanelTest
  def setup
    super
    Lucid::Backoffice::Resource.reset!
    Lucid::Backoffice::Diagnostics.reset!
    @log = StringIO.new
    @previous_logger = Rails.logger
    Rails.logger = Logger.new(@log)
    configure_panel(permissions: { 1 => %i[view_dashboard] })
  end

  def teardown
    Rails.logger = @previous_logger
    Lucid::Backoffice::Resource.reset!
    Lucid::Backoffice::Diagnostics.reset!
    super
  end

  def production = ActiveSupport::StringInquirer.new("production")
  def warnings = @log.string.lines.grep(/\[lucid-backoffice\]/)

  def declare_problems
    Class.new(Lucid::Backoffice::Resource) do
      table :students
      columns :emial
      detail :nme
    end
  end

  def test_first_request_in_production_warns_once_with_the_subjects
    # arrange
    declare_problems

    # act
    Rails.stub(:env, production) { get "/backoffice", headers: as(1) }

    # assert
    assert_equal 1, warnings.size
    assert_includes warnings.first, "[lucid-backoffice] 2 configuration problems: students columns :emial, students detail :nme"
    assert_match(/WARN/, warnings.first)
  end

  def test_second_request_does_not_repeat_the_warning
    # arrange
    declare_problems

    # act
    Rails.stub(:env, production) do
      get "/backoffice", headers: as(1)
      get "/backoffice", headers: as(1)
    end

    # assert
    assert_equal 1, warnings.size
  end

  def test_reset_allows_the_warning_again
    # arrange
    declare_problems
    Rails.stub(:env, production) { get "/backoffice", headers: as(1) }

    # act
    Lucid::Backoffice::Diagnostics.reset!
    Rails.stub(:env, production) { get "/backoffice", headers: as(1) }

    # assert
    assert_equal 2, warnings.size
  end

  def test_no_warning_without_problems
    # arrange
    Class.new(Lucid::Backoffice::Resource) { table :students }

    # act
    Rails.stub(:env, production) { get "/backoffice", headers: as(1) }

    # assert
    assert_empty warnings
  end

  def test_no_warning_outside_production
    # arrange
    declare_problems

    # act
    get "/backoffice", headers: as(1)

    # assert
    assert_empty warnings
  end

  def test_no_warning_when_diagnostics_is_on
    # arrange
    declare_problems
    Lucid::Backoffice.configuration.diagnostics = -> { true }

    # act
    Rails.stub(:env, production) { get "/backoffice", headers: as(1) }

    # assert
    assert_empty warnings
  end
end
