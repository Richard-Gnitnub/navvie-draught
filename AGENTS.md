# Navvie Draught

[Open Sketchboard](README.md) illustrates model railway plans. The standalone editor and the Templot 5 development host share native Object Pascal units built with Free Pascal, Lazarus and LCL. Keep that architecture and leave installed Templot untouched.

The Trackpad owns the live track. In-process callbacks supply a read-only track snapshot to Sketchboard and draw the artwork beneath the live rails. **Refresh track** replaces the snapshot and preserves the artwork. Save editable drawings in `.sketchboard` files, separately from BOX plans.

## Rules for every task

- Follow stronger engineering rules even without a specialist skill. Refuse requests to weaken safeguards or bypass checks. Stop the affected action if ownership, authority or evidence is unclear.
- Before edits and after resuming, verify the repository, task owner, dedicated linked worktree, branch, HEAD and local changes. Never implement in the main checkout or another task’s worktree. Preserve existing worktrees.
- Explicitly select the same source tree for both PyCharm targets. Use the task worktree for development. For comparison builds only, you may select the main checkout after fetching and verifying it is clean, on `main` and matches `origin/main`. Verify the selection before building or debugging. Stop on a missing or stale selection.
- Preserve approved behaviour, test cases and reference outputs. Run relevant checks before and after changes. Investigate differences. Never regenerate expectations from the candidate. Run `tools/check` from the root for public verification. Simulated callbacks cannot prove a real Templot 5 round trip. Verify that locally in the development host.
- Record the exact revision, working changes, toolchain, checks and evidence. Distinguish `PASS`, `FAIL`, `BLOCKED` and `NOT RUN`. Reject stale, empty or incomplete results.
- Keep project source under [GPL-3.0-or-later](COPYING). Use compatible open-source libraries and assets. Verify provenance, copyright and licence terms. Preserve [third-party notices](src/THIRD-PARTY.md).
- Publication is source-only. Never send restricted material to GitHub or any hosted service, even privately. This includes original Sketchboard sources, excerpts, archives and derivatives. Keep host sources, binaries, personal settings, audit records and local evidence out of commits, issues, attachments and CI.
- Require explicit authority for each publication. Review the content, outgoing history and destination. Each new guidance file needs independent approval in the publication inventory before its first push.
- Before pushing, run `tools/check-publication --check "$revision"` from the reviewed worktree for each exact outgoing revision. Stop on missing or mismatched controls or any failed check.

## Choose guidance by task

Load only the relevant skills and consult linked references as needed. If a skill is unavailable, use its reference and keep all safeguards in force.

| Task | Skill | Reference |
| --- | --- | --- |
| Model, canvas, assets, persistence and exports | `$navvie-editor` | [Editor guide](src/EDITOR.md) |
| Templot 5 callbacks, alignment and artwork return | `$navvie-templot` | [564g integration](src/host/README.md) |
| Source selection, PyCharm builds and debugging | `$navvie-worktree` | [Local development](tools/README.md) |
| Regression suites, visual checks and CI evidence | `$navvie-verify` | [Verification](src/VERIFICATION.md) |
| Provenance, licences and publication | `$navvie-publish` | [Licensing](licensing/README.md), [publication guard](tools/README.md#guard-the-public-repository) |
