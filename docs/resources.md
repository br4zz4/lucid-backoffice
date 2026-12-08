# Resources

A table works with no declaration. A resource only adjusts it:

```ruby
class Purchases < Lucid::Backoffice::Resource
  table :purchases
  group :billing
  columns :id, :email, :status
  hide :internal_note
  column :status, :badge
  search :id
  filter :status
  association :items, table: :purchase_items, foreign_key: :purchase_id
  label(from: :email) { |row| row["email"] }
end
```

`search` names the columns the text search covers (default: every text column). A hidden column (`hide`, `secret_columns`) can never be searched; a masked one is searched only while the operator has revealed its category. `filter` suggests the filters of the "+ Filter" menu. `association :items, table: :purchase_items, foreign_key: :purchase_id` adds a table to "Related". Foreign keys of the database and `x_id` => `xs` are found by themselves. `label` and `column ... render:` take `from:` so the value is masked by the category of its source column, and without `from:` it counts as `unclassified`.

## Badges and groups

`column :plan, :badge, tones: { pro: :indigo, team: :orange }` shows the value as a badge. `tones` is optional; a value without a tone gets a palette tone derived from the value, always the same. The keys come from the model's enum, or `values: { 0 => "free" }`; without either the stored value is the key. Tones: `ok warn danger neutral indigo orange yellow lime magenta`. `group :billing, color: :orange` puts the table under a sidebar group with a colored marker (the title is the I18n key `lucid_backoffice.groups.billing`); a group declared with two colors fails the boot.

## References

`column :account_id, :reference, table: :accounts, show: :email` shows, in place of the foreign key, the `show` column of the record it points to, as a link to that record. `shared: true` looks the target up in the shared schema, for a tenant table pointing at a shared one (the link then leads to the shared record). The value is masked by the category of `show` in the target table, so it needs the same reveal as the column itself, and the records come in one query per page. A missing target shows the stored id; `lucid:backoffice:check` reports a target table or `show` column that does not exist.

## Status as a signal

`column :status, :signal` shows a status as a colored dot and a label (green, amber, red, gray or any palette tone), blinking while work is in progress:

```ruby
class SubdomainProvisionings < Lucid::Backoffice::Resource
  table :subdomain_provisionings
  column :status, :signal,
         tones: { pending: :neutral, running: :warn, propagating: :warn, succeeded: :ok, failed: :danger },
         pulse: %i[running propagating]
end
```

- **Keys:** read from the model's enum (a Rails `enum`, or enumerize through `enumerized_attributes`), so the stored `2` shows as `succeeded`. For a column without an enum, pass `values: { 0 => "off", 1 => "on" }` (stored value to key).
- **Tones:** `:ok` (green), `:warn` (amber), `:danger` (red), `:neutral` (gray), `:indigo`, `:orange`, `:yellow`, `:lime`, `:magenta`. Every key needs a tone, and a `tones` or `pulse` key that is not a value, or an unknown tone, fails the boot with `ConfigurationConflict`.
- **Pulse:** the keys that blink; the animation is off under `prefers-reduced-motion`.
- **Label:** `label: ->(key) { ... }`, else the I18n key `lucid_backoffice.values.<table>.<column>.<key>`, else `:key`. Keep the translations in your project.
- **Masked cells** show no signal. Filters and search keep working on the stored value.
- **Markup:** override the `lucid/backoffice/ui/_signal` partial (`signal`, `cell` locals).

## Creating, editing and deleting

Nothing is writable unless declared. Each declaration generates an Action and takes an optional block to configure it:

```ruby
class Users < Lucid::Backoffice::Resource
  table :users
  creatable :name, :email, :role, with: User::Invite do
    label "New user"
    field :role, :select, choices: -> { User.role.values }, default: "owner"
    submit :email, label: "Create and send by email", if: -> { email_available? }
    submit :link, label: "Create and copy link"
    secret { |result| result[:set_password_url] }
  end
  editable :name, :email, :role
  destroyable
end
```

| declaration | key | permission | default write |
|---|---|---|---|
| `creatable *cols, with:` | `create_<table>` | `:create_record` | `Model.create!` |
| `editable *cols, with:` | `edit_<table>` | `:update_record` | `record.update!` |
| `destroyable with:` | `destroy_<table>` (`danger :high`) | `:destroy_record` | `record.destroy` |

Validation errors become a readable failure and nothing is written. `creatable` and `destroyable` need an ActiveRecord model for the table and `creatable` refuses hidden columns, both at boot.

## Cards

`card :revenue, label: "Revenue", value: ->(ctx) { ... }` shows a card above the table's list (`ctx.table` is the table, with the period toggle in the page). `record_card :ltv, label: "LTV", value: ->(ctx) { ctx.record.user.purchases.sum(:amount) }` shows it above one record, with `ctx.record` loaded in the current context (no period toggle there; the table needs an ActiveRecord model). Both take the options of `r.card` (see [plugins](plugins.md)); `permission:` is checked in the context of the table.

## Refresh

`refresh every: 10.seconds, while: ->(row) { %w[queued running].include?(row["status"]) }` reloads the record page every `every` (an Integer of seconds or a Duration, at least 5) while the lambda is true for the row (raw columns, string keys); without `while:` it never stops. The reload waits while the tab is hidden or a dialog is open, and a failing `while:` stops it and reports to `Rails.error`. Without `refresh` the page is static.

## App link and impersonatable

`archived :deactivated_at, label: "Deactivated"` marks as archived the records whose column is not null: the list hides them, shows a "Show deactivated (N)" toggle (`?archived=1`, search, filters, sort and the count respect it) and badges them while shown. Only `IS NULL` is asked of the column, so its value is never revealed; `lucid:backoffice:check` fails when the column does not exist. On the Resource of the tenant table it also hides archived tenants from the picker, search and dashboard.

`link_button :enter, label: "Enter school", icon: :log_in, path: "/tenants/{subdomain}"` adds a button to another screen of the panel (path relative to the panel root, `{column}` placeholders escaped) on the record, next to the actions, and on each row; it needs `permission:` (default `:browse`) in the table's context and public or revealed columns. `app_link "/schools/{id}"` points a table to its screen in the app (an icon on the record and on each row); `impersonatable` adds "View as this user". See [app links](app-links.md) and [impersonation](impersonation.md).
