# Development

## Toolchain

The verified baseline is Xcode 27.3 (27C47), Apple Swift 6.4.4 and macOS SDK 27.3. The app uses Swift 6 language mode, arm64 and a macOS 14 deployment target. The app links the official `libzstd` SwiftPM product at exact version 1.6.0; the committed `Package.resolved` pins revision `916e8e70b33317d469a41ee837e47317807815c8`. Its upstream BSD notice is bundled. No external decompression process or runtime is needed. Local builds use Sign to Run Locally.

Set the developer directory for the shell when the system selection points to Command Line Tools. Use the installed Xcode's actual path:

```sh
export DEVELOPER_DIR="/Applications/Xcode.app/Contents/Developer"
mise install
```

Do not change the system developer selection. No IDE, simulator, paid membership or Xcode MCP connection is needed for background work.

## Background checks

`Background` is the default shared test plan. It contains only hostless tests, using Swift Testing and XCTest. `Interactive` contains the UI test target and must not run during routine development.

```sh
mise run check
```

The aggregate runs strict yamllint, Taplo, Swift format, SwiftLint lint and analyzer rules, a clean Background build and test, UI test target compilation without launching it, a Release build, codesign verification, Gitleaks and whitespace checks. SwiftLint analyzer input is written to the ignored `build/xcodebuild.log` by a clean build. `git diff --check` covers the current working-tree diff. Validate private planning material separately on the owner's Mac. Follow the [publication checks](../AGENTS.md#privacy-and-publication) before committing, pushing or posting evidence.

Run `mise exec -- swift format format --in-place --recursive AgentUsage AgentUsageTests AgentUsageUITests Fixtures` to apply the pinned Xcode formatter before checking it. Compiler warnings, Swift format findings, SwiftLint warnings and yamllint warnings fail their checks.

SwiftLint enables all lint and analyzer rules except eleven narrowly scoped conflicts recorded here. `trailing_comma` conflicts with the selected formatter's multiline collection style. The fixed synthetic fixture files in `Fixtures/` and `AgentUsageUITests/Fixtures/` have a nested exception only for `no_magic_numbers`, because their literal values are intentional test inputs. All owned Swift files are covered by strict lint and the strict analyzer. Separate Background and Interactive DerivedData directories preserve both clean compiler logs for analysis. `missing_docs` requires explanatory source documentation, which conflicts with the project's self-documenting-code policy; bundled legal notices remain mandatory. `contrasted_opening_brace` conflicts with the formatter's SwiftUI layout. Explicit ACLs and inferred local types add no boundary information in these internal app and test targets. `one_declaration_per_file` would split cohesive value contracts, while `sorted_enum_cases` conflicts with the user-facing period order. `prefer_nimble` would add an unapproved second test framework alongside Swift Testing and XCTest, and `required_deinit` does not apply to the tests' stateless XCTest classes. The analyzer's `explicit_self` rule directly conflicts with lint's `redundant_self`; keep the analyzer's explicit access and disable only `redundant_self`. No baseline or source suppression is used. YAML lint skips only generated `build/` output and deliberately leaves alphabetical key ordering disabled because the owning schemas define meaningful key order.

Panel sizing uses one 24 pt project allowance for native popover chrome after clamping the anchor to the usable display area. The allowance is not a device-specific correction and remains subject to real-display verification.

Do not launch the app, run the Interactive plan, operate Finder or trigger permission prompts without an agreed interactive session.

The popover keeps native transient behavior. While it is shown, a scoped AppKit global mouse-down monitor dismisses it after a click in another application, including when Agent Usage is already inactive. It ignores event contents and observes no global keyboard or movement events. The existing local monitor returns same-app outside clicks unchanged, excluding the robot, panel and child windows. Close and teardown remove the global monitor; stale callbacks cannot close a reopened panel. If AppKit refuses registration, native transient behavior and local and explicit dismissal remain available without retries or additional permissions. Hostless tests inject callbacks and construct unposted events; physical delivery remains an Interactive check.

The three outside-delivery UI methods report overview, This Mac and All devices independently. Only their test-owned Debug launch opts into `AGENT_USAGE_TEST_SETTINGS_PLACEMENT=opposite-anchor`. It positions the newly created Settings window inside the actual usable screen frame, opposite the robot and disjoint from the open popover, without saving a position. Ordinary Debug and Release Settings windows still center normally. The driver binds the expected Debug bundle and process before input, checks destination containment, separation and close-button hittability, and skips that surface with bounded diagnostics if no safe target exists. This setup compiles in the Background gate; live delivery requires a separately agreed Interactive run.


The cold AppKit status-item path cannot obtain SwiftUI's view-scoped `OpenSettingsAction` before a panel exists. The robot, footer and native app-settings command therefore share one `SettingsWindowController` around the existing `SettingsView`; presentation state is not stored in `DashboardModel`, and repeated commands focus the same window instead of registering a second owner.

`AssistedProcessOwnershipTests` and `OpeningExactCountObservationTests` use hostless XCTest because Swift Testing peer-macro expansion reproducibly crashed the selected SourceKit/SwiftLint analyzer during `TypeCheckPrimaryFileRequest` and `ExpandPeerMacroRequest`. `OpeningMountedControlTests` covers the production `PeriodButton` exact-count observer, count removal and recovery, and probe dismissal and reopening on one offscreen host. `OpeningExactCountObservationTests` exercises successful probe samples at deterministic screen heights, stale observations and rapid dismissal and presentation. `OpeningProbeEligibilityTests` verifies window-source read counts, ownership validation and reported occlusion reasons through the probe. These suites remain fully compiled, tested, linted and analyzed; no exclusion or suppression is used.

## Tool pins and security coverage

The project pins SwiftLint 0.65.1, yamllint 1.38.0, Taplo 0.10.0 and Gitleaks 8.30.1 in `mise.toml`. Swift format 6.4.4 comes from the verified Xcode toolchain. `mise audit --no-global --json` queried OSV for every selected tool on 2026-12-20 and returned no unchecked tools.

OSV reports CVE-2026-124039 for Gitleaks through 8.30.1. The issue affects world-readable files created through `--report-path`; no fixed version was available when checked. Project commands do not use report files, so the affected path is not exercised. Keep the audit as a separate visible command rather than treating it as passing:

```sh
mise audit --no-global --json
```

Xcode 27.3's metadata processor reports `Metadata extraction skipped, no AppIntents.framework dependency found` for the app and test targets. This is an Xcode diagnostic, not a source warning or a passing metadata extraction. The project has no App Intents integration and does not add a framework merely to suppress it; no supported repo-local suppression was found in the selected toolchain.

No remote CI checks or branch protection are configured. No vulnerability database for Xcode itself was available through `mise audit`; Apple toolchain verification is limited to the recorded version, SDK and native build results.

The OpenCode, Codex and Kimi Code accounting backends compile in the app and hostless test targets.
Their synthetic SQLite and local-record fixtures remain test-only. All maintained
Swift files stay in normal formatting, lint and strict analysis. See
[local setup and accounting](local-history.md).

Ordinary Debug builds use the selected local source, with no sample fallback.
An explicit synthetic preview requires `AGENT_USAGE_SYNTHETIC_PREVIEW=1`; the
Interactive driver sets this only for its synthetic tests. That mode never creates
the real source coordinator or reads the saved source choice. The SwiftUI preview
also injects its synthetic snapshot explicitly. Release has no synthetic mode.
Native file selection, Finder launch, personal data and desktop interactions require
a separately agreed session; background evidence does not certify those checks.

The local-history integration and lifecycle cases use the existing hostless XCTest
framework. On the pinned toolchain, SourceKit's compiler-plugin cache crashes while
SwiftLint expands their Swift Testing macros. The XCTest cases retain the same
assertions, async operations, cancellation and cleanup, with a shared one-minute
wait budget per scenario. No source file or analyzer rule is excluded.

## Account limits

Ordinary builds start without account connections. Consent is off by default and independent
of local history and usage reports. Settings can explicitly connect supported Codex and
OpenCode Go native clients, or enter an explicit Kimi Code or Command Code API connection.
See [CLI setup, trust and access boundaries](cli-limits.md) and
[explicit API limits](provider-limits.md). No account discovery, automatic credential lookup
or third-party quota reader dependency is included. API-key compatibility and native Keychain
availability remain unverified by the synthetic checks.

Settings → Subscriptions lists each configured or previously hidden local layout entry and
explains that a hidden subscription pauses both quota checks and usage reports. Choose
Show in panel to restore it in its saved position. If every subscription is hidden,
Account limits shows “All subscriptions hidden” with a Manage subscriptions action.
Layout preferences store only opaque local block IDs and hidden membership, separate
from the usage cache; no account IDs, plans, readings or credentials are stored there.
A visible layout entry without an active session shows Connection required and starts no
work. Session-only connections stay unconnected after relaunch until explicit setup or
saved-key reconnect; layout visibility never grants consent or enables an account.
Local history and the selected token period are unaffected by layout changes.

Configured connections have independent checks, retry deadlines and last-success times.
Timeout retires publication immediately while a noncooperative read drains without an
overlapping retry. Hiding, disabling or disconnecting invalidates old results. Reconnection
uses a new lifetime. Expired windows show Awaiting refresh until a qualified post-reset
reading confirms new values or absence. Missing usage remains unavailable. Percentages
retain precision and overage, and only the visual fill is clamped. Exhaustion requires an
explicit provider block.

Refresh, opening, visible freshness and wake share existing lifecycle entry points.
History and quota checks proceed independently. Overview and All devices use the same
limit snapshot without contributing quotas to token totals. Navigation and disclosure do
not fetch data. Setup publishes its first verified reading without a duplicate check.

The selected executable, direct-client binding and CLI consent are session-only. They
are neither written nor restored in defaults, including after disable and re-enable.
The reusable owner can restore explicitly trusted non-CLI configured lifetimes and their
visibility before scheduling checks. Initially hidden connections do not dispatch.

Hostless tests use isolated defaults, synthetic transports, gated replies and controlled
time. A signed native QuotaClientFixture tool supplies bounded pipe and subprocess cases.
It is a test dependency, never app source or a bundled runtime. QuotaValues and both CLI
adapters compile in the app and hostless test targets. All maintained Swift files remain
in normal lint and strict analysis with real compiler evidence.

Coordinator teardown uses native isolated deinit to cancel its tasks without publishing
state. The selected compiler supports the macOS 14 deployment target with its MainActor
back-deployment path. Build and link evidence do not certify execution on an older OS.
Live-client, desktop and physical accessibility checks remain separately pending.
