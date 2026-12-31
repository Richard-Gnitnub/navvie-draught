// SPDX-License-Identifier: GPL-3.0-or-later
program canvas_checks;

{$mode objfpc}{$H+}{$assertions on}{$codepage utf8}

uses Interfaces, Forms, Classes, SysUtils, Graphics, Controls, LCLType, fpjson, jsonparser,
  sbmodel, sbcanvas;

type
  TTestCanvas = class(TSketchCanvas)
    function CancelText(var Value: string): Boolean;
    procedure Tap(X,Y: Integer; Shift: TShiftState = []);
    procedure Drag(X,Y,U,V: Integer);
    procedure Press(Key: Word; Shift: TShiftState = []);
    procedure CheckBounds(L,T,R,B: Double);
    procedure CheckDrawing;
    procedure CheckTransforms;
    procedure CheckSnap;
    procedure CheckResizeSnap;
    procedure CheckPageEdgeSnap;
    procedure CheckGuideView;
    procedure CheckHits;
    procedure CheckLayers;
    procedure CheckTrack;
    procedure CheckPictures;
    procedure CheckExample;
  end;

function TTestCanvas.CancelText(var Value: string): Boolean;
begin
  Result := False;
end;

procedure TTestCanvas.Tap(X,Y: Integer; Shift: TShiftState);
begin
  MouseDown(mbLeft,Shift,X,Y);
  MouseUp(mbLeft,Shift,X,Y);
end;

procedure TTestCanvas.Drag(X,Y,U,V: Integer);
begin
  MouseDown(mbLeft,[],X,Y);
  MouseMove([ssLeft],U,V);
  Paint;
  MouseUp(mbLeft,[],U,V);
end;

procedure TTestCanvas.Press(Key: Word; Shift: TShiftState);
begin
  KeyDown(Key,Shift);
end;

procedure Near(Actual,Expected: Double);
begin
  Assert(Abs(Actual-Expected)<0.001,Format('Expected %g, got %g',[Expected,Actual]));
end;

procedure TTestCanvas.CheckBounds(L,T,R,B: Double);
begin
  Assert(SelectionCount>0);
  with SelectionBounds do begin
    Near(Left,L); Near(Top,T); Near(Right,R); Near(Bottom,B);
  end;
end;

procedure TTestCanvas.CheckDrawing;
begin
  // A4 landscape at 2 pixels/mm with a 30 pixel surround.
  Assert((Width=654) and (Height=480));
  Assert(not Modified);
  Choose(stLine);
  Drag(70,90,150,130);
  Assert((Items.Count=1) and (Selected.Strings['kind']='line') and Modified);
  CheckBounds(20,30,60,50);
  Choose(stCurve);
  Tap(190,110); Tap(230,30); Tap(270,110);
  Assert(Selected.Strings['kind']='curve');
  CheckBounds(80,20,120,40);
  Tap(40,40); Tap(230,70);
  Assert(Selected=Items.Objects[1]);
  Choose(stPolygon);
  Tap(310,50); Tap(390,110);
  Press(VK_ESCAPE);
  Assert((Tool=stSelect) and (Items.Count=2));
  Choose(stPolygon);
  Tap(310,50); Tap(390,110); Tap(310,110);
  Press(VK_RETURN);
  Assert(Selected.Strings['kind']='polygon');
  CheckBounds(140,10,180,40);
  Choose(stText);
  OnEditLabel := @CancelText;
  Tap(100,240);
  Assert((Items.Count=3) and (Tool=stText),'Cancelled label was inserted');
  OnEditLabel := nil;
  Tap(100,240);
  SetValue('text',TJSONString.Create('Signal box'));
  SetFontInfo('DejaVu Sans',18,True);
  Paint;
  Assert((Selected.Strings['text']='Signal box') and Selected.Booleans['bold']);
  Assert((Selected.Integers['size']=18) and (Selected.Strings['font']='DejaVu Sans'));
  ValidateDrawing(Doc);
  MarkSaved;
  Press(VK_DELETE);
  Assert(Modified and (Items.Count=3));
  Undo;
  Assert((not Modified) and (Items.Count=4));
  Undo(True);
  Assert(Modified and (Items.Count=3));
  Undo;
  SelectAll;
  Press(VK_RIGHT);
  Assert((SelectionCount=4) and (RedoStack.Count=0));
  Near(SelectionBounds.Left,20.1);
  Press(VK_DOWN,[ssShift]);
  Near(SelectionBounds.Top,11);
end;

procedure TTestCanvas.CheckGuideView;
var Paper: TJSONObject; X,Y: Integer; Seen: Boolean;
begin
  Replace(NewDrawing(10000,5000));
  Paper := PaperSettings(Doc);
  Paper.Floats['spacing'] := 5;
  Paper.Booleans['guides'] := True;
  Doc.Objects['paper'] := Paper;
  Paint;
  Seen := False;
  // A single scan line can fall between the dots of every vertical guide.
  for Y:=200 to 211 do
    for X:=100 to 140 do
      if Canvas.Pixels[X,Y]<>clWhite then Seen := True;
  Assert(Seen,'No guides on large sheet');
  Preview := True;
  Paint;
  for Y:=200 to 211 do
    for X:=100 to 140 do Assert(Canvas.Pixels[X,Y]=clWhite,'Guides in preview');
  Preview := False;
end;

procedure TTestCanvas.CheckSnap;
var VisibleGrid: Boolean; Paper: TJSONObject; Rev: QWord;
begin
  for VisibleGrid:=False to True do begin
    Replace(NewDrawing(297,210));
    Paper := PaperSettings(Doc);
    Paper.Booleans['snap'] := True;
    Paper.Booleans['guides'] := VisibleGrid;
    Doc.Objects['paper'] := Paper;
    Choose(stRect);
    Drag(74,116,187,150);
    CheckBounds(20,40,80,60);
    // Grab four pixels inside the corner and move 20 mm on both axes.
    Drag(186,146,226,186);
    CheckBounds(20,40,100,80);
    Undo;
    SelectAll;
    MarkSaved;
    Rev := Revision;
    Drag(120,130,124,130);
    Assert((Revision=Rev) and not Modified and (RedoStack.Count=1),'Stationary snap changed history');
  end;
end;

procedure TTestCanvas.CheckResizeSnap;
var VisibleGrid: Boolean; Paper: TJSONObject;
begin
  for VisibleGrid:=False to True do begin
    Replace(NewDrawing(297,210));
    Choose(stRect);
    Drag(74,134,86,150);
    CheckBounds(22,52,28,60);
    Paper := PaperSettings(Doc);
    Paper.Floats['spacing'] := 20;
    Paper.Booleans['snap'] := True;
    Paper.Booleans['guides'] := VisibleGrid;
    Doc.Objects['paper'] := Paper;
    // Snapping 29 to 20 would move the right edge past the fixed left edge.
    Drag(86,150,88,150);
    CheckBounds(22,52,29,60);
    Undo;
    SelectAll;
    CheckBounds(22,52,28,60);
    // The top would snap onto the bottom. The left can still snap to 0.
    Drag(74,134,38,132);
    CheckBounds(0,51,28,60);
  end;
end;

procedure TTestCanvas.CheckPageEdgeSnap;
var VisibleGrid: Boolean;
  procedure DrawToEdge(W,H,X,Y: Integer; Right,Bottom: Double);
  var Paper: TJSONObject; I: Integer; Seen: Boolean;
  begin
    Replace(NewDrawing(W,H));
    Paper := PaperSettings(Doc);
    Paper.Floats['spacing'] := 5.4;
    Paper.Booleans['snap'] := True;
    Paper.Booleans['guides'] := VisibleGrid;
    Doc.Objects['paper'] := Paper;
    Paint;
    // Sample the dotted edge against the surround, 30 pixels from the canvas boundary.
    Seen := False;
    // An extra guide at 210.6 mm would paint row 451 or column 476.
    for I:=200 to 211 do
      if W>H then begin
        Seen := Seen or (Canvas.Pixels[Width-30,I]<>Canvas.Pixels[Width-29,I]);
        Assert(Canvas.Pixels[I,451]=Canvas.Pixels[I,452],'Guide below page');
      end else begin
        Seen := Seen or (Canvas.Pixels[I,Height-30]<>Canvas.Pixels[I,Height-29]);
        Assert(Canvas.Pixels[476,I]=Canvas.Pixels[477,I],'Guide beyond right edge');
      end;
    Assert(Seen=VisibleGrid,'Edge guide visibility');
    Choose(stLine);
    Drag(220,90,X,Y);
    Near(SelectionBounds.Right,Right);
    Near(SelectionBounds.Bottom,Bottom);
  end;
begin
  // A4 fits exactly 55 intervals along its long side. The 39th short-side guide lies off paper.
  for VisibleGrid:=False to True do begin
    DrawToEdge(297,210,622,448,297,205.2);
    DrawToEdge(210,297,474,449,205.2,297);
  end;
end;

procedure TTestCanvas.CheckTransforms;
begin
  Replace(NewDrawing(297,210));
  Choose(stRect);
  Drag(70,90,150,130);
  Drag(150,130,190,150);
  CheckBounds(20,30,80,60);
  // Drag the rotation handle a quarter-turn around (130,120).
  Drag(130,68,182,120);
  CheckBounds(35,15,65,75);
  Near(Selected.Arrays['transform'].Floats[1],1.5);
  Rotate(-90);
  CheckBounds(20,30,80,60);
  SetValue('fill',TJSONString.Create('#336699'));
  SetValue('opacity',TJSONFloatNumber.Create(0.5));
  Choose(stEllipse);
  Drag(230,90,310,150);
  Tap(110,120,[ssShift]);
  Assert(CanGroup);
  Operate(opGroup);
  Assert((Items.Count=1) and (Selected.Strings['kind']='group'));
  Drag(270,120,290,160);
  CheckBounds(30,50,150,80);
  SetValue('opacity',TJSONFloatNumber.Create(0.4));
  Operate(opUngroup);
  Assert((SelectionCount=2) and (Items.Count=2));
  CheckBounds(30,50,150,80);
  Assert(Items.Objects[0].Strings['fill']='#336699');
  Near(Items.Objects[0].Floats['opacity'],0.2);
  Near(Items.Objects[1].Floats['opacity'],0.4);
  Operate(opDuplicate);
  Assert((SelectionCount=2) and (Items.Count=4));
  Press(VK_BACK);
  Assert((SelectionCount=0) and (Items.Count=2));
  ValidateDrawing(Doc);
end;

procedure TTestCanvas.CheckHits;
const
  Prefix = '{"version":1,"page":[297,210],"placement":[0,0,1],"track":null,"items":[';
begin
  // At two pixels/mm the selection margin must stay four pixels in every direction.
  Replace(ParseDrawing(Prefix +
    '{"kind":"line","points":[[0,0],[2,0]],"transform":[100,0,0,1,0,100]},' +
    '{"kind":"group","transform":[1,0,5,1,50,20],"items":[' +
      '{"kind":"line","points":[[0,0],[0,10]],"transform":[1,0,0,2,0,0]}]},' +
    '{"kind":"ellipse","points":[[0,0],[10,20]],"transform":[10,0,0,1,50,50]}]}'));
  Tap(130,232);
  Assert(Selected=Items.Objects[0],'Stretched line missed at two pixels');
  Tap(130,235);
  Assert(Selected=nil,'Stretched line caught a click beyond four pixels');
  Tap(230,92);
  Assert(Selected=Items.Objects[1],'Sheared group missed its line');
  Tap(230,96);
  Assert(Selected=nil,'Sheared group caught a distant click');
  Tap(230,134);
  Assert(Selected=Items.Objects[2],'Stretched ellipse missed at four pixels');
  Tap(338,150);
  Assert(Selected=nil,'Stretched ellipse caught a distant click');

  // Each determinant is one, but their product matrix loses that precision.
  Replace(ParseDrawing(Prefix +
    '{"kind":"group","transform":[10000000,1,9999999,1,100,100],"items":[' +
      '{"kind":"line","points":[[0,0],[1,0]],"transform":[10000000,1,9999999,1,0,0]}]}]}'));
  Tap(230,230);
  Assert(Selected=Items.Objects[0],'Nested transforms hid the line origin');
  ClearSelection;
  Tap(230,250);
  Assert(Selected=nil,'Nested transforms caught a distant click');

  Replace(NewDrawing(297,210));
  Choose(stRect);
  Drag(70,90,150,130);
  Choose(stEllipse);
  Drag(200,90,300,90);
  Choose(stEllipse);
  Drag(400,90,400,190);
  ClearSelection;
  Tap(110,110);
  Assert(Selected=Items.Objects[0],'Flat ellipses obscured an unrelated object');
  Tap(250,94);
  Assert(Selected=Items.Objects[1],'Horizontal ellipse missed its segment');
  Tap(404,140);
  Assert(Selected=Items.Objects[2],'Vertical ellipse missed its segment');
  Tap(400,210);
  Assert(Selected=nil,'Flat ellipse extended past its endpoint');
end;

procedure TTestCanvas.CheckLayers;
var Before: string;
begin
  Replace(NewDrawing(297,210));
  Choose(stRect);
  Drag(70,90,150,130);
  Choose(stEllipse);
  Drag(90,90,170,130);
  Operate(opBack);
  Assert((Selected=Items.Objects[0]) and Selected.Booleans['behind']);
  Tap(110,110);
  Assert(Selected.Strings['kind']='rect');
  SelectAll;
  Assert(not CanGroup);
  Operate(opGroup);
  Assert(Items.Count=2);
  Operate(opFront);
  Assert(CanGroup);
  Before := Doc.AsJSON;
  Preview := True;
  Assert((SelectionCount=0) and (Tool=stPan));
  Choose(stLine);
  Drag(100,100,140,120);
  SelectAll;
  Press(VK_DELETE);
  Undo;
  Reframe(210,297);
  Paint;
  Assert((Before=Doc.AsJSON) and (SelectionCount=0));
  Preview := False;
  Tap(110,110);
  Assert(Selected.Strings['kind']='rect');
  DoMouseWheel([],120,ClientToScreen(Point(110,110)));
  Assert(Zoom>1);
  Tap(110,110);
  Assert((Selected.Strings['kind']='rect') and (Before=Doc.AsJSON));
end;

procedure TTestCanvas.CheckTrack;
const
  Initial = '{"version":1,"rails":[[[0,0],[26700,0]]],"sleepers":[]}';
var
  Track: TJSONObject;
  Before: string;
  Rejected: Boolean;
begin
  Replace(NewDrawing(297,210));
  Track := GetJSON(Initial) as TJSONObject;
  try
    UpdateTrack(Track);
    // Mark the original start and end at the A4 centre line.
    Choose(stLine);
    Drag(60,240,594,240);
    MarkSaved;
    Track.Arrays['rails'].Arrays[0].Arrays[1].Integers[0] := 53400;
    UpdateTrack(Track);
    Assert(Modified);
    SelectAll;
    CheckBounds(15,105,282,105);
    Near(Doc.Arrays['placement'].Floats[0],15);
    Near(Doc.Arrays['placement'].Floats[2],1);
    Undo;
    Assert(not Modified);
    Undo(True);
    Reframe(210,297);
    SelectAll;
    CheckBounds(10,148.5,105,148.5);
    with Doc.Arrays['placement'] do begin
      Near(Floats[0],10);
      Near(Floats[1],148.5);
      Near(Floats[2]*534,190);
    end;
    Before := Doc.AsJSON;
    Track.Arrays['rails'].Clear;
    Rejected := False;
    try
      UpdateTrack(Track);
    except
      on E: EConvertError do Rejected := True;
    end;
    Assert(Rejected and (Doc.AsJSON=Before));
    Undo;
    Near(Doc.Arrays['page'].Floats[0],297);
  finally
    Track.Free;
  end;
end;

procedure TTestCanvas.CheckPictures;
const
  Stem = 'build/canvas-tests/picture.';
var
  B: TBitmap;
  J: TJPEGImage;
  I: Integer;
begin
  Replace(NewDrawing(297,210));
  B := TBitmap.Create;
  J := TJPEGImage.Create;
  try
    B.SetSize(32,16);
    B.Canvas.Brush.Color := clRed;
    B.Canvas.FillRect(0,0,32,16);
    B.SaveToFile(Stem+'bmp');
    J.Assign(B);
    J.SaveToFile(Stem+'jpg');
    PlacePicture(Stem+'bmp');
    PlacePicture(Stem+'jpg');
  finally
    B.Free;
    J.Free;
    DeleteFile(Stem+'bmp');
    DeleteFile(Stem+'jpg');
  end;
  Assert((Items.Count=2) and (Selected.Strings['kind']='image'));
  ValidateDrawing(Doc);
  Paint;
  with SelectionBounds do begin
    Near(Width/Height,2);
    Near((Left+Right)/2,148.5);
    Near((Top+Bottom)/2,105);
  end;
  for I:=1 to 81 do Press(VK_LEFT,[ssShift]);
  Assert(UndoStack.Count=80);
  Undo;
  SelectAll;
  Assert((SelectionCount=2) and (RedoStack.Count=1));
  ValidateDrawing(Doc);
end;

procedure TTestCanvas.CheckExample;
const
  FileName = 'build/canvas-tests/broken.sketchboard';
  Saved = 'build/canvas-tests/moved.sketchboard';
var
  Rejected: Boolean;
  Before: string;
begin
  Replace(LoadDrawing('examples/willowbrook.sketchboard'));
  Assert((Items.Count=36) and (UndoStack.Count=0) and (RedoStack.Count=0));
  Paint;
  Drag(186,393,206,403);
  Assert(Selected.Arrays['items'].Objects[2].Strings['text']='Goods shed');
  Near(Selected.Arrays['transform'].Floats[4],10);
  Near(Selected.Arrays['transform'].Floats[5],5);
  with TStringStream.Create('{"version":1}') do
  try
    SaveToFile(FileName);
  finally
    Free;
  end;
  try
    Rejected := False;
    try
      Replace(LoadDrawing(FileName));
    except
      on E: EConvertError do Rejected := True;
    end;
    Assert(Rejected and Modified and (Items.Count=36));
    Undo;
    Assert(not Modified);
    Undo(True);
    Before := Doc.FormatJSON(AsCompressedJSON);
    SaveDrawing(Doc,Saved);
    Replace(LoadDrawing(Saved));
    Assert((Doc.FormatJSON(AsCompressedJSON)=Before) and not Modified);
    Paint;
    Tap(206,403);
    Assert((Selected<>nil) and (Selected.Arrays['items'].Objects[2].Strings['text']='Goods shed'));
    Near(Selected.Arrays['transform'].Floats[4],10);
    Near(Selected.Arrays['transform'].Floats[5],5);
  finally
    DeleteFile(FileName);
    DeleteFile(Saved);
  end;
end;

procedure Run;
var
  Window: TForm;
  Board: TTestCanvas;
begin
  Application.Initialize;
  ForceDirectories('build/canvas-tests');
  Window := TForm.CreateNew(nil);
  try
    Window.ClientWidth := 670;
    Window.ClientHeight := 500;
    Board := TTestCanvas.Create(Window);
    Board.Parent := Window;
    Board.SetBounds(0,0,654,480);
    Window.Show;
    Application.ProcessMessages;
    Board.Replace(NewDrawing(297,210));
    Board.CheckDrawing;
    Board.CheckTransforms;
    Board.CheckSnap;
    Board.CheckResizeSnap;
    Board.CheckPageEdgeSnap;
    Board.CheckGuideView;
    Board.CheckHits;
    Board.CheckLayers;
    Board.CheckTrack;
    Board.CheckPictures;
    Board.CheckExample;
    Writeln('PASS  drawing, transforms, grouping, layers, pictures, undo, preview, track refresh, refit, Willowbrook');
  finally
    Window.Free;
  end;
end;

begin
  try
    Run;
  except
    // Report failed checks to the test runner instead of opening a modal dialog.
    on E: Exception do begin
      Writeln(StdErr,E.ClassName,' ',E.Message);
      ExitCode := 1;
    end;
  end;
end.
