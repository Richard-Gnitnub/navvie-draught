// SPDX-License-Identifier: GPL-3.0-or-later
program placement_checks;
{$mode objfpc}{$H+}{$assertions on}

uses Interfaces, Forms, Classes, Types, SysUtils, Graphics, Controls, LCLType,
  sbmodel, sbassets, sbcanvas;

// SB-ASSETS-R01. Retain the off-sheet, stale hover, ignored pan and fixed-scale
// cases. A rejected gesture must leave both the document and history untouched.
type
  TPlacementCanvas = class(TSketchCanvas)
    procedure CheckCancel;
    procedure CheckGesture;
    procedure CheckScale;
    procedure CheckShed(X,Y,W: Double);
  end;

procedure TPlacementCanvas.CheckCancel;
var
  Key: Word;
  StartRevision: QWord;
  Paper: TColor;
  procedure Unchanged;
  begin
    Assert(not Placing,'Placement still armed');
    DropScenery(Point(130,170));
    Assert(not Modified and (Revision=StartRevision) and (UndoStack.Count=0)
      and (Items.Count=0),'Cancelled drop changed drawing or history');
  end;
begin
  StartRevision := Revision;
  Paint;
  Paper := Canvas.Pixels[230,180];
  PickScenery(scTree);
  HoverScenery(Point(230,180));
  Paint;
  Assert(Placing and not Modified and (Revision=StartRevision),'Hover committed early');
  Assert(Canvas.Pixels[230,180]<>Paper,'Missing placement preview');
  Key := VK_ESCAPE;
  KeyDown(Key,[]);
  Unchanged;
  Paint;
  Assert(Canvas.Pixels[230,180]=Paper,'Stale preview after Escape');
  PickScenery(scGrove);
  MouseDown(mbRight,[],140,150);
  MouseUp(mbRight,[],140,150);
  Unchanged;
  PickScenery(scBox);
  HoverScenery(Point(300,200));
  DropScenery(Point(15,190)); // Inside the canvas but left of the sheet.
  Unchanged;
  PickScenery(scHalt);
  Choose(stLine);
  Unchanged;
  PickScenery(scShed);
  Preview := True;
  PickScenery(scCottage);
  Unchanged;
  Preview := False;
end;

procedure TPlacementCanvas.CheckShed(X,Y,W: Double);
begin
  Assert(not Placing and (SelectionCount=1) and (Selected.Strings['kind']='group'),
    'Expected one selected, editable group');
  with SelectionBounds do begin
    Assert((Abs(Left-X+W/2)<0.001) and (Abs(Top-Y+W/4)<0.001),'Incorrect placement origin');
    Assert((Abs(Width-W)<0.001) and (Abs(Height-W/2)<0.001),'Incorrect footprint');
  end;
end;

procedure TPlacementCanvas.CheckGesture;
var First, Both: string;
begin
  // A4 at 2 px/mm. Zoom about the centre and pan (+31,-16).
  // Paper origin is now (-236,-196) at 4 px/mm.
  ZoomBy(2,Point(327,240));
  MouseDown(mbMiddle,[],250,200);
  MouseMove([ssMiddle],281,184);
  MouseUp(mbMiddle,[],281,184);
  PickScenery(scTree);
  DropScenery(Point(-10,124)); // Over paper at this zoom, outside the window.
  Assert(not Placing and (Items.Count=0),'Drop outside zoomed canvas');
  PickScenery(scShed);
  HoverScenery(Point(256,300));
  Paint;
  DropScenery(Point(164,124));
  CheckShed(100,80,24);
  Assert((Items.Count=1) and (UndoStack.Count=1),'Drag must be one edit');
  First := Items.Objects[0].AsJSON;

  Fit;
  PickScenery(scShed);
  MouseDown(mbLeft,[],330,250);
  MouseUp(mbLeft,[],330,250);
  CheckShed(150,110,24);
  Assert((Items.Count=2) and (UndoStack.Count=2),'Click must be one edit');
  Assert((Items.Objects[0].AsJSON=First) and
    (Items.Objects[0].Arrays['items']<>Selected.Arrays['items']),'Shared scenery instances');
  Both := Doc.AsJSON;
  Undo;
  Assert((Items.Count=1) and (Items.Objects[0].AsJSON=First),'Undo lost first copy');
  Undo(True);
  Assert(Doc.AsJSON=Both,'Redo changed artwork');
end;

procedure TPlacementCanvas.CheckScale;
const
  Plan = '{"version":1,"page":[297,210],"placement":[20,130,0.1],"items":[],'+
    '"track":{"version":1,"rails":[[[0,0],[200000,0]]],"sleepers":[]}}';
var Track: string;
begin
  PickScenery(scTree);
  Replace(ParseDrawing(Plan));
  Assert(not Placing,'Replaced document inherited placement');
  Track := Doc.Objects['track'].AsJSON;
  PickScenery(scShed);
  DropScenery(Point(170,200));
  CheckShed(70,85,12); // 120 model mm at 1:10.
  // A 100 mm drawing area fits the 2,000 mm rail at 1:20.
  Reframe(120,84);
  SelectAll;
  CheckShed(35,31.5,6); // Centred on the original combined bounds, y=82..130.
  PickScenery(scShed);
  DropScenery(Point(426,240)); // Centred sheet at 4.95 px/mm.
  CheckShed(80,42,6);
  Assert(Doc.Objects['track'].AsJSON=Track,'Placement changed captured track');
  ValidateDrawing(Doc);
end;

var Window: TForm; Board: TPlacementCanvas;
begin
  Application.Initialize;
  Application.CaptureExceptions := False;
  Window := TForm.CreateNew(nil);
  try
    Window.SetBounds(0,0,700,520);
    Board := TPlacementCanvas.Create(Window);
    Board.Parent := Window;
    Board.SetBounds(0,0,654,480);
    Window.Show;
    Application.ProcessMessages;
    Board.CheckCancel;
    Board.CheckGesture;
    Board.CheckScale;
    WriteLn('PASS  scenery drag, click, cancellation, undo, zoom, pan, refit and model scale');
  finally
    Window.Free;
  end;
end.
