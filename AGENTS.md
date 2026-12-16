# Agent Usage

This project targets a native SwiftUI menu bar utility for Apple silicon. Keep project documents and PRs in English. Use Russian for the owner's handoff.

## Roles and authority

- The **architect and sole reviewer** is the Codex session maintaining the design. It owns the planning PR, architectural decisions, reviews, OpenSpec findings, acceptance decisions and authorized merges into `main`. It assigns the next slice after verifying the merge.
- The **developer** is a separate implementation session. It builds, tests, documents, opens draft implementation PRs and fixes findings. It verifies its work before handoff. Never assign the developer to review, approve or merge any PR, including the planning PR. The owner relays short handoffs between sessions. Do not start another agent automatically.
- Developer observations are input to the architect. Report the scenario, evidence and consequence directly to the architect. The architect checks them against the current revision, decides which to accept, updates the contracts and writes the review log and PR decision. A developer report cannot block or approve a PR on its own.
- Ask the architect before changing a public contract, privacy boundary, dependency strategy, provider semantics or agreed scope. Include the relevant spec, evidence, options and recommendation. Escalate a blocker when work cannot safely continue. Routine decisions within the plan belong to the developer.
- Project files define responsibilities. They do not grant credentials, permissions or authorization for unrelated external actions.

## Pull requests

1. Start one coherent outcome from current `main`. Make a small, meaningful first commit, such as a contract, fixture or focused test. Push the branch and immediately open a **Draft** PR against `main` using the template, before the rest of the implementation. Use the same PR for development and corrections. No empty opener, direct pushes to `main`, speculative PRs or unrelated cleanup.
2. Keep commits purposeful, with Conventional Commit subjects. Count additions **plus** deletions across all tracked text files, including generated text, tests, locks and docs. The limit is **500 per commit**, inclusive. Check `git diff --cached --numstat` before committing. Split larger work by responsibility. Inspect binary changes separately. Do not use binary files, minification or rewritten history to evade the limit.
3. Before handing off, update OpenSpec tasks with evidence, run applicable checks and mark the PR ready for review. Send the PR URL, base and head SHAs, task IDs, actual check results, limitations and any open decisions. Include synthetic visual evidence for UI work. Pause changes to that branch until review returns.
4. The reviewer checks the entire diff, each commit, the relevant specs, tests and current merge context. Inspect `git log --no-merges --numstat BASE..HEAD` per commit and any merge commits against their first parents. Reject oversized or mixed commits. Record each review round in the active change's `tasks.md`, including a clean review. Reflect accepted contract or design changes in the corresponding OpenSpec artifact.
5. On findings, return the PR to draft. The developer incorporates the review record, fixes items in focused commits and hands the same PR back with the new SHA and verification. On approval, only the reviewer merges after rechecking the exact head, base and applicable checks. Preserve each commit. Check the prospective merge against the 500-line limit too. Follow the merge method in the design for large PRs.
6. With a shared GitHub login, the architect reviews the developer's work in the architect session and posts the decision and reviewed SHA as a PR comment. The architect checks its own planning documents for consistency and labels that check as self-verification. Never claim an independent review or a formal GitHub approval for that check. Respect all actual repository requirements.
7. End every review with a short message the owner can forward. Name the PR, decision, finding IDs or next task IDs and the next action. Do not begin the next dependent PR until the previous merge is verified.

The PR policy is enforced during review. No automatic size gate or branch protection is assumed.

## Start here

Use the project tools pinned in `mise.toml`. When the owner requests implementation, use `openspec-apply-change` for `add-macos-agent-usage`. Read the current context and outstanding tasks before editing.

```sh
openspec list --json
openspec status --change add-macos-agent-usage --json
openspec instructions apply --change add-macos-agent-usage --json
```

Follow the [proposal](openspec/changes/add-macos-agent-usage/proposal.md), all four specs returned by OpenSpec, the [design](openspec/changes/add-macos-agent-usage/design.md) and [tasks](openspec/changes/add-macos-agent-usage/tasks.md). Mark tasks complete only with evidence. After archive, use the current specs and active change.

## Planning checks

The planning PR records local evidence. Node and OpenSpec are pinned in `mise.toml`. Use explicit [mise exec](https://mise.jdx.dev/cli/exec.html) versions for the three additional author-side tools until task 1.2 moves them into the project toolchain. The following commands assume the tools are installed and the checked-out branch has a current `origin/main`. Keep automatic installation off during read-only checks. Report missing tools separately.

```sh
export MISE_AUTO_INSTALL=false MISE_EXEC_AUTO_INSTALL=false
mise exec -- openspec validate --all --strict --no-interactive
mise exec pypi:yamllint@1.38.0 -- yamllint --strict openspec/config.yaml openspec/changes/add-macos-agent-usage/.openspec.yaml
mise exec cargo:taplo-cli@0.10.0 -- taplo check mise.toml
mise exec cargo:taplo-cli@0.10.0 -- taplo fmt --check mise.toml
mise exec gitleaks@8.30.1 -- gitleaks git --log-opts='--all' --redact --no-banner .
git diff --check origin/main...HEAD
git log --format="%h %s" --shortstat origin/main..HEAD
```

These results cover the local checkout and available Git history. Reproduction on a fresh machine, Swift tests and remote checks each need separate evidence.

## Developer start

**Work in the background.** Edit the repository files directly. Build and run the default `Background` test plan in your own shell using [design section 5](openspec/changes/add-macos-agent-usage/design.md#5-build-and-deliver-a-mac-app). Keep Xcode closed for routine work. Use a shell-local `DEVELOPER_DIR` when needed. Preserve the active app, Space, cursor, clipboard, system tool selection and personal settings. Never type into the owner's editor or terminal.

Agree on a time and scope with the owner before launching the product, running `Interactive` tests, operating the UI or triggering interactive prompts. Group related checks and report pending ones separately. Continue independent work. If an IDE window is necessary, prefer the existing sixth Space with background placement and no focus switch. A separate Space cannot isolate input. Defer the window if placement is uncertain. Xcode MCP is optional and requires separate permission to configure.

While the plan is in draft, the developer may check the local toolchain using design section 5 and report missing prerequisites. Leave the planning branch, system settings and PR state unchanged. No implementation branch or second review is needed during this preflight.

After the architect confirms the merge and assigns slice A, start `feat/menu-bar-shell` from current `main`. Use tasks 1.1–1.4 only. Open the draft with the first substantive project or test commit. Exercise the robot, panel and two appearances with synthetic data. Leave live providers, account access and history imports for their own slices. Return the ready PR and evidence to the architect.

## First working version

1. Verify Xcode and the SDK from the actual client, including when launched through Orca. Set up both shared test plans and native checks with the first target. The CLI build and tests must work independently of an MCP server.
2. Read [design section 2](openspec/changes/add-macos-agent-usage/design.md#2-use-a-native-menu-bar-window). When available, inspect the private `agent-usage.png`, `macos-battery.png` and `omarchy-agents.png` in the ignored `docs/design/` folder. Use a synthetic snapshot to exercise the real menu bar item, selectable periods, scrolling, settings and dismissal. Compare both appearances. Keep private references out of app resources, uploads and published artifacts.
3. Implement local accounting and refresh with isolated fixtures before enabling any account reader. Count this Mac's recorded usage once across direct launches and Orca. Command Code is a provider reached through OpenCode. Keep its limits separate from OpenCode Go. Preserve offline history, partial coverage and source-specific errors.
4. Verify each optional quota source independently with consent. Use synthetic data for tests and screenshots. Keep transcripts, client credentials and private session stores out of logs, fixtures and repository files.
5. Deliver a locally signed `AgentUsage.app` for personal use. Verify the Release build from Finder with Xcode closed. Record what was actually tested, outstanding access or device limits and any unchecked integrations. Publishing, notarization and Homebrew distribution are outside this change.
