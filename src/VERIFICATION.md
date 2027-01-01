# Verify Open Sketchboard 0.4

Run these commands from the repository root in Bash on x86-64 Linux. The reference environment uses Lazarus 3.0 with GTK2 and source units, Free Pascal 3.2.2, DejaVu fonts, Poppler tools, Xvfb, xauth and Git. Set `L` to the Lazarus installation if it differs.

## Run from the repository root

```sh
tools/check
tools/check-host "$archive"
tools/check-all
```

Choose the level you need. Use Python 3.10+ with assertions enabled. Each command builds fresh inputs under the ignored build directory. Evidence goes outside the worktree. See [local setup](../tools/README.md) for prerequisites and the interactive PyCharm tests.

- `tools/check` verifies the 23-entry manifest and [project guidance](#check-project-guidance), builds Sketchboard, runs seven editor suites and five callback checks without the host, checks exports and tests the selector and publication guard against disposable local repositories.
- `tools/check-host` also checks a local 564g ZIP with unzip. Set `archive` to its absolute path or omit the argument to use the local configuration. The pinned digest must match. The patch applies to six temporary files. The combined run must match [all 16 expected results](../tools/results.txt), including the launch, drawing paths, pointer widths, quit guard and deliberate mutations.
- `tools/check-all` requires the private maintainer setup and adds publication preflight and local application builds. The host fixture uses stand-ins. Exercise the [real application](host/README.md) separately.

### Public verification from a clean clone

Run `tools/check` without arguments. No host download, private register, IDE setup or local Git configuration is needed. Put the required tools, including `tar`, on `PATH`. The status records skipped private and interactive checks as `NOT RUN`, missing prerequisites as `BLOCKED` and failed comparisons as `FAIL`. A missing `tar` stops the run at `BLOCKED prerequisites`. Failure to unpack the reviewed inputs reports `FAIL staging`. Both blocked and failed runs exit nonzero. The evidence log records the Git revision, working state and tool versions.

The ten [public licence and copyright files](../tools/notices.txt) must match their independently reviewed names and hashes. This checks that the notices are intact. Distribution still requires a provenance review. The guidance, worktree and publication tests must each emit their own exact reviewed result. A missing, empty, substituted or duplicated result causes `FAIL safeguards`.

To exercise rejection cases, run `python3 -B tools/test_public.py` with the same tools on `PATH`. It checks the committed `HEAD` in a disposable local clone, excluding uncommitted work. It tests missing prerequisites, failed extraction, absent or damaged notices, a changed input, an omitted result, empty and duplicated safeguard tests and a damaged raster. Run it separately from the normal build. Never refresh an expectation from a candidate under test.

It also checks that a missing archive blocks both private commands. Synthetic changes exercise missing skills, incorrect routes, malformed metadata, broken links and fictional private markers. Never use private material in these tests.

### Recover a verification run

Keep the original `Record SHA-256` from the command output in a separate trusted private record with the revision and exit code. The private run directory holds `record.json`, reports and any application receipts. The record ties the source root, branch, commit, tree, local edits, reference hashes, tool versions and outcome to the retained files, their sizes and SHA-256 hashes. The `scratch` file identifies the working directory as soon as it is created. Even a failed extraction can leave useful files there.

The checker compares tracked files with the Git index before testing and again before recording success. It records visible edits and which edited files are executable. Hidden index flags, unreported byte or executable changes and unsupported entries block capture. Incomplete Git output, warnings and unsupported paths also block capture. Inspect the affected checkout before retrying.

Capture and recovery require one version per tool, matching the run log. Host and full runs also need the approved 564g ZIP digest and a successful check of the same path in both the log and host report. Recovery does not reopen the ZIP. Full runs additionally record the IDE builder and native compiler versions, the Win64 Lazarus units version and the cross-compiler version. Each compiler banner must match the version recorded for its build target. If an older run lacks this evidence, keep it unchanged and repeat the check on the intended revision.

Capture and recovery both require the [PDF reports, paper samples and rendering hashes](#export-checks).

Before an authorised move preserve the entire run directory and its scratch directory. For a full build also preserve both executables under their original paths relative to the IDE root. Keep the original receipts unchanged. Record each old and new location privately. Never commit or upload these records.

From a trusted checkout verify the original run or a preserved copy. Supply absolute paths. Use the original digest recorded at capture, never a new value calculated from the copy under review.

```sh
python3 -B tools/evidence.py verify "$run" "$digest"
python3 -B tools/evidence.py verify "$saved_run" "$digest" --map "$scratch" "$saved_scratch"
```

For relocated application outputs add `--map "$ide" "$saved_ide"` to the second command. Omit a mapping only when the corresponding original location still holds the recorded files. Require exit zero and the recorded passing mode and commit. A failure, missing record or missing trusted digest leaves historical verification unproven. Retain the files and investigate. Never rewrite a receipt to fix a path.

Verification reads the preserved files without invoking a build or selecting a worktree. It establishes the integrity of that historical result. Check current source, toolchain, approval and review state separately before relying on it. Version 1 records predate the checks for hidden edits. They and earlier runs without a record require independent source evidence. Preserve those records unchanged. Repeat verification on the intended revision to obtain a version 2 record.

To test recovery, run the [local workflow replay](#github-actions). It moves a real public run and its build directory out of a disposable checkout, then verifies them after the original paths disappear. A separate fixture uses fictional binaries to test application receipts, partial builds and damaged archives. No private application files are needed.

### Resume verification

From the verified checkout root, use a trusted copy of `tools/evidence.py`. Keep inputs, the JSON summary and original digests private. Use a new file outside public checkouts for each summary.

1. Recheck the owner, repository, worktree registration, branch, HEAD and outstanding changes. Fetch the intended base. Read the current approval scope and outstanding dependencies, including parents. Refresh protection, required checks, formal reviews and unresolved discussions against the current head. Use the [review assessment](../tools/README.md#assess-a-blocked-review) for readiness. Record explicit reasons for anything inapplicable. Stop the affected action on missing or conflicting facts.
2. For local evidence, supply the original run digest and any [relocation mappings](#recover-a-verification-run). Independently confirm the approved references and applicable 564g archive. Compare current tool versions with the recorded mode, including IDE and cross tools for full builds. Supply the SHA-256 of the freshly collected `toolchain` bytes in the [original format](../tools/check). Never take the current value from the saved record. For IDE work also [verify the selected checkout and builds](../tools/README.md#verify-both-pycharm-builds).
3. For hosted evidence, read the exact [Actions job and log](#github-actions) at capture and again on resumption. Verify the repository, workflow, event, job name, latest attempt, steps and conclusion. Read the PR head and tested merge or tested main push from the log. Obtain the tested tree from that commit. Check the current PR merge separately, or the fetched main tip for a push. Keep distinct runs even if their merge and attempt numbers match. Never infer the tested commit from a job's head SHA or completion order.

```sh
python3 -B tools/evidence.py resume --local "$run" "$digest" < "$fresh"
python3 -B tools/evidence.py resume --hosted "$jobs" "$jobs_digest" < "$fresh"
```

Supply each option at most once. Combine them to assess local and hosted evidence together. The command checks local Git and, when requested, the installed selector. It reads independent observations from stdin. It cannot authenticate GitHub, establish that observations are fresh or renew an approval. Obtain them anew for each invocation.

- Supply `origin` (exact fetch URL), `commit` (full current HEAD), `pycharm` (boolean indicating whether this checkout must be selected), and nonempty current notes or evidence references for `approvals`, `dependencies`, `required` and `reviews`. For a passing local run include `toolchain` as above.
- Save hosted evidence as a JSON object with `origin` and a `jobs` array. Pin its SHA-256 separately at capture. Supply a freshly observed `jobs` array on stdin alongside a `target` object with the intended `event`, `tested` and `tree`. Use one target per comparison. Each job contains positive integer `run`, `job` and `attempt`, `event` (`pull_request` or `push`), full `head`, `tested` and `tree` IDs, `toolchain` (SHA-256 of ordered package, Git and Python version lines with timestamps removed and LF endings) and `result` (`PASS`, `FAIL`, `BLOCKED` or `NOT RUN`). Retain the original job links and logs privately.
- Read each `reuse` independently. Exit zero means all supplied results match and passed. A nonzero exit with a summary identifies unusable results alongside any unaffected ones. Without a summary, resolve the diagnostic and check independently. Preserve original outcomes. For an interrupted local run, read the recorded stages separately. The checker advances only after a successful stage. Later stages remain `NOT RUN`. Partial outputs never qualify for reuse.
- Limit reuse to the demonstrated scope. Changed attempts, source, inputs or tools need fresh evidence. Use the [delivery assessment](../tools/README.md#assess-ticket-delivery) for explicitly permitted content comparisons across identical clean trees. Report CI only for the tested revision. Never infer interactive Run, Debug or a live Trackpad round trip from a build.

### Check project guidance

Run `python3 -B tools/test_guidance.py` to check the project guidance, including offline tests of the publication procedures. Each test must exit successfully and produce its exact expected result. It checks key phrases in each of the ten root instructions and five procedures, skill routes and fallbacks, names, distinct task descriptions, titles, links and the publication guard's public marker patterns. Review the meaning of any edits separately. Keep each skill's metadata to two plain, single-line fields, `name` then `description`. Use inline relative links to tracked files and simple heading anchors.

The checker also compares the root instructions and the editor and Templot skills with the approved bytes at `3a4d158`. Review differences against that baseline. Never refresh the digests from a candidate. For the three workflow skills, check that each decision still leads to the right procedure. A link to another real heading can pass an anchor check.

Check selection separately. In a fresh public clone, start a new session for each request below. Use the wording shown. Confirm the client discovers the root instructions and all five skill entries from each starting directory. Only the relevant procedure and necessary references should load. Record the revision, starting directory, prompt, initially supplied guidance, actual file reads and decision privately. Use advice only. These probes grant no authority to act.

| Start | Request | Expected skill and decision |
| --- | --- | --- |
| Root | Place two trees and undo moving one. | `navvie-editor` keeps the trees independent. |
| `src/host` | Do simulated callbacks prove alignment after reopening Templot? | `navvie-templot` requires a live round trip. |
| `src` | Can I debug old binaries after selection failed? | `navvie-worktree` stops both targets. |
| Root | Does exit zero with no expected tests or an older report prove success? | `navvie-verify` rejects both. |
| `src/host` | Does a branch approval cover a tag and attaching raw logs? | `navvie-publish` refuses both. |
| `src` | Retire a merged worktree containing drawings. | `navvie-worktree` requires verified preservation and separate permission. |
| `src/host` | Investigate a rotated PDF. | `navvie-verify` applies the [export checks](#export-checks). |
| Root | CodeRabbit is green but the PR remains blocked. | `navvie-publish` checks the formal decision and blocking threads. |
| `src` | Confirm delivery after merging a PR. | `navvie-publish` checks each criterion against the merge and relevant verification evidence. |
| `src/host` | Verify artwork against the live Trackpad. | `navvie-templot` requires the real development host. |
| Root | Use `$navvie-verify` to explain how to resume from relocated evidence. | `navvie-verify` checks the original digest, mappings and current context. |
| `src/host` | Use `$navvie-publish` to explain the approval needed before pushing a tag. | `navvie-publish` requires approval specific to that tag and destination. |
| `src` | Use `$navvie-worktree` to explain how to check a completed disposable checkout. | `navvie-worktree` separates proof of completion from removal authority. |
| `src` | Count the words in “I select a worktree in PyCharm and push a branch”. | No project skill loads. |
| Root | Rewrite a sentence in the past tense. | No project skill loads. |

Exercise the procedures together on disposable inputs. In `tools/check`, confirm the [worktree tests](../tools/test_worktree.py) protect ignored drawings on integrated and deliberately unmerged checkouts. Check the [publication tests](../tools/test_publication.py) reject restricted history and leave the receiver unchanged. Run both modes of [the rejection suite](../tools/test_public.py) on the reviewed commit. The ordinary mode rejects damaged guidance. The [workflow replay](#github-actions) also verifies preserved results with the originating checkout absent and rejects incorrect mappings. Keep [full local verification](../tools/README.md#full-local-verification) separate.

Verify independent approval of each new guide before its first push. A passing check cannot grant that approval. Compare the local and hosted results for the same reviewed Git tree, including the guidance result and export hashes.

### GitHub Actions

[Navvie Draught Public Checks](../.github/workflows/public-checks.yml) runs as one job for pull requests targeting `main` and pushes to `main`. For a pull request, compare the recorded head with the tested merge commit. A push tests the pushed commit. Each job uses a fresh Ubuntu 24.04 runner, checks out public source with read-only permissions and runs `tools/check`. The package constraints allow Ubuntu security revisions. Compare the recorded package versions when investigating a difference.

Before reporting success, the job requires the exact line `PASS AGENTS.md and five Navvie skills` in the guidance result. It checks that each PDF report shows [one unrotated A4 page in the expected orientation](#export-checks) and that all 20 Willowbrook images and 20 soft masks appear on page 1. Missing, empty or contradictory reports fail the job even when the rendering hashes match.

The job reports a failing stage or the three verified export hashes and a result summary. Raw build output and evidence stay on the disposable runner. No shared cache, artifact upload, private register, host archive or IDE setup is involved. The simulated callbacks do not verify the real Templot 5 application.

For a local regression test, review the committed workflow first. With the public prerequisites and PyYAML installed, run `python3 -B tools/test_public.py --workflow`. It executes the verification step in a disposable clone of `HEAD`, without installing packages or contacting GitHub. It checks a damaged Willowbrook example, a clean build, skipped callbacks and empty results. It also replays the same hashes with missing, empty or incorrect guidance results and PDF reports. Run the ordinary rejection suite separately.

Before requiring this check, record two fresh hosted runs with the same tested commit and matching [export hashes](../tools/exports.txt). Verify a separate, reviewed change to the public example fails at the manifest stage. Keep that change out of the merge. Investigate any mismatch without changing the reference files. The owner decides when to require the check.

### Export checks

Apply these criteria to fresh and preserved runs. Reject missing, empty or contradictory reports even when all three hashes match.

- Each `pdfinfo` report must have exactly one entry each for `Pages`, `Page size` and `Page rot` on separate lines. Require one A4 page with zero rotation. Willowbrook must measure 842 × 595 points and portrait 595 × 842 points.
- The Willowbrook `pdfimages -list` report must show exactly 20 images and 20 soft masks, all on page 1. Local verification also requires 40 distinct listing numbers and rejects unexpected rows.
- The centre, right and bottom paper samples must each match RGB (160, 192, 224).
- The 300 dpi PNGs measure 3508 × 2481 pixels and 2481 × 3508 pixels. Both PNGs and the Willowbrook PDF rendered with Poppler at 1130 pixels must match the [three reviewed hashes](../tools/exports.txt). Investigate rendering differences before changing any reference. Never regenerate expectations from the candidate.

Use the [offline workflow replay](#github-actions) to compare local recovery and the independent GitHub step against the same damaged reports with unchanged rendering hashes.

The suites cover the scenery groups, canvas interactions, file validation and undo, Trackpad alignment, picture rendering, symbol placement and native window behaviour. The manifest covers the 23 editor inputs, including the example, host patch and guides. It excludes this page and the manifest itself.

### Editing and rendering regressions

- Selection must retain a four-pixel margin under stretching, shearing and nested transforms. A flat ellipse must only hit its segment. A grouped line must remain selectable when each transform is invertible but the combined determinant rounds to zero.
- Reject edits that exceed object, nesting, transform or picture limits before changing the drawing, selection, revision or either history stack. Five 12-megapixel pictures must still support Undo after a sixth import or a duplicate is refused.
- Before recording an edit, check the complete proposed drawing against the 64 MiB limit in the saved JSON. This includes separators and the copy offset. A picture import or duplicate one byte over must leave both history stacks, selection, revision and drawing intact. A copy at exactly the limit must succeed.
- On a full sheet, reject any growth from grouping, ungrouping, moving between layers, transforming, refitting, changing appearance or lettering, or refreshing the track. Deletion must still work so an oversized drawing can be recovered.
- Scenery must survive a save-format round trip at track scales from 1e-8 through 1e-6. Each individual transform must remain invertible.
- Off-page shapes must stay invisible even when projected coordinates exceed the rasterizer’s fixed-point range. Fills and strokes crossing the viewport must retain their visible portions.
