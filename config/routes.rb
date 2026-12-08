Lucid::Backoffice::Engine.routes.draw do
  root "dashboard#show"

  get "assets/theme.css", to: "assets#theme", as: :lb_theme, format: false
  get "assets/:name", to: "assets#show", as: :lb_asset, constraints: { name: /lucid_backoffice\.(css|js)/ }, format: false
  get "activity", to: "activity_events#index", as: :activity
  get "pages/:page_key", to: "pages#show", as: :page
  get "context/tenants", to: "tenants#search", as: :context_tenants
  post "reveals", to: "reveals#create", as: :reveals
  delete "reveals", to: "reveals#destroy_all", as: :reveals_all
  get "actions/:action_key/new", to: "actions#new", as: :new_action
  post "actions/:action_key", to: "actions#create", as: :run_action
  post "actions/:action_key/preview", to: "actions#preview", as: :preview_action
  post "actions/:action_key/fields/:field/unlock", to: "actions#unlock", as: :unlock_action_field

  scope "tenants/:tenant_id", constraints: { tenant_id: %r{[^/]+} } do
    get "/", to: "tenants#show", as: :tenant
    get "activity", to: "activity_events#index", as: :tenant_activity
    get "pages/:page_key", to: "pages#show", as: :tenant_page
    get "data", to: "records#tables", as: :tenant_data
    get "data/:table", to: "records#index", as: :tenant_table
    post "data/:table/query", to: "records#query", as: :tenant_table_query
    get "data/:table/:id", to: "records#show", as: :tenant_record
    get "data/:table/:id/app", to: "app_links#record", as: :tenant_record_app_link
    get "data/:table/:id/go/:button_key", to: "link_buttons#show", as: :tenant_record_link_button
    get "app", to: "app_links#tenant", as: :tenant_app_link
  end

  get "data", to: "records#tables", as: :data
  get "data/:table", to: "records#index", as: :table
  post "data/:table/query", to: "records#query", as: :table_query
  get "data/:table/:id", to: "records#show", as: :record
  get "data/:table/:id/app", to: "app_links#record", as: :record_app_link
  get "data/:table/:id/go/:button_key", to: "link_buttons#show", as: :record_link_button
end
