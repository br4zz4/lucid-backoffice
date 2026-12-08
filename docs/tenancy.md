# Tenancy

`config.tenancy = :none` (default) is single-tenant. With `lucid-tenancy` (0.4+): `require "lucid/backoffice/adapters/lucid_tenancy"` and `config.tenancy = :lucid_tenancy`. The root lists tenants, each tenant has its data and a schema health section (`Lucid::Tenancy.health`), and reveals are per tenant. Write your own adapter by answering `tenants`, `find`, `identifier`, `label`, `schema_for`, `shared_schema`, `health`, `multi_tenant?`.

## Contexts

The panel always works in one context: the **shared** one (data outside any tenant, e.g. the shared schema; it is the only context without tenancy) or **one tenant**, entered from the card in the sidebar or the tenant list. The card is a switcher with search (the shared context on top, then the tenants, each with an avatar; choosing the shared context leaves the tenant), and the dashboard lists tenants in a searchable table. The card, the tables, the activity and the reveals follow the context. The layout only uses the adapter (`multi_tenant?`, `tenants`, `find`, `identifier`, `label`, `schema_for`, `shared_schema`), never `lucid-tenancy` directly, and with `multi_tenant?` false the word tenant never appears. Rename the shared context with `config.terms = { shared: "Platform" }`.

## Searching tenants on the server

An adapter may also answer `search(query, limit:, offset:)` (tenants whose name or identifier contains the query, in a stable order) and `count(query)`; both or none, or the boot fails with `ConfigurationConflict`. The `lucid_tenancy` adapter does. With them the context switcher lists the operator's 5 most recent tenants (kept in the session, skipping tenants that vanished or that the operator may no longer view) and searches while typing through `GET /backoffice/context/tenants?q=` (at most 20 results, `no-store`, 403 without `:view_tenant`), and the tenant table of the dashboard searches (`?q=`) and paginates on the server. Without them the full list is sent to the browser and filtered there.

## Tenant table

An adapter may also answer `tenant_table` with `Lucid::Backoffice::Tenancy::TenantTable.new(table:, identifier_column:)`: the table whose rows are the tenants. Without a declaration, each row of it leads to the home of its tenant (an [App link](app-links.md)). The `lucid_tenancy` adapter answers it.

When the Resource of the tenant table declares `archived :deactivated_at, label: "Deactivated"`, the switcher, its search, the dashboard list and the counts hide archived tenants; `tenants`, `search` and `count` take `include_archived:` (default `false`, adapters that cannot tell ignore it) and the dashboard toggles it with `?archived=1`. A tenant's own address still opens.
