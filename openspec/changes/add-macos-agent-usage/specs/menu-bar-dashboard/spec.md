# Spec Delta

## Purpose

Give Mac users one place to compare account limits with the model activity recorded on this computer.

## ADDED Requirements

### Requirement: Robot in the menu bar
While running, the app SHALL show one icon-only menu bar item with the reference robot silhouette, a round antenna and smiling eyes. It SHALL open a native panel anchored to the item without a permanent Dock icon or a separate main window.

#### Scenario: Open and dismiss
- **WHEN** a user clicks the robot
- **THEN** the panel opens on the same display without waiting for source reads
- **AND** Escape, a click outside or a second click dismisses it while the app stays available

#### Scenario: Change appearance
- **WHEN** the menu bar changes from dark to light
- **THEN** the white robot adapts to a contrasting system tint and stays recognizable at normal and Retina scale without installing a font

### Requirement: Battery-style presentation
The dashboard SHALL follow the visual hierarchy of the macOS Battery panel. It SHALL use one native surface, system typography, secondary labels, thin inset separators, aligned numeric columns and compact progress indicators. The order SHALL be session summary, account limits, local token periods, model detail and footer actions.

#### Scenario: Compare connected providers
- **WHEN** a user opens the panel with several active subscriptions
- **THEN** provider names share a leading edge and have greater emphasis than plan labels
- **AND** percentages used and reset countdowns align across providers at standard width
- **AND** Settings and Quit appear below the last divider

#### Scenario: Change system appearance while open
- **WHEN** the user changes appearance, accent, contrast or transparency preferences
- **THEN** the panel uses the corresponding system surface, text and control styles without losing selection
- **AND** limits, missing readings and the selected period remain distinguishable without relying on color alone

### Requirement: At-a-glance summary
The panel SHALL show today's local session count, a distinct account limits section, token totals for This Mac, and controls for refresh, settings and quit. Only detected or explicitly configured sources SHALL appear in the summary.

#### Scenario: Several subscriptions
- **WHEN** a provider reports a plan and two windows
- **THEN** its row shows its name, plan and two labelled used-amount meters with reset times
- **AND** a missing plan for another provider leaves that name visible without an invented tier

#### Scenario: First launch and empty history
- **WHEN** no supported data store is found
- **THEN** the panel explains where to select a local source and keeps Settings and Quit available
- **AND** when a readable store has no recorded activity today the panel shows zero sessions and an empty Today breakdown

### Requirement: Interactive token breakdown
The app SHALL show selectable Today, 7 days, 30 days and All time totals. Today SHALL be selected on first open. Selection SHALL show the local date span, model, agent, request count and tokens per row, plus exact totals and a brief definition of a request.

#### Scenario: Inspect a period
- **WHEN** a user selects 7 days
- **THEN** all four totals remain visible and the selected period is marked
- **AND** rows appear by descending tokens with stable ties by agent then model
- **AND** the detail totals use full integer precision even when the summary uses K, M or B

#### Scenario: Select the full retained history
- **WHEN** the panel has room for three columns at the user's text size
- **THEN** Today, 7 days and 30 days appear side by side with their totals, followed by a full-width All time control
- **AND** selecting All time marks only that control and updates the date range, model rows and totals without changing the displayed account limits

#### Scenario: Refresh with a selection
- **WHEN** the selected period is All time and only one provider refreshes successfully
- **THEN** the selection stays in place, the failing source has a named status and the working data remains visible
- **AND** changing periods requires no network request or rescan

### Requirement: Accessible layout
The app SHALL respect system appearance, fonts, accent, contrast and reduced motion. All actions and unabridged values SHALL be accessible by keyboard and VoiceOver, including meter state, selection, stale data and errors.

#### Scenario: Short display or large text
- **WHEN** six providers, long model names and many rows exceed the visible area
- **THEN** the panel fits the display, scrolls to every control and exposes complete labels and values without overlap
- **AND** narrow rows can wrap while keeping each window, value and reset time associated
- **AND** keyboard users can select a period, refresh, open settings and quit with visible focus

### Requirement: User-controlled lifecycle
Settings SHALL allow users to enable individual sources, select local paths, control online limits independently and choose launch at login. Login launch SHALL default to off and reflect the operating system's actual approval state.

#### Scenario: Login launch needs system approval
- **WHEN** macOS requires approval for login launch
- **THEN** Settings shows the pending state and how to review it in System Settings
- **AND** disabling login launch removes the app's request without affecting other login items

#### Scenario: Quit
- **WHEN** the user chooses Quit during a refresh
- **THEN** the app cancels its own work, removes the robot and leaves running agent sessions alone
