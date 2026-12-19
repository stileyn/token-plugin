# Local usage accounting

The dashboard reads explicitly selected local OpenCode databases, Codex homes and
Kimi Code homes, with one choice per client. Each source is independently opt-in. Debug
and Release use this path in ordinary operation. Without an enabled source,
the panel shows setup or unavailable states rather than sample activity.
Account reports and limits stay off.

## Local setup

1. Open Settings from the panel or the robot's shortcut menu.
2. For OpenCode, choose its SQLite database, including a nonstandard or
   Orca-managed local file. Select the database, not a WAL sidecar or report.
3. For Codex, choose a home containing `sessions` or `archived_sessions`,
   and enable **Read local Codex history**.
   Active and archived `.jsonl` and
   `.jsonl.zst` files are supported; selecting a home does not read authentication.
4. For Kimi Code, choose its home containing `sessions` and enable
   **Read local Kimi Code history**. No authentication or configuration file is read.
5. Keep each desired local-history toggle enabled. Today, 7 days, 30 days and All
   time use the same local response set; This Mac provides route and model rows.
6. Use **Refresh local history** in Settings or Refresh in the panel to reread it.
   Changing a period, scope or page does not start another read.

There is no automatic source discovery. The reader does not launch a client,
contact an account service, create a missing database or modify authentication
or client settings. Only synthetic temporary databases and rollout files are used by automated tests.

The app stores a native location bookmark and enabled state in its own local
preferences. The current build is not sandboxed and adds no sandbox entitlement.
File selection uses the native importer; bookmark creation balances scoped access.
Restoration requests no resolution UI or volume mounting, and accepts only regular
OpenCode files or Codex/Kimi directories on local volumes. A stale bookmark is renewed after successful resolution.
Missing, inaccessible, corrupt or unsupported stores show unavailable data;
a failed read does not become a successful zero.

Disable a source to stop its reads and remove its data from current totals while
retaining its selection. Choosing another database or home replaces that source.
An enabled peer remains selected and is refreshed independently. **Remove**
forgets the bookmark and clears the in-memory snapshot; it never
deletes client history. Cancelling the native file chooser keeps the existing
selection. On launch an enabled choice is read again; a disabled choice stays off.
Only normalized accounting metadata is kept in memory, with no usage index on disk.

## Reading and refresh

`LocalHistoryReader` owns bookmark operations, source reads and aggregation off
the UI thread. One main-actor coordinator owns selection, cancellation and the
published snapshot. Late results cannot restore a disabled or replaced source.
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

Both accounting backends compile in the app and hostless test targets. The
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

## Service mapping

Provider IDs identify routes independently of model names. `commandcode`,
`commandcode-plan` and `command-code` map to Command Code via OpenCode; none proves
GOAT membership or supplies limits. OpenCode Go, OpenCode, both Kimi regions and
Z.ai stay distinct. Unknown models and routes remain visible. The caller can
replace `LocalProviderMapping.customAliases` for otherwise unknown OpenCode IDs;
these aliases cannot override built-ins or identifiers from another client.


## Codex compatibility

The metadata reader follows [Codex rust-v0.177.4](https://github.com/openai/codex/tree/rust-v0.177.4/codex-rs/history)
and its [token usage contract](https://github.com/openai/codex/blob/rust-v0.177.4/codex-rs/protocol/src/protocol.rs).
It reads only the selected home's `sessions` and `archived_sessions` trees.
It reads both siblings, retaining archive-only responses and complete records
from stable plain files with a torn tail. True duplicates prefer usable plain
metadata. Torn records retain a named coverage gap. No automatic home discovery
or persistent index is implemented.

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
A failed source never reuses its previous result as current data. Settings shows
its last usable All time token value separately, labelled stale and excluded
from current totals, with the time since its successful read. Only that value,
its lower-bound flag, time and staleness are retained; source summaries reuse the
already computed deduplicated All time totals. Replacement, disable and
removal clear that older summary; it is never saved to disk. A verified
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
Each result shows its source labels and resolved location. Choose **Use** or
**Replace** to validate that candidate again, save the choice and read its history.
An inaccessible, changed or cancelled candidate keeps the previous choice and totals.
A successful replacement hides old totals until its new read completes.

There is one selected location per client. Use and Replace do not combine separate
homes or databases. Manual selection remains available for nonstandard locations.
Native file identity merges aliases of one store; linked Codex history directories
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
