// SPDX-License-Identifier: GPL-3.0-or-later
// Included in pad_unit. Read generated coordinates without storing or rebuilding templates.
function CapturePlan(const Content, Extent: string; Diagram: Boolean): TJSONObject;
var
  rails, sleepers, members: TJSONArray;
  n, q, i, j, last, vertices: Integer;
  item: Ttemplate;
  datum: Int64;
  timber: array[0..3] of TPoint;
  starts: array of record railIndex, timberIndex: Integer; end;
  controlRail, controlTimber: Integer;
  draw, fit, frameRail, hasRail: Boolean;
  minX, minY, maxX, maxY: Integer;

  procedure FrameMM(left, bottom, right, top: Extended; const source: string);
  const limit = 21474836.47;
  begin
    if not ((left >= -limit) and (bottom >= -limit) and (right <= limit) and (top <= limit)
      and (left < right) and (bottom < top)) then
      raise ENoCalculatedTrack.Create('No usable ' + source + '. Choose another extent or cancel.');
    minX := Round(left * 100); minY := Round(bottom * 100);
    maxX := Round(right * 100); maxY := Round(top * 100);
    if (minX >= maxX) or (minY >= maxY) then
      raise ENoCalculatedTrack.Create('Too small for ' + source + '. Choose another extent or cancel.');
  end;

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
    if fit then begin
      if x < minX then minX := x;
      if x > maxX then maxX := x;
      if y < minY then minY := y;
      if y > maxY then maxY := y;
    end;
    if Assigned(dest) then dest.Add(TJSONArray.Create([Integer(x), Integer(y)]));
  end;

  procedure AddRail(xs, ys: Pointer; lastIndex: Integer; dy: Int64);
  var
    k, x, y, firstX, firstY: Integer;
    line: TJSONArray;
    started: Boolean;
  begin
    if lastIndex <= 0 then Exit;
    if (xs = nil) or (ys = nil) then
      raise Exception.Create('Incomplete rail coordinates.');
    if (lastIndex > intarray_max(xs)) or (lastIndex > intarray_max(ys)) then
      raise Exception.Create('Inconsistent rail lengths.');
    firstX := intarray_get(xs, 0);
    firstY := intarray_get(ys, 0);
    started := False;
    line := nil;
    for k := 1 to lastIndex do begin
      x := intarray_get(xs, k);
      y := intarray_get(ys, k);
      if not started then begin
        // Unused rail buffers can be allocated but entirely zero-filled.
        if (x = firstX) and (y = firstY) then Continue;
        started := True;
        hasRail := True;
        if fit then frameRail := True;
        // Measure all fitting geometry, even when a diagram draws only the gauge faces.
        if draw and (not Diagram or (q in [0, 3])) then begin
          line := TJSONArray.Create;
          rails.Add(line);
        end;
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
    corners := nil;
    if draw and not Diagram then begin
      corners := TJSONArray.Create;
      sleepers.Add(corners);
    end;
    for k := 0 to 3 do
      AddPoint(corners, timber[k].X, timber[k].Y + dy);
  end;

begin
  if Diagram and ((Content = 'control') or (Content = 'combined')) then
    raise ENoCalculatedTrack.Create('A diagram cannot show the control. Choose Detail or Cancel.');
  Result := TJSONObject.Create;
  try
    Result.Add('version', 1);
    rails := TJSONArray.Create;
    Result.Add('rails', rails);
    sleepers := TJSONArray.Create;
    Result.Add('sleepers', sleepers);
    members := nil;
    if Content <> 'visible' then begin
      Result.Integers['version'] := 2;
      Result.Add('content', Content);
      Result.Add('extent', Extent);
      Result.Add('diagram', Diagram);
      members := TJSONArray.Create;
      Result.Add('members', members);
    end;
    minX := High(Integer); minY := High(Integer);
    maxX := Low(Integer); maxY := Low(Integer);
    frameRail := False;
    vertices := 0;
    SetLength(starts, keeps_list.Count + 1);
    for n := 0 to keeps_list.Count - 1 do begin
      starts[n].railIndex := rails.Count;
      starts[n].timberIndex := sleepers.Count;
      item := Ttemplate(keeps_list.Objects[n]);
      if item = nil then Continue;
      if not item.bg_copied then Continue;
      draw := (Content = 'visible') or (Content = 'combined') or (Content = 'background') or
        ((Content = 'group') and item.group_selected);
      fit := ((Extent = 'selected') and draw) or (Extent = 'background') or
        ((Extent = 'group') and item.group_selected);
      if not (draw or fit) then Continue;
      with item.template_info.keep_dims.box_dims1 do
        if (bgnd_code_077 <> 1) or (fb_kludge_template_code <> 0)
          or align_info.dummy_template_flag then Continue;
      with item.template_info.bgnd_keep do begin
        for q := 0 to 29 do begin
          if q in [16..25] then Continue;
          if Diagram and not fit and not (q in [0, 3]) then Continue;
          if (list_bgnd_rails[q,0] = nil) and (list_bgnd_rails[q,1] = nil) then Continue;
          if (list_bgnd_rails[q,0] = nil) or (list_bgnd_rails[q,1] = nil) then
            raise Exception.Create('Incomplete background rail.');
          last := intarray_max(list_bgnd_rails[q,0]);
          if last <> intarray_max(list_bgnd_rails[q,1]) then
            raise Exception.Create('Mismatched background coordinates.');
          AddRail(list_bgnd_rails[q,0], list_bgnd_rails[q,1], last, 0);
        end;
        if Diagram and draw and (rails.Count - starts[n].railIndex <> 2) then
          raise ENoCalculatedTrack.CreateFmt('Template %d needs both stock rails. Choose Detail or Cancel.', [n + 1]);
        if (not Diagram or fit) and (list_bgnd_marks[4] <> nil) then begin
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
        if Assigned(members) and ((rails.Count > starts[n].railIndex) or
           (sleepers.Count > starts[n].timberIndex)) then
          members.Add(Format('%d (ID %d)', [n + 1, item.template_info.keep_dims.box_dims1.id_number]));
      end;
    end;

    // Background coordinates already contain the Y datum. Only the control needs it.
    draw := (Content = 'visible') or (Content = 'combined') or (Content = 'control');
    fit := ((Extent = 'selected') and draw) or (Extent = 'control');
    hasRail := False;
    if (draw or fit) and not hide_current_flag and calcs_done_and_valid and not abandon_calcs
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
      if Assigned(members) and (rails.Count > controlRail) then members.Add('Control');
    end;

    if ((Content = 'background') and (rails.Count = 0)) or ((Extent = 'background') and not frameRail) then
      raise ENoCalculatedTrack.Create('No background templates in storage. Store a template in Templot or choose the control.');
    if ((Content = 'control') or (Content = 'combined') or (Extent = 'control')) and not hasRail then
      raise ENoCalculatedTrack.Create('No visible control template. Show calculated control track or choose a background.');
    if ((Content = 'group') and (rails.Count = 0)) or ((Extent = 'group') and not frameRail) then
      raise ENoCalculatedTrack.Create('No visible template group. Select a template group on the Trackpad or choose another option.');
    if rails.Count = 0 then raise ENoCalculatedTrack.Create('No calculated track available.');
    if Extent = 'shapes' then begin
      if not Assigned(bgnd_form) then
        raise ENoCalculatedTrack.Create('No background shapes. Choose another extent or cancel.');
      if bgnd_form.bgnd_shapes_listbox.Items.Count = 0 then
        raise ENoCalculatedTrack.Create('No background shapes. Choose another extent or cancel.');
      with get_fit_all_shapes_size_mm(False, True) do
        FrameMM(min.x, min.y, max.x, max.y, 'background shapes');
    end;
    if Extent = 'boundary' then begin
      if not draw_export_rectangle_flag then
        raise ENoCalculatedTrack.Create('Set the export boundary in Templot or choose another extent.');
      FrameMM(Min(output_rectangle_x1, output_rectangle_x2), Min(output_rectangle_y1, output_rectangle_y2),
        Max(output_rectangle_x1, output_rectangle_x2), Max(output_rectangle_y1, output_rectangle_y2), 'export boundary');
    end;
    if Assigned(members) then
      Result.Add('bounds', TJSONArray.Create([minX, minY, maxX, maxY]));
  except
    Result.Free;
    raise;
  end;
end;

function CaptureTrack: TJSONObject;
begin
  Result := CapturePlan('visible', 'selected', False);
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
    sbwindow.OpenSketchboard(pad_form, @CaptureTrack, @UpdateArtwork, AllowBlank, @CapturePlan);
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
