// SPDX-License-Identifier: GPL-3.0-or-later
program placement_checks;
{$mode objfpc}{$H+}{$assertions on}

uses Interfaces, Forms, Classes, Types, SysUtils, Graphics, Controls, LCLType,
  fpjson, jsonparser, sbmodel, sbassets, sbcanvas;

// SB-ASSETS-R01. Retain the off-sheet, stale hover, ignored pan and fixed-scale
// cases. A rejected gesture must leave both the document and history untouched.
type
  TPlacementCanvas = class(TSketchCanvas)
    procedure CheckCancel;
    procedure CheckGesture;
    procedure CheckSnapOutside;
    procedure CheckScale;
    procedure CheckLimits;
    procedure CheckSmallScale;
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

procedure TPlacementCanvas.CheckSnapOutside;
var Rev: QWord;
begin
  Replace(ParseDrawing('{"version":1,"page":[297,210],"placement":[0,0,1],"track":null,'+
    '"paper":{"margins":[5,5,5,5],"spacing":100,"colour":"#ffffff","guides":false,"snap":true},"items":[]}'));
  ZoomBy(2,Point(327,240));
  MouseDown(mbMiddle,[],250,200);
  MouseMove([ssMiddle],281,184);
  MouseUp(mbMiddle,[],281,184);
  Rev := Revision;
  PickScenery(scShed);
  DropScenery(Point(164,464)); // (100,165) snaps to (100,200), below the viewport.
  Assert((Revision=Rev) and not Modified and not Placing and (Items.Count=0)
    and (UndoStack.Count=0),'Offscreen snapped centre committed');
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

procedure TPlacementCanvas.CheckLimits;
const
  Line = '{"kind":"line","points":[[0,0],[1,0]]}';
  Picture = 'build/checks/large.png';
type
  TAttempt = (duplicate, group, ungroup, move, refit, pictureImport, drop,
    bringFront, sendBack, setStyle, setFont, refreshPlan);
var
  M: TSBMatrix;
  Obj,Track: TJSONObject;
  I: Integer;
  Img: TPortableNetworkGraphic;
  procedure FillSheet;
  var Item: TJSONObject;
  begin
    // Keep both history stacks populated and the padding on a surviving child.
    SelectAll;
    SetValue('opacity',TJSONFloatNumber.Create(0.5));
    Operate(opDuplicate);
    Undo;
    SelectAll;
    Item := Items.Objects[0];
    if Item.Strings['kind']='group' then Item := Item.Arrays['items'].Objects[0];
    Item.Strings['padding'] := '';
    Item.Strings['padding'] := StringOfChar('x',MaxDrawing-Length(Doc.AsJSON));
    ValidateDrawing(Doc);
    Assert((Length(Doc.AsJSON)=MaxDrawing) and (UndoStack.Count>0) and (RedoStack.Count>0));
  end;
  procedure Reject(Attempt: TAttempt);
  var
    Before,Past,Future: string;
    Pick: TJSONObject;
    Count: Integer;
    Rev: QWord;
    Rejected: Boolean;
  begin
    Before := Doc.AsJSON;
    Rev := Revision;
    Pick := Selected;
    Count := SelectionCount;
    Past := UndoStack.Text;
    Future := RedoStack.Text;
    Rejected := False;
    try
      case Attempt of
        duplicate: Operate(opDuplicate);
        group: Operate(opGroup);
        ungroup: Operate(opUngroup);
        move: Transform(M);
        refit: Reframe(120,84);
        pictureImport: PlacePicture(Picture);
        drop: DropScenery(Point(170,200));
        bringFront: Operate(opFront);
        sendBack: Operate(opBack);
        setStyle: SetValue('fill',TJSONString.Create('#336699'));
        setFont: SetFontInfo('DejaVu Sans',18,True);
        refreshPlan: UpdateTrack(Track);
      end;
    except
      on E: EConvertError do Rejected := True;
    end;
    Assert(Rejected,'Accepted invalid edit '+IntToStr(Ord(Attempt)));
    Assert((Doc.AsJSON=Before) and (Revision=Rev) and (Selected=Pick) and
      (SelectionCount=Count) and (UndoStack.Text=Past) and (RedoStack.Text=Future),
      'Rejected edit changed the drawing, selection or history');
  end;
begin
  Replace(NewDrawing);
  Obj := GetJSON(Line) as TJSONObject;
  for I:=1 to 23 do
    Obj := TJSONObject.Create(['kind','group','items',TJSONArray.Create([Obj])]);
  Items.Add(Obj);
  Items.Add(GetJSON(Line));
  SelectAll;
  ValidateDrawing(Doc);
  Reject(group);

  Replace(NewDrawing);
  Items.Add(GetJSON(Line));
  Items.Add(GetJSON(Line));
  SelectAll;
  M := IdentityMatrix;
  M.A := 0.0001;
  M.D := 0.0001;
  Transform(M);
  Operate(opGroup);
  Transform(M);
  ValidateDrawing(Doc);
  Reject(ungroup);
  Reject(move);
  Undo;
  SelectAll;
  M := IdentityMatrix;
  M.TX := 10000001;
  Reject(move);
  Undo(True);
  ValidateDrawing(Doc);

  Replace(NewDrawing);
  Items.Add(GetJSON(Line));
  Items.Add(GetJSON('{"kind":"line","points":[[0,0],[10000000,1]],"transform":[1000,0,0,1,0,0]}'));
  SelectAll;
  Reject(refit);
  M := IdentityMatrix;
  M.A := 10001;
  Reject(move);

  Replace(NewDrawing);
  for I:=1 to 10000 do Items.Add(GetJSON(Line));
  SelectAll;
  Reject(duplicate);
  Reject(group);
  PickScenery(scTree);
  Reject(drop);
  Choose(stSelect);

  Replace(NewDrawing);
  Items.Add(GetJSON('{"kind":"line","points":[[0,0],[1,0]],"transform":[1,0,0,1,9999999,0]}'));
  SelectAll;
  Reject(duplicate); // The 4 mm copy offset would exceed the translation limit.

  Replace(NewDrawing);
  Items.Add(GetJSON(Line));
  Items.Add(GetJSON(Line));
  FillSheet;
  Reject(group);
  Reject(bringFront);
  Reject(sendBack);
  M := IdentityMatrix;
  M.TX := 1;
  Reject(move);
  Reject(refit);
  Reject(setStyle);
  Track := GetJSON('{"version":1,"rails":[[[0,0],[100,0]]],"sleepers":[]}') as TJSONObject;
  try
    Reject(refreshPlan);
  finally
    Track.Free;
  end;

  Replace(NewDrawing);
  Items.Add(GetJSON('{"kind":"group","items":['+Line+','+Line+']}'));
  FillSheet;
  Reject(ungroup);

  Replace(NewDrawing);
  Items.Add(GetJSON('{"kind":"text","points":[[0,0]],"font":"Sans","size":10,"text":"Halt"}'));
  FillSheet;
  Reject(setFont);
  // An oversized drawing must still allow deletion to recover a saveable sheet.
  Items.Add(GetJSON(Line));
  Operate(opDelete);
  Assert((Items.Count=1) and (Length(Doc.AsJSON)<MaxDrawing),'Deletion failed to recover the drawing');

  // Five copies occupy 60 megapixels. A sixth must never reach Undo.
  Replace(NewDrawing);
  Img := TPortableNetworkGraphic.Create;
  try
    Img.SetSize(4000,3000);
    Img.Canvas.Brush.Color := clRed;
    Img.Canvas.FillRect(0,0,4000,3000);
    Img.SaveToFile(Picture);
  finally
    Img.Free;
  end;
  try
    PlacePicture(Picture);
    for I:=2 to 5 do Items.Add(Selected.Clone);
    Reject(pictureImport);
    Reject(duplicate);
    M := IdentityMatrix;
    M.TX := 1;
    Transform(M);
    Undo;
    Assert((Items.Count=5) and (UndoStack.Count=1),'Undo could not restore valid pictures');

    // Pad a separate item so the next picture exceeds the save format by one
    // byte, while compressed history and the pixel count still fit.
    Replace(NewDrawing);
    PlacePicture(Picture);
    Operate(opDuplicate);
    Undo;
    MouseDown(mbLeft,[],327,240);
    MouseUp(mbLeft,[],327,240);
    Assert((Selected=Items.Objects[0]) and (UndoStack.Count=1) and (RedoStack.Count=1));
    Obj := GetJSON(Line) as TJSONObject;
    Obj.Strings['padding'] := '';
    Items.Add(Obj);
    Items.Add(Selected.Clone);
    I := MaxDrawing+1-Length(Doc.AsJSON);
    Items.Delete(2);
    Obj.Strings['padding'] := StringOfChar('x',I);
    Reject(pictureImport);

    // The copy also needs space for its new 4 mm translation.
    Obj.Strings['padding'] := '';
    Items.Add(Selected.Clone);
    M := IdentityMatrix;
    M.TX := 4;
    M.TY := 4;
    TransformItem(Items.Objects[2],M);
    I := MaxDrawing+1-Length(Doc.AsJSON);
    Items.Delete(2);
    Obj.Strings['padding'] := StringOfChar('x',I);
    Reject(duplicate);
    Obj.Strings['padding'] := StringOfChar('x',I-1);
    Operate(opDuplicate);
    Assert(Length(Doc.AsJSON)=MaxDrawing,'Copy at exactly 64 MiB should fit');
  finally
    DeleteFile(Picture);
  end;
end;

procedure TPlacementCanvas.CheckSmallScale;
const
  Scales: array[0..2] of Double = (1e-8,1e-7,1e-6);
var
  S: Double;
  Combined: TSBMatrix;
  Reopened,Part: TJSONObject;
begin
  for S in Scales do begin
    Reopened := ParseDrawing('{"version":1,"page":[297,210],"placement":[20,130,1],"items":[],'+
      '"track":{"version":1,"rails":[[[0,0],[200000,0]]],"sleepers":[]}}');
    Reopened.Arrays['placement'].Floats[2] := S;
    Replace(Reopened);
    ValidateDrawing(Doc);
    PickScenery(scShed);
    DropScenery(Point(170,200));
    Reopened := ParseDrawing(Doc.AsJSON);
    try
      Part := Reopened.Arrays['items'].Objects[0];
      Combined := MatrixOf(Part);
      while Part.Strings['kind']='group' do begin
        Part := Part.Arrays['items'].Objects[0];
        Combined := Compose(Combined,MatrixOf(Part));
      end;
      Assert((Abs(Combined.A-S)<1e-15) and (Abs(Combined.D-S)<1e-15) and
        (Abs(Combined.TX-70)<0.001) and (Abs(Combined.TY-85)<0.001),'Tiny scale misplaced');
    finally
      Reopened.Free;
    end;
  end;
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
    Board.Replace(NewDrawing(297,210));
    Board.CheckCancel;
    Board.CheckGesture;
    Board.CheckSnapOutside;
    Board.CheckScale;
    Board.CheckLimits;
    Board.CheckSmallScale;
    WriteLn('PASS  scenery drag, click, cancellation, undo, zoom, pan, refit and model scale');
  finally
    Window.Free;
  end;
end.
