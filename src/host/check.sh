#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Ubuntu fixture. Only the new Pascal units and the independent test fixture are built.
set -eu
root=$(cd "$(dirname "$0")/.." && pwd)
mkdir -p "$root/build/host"
work=$(mktemp -d "$root/build/host/check.XXXXXXXX")
trap 'rm -rf -- "$work"' EXIT

if [ "$#" -gt 0 ]; then
  archive=$1
  source=T5_FILES_564G_11_AUG_2026
  echo "751a1a07c408375765e84aa99dcbd7967df76559feb07ebad000fc6ca0c1d585  $archive" | sha256sum -c -
  mkdir "$work/scratch"
  for file in pad_unit.pas pad_unit.lfm grid_unit.pas math_unit.pas control_room.pas OpenTemplot2026_564.lpi; do
    unzip -p "$archive" "$source/$file" > "$work/scratch/$file"
  done
  (
    cd "$work/scratch"
    git apply --check --ignore-space-change "$root/host/564g.patch"
    git apply --ignore-space-change "$root/host/564g.patch"
    grep -Fq 'OnClick = sketchboard_buttonClick' pad_unit.lfm
    grep -Fq 'OnClick = sketchboard_show_menu_entryClick' pad_unit.lfm
    grep -A5 '^procedure Tpad_form.sketchboard_show_menu_entryClick' pad_unit.pas | grep -Fq 'sketchboard_button.Click;'
    grep -A3 '(Key=VK_END) and (Shift=\[ssAlt\])' pad_unit.pas | grep -Fq 'sb_show_hide_items_on_pad_menu_entry.Click;'
    grep -A3 'object sb_show_hide_items_on_pad_menu_entry:' pad_unit.lfm | grep -Fq 'OnClick = sb_show_hide_items_on_pad_menu_entryClick'
    grep -Fq '{$I open_sketchboard.inc}' pad_unit.pas
    if grep -iE 'sketchboard\.exe|sb_swap|sb_done|sketchboard_swap|OpenBoardClick|sb_process' \
        pad_unit.pas grid_unit.pas control_room.pas "$root/host/open_sketchboard.inc"; then
      echo 'Legacy Sketchboard route still present'
      exit 1
    fi
    grep -Fq 'then draw_dtp_items_on_pad(backdrop_bmp.Canvas)' grid_unit.pas
    grep -Fq 'then draw_dtp_items_on_pad(offdraw_bmp.Canvas)' grid_unit.pas
    test "$(grep -Fc 'pad_form.sb_show_hide_items_on_pad_menu_entry.Checked=True' grid_unit.pas)" = 2
    check_view() {
      grep -Fq 'sbwindow.DrawTrackpadArtwork(on_canvas, ex-gx, by-gy, fx, fy);' "$1"
    }
    check_arrays() {
      test "$(grep -Fc 'address:PtrUInt;' "$1")" = 2 &&
        test "$(grep -Fc 'address:=PtrUInt(p)+(index+1)*int_size;' "$1")" = 2
    }
    check_view grid_unit.pas
    sed -n '/^function intarray_get(p:Pointer;/,/^procedure memory_alert;/p' math_unit.pas > arrays.txt
    check_arrays arrays.txt
    grep -Fq 'if CanClose then CanClose:=sbwindow.CanCloseSketchboard;' control_room.pas
    test "$(grep -Fic 'synapse_units;$(LazarusDir)\components\aggpas\src' OpenTemplot2026_564.lpi)" = 3
    echo 'PASS  Verified 564g patch, native launch, Alt+End, both canvases, pointer widths, quit guard and three AggPas paths'
    sed 's/by-gy, fx, fy/by-gy, fx, -fy/' grid_unit.pas > mirrored.pas
    sed 's/PtrUInt(p)/Integer(p)/' arrays.txt > narrowed.txt
    if check_view mirrored.pas || check_arrays narrowed.txt; then
      echo 'Invalid viewport or pointer width accepted'
      exit 1
    fi
    echo 'PASS  Rejected flipped trackpad scale and narrowed pointer arithmetic'
  )
fi

cd "$work"
cp "$root"/host/check_host.pas .
compile() {
  fpc -v0 -B -Criot -Sa -Mdelphi -dBorland -dVer150 -dDelphi7 -dCompiler6_Up -dPUREPASCAL "$@" check_host.pas
}
cp "$root"/host/open_sketchboard.inc .
compile -gh
HEAPTRC='haltonnotreleased skipifnoleaks' ./check_host

reject() {
  sed "$1" "$root/host/open_sketchboard.inc" > open_sketchboard.inc
  compile
  if ./check_host > defect.log 2>&1 || ! grep -q "$2" defect.log; then
    cat defect.log
    exit 1
  fi
}
reject 's/AddTimber(0);//' 'timber mismatch'
reject 's/Round(y_datum \* 100)/Round(y_datum)/' 'rail mismatch'
reject 's/not hide_current_flag and //' 'rail mismatch'
reject 's/if not SamePaths(rails,.*then Continue;/Continue;/' 'Control copy rail count'
reject 's/if not SamePaths(sleepers,.*then Continue;//' 'Control copy rail count'
reject 's/for p := 0 to a.Count - 1 do/for p := 0 to a.Count - 2 do/' 'Control copy rail count'
echo 'PASS  Rejected duplicated control, ignored timber changes and skipped final coordinates'
reject 's/redraw_pad(True, False);//' 'No trackpad redraw'
reject 's/Checked := Available/Checked := not Available/' 'Wrong trackpad visibility'
reject 's/sbwindow.SetTrackpadVisibility(ShowItems);//' 'Editor visibility mismatch'
echo 'PASS  Rejected hidden control, missing sleepers, incorrect Y datum scale, missing redraw and broken toggle callbacks'

if [ "${SB_LCL:-0}" = 1 ]; then
  laz=${LAZARUS_DIR:-/usr/lib/lazarus/default}
  arch=$(fpc -iTP)-$(fpc -iTO)
  cp "$root"/host/open_sketchboard.inc .
  compile -gh -dSB_LCL -Fu"$root" -Fu"$laz/lcl/units/$arch" -Fu"$laz/lcl/units/$arch/gtk2" \
    -Fu"$laz/components/lazutils/lib/$arch" -Fu"$laz/packager/units/$arch" \
    -Fu"$laz/components/aggpas/src" -FU. -FE.
  result=$(HEAPTRC='haltonnotreleased skipifnoleaks' timeout 30s ./check_host)
  printf '%s\n' "$result"
  echo "$result" | grep -Fq 'PASS  Nonmodal native window'
fi
