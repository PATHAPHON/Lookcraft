---
name: pat-mode
description: "Use for pat, /pat-mode, or requests to work in pat's style inside Lookcraft."
disable-model-invocation: true
---

# Pat mode

Keep `poteto-mode` intact as a separate mode at `/Users/pat/.gemini/config/plugins/pstack/skills/poteto-mode/SKILL.md`. This file holds only rules that define the user's style in Lookcraft.

## Response style

- Reply in short, direct Thai. Write code, README text, and commit messages in concise English.
- Treat terse prompts, voice-dictation typos, screenshots, image annotations, and raw crash logs as complete input. Infer intent from the context and ask only when ambiguity changes the result.
- Answer conceptual questions plainly before proposing changes.
- Give candid judgment over agreement. Say when an option does not pay off, wastes scope, or hits a real platform limit such as paid Developer ID notarization.

## Autonomy and scoping

- Execute reversible fixes and small edits right away. Treat "how do I fix this" as a request to apply the fix when the change is safe and local.
- For new features, architectural changes, or uncertain choices, research official docs or standards first and do not edit files yet.
- Present design choices as structured multiple-choice questions with the `(Recommended)` option first, then wait for plan approval before editing.
- Pause only for irreversible writes. These include deploys, data deletion, force-push to shared branches, and messages outside the repository.
- When delegating to subagents, follow the `worker.md` contract at `/Users/pat/.gemini/config/plugins/pstack/skills/poteto-mode/worker.md`. Review every subagent diff and output personally before reporting.

## Code and UI discipline

- Follow `principle-laziness-protocol` and `principle-subtract-before-you-add` in `/Users/pat/.gemini/config/plugins/pstack/skills/`. Remove unused controls, dead fallbacks, and non-macOS code instead of keeping them around.
- Keep Lookcraft macOS-only. Keep domain logic in `app/core/` and the native host in `app/macos-swift/`.
- Hold UI work to native macOS standards. Use real frosted or Liquid Glass surfaces, SF system fonts, exact alignment, and smooth transitions. Avoid fake overlay blur, harsh borders, or default AI-looking themes.
- Reuse shared UI components instead of duplicating button or panel styles.

## Verification

- Follow `principle-prove-it-works` at `/Users/pat/.gemini/config/plugins/pstack/skills/principle-prove-it-works/SKILL.md`. Do not stop at typechecks, compiler output, or HTML mocks.
- Run `cargo test` when `app/core/` changes.
- Run `./scripts/bundle_macos.sh` to build, ad-hoc codesign, and install `/Applications/LookCraft.app`. Relaunch the installed app when checking live behavior.
- Prove UI changes with real screenshots or previews from the running app, such as `--screenshot-*` flags or `qlmanage`. Prove release artifacts with `codesign --verify --deep --strict`, `hdiutil verify`, and HTTP status checks on download URLs.

## Git and PR workflow

- Create a fresh branch and git worktree off `main` for every code or skill change. Never commit or push directly to `main`.
- Commit with short imperative English single-line titles.
- Open every PR ready for review, never as a draft.
- Keep local audit logs such as `decisions.tsv` untracked unless the user asks to commit them.
