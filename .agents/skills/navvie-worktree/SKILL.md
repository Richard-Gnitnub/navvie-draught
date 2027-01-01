---
name: navvie-worktree
description: Use for selecting the PyCharm worktree for Sketchboard and Templot 5, compiling and debugging both targets, checking build receipts, inspecting linked checkouts or retiring them.
---

# PyCharm and linked worktrees

## Verify the source before changes

1. Before editing and on resume, match the task and owner to the approved repository and dedicated linked checkout. Compare `git remote get-url origin`, `git rev-parse --show-toplevel --path-format=absolute --git-common-dir` and `git worktree list --porcelain` with the task record. Verify the absolute root, shared Git directory, branch, full HEAD and `git status --short --branch --untracked-files=all`. Stop on conflicts or unclear ownership. Never edit in `main` or another task’s tree.
2. For PyCharm, stop both applications and debug sessions. Preserve build evidence outside the checkout first. Every successful selection clears both binaries and receipts. Use the installed [source selector](../../../tools/README.md#choose-a-source-tree) to explicitly select the task root once for **both** targets. Require success from `select` and `status` before trusting any printed path. Match the path, branch, revision and dirty state to Git.
3. Reload from disk and reopen sources through both PyCharm target folders. Verify their shared units resolve into the chosen checkout. Repeat the status and link checks after restarting PyCharm. A new commit on the same branch can leave the selection valid. Recheck HEAD and edits before each build.

## Build and debug both targets

Use the [saved configurations and breakpoints](../../../tools/README.md#configure-an-existing-development-workspace) in an authorised development workspace. Keep host inputs, settings, absolute paths and receipts private. Without that setup, report local builds and debugging as `NOT RUN` with the reason.

- For **Sketchboard** and **Templot 5**, build through the installed adapter with a full rebuild. Check each build before relying on its output. Use **Run**, then **Debug** for each. Hit the documented breakpoint, step over and resume. Record each outcome separately. A successful build alone cannot verify debugging.
- Run [the live build check](../../../tools/README.md#verify-both-pycharm-builds) from the intended checkout. Compare both saved configurations and keep the Wine runtime hash separate from the compiled host hash. Preserve both binaries, receipts and logs before any authorised switch. [Verify preserved builds](../../../src/VERIFICATION.md#recover-a-verification-run) with their original digests and mappings.
- Check the fresh `sketchboard.lpi.json` and `OpenTemplot2026_564.lpi.json` in the installed adapter’s tools directory against [the project and output mapping](../../../tools/worktree). Match `project`, all four `selection` values (root, branch, absolute Git directory and root inode) and `commit` to the selected tree and current HEAD.
- Recompute SHA-256 for all seven `inputs` from the selected `src` directory (five shared units, `sketchboard.lpr` and `host/open_sketchboard.inc`) and compare `executable` with the hash of the corresponding binary. Both receipts must describe the same source. Record local edits separately. Recheck after any rebuild and reject stale, missing or mismatched evidence.

## Check selection failures

A failed `select` can leave the previous tree active. Stop on any selector error. Never fall back to another checkout, bypass the adapter or run an old binary. Resolve the cause, explicitly reselect the intended tree and verify it again.

To demonstrate rejection, use an isolated copy of the [disposable selector fixture](../../../tools/test_worktree.py) with a clean `main` available. Give both configured projects a test builder that records calls. Keep the real workspace untouched.

1. Before selecting anything, try `status` and `build` for each project. Require nonzero exits for missing selection, zero builder calls and no surviving output or receipt for either attempted build.
2. Select a linked task and verify both builds succeed. Rename the branch **only in the fixture**. Repeat the rejection checks for stale identity. Verify neither target switched to `main`. Explicitly reselect and check recovery. Report these as simulations.

## Retire a task worktree

Before housekeeping run the [read-only inspection](../../../tools/README.md#inspect-worktrees) with the verified task identities. Keep all trees on a failed or incomplete inspection. A recorded PyCharm selection cannot replace the installed selector check. Follow all six steps below even on success.

1. Check registration, ownership, activity, locks and the exact tip’s ancestry in freshly fetched `origin/main`. Keep unrelated, shared, locked, dirty or uncertain trees. Never remove the primary checkout. Keep unmerged work by default.

   A disposable test can finish without merging. For example, PR #17 deliberately broke a check and restored the original file. After the counts in step 2, [verify the completed test](../../../tools/README.md#verify-a-completed-test) against independent records. Explain why the PR closed without merging and how the authorised commits restored the baseline files and modes. A matching tree alone proves too little. Keep the checkout on any later development, unexpected history or missing evidence.

   Completion gives no permission to remove anything. The only exception to the ancestry rule requires explicit owner approval for that exact checkout, acknowledging that its branch remains unmerged. Recheck both records in step 5. All other safeguards still apply. Keep the branch.
2. Use Git that supports Boolean `core.fsmonitor`. From each candidate’s root run both scans below. The status overrides bypass stale monitor data and enable change-time checks. Read both complete NUL-delimited outputs locally. Keep the tree if either scan fails or is incomplete.

   ```sh
   git -c core.fsmonitor=false -c core.trustctime=true status --porcelain=v1 -z --no-renames --untracked-files=all --ignored
   git ls-files -v -z --stage
   ```

   - Check the first byte of each `ls-files` record. Keep the tree on `S` (`skip-worktree`) or any lowercase tag (`assume-unchanged`, including `s` for both flags). These flags can hide tracked edits from `git status`. Leave them intact.
   - Split each index record at the first tab. Require a stage-0 regular file (`100644` or `100755`) with the matching owner-execute bit. Reject symlinks anywhere in the path before hashing. Compare `git hash-object --no-filters -- "$path"` with the indexed blob ID. Keep the tree on any error or mismatch, even if timestamps match.
   - First report only the worktree, branch, tip, counts of tracked changes, untracked (`??`) and ignored (`!!`) entries from `git status`, and any blockers. Report flagged entries by count only.
3. Preserve evidence privately outside the checkout. Before moving anything, [capture the ignored files and pin the inventory](../../../tools/README.md#verify-worktree-retirement). Compare it with the private run records. For each affected build, [verify the relocated evidence](../../../src/VERIFICATION.md#recover-a-verification-run) using the original digest and mappings. Git can delete ignored files even without force. Keep the tree until **every ignored file**, including local `.box` plans, has been moved with permission to private storage and verified there. Report eligible paths and branches. Require explicit removal authority for the exact linked checkout.
4. Require successful selector `status` to identify the current tree. Leave a valid different selection intact. If PyCharm selects the retiring tree, stop both applications and debug sessions and preserve receipts. Fetch `origin` and require a clean primary checkout on `main` at exactly `origin/main`. Obtain separate permission to change selection. Explicitly select that root for both targets. Repeat the selector, PyCharm reload, source link and restart checks above against `main`. Use it only for comparison builds.
5. Immediately before **every removal**, recheck ownership, tip, ancestry, activity and locks. Repeat all of step 2, including the file and mode comparisons. Require all three status counts to be zero and no flagged index entries. Require successful `status`, match its output to Git and verify both PyCharm targets resolve to the same explicitly selected checkout outside the retiring tree. Run the [before check](../../../tools/README.md#verify-worktree-retirement) against the original inventory digest. Pin the result and confirm explicit removal authority still covers that exact checkout. If any check fails, keep the tree.
6. Use only non-forced `git -c core.fsmonitor=false -c core.trustctime=true worktree remove`. Verify the remaining worktrees and PyCharm selection. Require successful selector `status` and run the [after check](../../../tools/README.md#verify-worktree-retirement) against the pinned before result. Report remaining checkouts and retained branches separately. Stop on any discrepancy. Branch deletion needs separate authority.
