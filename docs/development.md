# Development

## Toolchain

The verified baseline is Xcode 27.3 (27C47), Apple Swift 6.4.4 and macOS SDK 27.3. The app uses Swift 6 language mode, arm64 and a macOS 14 deployment target. It has no third-party application packages. Local builds use Sign to Run Locally.

Set the developer directory for the shell when the system selection points to Command Line Tools. Use the installed Xcode's actual path:

```sh
export DEVELOPER_DIR="/Applications/Xcode.app/Contents/Developer"
mise install
```

Do not change the system developer selection. No IDE, simulator, paid membership or Xcode MCP connection is needed for background work.

## Background checks

`Background` is the default shared test plan. It contains only hostless Swift Testing tests. `Interactive` contains the UI test target and must not run during routine development.

```sh
mise run check
```

The aggregate runs strict yamllint, Taplo, Swift format, SwiftLint lint and analyzer rules, a clean Background build and test, UI test target compilation without launching it, a Release build, codesign verification, Gitleaks and whitespace checks. SwiftLint analyzer input is written to the ignored `build/xcodebuild.log` by a clean build. `git diff --check` covers the current working-tree diff. Validate private planning material separately on the owner's Mac. Follow the [publication checks](../AGENTS.md#privacy-and-publication) before committing, pushing or posting evidence.

Run `mise exec -- swift format format --in-place --recursive AgentUsage AgentUsageTests AgentUsageUITests` to apply the pinned Xcode formatter before checking it. Compiler warnings, Swift format findings, SwiftLint warnings and yamllint warnings fail their checks.

SwiftLint enables all lint and analyzer rules except nine narrowly scoped conflicts recorded here. `contrasted_opening_brace` conflicts with the formatter's SwiftUI layout. Explicit ACLs and inferred local types add no boundary information in these internal app and test targets. `one_declaration_per_file` would split cohesive value contracts, while `sorted_enum_cases` conflicts with the user-facing period order. `prefer_nimble` would add an unapproved second test framework alongside Swift Testing and XCTest, and `required_deinit` does not apply to the tests' stateless XCTest classes. The analyzer's `explicit_self` rule directly conflicts with lint's `redundant_self`; keep the analyzer's explicit access and disable only `redundant_self`. No baseline or source suppression is used. YAML lint skips only generated `build/` output and deliberately leaves alphabetical key ordering disabled because the owning schemas define meaningful key order.

Do not launch the app, run the Interactive plan, operate Finder or trigger permission prompts without an agreed interactive session.

## Tool pins and security coverage

The project pins SwiftLint 0.65.1, yamllint 1.38.0, Taplo 0.10.0 and Gitleaks 8.30.1 in `mise.toml`. Swift format 6.4.4 comes from the verified Xcode toolchain. `mise audit --no-global --json` queried OSV for every selected tool on 2026-12-16 and returned no unchecked tools.

OSV reports CVE-2026-124039 for Gitleaks through 8.30.1. The issue affects world-readable files created through `--report-path`; no fixed version was available when checked. Project commands do not use report files, so the affected path is not exercised. Keep the audit as a separate visible command rather than treating it as passing:

```sh
mise audit --no-global --json
```

No remote CI checks or branch protection are configured. No vulnerability database for Xcode itself was available through `mise audit`; Apple toolchain verification is limited to the recorded version, SDK and native build results.
