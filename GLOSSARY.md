# Templot Sketchboard

Templot is where the modeller designs the track. Sketchboard brings that design onto a measured page for illustration, comparison on the trackpad and publication.

## Language

### The drawing

**Sketchboard**\
The editor for making and revising a **drawing**, with or without a **trackplan item**.\
_Avoid_ “Sketchpad” for the editor.

**Open Sketchboard**\
The open-source replacement for **Sketchboard** in Templot 5. Its prototype also works as a standalone editor.

**Drawing**\
The editable work as a whole, including the **page**, any **artwork** and the saved **trackplan item** if present. A drawing can stand alone without a **BOX file**.

**Page**\
The sheet of paper represented in a **drawing**, with its own size, orientation, colour and margins. One page can span several printed sheets.

**Control panel**\
The part of **Sketchboard** containing settings for the **page**, the **trackplan item** and the **artwork**. An operating panel for the railway is a **mimic panel**.

**Item**\
One element of a **drawing**, such as a line, a picture, a **group** or a **trackplan item**.\
_Avoid_ “object” as a second name for an item.

**Artwork**\
The **items** added to illustrate or annotate a **drawing**, including lettering, shapes and pictures. Clearing the artwork leaves the **trackplan item** in place.

**SK9 file**\
A historical **Sketchboard** file containing an editable **drawing**. It can retain the saved **trackplan item** even when the **BOX file** is elsewhere.

**.sketchboard file**\
The native editable **drawing** file of **Open Sketchboard**, containing its **artwork** and any saved **track snapshot**. Every migrated **drawing** also contains its **migration report**.

**SK9 migration**\
The transfer of a historical **drawing** into **Open Sketchboard** for continued editing, leaving the original **SK9 file** unchanged.

**Complete migration**\
An **SK9 migration** that preserves all required **drawing** content, appearance, measurements and editability.

**Partial recovery**\
The safe recovery of usable **drawing** content when **complete migration** cannot be achieved. The **migration report** identifies every loss and limitation.

**Migration report**\
The record within a migrated **drawing** identifying the source **SK9 file**, the outcome and any limitations of the **SK9 migration**.

### The layout in Templot

**Trackpad**\
Templot’s working area for laying out and adjusting track. It can show **artwork** from **Sketchboard** beneath the live track.

**Template**\
A unit of track design in Templot, such as a length of plain track or a turnout.

**Control template**\
The **template** currently being worked on. It can appear on the **trackpad** before it has been stored.

**Storage box**\
Templot’s collection of stored **templates** for the current session.

**Background template**\
A stored **template** placed on the **trackpad** as part of the layout. It can remain in view while the **control template** changes.

**Template group**\
A set of **background templates** chosen together in Templot. The modeller can show just this part of the layout on the **page**.

**BOX file**\
A saved collection of Templot **templates**. A **template** memo can refer to the associated **drawing**.

**Background shape**\
An element of Templot’s own background, such as a line, rectangle or **picture shape**. It belongs to the layout independently of the **templates**.

**Picture shape**\
An image placed in Templot’s list of **background shapes**, often a map used to position the track. A scan of that map inserted into the **drawing** is a **Sketchboard bitmap**.

**BGS and BGS3 files**\
Templot files for **background shapes**. A historical BGS file can have separate SK81 or SK82 picture files.

### What appears on the page

**Trackplan item**\
The representation of the chosen Templot track on the **page**, with a **model extent** and a **trackplan placement**. The track remains editable in Templot.

**Linked trackplan**\
A **trackplan item** that can be updated from Templot. The link describes how model and paper positions correspond and need not identify a particular **BOX file**.

**Track snapshot**\
The read-only copy of the rails and timbering captured at one moment by **Open Sketchboard**. It supplies the track shown in the prototype’s **drawing**.

**Diagram mode**\
A simplified view with track filled between the outer stock rails. A **partial template** can leave a gap where one of those rails is absent.

**Detail mode**\
A view showing individual rails and the selected track detail, such as timbering. A **control template** can set the frame while earlier **background templates** still appear inside it.

**Partial template**\
A **template** with parts of the track deliberately omitted, often so that several **templates** can form one piece of complex trackwork.

**Thick centre-line**\
A broad line along the track centre. It can show the route through gaps left in **diagram mode** by a missing stock rail.

**Model extent**\
The limits of the layout area represented on the **page**. The frame can be set by **templates**, **background shapes** or an **export boundary**, independently of which **templates** are drawn.

**Export boundary**\
A rectangle marked out on the **trackpad** in **model coordinates** to define the area for output. A wide line centred on its edge can be partly clipped.

**Trackplan placement**\
The position and size of the **trackplan item** on the **page**. A fitted plan centres the chosen **model extent** at a uniform **drawing scale**.

**Plan inset**\
The distances from the left and top edges of the **page** to the corresponding edges of the **trackplan item**.

**Bitmap trackplan**\
A **trackplan item** made of pixels. Enlarging the view reveals the limits of the original detail.

**Vector trackplan**\
A **trackplan item** represented by lines and shapes that retain their detail at different magnifications. An **ordinary metafile** can look identical on paper.

### Measurements and fitting

**Model scale**\
The relationship between the model railway and its full-size prototype, commonly given in model millimetres per prototype foot. At 4 mm/ft a 30 ft shed measures 120 mm on the model.

**Gauge**\
The distance between the running edges of the two rails, measured on the model. Different gauges can share a **model scale**.

**Drawing scale**\
The ratio of distance on paper to distance on the model. At 1:10 the 120 mm model shed occupies 12 mm on paper.

**Stretch**\
The paper millimetres representing one model millimetre along a particular axis. Equal horizontal and vertical stretches give a uniform **drawing scale**.

**Model origin**\
The point (0, 0) on the layout. It can lie outside the **model extent** shown on the **page**.

**Model coordinates**\
Distances in model millimetres from the **model origin**, with X increasing to the right and Y upwards. The blue model rulers relate the **drawing** to the layout through a valid **trackplan item**.

**Paper coordinates**\
Distances in paper millimetres from the top left of the **page**, with X increasing to the right and Y downwards. The yellow paper rulers remain meaningful on a blank **page**.

**Reference point**\
The point on an **item** whose position the rulers report. After rotation, a picture’s original top left can be at the opposite corner.

**Zoom**\
The magnification of the view on screen. At a **drawing scale** of 1:10 the shed measures 12 mm on paper at any zoom.

**Fit page**\
A change of **zoom** and view position that brings the whole **page** into view.

**Fit drawing to paper**\
A change to the size and position of the **drawing** on the **page**. The track and **artwork** move and scale together.

### Updates and registration

**Automatic update**\
The setting that refreshes the **linked trackplan** from the intended Templot design, for example on return to **Sketchboard**.

**Manual update**\
The setting that leaves the **linked trackplan** unchanged until the modeller requests a refresh.

**Lock**\
The setting that retains the saved **trackplan item** on reopening or returning, even with another **BOX file** open. In Templot2 a deliberate **Update Now** refreshes the plan with Lock still selected.

**Update Now**\
An explicit request to refresh the **linked trackplan** from the chosen Templot design. Updating the **artwork** is a separate choice.

**Refresh track**\
The **Open Sketchboard** command that adds and fits a first **track snapshot** or replaces an existing one. A replacement keeps the same origin and **drawing scale**, so new track may extend beyond the **page**.

**Registration**\
The correspondence between a point in the **artwork** and a position on the layout. A shed can stay registered at the same **model coordinates** while the curve beside it changes.

**Model-linked item**\
An **item** that keeps its position and size in **model coordinates** when **Update Items** adjusts the **artwork** to a changed trackplan.

**Page-fixed item**\
An **item** that keeps its position and size in **paper coordinates** during **Update Items**, such as a title or a **credit**.

**Update Items**\
The adjustment of eligible **artwork** to a revised **trackplan placement** or **model extent**. Changing the **drawing scale** from 1:10 to 1:20 halves the shed on paper from 12 mm to 6 mm while a **page-fixed item** stays the same size.

### Platforms and track geometry

**Native platform**\
A platform that Templot generates from a **template** on the main side or the turnout side. Its shape follows the track alignment.

**Platform artwork**\
An illustration drawn on the **page**, for example a polygon with the Platform **drawing style**. Moving its corners changes only the **artwork**.

**Platform face**\
The edge of a **native platform** nearest the track. The rear edge lies across the width of the platform from the face.

**Front offset**\
The distance from the track centre to the **platform face**, specified in prototype inches. Through a turnout, the distance from the adjacent running edge is the offset in model units less half the **gauge**.

**Station along the track**\
A position measured along the track from a chosen starting point. Points on opposite rails at the same cross-section share that position.

**Local normal**\
The direction perpendicular to the alignment at a given **station along the track**. On diverging track the relevant stock rail supplies the direction for locating the **platform face**.

**Platform taper**\
A change of platform width between its two ends. The end widths are given in prototype inches, while the start and length are measured along the model track.

**End skew**\
The signed distance along the model track by which the rear corner leads or trails the corresponding end of the **platform face**.

**Island platform**\
A platform between two tracks with a **platform face** towards each. Two facing halves can meet or overlap with their rear outlines hidden.

**Parapet**\
A wall alongside the track, represented in Templot using its own offset and width on a **template**.

**Transition curve**\
A length of track over which the curvature changes progressively, as between straight track and a circular curve.

**Slew**\
A sideways displacement of the track over a specified length. Its throw describes the amount of displacement.

### Drawing and reusing artwork

**Drawing style**\
A preset for a drawing tool, such as Road for a curve or Platform for a polygon. It gives the new **item** its initial appearance and place in the **stacking order**.

**Scenery symbol**\
A ready-drawn feature, such as a goods shed or a tree, placed as an independent editable **group**. Two copies can be altered separately.

**Leader**\
A line or curve pointing from a label to the feature it identifies.

**Freehand patch**\
An area traced by hand, often with a translucent fill so that a map or track beneath it remains visible.

**Text run**\
A sequence of lettering with the same formatting inside a label or note. A single italic digit can be a run of its own.

**Selection**\
The **items** currently chosen for an operation. Selecting several together leaves each one separate.

**Nudge**\
A small movement of the **selection** by a set distance, independent of **zoom**. At 1:10 a 0.1 mm model nudge moves the **artwork** 0.01 mm on paper, while the **Open Sketchboard** prototype’s arrow keys move it 0.1 mm on paper.

**Reference item**\
The member of a **selection** that stays put while the others are aligned with it or matched to its size.

**Group**\
An **item** made by combining several pieces of **artwork**. Each member keeps its properties and position within the group and can itself be a group.\
_Avoid_ “group” alone for a Templot **template group**.

**Combine and Split**\
The paired operations for making a **group** and releasing its members in their positions on the **page**. **Open Sketchboard** calls them Group and Ungroup.

**Item protection**\
Restrictions on selecting, moving, resizing, rotating or deleting an **item**. Protection against **selection** is independent of **Lock** and of eligibility for **Update Items**.

**Stacking order**\
The front-to-back order of **items** on the **page**, including their positions relative to the **trackplan item**.

**Deletion batch**\
The **items** removed together in one deletion and recoverable together, with their positions and **stacking order**.

**Custom item**\
A piece of **artwork** saved for reuse, such as a station building assembled from several parts.

**Copyboard**\
A separate working sheet in **Sketchboard** for arranging and reusing copies of **artwork**. It can be saved, reopened and printed independently of the original **drawing**.\
_Avoid_ “clipboard” for the Copyboard.

### Contributed pictures

**Sketchboard bitmap**\
A picture made of pixels and placed as an **item** on the **page**. An embedded picture stays with the **drawing** when its original file is moved.

**Scale marker**\
A code in a picture’s filename giving the density in hundredths of a pixel per prototype foot (`_pf`) or metre (`_pm`). At `_pf1200` there are 12 pixels per foot, or one pixel per prototype inch.

**Automatic sizing**\
The initial sizing of a picture using its pixel dimensions, **scale marker**, **model scale** and the plan’s **stretch** on each axis. An existing **drawing** retains the size its owner saved.

**Manual placement**\
Placement by dragging a rectangle on the **page**. It gives the modeller control over the size of a picture even without a usable **scale marker**.

**Creator marker**\
The contributor’s name between `a1a_` and `_z2z` in a picture’s filename. It identifies the contributor for **attribution** and the visible **credit**.

**Attribution**\
The record of who created a picture, kept with the **artwork** when it is reused. It can survive even if the visible **credit** was left out of a **selection**.

**Credit**\
The editable acknowledgement of one or more contributors on the **page**. Its wording can be changed independently of the **attribution** kept with each picture.

**Transparency**\
The extent to which the view underneath shows through. A transparent stair opening reveals the map below while an opaque black stair edge stays black.

**Item opacity**\
The degree to which an entire **item**, including its outline, hides what lies beneath. Fill opacity affects the interior alone.

### Back on the trackpad

**Trackpad return**\
The move back from **Sketchboard** to the **trackpad** with the **artwork** aligned to the layout. The full **page** provides the frame for that alignment, even when the **trackplan item** occupies only part of it.

**Trackpad overlay**\
The view beneath the live **templates** showing **artwork** and, if chosen, the saved **trackplan item**. The **Open Sketchboard** prototype shows the **artwork** alone.

**Show items on trackpad**\
The visibility setting for the **trackpad overlay**, labelled Show on Trackpad in **Open Sketchboard**. Hiding it leaves the **drawing** intact.

**Background-shape list**\
Templot’s list of **background shapes** (later shapes cover earlier ones), independent of the **stacking order** in **Sketchboard** and the list’s position relative to the **trackpad overlay**. A selected shape can temporarily appear in front without changing the saved order.

### Panels and output

**Mimic panel**\
An operating diagram of the railway with indicators, labels and controls at chosen paper positions. The track can be compressed in one direction while the indicators stay round.

**Mimic design aid**\
Templot’s calculator for fitting the area inside an **export boundary** to the intended **page** of a **mimic panel**.

**Relative Y scaling**\
The vertical **stretch** expressed as a percentage of the horizontal **stretch**. At 100% both axes have the same **drawing scale**.

**Line thickness factor**\
The width in model millimetres of the **export boundary** divided by the target **page** width in paper millimetres. It relates the line width needed in the source to the intended width on a **mimic panel**.

**Ordinary metafile**\
A graphic inserted as **artwork**, such as an enhanced metafile (EMF) of the track behind the indicators on a **mimic panel**. Refreshing the **linked trackplan** leaves the graphic unchanged.

**Page image**\
A bitmap export of the whole **page** or a chosen area of it. Its pixel dimensions are independent of the on-screen **zoom**.

**Construction print**\
Templot output at the size of the model for building the track. A print at actual **page** size reproduces the dimensions of the **drawing** on paper.

**Tiled print**\
A print spread across several sheets from a chosen origin, with overlap for joining the sheets.
