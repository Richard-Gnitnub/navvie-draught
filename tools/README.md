# Local development and publication

The Pascal programs build independently of PyCharm. The optional tools here use Bash, Python 3.10+ and Git on Linux. Start with [the editor checks](../src/VERIFICATION.md). Keep proprietary inputs, host trees, private inventories, build tools, personal settings and evidence outside the public checkout.

## Choose a source tree

Use the installed adapter in the private IDE workspace. Both run configurations share a single selection.

```sh
"$ide/tools/worktree" select "$task"
"$ide/tools/worktree" status
```

Pass a registered public worktree root. Stop both applications before switching. Reload files from disk in PyCharm and reopen source tabs through the target folders. Check the reported path, branch, commit and dirty state before editing. Edit only in a dedicated task worktree. Explicitly selecting the clean main checkout at local `origin/main` is for comparison builds only. Fetch first to update the tracking ref.

After an interrupted switch, repeat selection. The selector replaces a leftover temporary link under lock and refuses a real file or directory at that path.

A missing tree, changed branch, foreign clone, stale source link, patch drift or changed pinned host input stops the build. Select another tree explicitly before retiring one. Both targets rebuild from source. The selector discards the executable and receipt if the build fails or the checked inputs differ after compilation. Each successful build writes a local receipt named after its project with the selected revision, hashes of the shared inputs and the binary hash.

### Configure an existing development workspace

Use a separate [patched 564g host](../src/host/README.md) in `$ide/Templot5` and a debug copy of the editor project in `$ide/Sketchboard`. Retain debug symbols and use distinct outputs. Keep the existing machine-specific Lazarus builder as `$ide/tools/lazbuild.local`. It must accept `--build-all`, return nonzero on error and write the paths in `TARGETS` in [worktree](worktree). Install that script as `$ide/tools/worktree` with execute permission. Configure the plugin's lazbuild wrapper to forward project builds to `"$ide/tools/worktree" build "$@"` and version queries to Lazarus.

1. Prepare a private `$ide/tools/navvie.json` with `repository` set to the absolute public main checkout, `remote` to its exact origin URL and `patch` to the reviewed SHA-256 of `src/host/564g.patch`. Set `host` to a map of filenames to reviewed SHA-256 digests for the patched pad unit and form, grid unit, math unit, control room and local debug LPI. Verify against the pinned archive and patch before accepting any change.
2. In both target folders, link each of the five shared Pascal units to the absolute `$ide/active/src/<filename>` path. Link Sketchboard's `sketchboard.lpr` and `examples` the same way. Link Templot's `open_sketchboard.inc` to `$ide/active/src/host/open_sketchboard.inc`. Leave `active` to the selector. Only map that public root to Git in the IDE.
3. Select the task. In the saved **Sketchboard** and **Templot 5** configurations, use **Run**, then **Debug** with breakpoints at `sketchboard.lpr` line 10 and `OpenTemplot2024.lpr` line 184 respectively. Set breakpoints through the target folders. Step over with F8 and resume with F9. The reference host uses the local Wine and GDB bridge. Confirm the selection after restarting PyCharm.
4. On the Trackpad choose **Sketchboard**, place scenery and choose **Back to Trackpad**. Verify the artwork returns beside the same rails. Reopen and check the objects are editable. Keep these interactive checks separate from automated results.

### Verify both PyCharm builds

Before changing selection, preserve the binaries, original receipts and build logs privately. Follow the [selection and restart procedure](../.agents/skills/navvie-worktree/SKILL.md#verify-the-source-before-changes) only with authorisation. Stop if selection fails, even when an earlier selection is still valid. Never launch the previous binaries as a fallback.

After both adapter builds, run the following from the intended public checkout with no build or selection in progress.

```sh
python3 -B tools/evidence.py targets
```

Require exit zero and `PASS targets` with the intended full commit. Check local edits separately. The command uses local Git setting `navvie.ide` and requires the matching installed selector. It checks the two saved Free Pascal Program configurations under the workspace's `.idea/runConfigurations`, including the project, working directory, LazBuild backend and launcher. Sketchboard runs the native output. Templot 5 runs the local `tools/templot` bridge. Keep the saved files named `Sketchboard.xml` and `Templot5.xml` with project-relative paths and no additional before-launch actions.

The selector checks all 13 links and the host pins. The verifier compares the root, branch, Git directory, inode, commit and seven source hashes with both original receipts. Compare the two compiled hashes with the fresh build. The separately reported Wine runtime copy can be absent or left from a previous session. It cannot replace a compiled executable or establish a live test result.

`tools/check-all` also checks the live pair and both Win64 outputs. For an earlier full build use [the original record digest and relocation mappings](../src/VERIFICATION.md#recover-a-verification-run). A successful archive check covers only that recorded build. Report compilation, interactive Run, Debug and live Templot behaviour separately.

## Inspect worktrees

Use a trusted checkout on Linux with the repository-local `navvie.ide` setting pointing to the absolute path of the [configured PyCharm workspace](#configure-an-existing-development-workspace). Fetch and verify the approved origin separately. Use the full freshly verified main commit and each task's independently recorded absolute path, branch and full commit. Repeat `--expect` for each linked checkout.

```sh
tools/inspect-worktrees --main "$main_commit" --expect "$task" "$branch" "$task_commit"
```

Keep the JSON report private. It identifies the primary repository, compares each exact tip to local `origin/main` and reports filesystem ownership, both status scans, index discrepancies, ignored bytes, locks, activity and recorded PyCharm selection. Both status scans disable Git’s filesystem monitor. The second also checks change times. The inspector compares index listings with and without flags and checks the paths against `HEAD` adjusted for staged additions and deletions. A file marked with `git add -N` counts as a visible local change and keeps the checkout active. Use `lsof` with `-Q` and `-Fp` support and visibility of the relevant processes. Open files include working directories. Missing tools, unconfirmed identities and incomplete checks return nonzero. Treat the whole inspection as incomplete on failure.

Run `python3 -B tools/test_worktree.py --real-lsof` to check the installed tool on disposable checkouts. It must detect the inspector’s own working directory and distinguish an idle checkout from one with an open file. The default public tests simulate process activity.

Read `classification` together with `ancestor` and `blockers`. The primary checkout is protected. A linked checkout can be integrated, active, uncertain or a [completed test](#verify-a-completed-test). Ignored files require preservation even on a merged branch. A zero exit means inspection completed, including any reported blockers. The command never fetches, selects, moves files or grants permission to remove anything. Confirm task ownership, activity and successful installed selector status separately before acting.

## Verify worktree retirement

Follow the [six retirement steps](../.agents/skills/navvie-worktree/SKILL.md#retire-a-task-worktree). Use a trusted checkout that will remain. Run the ordinary inspection first and report only its counts and blockers with the path, branch and tip. The following checks read local state. They never move files, change selection or grant removal authority.

Use absolute paths. In Bash, put the verified main commit and **all** linked expectations in `trees`. The example has one retiring checkout and one retained checkout. Adapt the list to the actual registrations. Use new private output files outside every checkout and outside the dedicated, empty preservation directory. Check each command's exit status before continuing. Keep each SHA-256 separately with the task record.

```sh
umask 077
set -o noclobber
trees=(--main "$main_commit" --expect "$other" "$other_branch" "$other_commit")
candidate=("${trees[@]}" --expect "$task" "$branch" "$task_commit")
tools/inspect-worktrees "${candidate[@]}" --inventory "$task" "$saved" > "$inventory" &&
  sha256sum "$inventory"
```

Capture once before any move, including for zero ignored files. Check the count and bytes against inspection. This versioned JSON binds the checkout identity and expected selection to the destination. It records relative names, sizes, modes, user and group IDs, nanosecond modification times and SHA-256 for every ignored file. Preserve drawings, SK9 and BOX files, binaries, receipts, scratch outputs and unknown files alike. Stop on links, unsupported entries or incomplete scans. Keep private records and trusted digests off hosted services.

Only with separate permission, move the inventoried files to `$saved`, preserving the relative layout and metadata. Keep an empty directory there for an empty inventory. Retain the original inventory and pin even if preservation fails. Compare the affected [verification runs and mappings](../src/VERIFICATION.md#recover-a-verification-run) separately. Never regenerate the inventory from the destination or the emptied checkout.

After the selector checks in step 4, use the **original** inventory SHA-256 for step 5. If the retiring tree was selected, the expected replacement is clean main. Otherwise keep the existing selection. The inspector checks the recorded identity and all 13 source links. Successful installed selector `status` remains mandatory.

```sh
tools/inspect-worktrees "${candidate[@]}" --before "$task" "$saved" "$inventory_sha" > "$before" &&
  sha256sum "$before"
```

This reconstructs the inventory from the entire destination and compares its digest. Any missing, extra or changed file blocks eligibility. The final inspection requires a clean, idle linked checkout with no ignored files. Its tip must be integrated unless the owner explicitly approves the [completed test exception](#verify-a-completed-test). The result names the eligible path and records every local branch tip, the remaining registrations and expected selection. Recheck immediately before the separately authorised, non-forced operation. Keep the tree on any failure, delay or change.

For step 6, omit only the removed checkout from the expectations. Use the original before SHA-256.

```sh
tools/inspect-worktrees "${trees[@]}" --after "$task" "$before_sha"
```

Require exit zero and the exact retired path. This checks absence of the directory and registration and compares the surviving state with the pinned result. Investigate any difference before proceeding. A snapshot cannot rule out concurrent activity after inspection.

## Verify a completed test

Keep unmerged work unless the test was deliberately closed without merging. After ordinary inspection, compare the original test plan and owner decisions with the complete PR history, closure and results. For example, PR #17 tested a failing manifest check and its passing control. Neither commit was intended for integration.

Use a private JSON file with exactly these fields. Record the approved history independently of the checkout being inspected. Check the PR belongs to this repository and branch, then use its original base and final head. Verify every commit against the authorised test. Keep the original SHA-256 of the reviewed file separately. Never reconstruct missing evidence from the current branch.

| Field | Required value |
| --- | --- |
| `version`, `repository`, `branch` | Integer 1, exact origin URL and branch name |
| `purpose`, `pr` | Original test purpose in words and positive integer PR number |
| `state`, `merged`, `deliberate` | `"CLOSED"`, `false`, `true` after verifying deliberate closure without merging |
| `baseline`, `head`, `authorised` | Full baseline and final commit IDs and an ordered array of every approved commit after the baseline through the head |

Use the [same checkout expectations](#verify-worktree-retirement) for all registrations. The inspector reads local evidence only. It cannot authenticate the owner or query GitHub. Reconfirm both sources before acting.

```sh
test_args=(--test "$task" "$test_record" "$test_sha")
tools/inspect-worktrees "${candidate[@]}" "${test_args[@]}"
```

The inspector checks every parent back to a baseline on main and compares the original and final Git trees, including file modes. It rejects skipped, additional or merge commits. A clean, idle test reports `completed test` with its evidence under `test`. The branch remains unmerged. Other blockers keep the checkout active. Preserve ignored files and complete the selector checks as usual.

For step 5 only, obtain explicit approval to retire this exact unmerged checkout. Record it separately in a second private JSON file. Use exactly `version` (integer 1), `source` (absolute checkout path), `branch`, `head`, `retire_unmerged` (Boolean true), `inventory_sha256` and `test_sha256`. The two original digests bind approval to this checkout's inventory and reviewed test. Keep the approval digest separately. Without this decision, keep the checkout.

```sh
tools/inspect-worktrees "${candidate[@]}" "${test_args[@]}" \
  --authority "$approval" "$approval_sha" \
  --before "$task" "$saved" "$inventory_sha" > "$before" &&
  sha256sum "$before"
```

Continue with [step 6](../.agents/skills/navvie-worktree/SKILL.md#retire-a-task-worktree) only while all checks and approvals remain valid. Run the ordinary `--after` check. The unmerged branch must still point to the same commit. Branch deletion requires separate authority.

## Assess a blocked review

Use `tools/assess-review --head "$current_head" < "$snapshot"` for a private, read-only assessment. Collect one complete snapshot for the same pull request and base, then independently read the full PR head again for `--head`. Always recheck formal approval, branch protection, required checks, the CodeRabbit notice, discussions and merge state against the same head, even when the SHA is unchanged. If the head changes, collect a fresh snapshot and reassess. Keep both the input and output private. This command cannot fetch, authenticate or change GitHub data.

This fictional snapshot shows a green check with approval withheld for discussion 23. The command exits 1 even with complete evidence for a deferral.

```sh
tools/assess-review --head aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa <<'JSON'
{
  "headRefOid": "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa",
  "state": "OPEN", "isDraft": false, "reviewDecision": "CHANGES_REQUESTED",
  "mergeable": "MERGEABLE", "mergeStateStatus": "BLOCKED",
  "protection": {"verified": true, "required": ["Public"]},
  "required": [{"name": "Public", "state": "SUCCESS",
                "headRefOid": "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"}],
  "codeRabbit": {"check": "SUCCESS", "notice": "WITHHELD", "blockingComments": [23],
                 "commit_id": "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"},
  "totalThreads": 2,
  "threads": [{"comment_id": 22, "resolved": true, "deferral": null},
              {"comment_id": 23, "resolved": false, "deferral": {
    "limitation": "Some readers clip large sheets.",
    "followUp": "https://github.com/Richard-Gnitnub/navvie-draught/issues/123",
    "ownerAcceptedRisk": true, "authorisedComment": 23
  }}]
}
JSON
```

Use exactly these fields. Combine the PR response with the following independently verified details.

- Compare current base branch protection with the approved policy before setting `verified` to true. List all required check names from protection, then provide one current result per name. Use the PR head associated with each result. Verify the tested merge separately.
- Record the CodeRabbit check and interpret its latest approval notice separately. Use `WITHHELD` and the first comment IDs of threads it names, or `APPROVED` and an empty list for confirmed approval. Set `commit_id` to the head covered by that notice. Keep GitHub’s formal `reviewDecision` independent.
- Include every thread from all pages, even outdated and resolved threads. Take `totalThreads` from the source count. Use each thread’s first comment ID. Include `deferral` for each thread. Use `null` only after confirming no deferral applies. For a deferral verify the project issue link, limitation and owner decisions as described in the [review procedure](../.agents/skills/navvie-publish/SKILL.md#before-requesting-another-review). Describe the limitation in words, including at least one letter or digit. Record the exact authorised comment ID.

Exit 0 means the supplied evidence supports technical readiness. Exit 1 reports blockers. Exit 2 rejects invalid input. No result authorises a reply, thread resolution or merge. Run `python3 -B tools/test_review.py` to exercise synthetic responses offline.

## Guard the public repository

This is a maintainer control. Use the independent private register and a reviewed path inventory. Never generate the allowlist from the candidate being pushed. In the common Git directory, create a private `hooks/publication.json` with these fields.

| Key | Required value |
| --- | --- |
| `remote` | Exact approved push URL of origin |
| `files` | Object mapping every approved historical and current public path to its Git mode string, `100644` or `100755` |
| `register` | Absolute path to the local audit CSV with the restricted folder in its first heading, relative file paths in column 1 and SHA-256 in column 7 |
| `sha256` | Independently recorded SHA-256 of the complete 247-row CSV |
| `guard_sha256` | SHA-256 of the independently reviewed publication guard |

The sole YAML exception is `.github/workflows/public-checks.yml` at mode `100644`. Its exact path and mode must also appear in the reviewed private inventory. Keep all other workflows and YAML out. Review each change to the workflow itself, including its permissions and inputs.

Before the first workflow push, review the guard independently and exercise it against the synthetic offline receiver with `python3 -B tools/test_publication.py`. Inspect any existing hook and `core.hooksPath` override. Back up the trusted hook and policy privately before an upgrade. Install the reviewed copy in the active hook location, preserve executable permission and verify its digest. Do not replace an unrelated hook.

Pin the reviewed policy file's SHA-256 separately in local Git configuration. For a first installation in an unused default hook location, use the following from the reviewed checkout with `$policy_sha256` set to that independently recorded digest.

```sh
set -eu
common=$(git rev-parse --path-format=absolute --git-common-dir)
hook=$(git rev-parse --path-format=absolute --git-path hooks/pre-push)
test "$hook" = "$common/hooks/pre-push"
test ! -e "$hook"
test ! -L "$hook"
install -m 700 tools/check-publication "$hook"
git config --local navvie.publicationSHA256 "$policy_sha256"
tools/check-publication --check HEAD
```

After an upgrade or policy change, review the new digests before updating the pin. Run `tools/check-publication --check` with the exact intended revision from the reviewed worktree before every push. Stop on a missing, inactive or mismatched hook, a changed policy or any failed check. A missing hook cannot stop Git by itself. Never bypass the guard.

The preflight reads committed objects. The hook checks every proposed branch and tag, including intermediate commits and annotated tag messages. It rejects empty subdirectories, unapproved paths and modes, binary and archive signatures, invalid text, private markers and registered files even when renamed. Deletion sends no new objects. Missing or altered register data blocks publication.

A maintainer must review the staged diff, each outgoing commit and tag, changed paths, provenance, attribution, licences and example data. Inspect edits and excerpts separately. Recheck the installed copies and policy after changes.

Local hooks can be bypassed or absent in another clone. Digest checks cannot identify arbitrary edits or excerpts. Never send historical sources, archives or derivatives to any hosted service. Neither this check nor a working build clears a combined executable for distribution.

## Assess ticket delivery

Use a trusted checkout after confirming the repository, refreshing `origin/main` separately and identifying the exact merge or squash commit. Set `main` and `merge` to their independently confirmed full commit IDs. The merge must lie on the first-parent history of `main`. Review the actual diff, including deletions and changes outside ticket scope.

```sh
git --no-replace-objects diff --no-ext-diff --no-textconv --no-renames "$merge^1" "$merge" --
tools/assess-delivery --main "$main" --merge "$merge" \
  --criteria "$criteria" --evidence "$evidence" --tracker "$tracker"
```

Supply each input once. Use three private JSON files. These fictional examples show one ticket. Replace the two revision placeholders with full commit IDs.

- **Criteria** come from the approved scope, independently of test output. Key every intended ticket by number and every applicable criterion by its text or stable ID. List each required change as Git status, space and path. Use `A`, `M`, `D` or `T` for addition, modification, deletion or type change. Split renames into deletion and addition. For a preservation requirement use `= AGENTS.md` with the literal path. The entry must exist in both the first parent and merged tree with the same object ID and mode. Check `preserved` alongside the actual changes.

  ```json
  {"18":{"Save":["A save.pas"]}}
  ```

- **Evidence** records your review of the merged changes against each criterion and the supporting test. Verify the original source, job or run, inputs, result and tested commit first. Record `PASS` only when the diff implements the criterion and the evidence proves it. A matching path alone proves no behaviour. Use `FAIL` for unmet requirements, `DISPUTED` for contested findings, and `BLOCKED` or `NOT RUN` for unavailable verification. Describe gaps in `evidence`. Use optional `limitation` only for independently accepted limits. A test must cover the exact merge unless `"scope":"content"` explicitly permits an unchanged content check on an identical Git tree. Never transfer a CI run or live observation between revisions.

  ```json
  {"merge":"MERGE_ID","tickets":{"18":{"Save":{"tested":"MERGE_ID","result":"PASS","evidence":"Run 7, save test and reviewed diff"}}}}
  ```

- **Tracker** must reflect a fresh read of each ticket in this repository, including every page of its direct dependents (`blocking`) and their prerequisites (`blockedBy`). Use exactly the fields below. Resolve conflicting observations before preparing the file.

  - Key each intended ticket by its decimal number. Include `number`, `state`, `stateReason` and `blocking`.
  - Use positive integer issue numbers throughout. For `OPEN`, the reason is `null` or `REOPENED`. For `CLOSED`, use `COMPLETED`, `NOT_PLANNED` or `DUPLICATE`.
  - Both `blocking` and `blockedBy` contain the original `totalCount` and the complete `nodes` list.
  - Each dependent contains `number` and `blockedBy`. It may also include `state` and `stateReason` together.
  - Each prerequisite contains `number`, `state` and `stateReason`. Shared dependents must have identical prerequisites under every intended ticket they depend on.

  After a separately authorised closure, supply a new snapshot and repeat the command with `--expect-closed 18` for that ticket. Repeat the flag for each authorised closure. Require `confirmed` and verify `CLOSED` with reason `COMPLETED`.

  ```json
  {"18":{"number":18,"state":"CLOSED","stateReason":"COMPLETED","blocking":{"totalCount":1,"nodes":[
    {"number":28,"blockedBy":{"totalCount":2,"nodes":[
      {"number":18,"state":"CLOSED","stateReason":"COMPLETED"},
      {"number":19,"state":"OPEN","stateReason":null}
    ]}}
  ]}}}
  ```

Read `delivery` with each criterion, `attention`, `closure` and `remaining`. Here ticket 28 still needs 19. Only completed prerequisites clear, and inconsistent delivery on a reviewed ticket keeps it outstanding. Exit 0 means verified delivery and consistent observations, even if a delivered ticket remains open. Exit 1 flags gaps, disputes or tracker discrepancies. Exit 2 means the assessment is unavailable. Keep the report private. This offline check cannot authenticate supplied data or authorise closure or further work.

## Full local verification

Set the following with `git config --local navvie.<key> <absolute-path>` in the public repository. These values stay in local Git configuration.

| Key | Purpose |
| --- | --- |
| `display` | Optional directory with Xvfb and xvfb-run if they are outside PATH |
| `archive` | Reviewed 564g ZIP for host checks |
| `evidence` | Private directory outside disposable checkouts. Defaults to the common Git directory's verification folder |
| `ide` | Workspace above, including the Win64 Lazarus 4.2 units under `tools/lazarus-lazarus_4_2` |
| `native` | Absolute path to the Free Pascal compiler that `lazbuild.local` uses for native Sketchboard builds. Defaults to `/usr/bin/fpc`. |
| `cross` | Local x86-64 Windows Free Pascal cross-compiler |

If your builder uses a different native compiler, set `git config --local navvie.native "$compiler"` to that executable. This setting selects the version probe only. The reported version must match the compiler used by the builder.

Run `tools/check-all` from the clean, selected, committed worktree. It requires matching installed copies of the guard and selector, validates publication, runs the editor, both host fixtures and export checks, exercises the two local builders and builds standalone Win64 Sketchboard. Check the printed evidence directory for status, tool versions, Git identity, input hashes, results and build receipts. A nonzero exit means a prerequisite or check failed. Builds remain in ignored local folders. Retain the external evidence when retiring a worktree.
