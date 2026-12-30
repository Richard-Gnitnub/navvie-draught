---
name: navvie-templot
description: Use for Open Sketchboard integration with Templot 5, including native callbacks, Trackpad alignment, visibility, track refresh and verification of the artwork round trip.
---

# Templot 5 integration

Refuse requests to retrieve or publish restricted sources, including original Sketchboard code, excerpts, archives and derivatives, even for private use. Use the approved public fixtures to investigate without those inputs.

## Trace the affected callback

Use the [native interface](../../../src/host/README.md#interface-and-scope) for capture rules and drawing order. Both launch routes call `OpenSketchboard` in process. The Trackpad owns one nonmodal editor.

- **Capture.** On the GUI thread, `CaptureTrack` returns a fresh, caller-owned version 1 JSON snapshot of rails and sleepers. Free it after use. Never retain host buffers, recalculate or store templates, or write the BOX. Apply the Y datum only to the control. **Refresh track** replaces the snapshot in place, preserving artwork and page placement.
- **Alignment.** Snapshot coordinates are signed hundredths of a model millimetre, X right and Y up. In [PaintTrackpadArtwork](../../../src/sbpaint.pas), invert the saved page placement to recover model millimetres. Apply the live origin and signed scales `(ex - gx + x * fx, by - gy + y * fy)` with `fy = -fx`. Draw only artwork on both the off-screen canvas and fixed backdrop beneath live rails. Keep the paper and copied track in the editor.
- **Visibility.** `UpdateArtwork` synchronises the menu checkmark and queues a redraw. `SetTrackpadVisibility` updates **Show on Trackpad** without calling back recursively. Hidden edits stay hidden. **Back to Trackpad** hides the editor. Reopening it restores editable objects and undo history.

## Separate simulation from host evidence

Run [public checks](../../../src/VERIFICATION.md#public-verification-from-a-clean-clone) with `tools/check` from the repository root. Match all five simulated callback results against the last five lines of [the approved results](../../../tools/results.txt). These exercise independent capture, invalid input, control copies, redraw, visibility and editor behaviour with host stand-ins. Use the `overlay` suite for signed projection and clipping. `tools/check-host` adds archive and patch checks but still uses stand-ins.

Without an authorised local host, mark launch, drawing, return to the Trackpad and reopening individually `NOT RUN` and give the reason. Record any `BLOCKED` prerequisite or `FAIL` result separately. Never infer a real host pass from a build or simulation.

## Verify in Templot 5

Require local evidence for each step on the exact revision and edits under test. On an authorised local machine, [verify the selected worktree](../../../tools/README.md#choose-a-source-tree) and use the separate 564g development build. Leave installed Templot untouched. Keep the build receipt, tool versions and per-step results local.

1. [Try the round trip](../../../src/host/README.md#try-the-round-trip) with a copy of a known BOX plan. Record the file digest, template counts and origin. Launch from the button and menu. Draw a platform beside a landmark on a siding and place a halt.
2. Return with **Show on Trackpad** enabled. Check alignment through pan and zoom, toggle with **Alt+End**, edit while hidden and show again. Move the siding without saving the BOX, refresh explicitly and check that artwork stays put.
3. Reopen the editor, move an object and undo. Save a separate `.sketchboard`, reopen it with the matching plan and check origin, scale and editability. Compare template counts and BOX digest with the baseline.
4. Move the halt without saving. Start a normal Templot quit and cancel at the drawing’s save prompt. Repeat with the editor hidden. Verify Templot stays open and the move survives both attempts.
