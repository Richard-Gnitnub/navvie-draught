# Verify Open Sketchboard 0.4

Run these commands from the repository root in Bash on x86-64 Linux. The reference environment uses Lazarus 3.0 with GTK2 and source units, Free Pascal 3.2.2, DejaVu fonts, Poppler tools, Xvfb, xauth and Git. Set `L` to the Lazarus installation if it differs.

## Run from the repository root

```sh
tools/check
tools/check-host "$archive"
tools/check-all
```

Choose the level you need. Use Python 3.10+ with assertions enabled. Each command builds fresh inputs under the ignored build directory. Evidence goes outside the worktree. See [local setup](../tools/README.md) for prerequisites and the interactive PyCharm tests.

- `tools/check` verifies the 23-entry manifest, builds Sketchboard, runs seven editor suites and five callback checks without the host, checks exports and tests the selector and publication guard against disposable local repositories.
- `tools/check-host` also checks a local 564g ZIP with unzip. Set `archive` to its absolute path or omit the argument to use the local configuration. The pinned digest must match. The patch applies to six temporary files. The combined run must match [all 16 expected results](../tools/results.txt), including the launch, drawing paths, pointer widths, quit guard and deliberate mutations.
- `tools/check-all` requires the private maintainer setup and adds publication preflight and local application builds. The host fixture uses stand-ins. Exercise the [real application](host/README.md) separately.

### Public verification from a clean clone

Run `tools/check` without arguments. No host download, private register, IDE setup or local Git configuration is needed. Put the required tools, including `tar`, on `PATH`. The status records skipped private and interactive checks as `NOT RUN`, missing prerequisites as `BLOCKED` and failed comparisons as `FAIL`. A missing `tar` stops the run at `BLOCKED prerequisites`. Failure to unpack the reviewed inputs reports `FAIL staging`. Both blocked and failed runs exit nonzero. The evidence log records the Git revision, working state and tool versions.

The ten [public licence and copyright files](../tools/notices.txt) must match their independently reviewed names and hashes. This checks that the notices are intact. Distribution still requires a provenance review. The worktree and publication tests must each emit their own exact reviewed result. An empty result or a duplicate of the other suite's result causes `FAIL safeguards`.

To exercise rejection cases, run `python3 -B tools/test_public.py` with the same tools on `PATH`. It checks the committed `HEAD` in a disposable local clone, excluding uncommitted work. It tests missing prerequisites, failed extraction, absent or damaged notices, a changed input, an omitted result, empty and duplicated safeguard tests and a damaged raster. Run it separately from the normal build. Never refresh an expectation from a candidate under test.

### GitHub Actions

[Navvie Draught Public Checks](../.github/workflows/public-checks.yml) is one advisory job for pull requests targeting `main` and pushes to `main`. For a pull request, compare the recorded head with the tested merge commit. A push tests the pushed commit. Each job uses a fresh Ubuntu 24.04 runner, checks out public source with read-only permissions and runs `tools/check`. The package constraints allow Ubuntu security revisions. Compare the recorded package versions when investigating a difference.

Before reporting success, the job checks that each PDF report shows [one unrotated A4 page in the expected orientation](#export-checks) and that all 20 Willowbrook images and 20 soft masks appear on page 1. Missing, empty or contradictory reports fail the job even when the rendering hashes match.

The job reports a failing stage or the three verified export hashes and a result summary. Raw build output and evidence stay on the disposable runner. No shared cache, artifact upload, private register, host archive or IDE setup is involved. The simulated callbacks do not verify the real Templot 5 application.

For a local regression test, review the committed workflow first. With the public prerequisites and PyYAML installed, run `python3 -B tools/test_public.py --workflow`. It executes the verification step in a disposable clone of `HEAD`, without installing packages or contacting GitHub. It checks a damaged Willowbrook example, a clean build, skipped callbacks and empty results. It also replays the same hashes with missing, empty or incorrect PDF reports. Run the ordinary rejection suite separately.

Before requiring this check, record two fresh hosted runs with the same tested commit and matching [export hashes](../tools/exports.txt). Verify a separate, reviewed change to the public example fails at the manifest stage. Keep that change out of the merge. Investigate any mismatch without changing the reference files. The owner decides when to require the check.

### Export checks

The reference exports are single A4 pages, 842 × 595 points for Willowbrook and 595 × 842 points for portrait. Willowbrook has 20 images and 20 soft masks. The 300 dpi PNGs measure 3508 × 2481 pixels and 2481 × 3508 pixels. The two PNGs and the Willowbrook PDF rendered with Poppler at 1130 pixels must match the [reviewed reference hashes](../tools/exports.txt). Investigate rendering differences before changing any reference.

The suites cover the scenery groups, canvas interactions, file validation and undo, Trackpad alignment, picture rendering, symbol placement and native window behaviour. The manifest covers the 23 editor inputs, including the example, host patch and guides. It excludes this page and the manifest itself.

### Editing and rendering regressions

- Selection must retain a four-pixel margin under stretching, shearing and nested transforms. A flat ellipse must only hit its segment. A grouped line must remain selectable when each transform is invertible but the combined determinant rounds to zero.
- Reject edits that exceed object, nesting, transform or picture limits before changing the drawing, selection, revision or either history stack. Five 12-megapixel pictures must still support Undo after a sixth import or a duplicate is refused.
- Before recording an edit, check the complete proposed drawing against the 64 MiB limit in the saved JSON. This includes separators and the copy offset. A picture import or duplicate one byte over must leave both history stacks, selection, revision and drawing intact. A copy at exactly the limit must succeed.
- On a full sheet, reject any growth from grouping, ungrouping, moving between layers, transforming, refitting, changing appearance or lettering, or refreshing the track. Deletion must still work so an oversized drawing can be recovered.
- Scenery must survive a save-format round trip at track scales from 1e-8 through 1e-6. Each individual transform must remain invertible.
- Off-page shapes must stay invisible even when projected coordinates exceed the rasterizer’s fixed-point range. Fills and strokes crossing the viewport must retain their visible portions.
