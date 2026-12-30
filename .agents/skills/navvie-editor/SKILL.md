---
name: navvie-editor
description: Use for Open Sketchboard changes to drawing objects, canvas gestures, scenery placement, undo, .sketchboard files, rendering or PDF and PNG exports. Includes investigating unexpected visual differences.
---

# Open Sketchboard editor

Start with the affected behaviour. Read only the linked sections and source needed for that change. Skip Templot setup for editor-only changes.

If a change affects Trackpad projection or other host behaviour, also [test the round trip](../../../src/host/README.md#try-the-round-trip) in the Templot 5 development host. Public checks use simulated callbacks.

## Match the change to its checks

Units are in `src/`. Each suite below maps to `src/tests/<name>_checks.lpr`. For editor changes, use the full [public checks](../../../src/VERIFICATION.md#public-verification-from-a-clean-clone).

| Change | What to preserve | Relevant suites |
| --- | --- | --- |
| [Scenery placement](../../../src/EDITOR.md#scenery-placement) | Follow tiles in `sbwindow.pas`, gestures in `sbcanvas.pas` and vector groups in `sbassets.pas`. Preview and cancellation leave the drawing and history unchanged. Drag or click to place. Only a centre on visible paper commits one independent, editable group at model scale in one Undo step. | `assets` for geometry and saved parts, `placement` for cancellation, zoom and pan, `window` for tile events |
| [Canvas edits](../../../src/EDITOR.md#draw-and-edit) | Check selection under nested transforms, layer order and Undo/Redo in `sbcanvas.pas`. A refused edit must preserve selection, document, revision and both history stacks. | `canvas` for gestures and history, `placement` for [edit limits](../../../src/VERIFICATION.md#editing-and-rendering-regressions) |
| [Save and reopen](../../../src/EDITOR.md#code-and-drawing-format) | Check version 1 JSON validation and file replacement in `sbmodel.pas`. Reopen a saved copy, edit its groups and verify embedded pictures and track placement. An interrupted save must preserve the previous file. | `model` for validation and interrupted saves, `canvas` for Willowbrook, `window` for portrait reopen |
| [Rendering and exports](../../../src/VERIFICATION.md#export-checks) | Check clipping, opacity and layer order in `sbpaint.pas`. Compare Preview with PNG and PDF. The Trackpad projection draws artwork without the captured track. | `paint` for Willowbrook and rotated content, `window` for portrait output, `overlay` for signed scales and alignment |

## Check a visual change

For a manual check, use a copy of [Willowbrook](../../../src/EDITOR.md#try-willowbrook). Move the shed, undo and redo, then save and reopen. Compare the same landmark in Preview and both exports. Check page orientation, label position, edges and transparency.

Use the [reviewed hashes](../../../tools/exports.txt) only for the fixed outputs of `tools/check`. The `paint` suite exports the unedited Willowbrook example. The `window` suite uses a separate portrait fixture. Compare both 300 dpi PNGs and the 1130-pixel Poppler render of the Willowbrook PDF.

1. For an unexpected mismatch, report `FAIL` with the revision, local changes, tool versions, affected file, expected and actual hashes. Keep the outputs and logs local.
2. Reproduce with the same inputs and toolchain on the approved base and candidate. If only `paint/plan.png` differs, inspect the PDF page and image reports, Poppler version and raster size. If the direct PNGs differ too, check the drawing, fonts and shared renderer.
3. Preserve the references. A manifest failure stops the run before editor tests. Report those as `NOT RUN`. Require independent approval for any intended reference change. Never refresh the manifest, expected results or hashes from the candidate to make a check pass.
