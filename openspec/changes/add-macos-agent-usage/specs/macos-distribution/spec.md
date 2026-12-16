# Spec Delta

## Purpose

Let the owner build and install a standalone Mac utility and distinguish personal builds from releases ready to share.

## ADDED Requirements

### Requirement: Background development
With the macOS toolchain initialized, the project SHALL support editing source files, building the app and running noninteractive tests from a shell with the Xcode IDE closed and MCP disabled. A shared scheme SHALL separate background tests from work that can take focus.

#### Scenario: The owner is using another app
- **WHEN** the developer runs the documented background checks from a clean checkout
- **THEN** the default test plan runs only hostless tests with isolated fixtures
- **AND** the build and tests leave the active app, Space, pointer, clipboard and system tool selection alone
- **AND** they launch no product UI, simulator or IDE and require no interaction with the owner's accounts

#### Scenario: A check needs the graphical session
- **WHEN** a check requires a visible launch, user input, approval prompt or UI automation
- **THEN** the developer runs that check only in an explicitly agreed interactive session
- **AND** otherwise reports the outstanding check separately and continues independent background work
- **AND** a passing background run cannot satisfy an outstanding UI requirement

### Requirement: Personal installation
The project SHALL document one repeatable local Release build for Apple silicon on macOS 14 or newer. It SHALL produce a locally signed, versioned app bundle runnable from the user's Applications folder without a paid developer membership, administrator rights or separately installed language runtimes.

#### Scenario: Install from a clean checkout
- **WHEN** a developer follows the documented build with the supported toolchain and pinned dependencies
- **THEN** the resulting bundle launches from Finder and shows the robot with no terminal, Omarchy, Python, Node.js or Homebrew required at runtime
- **AND** missing provider clients affect only their integrations
- **AND** local build instructions do not disable platform protections or upload the app

### Requirement: Safe replacement and removal
The user SHALL be able to quit, replace the bundle, revert to an earlier compatible build and remove app-owned data without modifying agent sessions or subscriptions.

#### Scenario: Roll back with a newer cache
- **WHEN** the earlier build encounters an incompatible cache
- **THEN** it discards or isolates only its own derived data and reconstructs usage from readable local stores
- **AND** it preserves settings it cannot understand and reports any required reauthorization

#### Scenario: Uninstall
- **WHEN** the user follows the documented removal steps
- **THEN** login launch, app-owned connections, local cache, preferences and the app can be removed without deleting client files or signing out of providers

### Requirement: Distribution readiness
Personal builds MUST be identified as local-only. A release offered for direct download SHALL have a valid Developer ID signature, hardened runtime, secure timestamp, accepted Apple notarization, a stapled ticket, version, supported platform list and checksum for the final archive.

#### Scenario: Incomplete signing or verification
- **WHEN** the distribution identity is missing, notarization is pending or any release check fails
- **THEN** the bundle cannot be presented as ready to distribute
- **AND** the local build path remains available independently

#### Scenario: Validate a candidate before sharing
- **WHEN** a release candidate has been downloaded and extracted on a clean supported Mac
- **THEN** the final checksum matches and the app passes signature, ticket and Gatekeeper checks
- **AND** Finder launch works offline without development tools, extra fonts or security overrides
