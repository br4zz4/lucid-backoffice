require "rails"
require "action_controller/railtie"
require "action_view/railtie"
require "lucid/backoffice"

require "action_dispatch/middleware/session/cookie_store"

class InPlaceBlindSessionStore < ActionDispatch::Session::CookieStore
  LOADED = "lucid.backoffice.test.loaded_session".freeze

  def load_session(req)
    sid, data = super
    req.set_header(LOADED, { objects: data.dup, originals: Marshal.load(Marshal.dump(data)) })
    [sid, data]
  end

  private

  def write_session(req, sid, session_data, options)
    loaded = req.get_header(LOADED)
    if loaded
      session_data.each_key do |key|
        next unless loaded[:objects].key?(key) && session_data[key].equal?(loaded[:objects][key])

        session_data[key] = loaded[:originals][key]
      end
    end
    super
  end
end

module DummyApp
  class Application < Rails::Application
    config.root = File.expand_path("dummy", __dir__)
    config.secret_key_base = "dummy-secret-key-base-for-tests"
    config.eager_load = false
    config.enable_reloading = false
    config.logger = ActiveSupport::Logger.new(nil)
    config.log_level = :debug
    config.hosts.clear
    config.action_dispatch.show_exceptions = :none
    config.consider_all_requests_local = true
    config.action_controller.allow_forgery_protection = false
    config.session_store InPlaceBlindSessionStore, key: "_dummy_session"
  end
end

unless DummyApp::Application.initialized?
  DummyApp::Application.initialize!
  module Dummy
    class OrganizationsController < Lucid::Backoffice::ApplicationController
      def index
        authorize!(:manage_organizations)
        Lucid::Backoffice::Activity.record(name: "dummy.organizations.index")
        render inline: "<h1>Escolas</h1>", layout: true
      end
    end
  end
  DummyApp::Application.routes.draw do
    mount Lucid::Backoffice::Engine => "/backoffice"
    get "/backoffice-app/organizations", to: "dummy/organizations#index"
    get "lucid_backoffice/impersonation/enter", to: "lucid/backoffice/impersonations#enter"
    delete "lucid_backoffice/impersonation", to: "lucid/backoffice/impersonations#destroy"
  end
end
