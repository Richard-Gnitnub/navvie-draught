# Verify Open Sketchboard 0.4

Run these commands from the repository root in Bash on x86-64 Linux. The reference environment uses Lazarus 3.0 with GTK2 and source units, Free Pascal 3.2.2, DejaVu fonts, Poppler tools, Xvfb, xauth and Git. Set `L` to the Lazarus installation if it differs.

## Build and run the seven editor suites

```bash
set -euo pipefail
cd src
sha256sum -c review/SHA256SUMS
L=${L:-/usr/lib/lazarus/3.0}
mkdir -p build/checks
lazbuild --pcp="$PWD/build/pcp" --lazarusdir="$L" --no-write-project --widgetset=gtk2 sketchboard.lpi
for suite in assets canvas model overlay paint placement window; do
  fpc -B -gl -gh -Criot -Sa -Fu. -Fu"$L"/lcl/units/x86_64-linux{,/gtk2} \
    -Fu"$L/components/lazutils/lib/x86_64-linux" -Fu"$L/packager/units/x86_64-linux" \
    -Fu"$L/components/aggpas/src" -FUbuild/checks -FEbuild/checks "tests/${suite}_checks.lpr"
  HEAPTRC='haltonnotreleased skipifnoleaks' xvfb-run -a -s '-screen 0 1600x1000x24' "build/checks/${suite}_checks"
done
```

The suites cover the scenery groups, canvas interactions, file validation and undo, Trackpad alignment, picture rendering, symbol placement and native window behaviour. The manifest covers the 23 editor inputs, including the example, host patch and guides. It excludes this page and the manifest itself.

### Editing and rendering regressions

- Selection must retain a four-pixel margin under stretching, shearing and nested transforms. A flat ellipse must only hit its segment. A grouped line must remain selectable when each transform is invertible but the combined determinant rounds to zero.
- Reject edits that exceed object, nesting, transform or picture limits before changing the drawing, selection, revision or either history stack. Five 12-megapixel pictures must still support Undo after a sixth import or a duplicate is refused.
- Before recording an edit, check the complete proposed drawing against the 64 MiB limit in the saved JSON. This includes separators and the copy offset. A picture import or duplicate one byte over must leave both history stacks, selection, revision and drawing intact. A copy at exactly the limit must succeed.
- On a full sheet, reject any growth from grouping, ungrouping, moving between layers, transforming, refitting, changing appearance or lettering, or refreshing the track. Deletion must still work so an oversized drawing can be recovered.
- Scenery must survive a save-format round trip at track scales from 1e-8 through 1e-6. Each individual transform must remain invertible.
- Off-page shapes must stay invisible even when projected coordinates exceed the rasterizer’s fixed-point range. Fills and strokes crossing the viewport must retain their visible portions.

## Check the integration

Continue from `src`. For the callback fixture alone, run the command below without an archive.

```bash
xvfb-run -a env SB_LCL=1 LAZARUS_DIR="$L" host/check.sh
```

For the full fixture and patch check, supply a local copy of the 564g source ZIP. The script checks its digest, applies the patch to six temporary files and tests the launch, both drawing paths, pointer widths and quit guard. Keep the archive outside the repository.

```bash
xvfb-run -a env SB_LCL=1 LAZARUS_DIR="$L" host/check.sh "$HOME/Downloads/T5_FILES_564G_11_AUG_2026.zip"
```

The fixture uses stand-ins for host data. To exercise the actual Windows application, follow the [separate build and round trip](host/README.md).

## Inspect the exports

```sh
pdfinfo build/paint/willowbrook.pdf
pdfinfo build/portrait.pdf
pdfimages -list build/paint/willowbrook.pdf
```

Expect single A4 pages, 842 × 595 points for Willowbrook and 595 × 842 points for portrait. The reference Willowbrook PDF contains 20 images and 20 soft masks. The 300 dpi PNGs measure 3508 × 2481 pixels and 2481 × 3508 pixels respectively.
