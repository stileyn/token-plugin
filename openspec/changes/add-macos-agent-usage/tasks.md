# Tasks

## Pull request plan

The architect owns [PR #1](https://github.com/stileyn/token-plugin/pull/1), including plan checks and corrections. It completes no application tasks. The developer's first assignment is slice A after the architect verifies the merge and hands off the work. The developer never reviews the plan or other PRs. The following labels group work by outcome. Keep tests and documentation with their behavior. Split or combine slices only for a concrete review or dependency reason agreed with the architect.

| Slice | Tasks | Result to review |
| --- | --- | --- |
| A | 1.1–1.4 | Native app builds and opens the robot panel with synthetic data in both appearances. |
| B | 2.1–2.4 | Local totals reconcile and distinguish OpenCode Go from Command Code. |
| C | 2.5–2.7 | Codex archives, Kimi and Claude Code contribute distinct responses. Local header metrics reconcile across all clients. |
| D | 3.1–3.4 | Orca discovery, deduplication and incremental refresh preserve those totals. |
| E | 4.1–4.4 | The accessible panel rotates activity summaries and shows the model breakdown for the clicked period. |
| F | 5.1–5.2 | Independent quota lifecycle and opt-in Codex and OpenCode Go readings work. |
| G | 5.3–5.4 | Kimi and Command Code use the verified reader boundary and credentials. |
| H | 5.5–5.6 | Claude Code and GLM complete the provider set with cross-provider verification. |
| I | 6.1–6.4 | Personal Release build, rollback, removal and end-to-end checks are reproducible. |

Use the [review process](design.md#6-review-and-merge) for every slice. Open only the next assigned draft. One PR may contain several purposeful commits. Keep each commit within 500 added plus deleted lines.

Follow [background development](specs/macos-distribution/spec.md#requirement-background-development) throughout. Edit files and run CLI checks without taking over the desktop. Agree with the owner before interactive work, including UI automation, Finder launches and live menu measurements. Group these checks by slice. Report background and interactive evidence separately. Keep incomplete checks open.

## 1. Mac application and build

- [ ] 1.1 Run the toolchain checks in design section 5 from the agent shell. Confirm full Xcode, macOS SDK, Swift and arm64 deployment target compatibility. Create the native app project and shared scheme. Separate hostless tests in the default Background plan from hosted and UI tests in Interactive. Verify scheme discovery, both test plans and their target membership. With the IDE closed and MCP disabled, build and run the Background tests from a clean checkout. Confirm no app launch, prompt, Space or focus change.
- [ ] 1.2 Configure native strict compiler, concurrency, formatting, lint, configuration and security checks for the introduced files. Verify and pin supported tool versions including yamllint, Taplo and Gitleaks in the project toolchain. Replace the temporary version arguments in the [planning commands](../../../AGENTS.md#planning-checks) with the project pins. Reproduce the checks in a fresh checkout without global tool selections, record versions and verify warnings fail locally. Record uncovered tools and databases.
- [ ] 1.3 Add the licensed robot template and menu bar window. Check bundled notices in the background. During the agreed interactive session, run the Interactive tests and check Finder launch, appearance, dismissal, focus and quit without a Dock icon, external font or main window.
- [ ] 1.4 Build the panel against a synthetic snapshot using design section 2. Compare both appearances against Battery. Verify the two-line Agents header with all six example phrases, stable layout, dividers, aligned meters, selectable periods and an accessible zero-usage row. Time opening from the real menu bar item with a delayed test reader. Keep fixtures out of production.

## 2. Local accounting

- [ ] 2.1 Define response identity and counter semantics using synthetic fixtures. Verify the two 120-token examples, tool replies, compaction, subagents, invalid counters and sums beyond 32 bits.
- [ ] 2.2 Implement session and period aggregation. Test midnight, time zone changes, daylight saving, missing dates, no activity, ordered ties and the 4,125-request synthetic total. Document the difference between sessions, prompts and recorded replies.
- [ ] 2.3 Read OpenCode SQLite in read-only mode. Exercise legacy, v2, mixed, forked, busy, corrupt and live WAL fixtures. Verify no source table changes, no duplicated messages and no session-rollup inflation.
- [ ] 2.4 Map service IDs independently of model names. Verify Command Code through OpenCode with no separate CLI, one session using two providers for the same model, GLM and Kimi routes, and an editable custom alias. Document where to select a nonstandard database.
- [ ] 2.5 Verify and pin the supported upstream Zstandard package. Implement streaming Codex history with bounded records. Test archive-only first run, overlapping siblings, model changes, replay, mixed legacy counters and damaged archives. Confirm no transcript is expanded to disk.
- [ ] 2.6 Add Kimi Code and Claude Code local readers. Test main and child logs, real compaction usage, aggregate exclusions, fork copies, repeated streaming updates, missing usage and unknown versions. Document supported formats and partial coverage.
- [ ] 2.7 Derive the six summary metrics from local snapshots. Verify each reader's prompt metadata or explicitly mark it unavailable. Test repeated prompt text, multiple replies per prompt, automatic events, copied histories, tied rankings, all-time versus seven-day leaders, midnight and partial coverage. Verify no prompt content reaches cache or logs.

## 3. Orca and refresh behavior

- [ ] 3.1 Discover standard and Orca-specific local stores using the installed version's path conventions. Test an isolated OpenCode profile, a linked Codex home, a legacy runtime copy and a denied directory. Reject paths outside approved local roots and exclude remote indexes.
- [ ] 3.2 Reconcile copies across Chat UI, terminal and direct launches. Test two inherited responses plus one new response, equal independent counts and ambiguous provenance. Document the local-only boundary and how to add a custom home.
- [ ] 3.3 Add a versioned disposable cache and one refresh owner. Test append, partial lines, replacement, deletion, failed enumeration, invalidation, wake, cancellation and source removal during a scan. Compare warm totals with a clean read and check logs and cache for synthetic sensitive strings.
- [ ] 3.4 Implement the reference workload from design section 3. Measure cold import and unchanged warm refresh against the local usage spec. Verify exact totals and zero warm decompressions. Record the build, machine class, fixture sizes, all samples and pass or failure against each limit.

## 4. Native panel and settings

- [ ] 4.1 Connect account and Mac sections, period selectors and the model table to snapshots. Verify the panel opens before import completes. Click the label, value and padding of each of the four periods and repeat by keyboard. Confirm date range, models, routes, request counts and compact and exact totals update in place without disk or network refresh. Test the 240 → 720 → 240 example, preserved selection, loading, empty, partial, denied, stale and offline states.
- [ ] 4.2 Implement source controls, independent online toggles and optional login launch. Test login approval pending, disabled and enabled states in isolation. Verify quit cancels owned work only. Document first-run and recovery steps.
- [ ] 4.3 Compare the running menu bar panel against the design study at standard and Retina scales in light and dark modes with synthetic data. Record visual evidence or specific untested configurations. Check tint, increased contrast, reduced transparency and motion, large text, narrow screens and long lists. Verify focus, accessible labels, exact values, scroll reachability, keyboard and VoiceOver navigation. Repeat the cached opening measurement on the reference workload and report p95 against the dashboard limit.
- [ ] 4.4 Connect the rotating header. Advance a controlled clock through the six phrases and wraparound. Test the 2.8-second cadence, 150/200 ms fades, zero or one eligible phrase, refresh during transition, removal, dismissal and reopen, Reduce Motion and VoiceOver. Verify no I/O or change to focus, selected period, model table or account limits on a tick.

## 5. Account limits

- [ ] 5.1 Implement per-connection freshness, opt-in and cancellation with a controlled clock. Test immediately before, at and after reset, including wake, late pre-reset replies, timeout, backoff, partial omission, replacement and confirmed absence. Verify awaiting refresh hides old values. Cover zero, blocked and missing windows, unit conversions, identity changes and concurrent refreshes. Confirm history-only mode starts no quota process or network request.
- [ ] 5.2 Integrate Codex app-server and the experimental OpenCode Go query using trusted binaries. Test synthetic subprocess output, missing clients, timeout, malformed frames, multiple buckets, workspace mismatch and three Go windows. Document service startup and manual checks.
- [ ] 5.3 Evaluate each reader against design section 4 with an isolated transport. Verify release APIs, connection-scoped state, missing-field handling, licenses, clean build, restricted destinations, cancellation, redirects, response bounds and sanitized errors. Document the evidence and pin accepted dependencies. Exclude the unmodified 0.87.0 Command Code fetcher.
- [ ] 5.4 Add Kimi and Command Code connections with optional Keychain storage. Test synthetic monthly pools, plan caps, credit-only accounts, ineligible plans, wrong region, rejected keys and no fallback credentials. Test disable, removal and account switch followed by same-key reconnect in one process. Fail the second subscription lookup with fresh credits and a late old response. Assert no old plan, allowance or date. Compare missing, malformed and zero usage. Document Studio and both Go plans.
- [ ] 5.5 Add Claude's opt-in status-line input and Z.ai quota support. Document the accepted local fields and setup preserving existing settings. Test absent windows, stale snapshots, regional selection and separate tool quotas. Verify context percentages never appear as rate limits.
- [ ] 5.6 Compare each enabled reading against the matching provider dashboard only with authorized test access. Record version and supported windows without secrets. Mark unavailable checks unverified and keep the documented manual fallback.

## 6. Personal delivery and release documentation

- [ ] 6.1 Reproduce the local Release build from a clean checkout with the CLI in design section 5. Verify the signature, deployment target, packaged resources and Finder launch from a user Applications directory with no external runtimes, running IDE or MCP server. Check that the design references and fixtures are absent from the bundle.
- [ ] 6.2 Document and exercise replacement, rollback and removal against an isolated profile. Verify compatible settings survive, incompatible caches rebuild and agent stores remain unchanged.
- [ ] 6.3 Write the optional direct-distribution checklist. Verify it rejects missing signatures, pending notarization, unstapled artifacts, wrong checksums and failed clean-machine checks. Include final ZIP and Homebrew tap instructions. Keep real publishing outside this change.
- [ ] 6.4 Run all applicable local checks and a combined Orca → OpenCode → Command Code fixture alongside Codex and Kimi. Verify one count per response before and after restart, account isolation and no cross-device imports. Record actual results separately from untested external release steps.

## Review log

The architect records every review here, including clean reviews. Label checks on the architect's own plan as self-verification. Append one entry per round and retain earlier outcomes. Link the entry in the GitHub decision. Keep review notes outside the implementation checkboxes. Use synthetic or redacted evidence in this public log.

- Identify the PR, round, date, reviewer role, base SHA, reviewed head SHA, task IDs and decision (changes requested, blocked or approved).
- Record the largest commit and its added plus deleted line count, checks and results, missing evidence and unresolved risks.
- Give each finding a stable ID such as `PR2-R1-F1`, severity, file and line, scenario, consequence, expected correction and verification. Explicitly state when there are no findings.
- On re-review, link each previous ID to the fix SHA, evidence and disposition. Reopen unresolved findings. Record architectural decisions in the design and contract changes in the affected spec.
- Close with one short developer handoff. After merge, put the verified merge SHA and next assignment in the PR and relay them to the owner.

### PR 1 · Plan corrections · 2026-12-16

Architect self-verification, round 1. Base `0b9a1758d74e3d688f5b660618ee99519a98aac8`, checked plan `0f6a733ede6129a1913d29eecc70cc143707d0d7`. Keep the PR in draft. No approval, merge or implementation assignment.

- **PR1-R1-F1 · Workflow, resolved in 51903ec.** The previous handoff and design section 6 could route the planning PR to the developer for review. The architect owns that check and all implementation reviews. Verified matching responsibilities in the design, repository instructions and PR template.
- **PR1-R1-F2 · Behavior, resolved in 0f6a733.** A fixed session count in design section 2 omitted the reference panel's rotation. Verified the six metrics, their order, time windows and transitions against the reference panel and collector. Tasks 1.4, 2.7 and 4.4 cover implementation and tests.
- **Period selection · Clarified in 0f6a733.** The interactive breakdown already covered all four periods. The dashboard scenarios and task 4.1 now specify the full click area and in-place model and token details.
- Strict OpenSpec validation and whitespace checks passed. Largest commit was `d623479` with 402 changed lines. All 29 implementation tasks remain open. No UI or application tests have run.
- **Developer handoff.** No review or implementation requested. Wait for the architect's assignment after merge.

### PR 1 round 2

2026-12-16 · Architect assessment of developer observations and self-verification of the revised plan. The observations covered `01d1633`. Rechecked against `9a46b4d04c453cd1504e3204a78fce00addd29fc` on base `0b9a1758d74e3d688f5b660618ee99519a98aac8`. Verified corrections through `63ba721eacce68348cf8d942ea55475d2ac33a7e`. All four observations are valid. Keep this planning PR in draft. No formal approval or merge.

Locations below refer to the rechecked revision. IDs belong to this round to preserve the earlier log.

| ID and severity | Scenario and consequence | Decision and verification |
| --- | --- | --- |
| PR1-R2-F1 · High | `design.md:130` dropped a window on wake, making an expired limit look unsupported. | Corrected in `a406687`. Keep the pending identity without expired values. Task 5.1 tests the reset boundary, backoff, late results, replacement and confirmed absence. |
| PR1-R2-F2 · High | `design.md:35,137` proposed a reader that could restore an old plan after same-key reconnection. | Confirmed from tagged 0.87.0 source. `a406687` excludes that path. Tasks 5.3–5.4 verify isolation on disable, removal and identity changes with a failed second lookup. |
| PR1-R2-F3 · Medium | `design.md:13` and `tasks.md:43` allowed a slow panel to pass by reporting any duration. | `fe03060` defines a synthetic reference workload, timing boundaries and acceptance targets. Tasks 1.4, 3.4 and 4.3 require real measurements. |
| PR1-R2-F4 · Medium | `mise.toml:1-3` lacked selections for three tools. Plain yamllint and Taplo shims failed locally. | `63ba721` documents explicit versioned commands and limits earlier claims to local results. Task 1.2 owns project pins and fresh-checkout verification. |
| PR1-R2-F5 · High | Additional finding at `design.md:137`. Missing usage could display a false 0% through the proposed decoder. | `a406687` requires separate unknown and verified-zero states. Task 5.4 covers malformed, absent and explicit zero values. |

Strict OpenSpec validation, strict YAML lint, Taplo checks, Gitleaks and whitespace checks passed locally. Largest commit was `d623479` with 402 changed lines. No remote checks reported. No app, integration, performance or fresh-machine tests ran. All 29 application tasks remain open. The two round 1 findings remain resolved.

**Developer handoff.** Check the Xcode environment only while the plan is in draft. Return missing prerequisites to the architect. Start tasks 1.1–1.4 from main after the verified merge and assignment.

### PR 1 round 3

2026-12-16 · Architect self-verification of `1e263facb50da041db36e6551a4f9a2ba3c1fdf4` on base `0b9a1758d74e3d688f5b660618ee99519a98aac8`. Keep the planning PR in draft. No formal approval or merge.

**PR1-R3-F1 · High · Corrected in the plan.** In `89322d7`, `design.md:189–195` could run UI tests and open the product while the owner was working. Section 5 now separates the default Background plan from Interactive checks, including explicit coordination before a launch. A separate Space does not isolate input. Tasks 1.1 and 1.3 require evidence for both paths.

**Local toolchain evidence.** With the IDE closed, Xcode 27.3 (27C47), Swift 6.4.4 and macOS SDK 27.3 passed the section 5 preflight with a shell-local developer directory. A temporary Swift 6 library linked AppKit and SwiftUI for arm64 with a macOS 14 minimum. In a separate disposable directory, the native CLI created an empty project and target and `xcodebuild -list` discovered them. The system developer selection was preserved. The MCP bridge was found, with no server registration or connection test.

Strict OpenSpec, YAML, TOML, Gitleaks and whitespace checks passed locally. No remote checks reported. No app, shared test plans, UI tests or live account checks exist in this planning PR. All 29 implementation tasks remain open.

**Developer handoff.** Repeat only the shell preflight in the actual client. Leave the IDE closed. Wait for the verified merge and architect assignment before starting tasks 1.1–1.4.

### PR 1 round 4

2026-12-16 · Architect review of the developer's local preflight report for task 1.1 at `673cbcddc76f06734963006fbeb13171bb696fe1` on base `0b9a1758d74e3d688f5b660618ee99519a98aac8`. The developer submitted evidence in the working tree. There was no implementation commit or new PR.

#### Developer preflight · 2026-12-16

- Repeated the design section 5 shell preflight with `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer`. The resolved executable was `/Applications/Xcode.app/Contents/Developer/usr/bin/xcodebuild`. The system selection remained `/Library/Developer/CommandLineTools`.
- Xcode 27.3 (27C47), macOS SDK 27.3 and Apple Swift 6.4.4 responded successfully on arm64. License and first-launch checks both exited zero.
- `xcrun xcodeproj help` listed the expected project editing commands. No `AgentUsage.xcodeproj` existed. No IDE, application, test, UI or MCP was opened or operated, and no system setting changed.
- Task 1.1 remains open. Project creation, builds, tests and interactive checks were not attempted. Wait for the verified merge and architect assignment before starting tasks 1.1–1.4.

#### Architect decision

**Preflight accepted. No findings.** I repeated the section 5 checks with Xcode closed. The selected tools, versions, architecture and exit codes matched the report. The system developer directory was unchanged after the shell exited. The compiler's host target does not verify the app's macOS 14 deployment target. Task 1.1 still requires the project, shared scheme, separate plans, build and background test evidence.

PR1-R3-F1 remains resolved in the plan by `1e263fa`. No interactive checks ran. Local strict OpenSpec, YAML, TOML, Gitleaks and whitespace checks passed. The largest commit remains `d623479` at 402 changed lines. No remote checks reported. Keep PR 1 in draft. This decision covers only the developer's preflight and grants no approval or merge of the architect's plan.

**Developer handoff.** No corrections or repeat preflight needed on the same setup. Wait for the architect to confirm the merge and assign tasks 1.1–1.4.
