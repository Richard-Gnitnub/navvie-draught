# Open Sketchboard for Lazarus

SB-ASSETS-R01 · Requirements revision 0.4 · 30 December 2026 · Local candidate for Martin's review

Sketchboard makes a single-page illustration of a model railway. A drawing contains its own track snapshot, editable artwork and any imported pictures. The same five Object Pascal units run in a standalone project and in a [patched Templot 5 build](host/README.md). No Python, Qt, paid Delphi controls or online service are required.

## Illustrate a plan from scratch

Open a plan in the patched Templot 5 build and click **Sketchboard**. The first sheet shows the captured track with zero artwork objects. If an earlier drawing is still open, choose **New** and save any work you want to keep. You can also try the tools on an empty page in the standalone editor.

1. Select **Rectangle**, then **Meadow** in the right sidebar. Drag across the area you want to illustrate. The rails remain visible. Use **Polygon** and **Field** for a second patch of ground. Click each corner and press Enter to finish.
2. Choose **Curve**, then **Road**. Click a start point, the bend control and an end point. Repeat with **Hedge** for a boundary.
3. Choose **Polygon** and **Platform**. Mark the platform edge beside the track and work back along the rear edge. Press Enter.
4. Click **Scenery** or press Escape on the canvas to clear the selection. Drag **Halt** from the sidebar onto the platform. Use the upper handle to rotate the building to follow the track. Return to **Scenery**, click **Goods shed** once, move the pointer to the yard and click to place it.
5. Add **Tree**, **Grove**, **Signal box** or **Cottage** in the same way. Ctrl+D makes a separate copy of a selection. Move or resize it independently. Use **Ungroup** to edit parts, such as a chimney or an individual tree crown.
6. Choose **Text** and **Title**, click the page and enter the station name. Add **Label** or **Note** lettering. Choose **Line** and **Leader** for a pointer from a label to a feature.
7. Choose **Preview**, check the details and return with **Edit page**. Save the editable drawing. In the integrated editor, leave **Show on Trackpad** checked and use **Back to Trackpad**.

### Scenery placement

With **Select** active and no items selected, the sidebar shows the six symbols. Drag a symbol onto the sheet, or click it and then click the sheet. The preview follows the pointer. The centre must land on visible paper. Press Escape or right-click on the canvas to cancel. Dropping outside the sheet also cancels. Previewing a symbol leaves the drawing and Trackpad unchanged. A successful placement selects one group and takes one Undo step.

Each symbol uses model millimetres and follows the captured plan scale. A goods shed measures 120 × 60 model mm, so it starts at 12 × 6 mm on a 1:10 sheet or 6 × 3 mm at 1:20. An unlinked sheet starts new symbols at 1:5. These are illustration sizes. Check actual building footprints and clearances independently.

### Styles

Select a tool first. Pick an optional style in the sidebar before drawing. Click that style again to use the plain tool. The editor returns to **Select** when the object is complete.

| Tool | Choices | Position on the page |
|---|---|---|
| Rectangle, Ellipse, Polygon | Meadow, Pasture, Field, Yard, Platform, Water | Behind the track. Platform has an outline. |
| Line, Curve | Road, Hedge | Behind the track. |
| Line, Curve | Leader | In front of the track. |
| Text | Title, Label, Note | In front of the track. |

Scenery groups start in front of the track on the page. **Send back** and **Bring front** change that order. All artwork sits under the live track on the Trackpad.

## Try Willowbrook

Open `sketchboard.lpi` in Lazarus, build and run. Click **Open Willowbrook example** on the empty sheet. Move the goods shed, try **Undo**, add a label, switch to **Preview** and export a PDF. Save your own copy as a `.sketchboard` file. The fictional station uses DejaVu Sans and DejaVu Serif. Local font substitution can change the appearance of labels.

The project uses LCL, LazUtils, the Lazarus AggPas sources and the Free Pascal JSON, XML, imaging and PDF units. The project includes the unit path `$(LazarusDir)/components/aggpas/src`. Use a Lazarus installation with sources and the matching FPC packages. The tested versions are Lazarus 3.0 and FPC 3.2.2. A standalone Linux build can also be run from this directory.

```sh
lazbuild --widgetset=gtk2 sketchboard.lpi
./build/sketchboard --example
```

Run without arguments for an empty page or pass a drawing path to reopen a saved file. The desktop application uses the platform's LCL widgetset. Only the standalone build uses `sketchboard.lpr`. The integrated build uses Templot's existing program entry point.

## Use the Trackpad

These controls are available when Sketchboard runs inside the patched 564g build.

1. Click **Sketchboard** on the Trackpad or **Program › Show sketchboard**. The editor fits the current background templates and visible, calculated control to the usual 260 × 180 mm page. If there is no calculated track, the status bar explains why and you can still open or start a drawing. You can leave both windows open.
2. Draw a platform, sign or building beside the track. Leave **Show on Trackpad** checked and click **Back to Trackpad**. The same artwork appears under the live track as you pan and zoom. The page background and copied rails stay in the editor. All returned artwork sits underneath the live templates, even if placed in front on the printed sheet.
3. Press **Alt+End** on the Trackpad to hide the artwork. The editor checkbox follows this setting. You can keep editing while hidden. Press **Alt+End** again to show the latest version. Open **Sketchboard** again to resume with the same drawing and undo history.
4. Change the track in Templot. In Sketchboard, choose **Refresh track** or press Ctrl+R. This replaces the track snapshot in place. Existing artwork keeps its model position. Undo reverses the refresh. Sketchboard never edits the track.
5. Use **Fit drawing to paper** to fit a longer plan. This rescales and moves the complete drawing. Changing paper size or orientation also refits it. Check any scale printed as plain text after refitting. **Fit page** only resets the view.

Closing the linked window hides it until you reopen it in the same session. **New** starts afresh with the current track. **Open** loads the saved drawing and its own snapshot. For a drawing without a snapshot, **Refresh track** adds the current track and enables **Show on Trackpad**.

**Save the drawing separately from the BOX file.** The files do not identify each other. When you reopen a drawing, use the corresponding plan and check the origin and scale. Normal Templot exit and replacing a drawing prompt you about unsaved changes.

### Choose templates and fit

In the linked editor, click **Templates…** before placing artwork. **Draw** selects all stored backgrounds, the current template group, the visible control alone or backgrounds and control together. The preview lists the storage numbers and IDs actually drawn. An exact control copy of a listed background appears only once.

**Fit to** sets the frame independently. Check the X and Y limits in model millimetres. For example, choose **Backgrounds and control** in **Detail** and fit to **Control only** to keep both curves with the control setting the scale. Rails can extend beyond the frame and off the page. Choose **Control only** under **Draw** to isolate it.

**Diagram** fills the space between each background template’s stock rails. For the control or a template missing either stock rail, choose **Use detail** to inspect the new preview or **Cancel** to keep the current drawing. If a frame or template is unavailable, choose another option or cancel and prepare the missing input in Templot. Sketchboard never stores a template for you.

**Apply and fit** changes the track and its placement in one Undo step. Artwork stays at its paper coordinates, so check alignment after a new fit. **Refresh track** repeats the saved choices against the current plan and keeps the existing placement. To use new limits, preview and apply again.

## Draw and edit

| Task | Controls |
|---|---|
| Line, rectangle or ellipse | Drag between the endpoints or opposite corners. |
| Curve | Click the start, bend control and end of a quadratic curve. |
| Polygon | Click successive corners. Double-click the last corner or press Enter. Escape cancels. |
| Text | Click a position and enter the wording. Double-click existing lettering to edit. Choose font, size, bold and colour in the sidebar. |
| Picture | Select a PNG, JPEG or BMP. Drag the embedded picture from the centre of the sheet. |
| Select | Shift-click to add or remove items. Ctrl+A selects all. Escape clears the selection. |
| Transform | Drag to move. Use the corners to resize, holding Shift for proportional scaling. Drag the upper dot to rotate or use the 15° buttons. Arrow keys move by 0.1 mm, or 1 mm with Shift. |
| Appearance | Choose fill, outline, width and opacity. Closed shapes can lose their fill or outline while retaining the other. |
| Arrange | **Bring front** and **Send back** place objects above or below the track. Ctrl+G groups objects on the same side. Ctrl+Shift+G ungroups them. Ctrl+D duplicates. Delete removes. |
| View | Scroll to zoom. Drag with the middle button or Pan. Ctrl+0 fits the page. F6 toggles preview. Escape returns from preview. |
| History and files | Ctrl+Z undoes and Ctrl+Y redoes. Ctrl+N starts a drawing. Ctrl+O opens. Ctrl+S saves. Ctrl+Shift+S saves a copy. |

### Set up the page

- **New** starts with the current trackplan in Templot or an empty page when working standalone. **New blank** in Templot skips capture. **Open** uses the saved page and any saved snapshot without refreshing from the current BOX.
- Choose Usual, A5, A4, A3, A2 or Letter. Click the orientation to swap the dimensions. For a custom page choose **Page setup**, enter each dimension in millimetres (50 to 10,000) and choose **Apply page**. Previously saved dimensions down to 25 mm remain usable.
- Set each margin from 0.5 to 100 mm and guide spacing from 5 to 250 mm. Choose a paper colour or type #RRGGBB. **Show guides** displays the margin frame when it fits and a grid from the top left. At low zoom, only major grid lines appear. **Snap to guides** works even when hidden. Guides appear only while editing. Apply settings before leaving the panel. A rejected entry restores the last usable values. **Hide panel** makes more room to draw.
- **Add title** selects the Title style. Click on the page to place the lettering. Double-click the title to edit it later.
- **Open** also accepts SK9 files for **page settings only**. This starts a separate sheet. SK9 artwork, fonts, trackplan and links remain in the original file and are not loaded. Save your new work separately as a `.sketchboard` drawing. Keep the original SK9 for its contents.

**PDF** exports one page with vector track, lines, curves and shapes. Pictures and lettering use embedded images with transparency. PDF text cannot be selected. **PNG** exports at 300 dpi up to 64 megapixels. For larger pages, use PDF and keep the editable drawing.

**Large PDFs.** Sketchboard accepts custom pages up to 10,000 mm on each side. Some readers may clip or reject a PDF if either side exceeds 14,400 points (5,080 mm). Before printing or sharing a large drawing, check the page size and all four edges in the intended reader. [Issue #35](https://github.com/Richard-Gnitnub/navvie-draught/issues/35) tracks compatibility checks.

## Code and drawing format

- `sbwindow.pas` owns the Lazarus form, prompts and callbacks for capture and display. `sbcanvas.pas` handles gestures, selection, groups, order and history.
- `sbassets.pas` builds the scenery as independent groups of ordinary vector objects. A saved drawing includes every part, so reopening it needs no separate scenery file.
- `sbmodel.pas` handles validation, geometry, snapshots and file replacement. `sbpaint.pas` draws the page, projects artwork onto the Trackpad and exports PNG and PDF.
- `.sketchboard` version 1 is UTF-8 JSON with five required fields. `version` is 1, `page` is [width,height] in millimetres, `track` is null or a snapshot, `placement` holds [originX,originY,scale] and `items` is an ordered array.
- Optional `paper` settings store `colour`, four `margins` in left, top, right, bottom order, guide `spacing` in millimetres and independent `guides` and `snap` flags. Without them the page is white with 5 mm margins, 20 mm spacing and both switches off. Older builds that enforce exactly five fields cannot read drawings with these settings.
- The original snapshot has `version` 1, `rails` and `sleepers`. Each path contains integer [x,y] points in hundredths of a model millimetre with Y upwards. Paper coordinates start at the top left. They are [originX + x × scale / 100, originY − y × scale / 100]. Artwork with `behind` true draws before the track.
- Applying a template selection saves a version 2 snapshot inside the same version 1 drawing. It adds `content`, `extent`, `diagram`, `members` and `bounds` [left,bottom,right,top] in the same model units. The standalone editor can reopen and render it. Older builds that require a version 1 snapshot cannot read it. Keep a separate copy for those builds.
- Each item has a `kind`. Optional `transform` [a,b,c,d,tx,ty] maps a local point to [a×x+c×y+tx,b×x+d×y+ty]. The default is identity. Group children inherit their parent's transform and opacity. Colour values use #RRGGBB or `none`. Opacity is 0 to 1.
- A `line`, `rect` or `ellipse` has two `points`, a `curve` three and a `polygon` at least three. Styles include `stroke`, `width` in mm and `fill`. A `text` item has one top-left point, `text`, `font`, `size` in points and optional `bold`. An `image` has opposite corners and base64 `data`. A `group` has nested `items`.

A drawing is limited to 64 MiB, one million track vertices, 10,000 objects, 24 object levels and 50,000 points per polygon. Pictures are limited to 16 MiB and 16 megapixels each, 64 megapixels combined. Save validates the drawing, flushes a temporary file in the same directory and replaces the destination. There is no autosave. Save before closing the application.

Full SK9 exchange, automatic BOX attachment, track editing, clearance calculations, custom library management and 3D are outside this revision. See [verification](VERIFICATION.md). This is an illustration tool.

## Licence

The new Pascal units, example, tests and integration patch use GNU GPL version 3 or later. See [COPYING](COPYING) and [third-party notices](THIRD-PARTY.md). The review package excludes the full host source tree, binaries, personal layouts, fonts and third-party libraries.
