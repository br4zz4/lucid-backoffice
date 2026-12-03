# App links

An **App link** takes the operator from the panel to the same thing in the host app: a school opened at its own home, a record at its own screen. It is the square-with-arrow icon (`external-link`, "Open in app") on a record, on the tenant overview, at the end of each row of a list and of the tenant table of the dashboard.

The gem does not know the routes of your app. You say where each table lives and where each context starts; the gem offers the link only when it is safe to follow and records every time it is followed.

## Where the base comes from

```ruby
config.tenant_app_link = ->(tenant) { "https://#{tenant.subdomain}.example.com" } # optional
config.shared_app_link = "https://example.com"                                    # a String or a callable, optional
```

- **Tenant:** `config.tenant_app_link`, and without it `config.impersonation.entry_url` (already "the host of the app of that tenant"), so a panel with impersonation configured needs nothing new.
- **Shared context:** `config.shared_app_link`.
- Without a base the path is relative to the host of the panel.
- The home of a tenant needs a base: without one the icon is not offered.

## What each table declares

```ruby
class Schools < Lucid::Backoffice::Resource
  table :schools
  app_link "/schools/{id}"
end

class Subscriptions < Lucid::Backoffice::Resource
  table :subscriptions
  app_link "/billing", tenant: :org_subdomain   # opens in the tenant named by that column
end

class Reports < Lucid::Backoffice::Resource
  table :reports
  app_link(from: %i[slug]) { |row, tenant| "/r/#{row["slug"]}" }
end
```

- The template is a path starting with one `/`, or an absolute `http(s)://` URL. Anything else raises `ConfigurationConflict` at boot.
- `{column}` placeholders are read from the row and URL-escaped, `/ ? # %` and spaces included, so a value never changes the path structure or the host.
- A block needs `from:` listing the columns it reads (it may be `[]`). It receives the row with every value already URL-escaped, and what it returns goes through the same checks (a path starting with one `/`, or an absolute `http(s)://` URL; anything else is refused).
- **The table of the tenants** (what the adapter answers to `tenant_table`; the `lucid_tenancy` adapter does) leads each row to the home of its tenant with no declaration at all.
- A placeholder over a hidden column (`hide`, a secret column, category `secret`) raises `ConfigurationConflict`.
- A misspelled column is reported by `bin/rails lucid:backoffice:check` with a suggestion and the file and line of the declaration.

## What the operator is checked for

1. The permission `:open_app_link`, asked with `{ tenant:, table: }` (the home of a tenant: `{ tenant: }`). Denied by default; without it no icon appears and the route answers 403.
2. Every column the link depends on is `public` or revealed for the operator in the context. A masked column never reaches a URL: the icon is not offered and the route answers 404 until a Reveal opens its category.
3. An empty value in a placeholder, an unknown tenant or a missing record is a 404.

## The click

The icon points to a route of the panel, never to the final URL. That keeps the URL out of the page (an operator without permission cannot read it from the HTML) and gives one place to audit:

1. `GET /backoffice/data/:table/:id/app` (`/backoffice/tenants/:tenant_id/data/:table/:id/app` in a tenant, `/backoffice/tenants/:tenant_id/app` for the home) checks permission, visibility and the URL;
2. records the event `backoffice.app_link.open` with the table and the record (or `target: tenant`), **never the URL**, which may carry a column value;
3. answers `302` with `Referrer-Policy: no-referrer` and `Cache-Control: no-store`.

If the event cannot be written there is no redirect. The link opens in a new tab with `rel="noopener noreferrer"`.

## Allowed hosts

The base comes from code of your app (a lambda or a string), so it is trusted, and the gem does not derive a host from it. Placeholders only fill the path and are escaped, so a value of the row can never swap the host.

`config.app_link_hosts` is the optional extra lock:

```ruby
config.app_link_hosts = [/\A[a-z0-9-]+\.example\.com\z/, "example.com"]
```

When set, an absolute URL whose host matches none of the entries is **not followed**: the route answers `422 App link unavailable` (no redirect, no event), reports to `Rails.error` and adds the diagnostic `app_link_host` to the page (without the host outside development). A URL whose scheme is not `http` or `https` is refused the same way, with or without the list.

Anchor every Regexp (`\A…\z`): an unanchored `/app\.test/` also accepts `app.test.evil.com`.

An absolute template that puts a value of the row in the host (`"https://{subdomain}.example.com/"`) is exactly the case where the list is recommended.

## From an Action

Inside an Action on a table with an App link, `app_link_path` returns the path (and query) of the record, without host, or `nil` when the table has none, it is not a plain path or it reads a column that is not public. It is what an impersonation uses as its landing (see [impersonation](impersonation.md)).
