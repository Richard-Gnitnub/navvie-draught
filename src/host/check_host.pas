// SPDX-License-Identifier: GPL-3.0-or-later
// Stand-ins for 564g rail, timber and template arrays. No archived source is executed.
program check_host;

{$mode delphi}{$booleval on}{$assertions on}
uses
  {$IFDEF SB_LCL}Interfaces, Forms, Graphics, Controls, StdCtrls, gtk2, glib2, sbwindow, sbcanvas, sbmodel,{$ENDIF}
  SysUtils, Classes, Types, Math, fpjson;

type
  Tpad_form = class({$IFDEF SB_LCL}TForm{$ELSE}TComponent{$ENDIF})
  public
    sb_show_hide_items_on_pad_menu_entry: record Checked: Boolean; end;
    {$IFDEF SB_LCL}procedure ChooseTemplates(Data: PtrInt);{$ENDIF}
    procedure sketchboard_buttonClick(Sender: TObject);
    procedure sb_show_hide_items_on_pad_menu_entryClick(Sender: TObject);
  end;
  {$IFNDEF SB_LCL}
  ENoCalculatedTrack = class(Exception);
  TCaptureTrack = function: TJSONObject;
  TCapturePlan = function(const Content, Extent: string; Diagram: Boolean): TJSONObject;
  TUpdateArtwork = procedure(Available: Boolean);
  sbwindow = class
    class procedure OpenSketchboard(Owner: TComponent; Capture: TCaptureTrack; Update: TUpdateArtwork; AllowBlank: Boolean; Plan: TCapturePlan);
    class function HasTrackpadArtwork: Boolean;
    class procedure SetTrackpadVisibility(Enabled: Boolean);
  end;
  {$ENDIF}
  Ttemplate = class
    bg_copied, group_selected: Boolean;
    template_info: record
      keep_dims: record
        box_dims1: record
          bgnd_code_077, fb_kludge_template_code, id_number: Integer;
          align_info: record dummy_template_flag: Boolean; end;
        end;
      end;
      bgnd_keep: record
        list_bgnd_rails: array[0..48, 0..1] of Pointer;
        list_bgnd_marks: array[0..7] of Pointer;
      end;
    end;
  end;
  TTestShapes = class
    bgnd_shapes_listbox: record Items: TStringList; end;
  end;
  Textents = record
    min, max: record x, y: Extended; end;
  end;
  Tmark = record p1, p2: TPoint; code: Integer; end;
  TListData = array[0..3] of Integer;
  PListData = ^TListData;

var
  bgnd_form: TTestShapes;
  shapeLimits: Textents;
  draw_export_rectangle_flag: Boolean;
  output_rectangle_x1, output_rectangle_y1, output_rectangle_x2, output_rectangle_y2: Extended;
  keeps_list: TStringList;
  calcs_done_and_valid, abandon_calcs, dummy_template, plain_track: Boolean;
  hide_current_flag: Boolean;
  turnoutx, y_datum: Extended;
  aqyn: array[0..48] of Boolean;
  xy_p: array[0..48, 0..1] of Pointer;
  nlmax_array: array[0..48] of Integer;
  marks_list: array of Tmark;
  mark_index: Integer;
  pad_form: Tpad_form;
  messageText: string;
  redraws: Integer;
  {$IFDEF SB_LCL}
  cancelled: Boolean;
  {$ELSE}
  readTrack: TCaptureTrack;
  sendArtwork: TUpdateArtwork;
  hasArtwork, visibleArtwork: Boolean;
  {$ENDIF}

{$IFDEF SB_LCL}
// Respond only to this fixture's own GTK2 save prompt.
function gtk_dialog_get_widget_for_response(dialog: PGtkDialog; id: gint): PGtkWidget;
  cdecl; external gtklib;

function CancelPrompt(Data: gpointer): gboolean; cdecl;
var
  windows, node: PGList;
  button: PGtkWidget;
begin
  windows := gtk_window_list_toplevels;
  node := windows;
  while node <> nil do begin
    if GTK_IS_MESSAGE_DIALOG(node^.Data) then begin
      button := gtk_dialog_get_widget_for_response(PGtkDialog(node^.Data), GTK_RESPONSE_CANCEL);
      if button <> nil then begin
        gtk_button_clicked(PGtkButton(button));
        cancelled := True;
        Break;
      end;
    end;
    node := node^.next;
  end;
  g_list_free(windows);
  Result := not cancelled;
end;
{$ELSE}
class procedure sbwindow.OpenSketchboard(Owner: TComponent; Capture: TCaptureTrack; Update: TUpdateArtwork; AllowBlank: Boolean; Plan: TCapturePlan);
begin
  Assert(Owner = pad_form);
  readTrack := Capture;
  sendArtwork := Update;
end;

class function sbwindow.HasTrackpadArtwork: Boolean;
begin
  Result := hasArtwork;
end;

class procedure sbwindow.SetTrackpadVisibility(Enabled: Boolean);
begin
  visibleArtwork := Enabled;
end;
{$ENDIF}

procedure redraw_pad(on_idle, allow_rollback: Boolean);
begin
  Assert(on_idle and not allow_rollback, 'Unexpected rollback or synchronous redraw');
  Inc(redraws);
end;

procedure show_modal_message(const msg: string);
begin
  messageText := msg;
end;

function intarray_max(p: Pointer): Integer;
begin
  Result := PListData(p)^[0];
end;

function intarray_get(p: Pointer; i: Integer): Integer;
begin
  Assert((i >= 0) and (i <= intarray_max(p)));
  Result := PListData(p)^[i+1];
end;

function get_fit_all_shapes_size_mm(trackpadOnly, outputOnly: Boolean): Textents;
begin
  Assert(not trackpadOnly and outputOnly);
  Result := shapeLimits;
end;

{$I open_sketchboard.inc}

procedure CheckDisplay(ShowItems: Boolean);
begin
  Assert(pad_form.sb_show_hide_items_on_pad_menu_entry.Checked = ShowItems, 'Wrong trackpad visibility');
  Assert(redraws > 0, 'No trackpad redraw');
  redraws := 0;
end;

{$IFDEF SB_LCL}
procedure VerifyOverlay(Expected: TColor = clRed);
var
  B: TBitmap;
begin
  B := TBitmap.Create;
  try
    B.SetSize(160, 160);
    B.Canvas.Brush.Color := clBlue;
    B.Canvas.FillRect(0, 0, 160, 160);
    // Model rectangle (10,20)..(20,10). The near edge is at pixel (60,40).
    sbwindow.DrawTrackpadArtwork(B.Canvas, 40, 100, 2, -3);
    Assert(B.Canvas.Pixels[65,45] = Expected, 'Wrong artwork, visibility or origin/scale');
    Assert(B.Canvas.Pixels[59,45] = clBlue, 'Left edge misaligned');
    Assert(B.Canvas.Pixels[65,39] = clBlue, 'Top edge misaligned');
    Assert(B.Canvas.Pixels[65,145] = clBlue, 'Mirrored artwork');
  finally
    B.Free;
  end;
end;

procedure VerifyReturn(Board: TSketchboardForm);
begin
  Board.Editor.Doc.Arrays['placement'] := TJSONArray.Create([50, 50, 1]);
  Board.Editor.Items.Add(GetJSON('{"kind":"rect","fill":"#ff0000","stroke":"none","points":[[60,30],[70,40]]}'));
  Board.PublishArtwork(True);
  CheckDisplay(True);
  Assert(sbwindow.HasTrackpadArtwork);
  VerifyOverlay;
  Board.PublishArtwork(False);
  CheckDisplay(False);
  Assert(sbwindow.HasTrackpadArtwork, 'Hiding lost artwork');
  VerifyOverlay(clBlue);
  pad_form.sb_show_hide_items_on_pad_menu_entryClick(nil);
  CheckDisplay(True);
  pad_form.sb_show_hide_items_on_pad_menu_entryClick(nil);
  CheckDisplay(False);
  Board.Editor.SelectAll;
  Board.Editor.SetValue('fill', TJSONString.Create('#00ff00'));
  Assert(not pad_form.sb_show_hide_items_on_pad_menu_entry.Checked, 'Edit overrode Alt+End');
  VerifyOverlay(clBlue);
  pad_form.sb_show_hide_items_on_pad_menu_entryClick(nil);
  CheckDisplay(True);
  VerifyOverlay(clLime);
  Board.Editor.Undo;
  CheckDisplay(True);
  VerifyOverlay;
  Board.Editor.SelectAll;
  Board.Editor.Operate(opDelete);
  CheckDisplay(False);
  Assert(not sbwindow.HasTrackpadArtwork, 'Stale artwork after delete');
  VerifyOverlay(clBlue);
  Board.Editor.Undo;
  CheckDisplay(True);
  VerifyOverlay;
end;
{$ELSE}
procedure VerifyReturn;
begin
  Assert(Assigned(sendArtwork));
  hasArtwork := True;
  sendArtwork(True);
  CheckDisplay(True);
  visibleArtwork := True;
  pad_form.sb_show_hide_items_on_pad_menu_entryClick(nil);
  CheckDisplay(False);
  Assert(not visibleArtwork, 'Editor visibility mismatch');
  pad_form.sb_show_hide_items_on_pad_menu_entryClick(nil);
  CheckDisplay(True);
  Assert(visibleArtwork, 'Editor visibility mismatch');
  sendArtwork(False);
  CheckDisplay(False);
  hasArtwork := False;
end;
{$ENDIF}

const
  background = '[[[-100,-300],[180,70],[420,200]],[[-300,-100],[70,180],[200,420]]]';
  control = '[[[-100,934],[180,1304]]]';
  both = '[[[-100,-300],[180,70],[420,200]],[[-300,-100],[70,180],[200,420]],[[-100,934],[180,1304]]]';
  allTimbers = '[[[10,30],[10,80],[20,80],[20,30]],[[3,1238],[3,1242],[5,1242],[5,1238]]]';

{$IFDEF SB_LCL}
const
  ApplyGroup = 0;
  CancelDiagram = 1;
  AcceptDetail = 2;

procedure Tpad_form.ChooseTemplates(Data: PtrInt);
var
  dialog: TForm;
  contents, frame, mode: TComboBox;
  apply, detail: TButton;
begin
  dialog := FindComponent('OpenSketchboardForm').FindComponent('TemplateSelection') as TForm;
  Assert(Assigned(dialog), 'Missing selection dialog');
  contents := dialog.FindComponent('Templates') as TComboBox;
  frame := dialog.FindComponent('FitTo') as TComboBox;
  if Data<>ApplyGroup then begin
    mode := dialog.FindComponent('Mode') as TComboBox;
    apply := dialog.FindComponent('ApplyPlan') as TButton;
    contents.ItemIndex := contents.Items.IndexOf('Control only');
    frame.ItemIndex := frame.Items.IndexOf('Control only');
    mode.ItemIndex := mode.Items.IndexOf('Diagram');
    mode.OnChange(mode);
    Assert(not apply.Enabled, 'Control in diagram mode cannot be applied');
    Assert(Pos('Detail',(dialog.FindComponent('Summary') as TMemo).Text)>0);
    detail := dialog.FindComponent('UseDetail') as TButton;
    Assert(Assigned(detail), 'Offer detail or cancellation');
    Assert(detail.Visible);
    if Data=CancelDiagram then begin
      (dialog.CancelControl as TButton).Click;
      Exit;
    end;
    detail.Click;
    Assert((mode.Text='Detail') and apply.Enabled);
    Assert(Pos('Control',(dialog.FindComponent('Summary') as TMemo).Text)>0);
    apply.Click;
    Exit;
  end;
  contents.ItemIndex := contents.Items.IndexOf('Template group');
  frame.ItemIndex := frame.Items.IndexOf('All backgrounds');
  contents.OnChange(contents);
  with dialog.FindComponent('Summary') as TMemo do begin
    Assert((Pos('ID 41',Text)>0) and (Pos('ID 43',Text)>0) and (Pos('ID 42',Text)=0), Text);
    Assert(Pos('62 mm',Text)>0, 'Frame limits missing from preview');
  end;
  (dialog.FindComponent('ApplyPlan') as TButton).Click;
end;

procedure CheckGroupWindow;
var
  editorForm: TSketchboardForm;
  artwork, placement, before: string;
  button: TButton;
  i, j: Integer;
  explained: Boolean;
begin
  pad_form.sketchboard_buttonClick(nil);
  editorForm := pad_form.FindComponent('OpenSketchboardForm') as TSketchboardForm;
  artwork := editorForm.Editor.Doc.Arrays['items'].AsJSON;
  button := nil;
  for i := 0 to editorForm.ComponentCount-1 do
    if editorForm.Components[i].FindComponent('ChooseTemplates') <> nil then
      button := editorForm.Components[i].FindComponent('ChooseTemplates') as TButton;
  Assert(Assigned(button), 'Templates button missing from the linked editor');
  Assert(button.Visible);
  Application.QueueAsyncCall(pad_form.ChooseTemplates,ApplyGroup);
  button.Click;
  with editorForm.Editor.Doc do begin
    Assert(Objects['track'].Strings['content']='group');
    Assert(Objects['track'].Arrays['rails'].Count=2);
    Assert(Abs(Arrays['placement'].Floats[2] - (Arrays['page'].Floats[0]-30)/100)<1e-8);
    Assert(Arrays['items'].AsJSON=artwork);
  end;
  Assert(keeps_list.Count=3);
  // This fit is height-limited by the unselected middle template's 62 mm frame.
  editorForm.Editor.Reframe(270,100);
  Assert(Abs(editorForm.Editor.Doc.Arrays['placement'].Floats[2]*62-80)<0.001,
    'Fit drawing to paper forgot the chosen model extent: ' + editorForm.Editor.Doc.Arrays['placement'].AsJSON);
  editorForm.Editor.Undo;
  placement := editorForm.Editor.Doc.Arrays['placement'].AsJSON;
  Ttemplate(keeps_list.Objects[0]).group_selected := False;
  editorForm.UpdateTrack;
  with editorForm.Editor.Doc do begin
    Assert(Objects['track'].Arrays['rails'].Count=1, 'Refresh silently included all templates');
    Assert(Objects['track'].Arrays['members'].Strings[0]='3 (ID 43)');
    Assert((Arrays['placement'].AsJSON=placement) and (Arrays['items'].AsJSON=artwork));
  end;
  before := editorForm.Editor.Doc.AsJSON;
  Ttemplate(keeps_list.Objects[2]).group_selected := False;
  editorForm.UpdateTrack;
  Assert(editorForm.Editor.Doc.AsJSON=before, 'An empty template group replaced the plan');
  explained := False;
  for i := 0 to editorForm.ComponentCount-1 do
    for j := 0 to editorForm.Components[i].ComponentCount-1 do
      if editorForm.Components[i].Components[j] is TLabel then
        with TLabel(editorForm.Components[i].Components[j]) do
          if Visible and (Pos('template group',Caption)>0) and (Pos('Select',Caption)>0) then
            explained := True;
  Assert(explained, 'Missing template group needs a visible recovery action');
  Ttemplate(keeps_list.Objects[2]).group_selected := True;
  Ttemplate(keeps_list.Objects[0]).group_selected := True;
  Application.QueueAsyncCall(pad_form.ChooseTemplates,CancelDiagram);
  button.Click;
  Assert(editorForm.Editor.Doc.AsJSON=before, 'Cancelled choice changed the plan');
  Application.QueueAsyncCall(pad_form.ChooseTemplates,AcceptDetail);
  button.Click;
  with editorForm.Editor.Doc.Objects['track'] do begin
    Assert(not Booleans['diagram'] and (Strings['content']='control'));
    Assert(Arrays['members'].FormatJSON(AsCompressedJSON)='["Control"]');
    Assert(Arrays['rails'].Count=1);
  end;
  Assert(keeps_list.Count=3);
  editorForm.Editor.Undo;
  Assert(editorForm.Editor.Doc.AsJSON=before, 'Selection undo lost the previous frame');
end;
{$ENDIF}

procedure CheckSelection;
var
  templates: array[0..2] of Ttemplate;
  stations: TListData = (2,0,5000,10000);
  rows: array[0..2] of TListData =
    ((2,0,100,0), (2,6000,6200,6000), (2,2000,2300,2000));
  i: Integer;
  // Chords using a 3:4:5 triangle. The sagitta is one fifth of each radius.
  farSide: TListData = (2,1200,1300,1200);
  edge: array[0..4] of TListData =
    ((2,10,20,0),(2,6000,8000,0),(2,10,20,0),(2,8000,6000,0),(2,293,0,0));
  oldX: TListData = (2,0,217800,435600);
  oldY: TListData = (2,0,72600,0);
  newX: TListData = (2,0,120000,240000);
  newY: TListData = (2,-1234,38766,-1234);
  plan: TJSONObject;
  {$IFDEF SB_LCL}x1, y1, x2, y2: Double;{$ENDIF}

  procedure Refuse(const content, extent, reason: string; diagram: Boolean = False);
  begin
    try
      CapturePlan(content, extent, diagram).Free;
    except
      on e: Exception do begin
        Assert(Pos(reason, e.Message) > 0, e.Message);
        Exit;
      end;
    end;
    Assert(False, 'Missing refusal: ' + reason);
  end;

begin
  keeps_list.Clear;
  for i := 0 to 2 do begin
    templates[i] := Ttemplate.Create;
    with templates[i] do begin
      bg_copied := True;
      group_selected := i <> 1;
      template_info.keep_dims.box_dims1.bgnd_code_077 := 1;
      template_info.keep_dims.box_dims1.id_number := 41 + i;
      template_info.bgnd_keep.list_bgnd_rails[0,0] := @stations;
      template_info.bgnd_keep.list_bgnd_rails[0,1] := @rows[i];
    end;
    keeps_list.AddObject('Branch', templates[i]);
  end;
  try
    xy_p[0,0] := @newX; xy_p[0,1] := @newY;
    nlmax_array[0] := 2;
    plan := CapturePlan('group', 'selected', False);
    try
      Assert(plan.Arrays['members'].FormatJSON(AsCompressedJSON) =
        '["1 (ID 41)","3 (ID 43)"]', 'Group membership');
      Assert(plan.Arrays['rails'].FormatJSON(AsCompressedJSON) =
        '[[[0,0],[5000,100],[10000,0]],[[0,2000],[5000,2300],[10000,2000]]]', 'Group geometry');
    finally
      plan.Free;
    end;
    plan := CapturePlan('group', 'background', False);
    try
      Assert(plan.Arrays['rails'].Count = 2, 'A wider frame added a template');
      Assert(plan.Arrays['bounds'].FormatJSON(AsCompressedJSON) = '[0,0,10000,6200]', 'All background frame');
    finally
      plan.Free;
    end;
    bgnd_form := TTestShapes.Create;
    bgnd_form.bgnd_shapes_listbox.Items := TStringList.Create;
    try
      Refuse('group', 'shapes', 'shapes');
      bgnd_form.bgnd_shapes_listbox.Items.Add('Layout edge');
      shapeLimits.min.x := -12.34; shapeLimits.max.x := 78;
      shapeLimits.min.y := -5; shapeLimits.max.y := 102.03;
      plan := CapturePlan('group', 'shapes', False);
      try
        Assert(plan.Arrays['bounds'].FormatJSON(AsCompressedJSON) = '[-1234,-500,7800,10203]');
        Assert(plan.Arrays['members'].Count = 2);
      finally
        plan.Free;
      end;
      shapeLimits.min.x := 1000;
      Refuse('group', 'shapes', 'shapes');
    finally
      bgnd_form.bgnd_shapes_listbox.Items.Free;
      FreeAndNil(bgnd_form);
    end;
    Refuse('background', 'boundary', 'boundary');
    draw_export_rectangle_flag := True;
    output_rectangle_x1 := 200; output_rectangle_x2 := -2;
    output_rectangle_y1 := 30; output_rectangle_y2 := -10;
    plan := CapturePlan('background', 'boundary', False);
    try
      Assert(plan.Arrays['members'].Count = 3);
      Assert(plan.Arrays['bounds'].FormatJSON(AsCompressedJSON) = '[-200,-1000,20000,3000]');
    finally
      plan.Free;
    end;
    output_rectangle_x1 := -2;
    Refuse('background', 'boundary', 'boundary');
    draw_export_rectangle_flag := False;
    Refuse('group', 'selected', 'stock rails', True);
    for i := 0 to 2 do with templates[i].template_info.bgnd_keep do begin
      list_bgnd_rails[3,0] := @stations;
      list_bgnd_rails[3,1] := @farSide;
    end;
    for i := 0 to 4 do templates[1].template_info.bgnd_keep.list_bgnd_marks[i] := @edge[i];
    plan := CapturePlan('group', 'background', True);
    try
      Assert(plan.Arrays['bounds'].FormatJSON(AsCompressedJSON) = '[0,0,10000,8000]');
      Assert(plan.Arrays['rails'].Count = 4);
    finally
      plan.Free;
    end;
    plan := CapturePlan('background', 'background', True);
    try
      Assert(plan.Arrays['bounds'].FormatJSON(AsCompressedJSON) = '[0,0,10000,8000]',
        'Drawing all templates changed the same background frame');
      Assert((plan.Arrays['rails'].Count = 6) and (plan.Arrays['sleepers'].Count = 0));
      // The omitted timber still sets the top of the diagram frame.
      {$IFDEF SB_LCL}CheckTrack(plan,x1,y1,x2,y2);{$ENDIF}
    finally
      plan.Free;
    end;
    for i := 0 to 4 do templates[1].template_info.bgnd_keep.list_bgnd_marks[i] := nil;
    plan := CapturePlan('group', 'selected', True);
    try
      Assert(plan.Booleans['diagram'] and (plan.Strings['content'] = 'group'));
      Assert((plan.Strings['extent'] = 'selected') and (plan.Arrays['members'].Count = 2));
      Assert((plan.Arrays['rails'].Count = 4) and (plan.Arrays['sleepers'].Count = 0));
    finally
      plan.Free;
    end;
    for i := 0 to 2 do with templates[i].template_info.bgnd_keep do begin
      list_bgnd_rails[3,0] := nil;
      list_bgnd_rails[3,1] := nil;
    end;
    // A partial template can contribute only timbers to a detail drawing.
    with templates[2].template_info.bgnd_keep do begin
      list_bgnd_rails[0,0] := nil;
      list_bgnd_rails[0,1] := nil;
      for i := 0 to 4 do list_bgnd_marks[i] := @edge[i];
      plan := CapturePlan('group', 'selected', False);
      try
        Assert((plan.Arrays['rails'].Count = 1) and (plan.Arrays['sleepers'].Count = 1));
        Assert(plan.Arrays['members'].FormatJSON(AsCompressedJSON) = '["1 (ID 41)","3 (ID 43)"]',
          'Timber-only member missing');
        {$IFDEF SB_LCL}CheckTrack(plan,x1,y1,x2,y2);{$ENDIF}
      finally
        plan.Free;
      end;
      for i := 0 to 4 do list_bgnd_marks[i] := nil;
      list_bgnd_rails[0,0] := @stations;
      list_bgnd_rails[0,1] := @rows[2];
    end;
    {$IFDEF SB_LCL}CheckGroupWindow;{$ENDIF}
    templates[0].group_selected := False;
    templates[2].group_selected := False;
    Refuse('group', 'background', 'group');
    Refuse('background', 'group', 'group');
    Assert(keeps_list.Count = 3);
    keeps_list.Delete(2);
    keeps_list.Delete(1);
    with templates[0].template_info.bgnd_keep do begin
      list_bgnd_rails[0,0] := @oldX;
      list_bgnd_rails[0,1] := @oldY;
    end;
    plan := CapturePlan('control', 'background', False);
    try
      Assert(plan.Arrays['members'].FormatJSON(AsCompressedJSON) = '["Control"]');
      Assert(plan.Arrays['rails'].Count = 1);
      Assert(plan.Arrays['bounds'].FormatJSON(AsCompressedJSON) = '[0,0,435600,72600]');
    finally
      plan.Free;
    end;
    hide_current_flag := True;
    Refuse('combined', 'selected', 'control');
    hide_current_flag := False;
    Refuse('control', 'selected', 'Detail', True);
    plan := CapturePlan('combined', 'control', False);
    try
      Assert(plan.Arrays['members'].FormatJSON(AsCompressedJSON) = '["1 (ID 41)","Control"]');
      Assert(plan.Arrays['rails'].FormatJSON(AsCompressedJSON) =
        '[[[0,0],[217800,72600],[435600,0]],[[0,0],[120000,40000],[240000,0]]]', 'Curve composition');
      Assert(plan.Arrays['bounds'].FormatJSON(AsCompressedJSON) = '[0,0,240000,40000]');
      Assert(keeps_list.Count = 1);
    finally
      plan.Free;
    end;
    keeps_list.Clear;
    Refuse('background', 'selected', 'storage');
    Refuse('control', 'background', 'storage');
    hide_current_flag := True;
    Refuse('control', 'selected', 'control');
    hide_current_flag := False;
    plan := CapturePlan('combined', 'control', False);
    try
      Assert(plan.Arrays['members'].FormatJSON(AsCompressedJSON) = '["Control"]');
      Assert(plan.Arrays['rails'].FormatJSON(AsCompressedJSON) = '[[[0,0],[120000,40000],[240000,0]]]');
      Assert(keeps_list.Count = 0, 'Capture stored the control');
    finally
      plan.Free;
    end;
  finally
    xy_p[0,0] := nil; xy_p[0,1] := nil;
    keeps_list.Clear;
    for i := 0 to 2 do templates[i].Free;
  end;
end;

procedure VerifyTrack(snapshot: TJSONObject; const expectedRails, expectedTimbers: string);
begin
  Assert(snapshot.Count = 3);
  Assert(snapshot.Integers['version'] = 1);
  Assert(snapshot.Arrays['rails'].FormatJSON(AsCompressedJSON) = expectedRails, 'rail mismatch');
  Assert(snapshot.Arrays['sleepers'].FormatJSON(AsCompressedJSON) = expectedTimbers, 'timber mismatch');
end;

procedure RejectTrack(const errorText: string);
begin
  try
    CaptureTrack.Free;
  except
    on E: Exception do begin
      Assert(Pos(errorText, E.Message) > 0, E.Message);
      Exit;
    end;
  end;
  Assert(False, 'Damaged data was accepted');
end;

// One visible control copy of a stored plain track after a BOX reload.
procedure VerifyControlCopy(bg: Ttemplate);
var
  shiftedY: TListData = (2,-1534,-1164,-1034);
  snapshot: TJSONObject;

  procedure CheckPlan(const content, expectedMembers: string);
  {$IFDEF SB_LCL}
  var
    x1, y1, x2, y2: Double;
  {$ENDIF}
  begin
    snapshot := CapturePlan(content, 'background', False);
    try
      Assert(snapshot.Arrays['members'].FormatJSON(AsCompressedJSON) = expectedMembers,
        'Control copy membership');
      Assert(snapshot.Arrays['rails'].FormatJSON(AsCompressedJSON) = '[[[-100,-300],[180,70],[420,200]]]');
      Assert(snapshot.Arrays['sleepers'].FormatJSON(AsCompressedJSON) = '[[[10,30],[10,80],[20,80],[20,30]]]');
      Assert(snapshot.Arrays['bounds'].FormatJSON(AsCompressedJSON) = '[-100,-300,420,200]');
      {$IFDEF SB_LCL}CheckTrack(snapshot,x1,y1,x2,y2);{$ENDIF}
    finally
      snapshot.Free;
    end;
  end;

  procedure CheckCount(Count: Integer);
  begin
    snapshot := CaptureTrack;
    try
      Assert(snapshot.Arrays['rails'].Count = Count, 'Control copy rail count');
      Assert(snapshot.Arrays['sleepers'].Count = Count, 'Control copy timber count');
    finally
      snapshot.Free;
    end;
  end;

begin
  bg.template_info.keep_dims.box_dims1.align_info.dummy_template_flag := False;
  bg.template_info.keep_dims.box_dims1.id_number := 41;
  bg.template_info.bgnd_keep.list_bgnd_rails[29,0] := nil;
  bg.template_info.bgnd_keep.list_bgnd_rails[29,1] := nil;
  keeps_list.AddObject('station', bg);
  xy_p[0,1] := @shiftedY;
  nlmax_array[0] := 2;
  mark_index := 2;
  marks_list[0].p1 := Point(10,-1204); marks_list[0].p2 := Point(10,-1154);
  marks_list[1].p1 := Point(20,-1154); marks_list[1].p2 := Point(20,-1204);
  CheckCount(1);
  // Suppress the exact copy only when its stored counterpart is drawn.
  CheckPlan('combined', '["1 (ID 41)"]');
  CheckPlan('control', '["Control"]');
  Inc(marks_list[1].p2.X);
  CheckCount(2); // A single changed corner keeps the entire control.
  Dec(marks_list[1].p2.X);
  Inc(shiftedY[3]);
  CheckCount(2); // A single changed rail endpoint also keeps the control.
  Dec(shiftedY[3]);
  keeps_list.AddObject('second stored copy', bg);
  CheckCount(2); // Background duplicates are owned by Templot.
  xy_p[0,1] := nil;
end;

var
  {$IFDEF SB_LCL}
  board: TSketchboardForm;
  originalPlacement: string;
  {$ENDIF}
  current, original: TJSONObject;
  bg: Ttemplate;
  j: Integer;
  x: TListData = (2,-100,180,420);
  y: TListData = (2,-300,70,200);
  zero: TListData = (2,0,0,0);
  marks: array[0..4] of TListData =
    ((2,10,20,0),(2,30,80,0),(2,10,20,0),(2,80,30,0),(2,293,0,0));

begin
  {$IFDEF SB_LCL}
  Application.Initialize;
  Application.CaptureExceptions := False;
  pad_form := Tpad_form.CreateNew(nil);
  {$ELSE}
  pad_form := Tpad_form.Create(nil);
  {$ENDIF}
  keeps_list := TStringList.Create;
  bg := Ttemplate.Create;
  original := nil;
  try
    RejectTrack('No calculated track');
    {$IFDEF SB_LCL}
    pad_form.sb_show_hide_items_on_pad_menu_entryClick(nil);
    Assert(Pos('No calculated track', messageText) > 0);
    Assert(pad_form.FindComponent('OpenSketchboardForm') = nil);
    Assert(CanCloseSketchboard);
    messageText := '';

    // The Sketchboard button can start blank even when Alt+End has nothing to show.
    pad_form.sketchboard_buttonClick(nil);
    board := pad_form.FindComponent('OpenSketchboardForm') as TSketchboardForm;
    Assert(Assigned(board), 'Empty Trackpad failed to launch Sketchboard');
    Assert((messageText = '') and board.Visible and board.Editor.Doc.Nulls['track']);
    Assert(not board.Editor.Modified and not sbwindow.HasTrackpadArtwork);
    board.Free;
    {$ENDIF}
    bg.bg_copied := True;
    bg.template_info.keep_dims.box_dims1.bgnd_code_077 := 1;
    with bg.template_info.bgnd_keep do begin
      list_bgnd_rails[0,0] := @x; list_bgnd_rails[0,1] := @y;
      list_bgnd_rails[1,0] := @zero; list_bgnd_rails[1,1] := @zero;
      list_bgnd_rails[24,0] := @y; list_bgnd_rails[24,1] := @x;
      list_bgnd_rails[29,0] := @y; list_bgnd_rails[29,1] := @x;
      list_bgnd_rails[30,0] := @x; list_bgnd_rails[30,1] := @y;
      for j := 0 to 4 do list_bgnd_marks[j] := @marks[j];
    end;
    keeps_list.AddObject('station', bg);
    calcs_done_and_valid := True;
    turnoutx := 4.2;
    y_datum := 12.34;
    aqyn[26] := True;
    xy_p[26,0] := @x; xy_p[26,1] := @y;
    nlmax_array[26] := 1;
    mark_index := 2;
    SetLength(marks_list, mark_index);
    marks_list[0].code := 203;
    marks_list[0].p1 := Point(3,4); marks_list[0].p2 := Point(3,8);
    marks_list[1].p1 := Point(5,8); marks_list[1].p2 := Point(5,4);
    pad_form.sketchboard_buttonClick(nil);
    Assert(messageText = '', messageText);
    {$IFDEF SB_LCL}
    board := pad_form.FindComponent('OpenSketchboardForm') as TSketchboardForm;
    Assert(Assigned(board), 'Missing editor');
    Assert(board.Visible);
    VerifyTrack(board.Editor.Doc.Objects['track'], both, allTimbers);
    board.Editor.MarkSaved;
    originalPlacement := board.Editor.Doc.Arrays['placement'].AsJSON;
    pad_form.sketchboard_buttonClick(nil);
    Assert(pad_form.FindComponent('OpenSketchboardForm') = board);
    {$ELSE}
    Assert(Assigned(readTrack));
    VerifyReturn;
    {$ENDIF}
    original := CaptureTrack;
    VerifyTrack(original, both, allTimbers);
    hide_current_flag := True;
    current := CaptureTrack;
    try
      VerifyTrack(current, background, '[[[10,30],[10,80],[20,80],[20,30]]]');
    finally
      current.Free;
    end;
    hide_current_flag := False;
    nlmax_array[26] := 3;
    RejectTrack('Inconsistent rail lengths');
    {$IFDEF SB_LCL}
    try
      board.UpdateTrack;
      Assert(False, 'Bad refresh was accepted');
    except
      on E: Exception do Assert(Pos('Inconsistent rail lengths', E.Message) > 0, E.Message);
    end;
    VerifyTrack(board.Editor.Doc.Objects['track'], both, allTimbers);
    Assert(not board.Editor.Modified);
    {$ENDIF}
    nlmax_array[26] := 1;
    y[0] := 1;
    RejectTrack('Mismatched background');
    y[0] := 2;
    mark_index := 3;
    RejectTrack('Incomplete control marks');
    mark_index := 1;
    RejectTrack('Incomplete control timber');
    mark_index := 2;
    marks[4][2] := 233;
    RejectTrack('Incomplete background timber');
    marks[4][2] := 0;
    y_datum := 21474836.47;
    RejectTrack('drawing limits');
    y_datum := 12.34;
    abandon_calcs := True;
    {$IFDEF SB_LCL}
    VerifyTrack(board.Editor.Doc.Objects['track'], both, allTimbers);
    board.UpdateTrack;
    Assert(board.Editor.Modified);
    Assert(board.Editor.Doc.Arrays['placement'].AsJSON = originalPlacement);
    board.Editor.Undo;
    VerifyTrack(board.Editor.Doc.Objects['track'], both, allTimbers);
    Assert(not board.Editor.Modified);
    board.Editor.Undo(True);
    Assert(board.Editor.Modified);
    g_timeout_add(20, @CancelPrompt, nil);
    Assert(not CanCloseSketchboard, 'Dirty drawing bypassed quit guard');
    Assert(cancelled and board.Visible and board.Editor.Modified);
    current := board.Editor.Doc.Objects['track'].Clone as TJSONObject;
    VerifyReturn(board);
    board.Close;
    Application.ProcessMessages;
    Assert(not board.Visible and board.Editor.Modified);
    Assert(pad_form.FindComponent('OpenSketchboardForm') = board);
    VerifyOverlay;
    cancelled := False;
    g_timeout_add(20, @CancelPrompt, nil);
    Assert(not CanCloseSketchboard, 'Hidden drawing bypassed quit guard');
    Assert(cancelled);
    pad_form.sketchboard_buttonClick(nil);
    Assert(board.Visible and board.Editor.Modified);
    VerifyOverlay;
    SaveDrawing(board.Editor.Doc, 'return.sketchboard');
    board.Editor.MarkSaved;
    board.Editor.Replace(NewDrawing);
    CheckDisplay(False);
    Assert(not sbwindow.HasTrackpadArtwork, 'New document left stale artwork');
    board.LoadFile('return.sketchboard');
    CheckDisplay(True);
    VerifyOverlay;
    board.Close;
    Assert(CanCloseSketchboard);
    {$ELSE}
    current := readTrack();
    {$ENDIF}
    try
      VerifyTrack(current, background, '[[[10,30],[10,80],[20,80],[20,30]]]');
    finally
      current.Free;
    end;
    VerifyTrack(original, both, allTimbers);
    Assert((x[1] = -100) and (y[1] = -300) and (marks_list[0].p1.Y = 4));
    abandon_calcs := False;
    dummy_template := True;
    bg.template_info.keep_dims.box_dims1.align_info.dummy_template_flag := True;
    RejectTrack('No calculated track');
    dummy_template := False;
    plain_track := True;
    aqyn[0] := True;
    xy_p[0,0] := @x;
    xy_p[0,1] := @y;
    nlmax_array[0] := 1;
    mark_index := 0;
    keeps_list.Clear;
    current := CaptureTrack;
    try
      VerifyTrack(current, control, '[]');
      Assert(keeps_list.Count = 0, 'Capturing the control stored a template');
    finally
      current.Free;
    end;
    VerifyControlCopy(bg);
    CheckSelection;
  finally
    original.Free;
    bg.Free;
    keeps_list.Free;
    pad_form.Free;
  end;
  {$IFDEF SB_LCL}
  Assert(not sbwindow.HasTrackpadArtwork, 'Destroyed owner retained artwork');
  Assert(CanCloseSketchboard);
  VerifyOverlay(clBlue);
  WriteLn('PASS  Nonmodal native window, refresh, placement, undo/redo, artwork, hide/reopen and quit guard');
  {$ENDIF}
  WriteLn('PASS  Direct callbacks, geometry, control copies, independence, visibility, redraw and invalid input rejection');
end.
