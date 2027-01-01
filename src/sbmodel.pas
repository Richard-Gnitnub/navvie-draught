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
  PlanContents: array[0..3] of string = ('background','group','control','combined');
  PlanExtents: array[0..5] of string = ('selected','background','group','control','shapes','boundary');
  MaxDrawing = 64 * 1024 * 1024;
  MaxItems = 10000;
  UsualPageWidth = 260;
  UsualPageHeight = 180;
  MinPlacementScale = 1e-8;
  IdentityMatrix: TSBMatrix = (A: 1; B: 0; C: 0; D: 1; TX: 0; TY: 0);

function MatrixOf(Obj: TJSONObject): TSBMatrix;
function Compose(const Outer, Inner: TSBMatrix): TSBMatrix;
procedure TransformItem(Obj: TJSONObject; const M: TSBMatrix);
procedure CheckTransform(const M: TSBMatrix);
procedure CheckItem(Obj: TJSONObject; Level: Integer; var Total: TItemTotals; Mode: TItemCheck);
procedure CheckPage(W,H: Double);
procedure CheckPaper(Paper: TJSONObject);
function PaperSettings(Doc: TJSONObject): TJSONObject;
procedure CheckPlacement(X,Y,Scale: Double);
procedure CheckTrack(Track: TJSONObject; out Left, Bottom, Right, Top: Double);
function NewDrawing(W: Integer = UsualPageWidth; H: Integer = UsualPageHeight): TJSONObject;
procedure RefreshTrack(Doc, Track: TJSONObject; Refit: Boolean = False);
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
  SysUtils, Math, StrUtils, base64, jsonparser, jsonscanner, LazUTF8, FPReadJPEG,
  XMLUtils, XMLReader, XMLTextReader;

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

function NewDrawing(W,H: Integer): TJSONObject;
begin
  Result := TJSONObject.Create(['version', 1, 'page', TJSONArray.Create([W, H]),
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

procedure CheckVersion(Obj: TJSONObject; Fields: Integer; Version: Integer = 1);
begin
  Require((Obj <> nil) and (Obj.Count = Fields) and Whole(Obj.Find('version')) and
    (Obj.Integers['version'] = Version), 'Unsupported format or version.');
end;

procedure CheckPlanFrame(Track: TJSONObject; Diagram: Boolean; var Left, Bottom, Right, Top: Double);
var
  Content, Extent: string;
  Members, Bounds, Rails: TJSONArray;
  BackgroundOnly, HasControl, SameTemplates, FitSubset: Boolean;
  I, First, Last: Integer;

  function Fits(Rail: TJSONArray): Boolean;
  var
    J: Integer;
    Point: TJSONArray;
  begin
    for J := 0 to Rail.Count-1 do begin
      Point := Rail.Arrays[J];
      if not (InRange(Point.Floats[0],Left,Right) and InRange(Point.Floats[1],Bottom,Top)) then Exit(False);
    end;
    Result := True;
  end;

begin
  Content := Track.Get('content','');
  Extent := Track.Get('extent','');
  Require((IndexStr(Content,PlanContents) >= 0) and (IndexStr(Extent,PlanExtents) >= 0) and
    (Track.Find('diagram') is TJSONBoolean), 'Invalid template selection.');
  BackgroundOnly := (Content = 'background') or (Content = 'group');
  Members := Track.Arrays['members'];
  Require(InRange(Members.Count,1,Track.Arrays['rails'].Count + Track.Arrays['sleepers'].Count),
    'Invalid template count.');
  for I := 0 to Members.Count-1 do begin
    Require((Members[I] is TJSONString) and InRange(Length(Members.Strings[I]),1,64), 'Invalid template identity.');
    if Members.Strings[I] = 'Control' then
      Require(not BackgroundOnly and (I = Members.Count-1), 'Unexpected control template.');
  end;
  HasControl := Members.Strings[Members.Count-1] = 'Control';
  if Content = 'control' then
    Require((Members.Count = 1) and HasControl, 'Expected only the control template.');
  if Diagram then
    Require(BackgroundOnly and (Track.Arrays['rails'].Count = 2*Members.Count) and
      (Track.Arrays['sleepers'].Count = 0), 'Invalid diagram.');

  Bounds := Track.Arrays['bounds'];
  Require((Bounds.Count = 4) and Whole(Bounds[0]) and Whole(Bounds[1]) and Whole(Bounds[2]) and Whole(Bounds[3]),
    'Invalid model extent.');
  SameTemplates := (Extent = 'selected') or (Extent = Content);
  FitSubset := (Content = 'background') and (Extent = 'group');
  if Content = 'combined' then begin
    FitSubset := IndexStr(Extent,['background','group','control']) >= 0;
    // An exact control copy is suppressed. Withdrawal can leave only the control.
    if not HasControl then
      SameTemplates := SameTemplates or (Extent = 'background')
    else if Members.Count = 1 then
      Require((Extent <> 'background') and (Extent <> 'group'), 'No stored template for this extent.');
  end;
  if FitSubset and (Members.Count = 1) then SameTemplates := True;

  // The same set must fit in both directions, except for geometry omitted by diagrams.
  if SameTemplates or ((Content = 'group') and (Extent = 'background')) then
    Require((Bounds.Floats[0] <= Left) and (Bounds.Floats[1] <= Bottom) and
      (Bounds.Floats[2] >= Right) and (Bounds.Floats[3] >= Top), 'Model extent excludes drawn geometry.');
  if not Diagram and (SameTemplates or FitSubset) then
    Require((Bounds.Floats[0] >= Left) and (Bounds.Floats[1] >= Bottom) and
      (Bounds.Floats[2] <= Right) and (Bounds.Floats[3] <= Top), 'Model extent exceeds drawn geometry.');
  Left := Bounds.Floats[0]; Bottom := Bounds.Floats[1]; Right := Bounds.Floats[2]; Top := Bounds.Floats[3];
  if FitSubset and not SameTemplates then begin
    // Capture emits stored rails first and an unsuppressed control last.
    Rails := Track.Arrays['rails'];
    First := 0;
    Last := Rails.Count-1;
    if HasControl then begin
      if Extent = 'control' then First := Last
      else if Extent = 'background' then begin
        Require(Last > First, 'No stored rail for the background extent.');
        Last := First;
      end else Dec(Last);
    end;
    // Version 2 has no per-path IDs. Require a complete rail or diagram pair.
    while First <= Last do begin
      if Diagram then begin
        if Fits(Rails.Arrays[First]) and Fits(Rails.Arrays[First+1]) then Break;
        Inc(First,2);
      end else begin
        if Fits(Rails.Arrays[First]) then Break;
        Inc(First);
      end;
    end;
    Require(First <= Last, 'Model extent excludes the fitted rails.');
  end;
  if (Extent = 'boundary') or (Extent = 'shapes') then
    Require((Left<Right) and (Bottom<Top), 'Model rectangle needs width and height.');
  Require((Left<=Right) and (Bottom<=Top) and ((Left<Right) or (Bottom<Top)), 'Empty model extent.');
end;

procedure CheckTrack(Track: TJSONObject; out Left, Bottom, Right, Top: Double);
var
  Paths, Line, P: TJSONArray;
  Layer, I, J, Count: Integer;
  X, Y: Double;
  Usable, Diagram: Boolean;
begin
  if (Track <> nil) and (Track.Get('version',0) = 2) then
    CheckVersion(Track,8,2)
  else CheckVersion(Track,3);
  Diagram := Track.Get('diagram',False);
  Count := 0;
  Usable := False;
  Left := MaxDouble; Bottom := MaxDouble;
  Right := -MaxDouble; Top := -MaxDouble;
  for Layer := 0 to 1 do begin
    if Layer = 0 then Paths := Track.Arrays['rails']
    else Paths := Track.Arrays['sleepers'];
    for I := 0 to Paths.Count - 1 do begin
      if Diagram then Usable := False;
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
      if Diagram then Require(Usable, 'Diagram needs two usable stock rails per template.');
    end;
  end;
  Require(Usable, 'Track contains no usable rails.');
  if Track.Integers['version'] = 2 then CheckPlanFrame(Track,Diagram,Left,Bottom,Right,Top);
end;

procedure RefreshTrack(Doc, Track: TJSONObject; Refit: Boolean);
var
  X1, Y1, X2, Y2, W, H, Scale: Double;
  NewPlace: TJSONArray;
  Snapshot: TJSONObject;
begin
  CheckTrack(Track, X1, Y1, X2, Y2);
  Snapshot := Track.Clone as TJSONObject;
  try
    // Refresh preserves registration. Only a first capture or explicit fit moves the origin.
    if Refit or Doc.Nulls['track'] then begin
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
  // Saved version 1 sheets may be smaller than the custom entry limit.
  Require(InRange(W,25,10000) and InRange(H,25,10000), 'Invalid page size.');
end;

function PaperSettings(Doc: TJSONObject): TJSONObject;
begin
  if Doc.Find('paper')<>nil then Exit(Doc.Objects['paper'].Clone as TJSONObject);
  Result := TJSONObject.Create(['margins',TJSONArray.Create([5,5,5,5]),'spacing',20,'colour','#ffffff',
    'guides',False,'snap',False]);
end;

procedure CheckPaper(Paper: TJSONObject);
var I: Integer; M: TJSONArray;
begin
  Require((Paper.Count=5) and (Paper.Find('snap') is TJSONBoolean) and
    (Paper.Find('guides') is TJSONBoolean),'Invalid paper settings.');
  Require((Paper.Find('colour') is TJSONString) and (Paper.Strings['colour']<>'none'),
    'Use a page colour such as #ffffff.');
  CheckColour(Paper,'colour');
  M := Paper.Arrays['margins'];
  Require(M.Count=4,'Expected four margins.');
  for I:=0 to 3 do Require(Numeric(M[I],0.5,100),'Margins must be 0.5 to 100 mm.');
  Require(Numeric(Paper.Find('spacing'),5,250),'Guide spacing must be 5 to 250 mm.');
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
  if (Doc<>nil) and (Doc.Find('paper')<>nil) then begin
    CheckVersion(Doc,6);
    CheckPaper(Doc.Objects['paper']);
  end else CheckVersion(Doc,5);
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

// Read paper properties only. Never interpret embedded objects as page settings.
procedure ReadSheetXML(const Data,Root: string; Fields: TStrings);
const
  Properties: array[0..10] of string = ('PageWidth','PageHeight','PageColor','MarginLeft',
    'MarginTop','MarginRight','MarginBottom','GridSize','IsDefaultPage','SnapToGrid','ShowMargins');
var
  Stream: TStringStream;
  Settings: TXMLReaderSettings;
  Reader: TXMLTextReader;
  Key,S: string;
  I: Integer;
begin
  Stream := TStringStream.Create(Data);
  Settings := TXMLReaderSettings.Create;
  try
    Settings.DisallowDoctype := True;
    Settings.MaxChars := MaxDrawing;
    Reader := TXMLTextReader.Create(Stream,'',Settings);
    try
      while Reader.Read do begin
        Require(Reader.Depth<64,'SK9 XML nested too deeply.');
        if Reader.NodeType<>ntElement then Continue;
        if Reader.Depth=0 then begin
          Require(Reader.Name=UnicodeString(Root),'Wrong SK9 stream.');
          if Root='Page' then Require(Reader.GetAttribute('Index')='1','Expected page 1.');
        end else if Reader.Depth=1 then begin
          Key := UTF8Encode(Reader.Name);
          for I:=0 to High(Properties) do begin
            S := Properties[I];
            if (Root='Document') and (I<8) then S := 'Default'+S;
            if Key<>S then Continue;
            Require(Fields.IndexOfName(Key)<0,'Duplicate SK9 property.');
            S := Trim(UTF8Encode(Reader.ReadString));
            Require((Reader.NodeType=ntEndElement) and (Length(S) in [1..64]),'Invalid SK9 property.');
            Fields.Values[Key] := S;
            Break;
          end;
        end;
      end;
    finally
      Reader.Free;
    end;
  finally
    Settings.Free;
    Stream.Free;
  end;
end;

procedure ReadSheetStreams(const Data: string; Fields: TStrings);
type
  TEntry = record
    Offset,Size: QWord;
    Name: string;
  end;
var
  S: TStringStream;
  Directory: QWord;
  Entries: array of TEntry;
  Count,N: Cardinal;
  I,J: Integer;
  Index,Page: string;
begin
  Require(Copy(Data,1,6)='STOR'#1#1,'Expected an SK9 drawing.');
  S := TStringStream.Create(Data);
  try
    S.Position := 6;
    Directory := LEtoN(S.ReadQWord);
    Require((Directory>=14) and (Directory<QWord(S.Size)),'Invalid SK9 directory.');
    S.Position := Directory;
    Count := LEtoN(S.ReadDWord);
    Require((Count>=2) and (Count<=1024),'Invalid SK9 stream count.');
    SetLength(Entries,Count);
    for I:=0 to High(Entries) do with Entries[I] do begin
      Offset := LEtoN(S.ReadQWord);
      Size := LEtoN(S.ReadQWord);
      N := LEtoN(S.ReadDWord);
      Require((N>0) and (N<=255) and (Offset>=14) and (Offset<=QWord(S.Size))
        and (Size<=QWord(S.Size)-Offset),'Invalid SK9 stream bounds.');
      SetLength(Name,N);
      S.ReadBuffer(Name[1],N);
    end;
    for I:=0 to High(Entries) do with Entries[I] do begin
      Require((Offset>=QWord(S.Position)) or (Offset+Size<=Directory),'Stream overlaps SK9 directory.');
      for J:=0 to I-1 do begin
        Require(Name<>Entries[J].Name,'Duplicate SK9 stream.');
        Require((Offset>=Entries[J].Offset+Entries[J].Size) or
          (Offset+Size<=Entries[J].Offset),'Overlapping SK9 streams.');
      end;
      if Name='Index.xml' then Index := Copy(Data,Offset+1,Size);
      if Name='Page0001.xml' then Page := Copy(Data,Offset+1,Size);
    end;
    Require((Index<>'') and (Page<>''),'Missing SK9 index or page.');
    ReadSheetXML(Index,'Document',Fields);
    ReadSheetXML(Page,'Page',Fields);
  finally
    S.Free;
  end;
end;

function ReadSK9Page(const Data: string): TJSONObject;
const Sides: array[0..3] of string = ('Left','Top','Right','Bottom');
var
  Fields: TStringList;
  Paper: TJSONObject;
  Margins: TJSONArray;
  Prefix,Colour: string;
  Format: TFormatSettings;
  I: Integer;
  function Flag(const Key: string): Boolean;
  begin
    if Fields.IndexOfName(Key)<0 then Exit(False);
    Result := SameText(Fields.Values[Key],'True');
    Require(Result or SameText(Fields.Values[Key],'False'),'Invalid SK9 flag.');
  end;

  function Measure(const Key: string; Fallback: Double): Double;
  begin
    if Fields.IndexOfName(Prefix+Key)<0 then Exit(Fallback);
    Result := StrToFloat(Fields.Values[Prefix+Key],Format);
  end;
begin
  Format := DefaultFormatSettings;
  Format.DecimalSeparator := '.';
  Fields := TStringList.Create;
  try
    Fields.CaseSensitive := True;
    try
      ReadSheetStreams(Data,Fields);
    except
      on E: EXMLReadError do raise EConvertError.Create('Invalid SK9 XML.');
      on E: EReadError do raise EConvertError.Create('Truncated SK9 directory.');
    end;
    Prefix := '';
    if Flag('IsDefaultPage') then Prefix := 'Default';
    Result := NewDrawing;
    try
      Result.Arrays['page'] := TJSONArray.Create([Measure('PageWidth',0),Measure('PageHeight',0)]);
      Paper := PaperSettings(Result);
      Result.Objects['paper'] := Paper;
      Margins := Paper.Arrays['margins'];
      for I:=0 to High(Sides) do Margins.Floats[I] := Measure('Margin'+Sides[I],Margins.Floats[I]);
      Paper.Floats['spacing'] := Measure('GridSize',Paper.Floats['spacing']);
      Paper.Booleans['snap'] := Flag('SnapToGrid');
      Paper.Booleans['guides'] := Flag('ShowMargins');
      Colour := Fields.Values[Prefix+'PageColor'];
      if Colour<>'' then begin
        Require((Length(Colour)=9) and (Copy(Colour,1,3)='$00'),'Invalid SK9 colour.');
        Paper.Strings['colour'] := '#'+Copy(Colour,8,2)+Copy(Colour,6,2)+Copy(Colour,4,2);
      end;
      ValidateDrawing(Result);
    except
      Result.Free;
      raise;
    end;
  finally
    Fields.Free;
  end;
end;

function LoadDrawing(const FileName: string): TJSONObject;
begin
  if SameText(ExtractFileExt(FileName),'.sk9') then
    Exit(ReadSK9Page(ReadBytes(FileName,MaxDrawing)));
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
  Require(SameText(ExtractFileExt(FileName),'.sketchboard'),'Save to a separate .sketchboard file.');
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
