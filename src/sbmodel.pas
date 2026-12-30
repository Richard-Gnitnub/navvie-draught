// SPDX-License-Identifier: GPL-3.0-or-later
unit sbmodel;

{$mode objfpc}{$H+}{$B-}

interface

uses Classes, fpjson, Graphics;

type
  TItemCheck = (icStructure, icPictures, icFull);
  TItemTotals = record
    Count: Integer;
    Pixels: Int64;
  end;
  TSBMatrix = record
    A, B, C, D, TX, TY: Double;
  end;

const
  MaxDrawing = 64 * 1024 * 1024;
  MaxItems = 10000;
  MinPlacementScale = 1e-8;
  IdentityMatrix: TSBMatrix = (A: 1; B: 0; C: 0; D: 1; TX: 0; TY: 0);

function MatrixOf(Obj: TJSONObject): TSBMatrix;
function Compose(const Outer, Inner: TSBMatrix): TSBMatrix;
procedure TransformItem(Obj: TJSONObject; const M: TSBMatrix);
procedure CheckTransform(const M: TSBMatrix);
procedure CheckItem(Obj: TJSONObject; Level: Integer; var Total: TItemTotals; Mode: TItemCheck);
procedure CheckPage(W,H: Double);
procedure CheckPlacement(X,Y,Scale: Double);
function NewDrawing: TJSONObject;
procedure RefreshTrack(Doc, Track: TJSONObject);
function LoadDrawing(const FileName: string): TJSONObject;
function ParseDrawing(const Data: string): TJSONObject;
procedure SaveDrawing(Doc: TJSONObject; const FileName: string);
procedure ValidateDrawing(Doc: TJSONObject);
procedure CheckDrawingSize(Bytes: Int64);
function ImportPicture(const FileName: string; out Aspect: Double): string;
function DecodePicture(const Data: string): TPicture;
procedure AtomicWrite(const FileName: string; Data: TStream);

implementation

uses {$IFDEF WINDOWS}Windows,{$ENDIF}
  SysUtils, Math, base64, jsonparser, jsonscanner, LazUTF8, FPReadJPEG;

const
  MaxPicture = 16 * 1024 * 1024;

function MatrixOf(Obj: TJSONObject): TSBMatrix;
var
  T: TJSONArray;
begin
  if Obj.Find('transform') = nil then Exit(IdentityMatrix);
  T := Obj.Arrays['transform'];
  Result.A := T.Floats[0]; Result.B := T.Floats[1];
  Result.C := T.Floats[2]; Result.D := T.Floats[3];
  Result.TX := T.Floats[4]; Result.TY := T.Floats[5];
end;

function Compose(const Outer, Inner: TSBMatrix): TSBMatrix;
begin
  Result.A := Outer.A * Inner.A + Outer.C * Inner.B;
  Result.B := Outer.B * Inner.A + Outer.D * Inner.B;
  Result.C := Outer.A * Inner.C + Outer.C * Inner.D;
  Result.D := Outer.B * Inner.C + Outer.D * Inner.D;
  Result.TX := Outer.A * Inner.TX + Outer.C * Inner.TY + Outer.TX;
  Result.TY := Outer.B * Inner.TX + Outer.D * Inner.TY + Outer.TY;
end;

procedure TransformItem(Obj: TJSONObject; const M: TSBMatrix);
begin
  with Compose(M, MatrixOf(Obj)) do
    Obj.Arrays['transform'] := TJSONArray.Create([A, B, C, D, TX, TY]);
end;

function NewDrawing: TJSONObject;
begin
  Result := TJSONObject.Create(['version', 1, 'page', TJSONArray.Create([297, 210]),
    'track', TJSONNull.Create, 'placement', TJSONArray.Create([0, 0, 1]),
    'items', TJSONArray.Create]);
end;

procedure Require(OK: Boolean; const Message: string);
begin
  if not OK then raise EConvertError.Create(Message);
end;

function Numeric(V: TJSONData; LowValue, HighValue: Double): Boolean;
begin
  Result := (V is TJSONNumber) and (V.AsFloat >= LowValue) and (V.AsFloat <= HighValue);
end;

function Whole(V: TJSONData): Boolean;
begin
  Result := Numeric(V, -2147483647, 2147483647) and (TJSONNumber(V).NumberType <> ntFloat);
end;

procedure CheckVersion(Obj: TJSONObject; Fields: Integer);
begin
  Require((Obj <> nil) and (Obj.Count = Fields) and Whole(Obj.Find('version')) and
    (Obj.Integers['version'] = 1), 'Unsupported format or version.');
end;

procedure CheckTrack(Track: TJSONObject; out Left, Bottom, Right, Top: Double);
var
  Paths, Line, P: TJSONArray;
  Layer, I, J, Count: Integer;
  X, Y: Double;
  Usable: Boolean;
begin
  CheckVersion(Track, 3);
  Count := 0;
  Usable := False;
  Left := MaxDouble; Bottom := MaxDouble;
  Right := -MaxDouble; Top := -MaxDouble;
  for Layer := 0 to 1 do begin
    if Layer = 0 then Paths := Track.Arrays['rails']
    else Paths := Track.Arrays['sleepers'];
    for I := 0 to Paths.Count - 1 do begin
      Line := Paths.Arrays[I];
      Inc(Count, Line.Count);
      Require((Line.Count >= 2) and (Count <= 1000000), 'Incomplete or oversized track path.');
      for J := 0 to Line.Count - 1 do begin
        P := Line.Arrays[J];
        Require((P.Count = 2) and Whole(P[0]) and Whole(P[1]), 'Invalid track coordinate.');
        X := P.Floats[0];
        Y := P.Floats[1];
        if (Layer = 0) and not Usable then
          Usable := (X <> Line.Arrays[0].Floats[0]) or (Y <> Line.Arrays[0].Floats[1]);
        Left := Min(Left, X); Bottom := Min(Bottom, Y);
        Right := Max(Right, X); Top := Max(Top, Y);
      end;
    end;
  end;
  Require(Usable, 'Track contains no usable rails.');
end;

procedure RefreshTrack(Doc, Track: TJSONObject);
var
  X1, Y1, X2, Y2, W, H, Scale: Double;
  NewPlace: TJSONArray;
  Snapshot: TJSONObject;
begin
  CheckTrack(Track, X1, Y1, X2, Y2);
  Snapshot := Track.Clone as TJSONObject;
  try
    // Only the first capture fits the drawing. A revised plan keeps the same origin.
    if Doc.Nulls['track'] then begin
      W := Doc.Arrays['page'].Floats[0]; H := Doc.Arrays['page'].Floats[1];
      Scale := Min(100.0, Min(100 * Max(W-30, W/2) / Max(1.0, X2-X1),
                              100 * Max(H-30, H/2) / Max(1.0, Y2-Y1)));
      NewPlace := TJSONArray.Create([W/2 - (X1+X2)*Scale/200, H/2 + (Y1+Y2)*Scale/200, Scale]);
      Doc.Arrays['placement'] := NewPlace;
    end;
    Doc.Objects['track'] := Snapshot;
    Snapshot := nil;
  finally
    Snapshot.Free;
  end;
end;

procedure CheckColour(Obj: TJSONObject; const Key: string);
var
  S: string;
  I: Integer;
begin
  if Obj.Find(Key) = nil then Exit;
  S := Obj.Strings[Key];
  if S = 'none' then Exit;
  Require((Length(S) = 7) and (S[1] = '#'), 'Invalid colour.');
  for I := 2 to 7 do
    Require(S[I] in ['0'..'9', 'a'..'f', 'A'..'F'], 'Invalid colour.');
end;

procedure CheckTransform(const M: TSBMatrix);
begin
  with M do begin
    Require((Abs(A)<=1e7) and (Abs(B)<=1e7) and (Abs(C)<=1e7) and
      (Abs(D)<=1e7) and (Abs(TX)<=1e7) and (Abs(TY)<=1e7), 'Invalid transform.');
    Require(Abs(A*D-B*C)>1e-12, 'Singular transform.');
  end;
end;

procedure CheckPage(W,H: Double);
begin
  Require(InRange(W,25,600) and InRange(H,25,600), 'Invalid page size.');
end;

procedure CheckPlacement(X,Y,Scale: Double);
begin
  Require((Abs(X)<=1e10) and (Abs(Y)<=1e10) and InRange(Scale,MinPlacementScale,100),
    'Invalid track placement.');
end;

procedure ValidateItem(Obj: TJSONObject; const K: string);
var J,N: Integer; Points,P,T: TJSONArray;
begin
  if Obj.Find('transform') <> nil then begin
    T := Obj.Arrays['transform'];
    Require(T.Count = 6, 'Invalid transform length.');
    for J := 0 to 5 do Require(T[J] is TJSONNumber, 'Invalid transform.');
    CheckTransform(MatrixOf(Obj));
  end;
  if Obj.Find('opacity') <> nil then Require(Numeric(Obj['opacity'], 0, 1), 'Invalid opacity.');
  if Obj.Find('behind') <> nil then Require(Obj.Types['behind'] = jtBoolean, 'Invalid layer.');
  if K = 'group' then Exit;
  CheckColour(Obj, 'fill'); CheckColour(Obj, 'stroke');
  if Obj.Find('width') <> nil then Require(Numeric(Obj['width'], 0.01, 100), 'Invalid line width.');
  Points := Obj.Arrays['points'];
  if K = 'text' then N := 1
  else if (K = 'line') or (K = 'rect') or (K = 'ellipse') or (K = 'image') then N := 2
  else if K = 'curve' then N := 3
  else if K = 'polygon' then begin
    N := Points.Count;
    Require((N >= 3) and (N <= 50000), 'Invalid polygon.');
  end else raise EConvertError.Create('Unsupported drawing object.');
  Require(Points.Count = N, 'Incorrect number of points.');
  for J := 0 to N-1 do begin
    P := Points.Arrays[J];
    Require((P.Count = 2) and Numeric(P[0], -1e7, 1e7) and Numeric(P[1], -1e7, 1e7),
      'Invalid artwork point.');
  end;
  if K = 'text' then begin
    Require((Obj.Types['text'] = jtString) and (UTF8Length(Obj.Strings['text']) <= 4096) and
      (Obj.Types['font'] = jtString) and InRange(UTF8Length(Obj.Strings['font']), 1, 256) and
      Numeric(Obj.Find('size'), 1, 400), 'Invalid lettering.');
    if Obj.Find('bold') <> nil then Require(Obj.Types['bold'] = jtBoolean, 'Invalid font weight.');
  end;
end;

function PictureStream(const Data: string; out W,H: Int64): TStringStream; forward;

procedure CheckItem(Obj: TJSONObject; Level: Integer; var Total: TItemTotals; Mode: TItemCheck);
var
  Children: TJSONArray;
  I: Integer;
  K: string;
  W,H: Int64;
  Pic: TPicture;
begin
  Inc(Total.Count);
  Require((Level < 24) and (Total.Count <= MaxItems), 'Too many objects or nested groups.');
  K := Obj.Strings['kind'];
  if Mode=icFull then ValidateItem(Obj,K);
  if K='group' then begin
    Children := Obj.Arrays['items'];
    Require(Children.Count>0, 'Empty group.');
    for I:=0 to Children.Count-1 do CheckItem(Children.Objects[I],Level+1,Total,Mode);
  end else if (K='image') and (Mode<>icStructure) then begin
    Require(Obj.Types['data']=jtString, 'Missing picture.');
    // Existing images were decoded on import or load. Only their dimensions are needed here.
    if Mode=icFull then begin
      Pic := DecodePicture(Obj.Strings['data']);
      try
        W := Pic.Width;
        H := Pic.Height;
      finally
        Pic.Free;
      end;
    end else PictureStream(Obj.Strings['data'],W,H).Free;
    Inc(Total.Pixels,W*H);
    Require(Total.Pixels<=64000000, 'Drawing exceeds 64 megapixels of pictures.');
  end;
end;

procedure ValidateDrawing(Doc: TJSONObject);
var
  P: TJSONArray;
  I: Integer;
  Total: TItemTotals;
  X1, Y1, X2, Y2: Double;
begin
  CheckVersion(Doc, 5);
  P := Doc.Arrays['page'];
  Require((P.Count=2) and (P[0] is TJSONNumber) and (P[1] is TJSONNumber), 'Invalid page size.');
  CheckPage(P.Floats[0],P.Floats[1]);
  P := Doc.Arrays['placement'];
  Require((P.Count=3) and (P[0] is TJSONNumber) and (P[1] is TJSONNumber) and
    (P[2] is TJSONNumber), 'Invalid track placement.');
  CheckPlacement(P.Floats[0],P.Floats[1],P.Floats[2]);
  if not Doc.Nulls['track'] then CheckTrack(Doc.Objects['track'], X1, Y1, X2, Y2);
  Total := Default(TItemTotals);
  P := Doc.Arrays['items'];
  for I:=0 to P.Count-1 do CheckItem(P.Objects[I],0,Total,icFull);
end;

function ReadBytes(const FileName: string; SizeLimit: Integer): string;
var
  F: TFileStream;
begin
  F := TFileStream.Create(FileName, fmOpenRead or fmShareDenyWrite);
  try
    if F.Size > SizeLimit then raise Exception.Create('File too large');
    SetLength(Result, F.Size);
    if Result <> '' then F.ReadBuffer(Result[1], Length(Result));
  finally
    F.Free;
  end;
end;

function LoadDrawing(const FileName: string): TJSONObject;
begin
  Result := ParseDrawing(ReadBytes(FileName, MaxDrawing));
end;

type
  // The FPC parser recurses before document-level group limits can be checked.
  TDrawingParser = class(TJSONParser)
  private
    Depth: Integer;
  protected
    procedure StartObject; override;
    procedure StartArray; override;
    procedure EndObject; override;
    procedure EndArray; override;
  end;

procedure TDrawingParser.StartObject;
begin
  Inc(Depth);
  Require(Depth <= 64, 'Drawing nested too deeply.');
  inherited;
end;

procedure TDrawingParser.StartArray;
begin
  Inc(Depth);
  Require(Depth <= 64, 'Drawing nested too deeply.');
  inherited;
end;

procedure TDrawingParser.EndObject;
begin
  inherited;
  Dec(Depth);
end;

procedure TDrawingParser.EndArray;
begin
  inherited;
  Dec(Depth);
end;

function ParseDrawing(const Data: string): TJSONObject;
var
  Parser: TJSONParser;
  Raw: TJSONData;
begin
  Require((Length(Data) <= MaxDrawing) and (Pos(#0, Data) = 0) and
    (FindInvalidUTF8Codepoint(PChar(Data), Length(Data)) = -1),
    'Expected a UTF-8 drawing of at most 64 MiB.');
  if Copy(Data, 1, 3) = #239#187#191 then
    Parser := TDrawingParser.Create(Copy(Data, 4, MaxInt), [joStrict, joUTF8])
  else
    Parser := TDrawingParser.Create(Data, [joStrict, joUTF8]);
  try
    Raw := Parser.Parse;
    try
      Result := Raw as TJSONObject;
      ValidateDrawing(Result);
    except
      Raw.Free;
      raise;
    end;
  finally
    Parser.Free;
  end;
end;

procedure CheckDrawingSize(Bytes: Int64);
begin
  Require(Bytes <= MaxDrawing, 'Drawing exceeds 64 MiB.');
end;

procedure SaveDrawing(Doc: TJSONObject; const FileName: string);
var
  S: TStringStream;
begin
  ValidateDrawing(Doc);
  S := TStringStream.Create(Doc.AsJSON);
  try
    CheckDrawingSize(S.Size);
    AtomicWrite(FileName, S);
  finally
    S.Free;
  end;
end;

function ImportPicture(const FileName: string; out Aspect: Double): string;
var
  Pic: TPicture;
begin
  Result := EncodeStringBase64(ReadBytes(FileName, MaxPicture));
  Pic := DecodePicture(Result);
  try
    Aspect := Pic.Width / Pic.Height;
  finally
    Pic.Free;
  end;
end;

function PictureStream(const Data: string; out W,H: Int64): TStringStream;
var
  Bytes: string;
  S: TStringStream;
begin
  Require((Length(Data) mod 4 = 0) and (Length(Data) <= 4 * ((MaxPicture + 2) div 3)),
    'Invalid or oversized picture data.');
  Bytes := DecodeStringBase64(Data, True);
  Require((Length(Bytes) >= 26) and (Length(Bytes) <= MaxPicture), 'Invalid or oversized picture.');
  S := TStringStream.Create(Bytes);
  try
    // Check all 32 dimension bits before allocating the bitmap.
    if Copy(Bytes, 1, 8) = #137'PNG'#13#10#26#10 then begin
      S.Position := 16;
      W := BEtoN(S.ReadDWord);
      H := BEtoN(S.ReadDWord);
    end else if Copy(Bytes, 1, 2) = 'BM' then begin
      S.Position := 18;
      W := LEtoN(S.ReadDWord);
      H := Abs(Int64(LongInt(LEtoN(S.ReadDWord))));
    end else if Copy(Bytes, 1, 2) = #255#216 then begin
      with TFPReaderJPEG.ImageSize(S) do begin
        W := X;
        H := Y;
      end;
    end else raise EConvertError.Create('Choose a PNG, JPEG or BMP picture.');
    Require((W > 0) and (H > 0) and (W <= 16000000 div H), 'Invalid picture size or over 16 megapixels.');
    S.Position := 0;
    Result := S;
  except
    S.Free;
    raise;
  end;
end;

function DecodePicture(const Data: string): TPicture;
var S: TStringStream; W,H: Int64;
begin
  S := PictureStream(Data,W,H);
  try
    Result := TPicture.Create;
    try
      Result.LoadFromStream(S);
      Require((Result.Width = W) and (Result.Height = H), 'Damaged picture.');
    except
      Result.Free;
      raise;
    end;
  finally
    S.Free;
  end;
end;

procedure AtomicWrite(const FileName: string; Data: TStream);
{$IFDEF WINDOWS}
  {$if not declared(MOVEFILE_WRITE_THROUGH)}
  const MOVEFILE_WRITE_THROUGH = $00000008;
  {$endif}
{$ENDIF}
var
  Temp: string;
  ID: TGUID;
  Output: TFileStream;
  Bytes: Int64;
begin
  Bytes := Data.Size;
  if Bytes <= 0 then raise EWriteError.Create('Refusing empty output.');
  Data.Position := 0;
  if CreateGUID(ID) <> 0 then raise EWriteError.Create('Could not reserve a temporary name.');
  Temp := ExtractFilePath(FileName) + GUIDToString(ID) + '.tmp';
  Output := TFileStream.Create(Temp, fmCreate or fmShareExclusive);
  try
    try
      Output.CopyFrom(Data, Bytes);
      if not FileFlush(Output.Handle) then RaiseLastOSError;
    finally
      Output.Free;
    end;
    {$IFDEF WINDOWS}
    if not MoveFileExW(PWideChar(UTF8Decode(Temp)), PWideChar(UTF8Decode(FileName)),
        MOVEFILE_REPLACE_EXISTING or MOVEFILE_WRITE_THROUGH) then RaiseLastOSError;
    {$ELSE}
    if not RenameFile(Temp, FileName) then RaiseLastOSError;
    {$ENDIF}
  except
    SysUtils.DeleteFile(Temp);
    raise;
  end;
end;

end.
