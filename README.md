# Navvie Draught

Open Sketchboard 0.4 is a Lazarus editor for illustrating model railway plans. Start with a track plan, add scenery and labels, then export a PDF or PNG. Save a `.sketchboard` file to keep the objects editable.

## Try Willowbrook

Open [src/sketchboard.lpi](src/sketchboard.lpi) in Lazarus and choose **Run**. Select **Open Willowbrook example**. Drag the goods shed, add a label and choose **Preview**. Save a copy before experimenting with the original drawing.

On Linux with the GTK2 widgetset, run these commands from the repository root.

```sh
cd src
lazbuild --widgetset=gtk2 sketchboard.lpi
./build/sketchboard --example
```

The tested toolchain is Lazarus 3.0 with sources, Free Pascal 3.2.2, LCL, LazUtils, AggPas and the FPC JSON, imaging and PDF units. See the [editor guide](src/EDITOR.md) for the drawing tools, six editable scenery symbols, page scale and file format.

## Use the editor with Templot 5

The [564g integration guide](src/host/README.md) explains how to apply the separate source patch to a development copy. Set `$editor` to this repository’s `src` directory. Keep the installed program unchanged.

Choose **Sketchboard** on the Trackpad to capture the current track. Draw a platform, place a halt and choose **Back to Trackpad**. The Trackpad draws the artwork beneath the live rails. Use **Alt+End** to toggle it. After changing the track, choose **Refresh track** in the editor. Save the drawing separately from the BOX plan.

## Checks and distribution

Run [the seven editor suites and host checks](src/VERIFICATION.md) with `tools/check`. See [local development and publication](tools/README.md) for PyCharm, the worktree selector and pre-push checks. The editor and callback tests run without the host source. Verifying the patch itself needs the exact 564g archive.

This repository contains development source under [GPL-3.0-or-later](COPYING). See the [licensing notes](licensing/README.md) and [third-party notices](src/THIRD-PARTY.md). The host, external libraries and compiled applications are separate. The combined executable still needs its own distribution review.
