# Local usage accounting

The dashboard reads one explicitly selected local OpenCode database. Both Debug
and Release use this path in ordinary operation. Without an enabled source,
the panel shows setup or unavailable states rather than sample activity.
Account reports and limits stay off.

## Local setup

1. Open Settings from the panel or the robot's shortcut menu.
2. Choose the OpenCode SQLite database, including a nonstandard or Orca-managed
   local file. Select the database itself, not a WAL sidecar or exported report.
3. Keep **Read local OpenCode history** enabled. Today, 7 days, 30 days and All
   time use the same local response set; This Mac provides route and model rows.
4. Use **Refresh local history** in Settings or Refresh in the panel to reread it.
   Changing a period, scope or page does not start another read.

There is no automatic source discovery. The reader does not launch a client,
contact an account service, create a missing database or modify authentication
or client settings. Only synthetic temporary databases are used by automated tests.

The app stores a native location bookmark and enabled state in its own local
preferences. The current build is not sandboxed and adds no sandbox entitlement.
File selection uses the native importer; bookmark creation balances scoped access.
Restoration requests no resolution UI or volume mounting, and accepts only regular
files on local volumes. A stale bookmark is renewed after successful resolution.
Missing, inaccessible, corrupt or unsupported stores show unavailable data;
a failed read does not become a successful zero.

Disable the source to stop reads and clear the displayed history while retaining
its selection. **Replace database** cancels the previous operation and clears its
data. **Remove** forgets the bookmark and clears the in-memory snapshot; it never
deletes the client database. Cancelling the native file chooser keeps the existing
selection. On launch an enabled choice is read again; a disabled choice stays off.
Only normalized accounting metadata is kept in memory, with no usage index on disk.

## Reading and refresh

`LocalHistoryReader` owns bookmark operations, SQLite access and aggregation off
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

All eight accounting sources compile in the app and hostless test targets. The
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
