# Spec Delta

## Purpose

Show how much of each provider's allowance is consumed and when it resets, independently of local token history.

## ADDED Requirements

### Requirement: Explicit account access
Account checks SHALL default to off per provider. Enabling one SHALL disclose its scope, any client process or network access, and the active account or workspace when known. The app MUST NOT collect browser cookies, extract private client login secrets, change a client's authentication or send prompts to obtain limits.

#### Scenario: History only
- **WHEN** a user opens the panel with account checks off
- **THEN** local token history works offline, no quota client is launched and no provider network request is made

#### Scenario: Change account
- **WHEN** a connection is disabled, removed, replaced, signed out or switches account or workspace
- **THEN** outstanding checks for the old connection cannot publish results or repopulate any cache
- **AND** its plan, billing period, limits and pending windows are discarded throughout the app and its adapters without erasing local history
- **AND** removal deletes any app-owned secret for the removed connection

#### Scenario: Reconnect Command Code with the same credential
- **WHEN** a known plan is loaded, the connection is removed and the same credential is reconnected in the same process
- **AND** the new credits request succeeds but the subscription lookup fails or times out
- **THEN** the app shows only independently verified new data and labels the plan unavailable
- **AND** no old tier, grant, allowance, billing date or inferred percentage reappears, even if a previous request completes late

### Requirement: Provider coverage
The app SHALL support Codex and OpenCode Go limit queries on compatible signed-in clients, and explicit API key connections for compatible Kimi Code, Command Code and Z.ai GLM plans. Claude Code SHALL accept explicitly shared subscription readings. Each service SHALL have an independent status and a manual check when automatic access is unavailable.

#### Scenario: Codex has a single window or multiple buckets
- **WHEN** Codex returns only a weekly window or separate named model allowances
- **THEN** only reported windows appear, preserving distinct bucket names and avoiding duplicates from the legacy summary

#### Scenario: OpenCode Go has three windows
- **WHEN** a supported OpenCode workspace returns rolling, weekly and monthly Go limits alongside spending budgets
- **THEN** the panel shows the three Go meters with their reset times and keeps currency budgets separate
- **AND** a signed-out user, absent Go plan or unsupported client version has an explanatory status

#### Scenario: No supported automatic connection
- **WHEN** Kimi Code or Command Code lacks a compatible connection
- **THEN** the panel suggests Kimi's /usage or Command Code Studio respectively and marks live limits unavailable
- **AND** local history remains visible without manufacturing progress bars from token counts

#### Scenario: Command Code through OpenCode
- **WHEN** a user configures Command Code as an OpenCode provider
- **THEN** the app keeps its account readings separate from OpenCode Go and explains that Command Code requires Provider API access for this route
- **AND** a credit-only account has no inferred five-hour or weekly cap
- **AND** the app makes no inference request to test plan eligibility

#### Scenario: Orca uses another identity
- **WHEN** the selected quota connection cannot be verified as the active profile in Orca
- **THEN** the panel labels the connection independently and does not claim that its limits belong to the Orca session

#### Scenario: Compatible supplementary connections
- **WHEN** a verified connection supplies Kimi session and monthly quotas, Command Code five-hour and weekly caps, Claude Code subscription windows or Z.ai plan usage
- **THEN** the panel shows the reported units, windows and reset information for that service
- **AND** missing windows remain absent, monetary credits stay distinct and a context-window percentage cannot stand in for subscription usage

#### Scenario: Explicit key fails
- **WHEN** a provider rejects the user's app-specific connection or the user disconnects it
- **THEN** the app does not search for other credentials, switch regions or silently change accounts
- **AND** an explicitly saved key is kept only in the user's system credential store and is deleted on removal

### Requirement: Meters and countdowns
Each valid window SHALL show percent used, time left when known, and an accessible exact reset time. An explicit provider block SHALL take precedence over a rounded percentage. The display MUST distinguish an unknown value, zero, exhaustion and a passed reset.

#### Scenario: Independent unit conventions
- **WHEN** one service reports a documented usage ratio of 0.25 and another reports 25 percent
- **THEN** both bars show 25% used
- **AND** 0 percent is an empty meter, missing usage has no meter and a blocked window is labelled exhausted

#### Scenario: Missing Command Code usage
- **WHEN** a window has a positive cap but its used amount is missing or malformed
- **THEN** the display marks usage unavailable and shows no percentage or progress fill
- **AND** a verified numeric zero in another window still shows 0% used

#### Scenario: Reset while visible or asleep
- **WHEN** the current time reaches a window's reset time or the Mac wakes past it
- **THEN** the same named window shows “Awaiting refresh” without the old meter, percentage, blocked status or countdown
- **AND** a failed, partial, rate-limited or pre-reset response cannot remove the window or revive its old values
- **AND** other unexpired windows remain usable

#### Scenario: Resolve an expired window
- **WHEN** a successful post-reset reading for the same connection confirms the new window
- **THEN** the fresh values replace the pending state
- **AND** a complete authoritative reading that confirms the window no longer exists removes it
- **AND** switching accounts clears the pending state immediately, even while offline

### Requirement: Independent freshness and recovery
The app SHALL show last successful check time and distinguish offline, authentication required, rate limited, unsupported and invalid responses. Each provider SHALL refresh independently with bounded work and respect retry deadlines, including manual refresh. Stale results SHALL only be shown for the same known connection.

#### Scenario: Concurrent refresh and backoff
- **WHEN** panel opening and repeated manual refreshes coincide with a throttled provider
- **THEN** at most one check per connection runs and no retry occurs before the provider's deadline
- **AND** responsive providers and the local breakdown remain usable

#### Scenario: Unrecognized or missing data
- **WHEN** a connected service times out or returns an invalid percentage or an unknown response format
- **THEN** the panel flags the failed reading, labels any retained value stale and offers an appropriate next action
- **AND** no raw response, credentials or sensitive diagnostic text appear on screen or in logs
