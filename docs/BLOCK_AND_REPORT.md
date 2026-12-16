# Block and report

Apple guideline 1.2: an app with user-generated content and user-to-user
contact must let people block abusive users and report offensive content.
Story `ugcrb1` (backend); the app surfaces are `ugcrb2`. Epic locked
decision #2 (2026-12-11): "Report" reaches support; "Block" stops
requests, invites and shares from that user.

## What a block does

A block is created by one user (the *blocker*) and stored one-directionally
(`user_blocks`), but its effect is **symmetric**: neither user can reach the
other through any path below, and each is hidden from the other's user
search.

At the moment of blocking, in one transaction:

| Data between the two | What happens | Restored on unblock? |
|---|---|---|
| Friendship (both rows) | deleted | no |
| Pending friend requests, either direction | `declined` | no |
| Pending invitations, either direction (incl. an email invitation to the other's address) | `revoked` | no |
| Shared spaces both belong to (recipe books, shopping lists, pantries, calendars, meal events) | **unchanged** | — |

**Shared spaces are deliberately left alone.** Both users keep their
access; the blocker can leave, or (as owner) remove the other, with the
existing endpoints. Removing either side automatically would let a block
evict an owner from their own book, or cost the blocker a book they rely
on. Consequence: activity inside a space they share (recipes added, notes,
forks, partner-cooked pushes, shopping-list events, member lists) still
flows between them until one of them leaves.

**The blocked user is not notified**, and cannot list who blocked them
(`GET /v1/users/me/blocks` shows only the caller's own blocks). They find
out only by trying to reach the blocker: every send path answers both
sides with 403 `USER_BLOCKED` (230). The message differs by side — "You've
blocked this user. Unblock them to continue." vs "You can't interact with
this user." — which tells the blocked user nothing the refusal itself does
not.

Public content reached by a link or token (public recipe and book pages,
share tokens) is anonymous by design and is not blocked. Public recipes
whose book owner is in a block with the viewer are hidden from search.

## Every surface, and whether a block covers it

The guard is one predicate, `services/api/src/api/v1/user_blocks/guard.py`
(`ensure_not_blocked` for send paths, `blocked_user_ids` /
`BLOCKED_USER_IDS_SQL` for search filters).

| Surface | Endpoint | Covered by | Counterparty checked |
|---|---|---|---|
| Send friend request | `POST /v1/friends/requests` | guard | target |
| Accept friend request | `POST /v1/friends/requests/{id}/accept` | guard | sender |
| Send invitation (recipe book, pantry, shopping list, meal event, calendar; by id, username or email) | `POST /v1/invitations` | guard | target user (an email with no account has none) |
| Accept invitation (incl. email invitations claimed after the block) | `POST /v1/invitations/{id}/accept` | guard | inviter |
| Preview invite link | `GET /v1/invite-links/{token}` | guard | link creator |
| Join via invite link | `POST /v1/invite-links/{token}/join` | guard | link creator |
| Add recipe-book member directly | `POST /v1/recipe-books/{id}/members` | guard | target |
| Add shopping-list member directly | `POST /v1/shopping-lists/{id}/members` | guard | target |
| Join shopping list by share code | `POST /v1/shopping-lists/join/{code}` | guard | list owner |
| Invite meal-event participant | `POST /v1/meal-events/{id}/invite` | guard | target |
| User search | `GET /v1/users/search` | filter | both directions |
| Unified search, users | `GET /v1/search` | filter | both directions |
| Unified search, public recipes (exact, fuzzy, semantic tiers) | `GET /v1/search` | filter | book owner |
| Friends list, friend profile | `GET /v1/friends`, `/friends/{id}` | friendship deleted | — |
| Pending requests / invitations lists | `GET /v1/friends/requests`, `GET /v1/invitations` | declined / revoked | — |

Not covered, by decision: activity inside a shared space (see above), and
joining a space through a *third* member's invitation or link — the check
is between the inviter and the invitee.

A refused recipe-book member add no longer sends a "book shared" push:
before `ugcrb1` the router sent it whatever the add returned.

## In the app (`ugcrb2`)

Report and Block sit in a "⋮" menu on every place the app shows another
person (`app/lib/features/safety/`). The signed-in user's own row never
gets one.

| Where | Report | Block | After a block |
|---|---|---|---|
| Search → people | the user | yes | the row disappears, and so do their public recipes |
| Search → public recipes | the recipe, and the book owner | the owner | the owner's recipes disappear |
| Invitations → received | the sender | yes | their invitations leave both tabs |
| Invite-link preview | the link creator | yes | the preview closes |
| Recipe book → Members | each member | yes | the row stays: membership is unchanged |
| Calendar → Members | each member | yes | the row stays: membership is unchanged |
| Recipe detail, in a book someone else owns | the recipe | — | — |
| Profile → Blocked users | — | Unblock | — |

Since `ugcrb2`, every member of a shared book can open its member list
(read-only unless owner); before, only the owner could, which left
viewers and editors no way to reach another member.

Not covered, because the app has no such screen: a friend list, a
friend's profile, and incoming friend requests (the API has them; the app
never shows them). Also not covered: meal-event participant chips,
shopping-list presence avatars, and recipe notes (notes show no author,
and the API has no note report target; reporting the recipe covers them).

The block confirmation states only what the server does: no requests,
invitations, direct adds or invite-link joins either way, hidden from
each other's search, friendship and pending invitations removed, shared
spaces kept, the other person not notified. A report confirms "sent to
the Palateful team" and promises nothing about review time. A report
that fails says so with Retry (`showMutationFailureSnackbar`); reports
never use the feedback sheet's offline queue, whose failed write is
silent.

## Reporting

`POST /v1/reports` files a row in the existing feedback inbox
(`user_feedbacks`, `category = 'report'`) through the same writer as
`POST /v1/users/me/feedback`, so a report reaches Leo the same three ways
feedback does: the admin push fan-out, the in-app admin inbox
(`GET /v1/admin/feedback`), and

```bash
DATABASE_URL=<prod-url> python services/api/scripts/fetch_feedback.py \
    --category report --since 30d --status all --format json
```

`context` holds the target and a snapshot taken at report time:

```json
{"target_type": "recipe", "target_id": "…", "reason": "spam",
 "target_label": "Pad Thai", "reported_user_id": "…", "recipe_book_id": "…"}
```

`reported_user_id` is the user for a user report and the book owner for
content (null for a book with no owner). Reporting does not block; the app
offers both.

Retention, for the privacy policy (`pvpol1`): a report is deleted with the
*reporter's* account (`user_feedbacks.user_id` cascades). A report *about*
a user survives that user's deletion, with their id and username/name
snapshot in `context` — there is no foreign key from `context`.

## API

| Method | Path | Body | Success |
|---|---|---|---|
| `POST` | `/v1/users/{user_id}/block` | — | 201 `{blocked_user, already_blocked: false}`; 200 with `already_blocked: true` if already blocked |
| `DELETE` | `/v1/users/{user_id}/block` | — | 200 `{unblocked: true}` |
| `GET` | `/v1/users/me/blocks` | — | 200 `{blocks: [{user, blocked_at}], count}`, newest first |
| `POST` | `/v1/reports` | `{target_type: user\|recipe\|recipe_book, target_id, reason: spam\|harassment\|inappropriate\|impersonation\|other, details?}` | 201 `{id, status}` |

`blocked_user` / `user`: `{id, username, name, picture}`. `details`: at
most 1000 characters; blank is dropped.

| Error | Code | When |
|---|---|---|
| 403 | `USER_BLOCKED` (230) | any send path between a blocked pair |
| 400 | `CANNOT_BLOCK_SELF` (231) | blocking yourself |
| 400 | `CANNOT_REPORT_SELF` (232) | reporting yourself (a user target only; content you own can be reported) |
| 404 | `BLOCK_NOT_FOUND` (233) | unblocking someone you have not blocked |
| 404 | `USER_NOT_FOUND` / `RECIPE_NOT_FOUND` / `RECIPE_BOOK_NOT_FOUND` | unknown block or report target |
| 422 | — | non-UUID id, unknown `target_type` or `reason`, extra fields, `details` too long |
| 429 | `RATE_LIMITED` | more than 20 blocks, or 20 reports, in a rolling 24h — the friend-request limit (`MAX_REQUESTS_PER_DAY`) |

Unblocking archives the row; the block rate limit counts archived rows, so
block/unblock cycles count against it.

## Data

`user_blocks` (`userblocks01`): `id`, timestamps, `archived_at`,
`blocker_id`, `blocked_id` — both `ON DELETE CASCADE`, so deleting either
account removes its blocks (and is not a blocking FK for account
deletion). Partial unique index: one active block per ordered pair. The
same migration adds `'report'` to `ck_user_feedbacks_category`; its
downgrade refuses while any report row exists.
