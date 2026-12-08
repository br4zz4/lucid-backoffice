# Lucid Backoffice — context

Glossary of the panel's domain. No implementation detail.

## Terms

**Operator** — the person signed in to the panel. Comes from the app (`current_operator`); the gem never owns operators.

**Context** — the data space the operator is working in. There is always the **shared context**; each tenant is one more context. The operator is always inside exactly one context, chooses it in the sidebar and sees the tables, activity and reveals of that context only.
_Avoid_: area, scope, workspace.

**Shared context** — the context of data that belongs to no tenant (the shared schema, e.g. `public`). It is the default context and the only one in a panel without tenancy. Dashboard, the tenant list, plugin menus and the global activity live here.
_Avoid_: global area, public area.

**Tenant context** — the context of one tenant, entered by choosing it. Holds the tenant overview (schema health, tenant sections), its tables and its activity.

**Column category** — the privacy class of a column, from the classification YAML: `public`, a sensitive category (`contact`, `documents`, …), `unclassified`, or `secret`.

**Masked column** — a column whose category is neither `public`, nor readable, nor revealed for the operator in the current context. Its value never leaves the server in clear.

**Hidden column** — a column the panel never shows nor lets anyone filter by: `secret` category or listed in a Resource's `hide`.

**Reveal** — an operator unmasking, with a reason and for a limited time, every category they may reveal in one context. Recorded per category; ending it ends all of them.
_Avoid_: unmask, unlock.

**Readable category** — a sensitive category the host app lets an operator read without a Reveal, in one context (the `:read` permission). Not public: other operators may still see it masked. Needs no reason, has no deadline and is not part of the eye.
_Avoid_: public, always revealed, open category.

**Visible column** — a column the operator can read right now: `public`, of a readable category, or masked but revealed. Only visible columns can be searched, filtered or sorted.

**Action** — the only way the panel writes to the app's data: declared in code, with a reason, a preview, a permission and an activity event.

**Record action** — an Action derived from a Resource declaration (`creatable`, `editable`, `destroyable`) instead of written by hand. Same guarantees as any Action.

**Danger confirmation** — the last step of a high-danger Action: in a modal over the preview, the operator gives the reason and types the identifier of what is affected (the tenant identifier inside a tenant, the record id outside), shown highlighted in the danger color. Nothing runs until both match; the server checks the typed value again.
_Avoid_: double confirm, are-you-sure.

**Locked field** — a form field over a column that is not `public`: shown as dots, disabled, never submitted. A Reveal does not open it; only the operator unlocking that one field does. Forms are independent of the Reveal and its deadline.

**Unlocked field** — a locked field the operator opened, one at a time, to edit it. Over a masked column, unlocking reads the current value (needs the permission to reveal that category and leaves an event, no reason); over a hidden column it only lets a new value be written, the current one is never read. It stays open while the page is open and shows dots again when the operator leaves it.
_Avoid_: revealed field.

**Reveal deadline** — when the operator's Reveal in the context ends. Reaching it masks the page again without any notice; only when the operator has unsaved edits on the page does the eye say it expired, with what was displayed as revealed blurred until they mask it.

**Collection action** — an Action on a table as a whole rather than on one of its records (e.g. creating a record); offered in the header of the table's list.

**Submit option** — one of several ways to execute the same Action, each its own button at the final step, hidden when the app says it is not available; reason, preview and activity event are the same whichever the operator picks.

**One-time secret** — a value an Action hands back to the operator exactly once, right after it runs, to be copied and passed on (e.g. a set-password link). Never stored, logged, put in a link to click, nor recorded in the activity trail.
_Avoid_: token, password (when meaning this result).

**Card** — a small block on a panel page holding either one figure the app computes (with an optional tone, link and trend against the previous period) or an app-rendered fragment. Declared by the app for the dashboard, the tenant overview, a table's list, a record or a page. The figure is the app's own code and is shown as is, unless the app gives the card a column category, which masks it until a Reveal.
_Avoid_: widget, metric, tile.

**Section** — a larger app-rendered block on a panel page, below the cards.

**Menu item** — an entry the app adds to the top of the sidebar, pointing to a table of the current context, a Page or a path; the app alone chooses which exist.
_Avoid_: main entity, pinned table.

**Page** — a screen the app declares inside the panel, made only of cards and sections, in the shared context, in a tenant context or in both. Read-only: writing still goes through Actions.
_Avoid_: dashboard (that is the panel's own home), screen (an app screen has its own controller).

**Diagnostic** — a problem the panel detects in how the app configured it (a name that does not exist, a missing index, a missing partial) or in how one of its pages ran (a slow query, a repeated query, too many queries, a failing card). Shown only to whom the app allows, and redacted outside development.

**Reason** — the operator's justification for a Reveal, an Action or an Impersonation, recorded in the activity trail. Required by default; the app may waive it for all three kinds or for some of them, and then the trail records the fixed text "reason disabled" instead, so the absence of a justification is explicit, never silent. An Action may still require it on its own, whatever the app waived for its kind.
_Avoid_: justification, comment, note.

**Tone** — the color meaning of a displayed value (a signal, a badge, a group marker, a tenant avatar): one of the semantic tones `ok`, `warn`, `danger`, `neutral`, or one of the palette tones `indigo`, `orange`, `yellow`, `lime`, `magenta`. A value without a declared tone gets a palette tone derived from the value itself, always the same.
_Avoid_: variant, color (when meaning this).

**Color scheme** — the light or dark appearance of the panel. Follows the operator's system until they choose one, and the choice holds in that browser. An app may allow only one scheme.
_Avoid_: theme (the theme is the set of tokens; a scheme is one of its two variants).

**App link** — a way out of the panel to the same thing in the host app: a record or a tenant opened at its own screen in the app (e.g. a school's home). The app says where each one lives; the gem only offers it to operators allowed to follow it, never when it would put a masked value in the address, and records every time it is followed.
_Avoid_: external link, deep link, shortcut.

**Archived record** — a record the app marks as out of use: hidden from lists and tenant pickers until the operator asks to see it, never removed.
_Avoid_: deleted, soft-deleted, inactive.

**Landing** — where an Impersonation drops the operator inside the app once it begins; the app's root unless the app chooses a screen, usually the App link of the record it started from.

**Email available** — whether the host app can send email at all; the gem asks the app (with a default read from the app's mailer settings) and never knows the provider.
