# Local usage accounting

The dashboard reads explicitly selected local OpenCode databases, Codex homes and
Kimi Code homes. Multiple stores per client can be enabled together; every store
requires explicit consent. Debug and Release use this path in ordinary operation. Without an enabled source,
the panel shows setup or unavailable states rather than sample activity.
Account report collection remains unavailable in this build. Account-limit connections are not configured by local history.

## Local setup

1. Open Settings from the panel or the robot's shortcut menu.
2. For OpenCode, use **Add database…** for each SQLite database, including a nonstandard or
   Orca-managed local file. Select the database, not a WAL sidecar or report.
3. For Codex, use **Add home…** for a home containing `sessions` or `archived_sessions`.
   Active and archived `.jsonl` and
   `.jsonl.zst` files are supported; selecting a home does not read authentication.
4. For Kimi Code, use **Add home…** for a home containing `sessions`.
   No authentication or configuration file is read.
5. Adding a new store enables it. Use its **Read this store** toggle to change
   consent independently. Today, 7 days, 30 days and All
   time use the same local response set; This Mac provides route and model rows.
6. Use **Refresh local history** in Settings or Refresh in the panel to reread it.
   Changing a period, scope or page does not start another read.
7. For custom OpenCode provider IDs, use **OpenCode provider aliases** to map one
   identifier to an existing provider. Aliases affect local attribution and totals only;
   they never create account access or infer a plan.

Source discovery is explicit only through **Find local sources**. The reader does not launch a client,
contact an account service, create a missing database or modify authentication
or client settings. Only synthetic temporary databases and rollout files are used by automated tests.

The app stores an ordered list of native location bookmarks, opaque store IDs and
enabled states per client in its own local preferences. The current build is not sandboxed and adds no sandbox entitlement.
File selection uses the native importer; bookmark creation balances scoped access.
Restoration requests no resolution UI or volume mounting, and accepts only regular
OpenCode files or Codex/Kimi directories on local volumes. A stale bookmark is renewed after successful resolution.
Missing, inaccessible, corrupt or unsupported stores show unavailable data;
a failed read does not become a successful zero.

Disable a store to stop its reads and remove its contribution from current totals
while retaining its selection. **Add** preserves existing stores. **Remove** forgets
only that store; it never deletes client history. Enabled peers remain selected and
are refreshed together. Cancelling the native file chooser keeps all saved choices.
On launch enabled stores are read again; disabled stores stay off. Only normalized
accounting metadata feeds current totals. Explicit version-1 Codex selections also
use the disposable metadata index described below; it contains no conversation text.

Older single-source settings restore in memory without a migration write. An
explicit successful Add, toggle or Remove writes the versioned list under the same
preference key. Unchanged refreshes do not rewrite it; renewing an older bookmark
alone retains the old encoding. Unsupported, corrupt or mixed consent layouts are
preserved and block reads and edits for that client, including Add from discovery.
A present preference value of another native type is also preserved and blocked.
Other clients remain usable. When Settings shows that saved source settings could not
be decoded, the client's **Reset saved settings…** action asks for confirmation and then
removes only Agent Usage's preference key for that client. It clears the blocked state,
leaves every client file and setting untouched, and preserves unrelated preferences and
other clients. After a list has been written, an older app sees no selection for that
client; reselecting a source in that older version replaces the entire newer list.

Settings stores custom OpenCode aliases in one versioned `localProviderAliases`
preference record. An identifier must be nonempty, printable without whitespace, at most
128 UTF-8 bytes and not a built-in OpenCode ID; the target must be an existing canonical
provider (Command Code, OpenCode Go, OpenCode, Z.ai or either Kimi Code region). Applying,
editing or removing an alias persists the choice and recalculates the current periods
from retained normalized records without rereading client stores. Aliases are ignored for
other clients, never override built-ins, combine only matching provider totals and never
change account connections, consent, plans or limits. Invalid input is rejected without
changing the saved record. A corrupt or unsupported record is left unchanged and blocks
alias edits until an explicit reset; the same reset removes only Agent Usage's alias
preference.

## Reading and refresh

`LocalHistoryReader` owns bookmark operations, source reads and aggregation off
the UI thread. One main-actor coordinator owns selection, cancellation and the
published snapshot. Late results cannot restore disabled or removed stores.
A pending manual refresh leaves the existing totals and navigation available.
Calendar changes rebuild the four periods from cached records without another
file read. The app uses the calendar and clock at completion.

The app's authoritative portable read defaults are `LocalHistoryReader.standardLimits`:
a five-second SQLite deadline, 250,000 projected rows across all queries, 32 MiB
of projected bytes, a progress callback every 1,000 virtual-machine instructions,
and at most 64 fork levels. Callers and isolated tests can inject `OpenCodeReadLimits`.
SQLite busy waits use the remaining deadline, and the progress handler interrupts
active statements. Metadata decoding and fork resolution check the same deadline.
An operating-system filesystem operation itself cannot be forcibly interrupted by
SQLite's progress handler. Exceeding a budget produces a failed read, not partial
invented totals. No automatic retry is used.

All three accounting backends compile in the app and hostless test targets. The
synthetic SQLite and local-record fixtures remain test-only. All maintained Swift
files remain in normal formatting, lint and strict analyzer scope.

## Counting

A request is one distinct model response with positive recorded token usage.
Assistant tool steps, subagent replies and recorded compaction calls qualify;
tool results and empty failures do not. Sessions count distinct client/session
identities with qualifying activity in the period, once on each active day.
Human submissions are a different metric and are not inferred from requests.

Counters use checked 64-bit arithmetic. Inclusive input/output semantics remove
cache overlap and already included reasoning. OpenCode's separate input, output,
reasoning, cache-read and cache-write counters each contribute once. Invalid,
fractional or overflowing counters create a coverage gap, not an estimate.

Calendar periods use the caller's calendar, time zone and current instant. Today,
7 days and 30 days preserve their midnight boundaries even when empty. Future
records are excluded; All time starts at the earliest qualifying retained date.
Provider totals, model rows and the overview projection come from the same
response set. They are alternative projections and must not be added together.
A complete empty result is zero. Missing dates, disputed identities and named
source gaps remain incomplete; a failed read must never be treated as an empty
successful import.

## Agents activity summary

The overview uses the current local snapshot for seven-day tokens, today's
tokens, the All time leading model, the busiest local date's weekday, human
prompts today and sessions today, in that order. The selected detail period does
not affect it. Zero or incomplete metrics are skipped. One eligible metric stays
still. With no eligible metrics, a static history status is shown. Rotation never
reads a source and Reduce Motion switches without fades.

Models remain client/provider/ID qualified, including verified provider aliases.
Unknown models or repeated names across routes suppress only that ranking. Ties
use the raw model ID or earliest local date. Weekdays use the Mac's locale and
calendar. Calendar changes hide old values even while a read or Add is pending.

Human prompts are unavailable in supported local histories. OpenCode 2.5.1 admits
programmatic input as user messages. Codex 0.177.4 client/turn IDs do not prove a
unique human submission. Kimi 2.10.1 optional origin and prompt IDs can also come
from generic callers. Replies, repeated text and automatic events cannot establish
human counts. No prompt text is extracted, hashed or retained. The isolated
synthetic preview demonstrates all six phrases.

The secondary summary exposes every eligible value in a stable focusable element,
separate from Agents and Refresh. Rotation does not change its accessibility value
or request focus. Physical keyboard and VoiceOver checks remain pending.

## OpenCode compatibility

The metadata projection follows the [OpenCode 2.5.1 schema](https://github.com/anomalyco/opencode/blob/v2.5.1/packages/core/src/session/sql.ts).
It detects legacy `message` and v2 `session_message` columns, prefers v2 for an
overlapping message ID and never adds session rollups. A migrated tokenless
compaction can retain its proven legacy summary response; v2-only missing usage
stays unknown. The reader extracts only accounting metadata, not transcript text,
tool arguments or arbitrary message metadata.

Fork copies use the recorded parent, before/through boundary, original sequence
and matching accounting metadata. The cutoff is the last actual parent sequence
selected by the boundary across all message types. A sparse gap alone does not
make a new reply a replay. Nested resolution is cycle/depth bounded; disputed
inherited rows are excluded while proven new rows remain usable. Legacy
`parent_id` alone does not prove a replay or disqualify a subagent session.

Connections use SQLite `READONLY` and one bounded read transaction, without an
immutable override, migration, checkpoint or write transaction. Live committed
WAL rows remain visible. SQLite can maintain its own WAL shared-memory bookkeeping.
Errors expose typed categories rather than raw SQL, database paths or contents.
Selected databases share one row/byte/deadline budget. Normalized parent rows and
fork definitions are reconciled across databases before fork resolution. Identical
copies coalesce; conflicting metadata remains partial. A failed store contributes
no observations, while verified independent peers remain usable. A deadline that
prevents resolution makes the import unavailable; it is never extended.

## Service mapping

Provider IDs identify routes independently of model names. `commandcode`,
`commandcode-plan` and `command-code` map to Command Code via OpenCode; none proves
GOAT membership or supplies limits. OpenCode Go, OpenCode, both Kimi regions and
Z.ai stay distinct. Unknown models and routes remain visible. Settings can edit
`LocalProviderMapping.customAliases` for otherwise unknown OpenCode IDs; these
aliases cannot override built-ins or identifiers from another client, and alias
targets never establish a subscription or grant access.


## Codex compatibility

The metadata reader follows [Codex rust-v0.177.4](https://github.com/openai/codex/tree/rust-v0.177.4/codex-rs/history)
and its [token usage contract](https://github.com/openai/codex/blob/rust-v0.177.4/codex-rs/protocol/src/protocol.rs).
It reads only enabled homes' `sessions` and `archived_sessions` trees, then
reconciles provenance once across those homes under one client budget.
It reads both siblings, retaining archive-only responses and complete records
from stable plain files with a torn tail. True duplicates prefer usable plain
metadata. Torn records retain a named coverage gap. Local discovery requires an
explicit Settings action, and enabled version-1 Codex selections use the disposable
index described below.

Exact usage uses the original thread and response identity. Copied records do
not create new requests; different responses with equal counters remain distinct.
Per-response model metadata takes priority over turn context. Legacy `token_count`
records require consistent cumulative progression matching the last reported
usage. Repeated totals, total-only context estimates and resets are not charges.
Matching original-thread progression suppresses proven modern/legacy twins;
uncertain overlap and inherited legacy rows are excluded with partial coverage.
Guardian forwarding requires matching parent provenance, root turn, response ID,
model and counters. Unresolved forwarding remains a named gap.

Codex input includes cached input and cache writes; output includes reasoning.
Each component contributes once. Invalid counters, missing response identities
or dates, conflicting copies and damaged archives create named coverage gaps.
A failed source never reuses its previous result as current data. Settings shows its
last usable All time token contribution separately, labelled stale and excluded
from current totals, with the time since its successful read. Only that value,
its lower-bound flag, time and staleness are retained. Contributions overlap when
stores contain copies and must not be added together. Changing that store's
location, disabling or removing it clears its older summary; summaries are never
saved to disk. A verified
positive peer can remain visible as a lower bound with unknown request coverage.

`CodexReadLimits.standard` defines one five-second import budget: 10,000 enumerated
entries, 32 MiB input, 128 MiB expanded bytes, 250,000 records, at most 1 MiB per
record, 64 KiB buffers and an 8 MiB Zstandard window. Callers can inject limits.
The deadline and cancellation cover reads, decoding and response resolution.
Regular files are opened read-only without following a final symlink; symbolic
links and remote mounts found during enumeration are excluded before descent.
Changed or replaced files receive no current credit; stable peers remain usable.
Record/window ceilings reject only the affected file with a named limit gap.
Global byte/record/enumeration budgets and deadlines stop that source import;
the limit remains explicit in Settings and dashboard even without a usable peer.
Thrown file-read or decompression failures discard that file's observations,
including any output emitted before an incomplete Zstandard frame was rejected.
Operating-system filesystem calls cannot be forcibly interrupted mid-call.

The official [Zstandard 1.6.0](https://github.com/meta/zstd/tree/v1.6.0) streaming
API checks decoder errors, frame completion, concatenated frames and truncation.
Only bounded buffers and normalized metadata remain in memory. No transcript is
expanded to disk, no child decompressor runs and no client store is modified.
The bundled third-party notices include the upstream BSD license.

## Kimi Code format

The Kimi reader targets the released
[CLI 2.10.1](https://github.com/MoonshotAI/kimi-code/tree/a0315bcad0ffa29985da02296cf2f2f53a1a45b4)
wire format. It reads `sessions/<workspace>/<session>/agents/<agent>/wire.jsonl`
inside an explicitly selected Kimi home. Choose it in Settings, then use the same
four periods, provider/model details and manual Refresh as other local sources.
Kimi is independently off until selected. Disable retains the choice; Remove
forgets it without modifying Kimi files. No source is enabled automatically.

Only durable `usage.record` operations contribute. They include completed
session-scoped compaction calls. Counts are `inputOther + output + inputCacheRead
+ inputCacheCreation`; omitted cache reads follow the upstream zero default.
Estimated or partial counters and aggregate/status/context snapshots do not add
requests. Unknown versions, missing usage and malformed counters produce coverage
gaps rather than invented usage. Wire protocols 1.0–1.5 preserve these usage fields.

The recorded model is a local alias, and the event supplies no provider or request
ID. Preserve separate equal-valued operations and identify their durable occurrence
within the original session and agent. Session fork provenance and its final
`forked` marker distinguish inherited usage from new replies. Agent context forks
alone do not duplicate usage. No provider region or subscription is inferred from
the alias. Configuration, credentials, message contents and derived search indexes
are not accounting inputs.

Every existing wire must start with supported metadata and a numeric `created_at`.
A zero-byte wire is incomplete; a valid metadata-only wire or empty `sessions`
directory is known empty. Stable plain torn tails keep earlier verified records
with a gap. Per-file limits preserve stable peers; global byte, record, file and
deadline bounds stop the source with a named limit. Reads reject changed files,
symlinks and remote volumes. Missing/conflicting fork evidence excludes disputed
inherited records while retaining proven new suffixes. Older pre-agent layouts and
unknown state/wire versions remain partial or unavailable. No history is estimated.

## Finding local sources

In Settings, **Find local sources** checks bounded local filesystem metadata for
standard and supported Orca locations. It does not read usage, enable a source or
change the current selection. **Cancel** stops the search and keeps saved choices.
Each result shows its source labels and resolved location. Choose **Add** to
validate that candidate again and append it to the client's saved stores. An
inaccessible, changed or cancelled candidate keeps previous choices and totals.
A successful addition hides old totals until the combined read completes.

Direct and Orca stores can be used simultaneously. Manual Add remains available
for nonstandard locations. Native file identity merges aliases of one store;
adding an already saved alias keeps its ID and disabled consent. Persisted aliases
are read once, and conflicting enabled/disabled alias consent excludes that store
until resolved explicitly. Copied records reconcile by provenance and response
identity, never by equal counters alone. Linked Codex history directories
are recognized only within known locations or an already selected manual location.
Unrecognized links, redirected profile collections, remote volumes and denied
locations produce a visible search gap without discarding valid peers. Search
limits and cancellation are separate from empty results. No account registry,
credential, transcript, search index or remote target is inspected by discovery.

The supported Orca layout is based on official
[1.4.308 source](https://github.com/stablyai/orca/tree/793dd75aa78902f328be633ec0dff17550b74cb3).
Under the native Application Support directory it uses
`orca/codex-runtime-home/home`, `orca/codex-accounts/<profile>/home` and
`orca/managed-data-accounts/opencode/<profile>/data/opencode/opencode.db`.
Standard candidates are `.codex`, `.kimi-code` and
`.local/share/opencode/opencode.db` relative to the user's home. Account
registries, credentials, search indexes and remote stores are not source candidates.

## Freshness and disposable Codex index

Opening the panel refreshes history when its last read is older than one minute.
While the panel is visible, the next check follows the remaining one-minute
freshness since the last read; closing stops that task. Manual Refresh forces a
read when idle. Requests join an active read.
Workspace wake forces one fresh generation, coalesces with an ongoing wake read
and waits for pending source consent rather than cancelling it. Calendar/day
changes regroup the retained accounting records without rereading history.

Explicit version-1 Codex selections use a disposable SQLite index in the native
user Caches directory under `AgentUsage/LocalHistory-v1.sqlite`. Legacy selections
remain uncached until an explicit settings change; their preferences are not
rewritten to enable indexing. Disable, Remove and replacement purge obsolete
scopes, including when the last source is disabled. A cancelled or superseded read
cannot publish or commit an old index plan after the purge barrier.

The index retains normalized counters, response/provenance IDs, model/provider IDs,
timestamps, coverage flags and parser checkpoints. It stores no transcripts,
raw records, source paths or filenames. Names use hashed relative keys. Native file
identity and streaming SHA-256 verify complete compressed files or newline-complete
plain prefixes before reuse. Unchanged archives do not expand again; plain append
reparses any unterminated tail, including a complete record without a newline.
Changed archives restart bounded decompression. Truncation, replacement, deletion
and parser incompatibility rebuild affected state; only complete directory scans
prune missing files. Failed listing does not supply cached history as current data.
A checksum binds each stored normalized payload before reuse. Unchanged rows are
kept without rewriting; only changed checkpoints and confirmed deletions modify
the index. Startup reconciles obsolete consent even with every store disabled.
Cache errors fall back to bounded live import. Removing the disposable index
rebuilds it on a later refresh without changing source files or consent.
