// SPDX-License-Identifier: GPL-3.0-or-later
program model_checks;

{$mode objfpc}{$H+}{$assertions on}{$codepage utf8}

uses Interfaces, Classes, SysUtils, Graphics, fpjson, jsonparser, base64, sbmodel;

const
  DrawingPath = 'build/model/test.sketchboard';
  PicturePath = 'build/model/red.png';
  Red = 'iVBORw0KGgoAAAANSUhEUgAAAAIAAAABCAIAAAB7QOjdAAAADUlEQVR4nGP4z8AARAAI/gH/xp559wAAAABJRU5ErkJggg==';
  TrackJSON = '{"version":1,"rails":[[[-10000,4000],[20000,4000]],[[30000,4000],[53000,4000]]],' +
    '"sleepers":[[[8000,6000],[10000,6000],[10000,1000],[8000,1000]]]}';
  Title = '{"kind":"text","points":[[50,75]],"size":12,"text":"Caf\u00e9","font":"DejaVu Sans"}';
  Prefix = '{"version":1,"page":[297,210],"placement":[1,2,0.1],"track":null,"items":[';

type
  TShortSource = class(TMemoryStream)
    function Read(var Buffer; Count: LongInt): LongInt; override;
  end;

function TShortSource.Read(var Buffer; Count: LongInt): LongInt;
begin
  Result := inherited Read(Buffer, Count-1);
end;

procedure RejectDrawing(const Data: string);
var
  Rejected: Boolean;
begin
  Rejected := False;
  try
    ParseDrawing(Data).Free;
  except
    on E: EAccessViolation do raise;
    on E: Exception do Rejected := True;
  end;
  Assert(Rejected, 'Unexpected acceptance: ' + Copy(Data, 1, 140));
end;

procedure CheckBadInput;
begin
  RejectDrawing('');
  RejectDrawing('[]');
  RejectDrawing(Prefix);
  RejectDrawing(Prefix + ']}{}');
  RejectDrawing(Prefix + ']}' + #0 + '{}');
  RejectDrawing(Prefix + #255 + ']}');
  RejectDrawing(StringReplace(Prefix, '"version":1', '"version":2', []) + ']}');
  RejectDrawing(StringReplace(Prefix, '"version":1', '"version":true', []) + ']}');
  RejectDrawing(StringReplace(Prefix, '0.1', '0', []) + ']}');
  RejectDrawing(StringReplace(Prefix, '"track":null', '"other":null', []) + ']}');
  RejectDrawing(Prefix + '{"kind":"bogus","points":[]}' + ']}');
  RejectDrawing(Prefix + '{"kind":"line","points":[[4,5]]}]}');
  RejectDrawing(Prefix + '{"kind":"line","points":[[4,5],[0,1]],"stroke":"no"}]}');
  RejectDrawing(Prefix + '{"kind":"group","items":[]}]}');
  RejectDrawing(Prefix + '{"kind":"image","points":[[0,0],[1,2]],"data":"!!!!"}]}');
  RejectDrawing(Prefix + '{"kind":"image","points":[[0,0],[1,2]],"data":"YWJj"}]}');
  RejectDrawing(Prefix + '{"kind":"ellipse","points":[[0,0],[1,2]],"transform":[1,2,2,4,1,1]}]}');
  RejectDrawing(StringOfChar('[', 1024) + StringOfChar(']', 1024));
end;

procedure CheckRefresh;
var
  Doc, Track: TJSONObject;
  Place: TJSONArray;
  Before: string;
  Rejected: Boolean;
begin
  Doc := NewDrawing(297,210);
  Track := GetJSON(TrackJSON) as TJSONObject;
  try
    RefreshTrack(Doc, Track);
    Place := Doc.Arrays['placement'];
    // The 630 mm model spans 267 mm of A4, with 15 mm margins.
    Assert(Abs(Place.Floats[2] - 267/630) < 1e-10);
    Assert(Abs(Place.Floats[0] - 100*Place.Floats[2] - 15) < 1e-8);
    Assert(Abs(Place.Floats[1] - 35*Place.Floats[2] - 105) < 1e-8);
    Track.Arrays['rails'].Arrays[0].Arrays[0].Integers[0] := -20000;
    Assert(Doc.Objects['track'].Arrays['rails'].Arrays[0].Arrays[0].Integers[0] = -10000);
    Doc.Arrays['items'].Add(GetJSON(Title));
    RefreshTrack(Doc, Track);
    Assert(Doc.Objects['track'].Arrays['rails'].Arrays[0].Arrays[0].Integers[0] = -20000);
    Assert(Doc.Arrays['placement'] = Place);
    Assert(Doc.Arrays['items'].Objects[0].Arrays['points'].Arrays[0].Integers[0] = 50);
    Before := Doc.AsJSON;
    Track.Arrays['rails'].Arrays[0].Arrays[0].Floats[0] := 0.5;
    Rejected := False;
    try
      RefreshTrack(Doc, Track);
    except
      on E: EConvertError do Rejected := True;
    end;
    Assert(Rejected and (Before = Doc.AsJSON));
    Track.Arrays['rails'].Clear;
    Rejected := False;
    try
      RefreshTrack(Doc, Track);
    except
      on E: EConvertError do Rejected := True;
    end;
    Assert(Rejected and (Before = Doc.AsJSON));
  finally
    Track.Free;
    Doc.Free;
  end;
end;

function DrawingWithTrack(const Track: string): string;
begin
  Result := StringReplace(Prefix, '"track":null', '"track":' + Track, []) + ']}';
end;

procedure CheckCombinedFrame;
const
  Lone = '{"version":2,"content":"combined","extent":"control","diagram":false,' +
    '"members":["Control"],"bounds":[0,0,1000,0],"sleepers":[],"rails":[[[0,0],[1000,0]]]}';
var
  Drawing: string;
begin
  // Only the control remains after withdrawing the last stored template.
  Drawing := DrawingWithTrack(Lone);
  ParseDrawing(Drawing).Free;
  RejectDrawing(StringReplace(Drawing,'"control"','"background"',[]));
  RejectDrawing(StringReplace(Drawing,'"control"','"group"',[]));
  RejectDrawing(StringReplace(Drawing,'[0,0,1000,0]','[0,0,1,0]',[]));
  // After suppressing an exact copy, every drawn path is a background path.
  Drawing := StringReplace(Drawing,'"control"','"background"',[]);
  Drawing := StringReplace(Drawing,'"Control"','"1 (ID 41)"',[]);
  ParseDrawing(Drawing).Free;
  RejectDrawing(StringReplace(Drawing,'[0,0,1000,0]','[0,0,1001,0]',[]));
  // The suppressed control exactly matches the only stored template.
  Drawing := StringReplace(Drawing,'"background"','"control"',[]);
  ParseDrawing(Drawing).Free;
  RejectDrawing(StringReplace(Drawing,'[0,0,1000,0]','[0,0,1,0]',[]));
  // A timber-only background cannot use the control rail to qualify for a fit.
  Drawing := StringReplace(DrawingWithTrack(Lone),'["Control"]','["1 (ID 41)","Control"]',[]);
  Drawing := StringReplace(Drawing,'"sleepers":[]','"sleepers":[[[0,0],[0,100],[50,100],[50,0]]]',[]);
  ParseDrawing(Drawing).Free;
  RejectDrawing(StringReplace(Drawing,'"control"','"background"',[]));
end;

procedure CheckDiagramFrame;
const
  Diagram = '{"version":2,"content":"group","extent":"selected","diagram":true,' +
    '"members":["1 (ID 41)"],"bounds":[0,0,1000,300],"sleepers":[],' +
    '"rails":[[[0,0],[1000,0]],[[0,200],[1000,200]]]}';
var
  Drawing: string;
begin
  // Hidden timbers can enlarge the fit. Both visible faces must fit inside it.
  Drawing := DrawingWithTrack(Diagram);
  ParseDrawing(Drawing).Free;
  RejectDrawing(StringReplace(Drawing,'[0,0,1000,300]','[0,0,999,300]',[]));
  RejectDrawing(StringReplace(Drawing,'[1000,200]','[0,200]',[]));
  // A group fitted inside all backgrounds must cover a whole stock-rail pair.
  Drawing := StringReplace(Drawing,'"group","extent":"selected"','"background","extent":"group"',[]);
  Drawing := StringReplace(Drawing,'"1 (ID 41)"','"1 (ID 41)","2 (ID 42)"',[]);
  Drawing := StringReplace(Drawing,'"rails":[','"rails":[[[0,-400],[1000,-400]],[[0,-200],[1000,-200]],',[]);
  ParseDrawing(Drawing).Free;
  RejectDrawing(StringReplace(Drawing,'[0,0,1000,300]','[0,-200,1000,0]',[]));
end;

procedure CheckGroupFrame;
const
  Group = '{"version":2,"content":"group","extent":"group","diagram":false,' +
    '"members":["1 (ID 41)"],"bounds":[0,0,1000,200],"sleepers":[[[0,0],[0,300],[50,300],[50,0]]],' +
    '"rails":[[[0,0],[1000,0]],[[0,200],[1000,200]]]}';
var
  Drawing: string;
begin
  // Fitting the same group in detail must include the projecting timber.
  Drawing := DrawingWithTrack(Group);
  RejectDrawing(Drawing);
  ParseDrawing(StringReplace(Drawing,'[0,0,1000,200]','[0,0,1000,300]',[])).Free;
  // All backgrounds can extend past the group, never exclude its timber.
  Drawing := StringReplace(Drawing,'"extent":"group"','"extent":"background"',[]);
  RejectDrawing(Drawing);
  ParseDrawing(StringReplace(Drawing,'[0,0,1000,200]','[-50,0,1000,400]',[])).Free;
  // Independent rectangles may crop the drawing, but need area.
  Drawing := StringReplace(Drawing,'"background"','"boundary"',[]);
  ParseDrawing(StringReplace(Drawing,'[0,0,1000,200]','[10,20,30,40]',[])).Free;
  RejectDrawing(StringReplace(Drawing,'[0,0,1000,200]','[0,0,0,200]',[]));
  Drawing := StringReplace(Drawing,'"boundary"','"shapes"',[]);
  RejectDrawing(StringReplace(Drawing,'[0,0,1000,200]','[0,0,1000,0]',[]));
end;

procedure CheckPlanFrame;
const
  Curves = '{"version":2,"content":"combined","extent":"control","diagram":false,' +
    '"members":["1 (ID 41)","Control"],"bounds":[0,0,240000,40000],"sleepers":[],' +
    '"rails":[[[0,0],[217800,72600],[435600,0]],[[0,0],[120000,40000],[240000,0]]]}';
var
  Doc, Plan, Reopened: TJSONObject;
  P: TJSONArray;
  Drawing, Selected: string;
begin
  Drawing := DrawingWithTrack(Curves);
  // A control fit can crop the background but cannot exceed both drawn curves.
  RejectDrawing(StringReplace(Drawing,'[0,0,240000,40000]','[-1,0,240000,40000]',[]));
  RejectDrawing(StringReplace(Drawing,'[0,0,240000,40000]','[0,0,1,40000]',[]));
  // A frame that contains only the control cannot serve as the background fit.
  RejectDrawing(StringReplace(Drawing,'"control"','"background"',[]));
  Selected := StringReplace(Drawing,'"control"','"group"',[]);
  RejectDrawing(Selected);
  // The second curve fits this group frame only when it is stored.
  Selected := StringReplace(Selected,'"Control"','"2 (ID 42)"',[]);
  Selected := StringReplace(Selected,'"combined"','"background"',[]);
  ParseDrawing(Selected).Free;
  RejectDrawing(StringReplace(Selected,'[0,0,240000,40000]','[0,0,1,40000]',[]));
  // Fitting both drawn curves cannot keep the smaller control frame.
  Selected := StringReplace(Drawing,'"control"','"selected"',[]);
  RejectDrawing(Selected);
  Selected := StringReplace(Selected,'[0,0,240000,40000]','[0,0,435600,72600]',[]);
  ParseDrawing(Selected).Free;
  RejectDrawing(StringReplace(Selected,'"1 (ID 41)"','"Control"',[]));
  // A control-only snapshot cannot include a stored template.
  RejectDrawing(StringReplace(Selected,'"combined"','"control"',[]));
  RejectDrawing(StringReplace(Drawing,'"combined"','"control"',[]));
  // A stored-only selection may fit to the control but cannot list it.
  RejectDrawing(StringReplace(Drawing,'"combined"','"group"',[]));
  RejectDrawing(StringReplace(Drawing,'"combined"','"background"',[]));
  Doc := NewDrawing(270,180);
  Plan := GetJSON(Curves) as TJSONObject;
  try
    // Explicitly applying a different frame must refit an already linked plan.
    Doc.Arrays['items'].Add(GetJSON(Title));
    Reopened := GetJSON(TrackJSON) as TJSONObject;
    try
      RefreshTrack(Doc,Reopened);
    finally
      Reopened.Free;
    end;
    RefreshTrack(Doc,Plan,True);
    Assert(Doc.Arrays['items'].Objects[0].Arrays['points'].Arrays[0].Integers[0] = 50);
    P := Doc.Arrays['placement'];
    // The 2400 mm control spans 240 mm. The 4356 mm background must not set the scale.
    Assert((Abs(P.Floats[0]-15)<1e-8) and (Abs(P.Floats[1]-110)<1e-8) and
      (Abs(P.Floats[2]-0.1)<1e-10), 'Fit used drawn rails instead of control limits');
    Reopened := ParseDrawing(Doc.AsJSON);
    try
      Assert(Reopened.Objects['track'].AsJSON = Plan.AsJSON, 'Lost selection on reopen');
    finally
      Reopened.Free;
    end;
  finally
    Plan.Free;
    Doc.Free;
  end;
end;

procedure CheckRoundtrip;
const
  Shift: TSBMatrix = (A: 1; B: 0; C: 0; D: 1; TX: 7; TY: 11);
  Rotate: TSBMatrix = (A: 0; B: 1; C: -1; D: 0; TX: 2; TY: 3);
var
  Doc, LabelObj: TJSONObject;
  Encoded: string;
  Ratio: Double;
  S: TStringStream;
  Pic: TPicture;
begin
  S := TStringStream.Create(DecodeStringBase64(Red));
  try
    S.Position := S.Size;
    AtomicWrite(PicturePath, S);
  finally
    S.Free;
  end;
  Encoded := ImportPicture(PicturePath, Ratio);
  Assert((Ratio = 2) and (Encoded = Red));
  DeleteFile(PicturePath);
  Doc := ParseDrawing(Prefix + Title + ']}');
  try
    LabelObj := Doc.Arrays['items'].Objects[0];
    TransformItem(LabelObj, Shift);
    TransformItem(LabelObj, Rotate);
    Doc.Arrays['items'].Add(GetJSON('{"kind":"image","points":[[0,0],[2,1]],"data":"' + Encoded + '"}'));
    SaveDrawing(Doc, DrawingPath);
  finally
    Doc.Free;
  end;
  Doc := LoadDrawing(DrawingPath);
  try
    LabelObj := Doc.Arrays['items'].Objects[0];
    Assert(LabelObj.Strings['text'] = UTF8String('Café'));
    with MatrixOf(LabelObj) do
      Assert((A = 0) and (B = 1) and (C = -1) and (D = 0) and (TX = -9) and (TY = 10));
    Pic := DecodePicture(Doc.Arrays['items'].Objects[1].Strings['data']);
    try
      Assert((Pic.Width = 2) and (Pic.Height = 1));
    finally
      Pic.Free;
    end;
    LabelObj.Strings['text'] := 'Goods shed';
    SaveDrawing(Doc, DrawingPath);
  finally
    Doc.Free;
  end;
end;

procedure CheckFailedSave;
var
  S: TShortSource;
  Doc: TJSONObject;
  Failed: Boolean;
begin
  S := TShortSource.Create;
  try
    S.Size := 16;
    Failed := False;
    try
      AtomicWrite(DrawingPath, S);
    except
      on E: EReadError do Failed := True;
    end;
    Assert(Failed);
  finally
    S.Free;
  end;
  Doc := LoadDrawing(DrawingPath);
  try
    Assert(Doc.Arrays['items'].Objects[0].Strings['text'] = 'Goods shed');
  finally
    Doc.Free;
  end;
  DeleteFile(DrawingPath);
end;

begin
  ForceDirectories('build/model');
  CheckBadInput;
  CheckRefresh;
  CheckPlanFrame;
  CheckGroupFrame;
  CheckDiagramFrame;
  CheckCombinedFrame;
  CheckRoundtrip;
  CheckFailedSave;
  WriteLn('PASS  v1 validation, track fit and refresh, affine transforms, embedded image, UTF-8, interrupted save');
end.
