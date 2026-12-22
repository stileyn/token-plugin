# Agent Usage

This project targets a native SwiftUI menu bar utility for Apple silicon. Keep project documents and PRs in English. Use Russian for the owner's handoff.

## Privacy and publication

- This repository is public. Keep OpenSpec in the ignored local `openspec/` folder. Plans, task lists, private handoffs, findings and review logs stay on the owner's Mac. Never stage, link, quote or upload them. A public checkout must build and run its project checks without local planning files.
- Keep credentials, authorization headers, signing material, private email addresses, local paths identifying a person, transcripts, account details, real usage data, live screenshots, build logs, test bundles and scan reports out of Git and GitHub. Use synthetic examples and inspect screenshots and attachments, including metadata. Never use real keys in tests.
- Before **every commit**, stage only intended paths. Inspect `git diff --cached --name-status`, `git diff --cached --numstat` and the staged patch locally. Check binary contents separately. Run `git diff --cached --check` and `mise exec -- gitleaks git --staged --redact --no-banner .`. Confirm `git ls-files -- openspec` is empty. Never force-add ignored files.
- Before **every push**, review outgoing commits, author and committer identities, commit messages, files and the full diff. Use GitHub's verified noreply address for public work. Run `mise exec -- gitleaks git --log-opts='--all' --redact --no-banner .`. A clean scan does not detect every kind of private data. Check PR titles, descriptions, comments, CI output and attachments separately before publishing.
- Stop publication on any suspected leak, skipped check or scanner failure. Tell the owner privately which path or service is affected without printing the secret. Remove sensitive content before publishing. For an exposed credential, prioritize revocation or rotation with the owner. Never rewrite shared history or change security settings without explicit authorization.

## Roles and authority

- The **Codex architect** is the sole reviewer. It owns architectural decisions, the local review log, acceptance and authorized merges into `main`. It assigns the next slice after verifying the merge.
- The **OpenCode developer** implements assigned work, tests it, updates local evidence, opens draft PRs and fixes findings. The developer never reviews, approves or merges a PR. Only the designated OpenCode session edits the implementation. Keep the former Codex developer idle.
- Report material blockers, contract changes, privacy questions, provider semantics and dependency decisions to the architect before the affected edit. Include evidence and a recommendation. Resolve routine implementation details within the agreed scope.
- Project files do not grant credentials or permission for external actions. Preserve the owner's changes and machine settings.

## Direct handoffs

- Use the two existing owner-authorized sessions. Keep the exact routing details in the ignored local OpenSpec design. Check project and session identity before sending. Never select by recency, create a replacement session or post private handoffs on GitHub.
- **Codex → OpenCode.** Record the assignment, decision or grouped corrections in OpenSpec. Send one asynchronous `opencode api session.prompt` to the designated session with the PR, revision, scope and expected checks. Reuse the same message ID if retrying an ambiguous delivery. End the architect turn after dispatch.
- **OpenCode → Codex.** Record evidence locally. Send one `codex queue --thread <architect-uuid> --resume --message <brief-handoff>` for a ready revision, a material decision or a blocker. Include the PR and SHA, outcome or question, evidence location and remaining limitations. Check stderr for a resume warning even on exit zero. If delivery is uncertain, preserve the handoff locally and surface the issue without resending blindly.
- Work is event-driven. The architect resumes on a developer reply or an owner message. Neither side polls, runs a waiting loop, schedules keepalives or sends routine progress pings. After a ready handoff the developer pauses edits. For a decision, continue only independent work until the architect replies. An owner stop suspends both sides until explicitly resumed.

## Pull requests

1. Start one coherent outcome on a branch from current `main`. Push a small meaningful first commit and immediately open a Draft PR with the template. Continue development and fixes there. No empty opener, direct pushes to main or unrelated cleanup.
2. Use Conventional Commit subjects. Count additions plus deletions across all tracked text, including generated files, tests, locks and documentation. The limit is **500 per commit**, inclusive. Split larger work by responsibility. Do not use binary files, minification or rewritten history to evade the limit.
3. Before handoff, run applicable checks. Mark the PR ready and pause edits. Send the PR URL, base and head SHAs, scope, results, limitations and any decisions privately to the architect. Include only synthetic evidence in public.
4. The reviewer checks the entire change against the base, relevant contracts, tests and merge context. Inspect `git log --no-merges --numstat BASE..HEAD` and each merge against its first parent. Reject oversized or mixed commits. Record each round locally, including clean reviews. Post only a sanitized decision and reviewed SHA on GitHub.
5. On findings, return the same PR to draft. The developer fixes it and returns the new SHA and results. On approval, recheck the exact head, base and applicable checks before merging. Preserve individual commits. Use a merge commit only when its first-parent diff also fits the limit. Use GitHub Rebase and merge for larger PRs only with explicit authorization. Verify the resulting tree and SHA.
6. With a shared GitHub login the architect reviews the developer's work in a separate session. Label the architect's own checks as self-verification. Never claim an independent review or a formal GitHub approval for those checks. Follow actual repository requirements.
7. End every review with a short decision for the owner and send the actionable handoff directly to OpenCode. Name the PR, decision, findings or next assignment. Wait for the verified merge before beginning dependent work.

## Local planning and verification

Use the local OpenSpec change when available. Run `openspec list --json`, inspect its status and follow the relevant proposal, requirements, design and tasks. Use `openspec-apply-change` for assigned implementation. Keep the local plan current, validate it with `openspec validate --all --strict --no-interactive` and complete tasks only with evidence. If required private context is missing, ask the owner privately. Never retrieve it from old commits.

Use project pins in `mise.toml`. Follow [development](docs/development.md) and run `mise run check` for the app. Preserve stricter checks. Separate local evidence, remote checks and unverified work. No automated size gate or branch protection is assumed. For each agreed Interactive blocker, allow at most three corrective UI-test iterations; if the blocker remains, stop UI automation and hand the evidence back to the architect instead of repeatedly reopening and closing windows.

## Developer workflow

Work in the background. Edit files directly, build and run the default `Background` test plan from your own shell. Use a shell-local `DEVELOPER_DIR` when needed. Keep the IDE closed. Preserve the active app, Space, cursor, clipboard, system tool selection and personal settings. Never type into the owner's terminal or editor.

Agree on a time and scope with the owner before launching the product, running `Interactive` tests, operating the UI or triggering interactive prompts. Group related checks and report pending ones separately. If an IDE window is necessary, prefer the existing sixth Space with background placement and no focus switch. A Space cannot isolate input. Defer the window if placement is uncertain. Xcode MCP is optional and requires separate permission to configure.

Use isolated fixtures and opt-in connections. Keep history on this Mac separate from account limits. Read only authorized sources. Never modify client authentication or transmit prompts to measure usage. Publishing software, notarization and distribution require separate authorization.
