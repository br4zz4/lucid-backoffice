# Diagnostics may be shown outside development, redacted and behind a permission

The panel detects configuration problems (names that do not exist, missing indexes, missing partials) and page problems (slow queries, repeated queries, too many queries, failing cards or sections). In development every signed-in operator sees them in full: SQL with binds, exception messages, backtraces. Outside development they are shown only when the app turns them on with `config.diagnostics` (a callable, default `-> { Rails.env.development? }`) **and** the operator holds `:view_diagnostics`; and then they are redacted: SQL appears only as a fingerprint (literals and binds replaced by `?`), a failure shows the exception class, where the card or section was declared and the app's backtrace frames, never the message. Nothing is stored by the gem; an app that wants history turns on `config.diagnostic_events` and subscribes to `diagnostic.lucid_backoffice`, whose payload is always redacted.

Some problems only happen with production data and volume: a card that is fast on seed data and slow on a large tenant, a list that does one query per row only when there are many rows. Restricting diagnostics to development would hide exactly those. Staging often runs with `RAILS_ENV=production`, so only the app can tell staging from production, which is why the switch is a callable the app owns. The redaction exists because exception messages and SQL literals routinely carry personal data (`Couldn't find User with email=...`), and the panel's promise is that a column value never leaves the server unless masked or revealed.

## Considered Options

- **Development only**: rejected. Problems that depend on real data volume would only be seen in an APM, if the app has one.
- **Same content in every environment**: rejected. Messages and SQL literals leak personal data to whoever can open the panel.
- **Gem stores diagnostics in a table with a history screen**: rejected. It duplicates an APM, adds a migration and one more store of possibly sensitive text to protect and purge.
- **Diagnostic events always on**: rejected. Apps that do not route them anywhere would pay for the SQL subscription in every request.

## Consequences

- Apps depend on `:view_diagnostics` existing in their authorization; removing the permission later would expose or hide diagnostics unexpectedly.
- With diagnostics or events on, every panel request subscribes to `sql.active_record` for its duration.
- Redaction is decided by `Rails.env.development?` alone, not by the app's switch: turning diagnostics on in production never shows unredacted content.
