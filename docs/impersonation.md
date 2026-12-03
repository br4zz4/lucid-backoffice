# Impersonation

An operator sees the app as one of its users: read-only, masked, for `config.impersonation.duration` (30 minutes), with a mandatory reason. Every step is an activity event.

```ruby
config.impersonation.find_user = ->(tenant, id) { User.find(id) }
config.impersonation.sign_in = ->(controller, user) { controller.sign_in(:user, user) }
config.impersonation.sign_out = ->(controller) { controller.sign_out(:user) }
config.impersonation.entry_url = ->(tenant) { "https://#{tenant.subdomain}.example.com" } # only for another host
config.impersonation.return_url = ->(impersonation) { "https://example.com/backoffice" }
```

`bin/rails g lucid:backoffice:impersonation` adds the migration and the two routes served on the host of the tenant. Then include `Lucid::Backoffice::ImpersonationGuard` in your ApplicationController (blocks writes with 403, records one `page_view` per GET, attributes events to the operator, ends on expiry), `Lucid::Backoffice::ImpersonationMask` in ApplicationRecord (text hidden, dates reduced to the year, records read-only; a reveal of the operator releases its category), and render `lucid_backoffice_impersonation_banner` in the layout. `Lucid::Backoffice.impersonating?` tells your code, e.g. to block reflexes.

`Lucid::Backoffice::Impersonation.start(operator:, tenant:, user_id:, reason:)` needs the `:impersonate` permission and returns the impersonation and a one-time entry URL (valid 60 seconds). Starting another one ends the previous with `replaced`; `Impersonation.active_for(user:)&.end!(reason: "revoked")` ends it from the app.

The reason is mandatory unless `config.require_reason` waives it for `impersonation` (then `reason: nil` works and the trail records `reason disabled`).

## Landing

`Impersonation.start(..., landing: "/settings/users")` drops the operator on that screen of the app instead of `/`. The path travels signed inside the one-time token (never as a loose parameter) and only a path of the app is accepted (one leading `/`, no host, no backslash); anything else falls back to `/`. `Impersonation.enter` returns `[impersonation, landing]`. Inside an Action, `app_link_path` is the App link path of the record (see [app links](app-links.md)).

## Impersonatable

```ruby
class Users < Lucid::Backoffice::Resource
  table :users
  app_link "/members/{id}"
  impersonatable                               # landing: the App link of the record, or "/"
  impersonatable landing: "/painel", danger: :high
end
```

Adds the action `impersonate_users` ("View as this user", icon `log-in`, featured): permission `:impersonate`, the reason of `config.require_reason[:impersonation]`, a preview (user, tenant and duration) and the activity event. It appears on the record and as an icon at the end of each row of the list. `danger: :high` asks to type the confirmation (the tenant identifier inside a tenant, the record id outside). It fails at boot with `ConfigurationConflict` without `config.impersonation.find_user` and `sign_in`.
