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
  CheckRoundtrip;
  CheckFailedSave;
  WriteLn('PASS  v1 validation, track fit and refresh, affine transforms, embedded image, UTF-8, interrupted save');
end.
