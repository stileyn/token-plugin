# Design

## Context

The [proposal](proposal.md) targets a personal Mac first. The client versions below identify the source contracts reviewed during planning. No application, accounts or live quota responses were tested.

The Omarchy reference separates subscription windows from local usage and offers a rotating summary, four periods, partial coverage and per-model totals. Linux-specific collector routing, scripts and account management stay outside the app.

## Goals / Non-Goals

**Goals**

Meet the opening and refresh targets in the dashboard and local usage specs, preserve counts across launches and show which evidence supports each figure. Answer two separate questions even when the Mac is offline or Orca changes accounts.

**Non-goals**

No provider proxy, inference calls, terminal interception, transcript search, extension host, resident helper or dependency on Orca running. No assumption that the account's activity originated on this Mac.

## Decisions

### 1. Reuse compatible readers

**Build a small SwiftUI app and local accounting layer. Use existing quota readers where their public interfaces fit.** None of the reviewed packages demonstrated the whole contract. This comparison uses published docs, tagged sources and the [Homebrew cask catalog](https://formulae.brew.sh/cask/), without installing the apps. Check versions again when implementing.

| Candidate | What fits | What prevents using it unchanged |
| --- | --- | --- |
| [CodeBurn](https://formulae.brew.sh/cask/codeburn-app) 0.9.29, MIT | Closest to the history experience. [SwiftUI menu bar](https://github.com/getagentseal/codeburn/blob/desktop-v0.9.29/docs/menubar.md), four requested ranges, [compressed Codex files](https://github.com/getagentseal/codeburn/blob/desktop-v0.9.29/src/providers/codex.ts#L703-L706), OpenCode SQLite and Kimi wire data. | The cask is [Desktop](https://github.com/Homebrew/homebrew-cask/blob/HEAD/Casks/c/codeburn-app.rb). The [separate native component](https://github.com/getagentseal/codeburn/blob/desktop-v0.9.29/mac/README.md) calls its CLI. Its [menu model list](https://github.com/getagentseal/codeburn/blob/desktop-v0.9.29/src/menubar-json.ts#L620-L665) folds display names across providers and orders by cost. The separate models report retains more detail, but a fork still needs explicit route, privacy and coverage changes. |
| [CodexBar](https://formulae.brew.sh/cask/codexbar) 0.87.0, [MIT](https://github.com/steipete/CodexBar/blob/v0.87.0/LICENSE) | All six services have integrations. Its [Swift package](https://github.com/steipete/CodexBar/blob/v0.87.0/Package.swift) exports CodexBarCore. | The [Codex reader](https://github.com/steipete/CodexBar/blob/v0.87.0/docs/codex.md#L396-L405) only preserves usage seen before compression. The [OpenCode Go query](https://github.com/steipete/CodexBar/blob/v0.87.0/Sources/CodexBarCore/Providers/OpenCodeGo/OpenCodeGoLocalUsageReader.swift#L184-L223) selects `opencode-go`, missing the Command Code route. |
| [Token Monitor](https://formulae.brew.sh/cask/token-monitor) 0.109.0, MIT | Broad history and quotas, customizable popover and plugins. Its [pinned scanner](https://github.com/Javis603/token-monitor/blob/v0.109.0/scripts/vendor/tokscale.json) reads compressed Codex. | Electron UI. The [Kimi reader](https://github.com/Javis603/tokscale/blob/9c75d3419a0b5e56a91b973d1a609efc6f7ed59d/crates/tokscale-core/src/sessions/kimi.rs#L519-L530) drops session-scoped usage including compactions. Its [Command Code reader](https://github.com/Javis603/tokscale/blob/9c75d3419a0b5e56a91b973d1a609efc6f7ed59d/crates/tokscale-core/src/sessions/commandcode.rs) handles v3 despite older README wording, but estimates legacy usage and selects only the active branch. |
| [ClaudeBar](https://formulae.brew.sh/cask/claudebar) 0.5.39, Apache-2.0 | Native quotas and extensions. | Its [daily history](https://github.com/tddworks/ClaudeBar/blob/v0.5.39/docs/features/usage-history/daily-usage/README.md) combines OpenCode providers and emphasizes 30 days. |
| [OpenUsage](https://www.openusage.ai/) 0.8.2 and [SessionWatcher](https://sessionwatcher.com/) 7.5.x | Ready-made quota displays. | The former's supported list lacks Kimi and Command Code. The latter advertises bounded history. Neither documents this Mac's full retained history with the required routing. |

The [OpenUsage terminal project](https://openusage.sh/) is distinct from the Mac cask. CLI reports and Orca's own [usage roster](https://orca.dev/docs/agents/usage-tracking) are useful comparisons. Orca 1.4.308's [menu helper](https://github.com/stablyai/orca/blob/v1.4.308/src/main/tray/mac-menu-bar-protocol.ts) exposes a small command menu. Changing it would tie our UI and updates to Orca.

Evaluate CodexBarCore for Kimi through Swift Package Manager. Evaluate each reader separately against section 4. Pin the reviewed revision and record licenses after checking current stable compatibility. Test in isolation before linking the app. It also brings CQuickJS, SweetCookieKit, Crypto and Logging. Reject a reader if its cache isolation, decoding, network, logging, build or distribution checks fail. Reuse only compatible, licensed decoding logic with attribution and Foundation networking where necessary. Avoid a full fork, automatic source discovery and launching another tray app. No third-party code has been imported.

### 2. Use a native menu bar window

Use SwiftUI [MenuBarExtra](https://developer.apple.com/documentation/swiftui/menubarextra) with `.menuBarExtraStyle(.window)` for interactive content anchored to the item. Use `LSUIElement`, a Settings scene with [SettingsLink](https://developer.apple.com/documentation/swiftui/settingslink) and opt-in [SMAppService.mainApp](https://developer.apple.com/documentation/servicemanagement/smappservice/mainapp). The deployment target is macOS 14 or newer.

**Visual references.** Follow the Omarchy Agents panel for information order and the macOS Battery panel for typography, material, density and separators. The optional local study in `docs/design/agent-usage.png` illustrates both appearances at 2×. For the header, use the two lines and rotation specified below. The private image predates that decision. Keep private references out of source control, the app target, PRs and releases. Recreate the following public example with synthetic values for previews and tests.

```text
Agents                                                ↻
720 tokens in 7 days
Account limits · Updated 10:30          Used   Resets in
Codex
  Weekly          ███░░░░░░░             30%      4d 2h
OpenCode  Go
  Session         █████░░░░░             50%        45m
Kimi Code
  Monthly         ░░░░░░░░░░              0%     18d 3h
Command Code
  5 hours         ██░░░░░░░░             20%     2h 30m
Tokens                                          This Mac
      [Today]            7 days            30 days
        240               720                980
  All time                                         1.2K
Jan 12, 2026                      Input + output + cache
Model                               Requests      Tokens
Model A                                    2         150
Command Code via OpenCode
Model B                                    1          90
Codex
Total                                      3         240
Requests count model replies with recorded usage.
Settings…                                           Quit
```

**Menu bar.** The Omarchy button uses U+F16A3, [robot-excited](https://pictogrammers.com/library/mdi/icon/robot-excited/). Bundle its vector silhouette as an [image template](https://developer.apple.com/documentation/appkit/nsimage/istemplate) with the [required license and notices](https://pictogrammers.com/docs/general/license/). Preserve the round antenna and smiling eyes. Aim for an 18 pt glyph, optically centered, white on dark and contrasting on light. Let the menu bar tint it independently of the panel's appearance. Provide an accessible name. The drawing in the study is indicative.

**Panel.** Keep one continuous system surface. Let macOS supply the material, rounded edge and shadow. Use semantic foreground, secondary, separator, control and accent colors. Avoid a second tinted backdrop, cards around providers, decorative gradients and fixed RGB values. The Battery reference shows the intended visual weight. Exact tint varies with the OS, wallpaper and accessibility settings.

| Area | Layout at standard text size |
| --- | --- |
| Frame | Start at 380 pt wide with 14–16 pt horizontal insets. Keep native system text, roughly 13 pt body, 12 pt secondary, 14 pt semibold title and 16 pt period values. Use tabular digits only for numbers. |
| Header | Keep Agents on the left with one line of secondary text directly below and Refresh on the right. Reserve stable height across phrases. Expose a long model name in accessible detail. |
| Account limits | Show Used and Resets in above aligned numeric columns. Use one shared update time only when all readings share it. Otherwise put status and last success next to the affected provider. Distinguish stale, off, unavailable and exhausted in words. |
| Provider | Semibold name, optional plan in secondary text, then one row per reported window. Align the short window label, flexible thin progress track, percent used and trailing countdown. Start around 22 pt per row and 4 pt per track. Separate groups with a single inset divider. Expose exact reset time without relying on pointer hover. |
| Tokens · This Mac | Group Today, 7 days and 30 days in three equal columns with values below labels. All time spans the next row. Treat each whole area as a button with its own label, value and selected state. All four share one selection. Clicking anywhere in a button updates the detail below and keeps the panel open. |
| Breakdown | Show the local date span and what counts toward tokens. Align model, requests and tokens. Put client and route beneath the model, for example “Command Code via OpenCode”. Preserve full names and counts in accessible detail. Summarize exact totals and define a request. |
| Footer | Put Settings… and Quit in the bottom row below a divider, with standard hover, keyboard focus and disabled states. Keep them reachable during loading and errors. |

**Adaptation and review.** Fit the panel to the current display's visible frame. Allow the body to scroll between header and footer, falling back to whole-panel scrolling if large text requires it. On narrow displays wrap names and move the meter or numeric detail to a second line before clipping values. Keep system font sizes readable. Respect Reduce Transparency, Increase Contrast and Reduce Motion. Use localized system date, duration and number formatting. For a visual check, open the real menu bar item with the study's fixture, compare both appearances at the same scale and check that switching to All time, scrolling and opening Settings work. Review placement, legibility, focus and clipping on a real Mac. A preview alone cannot verify menu bar behavior.

**Rotating header.** Match the reference panel's phrase order and timing. Derive the following ordered list from one local snapshot, independently of the period selected below. Examples show separate frames of the same line.

| Frame | Example | Source |
| --- | --- | --- |
| 1 | 720 tokens in 7 days | Last seven local calendar days including today |
| 2 | 240 tokens today | Today |
| 3 | Mostly Model A | Highest token total across retained history |
| 4 | Busiest on Sunday | Weekday of the highest-token date within those seven days |
| 5 | 2 prompts today | Distinct human submissions today |
| 6 | 3 sessions today | Distinct qualifying local sessions today |

Use the first eligible phrase on initial display. Skip zero and unverified values. With no candidates, keep a localized empty, loading or unavailable message. With one candidate, keep it still. Use one view-owned, cancellable schedule when the dashboard is visible with multiple candidates. Start a transition every 2.8 seconds, including the 150 ms fade out and 200 ms fade in in that interval. Swap at zero opacity and wrap after the final item. Reduce Motion switches the text instantly. Keep all eligible phrases readable as a stable accessible description without repeated live announcements.

Track the displayed metric by identity. Hold it through ordinary source updates until the next transition. Immediately drop invalid values, reconcile a changed locale or local day and stop scheduling if fewer than two phrases remain. Cancel on dismissal, restore full opacity and avoid duplicate schedules on reopen. Rotation does no I/O. Period selection reads the existing snapshot and never restarts the header.

**Period example.** For the table above, add four earlier Model A replies totaling 480 tokens within the last seven days. Selecting 7 days shows six Model A requests with 630 tokens, one Model B request with 90 tokens and seven total requests with 720 tokens. Returning to Today restores three requests with 240 tokens. Keep provider attribution and account windows unchanged.

### 3. Read local history

The main actor displays an immutable snapshot. One coordinator owns the current source selection and refresh generation. File and SQLite reads run off the UI thread. Collect only timestamp, source, event kind, stable prompt, response and session identifiers, client, provider ID, model ID, disjoint token counts and completeness. Never retain message text, tool metadata or raw errors. Use system JSON decoding, SQLite and checked 64-bit arithmetic. No custom query language or plugin framework.

**Header aggregates.** Count distinct human submissions from trusted event metadata at submission time. Exclude automatic and replayed events. Track prompt coverage per client separately from reply coverage. Do not retain or hash the prompt body. If the origin or identity is uncertain, omit the combined prompt phrase. Derive the top model from the same deduplicated token counters, combining only verified equivalent model IDs across routes. Keep route rows separate in the table. Use the calendar and tie rules in the [local usage spec](specs/local-usage/spec.md#requirement-local-activity-summary-metrics).

| Local source | Discovery and counting |
| --- | --- |
| [OpenCode](https://opencode.ai/docs/cli/) 2.5.1 | Resolve the configured local database or the standard XDG data directory under `opencode`. Read `session_message` and legacy `message` by available columns, prefer v2 on overlap, use message identity and branch provenance. Extract assistant and compaction usage, never add session rollups. [Counters](https://github.com/anomalyco/opencode/blob/v2.5.1/packages/schema/src/token-usage.ts) are input + output + reasoning + cache read + cache write. Use a bounded read transaction and honor the [live WAL](https://sqlite.org/wal.html). No immutable override, migrations or checkpointing. |
| [Codex](https://github.com/openai/codex/blob/rust-v0.177.4/codex-rs/protocol/src/protocol.rs#L2624-L2665) | Resolve selected Codex homes, normally `~/.codex`. Include `sessions` and `archived_sessions`, plain JSONL and [JSONL.zst](https://github.com/openai/codex/blob/rust-v0.177.4/codex-rs/rollout/src/compression.rs). Prefer a valid plain sibling. Use response usage and original thread/response identity. Match legacy token_count by cumulative progression, suppress repeated totals and twins across format changes. Never sum cumulative snapshots. Input includes cache, output includes reasoning. |
| [Kimi Code](https://github.com/MoonshotAI/kimi-code/blob/main/docs/en/configuration/data-locations.md) | Under the selected Kimi home, normally `~/.kimi-code`, stream `sessions/*/*/agents/*/wire.jsonl`. Read distinct response-level usage.record events, including proven compaction calls. Exclude aggregate and estimated records. Use [inputOther, output, inputCacheRead, inputCacheCreation](https://github.com/MoonshotAI/kimi-code/blob/main/packages/core/src/llm/usage.ts). Identify copied prefixes using fork origin and event identity. |
| [Claude Code](https://code.claude.com/docs/en/how-claude-code-works) | Read project and subagent JSONL under the selected Claude configuration directory, normally `~/.claude/projects`. Reconcile streaming snapshots by request and message ID. Count final input, output, cache read and creation fields once. Ignore cache-duration subcounts already included. |

**Routing.** Read the provider of each recorded message, including the nested v2 model reference. Use [OpenCode's catalog](https://opencode.ai/docs/providers/) and an explicit, editable alias map for custom IDs. The [commandcode entry](https://github.com/anomalyco/models.dev/blob/dev/providers/commandcode/provider.toml) identifies Command Code. Keep `opencode-go`, `opencode`, `kimi-code-plan-global`, `kimi-code-plan-cn` and `zai-coding-plan` distinct. Never map by model family or infer a paid plan from the catalog. Count a session across providers once. For this route OpenCode's saved counters are authoritative. Standalone Command Code readers [disagree](https://github.com/getagentseal/codeburn/blob/desktop-v0.9.29/docs/providers/command-code.md) on cache inclusion. No standalone parser or second billing feed is needed.

**Orca.** Local terminal and [Chat UI](https://orca.dev/docs/agents/native-chat) run clients that can write their own stores. Orca 1.4.308 invokes [OpenCode via ACP](https://github.com/stablyai/orca/blob/v1.4.308/src/main/acp/launch/acp-launch-registry.ts#L100-L144), [Kimi via ACP](https://github.com/stablyai/orca/blob/v1.4.308/src/main/kimi/kimi-acp-launch-spec.ts) and [Codex app-server](https://github.com/stablyai/orca/blob/v1.4.308/src/main/codex/app-server/codex-app-server-connection.ts). Check standard roots first. Discover only the following local candidates relative to the user's Application Support directory, plus explicitly chosen overrides.

- [Codex](https://github.com/stablyai/orca/blob/v1.4.308/src/main/codex/configuration/homes/codex-home-paths.ts) has a legacy `orca/codex-runtime-home/home` and [managed homes](https://github.com/stablyai/orca/blob/v1.4.308/src/main/codex-accounts/managed-homes/host-codex-managed-home-ownership.ts) under `orca/codex-accounts/<id>/home`.
- [Managed OpenCode profiles](https://github.com/stablyai/orca/blob/v1.4.308/src/main/managed-data-accounts/service.ts) can redirect XDG storage to `orca/managed-data-accounts/opencode/<id>/data`. Check [database selection](https://github.com/stablyai/orca/blob/v1.4.308/src/main/opencode/accounts/opencode-data-directory.ts) under that root. Finder launches may lack shell overrides. Let users choose the actual database, Codex home, Kimi home or Claude directory.
- Resolve file identity before reading. Follow a shared root only to a recognized or selected local destination. Deduplicate original responses across copies, archives and continued chats. Match inherited prefixes using branch metadata where IDs change. Do not merge unrelated equal counts. Flag uncertain overlap and exclude disputed rows from the lower bound. Never add [Orca search results](https://orca.dev/docs/agents/session-history), cached panels or SSH histories. Local storage cannot prove where a manually copied historical transcript was generated.

Test a compressed-only history, a managed profile linked to both standard directories and legacy copies with overlapping names. A matching filename does not establish a duplicate.

**Refresh.** Use a disposable SQLite cache in the user's Caches directory. Version the data format. Track file identity, size, modification time, content fingerprint and last complete record with minimal resume state. Stream [libzstd](https://github.com/meta/zstd/blob/v1.6.0/Package.swift) in process with bounded input, output and record size. The installed Compression SDK lacks Zstandard. Never expand archives to disk. Reconcile replacements and deletions atomically after successful enumeration. Keep old data separate on failure. Rebuild on incompatible parser versions, regroup on calendar changes. Coalesce refreshes and publish only current generations. Use one settings source for refresh intervals, read budgets and deadlines. Start with refresh on open, manual refresh and wake, and a one-minute freshness target while visible. Tick countdowns locally. Measure cached opening and disk reads before adding watchers.

**Reference workload for acceptance.** These are initial engineering targets, pending measurement. Use a Release build on an Apple silicon Mac with at least 16 GB memory, internal SSD, external power, Low Power Mode off, no debugger and no live account calls. Record the chip, memory, OS, SDK, build revision and fixture identity. Compare regressions on the same host class.

Use 100 deterministic synthetic Codex JSONL archives compressed with Zstandard. Each contains one session and 1,000 distinct completed responses of 120 tokens each, spread across ten model IDs and 30 local dates relative to a fixed test clock. Use approximately 1 KiB per response before compression, plus session metadata. Record actual compressed and expanded byte counts. Keep user logs and setup time out of the benchmark.

| Check | Start and finish | Sampling |
| --- | --- | --- |
| Cold import | From scan request with the app cache cleared to publication of the complete verified snapshot. The OS file cache may remain warm. | Three runs, report the slowest. |
| Warm refresh | From an explicit unchanged refresh to confirmed completion of that refresh generation. Returning the previous snapshot alone does not count. | Twenty runs with the populated cache, record archive decompressions. |
| Cached opening | From menu item activation to a visible cached total and interactive period controls. Keep the refresh pending with a controlled reader. | Twenty open and dismiss cycles in the running app. |

Use a monotonic elapsed clock. Report every sample and the 19th fastest of 20 for p95. Compare against [opening](specs/menu-bar-dashboard/spec.md#scenario-reopen-during-a-local-refresh) and [refresh](specs/local-usage/spec.md#requirement-bounded-local-refresh) limits. Preserve the separate one-minute freshness target. Take an early measurement with a synthetic snapshot in slice A, measure import and refresh in D and confirm the integrated panel in E. Report misses to the architect with evidence before changing acceptance limits.

### 4. Keep account limits independent

A reading contains connection identity, plan if known, named windows with normalized usage, optional reset instant, blocked flag, timestamp and health. Percentage units and epoch units belong to each adapter. Never attach a system account's limits to an Orca-managed profile by inference.

**Connection lifetime.** The quota coordinator owns each connection's generation, cancellation, retry deadline, plan and last successful reading. Invalidate the generation before cancellation on disable, removal, replacement, sign-out or identity change. Purge its snapshots, plans and pending windows, including adapter state. Only the current generation can update a cache or publish a result. Reusing the same credential starts a new lifetime. Removing a connection also removes its saved key. Preserve independent local history.

**Window lifetime.** At or beyond a known reset, keep the window identity and label within the active generation. Mark it awaiting refresh, clear its old numeric and blocked state and stop the countdown. Check on wake and before rendering or publishing. A request begun before reset cannot confirm the new period. Respect backoff. Keep the pending state through failures and partial omissions. Replace it with a confirmed new period or remove it on a complete post-reset response proving absence. Retain unaffected windows. Account invalidation takes precedence.

| Service | Preferred read path and limitations |
| --- | --- |
| Codex | Start the selected trusted CLI's [app-server over stdio](https://developers.openai.com/codex/app-server/), initialize, acknowledge, then read account and account/rateLimits/read. Prefer rateLimitsByLimitId, fall back to rateLimits. Reset timestamps are seconds. Never use account/usage/read for local totals. |
| OpenCode Go | The [2.5.1 experimental route](https://github.com/anomalyco/opencode/blob/v2.5.1/packages/protocol/src/groups/usage.ts) is available via `opencode api get /api/experimental/usage/limits`. Validate the location envelope and nullable data, then [go meters](https://github.com/anomalyco/opencode/blob/v2.5.1/packages/schema/src/usage-limits.ts) with percentages and millisecond resets. Distinguish missing workspace, absent subscription and unsupported version. The CLI can start its own service. Disclose that before enabling. |
| Kimi Code | Use [KimiUsageFetcher.fetchCodeAPIUsage](https://github.com/steipete/CodexBar/blob/v0.87.0/Sources/CodexBarCore/Providers/Kimi/KimiUsageFetcher.swift) with an explicitly connected region and API key. Check [Moonshot's quota schema](https://github.com/MoonshotAI/kimi-code/blob/main/packages/account/src/managed-usage.ts). Show 5-hour, weekly and monthly pools only as supplied. A Code share within a total is a breakdown. Fallback is /usage. |
| Command Code via OpenCode | Keep quota checks independent of OpenCode history. Use the isolated read path below. Billing routes have no public stability guarantee. [Provider API eligibility](https://commandcode.ai/docs/provider) currently includes GOAT, Pro, Max and Team. Command Code Go excludes API access. Pay-as-you-go without a subscription has credits without [rolling limits](https://commandcode.ai/docs/resources/usage-limits). Check Studio when unsupported. |
| Claude Code | Accept only explicitly shared [status-line rate_limits](https://code.claude.com/docs/en/statusline) fields and observation time from a user-selected local snapshot. Provide setup instructions that preserve an existing status line. No silent hook changes. A subscription may report nothing until the first response. Fallback is Claude's usage screen. |
| Z.ai GLM | Follow the [vendor's usage query](https://github.com/zai-org/zai-coding-plugins/blob/main/plugins/glm-plan-usage/skills/usage-query-skill/scripts/query-usage.mjs) with an explicit regional connection. Separate model quota from tool or credit pools. Fallback is the plan dashboard. |

**Command Code decision.** Exclude the unmodified CodexBarCore 0.87.0 fetcher from the production path. Its [private shared cache](https://github.com/steipete/CodexBar/blob/v0.87.0/Sources/CodexBarCore/Providers/CommandCode/CommandCodeUsageFetcher.swift#L43-L48) has [debug-only isolation](https://github.com/steipete/CodexBar/blob/v0.87.0/Sources/CodexBarCore/Providers/CommandCode/CommandCodeUsageFetcher.swift#L87-L97). [Fallback](https://github.com/steipete/CodexBar/blob/v0.87.0/Sources/CodexBarCore/Providers/CommandCode/CommandCodeUsageFetcher.swift#L140-L167) can restore a plan and billing date for the same key until [period end or 24 hours](https://github.com/steipete/CodexBar/blob/v0.87.0/Sources/CodexBarCore/Providers/CommandCode/CommandCodePlanCache.swift#L56-L64), whichever comes first. The [window decoder](https://github.com/steipete/CodexBar/blob/v0.87.0/Sources/CodexBarCore/Providers/CommandCode/CommandCodeUsageFetcher.swift#L367-L379) also defaults an unparseable used amount to zero.

At implementation, first recheck supported releases for a public stateless or resettable path that preserves missing fields. Otherwise use the existing restricted transport with a small Foundation decoder for the necessary fields. Keep plan state solely in the active connection. Accept explicit finite nonnegative usage with a positive finite cap. Omit a derived value if its inputs are unknown. Valid fresh credits can stand alone if the subscription request fails. Verify with synthetic responses and fall back to Studio if the contract cannot be confirmed.

Allow only explicitly selected executable paths or known installations with fixed arguments, neutral working directory and minimal environment. Limit time and output, drain pipes and terminate only owned children. CLI login maintenance belongs to the provider. No shell evaluation, account switching or reading Orca secrets. Keep app-entered keys in [Keychain](https://developer.apple.com/documentation/security/keychain-services) only with consent. Use a volatile key when saving is declined.

For API readers inject an ephemeral [transport](https://github.com/steipete/CodexBar/blob/v0.87.0/Sources/CodexBarCore/ProviderHTTPClient.swift) with provider-specific HTTPS destinations, standard TLS validation, no cookies, no redirects and bounded responses. Capture retry deadlines and remove error bodies before passing failures to the library. The [Kimi fetcher](https://github.com/steipete/CodexBar/blob/v0.87.0/Sources/CodexBarCore/Providers/Kimi/KimiUsageFetcher.swift#L57-L66) can log a failed response body. Test this boundary explicitly. Disable any reader that fails it. No telemetry or automatic probing of unrelated accounts.

Future candidates include [GitHub Copilot](https://docs.github.com/en/copilot/how-tos/manage-and-track-spending/monitor-ai-usage) credits, Gemini, Cursor and MiniMax. Require a verified source, units, account boundary and fixture before adding a service. Avoid empty provider placeholders.

### 5. Build and deliver a Mac app

**Development path.** Edit the Swift, SwiftUI, test and project files directly in the checkout using the agent's file tools. Use the agent's own shell for Git, diagnostics, formatting, building and tests. Leave the owner's editor, terminal, clipboard and keyboard alone. Inspect `xcrun xcodeproj help` for supported project operations. Keep one native app target, the shared `AgentUsage` scheme and test plans in the repository. Pin Swift Package Manager dependencies and commit the resolution file. Exclude user state, DerivedData, screenshots of live accounts and signing material.

**One-time setup.** The project needs the [tools shipped with full Xcode](https://developer.apple.com/documentation/xcode/xcode-command-line-tool-reference), including `xcodebuild`. Use Apple's [Mac App Store package](https://apps.apple.com/app/xcode/id497799835). Homebrew offers [mas](https://formulae.brew.sh/formula/mas) for App Store access and [xcodes](https://formulae.brew.sh/formula/xcodes) for managing multiple installations. Neither is required. Check [host compatibility](https://developer.apple.com/xcode/system-requirements/) before installation. Use Xcode 27.3 as the baseline, Swift 6 language mode, arm64 and a macOS 14 deployment target. Record the actual build and SDK. No simulator runtime or paid membership is needed.

Complete Apple's [first-launch setup](https://developer.apple.com/documentation/xcode/downloading-and-installing-additional-xcode-components) once for macOS. The administrator can use the installed Xcode's `xcodebuild -license accept` and `xcodebuild -runFirstLaunch` after the owner authorizes the [agreement](https://developer.apple.com/support/terms/) and administrative setup. Keep authentication in system dialogs and setup separate from project scripts. Never elevate a build, switch the system developer directory or change IDE permissions to fix a failed check.

**Preflight in the actual agent shell.** Repeat this in each new build environment, including an Orca session. Check the [developer directory](https://developer.apple.com/documentation/xcode/configuring-command-line-tools-settings) first. If it points at Command Line Tools, set `DEVELOPER_DIR` only for this shell or command using the installed app's path. Use the same environment for subsequent commands. This example assumes the App Store location.

```sh
xcode-select --print-path
export DEVELOPER_DIR="/Applications/Xcode.app/Contents/Developer"
xcrun --find xcodebuild
xcodebuild -version
xcodebuild -license check
xcodebuild -checkFirstLaunchStatus
xcrun --sdk macosx --show-sdk-version
xcrun swift --version
```

Confirm the resolved executable belongs to the intended Xcode. On missing tools or incomplete setup, report the exact blocker and continue authorized file work. A standalone Swift compiler or a successful version query alone cannot establish build readiness. If the agent starts a fresh shell for each command, supply the same `DEVELOPER_DIR` to each invocation.

**Create the project once in slice A.** Check that no project already exists. Xcode 27.3 includes a project editor for the command line. The following commands initialize an empty project and add an application target.

```sh
xcrun xcodeproj init AgentUsage.xcodeproj
xcrun xcodeproj target add --project AgentUsage.xcodeproj AgentUsage --product-type application
xcrun xcodeproj target list --project AgentUsage.xcodeproj
```

The new target has no build phases. Consult `xcrun xcodeproj help target`, `help group` and `help setting` to configure the macOS platform, sources, resources, dependencies, tests and signing. The tool edits the project file only. Maintain the shared scheme and test plans separately in version control. An automatically discovered scheme does not prove that the shared scheme or its tests are present.

**Background by default.** Configure two shared [test plans](https://developer.apple.com/documentation/xcode/organizing-tests-to-improve-feedback). Make `Background` the default. Use [Swift Testing](https://developer.apple.com/documentation/xcode/adding-tests-to-your-xcode-project) with no host application for isolated unit and integration tests. Use synthetic input, temporary stores and controlled readers. Keep launch tests, hosted tests, UI automation and anything that might request permissions in `Interactive`. Inspect the actual target membership of each plan before running it.

After creating `AgentUsage.xcodeproj`, configure local signing and run the following from the repository root with the IDE closed and MCP off. These project commands require the future slice A artifacts.

```sh
xcodebuild -list -project AgentUsage.xcodeproj
xcodebuild -project AgentUsage.xcodeproj -scheme AgentUsage -showTestPlans
xcodebuild -project AgentUsage.xcodeproj -scheme AgentUsage -destination 'platform=macOS,arch=arm64' -derivedDataPath ./build test -testPlan Background
xcodebuild -project AgentUsage.xcodeproj -scheme AgentUsage -configuration Release -destination 'platform=macOS,arch=arm64' -derivedDataPath ./build build
codesign --verify --strict --verbose=2 ./build/Build/Products/Release/AgentUsage.app
```

Inspect the actual bundle location if build settings differ. Do not launch the product as part of this sequence. Record visual verification separately.

**Interactive checks by agreement.** Before running the `Interactive` plan, launching the app, operating Finder or changing focus, agree on the checks and a time with the owner. During that session, use the test command above with `-testPlan Interactive` for XCTest UI automation. Verify Finder launch separately, including robot visibility, dismissal, scrolling, both appearances and quit. Check the Finder environment without relying on the shell's PATH or the agent's credentials. Stop on an unexpected prompt. Record skipped checks as pending and continue other work.

**Optional IDE window.** Prefer the owner's existing sixth macOS Space when a project window is necessary. A Space shares the user's pointer, keyboard, menu bar and system dialogs. It cannot isolate UI tests. Check that the designated Space is available and inactive. Use existing window management only if it can place a new project window there without following it or modifying persistent rules. On a compatible yabai setup, check the label with `yabai -m query --spaces` and use a narrowly scoped one-shot placement rule without the focus prefix. Request background opening with `open -g -a Xcode AgentUsage.xcodeproj`. Verify placement and focus and remove any unused temporary rule. Never move or close the owner's windows. If placement is uncertain or the IDE might show a modal, defer opening until the agreed session. The build has no window-manager dependency.

**Optional Xcode MCP for an external agent.** Apple's [built-in MCP server](https://developer.apple.com/documentation/xcode/giving-external-agents-access-to-xcode) exposes project tools through `xcrun mcpbridge`. Use it for an IDE-only question such as an open project's diagnostics. Prefer normal file edits and CLI builds. Connecting may show alerts. The same interactive limits apply to MCP actions. Keep the CLI path working independently.

1. Only with the owner's approval, select **Xcode → Settings → Intelligence → Model Context Protocol → Allow External Agents to Use Xcode Tools → While Xcode is Open**. Open the intended project in Xcode.
2. Confirm `xcrun --find mcpbridge` works in the agent's environment. A shell-local toolchain override may not reach a GUI app. When launched through Orca, check the selected client's profile and environment there. Set the same developer directory for the server process if needed.
3. Configure only the approved client and preserve existing entries. For [Codex](https://developers.openai.com/codex/mcp/), check `codex mcp list` and use `codex mcp add xcode -- xcrun mcpbridge` if the name is free. For [OpenCode](https://opencode.ai/docs/mcp-servers/), check `opencode mcp list` and `opencode mcp add --help`. Its local server command is also `xcrun mcpbridge`. OpenCode 2.5.1 writes project configuration by default. Keep personal settings out of the public branch. Do not enable a global server without explicit permission.
4. Verify the active client exposes Xcode tools and can identify only the intended project for this work. A listed configuration alone does not demonstrate a connection. If unavailable, continue with the CLI.
5. To revoke access, remove only the registration created for this purpose, for example `codex mcp remove xcode` in Codex. The owner can disable Xcode access entirely with **Never**. Installation alone grants no permission to enable MCP or change client settings.

**Personal build.** Use Xcode's [Sign to Run Locally](https://developer.apple.com/documentation/technotes/tn3127-inside-code-signing-requirements) for the local configuration. During the agreed installation session, copy the verified bundle to the user's Applications folder and launch via Finder. Local signatures can change identity after rebuilds, so recheck login launch and Keychain permissions. No subscription to Apple's developer program is needed for this path.

**Distribution later.** Use direct download outside the store. [App Sandbox](https://developer.apple.com/documentation/security/app-sandbox) is mandatory for the Mac App Store and would require separate validation of external client execution and local store access. Limit file access to the named sources even outside the sandbox. Never require Full Disk Access as the default remedy.

1. For an authorized release, archive and export from Xcode with a stable bundle ID, Developer ID Application identity, hardened runtime and secure timestamp. Apple's [program fee](https://developer.apple.com/help/account/membership/program-enrollment/) is listed at USD 99 per year or local equivalent. No enrollment, upload or publication in this change.
2. Follow [Apple's packaging](https://developer.apple.com/documentation/xcode/packaging-mac-software-for-distribution) and [notarization workflow](https://developer.apple.com/documentation/security/customizing-the-notarization-workflow). Archive the signed app with `ditto -c -k --keepParent`, submit via `xcrun notarytool` using a Keychain profile, wait for Accepted and review the log. Staple and validate the app, then create the final ZIP. The ticket goes on the app.
3. Compute SHA-256 after repacking. Validate the downloaded artifact, signature, stapled ticket and `syspolicy_check distribution`, then test Finder launch on a clean Mac offline, preserving quarantine. Stop on any failure.
4. Proposed channel is a versioned ZIP with checksum, changelog, licenses and minimum OS on [GitHub Releases](https://docs.github.com/en/repositories/releasing-projects-on-github/about-releases). Later add a [Homebrew cask](https://docs.brew.sh/Cask-Cookbook) in a dedicated tap pointing to that same archive and checksum. Manual replacement suffices for personal use. No custom updater, privileged package or promise of inclusion in the official catalog.

### 6. Review and merge

The **architect and sole reviewer** is the Codex session maintaining this design. It owns the planning PR, resolves design questions, records findings and decisions and performs authorized merges. The **developer** implements one assigned outcome from the [delivery plan](tasks.md#pull-request-plan) at a time, verifies the result and returns it to the architect. Review, approval and merge are never assigned to the developer. Follow the [repository workflow](../../../AGENTS.md#pull-requests). The owner relays requests between sessions. A GitHub event alone does not start a review.

| Trigger | Who acts | Action |
| --- | --- | --- |
| Preparing the plan | Architect | Reconcile the proposal, specs, design and tasks. Record corrections and self-verification in OpenSpec. Keep the planning PR in the owner's requested state. |
| A developer reports a concern | Developer → architect | Supply the observed revision, scenario and evidence. The architect checks the current revision, records a disposition and updates affected contracts. The developer has no review or merge duties. |
| Before implementation | Developer | Check the local build environment in section 5 and report blockers. Leave the planning draft unchanged. Wait for the architect's assignment before creating the implementation branch. |
| Starting an assigned slice | Developer | Branch from current main. Push the first meaningful commit and open a draft PR immediately. Continue work in that PR. |
| A contract, account boundary or design choice needs to change | Developer → architect | Send the PR, scenario, concrete conflict, options and recommendation before the dependent edit. Record the decision here and update affected scenarios. |
| Scope is complete or fixes are ready | Developer → reviewer | Mark ready, freeze the branch and send the URL, base and head SHAs, task IDs, test evidence, per-commit line counts, limitations and any unresolved questions. |
| A review finds a defect or missing evidence | Reviewer → developer | Record findings in the [review log](tasks.md#review-log), post a concise decision with the reviewed SHA and return the same PR to draft. The developer references finding IDs in the response and supplies the new SHA and results. |
| Review is clear | Reviewer | Record approval, recheck the final revision and merge context, then merge into main. Confirm the result on GitHub before assigning the next slice. |

Review the whole change against the base, including tests and the acceptance scenarios. Sum additions and deletions for **each** authored commit. Exactly 500 lines is allowed. Reject unrelated changes even below the limit. No automated gate or server-side protection is assumed.

Record each round as a focused OpenSpec-only commit on the PR branch during the handoff. The log names the revision that was reviewed. A commit cannot contain its own hash. Verify that only the review note changed, rerun affected checks and put the reviewed SHA and the resulting final head SHA in the PR decision. Any other change to the head or relevant base invalidates the decision until rechecked. Do not mix fixes into a review note.

GitHub prevents authors from approving their own PRs. With one login the architect reviews the developer's implementation in a separate session and records the project decision and SHA in OpenSpec and the PR. The architect's check of an architect-authored plan is self-verification. Neither action supplies a formal GitHub approval. Apply all actual repository requirements independently.

Before merging, verify the PR is ready, all blocking findings are closed, applicable local checks have evidence and all required remote checks and approvals are current. Distinguish no configured checks from a successful run. Stop on unknown, missing, pending or failed required checks. Never bypass protections.

Use the reviewed final head as the merge precondition with `gh pr merge NUMBER --match-head-commit SHA` and an explicit merge method. Use `--merge` only if the resulting first-parent diff also fits the limit. For a larger PR with a current base and compliant individual commits, use [GitHub Rebase and merge](https://docs.github.com/en/pull-requests/reference/pull-request-merges) (`--rebase`) when authorized. This creates new commit IDs on main. Verify the resulting tree against the reviewed tree and record the actual resulting SHA. If that method is unavailable or lacks authorization, stop before merging. Do not squash into a large commit or rewrite a published branch.

Confirm the merged state and target before handing off further work. Finish every review with one short Russian handoff naming either the corrections and retest or the next approved task IDs. If blocked, state what evidence is missing.

## Risks / Trade-offs

- Changing vendor formats → keep versioned fixtures and named compatibility errors. Shipped code is evidence for one version. A successful live reading still needs verification on a compatible connected account.
- Huge archives and concurrently written logs → stream records and publish bounded progress. Measure first run separately from warm refresh. Treat partial reads as incomplete.
- Mirrored history or missing provenance → reconcile stable identities and expose uncertain overlap. A changed filename alone cannot establish a new response.
- A provider library can change its logging, account or network behavior → pin, audit the dependency graph and rerun the isolation tests on upgrades. Preserve copyright and license notices for distributed code and assets.

## Migration Plan

Ship the local history and panel first, then activate verified quota connections individually. No migration of Omarchy data or modification of Orca is required. Quit before replacing the bundle. Keep the prior verified version for rollback, preserve unknown preference keys and rebuild incompatible caches. For removal, disable login launch, disconnect accounts and remove only the app and its own preferences and cache.
