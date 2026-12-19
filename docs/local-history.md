# Local usage accounting

The OpenCode backend accepts an explicit local database URL. The current Debug
preview still uses synthetic data; it does not invoke this reader. Source
selection in Settings and automatic discovery are not implemented yet.

The eight backend source files currently compile in the hostless test target,
not the app target. App membership will be restored with the real reader caller.
The two fixture files remain test-only. All files remain in the normal formatting,
lint and strict analyzer scope; the Release app still builds independently.

## Source selection

A caller supplies the chosen database file to `OpenCodeUsageReader.read(from:limits:)`.
This supports a nonstandard database without changing the client's files,
authentication or settings. The reader does not discover homes, launch a client,
contact an account service or create a missing database. Only synthetic temporary
databases are exercised by the tests.

The caller must supply one `OpenCodeReadLimits` value: overall timeout, row and
byte budgets, SQLite progress interval and maximum fork depth. File reads run on
the reader actor. SQLite busy waits use the remaining deadline; its progress
handler interrupts active statements. Metadata decoding and ancestry resolution
also check the same deadline. A file-system operation itself cannot be forcibly
interrupted by SQLite's progress handler.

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
