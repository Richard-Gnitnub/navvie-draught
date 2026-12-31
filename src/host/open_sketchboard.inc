// SPDX-License-Identifier: GPL-3.0-or-later
// Included in pad_unit. Read generated coordinates without storing or rebuilding templates.
function CaptureTrack: TJSONObject;
var
  rails, sleepers: TJSONArray;
  n, q, i, j, last, vertices: Integer;
  item: Ttemplate;
  datum: Int64;
  timber: array[0..3] of TPoint;
  starts: array of record railIndex, timberIndex: Integer; end;
  controlRail, controlTimber: Integer;

  function SamePaths(paths: TJSONArray; first, afterLast, control: Integer): Boolean;
  var
    k, p: Integer;
    a, b: TJSONArray;
  begin
    Result := False;
    if afterLast - first <> paths.Count - control then Exit;
    for k := first to afterLast - 1 do begin
      a := paths.Arrays[k];
      b := paths.Arrays[control + (k - first)];
      if a.Count <> b.Count then Exit;
      for p := 0 to a.Count - 1 do
        if (a.Arrays[p].Integers[0] <> b.Arrays[p].Integers[0]) or
           (a.Arrays[p].Integers[1] <> b.Arrays[p].Integers[1]) then Exit;
    end;
    Result := True;
  end;

  procedure AddPoint(dest: TJSONArray; x, y: Int64);
  begin
    Inc(vertices);
    if (vertices > 1000000) or (Abs(x) > 2147483647) or (Abs(y) > 2147483647) then
      raise Exception.Create('Track exceeds the Sketchboard drawing limits.');
    dest.Add(TJSONArray.Create([Integer(x), Integer(y)]));
  end;

  procedure AddRail(xs, ys: Pointer; lastIndex: Integer; dy: Int64);
  var
    k, x, y, firstX, firstY: Integer;
    line: TJSONArray;
  begin
    if lastIndex <= 0 then Exit;
    if (xs = nil) or (ys = nil) then
      raise Exception.Create('Incomplete rail coordinates.');
    if (lastIndex > intarray_max(xs)) or (lastIndex > intarray_max(ys)) then
      raise Exception.Create('Inconsistent rail lengths.');
    firstX := intarray_get(xs, 0);
    firstY := intarray_get(ys, 0);
    line := nil;
    for k := 1 to lastIndex do begin
      x := intarray_get(xs, k);
      y := intarray_get(ys, k);
      if line = nil then begin
        // Unused rail buffers can be allocated but entirely zero-filled.
        if (x = firstX) and (y = firstY) then Continue;
        line := TJSONArray.Create;
        rails.Add(line);
        AddPoint(line, firstX, firstY + dy);
      end;
      AddPoint(line, x, y + dy);
    end;
  end;

  procedure AddTimber(dy: Int64);
  var
    k: Integer;
    corners: TJSONArray;
  begin
    corners := TJSONArray.Create;
    sleepers.Add(corners);
    for k := 0 to 3 do
      AddPoint(corners, timber[k].X, timber[k].Y + dy);
  end;

begin
  Result := TJSONObject.Create;
  try
    Result.Add('version', 1);
    rails := TJSONArray.Create;
    Result.Add('rails', rails);
    sleepers := TJSONArray.Create;
    Result.Add('sleepers', sleepers);
    vertices := 0;
    SetLength(starts, keeps_list.Count + 1);
    for n := 0 to keeps_list.Count - 1 do begin
      starts[n].railIndex := rails.Count;
      starts[n].timberIndex := sleepers.Count;
      item := Ttemplate(keeps_list.Objects[n]);
      if item = nil then Continue;
      if not item.bg_copied then Continue;
      with item.template_info.keep_dims.box_dims1 do
        if (bgnd_code_077 <> 1) or (fb_kludge_template_code <> 0)
          or align_info.dummy_template_flag then Continue;
      with item.template_info.bgnd_keep do begin
        for q := 0 to 29 do begin
          if q in [16..25] then Continue;
          if (list_bgnd_rails[q,0] = nil) and (list_bgnd_rails[q,1] = nil) then Continue;
          if (list_bgnd_rails[q,0] = nil) or (list_bgnd_rails[q,1] = nil) then
            raise Exception.Create('Incomplete background rail.');
          last := intarray_max(list_bgnd_rails[q,0]);
          if last <> intarray_max(list_bgnd_rails[q,1]) then
            raise Exception.Create('Mismatched background coordinates.');
          AddRail(list_bgnd_rails[q,0], list_bgnd_rails[q,1], last, 0);
        end;
        if list_bgnd_marks[4] = nil then Continue;
        last := intarray_max(list_bgnd_marks[4]);
        for j := 0 to 3 do begin
          if list_bgnd_marks[j] = nil then raise Exception.Create('Missing timber coordinates.');
          if intarray_max(list_bgnd_marks[j]) <> last then
            raise Exception.Create('Mismatched timber coordinates.');
        end;
        for i := 0 to last - 1 do
          case intarray_get(list_bgnd_marks[4], i) of
            203, 233, 293: begin
              // keep_select reserves the slot at index "last" but does not fill it.
              if i + 1 >= last then raise Exception.Create('Incomplete background timber.');
              for j := 0 to 3 do begin
                timber[j].X := intarray_get(list_bgnd_marks[(j mod 2)*2], i + j div 2);
                timber[j].Y := intarray_get(list_bgnd_marks[(j mod 2)*2+1], i + j div 2);
              end;
              AddTimber(0);
            end;
          end;
      end;
    end;

    // Background coordinates already contain the Y datum. Only the control needs it.
    if not hide_current_flag and calcs_done_and_valid and not abandon_calcs
      and (turnoutx > 0) and not dummy_template then begin
      controlRail := rails.Count;
      controlTimber := sleepers.Count;
      starts[keeps_list.Count].railIndex := controlRail;
      starts[keeps_list.Count].timberIndex := controlTimber;
      datum := Round(y_datum * 100);
      for q := 0 to 29 do begin
        if (q in [16..25]) or not aqyn[q] then Continue;
        if plain_track and not (q in [0, 3, 8, 11]) then Continue;
        AddRail(xy_p[q,0], xy_p[q,1], nlmax_array[q], datum);
      end;
      if (mark_index < 0) or (mark_index > Length(marks_list)) then
        raise Exception.Create('Incomplete control marks.');
      for i := 0 to mark_index - 1 do
        case marks_list[i].code of
          203, 233, 293: begin
            if i + 1 >= mark_index then raise Exception.Create('Incomplete control timber.');
            timber[0] := marks_list[i].p1;
            timber[1] := marks_list[i].p2;
            timber[2] := marks_list[i+1].p1;
            timber[3] := marks_list[i+1].p2;
            AddTimber(datum);
          end;
        end;

      // BOX reload can leave a visible control copy. Only drop it when one
      // complete stored template matches, including every timber and rail.
      for n := 0 to keeps_list.Count - 1 do begin
        if not SamePaths(rails, starts[n].railIndex, starts[n+1].railIndex, controlRail) then Continue;
        if not SamePaths(sleepers, starts[n].timberIndex, starts[n+1].timberIndex, controlTimber) then Continue;
        while rails.Count > controlRail do rails.Delete(rails.Count - 1);
        while sleepers.Count > controlTimber do sleepers.Delete(sleepers.Count - 1);
        Break;
      end;
    end;

    if rails.Count = 0 then raise ENoCalculatedTrack.Create('No calculated track available.');
  except
    Result.Free;
    raise;
  end;
end;

procedure UpdateArtwork(Available: Boolean);
begin
  if pad_form = nil then Exit;
  if csDestroying in pad_form.ComponentState then Exit;
  pad_form.sb_show_hide_items_on_pad_menu_entry.Checked := Available;
  // show_and_redraw would cancel adjustments and unhide the control template.
  redraw_pad(True, False);
end;

procedure LaunchSketchboard(AllowBlank: Boolean);
begin
  try
    sbwindow.OpenSketchboard(pad_form, @CaptureTrack, @UpdateArtwork, AllowBlank);
  except
    on E: Exception do show_modal_message('Open Sketchboard failed. ' + E.Message);
  end;
end;

procedure Tpad_form.sketchboard_buttonClick(Sender: TObject);
begin
  LaunchSketchboard(True);
end;

procedure Tpad_form.sb_show_hide_items_on_pad_menu_entryClick(Sender: TObject);
var
  ShowItems: Boolean;
begin
  if not sbwindow.HasTrackpadArtwork then begin
    LaunchSketchboard(False);
    Exit;
  end;
  ShowItems := not sb_show_hide_items_on_pad_menu_entry.Checked;
  sbwindow.SetTrackpadVisibility(ShowItems);
  UpdateArtwork(ShowItems);
end;
