# Plugins and screens

```ruby
Lucid::Backoffice.register(:orgs) do |r|
  r.menu(label: "Organizations", table: :orgs, icon: :building, group: :core)
  r.card(:orgs_total, label: "Organizations", trend: true, value: ->(ctx) { Org.where(created_at: ctx.range).count })
  r.section(:health, on: :dashboard, partial: "orgs/health")
  r.tenant_section(:orgs, partial: "orgs/section", permission: :view_tenant)
  r.page(:billing, label: "Billing", permission: :view_billing) do |p|
    p.card :mrr, label: "MRR", format: :currency, value: ->(ctx) { Invoice.paid.sum(:amount) }
    p.section :invoices, partial: "billing/invoices"
  end
  r.permission(:view_billing)
end
```

## Cards

A card is a figure the app computes, or an HTML fragment of the app. Declare it with `r.card` (dashboard, or `on: :tenant` for the tenant overview), in a page, or in a Resource (`card` above the table's list, `record_card` above one record; see [resources](resources.md)).

```ruby
r.card :failed, label: "Failed jobs", format: :number,
       value: ->(ctx) { Job.failed.where(created_at: ctx.range).count },
       tone: ->(value) { value.zero? ? :neutral : :danger },
       link: { table: :jobs, filter: { status: "failed" } },
       trend: true, category: nil, permission: :view_dashboard
r.card :risk, label: "Risk", partial: "backoffice/cards/risk"
```

- `value:` and `partial:` are exclusive; one is required. The partial gets the locals `card` and `ctx`.
- `format:` is `:number` (default), `:currency`, `:percent` or `:text`; `nil` shows a dash.
- `tone:` is a tone (`ok warn danger neutral indigo orange yellow lime magenta`) or a callable that receives the value; without it the card follows the palette rotation. A tone outside the list is ignored and reported as a diagnostic.
- `link:` is `{ table:, filter: }` (the table of the current context, filtered) or `{ path: "/x" }` / `{ path: ->(ctx) { } }`.
- `trend: true` shows the difference to the previous period (`+12`, `−5`, `0`). It runs the lambda twice, with the period shifted back; only for numeric values and not for `:text`.
- `category:` masks the card like a column of that category until the operator reveals it (no tone and no trend while masked).
- `permission:` hides the card, without calling the lambda, from operators who may not.

The lambda receives a context with `period`, `range`, `key`, `tenant`, `table` and `record`; `->(period) { period.range }` still works. It runs inside the tenant of the page. A lambda that raises shows a dash and reports to `Rails.error`; with `config.raise_render_errors` (default in test) it raises. The default dashboard card frame is `ui/_stat_card`, which you can override in your app.

## Sections and pages

`r.section(key, partial:, on: :dashboard | :tenant)` renders an app partial (locals `ctx` and `tenant`) below the cards; `tenant_section` is `on: :tenant`. `r.page(key, label:, context: :shared | :tenant | :any, permission:)` declares a read-only screen made of cards and sections, at `/backoffice/pages/:key` (and `/backoffice/tenants/:tenant_id/pages/:key`). A page enters the menu only through `r.menu(page:)`.

## Menu

`r.menu(label:, table: | page: | path:, icon:, group:, context:, permission:)`, exactly one target.

- `table:` points to the table in the current context and appears only where it exists and the operator may browse it.
- `path:` is a string or `->(tenant) { }`; `context:` defaults to `:shared` for a path, `:any` for a table and the page's own for a page.
- `icon:` is a symbol of `Lucid::Backoffice::Icons::NAMES` (inline SVG) or a string naming an app partial.
- `group:` heads a section of the menu with the same title (`lucid_backoffice.groups.<group>`) and color as the table groups of the sidebar.

## Screens

A screen of your own inherits `Lucid::Backoffice::ApplicationController` and gets the layout, authentication, authorization and activity context.
