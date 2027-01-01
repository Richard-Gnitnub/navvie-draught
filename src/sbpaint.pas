// SPDX-License-Identifier: GPL-3.0-or-later
unit sbpaint;

{$mode objfpc}{$H+}{$B-}

interface

uses Classes, Types, fpjson, Graphics, sbmodel;

procedure PaintView(Doc: TJSONObject; Target: TCanvas; View: TSBMatrix; ArtworkOnly: Boolean);

procedure PaintDrawing(Doc: TJSONObject; Target: TCanvas; Left, Top, DotsPerMM: Double);
// Device position of model (0,0) and signed pixels per model millimetre.
procedure PaintTrackpadArtwork(Doc: TJSONObject; Target: TCanvas;
  OriginX, OriginY, PixelsPerMMX, PixelsPerMMY: Double);
procedure ExportDrawing(Doc: TJSONObject; const FileName: string);
function LabelSize(Item: TJSONObject): TPoint; // hundredths of a page millimetre

implementation

uses SysUtils, Math, GraphType, IntfGraphics, FPImage, FPWritePNG, FPImgCmn, fpPDF,
  agg_basics, agg_fpimage, agg_lcl, agg_vertex_source;

const
  DPI = 300;
  MMPerPoint = 25.4 / 72;

type
  // fpPDF supplies object, image and stream management. These two hooks add
  // nonstroking/stroking opacity resources and reuse AggPas's unflattened paths.
  TBoardPDF = class(TPDFDocument)
  protected
    Alphas: set of Byte;
    function CreatePageEntry(Parent, PageNum: Integer): Integer; override;
  end;

  TPageResources = class helper for TPDFDictionary
    procedure SetOpacityStates(PDF: TBoardPDF);
  end;

  TBoardCanvas = class(TAggLCLCanvas)
    PDF: TBoardPDF;
    procedure Rasterize(Source: vertex_source_ptr; Filling: Boolean);
    procedure FinishPath(Mode: TAggDrawPathFlag = AGG_FillAndStroke);
    procedure EmbedImage(Img: TAggFPImage; X, Y, W, H: Double);
  end;

function Num(Value: Double): string;
begin
  // Str always uses a decimal point, regardless of the host's locale.
  Str(Value:0:8, Result);
  while Result[Length(Result)] = '0' do SetLength(Result, Length(Result)-1);
  if Result[Length(Result)] = '.' then SetLength(Result, Length(Result)-1);
end;

procedure TPageResources.SetOpacityStates(PDF: TBoardPDF);
var
  A: Byte;
  States, Value: string;
begin
  States := '<<';
  for A in PDF.Alphas do begin
    Value := Num(A / 255);
    States := States + ' /A' + IntToStr(A) + ' << /ca ' + Value + ' /CA ' + Value + ' >>';
  end;
  AddElement('ExtGState', TPDFFreeFormString.Create(PDF, States + ' >>'));
end;

function TBoardPDF.CreatePageEntry(Parent, PageNum: Integer): Integer;
var
  Resources: TPDFDictionary;
begin
  Result := inherited CreatePageEntry(Parent, PageNum);
  if Alphas = [] then Exit;
  Resources := GlobalXRefs[Result].Dict.ValueByName('Resources') as TPDFDictionary;
  Resources.SetOpacityStates(Self);
end;

function MatrixCommand(const T: TAggTransformations): string;
var
  I: Integer;
begin
  Result := 'q ';
  for I := 0 to 5 do Result := Result + Num(T.affineMatrix[I]) + ' ';
  Result := Result + 'cm'#10;
end;

// AggPas converts to signed 24.8 before its rasterizer clips. Clip each
// transformed fill or expanded stroke contour in doubles first.
procedure TBoardCanvas.Rasterize(Source: vertex_source_ptr; Filling: Boolean);
type
  TVertex = array[0..1] of Double;
  TContour = array of TVertex;
var
  Points, Scratch: TContour;
  P: TVertex;
  Count: Integer;
  Cmd: Cardinal;
  NeedsClip: Boolean;

  // Sutherland-Hodgman against one side of the viewport.
  procedure Clip(Axis: Integer; Limit: Double; KeepAbove: Boolean);
  var
    Prev, Curr: TVertex;
    I, N, Other: Integer;
    PrevIn, CurrIn: Boolean;
    Swap: TContour;
  begin
    if Count = 0 then Exit;
    Other := 1 - Axis;
    if Length(Scratch) < 2 * Count then SetLength(Scratch, 2 * Count);
    Prev := Points[Count-1];
    PrevIn := (Prev[Axis] >= Limit) = KeepAbove;
    N := 0;
    for I := 0 to Count-1 do begin
      Curr := Points[I];
      CurrIn := (Curr[Axis] >= Limit) = KeepAbove;
      if PrevIn <> CurrIn then begin
        Scratch[N][Axis] := Limit;
        Scratch[N][Other] := Prev[Other] + (Curr[Other] - Prev[Other]) *
          ((Limit - Prev[Axis]) / (Curr[Axis] - Prev[Axis]));
        Inc(N);
      end;
      if CurrIn then begin
        Scratch[N] := Curr;
        Inc(N);
      end;
      Prev := Curr;
      PrevIn := CurrIn;
    end;
    Count := N;
    Swap := Points;
    Points := Scratch;
    Scratch := Swap;
  end;

  procedure FlushContour;
  var
    I: Integer;
  begin
    if Count = 0 then Exit;
    // Leave the last pixel of antialiasing to the rasterizer.
    if NeedsClip then begin
      Clip(0, -1, True);
      Clip(0, Image.Width + 1, False);
      Clip(1, -1, True);
      Clip(1, Image.Height + 1, False);
    end;
    if Count >= 3 then begin
      m_rasterizer.move_to_d(Points[0][0], Points[0][1]);
      for I := 1 to Count-1 do m_rasterizer.line_to_d(Points[I][0], Points[I][1]);
      m_rasterizer.close_polygon;
    end;
    Count := 0;
    NeedsClip := False;
  end;

begin
  Count := 0;
  NeedsClip := False;
  m_rasterizer.reset;
  Source^.rewind(0);
  repeat
    Cmd := Source^.vertex(@P[0], @P[1]);
    if not is_line_to(Cmd) then FlushContour;
    if is_vertex(Cmd) then begin
      if Count = Length(Points) then SetLength(Points, 2 * Count + 16);
      if (P[0] < 0) or (P[0] > Image.Width) or (P[1] < 0) or (P[1] > Image.Height) then
        NeedsClip := True;
      Points[Count] := P;
      Inc(Count);
    end;
  until is_stop(Cmd);
  Render(Filling);
end;

procedure TBoardCanvas.FinishPath(Mode: TAggDrawPathFlag);
var
  Data: TMemoryStream;
  Fill, Stroke: TAggColor;
  Alpha: Byte;
  X, Y: Double;
  Op: Cardinal;

  procedure Emit(const S: string);
  begin
    Data.WriteBuffer(S[1], Length(S));
  end;

  function RGB(Color: TAggColor): string;
  begin
    Result := Num(Color.R/255) + ' ' + Num(Color.G/255) + ' ' + Num(Color.B/255);
  end;

  function Coords: string;
  begin
    Result := Num(X) + ' ' + Num(Y) + ' ';
  end;

begin
  Fill := Brush.AggColor;
  Stroke := Pen.AggColor;
  if Mode = AGG_StrokeOnly then Fill.A := 0;
  if Mode = AGG_FillOnly then Stroke.A := 0;
  if PDF = nil then begin
    if Fill.A <> 0 then Rasterize(@m_pathTransform, True);
    if (Stroke.A <> 0) and (Pen.AggLineWidth > 0) then Rasterize(@m_strokeTransform, False);
    Exit;
  end;
  Alpha := Max(Fill.A, Stroke.A);
  if Alpha = 0 then Exit;
  Data := TMemoryStream.Create;
  try
    Emit(MatrixCommand(AggTransformations));
    if Alpha < 255 then begin
      Include(PDF.Alphas, Alpha);
      Emit('/A' + IntToStr(Alpha) + ' gs'#10);
    end;
    if Fill.A <> 0 then Emit(RGB(Fill) + ' rg'#10);
    if Stroke.A <> 0 then Emit(RGB(Stroke) + ' RG ' + Num(Pen.AggLineWidth) + ' w'#10);
    Path.m_path.rewind(0);
    repeat
      Op := Path.m_path.vertex(@X, @Y);
      case Op of
        path_cmd_stop: Break;
        path_cmd_move_to: Emit(Coords + 'm'#10);
        path_cmd_line_to: Emit(Coords + 'l'#10);
        path_cmd_curve4: begin
          Emit(Coords);
          Path.m_path.vertex(@X, @Y);
          Emit(Coords);
          Path.m_path.vertex(@X, @Y);
          Emit(Coords + 'c'#10);
        end;
      else
        if is_close(Op) then Emit('h'#10)
        else raise EConvertError.Create('Unsupported PDF path command.');
      end;
    until False;
    if Fill.A = 0 then Emit('S'#10)
    else if Stroke.A = 0 then Emit('f'#10)
    else Emit('B'#10);
    Emit('Q'#10);
    Data.Position := 0;
    PDF.Pages[0].AddObject(TPDFMemoryStream.Create(PDF, Data));
  finally
    Data.Free;
  end;
end;

procedure TBoardCanvas.EmbedImage(Img: TAggFPImage; X, Y, W, H: Double);
var
  Picture: TPDFImageItem;
  Page: TPDFPage;
begin
  Picture := PDF.Images.AddImageItem;
  Picture.Image := Img;
  Picture.OwnsImage := False;
  Picture.CreateStreamedData([isoCompressed, isoTransparent]);
  Picture.DetachImage;
  Page := PDF.Pages[0];
  Page.AddObject(TPDFFreeFormString.Create(PDF, MatrixCommand(AggTransformations)));
  // PDF images run bottom to top. The page is already in top-down millimetres.
  Page.AddObject(PDF.CreateImage(X, Y + H, W, -H, Picture.Index));
  Page.PopGraphicsStack;
end;

function Ink(const S: string; Opacity: Double): TAggColor;
var
  RGB: Integer;
begin
  if S = 'none' then
    Result.Construct(0, 0, 0, 0)
  else begin
    RGB := StrToInt('$' + Copy(S, 2, 6));
    // Assign RGBA directly. AggPas 2.4 rgba8.Construct exchanges red and blue.
    Result.R := RGB shr 16;
    Result.G := RGB shr 8 and 255;
    Result.B := RGB and 255;
    Result.A := Round(255 * Opacity);
  end;
end;

procedure SetMatrix(C: TBoardCanvas; const M: TSBMatrix);
var
  T: TAggTransformations;
begin
  T.affineMatrix[0] := M.A; T.affineMatrix[1] := M.B;
  T.affineMatrix[2] := M.C; T.affineMatrix[3] := M.D;
  T.affineMatrix[4] := M.TX; T.affineMatrix[5] := M.TY;
  C.AggTransformations := T;
end;

// Cull before decoding pictures or allocating masks. Each projected half
// extent is the sum of the two transformed axis contributions.
function Visible(C: TBoardCanvas; X, Y, W, H: Double): Boolean;
var
  DX, DY: Double;
begin
  if C.PDF <> nil then Exit(True);
  X := X + W/2;
  Y := Y + H/2;
  C.AggWorldToScreen(@X, @Y);
  with C.AggTransformations do begin
    DX := (Abs(W * affineMatrix[0]) + Abs(H * affineMatrix[2])) / 2;
    DY := (Abs(W * affineMatrix[1]) + Abs(H * affineMatrix[3])) / 2;
  end;
  Result := (X + DX >= 0) and (Y + DY >= 0) and
    (X - DX < C.Image.Width) and (Y - DY < C.Image.Height);
end;

// Use the same affine image sampler for embedded pictures and LCL glyph masks.
procedure DrawRaster(C: TBoardCanvas; Source: TRasterImage; X, Y, W, H: Double;
  Alpha: Byte; Lettering: Boolean; Color: TAggColor);
var
  Src: TLazIntfImage;
  Img: TAggFPImage;
  Pixel: TFPColor;
  Data: PByte;
  I, J, Pad: Integer;
begin
  if (W <= 0) or (H <= 0) or (Alpha = 0) then Exit;
  Src := Source.CreateIntfImage;
  try
    Img := TAggFPImage.Create(0, 0);
    try
      Img.PixelFormat := afpimRGBA32;
      // Replicate border pixels for bilinear samples just outside the image.
      Pad := Ord(C.PDF = nil);
      Img.SetSize(Src.Width + 2 * Pad, Src.Height + 2 * Pad);
      Data := Img.Data;
      for J := -Pad to Src.Height - 1 + Pad do
        for I := -Pad to Src.Width - 1 + Pad do begin
          Pixel := Src.Colors[EnsureRange(I, 0, Src.Width - 1), EnsureRange(J, 0, Src.Height - 1)];
          if Lettering then begin
            Data[0] := Color.R; Data[1] := Color.G; Data[2] := Color.B;
            Data[3] := (Pixel.Red * Alpha + 32767) div 65535;
          end else begin
            Data[0] := Pixel.Red shr 8;
            Data[1] := Pixel.Green shr 8;
            Data[2] := Pixel.Blue shr 8;
            Data[3] := (Pixel.Alpha * Alpha + 32767) div 65535;
          end;
          Inc(Data, 4);
        end;
      if C.PDF <> nil then C.EmbedImage(Img, X, Y, W, H)
      else C.AggTransformImage(Img, 1, 1, Src.Width + 1, Src.Height + 1, X, Y, X + W, Y + H);
    finally
      Img.Free;
    end;
  finally
    Src.Free;
  end;
end;

// Host font names and UTF-8 are resolved by the local widgetset. Render one
// line at a time so a tall multi-line label cannot allocate a page-sized mask.
function Letter(C: TBoardCanvas; Item: TJSONObject; Em: Integer;
  Color: TAggColor): TPoint;
var
  Lines: TStringList;
  B: TBitmap;
  X, Y, Units: Double;
  I, W, H, Widest: Integer;
begin
  X := Item.Arrays['points'].Arrays[0].Floats[0];
  Y := Item.Arrays['points'].Arrays[0].Floats[1];
  Lines := TStringList.Create;
  B := TBitmap.Create;
  try
    Lines.Text := Item.Strings['text'];
    B.SetSize(1, 1);
    B.Canvas.Font.Name := Item.Strings['font'];
    if Item.Get('bold', False) then B.Canvas.Font.Style := [fsBold];
    repeat
      B.Canvas.Font.Height := -Em;
      H := B.Canvas.TextHeight('Mg');
      Widest := 0;
      for I := 0 to Lines.Count - 1 do
        Widest := Max(Widest, B.Canvas.TextWidth(Lines[I]));
      if (C = nil) or (Widest <= 16384) or (Em = 1) then Break;
      Em := Max(1, Em div 2);
    until False;
    Units := Item.Floats['size'] * MMPerPoint / Em;
    Result := Point(Round(Widest * Units * 100), Round(H * Lines.Count * Units * 100));
    if (C = nil) or (Color.A = 0) then Exit;
    for I := 0 to Lines.Count - 1 do begin
      W := B.Canvas.TextWidth(Lines[I]);
      if (W = 0) or not Visible(C, X, Y + I * H * Units, W * Units, H * Units) then Continue;
      B.SetSize(W, H);
      B.Canvas.Brush.Color := clBlack;
      B.Canvas.FillRect(0, 0, W, H);
      B.Canvas.Font.Color := clWhite;
      B.Canvas.TextOut(0, 0, Lines[I]);
      DrawRaster(C, B, X, Y + I * H * Units, W * Units, H * Units, Color.A, True, Color);
    end;
  finally
    B.Free;
    Lines.Free;
  end;
end;

function LabelSize(Item: TJSONObject): TPoint;
begin
  Result := Letter(nil, Item, 96, Ink('none', 0));
end;

procedure DrawItem(C: TBoardCanvas; Item: TJSONObject; const Parent: TSBMatrix;
  Opacity: Double);
var
  M: TSBMatrix;
  Kind: string;
  Points: TJSONArray;
  Pic: TPicture;
  I: Integer;
  X, Y, U, V, Scale: Double;
  Fill: TAggColor;
begin
  M := Compose(Parent, MatrixOf(Item));
  Opacity := Opacity * Item.Get('opacity', 1.0);
  if Opacity <= 0 then Exit;
  Kind := Item.Strings['kind'];
  if Kind = 'group' then begin
    Points := Item.Arrays['items'];
    for I := 0 to Points.Count - 1 do DrawItem(C, Points.Objects[I], M, Opacity);
    Exit;
  end;

  SetMatrix(C, M);
  Fill := Ink(Item.Get('fill', 'none'), Opacity);
  if Kind = 'text' then begin
    Scale := Max(Hypot(M.A, M.B), Hypot(M.C, M.D));
    if C.PDF <> nil then Scale := Scale * DPI / 25.4;
    Letter(C, Item, Ceil(EnsureRange(2 * Scale * Item.Floats['size'] * MMPerPoint,
      32.0, 384.0)), Fill);
    Exit;
  end;
  Points := Item.Arrays['points'];
  X := Points.Arrays[0].Floats[0]; Y := Points.Arrays[0].Floats[1];
  U := Points.Arrays[1].Floats[0]; V := Points.Arrays[1].Floats[1];
  if Kind = 'image' then begin
    if not Visible(C, X, Y, U-X, V-Y) then Exit;
    Pic := DecodePicture(Item.Strings['data']);
    try
      DrawRaster(C, Pic.Graphic as TRasterImage, Min(X,U), Min(Y,V), Abs(U-X),
        Abs(V-Y), Round(255 * Opacity), False, Fill);
    finally
      Pic.Free;
    end;
    Exit;
  end;

  C.Pen.AggColor := Ink(Item.Get('stroke', '#233d43'), Opacity);
  C.Pen.AggLineWidth := Item.Get('width', 0.3);
  C.Brush.AggColor := Fill;
  C.AggResetPath;
  if Kind = 'rect' then begin
    C.AggMoveTo(X, Y);
    C.AggLineTo(U, Y);
    C.AggLineTo(U, V);
    C.AggLineTo(X, V);
    C.AggClosePolygon;
  end else if Kind = 'ellipse' then
    C.AggAddEllipse((X+U)/2, (Y+V)/2, Abs(U-X)/2, Abs(V-Y)/2, AGG_CCW)
  else begin
    C.AggMoveTo(X, Y);
    if Kind = 'curve' then begin
      // Interior control points for the equivalent cubic Bézier.
      C.AggCubicCurveTo((X+2*U)/3, (Y+2*V)/3,
        (Points.Arrays[2].Floats[0]+2*U)/3, (Points.Arrays[2].Floats[1]+2*V)/3,
        Points.Arrays[2].Floats[0], Points.Arrays[2].Floats[1]);
    end else
      for I := 1 to Points.Count - 1 do
        C.AggLineTo(Points.Arrays[I].Floats[0], Points.Arrays[I].Floats[1]);
    if Kind = 'polygon' then C.AggClosePolygon;
  end;
  if (Kind = 'line') or (Kind = 'curve') then C.FinishPath(AGG_StrokeOnly)
  else C.FinishPath;
end;

procedure DrawTrack(C: TBoardCanvas; Doc: TJSONObject; const View: TSBMatrix);
var
  Placement, Paths, Path, P: TJSONArray;
  Layer, I, J: Integer;
  X, Y, Scale: Double;
  Diagram, ReverseRail: Boolean;
begin
  SetMatrix(C, View);
  Placement := Doc.Arrays['placement'];
  Scale := Placement.Floats[2] / 100;
  Diagram := Doc.Objects['track'].Get('diagram',False);
  Paths := Doc.Objects['track'].Arrays['sleepers'];
  for Layer := 0 to 2 do begin
    if Layer = 2 then Paths := Doc.Objects['track'].Arrays['rails'];
    C.AggResetPath;
    for I := 0 to Paths.Count - 1 do begin
      Path := Paths.Arrays[I];
      if ((Layer = 0) and (Path.Count = 2)) or
         ((Layer = 1) and (Path.Count > 2)) then Continue;
      // Follow one stock rail out and the opposite rail back.
      ReverseRail := Diagram and Odd(I);
      for J := 0 to Path.Count - 1 do begin
        if ReverseRail then P := Path.Arrays[Path.Count-1-J] else P := Path.Arrays[J];
        X := Placement.Floats[0] + P.Floats[0] * Scale;
        Y := Placement.Floats[1] - P.Floats[1] * Scale;
        if (J = 0) and not ReverseRail then C.AggMoveTo(X,Y) else C.AggLineTo(X,Y);
      end;
      if (Layer = 0) or ReverseRail then C.AggClosePolygon;
      if ReverseRail then begin
        // Fill each template separately so opposite windings cannot cancel.
        C.Brush.AggColor := Ink('#26383d', 1);
        C.FinishPath(AGG_FillOnly);
        C.AggResetPath;
      end;
    end;
    case Layer of
      0: begin
        C.Brush.AggColor := Ink('#cabcaa', 1);
        C.FinishPath(AGG_FillOnly);
      end;
      1: begin
        C.Pen.AggLineWidth := 0.16;
        C.Pen.AggColor := Ink('#b7a999', 1);
        C.FinishPath(AGG_StrokeOnly);
      end;
      2: if not Diagram then begin
        C.Pen.AggLineWidth := 0.24;
        C.Pen.AggColor := Ink('#26383d', 1);
        C.FinishPath(AGG_StrokeOnly);
      end;
    end;
  end;
end;

// AggPas uses RGBA. The usual 24-bit LCL framebuffer is BGR or BGRX.
// Convert one scanline at a time and leave other formats to LCL.
procedure CopyFrame(Frame, RGBA: TLazIntfImage; ToAgg: Boolean);
var
  X, Y, Step: Integer;
  A, B: PByte;
begin
  with Frame.DataDescription do begin
    if (Width <> RGBA.Width) or (Height <> RGBA.Height) or
      (Format <> ricfRGBA) or (Depth <> 24) or (ByteOrder <> riboLSBFirst) or
      not (BitsPerPixel in [24,32]) or (RedShift <> 16) or (GreenShift <> 8) or
      (BlueShift <> 0) or (RedPrec <> 8) or (GreenPrec <> 8) or (BluePrec <> 8) then begin
      if ToAgg then RGBA.CopyPixels(Frame) else Frame.CopyPixels(RGBA);
      Exit;
    end;
    Step := BitsPerPixel div 8;
  end;
  for Y := 0 to Frame.Height - 1 do begin
    A := RGBA.GetDataLineStart(Y);
    B := Frame.GetDataLineStart(Y);
    for X := 0 to Frame.Width - 1 do begin
      if ToAgg then begin
        A[0] := B[2]; A[1] := B[1]; A[2] := B[0]; A[3] := 255;
      end else begin
        B[2] := A[0]; B[1] := A[1]; B[0] := A[2];
      end;
      Inc(A, 4); Inc(B, Step);
    end;
  end;
end;

procedure Render(C: TBoardCanvas; Doc: TJSONObject; W, H: Integer;
  const View: TSBMatrix; Backdrop: TLazIntfImage = nil);
var
  Items: TJSONArray;
  I: Integer;
  Behind: Boolean;
  Paper: TAggColor;
begin
  if Doc.Find('paper')=nil then Paper := Ink('#ffffff',1)
  else Paper := Ink(Doc.Objects['paper'].Strings['colour'],1);
  if C.PDF = nil then begin
    C.Image.PixelFormat := afpimRGBA32;
    C.Image.SetSize(W,H);
    if Backdrop = nil then C.AggClearAll(Paper)
    else CopyFrame(Backdrop, C.Image.IntfImg, True);
    C.AggSetClipBox(0, 0, W, H);
    C.AggImageFilter := AGG_Bilinear;
    C.AggImageResample := AGG_ResampleOnZoomOut;
  end else if (Paper.R<>255) or (Paper.G<>255) or (Paper.B<>255) then
    C.PDF.Pages[0].AddObject(TPDFFreeFormString.Create(C.PDF,'q '+Num(Paper.R/255)+' '+
      Num(Paper.G/255)+' '+Num(Paper.B/255)+' rg 0 0 '+Num(W*MMPerPoint)+
      ' '+Num(H*MMPerPoint)+' re f Q'#10));
  Items := Doc.Arrays['items'];
  for Behind := True downto False do begin
    if (Backdrop = nil) and not Behind and not Doc.Nulls['track'] then DrawTrack(C, Doc, View);
    for I := 0 to Items.Count - 1 do
      if Items.Objects[I].Get('behind', False) = Behind then
        DrawItem(C, Items.Objects[I], View, 1);
  end;
end;

procedure PaintView(Doc: TJSONObject; Target: TCanvas; View: TSBMatrix; ArtworkOnly: Boolean);
var
  R: TRect;
  X, Y: Double;
  Pixels: TLazIntfImage;
  C: TBoardCanvas;
  B: TBitmap;
begin
  // Intersect in floating point before rounding. At trackpad zoom the sheet
  // can be much larger than both the viewport and a TRect.
  R := Target.ClipRect;
  X := View.TX + Doc.Arrays['page'].Floats[0] * View.A;
  Y := View.TY + Doc.Arrays['page'].Floats[1] * View.D;
  if (Max(X, View.TX) <= R.Left) or (Min(X, View.TX) >= R.Right) or
     (Max(Y, View.TY) <= R.Top) or (Min(Y, View.TY) >= R.Bottom) then Exit;
  R.Left := Floor(Max(R.Left, Min(X, View.TX)));
  R.Top := Floor(Max(R.Top, Min(Y, View.TY)));
  R.Right := Ceil(Min(R.Right, Max(X, View.TX)));
  R.Bottom := Ceil(Min(R.Bottom, Max(Y, View.TY)));
  if IsRectEmpty(R) then Exit;
  View.TX := View.TX - R.Left;
  View.TY := View.TY - R.Top;
  C := TBoardCanvas.Create;
  B := TBitmap.Create;
  try
    if ArtworkOnly then begin
      // Preserve local grid, colours and shapes under translucent artwork.
      B.PixelFormat := pf24bit;
      B.SetSize(R.Width, R.Height);
      B.Canvas.CopyRect(Types.Rect(0, 0, R.Width, R.Height), Target, R);
      Pixels := B.CreateIntfImage;
    end else
      Pixels := TLazIntfImage.Create(R.Width, R.Height, [riqfRGB]);
    try
      if ArtworkOnly then Render(C, Doc, R.Width, R.Height, View, Pixels)
      else Render(C, Doc, R.Width, R.Height, View);
      CopyFrame(Pixels, C.Image.IntfImg, False);
      B.LoadFromIntfImage(Pixels);
    finally
      Pixels.Free;
    end;
    Target.Draw(R.Left, R.Top, B);
  finally
    B.Free;
    C.Free;
  end;
end;

procedure PaintDrawing(Doc: TJSONObject; Target: TCanvas; Left, Top, DotsPerMM: Double);
var
  View: TSBMatrix;
begin
  View := IdentityMatrix;
  View.A := DotsPerMM; View.D := DotsPerMM;
  View.TX := Left; View.TY := Top;
  PaintView(Doc, Target, View, False);
end;

procedure PaintTrackpadArtwork(Doc: TJSONObject; Target: TCanvas;
  OriginX, OriginY, PixelsPerMMX, PixelsPerMMY: Double);
var
  P: TJSONArray;
  View: TSBMatrix;
begin
  if (Doc = nil) or (Target = nil) or (PixelsPerMMX = 0) or (PixelsPerMMY = 0)
     or (Doc.Arrays['items'].Count = 0) then Exit;
  // Undo the drawing's paper scale and downward Y axis before applying the
  // live model-to-device projection. Never draw the captured track here.
  P := Doc.Arrays['placement'];
  View := IdentityMatrix;
  View.A := PixelsPerMMX / P.Floats[2];
  View.D := -PixelsPerMMY / P.Floats[2];
  View.TX := OriginX - P.Floats[0] * View.A;
  View.TY := OriginY - P.Floats[1] * View.D;
  PaintView(Doc, Target, View, True);
end;

type
  TPagePNG = class(TFPWriterPNG)
  protected
    procedure WriteIHDR; override;
  end;

// FPC 3.2.2 omits PNG resolution. Include physical pixels per metre for print.
procedure TPagePNG.WriteIHDR;
var
  Block: packed record
    Kind: array[0..3] of Char;
    X, Y: LongWord;
    Units: Byte;
  end;
  N: LongWord;
begin
  inherited;
  Block.Kind := 'pHYs';
  Block.X := NtoBE(LongWord(Round(DPI * 1000 / 25.4)));
  Block.Y := Block.X;
  Block.Units := 1;
  N := NtoBE(LongWord(9));
  TheStream.WriteBuffer(N, SizeOf(N));
  TheStream.WriteBuffer(Block, SizeOf(Block));
  N := NtoBE(CalculateCRC(Block, SizeOf(Block)));
  TheStream.WriteBuffer(N, SizeOf(N));
end;

procedure WritePDF(OutFile: TStream; Doc: TJSONObject; C: TBoardCanvas; W, H: Double);
const
  Version = '%PDF-1.4';
var
  PDF: TBoardPDF;
  Page: TPDFPage;
  Paper: TPDFPaper;
begin
  PDF := TBoardPDF.Create(nil);
  try
    PDF.Options := [poCompressImages, poUseImageTransparency];
    PDF.Infos.Producer := 'Sketchboard (fpPDF)';
    PDF.Infos.CreationDate := Now;
    PDF.StartDocument;
    Page := PDF.Pages.AddPage;
    PDF.Sections.AddSection.AddPage(Page);
    Paper := Default(TPDFPaper);
    Paper.W := Round(W / MMPerPoint);
    Paper.H := Round(H / MMPerPoint);
    Page.Paper := Paper;
    Page.PaperType := ptCustom;
    Page.AddObject(TPDFFreeFormString.Create(PDF, Num(1/MMPerPoint) + ' 0 0 ' +
      Num(-1/MMPerPoint) + ' 0 ' + IntToStr(Paper.H) + ' cm 1 J 1 j'#10));
    C.PDF := PDF;
    // Fill the rounded page in full. Artwork keeps its original millimetre scale.
    Render(C, Doc, Paper.W, Paper.H, IdentityMatrix);
    PDF.SaveToStream(OutFile);
    // fpPDF 3.2.2 hardcodes 1.3 even with soft masks. A same-length header
    // declares the required PDF level without changing any object offsets.
    if PDF_VERSION = '%PDF-1.3' then begin
      OutFile.Position := 0;
      OutFile.WriteBuffer(Version[1], Length(Version));
    end;
  finally
    C.PDF := nil;
    PDF.Free;
  end;
end;

procedure ExportDrawing(Doc: TJSONObject; const FileName: string);
const
  Scale = DPI / 25.4;
var
  Ext: string;
  W, H: Double;
  C: TBoardCanvas;
  Writer: TPagePNG;
  Data: TMemoryStream;
  View: TSBMatrix;
begin
  Ext := LowerCase(ExtractFileExt(FileName));
  if (Ext <> '.pdf') and (Ext <> '.png') then
    raise EConvertError.Create('Choose a .png or .pdf export file.');
  ValidateDrawing(Doc);
  W := Doc.Arrays['page'].Floats[0];
  H := Doc.Arrays['page'].Floats[1];
  if (Ext='.png') and (Int64(Ceil(W*Scale))*Ceil(H*Scale)>64000000) then
    raise EConvertError.Create('PNG exceeds 64 megapixels at 300 dpi. Use PDF or a smaller page.');
  C := TBoardCanvas.Create;
  Data := TMemoryStream.Create;
  try
    if Ext = '.pdf' then
      WritePDF(Data, Doc, C, W, H)
    else begin
      View := IdentityMatrix;
      View.A := Scale; View.D := Scale;
      Render(C, Doc, Ceil(W * Scale), Ceil(H * Scale), View);
      Writer := TPagePNG.Create;
      try
        Writer.WordSized := False;
        C.Image.SaveToStream(Data, Writer);
      finally
        Writer.Free;
      end;
    end;
    AtomicWrite(FileName, Data);
  finally
    Data.Free;
    C.Free;
  end;
end;

end.
