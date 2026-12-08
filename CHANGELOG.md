# Changelog

## 0.22.0

- **Feature:** `column :account_id, :reference, table: :accounts, show: :email` shows a column of the record a foreign key points to, as a link to it. `shared: true` reads the target from the shared schema, so a tenant table can show and link a shared record. See `docs/resources.md`.

## 0.21.1

- **Fix:** the type-to-confirm dialog has even spacing between title, reason, confirmation field and buttons.

## 0.21.0

- **Feature:** a card takes `color:` (a palette tone) to fix its color; without it cards rotate through the palette.
- **Change:** a `format: :text` card with a status tone no longer tints the whole card: the card keeps its own color (rotating or `color:`) and only the status dot carries the status (green `ok`, yellow `warn`, red `danger`).

## 0.20.1

- **Fix:** every button (primary, secondary, danger, highlight, ghost) has the same hover: a light tint over its own color; disabled buttons do not react.

## 0.20.0

- **Feature:** `highlight :attention` (orange), `:danger` or a palette tone marks the principal action of a page: it is listed first, above Edit, and drawn with that color; `danger :high` highlights as `:danger` by default. Order is now principal, Edit, plain, `danger :low`, Destroy. See `docs/actions.md`.
- **Fix:** the hamburger button of the Actions menu no longer has extra space on its right.

## 0.19.0

- **Feature:** a `format: :text` card with a status tone (`ok`, `warn`, `danger`, `neutral`) shows a status dot before its value: it pulses on `warn` (in progress) and is solid green on `ok`. The value is smaller than a figure.

## 0.18.2

- **Fix:** buttons no longer lift on hover, so a hovered button stays aligned with its neighbours.

## 0.18.1

- **Improvement:** the Actions menu button shows only the hamburger icon (the label stays as `aria-label` and `title`), and a disabled action (button or menu item) has a distinct background.

## 0.18.0

- **Feature:** actions are listed in a basic order: Edit first, then plain actions, then dangerous ones (any `danger` level), Destroy last. Declare `danger :low` on an action that should sit with the dangerous ones without asking for a typed confirmation (only `:high` does).

## 0.17.5

- **Improvement:** the reason an action is unavailable shows as a tooltip (`title`) on the disabled item of the Actions menu instead of text under its label.

## 0.17.4

- **Fix:** new `.lb-steps` list (no bullets, no indent, compact text, fixed-size dot) for step lists inside a card.

## 0.17.3

- **Improvement:** the "Actions" menu button shows a hamburger icon (new `menu` icon) before its label.

## 0.17.2

- **Fix:** an unchecked boolean field of an Action now sends `0` (a hidden field before the checkbox), so a form whose only field is a checkbox still reaches the preview; before, `fields` was absent and the preview (with its snapshot) never rendered.

## 0.17.1

- **Improvement:** the App link icon is the last item of the page header actions, as it already is on each row.


## 0.17.0

- **Feature:** `archived :deactivated_at, label: "Deactivated"` in a Resource marks the records whose column is not null as archived. Lists hide them by default and offer a "Show deactivated (N)" toggle (`?archived=1`) that keeps search, filters and sort; archived rows carry a neutral badge. When the Resource of the tenant table declares it, the tenant picker, search and dashboard list hide archived tenants too (adapters take `include_archived:`, default false). See `docs/resources.md` and `docs/tenancy.md`.

## 0.16.0

- **Feature:** `require_reason` in an Action makes its reason mandatory even when `config.require_reason` waives the reason of its kind: the modal shows the reason field, the server refuses a blank or too short reason, and the fixed text `reason disabled` is never recorded for it. Also available inside the block of `destroyable`, `editable` and `creatable`. An Action without it keeps following the config. See `docs/actions.md`.

## 0.15.3

- **Improvement:** inside the Action modal the danger confirmation is a phase of the same modal (the previous step fades and blurs, the confirmation slides in and takes focus; Esc or Cancel go back) instead of a second modal on top.

## 0.15.2

- **Improvement:** the reason an Action is unavailable shows only as a hover title on its disabled button, no longer as a line under it.
- **Fix:** the buttons of the page header share one height and one center line, and the hover no longer lifts them.
- **Improvement:** `link_button` on a row shows its label (compact button) instead of an icon only.

## 0.15.1

- **Fix:** the Action form inside the modal no longer draws its own card (border, shadow, padding) and Cancel has a visible quiet look.

## 0.15.0

- **Feature:** `link_button :key, label:, path: "/tenants/{subdomain}", icon:, permission: :browse` in a Resource adds a button that leads to another screen of the panel, next to the actions of the record and at the end of each row. The path is relative to the panel root, takes `{column}` placeholders (escaped) and is offered only while every column it reads is public or revealed. See `docs/resources.md`.

## 0.14.1

- **Improvement:** the unlock buttons of locked fields are icon-only with the text as a hover tooltip, and the hide button shows a struck-through eye.
- **Improvement:** the Action modal has a fixed header, a scrolling body that fades under it and a fixed footer with Cancel, Preview and Execute side by side; buttons inside the modal have no shadow and Preview moves focus to the reason or the Execute button.

## 0.14.0

- **Improvement:** the one-time secret screen (reset link) has consistent spacing: the warning sits right under the value and Copy and Continue share one row.

## 0.13.0

- **Feature:** `refresh every:, while:` in a Resource reloads the record page while the row says so (for example a job `running`), pausing with the tab hidden or a dialog open.

## 0.12.0

- **Feature:** readable categories. The permission `:read` (asked with `{ tenant:, category: }`, denied by default) lets the app release a sensitive category for an operator to read without revealing it: values in clear on lists, records, Action previews, cards, App links and impersonation, searchable, filterable and sortable, with no Reveal, no activity event and no eye. It never opens a locked field of an Action and never applies to `public`, `unclassified` or `secret`. See `docs/masking-and-reveals.md`.
- **Note:** the length mask `[texto, N caracteres]` now appears only on `text` columns over 40 characters; a longer `string` (and any value whose column type is unknown, such as Action previews and cards) shows `•••••`.
- **Fix:** `lucid:backoffice:check` no longer reports the fields of an `editable` or `creatable` declared with `with:` as missing columns; they are attributes of the Command and need not exist in the table.
- **Feature:** the confirmation of a `danger :high` Action (the reason and typing the tenant identifier or record id) happens in a modal opened by the danger button, with the identifier highlighted in the theme's `danger` color. The modal's submit stays disabled until the reason and the typed value are valid; Cancel, Esc or a click outside close it and clear the fields. The server still checks both.
- **Note:** the I18n key `lucid_backoffice.type_to_confirm` is now `type_to_confirm_html` and wraps `%{expected}` in `<strong class="lb-confirm-word">`. Apps that overrode the old key must rename it.
- **Feature:** Actions, `editable` and `creatable` open in a modal (preview, failure and secret inside it; success closes it and goes to the destination); without JavaScript the page flow remains. See `docs/actions.md`.
- **Feature:** `danger :high, confirm: :column` asks to type the value of a column of the record instead of the id; the server refuses a wrong value and a column that does not exist fails with `ConfigurationConflict`.

## 0.11.0

- **Feature:** App links. `app_link "/schools/{id}"` in a Resource (`tenant:` names the column holding the tenant, a block with `from:` covers odd cases) puts an "Open in app" icon on the record and at the end of each row of its list; the table of the tenants (the adapter's `tenant_table`) and the tenant overview lead to the home of the tenant with no declaration. The base comes from `config.tenant_app_link` (default `impersonation.entry_url`) and `config.shared_app_link`. Needs the permission `:open_app_link` (denied by default), is not offered while a column it reads is masked, never puts the URL in the page (the icon goes through `GET .../app`, which records `backoffice.app_link.open` without the URL and redirects with `no-referrer`) and refuses a non-http(s) scheme or a host outside `config.app_link_hosts`. See `docs/app-links.md`.
- **Feature:** `Impersonation.start(..., landing: "/path")` lands the operator on a screen of the app instead of `/`; the path travels signed inside the token and anything that is not a path of the app falls back to `/`. Inside an Action, `app_link_path` gives the App link path of the record.
- **Feature:** `impersonatable` in a Resource adds a "View as this user" action (reason, preview, activity event, permission `:impersonate`) with a `log-in` icon at the end of each row and on the record; `landing:` and `danger:` are optional and it fails at boot without `config.impersonation.find_user` and `sign_in`.
- **Feature:** `icon :name` on any Action shows the icon before its label.
- **Note:** `Impersonation.enter` returns `[impersonation, landing]` (it returned the impersonation) and the token now carries a Hash, so tokens issued before the upgrade (60 seconds) are refused.
- **Note:** the permission `:open_app_link` joins `Authorization::PERMISSIONS`; adapters may answer the optional `tenant_table`.

## 0.10.1

- **Fix:** with a reason required, the fixed text `reason disabled` is no longer accepted as a reason (it faked a waiver in the activity trail, also when an Action of one kind passed its waived reason to a Reveal or an Impersonation that still required one).
- **Fix:** the sidebar group titles are small again (the generic `h3` rule overrode them); the tenant-search failure message is inserted as text; the switcher shows the "Recent" heading only when there are recents, and the dashboard keeps the tenant table reachable when a page is entirely denied and says so when a search finds nothing.

## 0.10.0

- **Feature:** cards on every page. `r.card` takes `format:` (`:number :currency :percent :text`), `tone:`, `link:`, `trend: true` (difference to the previous period), `category:` (masked until revealed) and `partial:` for app HTML; the lambda receives a context (`period`, `range`, `tenant`, `table`, `record`), and `->(period)` lambdas keep working. `on: :tenant` shows it on the tenant overview, a Resource's `card` above the table list and `record_card` above a record. A failing card shows a dash and reports to `Rails.error` (`config.raise_render_errors`, on in test).
- **Feature:** `r.section(key, partial:, on: :dashboard | :tenant)` (`tenant_section` is `on: :tenant`) and the dashboard lists the 10 latest activity events (`config.dashboard_activity = false` turns it off).
- **Feature:** `r.page(:key, label:, context:, permission:) { |p| p.card ...; p.section ... }` declares a read-only screen at `/backoffice/pages/:key` without a controller.
- **Feature:** `r.menu` takes `table:`, `page:` or `path:` (string or `->(tenant)`), `icon:` (inline SVG set or an app partial), `group:` and `context:`; items sit at the top of the sidebar in every context. The icons are from Lucide (ISC, see `NOTICE`).
- **Feature:** diagnostics. `bin/rails lucid:backoffice:check` and `assert_backoffice_config_valid` list names that do not exist (with suggestions), missing indexes on filters and foreign keys, and missing partials. A dialog in development (and where `config.diagnostics` and the `:view_diagnostics` permission allow, redacted) shows slow, repeated and too many queries and failing cards per page; `config.diagnostic_events` emits `diagnostic.lucid_backoffice`. See `docs/diagnostics.md` and ADR 0003.
- **Note:** `ui/_stat_card` receives `result` and `ctx` (plus `label` and the formatted `value`); rendering it with only `label` and `value` still works. `Registry::Section#name` is now `#key`.
- **Note:** the dashboard now shows recent activity by default; set `config.dashboard_activity = false` to keep it as before.

## 0.9.0

- **Feature:** `config.require_reason` waives the reason (default `true`): `false` for a Reveal, an Action and an Impersonation, or `{ reveal: true, action: false, impersonation: true }` for some of them (a missing kind stays required; an unknown key or value fails the boot with `ConfigurationConflict`). Without the reason the field disappears and the activity trail records the fixed text `reason disabled` (shown as "Reason disabled"), with subjects, changed fields and payload as always. `reason_kind :impersonation` on an Action makes it follow another kind's setting. Booting in production with any reason waived logs a warning. Decide by environment in the initializer: `config.require_reason = Rails.env.production?`.

## 0.8.0

- **Feature:** tenants are searched on the server when the adapter answers the optional `search(query, limit:, offset:)` and `count(query)` (both or none; the `lucid_tenancy` adapter does, matching name and identifier case-insensitively, wildcards literal). The context switcher then shows the operator's 5 most recent tenants (kept in the session) and searches as they type (250 ms debounce, `GET /backoffice/context/tenants?q=`, up to 20 results, `no-store`); the tenant table of the dashboard searches (`?q=`) and paginates on the server. An adapter without `search` keeps the 0.7.0 behavior (full list, filtered in the browser).

## 0.7.0

- **Feature:** light and dark color schemes. Without a choice the panel follows the system; the moon/sun button at the foot of the sidebar switches and saves the choice in the `lb_theme` cookie (no flash on load). `config.color_schemes = [:dark]` (or `[:light]`) offers a single scheme and hides the button.
- **Feature:** layered design (slate backgrounds, distinct surfaces), a button hierarchy (primary, secondary, danger, ghost), cards and flashes with a tinted background and a thin colored border, and a palette (`indigo orange yellow lime magenta`) as theme tokens.
- **Feature:** a row of a record list leads to the record (Cmd/Ctrl-click and middle click open a new tab; selecting text does not navigate). The id is a pill and the label column is bold.
- **Feature:** the context card became a switcher with search; the tenant list of the dashboard is a table with search and clickable rows. Tenants get an avatar with initials and a stable color (`config.tenant_color = ->(tenant) { :magenta }` to choose).
- **Feature:** `column :plan, :badge, tones: { pro: :indigo }` renders a badge (tones optional; a value without a tone gets a palette tone derived from it). `column ..., :signal` accepts every tone.
- **Feature:** the sidebar groups tables by the Resource `group`, with `group :billing, color: :orange`. Tables without a group stay under "Data".
- **Feature:** `featured` on an Action keeps it visible in the header when the others fold into the actions menu.
- **Feature:** `config.theme = { radius: "6px", light: { bg: "#fafafa" } }` overrides tokens of a single scheme.

### Breaking

- The default accent is indigo `#4f46e5` (was lime `#c6ff00`), `ok` is green `#22c55e` and the backgrounds are no longer black. To keep the old look: `config.brand_color = "#c6ff00"`, `config.color_schemes = [:dark]` and `config.theme = { bg: "#000", surface: "#0a0a0a", raised: "#141414" }`.
- `Lucid::Backoffice::Theme::DEFAULTS` was removed; use `Theme.tokens(config, scheme: :dark)`.
- The classes `lb-context-leave`, `lb-context-switch` and `lb-enter` were removed (leaving a tenant is choosing the shared context in the switcher).

## 0.6.2

- **Chore:** compatible with lucid-case 2.0. The activity observer keeps reading the complete `input` and `content` of each case (observers are unchanged in 2.0). The test Gemfile uses lucid-case `v2.0.1`.

## 0.6.1

- **Fix:** the message of a failed action reads `Lucid::Case::Result::Error.messages` when the result is a `Lucid::Case::Result` (lucid-case 0.6.0 and 1.1.0), so an `ActiveModel::Errors` shows its first full message instead of an object dump. Other results keep the previous path.

## 0.6.0

- **Feature:** `column :status, :signal, tones: { ... }, pulse: [...]` shows a column as a colored dot (green `ok`, amber `warn`, red `danger`, gray `neutral`) and a label, blinking for the keys in `pulse` (and still under `prefers-reduced-motion`). The keys come from the model's enum (Rails `enum` or enumerize) with no `values:`; `values:` maps the stored value to a key for any other column. The label is `label:` (a callable), or the I18n key `lucid_backoffice.values.<table>.<column>.<key>`, or `:key`. A `tones` or `pulse` key that is not a value, a value without a tone, or an unknown tone fails the boot with `ConfigurationConflict`. Masked cells show no signal. Filter and search keep working on the stored value. Override the `lucid/backoffice/ui/_signal` partial to change the markup.

## 0.5.6

- **Feature:** a column backed by an ActiveRecord `enum` shows its symbol (`:active`) instead of the stored number, in the list and on the record. Masked values stay masked.

## 0.5.5

- **Fix:** the Action execute no longer answers "This action was already run or the form expired" right after a preview on apps that store the session with `activerecord-session_store`. The panel changed session hashes in place (`lb_action_nonces`, `lb_queries`), and that store does not save an in-place change to a key that already exists; the controllers now assign a new hash.

## 0.5.4

- **Fix:** an Action form no longer answers 422 (`InvalidAuthenticityToken`) when the app uses `per_form_csrf_tokens` (the Rails 8 default). The Execute buttons post to another path (`formaction`) than the preview the form was built for, so the per-form token never matched; the panel controllers now use the session token (`per_form_csrf_tokens = false` on `Lucid::Backoffice::ApplicationController`).

## 0.5.3

- **Feature:** an Action field takes `label:` (a String or a callable, so it can be translated); without it the label is still the humanized name.

## 0.5.2

- **Fix:** the top bar no longer has a `backdrop-filter`. The sidebar is `position: fixed` inside the top bar, and any filter on an ancestor turns that into the top bar's own box, which squeezed the sidebar into it and let the breadcrumb show through. The top bar is a solid black again; the sidebar keeps its glass.

## 0.5.1

Fixes found reviewing 0.5.0.

- **Fix:** an unlocked field no longer gets lost between the preview and the execution, and no field value (an unlocked masked value, a new secret) nor the CSRF token reaches the URL: the preview is `POST /actions/:action_key/preview`, and a field the operator unlocked comes back open, hidden and with its value, ready to execute.
- **Fix:** an Action form sent from a panel without a tenant answered 404, because the empty `tenant_id` hidden field was read as a tenant; a blank `tenant_id` now means no tenant.
- **Fix:** the countdown no longer reads a page as edited just because a `<select>` has no explicit option, so the list pages mask again by themselves at zero; the hide-value button works on Safari and Firefox for macOS; the automatic `DELETE /reveals` is sent once (with a fallback for browsers without `requestSubmit`); the unlock error is announced and the show/hide toggle exposes `aria-pressed`.

## 0.5.0

A finished look for the panel, a countdown on the reveal, and one-field-at-a-time unlocking in Action forms (ADR 0002).

- **Look:** forms, sections and tables as cards with a violet glow behind a black panel; focus rings, a chevron on selects, glass on the sidebar and top bar. The sidebar's current item is plain text on a soft background (no border, no bar), table names are truncated with the full name as `title`, and the "Data" heading is sans, not mono. Search has a magnifier and Enter submits; the "+ Filter" popover has visible Column and Value labels and an "Apply filter" button; filter chips look like tags.
- **Countdown:** the eye shows `Revealed · mm:ss` (the time it ends is its `title`), from the seconds the server reports (`data-lb-remaining`), amber in the last minute. At zero a clean page sends the eye's own `DELETE /reveals` and comes back masked, without a notice; a page with unsaved edits keeps them, shows `Expired` in red and blurs what was shown as revealed until the operator masks again. Without JavaScript it still reads `Revealed until HH:MM`.
- **Revealed marks:** the server marks every value it shows revealed with `data-lb-revealed` (table cells, record detail, Action previews, filter chips). The Action preview no longer masks revealed values by default.
- **Unlock:** a field over a column that is not public starts locked in Action forms, with or without a reveal. "Unlock" (a masked column) reads the current value through `POST /actions/:action_key/fields/:field/unlock` (`no-store`), needs the `:reveal` permission of the category and records `backoffice.field.unlock` (table, column, record, action; no value, no reason). A `secret` or hidden column only offers "Set new value": the current value is never read. After leaving the field the value is hidden again, with an eye to peek.
- **Actions record what they changed:** the event of a transactional Action over a record now carries the record as subject and the names (never the values) of the attributes it changed.

### Breaking

- A Reveal no longer unlocks Action form fields. A submitted value for a locked field is used only when the field is listed in `unlocked[]` and the operator may reveal its category (a hidden column also needs a non-blank value); otherwise the current value is used.
- `Action#initial_values` and `Action#locked_names` no longer take `revealed:`; `Action#with_locked_current` takes `unlocked:` and `operator:`; `Action::Runner.call` takes `unlocked:` instead of `revealed:`.
- `Records::Cell` and `Action::Preview::Change` gain a `revealed` attribute (default `false`).
- `DELETE /reveals` with nothing to end no longer shows the "Reveal ended" notice.

## 0.4.1

- **Fix:** the Action form carries the `authenticity_token`. It is a GET form whose execute button posts (`formmethod: :post`), and Rails adds no token to GET forms, so every Action run answered 422 once forgery protection was on.

## 0.4.0

Manage data in the panel: search, filter and sort by the columns the operator can read, follow foreign keys, and create, edit or delete records the app declared, always as an Action (reason, preview, permission, event).

- **Query:** a text search, equality filters and sorting over the visible columns: public ones always, masked ones only while their category is revealed. Criteria on masked columns go through `POST /data/:table/query` and are kept in the session (`?q=<token>`), never in the URL or the logs; `backoffice.browse` records column names only (ADR 0001).
- **Relations:** foreign-key values link to the record; "Related" lists the tables that point at it, with counts.
- **Record actions:** `creatable`, `editable` and `destroyable` on a Resource generate the Actions (`create_<table>`, `edit_<table>`, `destroy_<table>`), with permissions `:create_record`, `:update_record`, `:destroy_record`. They take a block to configure the generated Action (`label`, `field`, `submit`, `secret`, `preview`, ...). Collection Actions (`on :users, collection: true`) appear in the header of the list.
- **Locked fields:** an Action field over a masked column is shown as dots, disabled and never submitted; the server reads the current value. Closes a leak of `initial_values`.
- **Submit options:** `submit :key, label:, if:` gives several execute buttons; `email_available?` (from the ActionMailer settings, or `config.email_available`) lets an app hide the email one.
- **One-time secret:** `secret { |value| string }` shows a value once, to copy, after the Action runs (no redirect, `no-store`, never in flash, session, activity or logs).

### Breaking

- `editable` Actions now need the permission `:update_record` (was `:run_action`).
- `Resource.search` accepts masked columns (they are searched only while revealed); it refuses only hidden ones.
- `Records.list` takes `query:`; `Action#initial_values` takes `revealed:` and returns `Action::Field::LOCKED` for masked columns; `Runner.call` takes `revealed:` and `submit:`.
- An Action field named like a non-public column of its record is locked unless the category is revealed: classify the column as `public` if the operator should always edit it.

## 0.3.1

- **Fix:** `GET /assets/lucid_backoffice.js` answered 422 in apps with `protect_from_forgery` (Rails blocks cross-origin JavaScript GETs), so no JS ran. `AssetsController` skips forgery protection (it only serves public static files).
- The reveal eye works without JavaScript (`<details>` panel, no disabled submit).
- The shared context is called "Home". Breadcrumb in muted colors on one line (last item only on mobile); sidebar items look like buttons.

## 0.3.0

New layout: a sidebar with the current context, a top bar with the reveal eye and Sign out, a standard page header and an empty state. Works with and without tenancy.

- **Context:** the shared context (the default, and the only one without tenancy) and one context per tenant. The sidebar card shows where the operator is, with "Switch" / "Leave tenant" only when the adapter answers `multi_tenant?`. Tables, activity and reveals belong to the context. New screen `/tenants/:tenant_id/activity`.
- **Reveal eye:** one button in the top bar next to Sign out. One click opens a modal, one reason reveals every category the operator may reveal in the context (`Reveal.grant_all`); an active reveal shows "Revealed until HH:MM" and ends all of them with one click (`Reveal.revoke_all`). One `backoffice.reveal.grant`/`revoke` event per category.
- **Page header:** breadcrumb in the top bar, title, subtitle and Actions on the right. More than 3 Actions go into a menu; an unavailable Action is a disabled button with the reason under it. Fixes the Action button text that was invisible on the accent background.
- Empty tables show a message; the pager shows "1–50 of N"; the dashboard lists an "Enter →" button per tenant.
- New `configuration.terms[:shared]` renames the shared context.

### Breaking

- `POST /reveals` ignores `category` and reveals every category the operator may reveal. `DELETE /reveals/:id` is gone; use `DELETE /reveals` (ends all the operator's reveals in the context).
- The `ui/_reveal_toggle` partial and its CSS (`lb-reveal`, `lb-reason-form`) are gone, and so is the top `lb-nav`: apps that override `ui/*` or use `config.layout` should render `lucid/backoffice/shared/topbar` (sidebar, eye and Sign out) or keep their own layout.
- `ui/_actions` no longer renders its own section and heading; it is rendered by `ui/_page_header`.
- Custom tenancy adapters must answer `multi_tenant?` (the bundled ones do).

## 0.2.4

- The actions of a record are evaluated inside its tenant, so guards that query tenant tables (`unavailable`, `only_if`) work on the data screen.

## 0.2.3

- `Action.redirect_to { |value| url }`: where the operator goes after a successful run (used by impersonation to open the tenant host).

## 0.2.2

- `config.sign_out_method` (default `:get`): with `:delete` the layout renders a button instead of a link, which is what Devise's `sign_out_via :delete` needs.

## 0.2.1

- The Lucid::Case integration ignores events without a name (anonymous Commands) instead of failing the Command.

## 0.2.0

Corrective actions and impersonation.

- `Lucid::Backoffice::Action` DSL: `on`, `field`, `only_if`, `unavailable`, `preview`, `perform` (a block or `with:` a Lucid::Case Command), `result`, `danger`, `transaction`. The preview, the state check, the mandatory reason, the permission and the `backoffice.action.<key>` event are derived.
- `editable` on a Resource generates an "Edit" action over only the listed fields.
- Impersonation: read-only, masked, time-boxed, one-time token, page views recorded, banner, `ImpersonationGuard` and `ImpersonationMask` for the app.
- Generators `lucid:backoffice:action` and `lucid:backoffice:impersonation`.
- `Activity.track(undo_on_failure:)`.

## Unreleased

- New default look inspired by brazza.tech: black surfaces, lime accent, hairline borders, pill buttons, mono labels. System font stacks, no external requests.
- Design tokens as CSS custom properties (`--lb-bg`, `--lb-accent`, ...), served by `assets/theme.css` (no inline styles, CSP friendly) and set with `config.theme` and `config.brand_color`.
- `config.stylesheet` replaces the gem's CSS entirely; `config.extra_stylesheets` adds to it. Values are validated at boot (`ConfigurationConflict`).
- `lucid/backoffice/shared/_head` partial so a custom `config.layout` gets the same assets.
- Assets are served with ETag and `X-Content-Type-Options: nosniff`.

## 0.1.0

Initial release.

- Read-only panel over the tables of the app (and of each tenant), with every column masked by default.
- Classification in a versioned YAML; convention for `id`, `*_id`, `*_type`, `created_at`, `updated_at`.
- Reveals by category, per operator and tenant, with a mandatory reason and a deadline.
- Activity trail: `Activity.track`, optional `lucid-case` and `active_job` integrations, purge task, activity screen.
- Authentication, roles and permissions through configuration (`authorize` denies by default).
- Tenancy adapters: single-tenant and `lucid-tenancy`.
- Resources DSL, dashboard cards, plugin registry, screens of the app inside the layout, generator and test helpers.
