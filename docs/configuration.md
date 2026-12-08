# Configuration

| option | default | |
|---|---|---|
| `current_operator` | required | `->(controller) { operator }` |
| `authenticate` | required | `->(controller) { }`, redirect or render to stop |
| `authorize` | denies | `->(operator, permission, context) { true/false }` |
| `sign_out_path` | nil | `-> { path }` evaluated in the view |
| `sign_out_method` | `:get` | `:get` renders a link; `:delete` (and others) render a button that submits that method, as Devise needs |
| `current_actor` | `current_operator` | actor recorded outside the panel |
| `tenancy` | `:none` | `:none`, `:lucid_tenancy` or an adapter |
| `classification_path` | nil | YAML of categories |
| `categories` | `public contact documents minors financial free_text unclassified` | must include `public` and `unclassified` |
| `hidden_tables` | `[]` | never listed |
| `secret_columns` | `/password\|token\|secret\|digest\|otp\|encrypted/i` | never shown, even revealed |
| `page_size` | 25 | |
| `reveal_duration` | 15 minutes | |
| `reveal_reason_min` | 10 | characters |
| `require_reason` | `true` | `true`/`false` for Reveal, Action and Impersonation, or `{ reveal: true, action: false, impersonation: true }`; a waived reason is recorded as `reason disabled`. E.g. `config.require_reason = Rails.env.production?` or `{ action: !Rails.env.development? }`; production with a waived kind logs a warning at boot |
| `activity_retention` | 6 months | |
| `activity_purge_batch` | 1000 | |
| `dashboard_activity` | `true` | the dashboard lists the 10 latest activity events (operators with `view_activity`) |
| `raise_render_errors` | `Rails.env.test?` | a card or section that fails raises; otherwise it shows a dash and reports to `Rails.error` |
| `diagnostics` | `-> { Rails.env.development? }` | who sees the [diagnostics](diagnostics.md); outside development also needs `:view_diagnostics` |
| `diagnostic_events` | `false` | emit `diagnostic.lucid_backoffice` notifications |
| `slow_query_ms`, `n_plus_one_threshold`, `query_count_threshold` | 200, 5, 50 | limits of the page diagnostics |
| `title`, `layout`, `terms` | | appearance |
| `color_schemes` | `[:dark, :light]` | `[:dark]` or `[:light]` offers one scheme (no toggle) |
| `tenant_color` | nil | `->(tenant) { :magenta }`, a tone of the palette; nil or an unknown tone uses a stable color derived from the identifier |
| `brand_color` | nil (indigo `#4f46e5`) | `#rgb` or `#rrggbb`; text over it is chosen for contrast |
| `theme` | `{}` | token overrides, see [customization](customization.md) |
| `stylesheet` | `:default` | `:default`, a path/URL (or list) that replaces the gem's CSS, or `nil` for none |
| `extra_stylesheets` | `[]` | loaded after the default (or replacement) CSS |

A missing required option or a bad classification raises `Lucid::Backoffice::Error::ConfigurationConflict` at boot, naming the key.

Permissions asked of `authorize`: `:view_dashboard`, `:view_tenant`, `:browse`, `:reveal`, `:read` (readable categories, see `masking-and-reveals.md`), `:view_activity` and those declared by plugins. The gem defines no roles.

`email_available` (default nil): a callable, `-> { true/false }`, that tells Actions whether the app can send email. With nil the gem reads `ActionMailer::Base` (`perform_deliveries`, and for `:smtp` an address other than localhost).

## App links

| Option | Default | |
|---|---|---|
| `tenant_app_link` | `nil` | `->(tenant) { "https://#{tenant.subdomain}.example.com" }`; without it the base is `impersonation.entry_url` |
| `shared_app_link` | `nil` | `"https://example.com"` or a callable, the base for tables of the shared context |
| `app_link_hosts` | `nil` | Array of Strings or Regexps; when set, an absolute App link to another host is refused (422) |

The permission is `:open_app_link`. See [app links](app-links.md).
