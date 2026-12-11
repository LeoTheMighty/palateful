# AI consent (aicns1, Apple 5.1.2(i))

Apple 5.1.2(i): disclose where personal data goes to a third-party AI, and get
explicit permission first. Leo's decision (2026-12-11, epic
`app-store-ios-release`, locked decision 4): **one consent covers every AI
feature**. Declining turns off AI-backed imports, chat and smart search.

This page is the source of truth for **which code paths send user-derived
content to OpenAI or Anthropic, and what each one does without consent**. The
privacy policy (`pvpol1`) and the App Store privacy label (`aslist`) should be
written from it. If you add a call to a provider, add a row here; the API test
`test_every_provider_call_site_is_behind_the_backstop` fails until the new
call site has the backstop.

## The record

Three nullable columns on `users` (migration `aiconsent01`):

| Column | Meaning |
|---|---|
| `ai_consent_status` | `NULL` = not yet asked · `granted` · `declined` · `withdrawn` (CHECK constraint) |
| `ai_consent_version` | The disclosure version the user answered |
| `ai_consent_decided_at` | When the current status was set |

- **Consent** means `status = granted` **and** `version = AI_CONSENT_VERSION`
  (`libraries/utils/utils/models/user.py`). That is the one predicate,
  `has_ai_consent(user)`; nothing re-derives it.
- `NULL` is **not** consent. Existing users are not grandfathered.
- Bump `AI_CONSENT_VERSION` when the disclosure text changes materially (a
  new provider, a new kind of data). Grants of the old version stop counting
  and the app asks again. Declines are not re-asked.
- History: every change writes an `error_logs` row with `service='audit'`,
  `error_type='AiConsentChange'` and ids/versions only, never the email.

### API

- `GET /v1/users/me` → `ai_consent: {status, active, version, decided_at,
  current_version, needs_prompt}`. `status` is `not_asked` for NULL. `active`
  is what the server enforces. `needs_prompt` is true when the user never
  answered, or granted an older disclosure.
- `PUT /v1/users/me/ai-consent` `{granted: bool, disclosure_version: str}`.
  Yes → `granted`. No → `declined`, or `withdrawn` if they had granted.
  Granting any version other than the current one → **409**
  `AI_CONSENT_VERSION_MISMATCH` (321), `data.current_version`. Repeating the
  current answer writes nothing.
- Refusals use **`AI_CONSENT_REQUIRED` (320)**, HTTP 403, `retryable: false`,
  `data.needs_prompt`. Import items that fail for this reason carry
  `error_code = "AI_CONSENT_REQUIRED"`, and chat stream errors carry
  `code: "AI_CONSENT_REQUIRED"`.

## Enforcement: two layers

1. **Entry points** check `has_ai_consent(user)` and degrade in a way the
   user can see (table below).
2. **Backstop**: every function that calls a provider first calls
   `require_ai_egress()` (`libraries/utils/utils/services/ai_consent.py`). It
   passes only inside `ai_consent_scope(user)` for a consenting user, or inside
   an explicit `operator_ai_scope(...)`. Outside a scope it raises
   `AiConsentRequired` and logs an ERROR naming the call site. A future path
   that reaches an extractor without an entry-point check fails closed rather
   than shipping user content.

The scope is a `ContextVar`. It travels into `run_in_threadpool`, into
`asyncio.run` in the worker, and through the MCP server's `copy_context()`.
It does **not** travel into a bare `ThreadPoolExecutor`. That is why the eval
harness enters its operator scope per call.

Background work reads consent **when it runs** from the owning user (the
import job's `user_id`; the suggestion agent's target user), not when it was
queued.

## Inventory: every path that sends user-derived content to a provider

Enumerated from the code on 2026-12-11 by grepping for SDK construction and
calls (`OpenAI(`, `AsyncOpenAI(`, `Anthropic(`, `.chat.completions.create(`,
`.embeddings.create(`, `.audio.transcriptions.create(`, `.messages.*`,
`get_llm_provider(`), then tracing each one back to its callers. "Spec named"
records whether the `aicns1` spec listed it.

| # | Path | What is sent | Entry point (gate) | Without consent | Spec named |
|---|---|---|---|---|---|
| 1 | Chat agent loop: `run_chat_agent` → `provider.chat` / `stream_chat` (OpenAI by default, Anthropic if configured) | Messages, thread history, recipe context, tool results (the user's recipes) | `POST /chat/threads`, `POST /chat/threads/{id}/messages` (403 before the stream), plus the loop's own scope | 403 `AI_CONSENT_REQUIRED`; nothing stored or sent. Listing, reading and deleting threads still work | yes |
| 2 | `SuggestRecipeTool` → `provider.chat` | Ingredients, cuisine, dietary restrictions | Inside the tool, from the user's consent. Reached from chat **and from the MCP `suggest_recipe` tool** | Tool returns an error result | **no** (MCP path) |
| 3 | Suggestion agent: `generate_suggestions` → `provider.chat` | Pantry contents, expiring items, preferences | `_execute_graph`, per user. Covers `auto_agent_task`, `daily_suggestions_task` (all users) and `expiring_ingredients_suggestions_task`. Registered in the worker; no beat entry or in-repo producer today | User skipped (`current_step = skipped_no_ai_consent`) | **no** |
| 4 | `StartImport`, inline audio (`file_base64`) → Whisper `transcribe_audio`, **in the API request** | The user's audio recording | `StartImport` refuses AI-only sources up front | 403 before a job exists | **no** (API-side) |
| 5 | `StartImport`, inline PDF → `detect_recipe_boundaries`, **in the API request** | Up to 16 kB of the PDF's text | Scope around the call; the step is optional | PDF imports as one item | **no** |
| 6 | `ParseSourceTask` (worker), S3 audio / video_file → Whisper | Audio / video soundtrack | Job owner's consent at run time | Item fails `AI_CONSENT_REQUIRED` before the bytes are read | partly (`audio_extractor`) |
| 7 | `ParseSourceTask`, S3 PDF → `detect_recipe_boundaries` | PDF text | Owner's scope; optional step | One item | **no** |
| 8 | `ExtractRecipeTask`, photo item (client OCR text) → `extract_recipe_from_text` | OCR text of the user's photo | Owner's consent at run time | Item fails `AI_CONSENT_REQUIRED` | yes (`text_extractor`) |
| 9 | `ExtractRecipeTask`, shared image → `extract_recipe_from_image` (vision) | The photo itself | same | Fails before the S3 read | yes |
| 10 | `ExtractRecipeTask`, social-video URL → `extract_recipe_from_video` → text LLM, then Whisper fallback | Video title / description / captions, or audio | same | Fails before yt-dlp runs | partly |
| 11 | `ExtractRecipeTask`, web URL → `AIExtractor` fallback when the page has no JSON-LD | Up to 32 kB of the page HTML | Registry checks the scope | Item fails `AI_CONSENT_REQUIRED` ("no structured recipe data") | yes (`ai_extractor`) |
| 12 | `ExtractRecipeTask`, web URL **with** JSON-LD → ingredient parse pass (`parse_ingredient_strings`) | The recipe's ingredient lines and URL | Registry checks the scope | **Imports anyway**; ingredients stay as text lines | **no**. The "free" JSON-LD path was not AI-free |
| 13 | `CreateRecipe` → `assign_vibes_for_recipe` (gpt-4o-mini chat) | Name, description | Scope in the endpoint | Saved without vibes | **no** (vibes) |
| 14 | `CreateRecipe` / `UpdateRecipe` → `generate_recipe_embedding` | Name, description, tags, vibe | Scope in the endpoint | Saved without a new embedding; an existing one is kept (local data, nothing new leaves) | yes |
| 15 | `UnifiedSearch` → `_generate_query_embedding` | The search query | Scope in the endpoint | Lexical tiers only (ILIKE + pg_trgm); the semantic tier is skipped | yes |
| 16 | MCP server (`/mcp`): `import_recipe`, `unified_search`, `create_recipe`, `update_recipe`, `suggest_recipe` | as rows 4–15 | They call the same endpoints and tool, so the same gates apply | as above | **no** |
| 17 | `scripts/backfill_vibes.py` (operator script) → gpt-4o-mini for every recipe missing vibes | Name, description of **every user's** recipes | SQL filter: only books whose owner has a current grant | Not sent | **no** |

### Reviewed and not gated, with the reason

- **HunyuanOCR** (`services/parser`): Tencent's model weights running in our
  own AWS Batch. No third party receives the image.
- **Agent `SearchRecipesTool` / `AddNoteToRecipeTool`**, and
  `AnthropicProvider.generate_embedding`: local `sentence-transformers`. Nothing
  leaves the box.
- **`OllamaProvider`**: a self-hosted model (`ollama_base_url`), not the default.
- **`services/ingredient-scraper`**: an operator CLI that enriches a public
  ingredient catalogue (USDA, Open Food Facts, TheMealDB). No user data.
- **`services/eval`**: an operator CLI on fixtures. It runs the production
  extractors under `operator_ai_scope("eval harness")`, and its chat harness
  uses a synthetic consenting user.

## The app (aicns2)

One screen, `app/lib/features/ai_consent/ai_consent_screen.dart`, shown in
three places and nowhere else:

- **Onboarding**: `/onboarding/ai-consent`, between the notifications step
  and the start-method step. Either answer is recorded with
  `PUT /v1/users/me/ai-consent` before the flow moves on.
- **Launch, once**: `resolveAuthRedirect` (`app/lib/core/router/app_router.dart`)
  sends an onboarded user to `/ai-consent` while `ai_consent.needs_prompt`
  from `GET /v1/users/me` is true. The server's flag is the whole "have we
  asked?" state: it flips false on any answer, so the screen cannot come back
  after Allow or Not now, and the device keeps no flag of its own (a lost
  write is asked again — by design). Where the user was going rides along in
  `?return=`.
- **Settings**: Profile → Settings → "AI features"
  (`ai_consent_settings_tile.dart`). Off is immediate (withdraw). On opens
  the same screen, so a grant is always of the disclosure the user has just
  read.

The disclosure version the screen shows is `kAiConsentDisclosureVersion`
(`app/lib/core/ai_consent/ai_consent.dart`); a widget test pins it to
`AI_CONSENT_VERSION` above. Bump both together.

**Declined state at each entry point** (`ai_consent_gate.dart`): a short
explanation naming the feature and a path to Settings, from the state the
app already has (before the call) or from the typed 403 (after it). Never a
generic failure.

| App surface | Rows above | Without consent |
|---|---|---|
| AI assistant (Profile tile, chat screen) | 1, 2 | Open: explanation dialog. Send: explanation in the thread with Open Settings; SSE `error` with `code: AI_CONSENT_REQUIRED` renders the same |
| Photo import (`photo_capture_screen`) | 8 | Banner up front; Start refused with the dialog (OCR is ours, the extraction is AI) |
| Voice memo (`audio_import_screen`), video file (`video_file_import_screen`) | 4, 6, 10 | Banner up front; Import refused with the dialog; the server's 403 renders the same card |
| Share-extension landing (`receive_import_screen`) | 4, 6, 9, 10 | Audio/video: refused before upload. Social URL: typed 403 → card with Open Settings, no Retry |
| Link import (`url_import_screen`, `share_import_screen`, bulk) | 10, 11 | Social-video link: refused up front. Page without JSON-LD: the item fails `AI_CONSENT_REQUIRED` → "this page needs AI" + Settings + paste-text route. JSON-LD pages import (ingredients as text) |
| Imports tab Retry | 6, 8–11 | Typed 403 → snackbar with a Settings action |
| Search | 15 | Results still come back; one-line "smart search is off" notice above them |
| Recipe save (vibes, embedding) | 13, 14 | Server degrades silently; nothing to show the user |

## Decisions

**What declining does.** Without consent these are off: chat (including AI
recipe suggestions), photo / shared-image / audio / video / social-video
imports, AI reading of web pages without structured data, ingredient parsing
of JSON-LD imports, recipe vibes, new search embeddings and semantic search.
Still working: web-URL imports from structured recipe data (JSON-LD,
ingredients as text lines), text-paste / spreadsheet / PDF imports, manual
recipes, lexical search, and everything that is not AI.

**Non-AI extractors.** Only `JsonLdExtractor` (schema.org `Recipe` in the
page) and the raw-data mapping for structured spreadsheet rows. A
pre-existing defect, out of scope here: text items (pasted text, audio and
video transcripts, PDF chunks, spreadsheet rows) reach
`_extract_from_raw_data`, which reads only `name` / `ingredients` keys.
Running a pasted-text item through `ExtractRecipeTask` locally, for a
consenting owner, produced `"Untitled Recipe"` with no ingredients and no
instructions: the text is dropped. Prod impact is NOT VERIFIED; to settle it,
count `import_items` with `source_type='text'` and
`parsed_recipe->>'name' = 'Untitled Recipe'`. If the fix routes these items
through `extract_recipe_from_text`, the backstop already covers it: without
consent the call refuses.

**Existing users, and the window before they answer.** Every existing user
starts as not asked, and not asked means AI is off. The backend does not wait
for the app: from the moment this deploys, AI features are off for every user
until they answer the prompt, which `aicns2` ships. Merge `aicns2` right after
this, or together with it. Old app builds show the typed 403 (chat) or a
failed import with `AI_CONSENT_REQUIRED`, never a crash.

**AI work queued before an answer is skipped, not held.** Consent is read when
the work runs. An import item that reaches an AI step without consent fails
with `AI_CONSENT_REQUIRED`, and the user can **Retry** it from the Imports tab
after granting. Retrying before granting returns the typed 403 to the job
owner instead of re-queuing work that would fail the same way. A suggestion run skips the user. Holding work would need a
parked state and a re-dispatch on grant, for a case that Retry already
covers.

**Withdrawal** applies to the next unit of work: the next request, and the
next import item or suggestion run, including ones already queued. A chat
response already streaming from the provider finishes. **Past chat threads
are kept**: what was sent before the withdrawal cannot be recalled by
deleting our copy, the threads are the user's own content, and the user can
delete them (thread delete) or their account (`feat/account-deletion`).
Existing recipe embeddings and vibes are also kept. They are local, and
nothing new is sent.

**Shared recipe books.** Consent belongs to the person whose action sends the
data. A consenting member's chat or edit can send content another member
wrote, for example a shared recipe returned by a chat tool. Gating that on
every member's consent is not feasible for chat. The privacy policy should
say it (`pvpol1`).
