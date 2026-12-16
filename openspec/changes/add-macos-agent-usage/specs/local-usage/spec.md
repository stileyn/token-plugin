# Spec Delta

## Purpose

Count model responses and tokens from the history retained on this Mac, with traceable coverage when local records are incomplete.

## ADDED Requirements

### Requirement: Local scope and privacy
The app SHALL consume only supported local stores of the current Mac user, using known defaults or explicitly selected local locations. It MUST NOT fetch history from other devices or account APIs, alter agent data, or retain, log or transmit conversation content, tool arguments, credentials or raw transcripts.

#### Scenario: An account shared with Omarchy
- **WHEN** this Mac has two recorded replies and the same subscription has ten additional replies on another computer
- **THEN** the local table counts two replies, even if an account reports the combined usage
- **AND** no synchronization, remote login or connection to the other computer occurs

#### Scenario: Disable a history source
- **WHEN** a user disables a store containing private messages
- **THEN** further reads stop, its contributions and derived cache are removed and late results cannot restore them
- **AND** the original records and client settings stay unchanged

### Requirement: Recorded responses and sessions
The app SHALL count one request per distinct model response with positive recorded token usage, including tool steps, subagent replies and compaction. Today's sessions SHALL count distinct client and session identities with qualifying activity today. A session crossing midnight SHALL count once on each active day.

#### Scenario: One prompt produces multiple replies
- **WHEN** one session has a user prompt, two model replies including a tool step, a tool result, a compaction reply and an empty failure today
- **THEN** the three replies with usage count as three requests and one session
- **AND** another qualifying response in a distinct subagent session brings the counts to four requests and two sessions

### Requirement: Human prompts today
The local summary SHALL count distinct submissions made by a person today, using verified event metadata from enabled clients. It MUST NOT infer prompts from the number of model replies, tool results, assistant events, agent instructions or automatic compactions. Prompt counting SHALL preserve local privacy and the same replay and fork boundaries as response counting.

#### Scenario: Prompt and request counts diverge
- **WHEN** one human submission produces three recorded replies and its history is copied into an Orca-managed session
- **THEN** the summary counts one prompt and the table counts three requests, with each original counted once
- **AND** a second distinct submission with the same text counts again, even before its first reply
- **AND** prompt text is never persisted, logged or sent by the app

#### Scenario: Missing prompt metadata
- **WHEN** a contributing client cannot reliably distinguish human submissions from generated activity today
- **THEN** the combined prompt count is unavailable and its phrase is omitted
- **AND** independently verifiable response, token and session totals remain available

### Requirement: Count disjoint token components
Each response SHALL contribute uncached input, cache reads, cache writes and generated output exactly once. Reasoning SHALL be added only when excluded from output. Totals MUST use validated whole counters, reject impossible values and handle sums above 32-bit range without wrapping.

#### Scenario: Inclusive input and output in Codex
- **WHEN** a response has 100 input tokens including 60 cached reads and 10 cache writes, and 20 output tokens including 5 reasoning tokens
- **THEN** the result is 120 tokens and one request, regardless of repeated cumulative summaries

#### Scenario: Separate counters in OpenCode
- **WHEN** a reply reports 30 input, 15 visible output, 5 reasoning, 60 cache reads and 10 cache writes
- **THEN** the result is 120 tokens and one request

#### Scenario: Command Code through OpenCode
- **WHEN** OpenCode records 30 input, 15 visible output, 5 reasoning, 60 cache reads and 10 cache writes for provider `commandcode` without any Command Code CLI installed
- **THEN** the result is 120 tokens and one request for Command Code via OpenCode
- **AND** a missing usage record cannot trigger a text-length estimate

#### Scenario: Reject invalid contributions
- **WHEN** a record contains a negative, fractional or overflowing counter, or overlapping counters that cannot be reconciled
- **THEN** it cannot corrupt valid totals and affected coverage is marked incomplete

### Requirement: Client history and replay
The app SHALL cover Codex, OpenCode including Command Code routes, Kimi Code and Claude Code local histories. Each supported format SHALL preserve event time, model, session and source identity. Replayed responses, migrations, archives and inherited branch history MUST NOT duplicate usage.

#### Scenario: Active and archived Codex data
- **WHEN** plain and Zstandard-compressed logs include the same completed response, a repeated legacy token count and a second response unique to the archive
- **THEN** exactly two requests contribute across the active and archived stores when the legacy count represents the first response
- **AND** a legacy-only thread counts each positive new increment once

#### Scenario: OpenCode migration and forks
- **WHEN** the same message appears in both local message stores and is copied into a fork with one new assistant reply
- **THEN** the original and the new reply each count once, including committed activity in the live database

#### Scenario: Kimi and Claude Code
- **WHEN** each client records one complete response and a copy of it in a branch or repeated streaming event
- **THEN** one response per client contributes, with the original session identity
- **AND** an unrecognized format produces a source-specific compatibility warning

### Requirement: Local Orca sessions
The app SHALL include supported client records from local Orca terminals and Chat UI in the same totals as direct launches. It SHALL discover standard and Orca-managed local stores, allow additional local roots and exclude remote histories, search indexes and Orca's own usage summaries.

#### Scenario: Continue in another interface
- **WHEN** Orca opens a copy of a conversation with two billed replies in another interface and the user generates one more reply
- **THEN** only the new reply increases the total, even if a managed home links back to a previously scanned directory
- **AND** a copy containing no new replies adds no session

#### Scenario: Separate local and remote profiles
- **WHEN** an Orca-managed OpenCode account has its own local database and a remote server also appears in Orca history
- **THEN** the app includes the local database once and excludes the remote server's activity
- **AND** a denied local profile is named as incomplete without blocking other profiles

### Requirement: Client and provider attribution
The app SHALL preserve the recording client separately from the service that handled a request. Rows SHALL group by agent and model, using a verified service mapping when available and the recording client otherwise. Missing model metadata SHALL use an explicit unknown label.

#### Scenario: GLM through OpenCode
- **WHEN** an OpenCode record identifies Z.ai as provider and GLM as model
- **THEN** it contributes once under Z.ai with OpenCode available as its client
- **AND** a GLM model served by OpenCode Go stays under OpenCode
- **AND** neither record establishes that the user has a particular paid subscription

#### Scenario: One OpenCode session switches providers
- **WHEN** one local Orca session runs the same model once through OpenCode Go and once through Command Code
- **THEN** it yields two separate provider rows, one request in each, and a single session today
- **AND** an unknown custom provider stays unassigned to either plan until the user maps its identifier

### Requirement: Calendar periods and exact totals
The app SHALL compute Today, 7 days and 30 days from local midnight at the start of today, six days ago or twenty-nine days ago respectively, through the current instant. All time SHALL cover retained local history. Date changes, waking and time zone changes SHALL update membership using calendar days and preserve the selected period.

#### Scenario: Calendar boundary
- **WHEN** local today is December 16, 2026
- **THEN** December 10 at 00:00 is included in 7 days and one instant earlier is excluded
- **AND** 30 days begins November 17 at 00:00, even across a daylight saving transition
- **AND** future records are excluded and All time begins at the earliest known qualifying date

#### Scenario: Reconcile large synthetic totals
- **WHEN** three synthetic rows have 4,000, 120 and 5 requests and token counts of 4,500,000,000, 61,000,000 and 234,567
- **THEN** the exact totals are 4,125 requests and 4,561,234,567 tokens, displayed compactly as 4.56B in an English locale

### Requirement: Local activity summary metrics
The summary SHALL use the same deduplicated local history and calendar as the breakdown, independent of the selected period. It SHALL rank identified models by total tokens across all retained history and rank dates by total tokens across the last seven local days. Each metric SHALL require reliable coverage for its own scope.

#### Scenario: Leaders use different time ranges
- **WHEN** Model A used 900 tokens eight days ago, Model B used 300 yesterday and Model C used 100 today
- **THEN** the summary reports 400 tokens for seven days, 100 tokens today, Model A as the leading model and yesterday's localized weekday as the busiest
- **AND** selecting Today instead of All time changes only the breakdown and selection

#### Scenario: Deterministic ranking and incomplete coverage
- **WHEN** several models or days tie for the highest positive token total
- **THEN** the model with the lexicographically first stable model identifier wins and the earliest tied local date wins
- **AND** an incomplete or ambiguous ranking is suppressed without hiding independently verified metrics

### Requirement: Coverage and safe refresh
A refresh SHALL expose independent loading, complete, partial, denied, unavailable and stale states. A partial period SHALL identify affected sources and show a verified positive lower bound with ≥ or an unavailable value if no bound is known. Unknown request counts SHALL remain unknown. A failed refresh MUST NOT replace good data with zero.

#### Scenario: A writer is active
- **WHEN** a log ends mid-record or a database remains busy past the read deadline
- **THEN** complete records stay usable and pending data is retried on the next refresh
- **AND** a subsequently completed record contributes exactly once

#### Scenario: Source failure with cached data
- **WHEN** one source becomes inaccessible after a successful read
- **THEN** its older snapshot is labelled with its age separately from current totals
- **AND** remaining sources contribute a partial result with an unknown overall request count

#### Scenario: Repair, deletion and rebuild
- **WHEN** a source file is truncated, replaced or removed in a successful scan, or the disposable cache is cleared
- **THEN** a completed refresh reconciles with a clean read of the currently retained records
- **AND** a failed directory listing cannot erase known history as if deletion were confirmed

### Requirement: Bounded local refresh
On the reference workload in design section 3 the app SHALL publish correct local totals within 30 seconds for an empty-cache import and within 1 second at the 95th percentile for an unchanged warm refresh. Account requests SHALL be outside the critical path.

#### Scenario: Import and rescan the same archives
- **WHEN** the reference archives are imported into an empty app cache and subsequently refreshed without changes
- **THEN** the initial and warm snapshots both contain 100,000 distinct requests and 12,000,000 tokens
- **AND** warm refresh performs no decompression of unchanged archives
- **AND** a partial or incorrect snapshot cannot satisfy either timing limit
