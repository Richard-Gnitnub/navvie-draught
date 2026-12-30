# Native Sketchboard dependencies and notices

This record covers Open Sketchboard 0.4 and its source patch for 564g. The new Pascal sources carry `GPL-3.0-or-later`. See [COPYING](COPYING). The build uses the open-source libraries below from the local Lazarus and Free Pascal installations. No commercial Delphi components, GPC polygon clipper, fonts or third-party library sources are bundled here.

The six scenery symbols are original vector drawings defined in [sbassets.pas](sbassets.pas) under the same licence. Each placement builds a group of editable shapes. The symbols and drawing styles use the existing editor libraries and need no third-party artwork, downloadable packs or external services.

## Standalone Linux build with Lazarus 3.0 and Free Pascal 3.2.2

The [FPC and Lazarus licensing guide](https://wiki.freepascal.org/Licensing) explains the linking exception and why individual components need their own checks. The unit headers and the licence files for the versions used are the primary references.

- **Lazarus Component Library and LazUtils** provide windows, controls, graphics and UTF-8 functions. The headers in `lcl/graphics.pp` and `components/lazutils/lazutf8.pas` refer to `COPYING.modifiedLGPL.txt`. The Lazarus team and contributors' notices and LGPL version 2 or later with static linking exception are in `/usr/share/doc/lazarus-src-3.0/copyright`.
- **Free Pascal runtime and Free Component Library** provide streams, JSON, images and PDF. See `COPYING.FPC` and `/usr/share/doc/fpc-source-3.2.2/copyright` for the contributors, the LGPL version 2.1 or later with static linking exception and the separate file entries. The unit sources are under `/usr/share/fpcsrc/3.2.2/packages/` on the test machine.
- **JSON and PDF** — `fpjson` and `jsonparser` © 2007 Michael Van Canneyt. `fpPDF` © 2014 Michael Van Canneyt, based on ideas from Jean-Marc Levecque's fpGUI PDF generator.
- **Images** — `FPImage` and `FPWritePNG` © 2003 Free Pascal development team. `base64` © 1999–2000 Michael Van Canneyt and Florian Klaempfl, codec © 1999 Sebastian Guenther, decoding modes © 2007 Hexis BV by Bram Kuijvenhoven.
- **JPEG** — `FPReadJPEG` © 2003 Mattias Gaertner has its own GNU Library GPL version 2 or later notice. Its header gives no static linking exception. See `fcl-image/src/fpreadjpeg.pas` and `pasjpeg/src/jpeglib.pas`, original JPEG interface © 1991–1998 Thomas G. Lane. This software is based in part on the work of the Independent JPEG Group.

## AggPas 2.4 Release Milano 3

The renderer uses `agg_lcl` and `agg_fpimage` from `$(LazarusDir)/components/aggpas/src`. The Linux GTK2 renderer build compiled 59 AggPas units. The following notice combines the source headers, including the additional credit in `agg_curves.pas`, and the `components/aggpas/src/*` entry in `/usr/share/doc/lazarus-src-3.0/copyright`. Keep this notice with copies.

```
Anti-Grain Geometry - Version 2.4 (Public License)
Copyright (C) 2002-2005 Maxim Shemanarev (http://www.antigrain.com)
Copyright (C) 2002 Hansruedi Baer
Copyright (C) 2005 Tony Juricic (tonygeek@yahoo.com)

Anti-Grain Geometry - Version 2.4 Release Milano 3 (AggPas 2.4 RM3)
Pascal Port By: Milan Marusinec alias Milano
                milan@marusinec.sk
                http://www.aggpas.org
Copyright (c) 2005-2008

Permission to copy, use, modify, sell and distribute this software
is granted provided this copyright notice appears in all copies.
This software is provided "as is" without express or implied
warranty, and with no claim as to its suitability for any purpose.
```

Of the compiled units, 53 carry the 2005–2006 port notice. `agg_font_freetype`, `agg_font_freetype_lib`, `agg_rasterizer_sl_clip` and `agg_renderer_base` carry 2005–2007. `agg_fpimage` carries 2007–2008. `agg_lcl` has no separate copyright header in this installation. `agg_math` credits Andy Wilk for adapting the Bessel function.

The Linux test build links the system GTK2, Pango and FreeType libraries. Portions of this software are copyright © 1996–2023 The FreeType Project (www.freetype.org). All rights reserved. See `/usr/share/doc/libfreetype6/copyright` for that build. On Windows, `agg_fpimage` selects `agg_font_win32_tt` instead. Text uses the machine's installed fonts. PDF export draws track and shapes as vector paths. It embeds pictures and rasterised lettering with transparency. No font files are embedded.

## Windows integration build

The separate Win64 build used Lazarus 4.2 sources, including LCL and AggPas. Its AggPas `agg_font_win32_tt.pas` carries the same Anti-Grain Geometry 2.4 permission notice and the 2005–2006 port credit. The artwork return uses the existing editor renderer, LCL canvas and in-process Pascal callbacks. It adds no external drawing engine or exchange library.

The source package includes the patch, editor, example, tests and documentation. The Windows executable and host dependencies are separate. The host project declares LCL, Printer4Lazarus, FrameViewer09, indylaz and Synapse. The notices above cover the editor components. A release review must cover each host dependency in the build selected for distribution.

## Inherited 564g host notices

The [host patch](host/564g.patch) targets the official source archive `T5_FILES_564G_11_AUG_2026.zip` identified in the [integration instructions](host/README.md). Its `OpenTemplot2024.lpr` and `pad_unit.pas` credit **Copyright (C) 2024 Martin Wynne and OpenTemplot contributors** and specify GNU GPL version 3 or later. Retain the original headers and the host's licence files. The following statements come from the host headers.

> Output created by this computer program, including but not limited to images diagrams
> screen displays computer files and printed materials, contains design elements and data
> which are copyright Martin Wynne and OpenTemplot contributors, unless the program
> is modified to exclude all such original content from the output.
>
> If distributed outside the OpenTemplot2024 project, modified versions of this program
> must not be described or referenced as "Templot" or attributed to Martin Wynne without
> express permission in writing from Martin Wynne or attributed to Stephen Cornford
> without express permission in writing from Stephen Cornford.

This record identifies the host version for integration. It grants no naming, attribution or publication permissions. A separate distribution review should cover the exact host build, linked libraries, notices, corresponding sources and any artwork supplied with it.
