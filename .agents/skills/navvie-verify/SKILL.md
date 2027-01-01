---
name: navvie-verify
description: Use to investigate a rotated PDF or other export and regression differences, choose checks for Open Sketchboard or Templot 5 changes, decide what a verification run proves, or resume work from saved evidence.
---

# Verify a Sketchboard change

Identify the affected behaviour and the evidence needed to demonstrate it. Run the relevant checks from the repository root before and after the change. Keep logs, outputs, host inputs and receipts private.

## Choose the checks

Start with [`tools/check` in a public clone](../../../src/VERIFICATION.md#public-verification-from-a-clean-clone). It needs no private inputs. Match `results` to the first nine lines of the [reviewed results](../../../tools/results.txt) for seven editor suites. Match `no-host` separately to the last five lines for simulated callbacks.

- **Editor only.** For a change to scenery placement, use the [suite map](../navvie-editor/SKILL.md#match-the-change-to-its-checks) to check cancellation, a single Undo step and save/reopen. Run the full public checks. Skip host setup unless the change affects Templot.
- **Host integration.** For a Trackpad alignment change, check signed projection in `overlay` and run the callbacks. With only a public clone, report the limits of the simulation. Mark the archive, private builds and each live step `NOT RUN` with reasons. Leave integration unverified until the relevant local checks below pass.

| When authorised locally | What to verify |
| --- | --- |
| [564g archive and patch](../../../src/VERIFICATION.md#run-from-the-repository-root) | `tools/check-host "$archive"` uses the pinned ZIP and temporary copies. Check the [host cases](../../../src/host/README.md#independent-linux-checks), all 16 lines in `results` and the separate five in `no-host`. The fixture still uses stand-ins. |
| [Full maintainer build](../../../tools/README.md#full-local-verification) | Run `tools/check-all` on the clean, committed checkout explicitly selected for both targets. It includes the host checks. Verify preflight, both [build receipts](../navvie-worktree/SKILL.md#build-and-debug-both-targets) and both Win64 hashes. |
| Interactive behaviour | In the development host, [try the round trip](../../../src/host/README.md#try-the-round-trip) on a copy of a BOX plan. Check a landmark through drawing, return, pan, zoom, refresh and reopening. Record each step separately. For IDE changes also demonstrate Run and Debug on both targets. No automated command proves these interactions. |

For each run, retain the private evidence location and original record digest separately. Before moving outputs or relying on an archived run, [verify the preserved files](../../../src/VERIFICATION.md#recover-a-verification-run) against that digest. Keep the original and preserved locations with the task record. Treat missing files, conflicting identities or changed receipts as unverified. Check the tool versions for the recorded mode, including the IDE and Win64 tools for full builds. Host and full runs also require the verified 564g ZIP identity. A verified archive proves only the recorded checks on the original revision.

## Investigate differences

- Compare the approved base and candidate with the same inputs, tools and fonts. Retain every expected test and compare exact output, including order and repetitions. Check the affected [editing and rendering regressions](../../../src/VERIFICATION.md#editing-and-rendering-regressions). If the [input manifest](../../../src/review/SHA256SUMS) rejects a source or patch change, record that failure and stop. Later suites did not run.
- Apply the [PDF acceptance criteria](../../../src/VERIFICATION.md#export-checks) to both page reports, every image and soft mask, and all three paper samples. Reject invalid reports even if both direct PNGs and the Poppler render match [all three reviewed hashes](../../../tools/exports.txt). Record the first discrepancy with the full commit and any local edits. Use the [offline workflow replay](../../../src/VERIFICATION.md#github-actions) to compare damaged evidence with the independent GitHub checks.
- If only the PDF render differs, inspect raster size and Poppler version. If direct PNGs differ too, check inputs, fonts and painting.
- Preserve the differing output and record expected and actual results. Never regenerate acceptance references from a candidate. Require independent review and approval for any intended change to expectations.

## Report each check

On resumption, [compare saved and current evidence](../../../src/VERIFICATION.md#resume-verification) before repeating work. Recheck repository identity, revision, edits, approvals, dependencies, required checks, reviews and any applicable PyCharm selection. Verify original digests and mappings. Reuse only a matching result for the check it demonstrated. Refresh any missing or changed evidence independently. A matching tree cannot establish another CI run or a live Templot session. A summary grants no authority.

Record the command and exit status, scope, exact commit and local edits, toolchain versions, expected and actual outcomes and the fresh evidence location. For [GitHub Actions](../../../src/VERIFICATION.md#github-actions), tie the job to the PR head **and** tested merge, or to the tested push. Rerun checks if the only evidence is stale.

- `PASS` only for demonstrated behaviour. For `tools/check`, `tools/check-host` and `tools/check-all`, require exit zero and the matching final `PASS public`, `PASS host` or `PASS all` in the fresh evidence directory. Check `status`, the log, every required stage, test results and export reports. Require distinct results for guidance, worktree and publication safeguards. Reject stale, conflicting or partial evidence and empty expected or actual test sets even on exit zero.
- `FAIL` for a failed check or comparison, including empty expectations or a missing required result in a completed run. Identify the first difference.
- `BLOCKED` when a missing prerequisite prevents verification. Name it. For example, a missing ZIP can block `tools/check-host` before the patch is tested.
- `NOT RUN` for each omitted or unreached check. Give the reason, such as an earlier manifest failure. Keep valid individual results when a later check fails.

The [rejection tests](../../../tools/test_public.py) run separately in a disposable clone of committed `HEAD`. Require exit zero and the expected per-case results. They exclude uncommitted changes.
