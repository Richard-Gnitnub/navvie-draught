# Templot 5 and Open Sketchboard

SB-ASSETS-R01 · Revision 0.4 · Templot 5 (564g) · Local integration candidate

In the patched application, **Sketchboard** on the Trackpad and **Program › Show sketchboard** both open the same Lazarus editor. Templot supplies a read-only copy of its calculated track. The Trackpad draws your artwork beneath its own live track. Both directions run in the same process using Pascal callbacks. The patch removes the external Sketchboard launch and swap-file exchange.

## Try the round trip

1. Start with a visible, calculated control template or a plan with background templates. Open **Sketchboard**. If the storage box is empty, the control stays on the pad without being added to the box.
2. Choose **Polygon** and the **Platform** style. Click the corners alongside the line and press Enter. Drag a **Halt** onto the platform. With **Show on Trackpad** checked, choose **Back to Trackpad**. The platform and halt should appear beside the track. The [scenery guide](../EDITOR.md#illustrate-a-plan-from-scratch) covers the rest of the drawing tools.
3. Pan and zoom. The platform should follow the same model coordinates as the siding. Press **Alt+End** on the Trackpad or choose **Trackpad › Show / hide sketchboard items on trackpad**. The editor checkbox follows the toggle. Edits while hidden stay hidden. Choosing the toggle with no artwork opens the editor.
4. Change the siding in Templot, return to Sketchboard and choose **Refresh track**. This replaces the captured track while preserving the artwork and page placement. Refresh is explicit so that a change on the pad cannot silently replace the drawing's track.
5. Save a `.sketchboard` file to keep the work across sessions. Reopen it with the corresponding Templot plan. The BOX file does not include the drawing. Check the plan and origin match before refreshing the track.

Closing the linked editor hides it. Opening it again restores the drawing and undo history. A new drawing or file replaces the current one. Unsaved changes trigger a prompt before replacement and on normal Templot exit, including when the editor is hidden. Cancelling the save prompt keeps Templot open. Forced process termination cannot guarantee a prompt.

### Check template selection

On a private plan copy, store three distinguishable backgrounds, select two as a template group and move the visible control to a fourth position. Open [Templates…](../EDITOR.md#choose-templates-and-fit). Record the listed IDs, rail positions and model limits before applying. Switch between all backgrounds, the template group and the control with the same background frame. Then change only the fit. Check that no new rails appear. Withdraw a stored background and refresh. Compare the result with the Trackpad and check that artwork and placement are unchanged.

Repeat in detail with a stored 3,630 mm curve and a 2,000 mm control. Choose **Backgrounds and control**, fit to the control and check both curves. Isolate the control and record its geometry. Restore **Backgrounds and control** before withdrawing the old background. Refresh and compare the remaining curve with the isolated control. Try empty storage, an empty template group, missing shapes and an unset boundary separately. Each should explain the missing input and allow cancellation. Request a control diagram and check both cancellation and the detail preview. Compare template counts and the original BOX digest after the session.

## Build a separate Windows candidate

Use a dedicated development copy of the reviewed source. Leave installed programs and the source archive unchanged. This patch targets `T5_FILES_564G_11_AUG_2026.zip` with SHA-256 `751a1a07c408375765e84aa99dcbd7967df76559feb07ebad000fc6ca0c1d585`. Other releases need their own compatibility checks.

1. From the clean source directory containing `pad_unit.pas`, apply `host/564g.patch`. Copy the five `sb*.pas` units and `host/open_sketchboard.inc` into that directory. To perform this step with Git and PowerShell, set `$editor` to the absolute path of the unpacked editor and run the commands below. PowerShell is only used here for source preparation.
   ```powershell
   $units = 'sbmodel.pas','sbpaint.pas','sbassets.pas','sbcanvas.pas','sbwindow.pas','host\open_sketchboard.inc'
   foreach ($unit in $units) {
       if (!(Test-Path (Join-Path $editor $unit))) { throw "Missing source $unit" }
       if (Test-Path (Split-Path $unit -Leaf)) { throw "Target already contains $unit" }
   }
   git apply --check --ignore-space-change "$editor\host\564g.patch"
   if ($LASTEXITCODE -ne 0) { throw "Source does not match the 564g patch" }
   git apply --ignore-space-change "$editor\host\564g.patch"
   if ($LASTEXITCODE -ne 0) { throw "Patch failed" }
   foreach ($unit in $units) { Copy-Item (Join-Path $editor $unit) . -ErrorAction Stop }
   ```
2. Open `OpenTemplot2026_564.lpi` in Lazarus. Use **Default** with the Windows target and matching packages. Confirm the destination is the development copy's `TEMPLOT5_OUTPUT` folder. Debug and Release in the archive specify absolute paths.
3. Build with the normal LCL, Printer4Lazarus, FrameViewer09, indylaz and Synapse units, FPC's JSON, imaging and PDF libraries, and the Lazarus AggPas sources. The patch adds `$(LazarusDir)\components\aggpas\src` to Other Unit Files. The host retains Free Pascal's Delphi syntax mode for its existing sources. The new editor units use Object Pascal mode. No Delphi compiler, commercial drawing library, Python or Qt runtime is required by this integration.
4. Run the development copy with the normal Templot support files. The included editor needs no separate program entry point, form creation step or helper executable. For **Open Willowbrook example**, copy `examples/willowbrook.sketchboard` to the `examples` folder beside the executable.

## Interface and scope

- `sbassets.pas` defines the scenery in model millimetres. Placement scales each independent vector group using the captured drawing's paper-to-model ratio. The transient pointer preview stays outside the document and Trackpad. Committed groups follow the same save, export and redraw paths as hand-drawn artwork.

- `pad_unit.pas` includes `open_sketchboard.inc`. On the GUI thread, `CaptureTrack` returns a fresh `TJSONObject` owned by the caller and frees partial output on failure. It never stores a template, rebuilds the model, retains a pointer to track buffers or writes a BOX.
- The default `CaptureTrack` snapshot contains integer `version` 1, `rails` and `sleepers`. Each path consists of integer [x,y] points in hundredths of a model millimetre. X increases right and Y up. Empty track, inconsistent coordinate arrays, excessive coordinates and more than one million points are rejected.
- The optional `CapturePlan` callback follows the same ownership and read-only rules. It returns a [version 2 snapshot](../EDITOR.md#code-and-drawing-format) for an explicit selection. Only drawn templates supply paths and identity labels. A separate fit can use the drawn templates, all backgrounds, a template group, the visible control, background shape limits or the export boundary. Detail and diagram measure the same underlying geometry. Diagram output pairs stock rail faces 0 and 3 per template and omits timbers.
- The 564g source in `math_unit.pas` 2535–2571 identifies rail faces 0–15 and K-crossing checks 26–29. `keep_select.pas` 9118–9145 and 9182–9207 show where the control Y datum is applied. Background coordinates already include it. `export_draw_unit.pas` 545–554 and 2377–2390 identify the four-corner timber fills 203, 233 and 293. The capture excludes a hidden control, dummy templates, rail-foot helpers, centre lines, adjacent guides, unused storage entries and background shapes.
- A reloaded BOX can leave a visible control copy of a stored template. Capture omits that copy only if every rail and timber path matches one complete background template after the Y datum offset. A single changed endpoint or timber corner retains the entire control. Duplicate background templates remain intact.
- The two integer-buffer accessors in `math_unit.pas` 43876–43912 use `PtrUInt` for addresses in the patched source. This prevents truncation of 64-bit pointers, preserving the existing integer data layout. This change covers these two accessors only.
- `UpdateArtwork` sets the existing menu checkmark and queues `redraw_pad(True, False)` without adding a rollback entry, cancelling adjustments or unhiding the control. The menu calls `SetTrackpadVisibility` to update the editor without recursively firing its callback.
- `grid_unit.pas` draws artwork immediately after the paper fill on both the off-screen drawing and the fixed backdrop. For model coordinates in millimetres, the screen location is `(ex - gx + x * fx, by - gy + y * fy)`. The host sets `fy = -fx` in `math_unit.pas` 17512–17533. The editor inverts the saved page placement to recover model coordinates. Only artwork returns, with the host grid, templates and tools drawn afterwards. Templot printing, legacy drawing conversion and import of artwork as editable track geometry are outside this patch.
- `control_room.pas` checks `CanCloseSketchboard` on normal quit after Templot's confirmation and preferences check. Cancelling the editor prompt also clears the flag read by the Trackpad's close handler. The Trackpad owns the linked form, and destroying it releases the drawing.

## Independent Linux checks

```sh
xvfb-run -a env SB_LCL=1 host/check.sh ~/Downloads/T5_FILES_564G_11_AUG_2026.zip
```

This command checks the archive hash and applies the patch to six temporary file copies. The fixture compiles only the new Pascal code and stand-ins for the host, using FPC and Lazarus GTK2 on a private Xvfb display. Set `LAZARUS_DIR` if it differs from `/usr/lib/lazarus/default`. Omit the archive argument to skip the source patch checks. Omit `SB_LCL=1` for a console-only run.

| Requirement | Check | Expected result |
|---|---|---|
| SB-001, SB-002, SB-010, SB-014, SB-018 | AT-01, AT-04, AT-07, AT-08 | Exact signed rail and timber coordinates, hidden control excluded, unchanged buffers, no new storage entry, independent capture, safe rejection of invalid input and unchanged placement on refresh. |
| SB-015, SB-019, SB-021 | AT-09, AT-11 | Standard button and menu reach the editor. No legacy launch or swap-file path remains. The patch retains the three AggPas paths and uses pointer-sized addresses in both buffer accessors. |
| SB-022 | AT-12 | Both host drawing paths use signed scales. A known model rectangle lands at the expected pixels over blue paper. |
| SB-023 | AT-13 | Both visibility controls stay synchronized. Hidden edits remain hidden. Undo, deleting the last item and replacing the document update the artwork. |
| SB-020, SB-024 | AT-10, AT-14 | Artwork survives hide, reopen and file round trip. Quit can be cancelled with the editor visible or hidden. Owner destruction clears the link. |

The suite also rejects inclusion of a hidden control, duplication of an exact control copy, loss of a one-corner or one-endpoint change, missing sleepers, a wrong Y datum scale, mirrored Y projection, narrowed pointer arithmetic, missing redraw and broken visibility callbacks. For a full application check, use an isolated copy of a representative BOX file. Compare template counts, origin, a known landmark, the source file digest and normal quit handling before and after the round trip. See [verification](../VERIFICATION.md) for tested configurations, results and remaining limits.
