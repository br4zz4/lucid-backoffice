# Diagnostics

The panel finds two kinds of problems, and shows them only to whom the app allows (decision: [ADR 0003](adr/0003-diagnostics-outside-development.md)).

## Configuration

Checked against the database catalog (never table data): the `table`, `columns`, `detail`, `hide`, `column`, `search`, `filter` and `label from:` of every Resource, the fields of `editable` and `creatable`, `association`, the `link: { table:, filter: }` of cards, `menu(table:)`, the partials of cards and sections and the `icon:` partials. A missing name comes with a suggestion (`email`, you wrote `emial`) and the file and line of the declaration. A `filter`, an `association` foreign key and a card link filter without an index are reported too; `search` is not, because `ILIKE '%term%'` does not use a btree index.

In a multi-tenant app a table or column is valid if it exists in the shared schema or in the schema of the first tenant.

- `bin/rails lucid:backoffice:check` lists them and exits with 1 when there are any.
- `assert_backoffice_config_valid` (see [testing](testing.md)) fails a test with the list.
- In production, with diagnostics off, the first panel request of a process logs one line with the count and the subjects.

## The page

While a panel page renders, the gem watches `sql.active_record` and reports: a query slower than `slow_query_ms` (200), the same query shape repeated `n_plus_one_threshold` times (5) in one place (a heuristic, it can flag a legitimate loop), a page with `query_count_threshold` queries (50), and a card or section that failed. Each problem names where it came from (`card :failed`, `section :invoices` or the page).

## Who sees it

`config.diagnostics` is a callable, by default `-> { Rails.env.development? }`. When true, a "N problems" button opens a dialog with the tabs "Configuration" and "This page". Outside development the operator also needs the `:view_diagnostics` permission, and the content is redacted: SQL as a fingerprint (literals replaced by `?`), exceptions as class, declaration site and app frames, without the message. Staging often runs with `RAILS_ENV=production`, so only your app can tell it apart:

```ruby
config.diagnostics = -> { Rails.env.development? || ENV["STAGING"] == "1" }
```

## Events

With `config.diagnostic_events = true` every page problem is also instrumented as `diagnostic.lucid_backoffice` (`kind`, `origin`, `fingerprint`, `duration_ms`, `count`, `controller`, `table`, `page`), even when the dialog is off, for your APM or log. The payload never has SQL with values or exception messages. The gem stores nothing.

## Notes

- `trend: true` runs the card lambda twice.
- With `config.raise_render_errors` (default in test) a failing card raises instead of showing a dash.
