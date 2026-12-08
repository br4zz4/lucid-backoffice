# Masking and reveals

Masks: `nil` shows `—`, `string` columns always `•••••`, `text` columns over 40 characters `[texto, N caracteres]` (up to 40, `•••••`), dates `••/••/••••`, numbers and booleans `•••`. Public columns and revealed categories show the real value. Values whose column type is unknown (Action previews, cards) are treated as `string`.

`Lucid::Backoffice::Reveal.grant(operator:, tenant:, category:, reason:)` needs the `:reveal` permission and a reason of at least `reveal_reason_min` characters. It lasts `reveal_duration`, belongs to that operator, tenant and category, and `Reveal.revoke` ends it at once. Grant and revoke are recorded as activity events with the reason.

## The eye

A reveal is made with the eye in the top bar, next to Sign out: one click opens a modal, one reason (`reveal_reason_min`) reveals, for `reveal_duration`, every category the operator may reveal in the current context (`Reveal.grant_all`). The host app's `authorize` is asked per category and denied ones are skipped; if none is allowed, the answer is 403. While a reveal is active the eye shows when it ends, and clicking it ends all of them (`Reveal.revoke_all`). A reveal belongs to the context it was made in: entering another tenant starts masked again.

The routes are `POST /reveals` (optional `tenant_id`, no `category`) and `DELETE /reveals` (optional `tenant_id`). Each category still gets its own `Reveal` row and its own activity event, all with the same reason.

## The countdown

While a reveal is active the eye reads `Revealed · mm:ss` and counts down from the seconds the server reports; its `title` says when it ends. In the last minute it turns amber. At zero:

- on a page with no unsaved edits, the browser sends the eye's own `DELETE /reveals` and the panel is masked again, without a notice;
- on a page with unsaved edits, the page is not reloaded: the eye shows `Expired` in red and everything marked `data-lb-revealed` is blurred until the operator clicks the eye (the same `DELETE /reveals`). The blur is only visual: the real protection is the server, which masks every request after the deadline.

Without JavaScript the eye reads `Revealed until HH:MM`. Tabs do not talk to each other: ending a reveal in one tab does not stop the countdown in another.

## What a reveal frees

A revealed category frees reading, searching, filtering and sorting by its columns. Without it the column is masked in lists and previews and absent from the filter menu. Action form fields do not depend on the reveal: see unlocking in `docs/actions.md`. Ending the reveal makes stored search criteria on those columns ignored, with a warning.

With `config.require_reason = false` (or `{ reveal: false }`) the eye asks for no reason and the reveal and its events record `reason disabled`.

## Readable categories

The permission `:read`, asked as `authorize.call(operator, :read, { tenant:, category: })` (denied by default), lets the app release a sensitive category for an operator to read without revealing it. A readable category shows its values in clear on lists, records, Action previews, cards, App links and impersonation, and its columns can be searched, filtered and sorted.

- The context is the tenant: allow `:read` of a category only with `tenant: nil`, and inside a tenant it stays masked.
- It is not a Reveal: no reason, no activity event, no eye, no `data-lb-revealed` and no expiry blur.
- It never opens a locked field of an Action: unlocking still asks `:reveal` for the category.
- `public` and `unclassified` are never readable (the first needs no permission, the second is masked by definition); `secret` columns stay hidden.
- `Lucid::Backoffice::Visibility.readable(operator:, tenant:)` lists the readable categories; `Visibility.visible` adds the revealed ones.
