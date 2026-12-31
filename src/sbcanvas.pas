// SPDX-License-Identifier: GPL-3.0-or-later
unit sbcanvas;
{$mode objfpc}{$H+}{$B-}

interface

uses Classes, SysUtils, Types, Graphics, Controls, fpjson, sbmodel, sbassets;

type
  TTool = (stSelect, stPan, stLine, stCurve, stRect, stEllipse, stPolygon, stText);
  TOperation = (opDuplicate, opDelete, opFront, opBack, opGroup, opUngroup);
  TDrawStyle = (dsPlain,dsMeadow,dsPasture,dsField,dsYard,dsPlatform,dsWater,
    dsRoad,dsHedge,dsLeader,dsTitle,dsLabel,dsNote);
  TGesture = (gsNone, gsPan, gsDraw, gsMove, gsResize, gsRotate);
  TLabelPrompt = function(var Value: string): Boolean of object;

  TSketchCanvas = class(TCustomControl)
  private
    FDoc: TJSONObject;
    FStamp: TJSONObject;
    FKind: TScenery;
    FStyle: TDrawStyle;
    FRevision: QWord;
    FBuffer: TBitmap;
    FDirty, FPreview: Boolean;
    FSaved: string;
    FUndo, FRedo: TStringList;
    FSelected: TFPList;
    FTool: TTool;
    FGesture: TGesture;
    FZoom: Double;
    FPan, FOrigin, FLast: TPoint;
    FAnchor, FHandle: TPointF;
    FPoints: TJSONArray;
    FChange: TNotifyEvent;
    FEditLabel: TLabelPrompt;
    function GetPlacing: Boolean;
    function SceneryCentre(P: TPoint; out Q: TPointF): Boolean;
    function DrawingScale: Double;
    function GetItems: TJSONArray;
    function GetModified: Boolean;
    function GetSelection: TJSONObject;
    function GetCount: Integer;
    function View: TSBMatrix;
    function ToPage(P: TPoint): TPointF;
    function Snapped(P: TPointF): TPointF;
    procedure PaintGuides(const M: TSBMatrix);
    function Hit(P: TPointF): TJSONObject;
    function DragMatrix: TSBMatrix;
    procedure Push(Stack: TStringList);
    procedure Remember;
    procedure Changed(RepaintPage: Boolean = True);
    procedure CancelGesture;
    procedure FinishShape;
    procedure Add(Obj: TJSONObject);
    procedure SetPreview(Value: Boolean);
  protected
    procedure Paint; override;
    procedure MouseDown(Button: TMouseButton; Shift: TShiftState; X,Y: Integer); override;
    procedure MouseMove(Shift: TShiftState; X,Y: Integer); override;
    procedure MouseLeave; override;
    procedure MouseUp(Button: TMouseButton; Shift: TShiftState; X,Y: Integer); override;
    procedure DblClick; override;
    procedure KeyDown(var Key: Word; Shift: TShiftState); override;
    function DoMouseWheel(Shift: TShiftState; WheelDelta: Integer; MousePos: TPoint): Boolean; override;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
    procedure Replace(NewDoc: TJSONObject);
    procedure MarkSaved;
    procedure UpdateTrack(Track: TJSONObject);
    procedure Choose(Value: TTool);
    procedure SelectAll;
    procedure ClearSelection;
    procedure Fit;
    procedure Reframe(W,H: Double; Paper: TJSONObject = nil);
    procedure ZoomBy(Factor: Double; Centre: TPoint);
    procedure Undo(Redo: Boolean = False);
    procedure Operate(Op: TOperation);
    procedure Transform(const M: TSBMatrix);
    procedure Rotate(Degrees: Double);
    procedure SetValue(const Key: string; Value: TJSONData);
    procedure SetFontInfo(const Family: string; Size: Integer; Bold: Boolean);
    procedure EditLettering(Sender: TObject);
    procedure PlacePicture(const FileName: string);
    procedure PickScenery(Kind: TScenery);
    procedure HoverScenery(P: TPoint);
    procedure DropScenery(P: TPoint);
    property Placing: Boolean read GetPlacing;
    property DrawStyle: TDrawStyle read FStyle write FStyle;
    function SelectionBounds: TRectF;
    function CanGroup: Boolean;
    property Doc: TJSONObject read FDoc;
    property Revision: QWord read FRevision;
    property Items: TJSONArray read GetItems;
    property Selected: TJSONObject read GetSelection;
    property SelectionCount: Integer read GetCount;
    property Modified: Boolean read GetModified;
    property Tool: TTool read FTool;
    property Zoom: Double read FZoom;
    property Preview: Boolean read FPreview write SetPreview;
    property OnChange: TNotifyEvent read FChange write FChange;
    property OnEditLabel: TLabelPrompt read FEditLabel write FEditLabel;
    property UndoStack: TStringList read FUndo;
    property RedoStack: TStringList read FRedo;
  end;

const
  StyleInk: array[TDrawStyle] of string = ('#233d43','#edf1df','#d8e6cb','#f2e9c8',
    '#e3d6bc','#ccb799','#bedfe6','#fff5de','#8ca77a','#174348','#143e40','#164247','#4b6962');

implementation

uses Math, LCLType, sbpaint;

const
  Kinds: array[TTool] of string = ('select','pan','line','curve','rect','ellipse','polygon','text');
  Accent = $00777B00;

function XY(X,Y: Double): TPointF;
begin
  Result.X := X;
  Result.Y := Y;
end;

function Pair(P: TPointF): TJSONArray;
begin
  Result := TJSONArray.Create([P.X,P.Y]);
end;

function Pt(A: TJSONArray; I: Integer): TPointF;
begin
  Result := XY(A.Arrays[I].Floats[0], A.Arrays[I].Floats[1]);
end;

function Map(const M: TSBMatrix; P: TPointF): TPointF;
begin
  Result := XY(M.A*P.X + M.C*P.Y + M.TX, M.B*P.X + M.D*P.Y + M.TY);
end;

function Pixel(const M: TSBMatrix; P: TPointF): TPoint;
var Q: TPointF;
begin
  Q := Map(M,P);
  Result := Point(Round(EnsureRange(Q.X,-1e8,1e8)),Round(EnsureRange(Q.Y,-1e8,1e8)));
end;

function OffsetBy(X,Y: Double): TSBMatrix;
begin
  Result := IdentityMatrix;
  Result.TX := X;
  Result.TY := Y;
end;

function Pivot(Anchor: TPointF; Angle,SX,SY: Double): TSBMatrix;
begin
  Result.A := Cos(Angle)*SX;
  Result.B := Sin(Angle)*SX;
  Result.C := -Sin(Angle)*SY;
  Result.D := Cos(Angle)*SY;
  Result.TX := Anchor.X - Result.A*Anchor.X - Result.C*Anchor.Y;
  Result.TY := Anchor.Y - Result.B*Anchor.X - Result.D*Anchor.Y;
end;

function Corner(const R: TRectF; I: Integer): TPointF;
begin
  case I of
    0: Result := R.TopLeft;
    1: Result := XY(R.Right,R.Top);
    2: Result := R.BottomRight;
    3: Result := XY(R.Left,R.Bottom);
    else Result := (R.TopLeft + R.BottomRight)*0.5;
  end;
end;

function EmptyBox: TRectF;
begin
  Result.TopLeft := XY(1e30,1e30);
  Result.BottomRight := XY(-1e30,-1e30);
end;

procedure IncludePoint(var R: TRectF; P: TPointF);
begin
  R.Left := Min(R.Left,P.X);
  R.Top := Min(R.Top,P.Y);
  R.Right := Max(R.Right,P.X);
  R.Bottom := Max(R.Bottom,P.Y);
end;

function CurveAt(A,B,C: TPointF; T: Single): TPointF;
begin
  Result := A*Sqr(1-T) + B*(2*T*(1-T)) + C*Sqr(T);
end;

procedure IncludeItem(var Bounds: TRectF; Obj: TJSONObject; const Outer: TSBMatrix);
var
  M: TSBMatrix;
  K: string;
  List: TJSONArray;
  I: Integer;
  R: TRectF;
  WH: TPoint;
begin
  M := Compose(Outer,MatrixOf(Obj));
  K := Obj.Strings['kind'];
  if K='group' then begin
    List := Obj.Arrays['items'];
    for I:=0 to List.Count-1 do IncludeItem(Bounds,List.Objects[I],M);
    Exit;
  end;
  List := Obj.Arrays['points'];
  if K='curve' then begin
    for I:=0 to 32 do IncludePoint(Bounds,Map(M,CurveAt(Pt(List,0),Pt(List,1),Pt(List,2),I/32)));
  end else if (K='polygon') or (K='line') then begin
    for I:=0 to List.Count-1 do IncludePoint(Bounds,Map(M,Pt(List,I)));
  end else begin
    R.TopLeft := Pt(List,0);
    if K='text' then begin
      WH := LabelSize(Obj);
      R.BottomRight := R.TopLeft + XY(WH.X/100,WH.Y/100);
    end else R.BottomRight := Pt(List,1);
    for I:=0 to 3 do IncludePoint(Bounds,Map(M,Corner(R,I)));
  end;
end;

function NearSegment(P,A,B: TPointF; Tolerance: Double): Boolean;
var D: TPointF; T: Double;
begin
  D := B-A;
  T := EnsureRange(((P-A)*D) / Max(1e-12,D*D),0.0,1.0);
  Result := P.Distance(A+D*Single(T)) <= Tolerance;
end;

function NearEllipse(P,U,V: TPointF; Tol: Double): Boolean;
  // Subdivide only arcs close to the click. For an affine image of a unit
  // circle, the midpoint gap bounds the distance between arc and chord.
  function NearArc(A,B: TPointF; HalfAngle: Double): Boolean;
  var Mid,Chord: TPointF; Gap: Double;
  begin
    Chord := (A+B)*0.5;
    Mid := Chord*Single(1/Cos(HalfAngle));
    Gap := Mid.Distance(Chord);
    if not NearSegment(P,A,B,Tol+Gap) then Exit(False);
    if Gap<=Tol*0.001 then Exit(True);
    Result := NearArc(A,Mid,HalfAngle/2) or NearArc(Mid,B,HalfAngle/2);
  end;
begin
  Result := NearArc(U,V,Pi/4) or NearArc(V,U*(-1),Pi/4) or
            NearArc(U*(-1),V*(-1),Pi/4) or NearArc(V*(-1),U,Pi/4);
end;

function Matches(Obj: TJSONObject; Page: TPointF; LocalX,LocalY,Tol: Double;
  const Outer: TSBMatrix): Boolean;
var
  K: string;
  Local,M: TSBMatrix;
  A: TJSONArray;
  P,V,W,Q: TPointF;
  I: Integer;
  DX,DY,D,Stroke,RX,RY: Double;
  R: TRectF;
  Filled: Boolean;

  function NearEdge(StartPt,EndPt: TPointF): Boolean;
  begin
    // The selection margin is in page units, the pen width in object units.
    Result := NearSegment(Page,Map(M,StartPt),Map(M,EndPt),Tol) or
              ((Stroke>0) and NearSegment(P,StartPt,EndPt,Stroke));
  end;

begin
  // Invert one level at a time. A valid product can lose its determinant to rounding.
  Local := MatrixOf(Obj);
  CheckTransform(Local);
  D := Local.A*Local.D-Local.B*Local.C;
  DX := LocalX-Local.TX;
  DY := LocalY-Local.TY;
  LocalX := (Local.D*DX-Local.C*DY)/D;
  LocalY := (Local.A*DY-Local.B*DX)/D;
  M := Compose(Outer,Local);
  K := Obj.Strings['kind'];
  if K='group' then begin
    A := Obj.Arrays['items'];
    for I:=A.Count-1 downto 0 do
      if Matches(A.Objects[I],Page,LocalX,LocalY,Tol,M) then Exit(True);
    Exit(False);
  end;
  P := XY(LocalX,LocalY);
  A := Obj.Arrays['points'];
  V := Pt(A,0);
  if K='text' then begin
    with LabelSize(Obj) do
      Result := InRange(P.X,V.X,V.X+X/100) and InRange(P.Y,V.Y,V.Y+Y/100);
    Exit;
  end;
  if (K='image') or (Obj.Get('stroke','')='none') then Stroke := 0
  else Stroke := Obj.Get('width',0.3)/2;
  W := Pt(A,1);
  if K='line' then Exit(NearEdge(V,W));
  if K='curve' then begin
    for I:=1 to 32 do begin
      Q := CurveAt(Pt(A,0),W,Pt(A,2),I/32);
      if NearEdge(V,Q) then Exit(True);
      V := Q;
    end;
    Exit(False);
  end;
  Filled := (K='image') or (Obj.Get('fill','none')<>'none');
  if K='polygon' then begin
    Result := False;
    V := Pt(A,A.Count-1);
    for I:=0 to A.Count-1 do begin
      W := Pt(A,I);
      if NearEdge(V,W) then Exit(True);
      if Filled and ((V.Y>P.Y)<>(W.Y>P.Y)) and
         (P.X<V.X+(W.X-V.X)*(P.Y-V.Y)/(W.Y-V.Y)) then Result := not Result;
      V := W;
    end;
    Exit;
  end;
  R := EmptyBox;
  IncludePoint(R,V);
  IncludePoint(R,W);
  if K='ellipse' then begin
    RX := R.Width/2;
    RY := R.Height/2;
    if (RX=0) or (RY=0) then Exit(NearEdge(V,W));
    Q := Corner(R,4);
    if Filled and (Hypot((P.X-Q.X)/RX,(P.Y-Q.Y)/RY)<=1) then Exit(True);
    Exit(NearEllipse(Page-Map(M,Q),XY(M.A*RX,M.B*RX),XY(M.C*RY,M.D*RY),Tol) or
         ((Stroke>0) and NearEllipse(P-Q,XY(RX,0),XY(0,RY),Stroke)));
  end;
  if Filled and InRange(P.X,R.Left,R.Right) and InRange(P.Y,R.Top,R.Bottom) then Exit(True);
  for I:=0 to 3 do
    if NearEdge(Corner(R,I),Corner(R,(I+1) mod 4)) then Exit(True);
  Result := False;
end;

constructor TSketchCanvas.Create(AOwner: TComponent);
begin
  inherited;
  ControlStyle := ControlStyle+[csOpaque,csDoubleClicks,csCaptureMouse];
  TabStop := True;
  FBuffer := TBitmap.Create;
  FSelected := TFPList.Create;
  FUndo := TStringList.Create;
  FRedo := TStringList.Create;
  FPoints := TJSONArray.Create;
  Replace(NewDrawing);
end;

destructor TSketchCanvas.Destroy;
begin
  FStamp.Free;
  FPoints.Free;
  FUndo.Free;
  FRedo.Free;
  FSelected.Free;
  FBuffer.Free;
  FDoc.Free;
  inherited;
end;

function TSketchCanvas.GetItems: TJSONArray;
begin
  Result := FDoc.Arrays['items'];
end;

function TSketchCanvas.GetSelection: TJSONObject;
begin
  if FSelected.Count=1 then Result := TJSONObject(FSelected[0]) else Result := nil;
end;

function TSketchCanvas.GetCount: Integer;
begin
  Result := FSelected.Count;
end;

function TSketchCanvas.GetModified: Boolean;
begin
  Result := FSaved<>FDoc.FormatJSON(AsCompressedJSON);
end;

procedure TSketchCanvas.Changed(RepaintPage: Boolean);
begin
  if RepaintPage then FDirty := True;
  Invalidate;
  if Assigned(FChange) then FChange(Self);
end;

procedure TSketchCanvas.MarkSaved;
begin
  FSaved := FDoc.FormatJSON(AsCompressedJSON);
  Changed(False);
end;

procedure TSketchCanvas.Replace(NewDoc: TJSONObject);
begin
  FDoc.Free;
  FDoc := NewDoc;
  Inc(FRevision);
  FSelected.Clear;
  FUndo.Clear;
  FRedo.Clear;
  CancelGesture;
  FTool := stSelect;
  FPreview := False;
  Cursor := crDefault;
  FSaved := FDoc.FormatJSON(AsCompressedJSON);
  Fit;
end;

procedure TSketchCanvas.Push(Stack: TStringList);
var I,J: Integer; Bytes: Int64;
begin
  Stack.Add(FDoc.FormatJSON(AsCompressedJSON));
  Bytes := 0;
  for I:=Stack.Count-1 downto 0 do begin
    Inc(Bytes,Length(Stack[I]));
    if (Stack.Count-I>80) or (Bytes>64*1024*1024) then begin
      for J:=0 to Min(I,Stack.Count-2) do Stack.Delete(0);
      Break;
    end;
  end;
end;

procedure TSketchCanvas.Remember;
begin
  Push(FUndo);
  Inc(FRevision);
  FRedo.Clear;
end;

procedure TSketchCanvas.Undo(Redo: Boolean);
var Source,Dest: TStringList; Previous: TJSONObject;
begin
  if FPreview then Exit;
  if Redo then begin Source:=FRedo; Dest:=FUndo; end
  else begin Source:=FUndo; Dest:=FRedo; end;
  if Source.Count=0 then Exit;
  Previous := ParseDrawing(Source[Source.Count-1]);
  Push(Dest);
  Source.Delete(Source.Count-1);
  FSelected.Clear;
  FDoc.Free;
  FDoc := Previous;
  Inc(FRevision);
  CancelGesture;
  FTool := stSelect;
  Cursor := crDefault;
  Changed;
end;

// Keep the live drawing and its selection intact until the complete edit fits.
type
  TDrawingEdit = class
  private
    FBoard: TSketchCanvas;
  public
    Doc: TJSONObject;
    Items: TJSONArray;
    Selection: TFPList;
    constructor Create(Board: TSketchCanvas; KeepSelection: Boolean = True);
    destructor Destroy; override;
    procedure Commit;
  end;

constructor TDrawingEdit.Create(Board: TSketchCanvas; KeepSelection: Boolean);
var I: Integer;
begin
  inherited Create;
  FBoard := Board;
  Doc := Board.Doc.Clone as TJSONObject;
  Items := Doc.Arrays['items'];
  Selection := TFPList.Create;
  if KeepSelection then
    for I:=0 to Board.SelectionCount-1 do
      Selection.Add(Items[Board.Items.IndexOf(TJSONData(Board.FSelected[I]))]);
end;

destructor TDrawingEdit.Destroy;
begin
  Selection.Free;
  Doc.Free;
  inherited;
end;

procedure TDrawingEdit.Commit;
begin
  CheckDrawingSize(Length(Doc.AsJSON));
  FBoard.Remember;
  FBoard.FSelected.Free;
  FBoard.FSelected := Selection;
  Selection := nil;
  FBoard.FDoc.Free;
  FBoard.FDoc := Doc;
  Doc := nil;
end;

procedure TSketchCanvas.UpdateTrack(Track: TJSONObject);
var Edit: TDrawingEdit;
begin
  if FPreview then Exit;
  Edit := TDrawingEdit.Create(Self,False);
  try
    RefreshTrack(Edit.Doc,Track);
    Edit.Commit;
  finally
    Edit.Free;
  end;
  CancelGesture;
  Changed;
end;

procedure TSketchCanvas.Reframe(W,H: Double; Paper: TJSONObject);
var
  R: TRectF;
  I,J,K: Integer;
  Lines,Line,Placement: TJSONArray;
  Track: TJSONObject;
  M: TSBMatrix;
  S,Factor,X,Y: Double;
  P: TPointF;
  Edit: TDrawingEdit;
begin
  if FPreview then Exit;
  CheckPage(W,H);
  if Paper<>nil then CheckPaper(Paper);
  R := EmptyBox;
  for I:=0 to Items.Count-1 do IncludeItem(R,Items.Objects[I],IdentityMatrix);
  Placement := Doc.Arrays['placement'];
  S := Placement.Floats[2];
  if not Doc.Nulls['track'] then begin
    Track := Doc.Objects['track'];
    for K:=0 to 1 do begin
      if K=0 then Lines := Track.Arrays['rails'] else Lines := Track.Arrays['sleepers'];
      for I:=0 to Lines.Count-1 do begin
        Line := Lines.Arrays[I];
        for J:=0 to Line.Count-1 do begin
          P := Pt(Line,J);
          IncludePoint(R,XY(Placement.Floats[0]+P.X*S/100,Placement.Floats[1]-P.Y*S/100));
        end;
      end;
    end;
  end;
  if (Paper<>nil) and (W=Doc.Arrays['page'].Floats[0]) and (H=Doc.Arrays['page'].Floats[1]) then
    R := EmptyBox;
  if R.Left<=R.Right then begin
    Factor := Min((W-20)/Max(1,R.Width),(H-20)/Max(1,R.Height));
    if not Doc.Nulls['track'] then Factor := Min(Factor,100/S);
    M := OffsetBy((W-Factor*(R.Left+R.Right))/2,(H-Factor*(R.Top+R.Bottom))/2);
    M.A := Factor;
    M.D := Factor;
    if not Doc.Nulls['track'] then begin
      X := Placement.Floats[0]*Factor+M.TX;
      Y := Placement.Floats[1]*Factor+M.TY;
      S := S*Factor;
      CheckPlacement(X,Y,S);
    end;
  end;
  Edit := TDrawingEdit.Create(Self);
  try
    Edit.Doc.Arrays['page'] := TJSONArray.Create([W,H]);
    if Paper<>nil then Edit.Doc.Objects['paper'] := Paper.Clone as TJSONObject;
    if R.Left<=R.Right then begin
      for I:=0 to Edit.Items.Count-1 do begin
        TransformItem(Edit.Items.Objects[I],M);
        CheckTransform(MatrixOf(Edit.Items.Objects[I]));
      end;
      if not Doc.Nulls['track'] then Edit.Doc.Arrays['placement'] := TJSONArray.Create([X,Y,S]);
    end;
    Edit.Commit;
  finally
    Edit.Free;
  end;
  Fit;
end;

function TSketchCanvas.SelectionBounds: TRectF;
var I: Integer;
begin
  Result := EmptyBox;
  for I:=0 to SelectionCount-1 do IncludeItem(Result,TJSONObject(FSelected[I]),IdentityMatrix);
end;

procedure TSketchCanvas.Transform(const M: TSBMatrix);
var Edit: TDrawingEdit; I: Integer; Obj: TJSONObject;
begin
  if FPreview or (SelectionCount=0) then Exit;
  Edit := TDrawingEdit.Create(Self);
  try
    for I:=0 to Edit.Selection.Count-1 do begin
      Obj := TJSONObject(Edit.Selection[I]);
      TransformItem(Obj,M);
      CheckTransform(MatrixOf(Obj));
    end;
    Edit.Commit;
  finally
    Edit.Free;
  end;
  Changed;
end;

procedure TSketchCanvas.Rotate(Degrees: Double);
begin
  Transform(Pivot(Corner(SelectionBounds,4),DegToRad(Degrees),1,1));
end;

procedure TSketchCanvas.SetValue(const Key: string; Value: TJSONData);
var Edit: TDrawingEdit; I: Integer;
begin
  Edit := nil;
  try
    if FPreview or (SelectionCount=0) then Exit;
    Edit := TDrawingEdit.Create(Self);
    for I:=0 to Edit.Selection.Count-1 do
      TJSONObject(Edit.Selection[I]).Elements[Key] := Value.Clone;
    Edit.Commit;
  finally
    Edit.Free;
    Value.Free;
  end;
  Changed;
end;

procedure TSketchCanvas.SetFontInfo(const Family: string; Size: Integer; Bold: Boolean);
var Edit: TDrawingEdit; Obj: TJSONObject;
begin
  if FPreview or (Selected=nil) or (Selected.Strings['kind']<>'text') then Exit;
  Edit := TDrawingEdit.Create(Self);
  try
    Obj := TJSONObject(Edit.Selection[0]);
    Obj.Strings['font'] := Family;
    Obj.Integers['size'] := EnsureRange(Size,1,400);
    Obj.Booleans['bold'] := Bold;
    Edit.Commit;
  finally
    Edit.Free;
  end;
  Changed;
end;

procedure TSketchCanvas.EditLettering(Sender: TObject);
var S: string;
begin
  if FPreview or (Selected=nil) or (Selected.Strings['kind']<>'text') or not Assigned(FEditLabel) then Exit;
  S := Selected.Strings['text'];
  if FEditLabel(S) and (S<>Selected.Strings['text']) then SetValue('text',TJSONString.Create(S));
  if CanFocus then SetFocus;
end;

procedure TSketchCanvas.SelectAll;
var I: Integer;
begin
  if FPreview then Exit;
  FSelected.Clear;
  for I:=0 to Items.Count-1 do FSelected.Add(Items[I]);
  Choose(stSelect);
end;

function TSketchCanvas.CanGroup: Boolean;
var I: Integer; Behind: Boolean;
begin
  if SelectionCount<2 then Exit(False);
  Behind := TJSONObject(FSelected[0]).Get('behind',False);
  for I:=1 to SelectionCount-1 do
    if TJSONObject(FSelected[I]).Get('behind',False)<>Behind then Exit(False);
  Result := True;
end;

procedure TSketchCanvas.Operate(Op: TOperation);
var
  I,Posn: Integer;
  Picked,Members: TJSONArray;
  Obj,Child: TJSONObject;
  Below: Boolean;
  Edit: TDrawingEdit;
  Total: TItemTotals;
begin
  if FPreview or (SelectionCount=0) or ((Op=opGroup) and not CanGroup) then Exit;
  if (Op=opUngroup) and ((Selected=nil) or (Selected.Strings['kind']<>'group')) then Exit;
  // Deletion must remain available even if the remaining drawing is too large.
  if Op=opDelete then begin
    Remember;
    for I:=Items.Count-1 downto 0 do
      if FSelected.IndexOf(Items[I])>=0 then Items.Delete(I);
    FSelected.Clear;
    Changed;
    Exit;
  end;
  Total := Default(TItemTotals);
  if Op=opDuplicate then
    for I:=0 to Items.Count-1 do CheckItem(Items.Objects[I],0,Total,icPictures);
  Edit := TDrawingEdit.Create(Self,False);
  Picked := nil;
  try
    Picked := TJSONArray.Create;
    Posn := Items.Count;
    for I:=Items.Count-1 downto 0 do
      if FSelected.IndexOf(Items[I])>=0 then begin
        if Op=opDuplicate then Picked.Insert(0,Items[I].Clone)
        else begin
          Posn := I;
          Picked.Insert(0,Edit.Items.Extract(I));
        end;
      end;
    Below := Picked.Objects[0].Get('behind',False);
    case Op of
      opDuplicate:
        for I:=0 to Picked.Count-1 do begin
          Obj := Picked.Objects[I];
          TransformItem(Obj,OffsetBy(4,4));
          CheckTransform(MatrixOf(Obj));
          CheckItem(Obj,0,Total,icPictures);
        end;
      opFront,opBack:
        begin
          if Op=opBack then Posn := 0 else Posn := Edit.Items.Count;
          for I:=0 to Picked.Count-1 do Picked.Objects[I].Booleans['behind'] := Op=opBack;
        end;
      opGroup:
        begin
          Obj := TJSONObject.Create(['kind','group','items',Picked,'behind',Below]);
          Picked := TJSONArray.Create([Obj]);
        end;
      opUngroup:
        begin
          Obj := Picked.Objects[0];
          Members := Obj.Arrays['items'];
          while Members.Count>0 do begin
            Child := Members.Objects[0];
            TransformItem(Child,MatrixOf(Obj));
            CheckTransform(MatrixOf(Child));
            Child.Booleans['behind'] := Below;
            Child.Floats['opacity'] := Obj.Get('opacity',1.0)*Child.Get('opacity',1.0);
            Picked.Add(Members.Extract(0));
          end;
          Picked.Delete(0);
        end;
    end;
    while Picked.Count>0 do begin
      Edit.Selection.Add(Picked[0]);
      Edit.Items.Insert(Posn,Picked.Extract(0));
      Inc(Posn);
    end;
    if Op=opGroup then
      for I:=0 to Edit.Items.Count-1 do CheckItem(Edit.Items.Objects[I],0,Total,icStructure);
    Edit.Commit;
  finally
    Picked.Free;
    Edit.Free;
  end;
  Changed;
end;

procedure TSketchCanvas.Add(Obj: TJSONObject);
var Total: TItemTotals; I: Integer; Mode: TItemCheck; Edit: TDrawingEdit;
begin
  Edit := nil;
  try
    Total := Default(TItemTotals);
    CheckItem(Obj,0,Total,icFull);
    if Total.Pixels>0 then Mode:=icPictures else Mode:=icStructure;
    for I:=0 to Items.Count-1 do CheckItem(Items.Objects[I],0,Total,Mode);
    Edit := TDrawingEdit.Create(Self,False);
    Edit.Selection.Add(Obj);
    Edit.Items.Add(Obj);
    Obj := nil;
    Edit.Commit;
  finally
    Edit.Free;
    Obj.Free;
  end;
  FDirty := True;
  Choose(stSelect);
end;

procedure TSketchCanvas.PlacePicture(const FileName: string);
var W,H,IW,IH,Aspect: Double; Data: string;
begin
  if FPreview then Exit;
  Data := ImportPicture(FileName,Aspect);
  W := Doc.Arrays['page'].Floats[0];
  H := Doc.Arrays['page'].Floats[1];
  IW := Min(W,H*Aspect)*0.35;
  IH := IW/Aspect;
  Add(TJSONObject.Create(['kind','image','data',Data,'points',TJSONArray.Create([
    Pair(XY((W-IW)/2,(H-IH)/2)),Pair(XY((W+IW)/2,(H+IH)/2))])]));
end;

procedure TSketchCanvas.CancelGesture;
begin
  FStyle := dsPlain;
  FreeAndNil(FStamp);
  FPoints.Clear;
  FGesture := gsNone;
end;

function TSketchCanvas.GetPlacing: Boolean;
begin
  Result := FStamp<>nil;
end;

function TSketchCanvas.DrawingScale: Double;
begin
  if Doc.Nulls['track'] then Result := 0.2
  else Result := Doc.Arrays['placement'].Floats[2];
end;

function TSketchCanvas.SceneryCentre(P: TPoint; out Q: TPointF): Boolean;
begin
  if not PtInRect(ClientRect,P) then Exit(False);
  Q := ToPage(P);
  Result := InRange(Q.X,0,Doc.Arrays['page'].Floats[0]) and
            InRange(Q.Y,0,Doc.Arrays['page'].Floats[1]);
  if Result then begin
    Q := Snapped(Q);
    Result := PtInRect(ClientRect,Pixel(View,Q));
  end;
end;

procedure TSketchCanvas.PickScenery(Kind: TScenery);
begin
  if FPreview then Exit;
  CancelGesture;
  FSelected.Clear;
  FTool := stSelect;
  FKind := Kind;
  FLast := Point(-1,-1);
  // Keep the cursor image outside the document, history and live overlay.
  FStamp := NewDrawing;
  FStamp.Arrays['page'] := TJSONArray.Create([200,200]);
  FStamp.Arrays['items'].Add(NewScenery(Kind,100,100,1));
  Cursor := crCross;
  Changed(False);
end;

procedure TSketchCanvas.ClearSelection;
begin
  FSelected.Clear;
  Choose(stSelect);
end;

procedure TSketchCanvas.HoverScenery(P: TPoint);
begin
  if not Placing then Exit;
  FLast := P;
  Invalidate;
end;

procedure TSketchCanvas.DropScenery(P: TPoint);
var Q: TPointF; S: Double;
begin
  if not Placing then Exit;
  if not SceneryCentre(P,Q) then begin
    Choose(stSelect);
    Exit;
  end;
  S := DrawingScale;
  if S>1e-6 then Add(NewScenery(FKind,Q.X,Q.Y,S))
  else begin
    // Split a tiny track scale so each saved transform remains invertible.
    S := Sqrt(S);
    Add(TJSONObject.Create(['kind','group','transform',TJSONArray.Create([S,0,0,S,Q.X,Q.Y]),
      'items',TJSONArray.Create([NewScenery(FKind,0,0,S)])]));
  end;
end;

procedure TSketchCanvas.Choose(Value: TTool);
begin
  CancelGesture;
  if FPreview then Value := stPan;
  FTool := Value;
  if not (FTool in [stSelect,stPan]) then FSelected.Clear;
  case FTool of
    stSelect: Cursor := crDefault;
    stPan: Cursor := crHandPoint;
    else Cursor := crCross;
  end;
  Changed(False);
end;

procedure TSketchCanvas.SetPreview(Value: Boolean);
begin
  FPreview := Value;
  FSelected.Clear;
  Choose(stSelect);
  Fit;
end;

function TSketchCanvas.View: TSBMatrix;
var W,H,S: Double;
begin
  W := Doc.Arrays['page'].Floats[0];
  H := Doc.Arrays['page'].Floats[1];
  S := FZoom*Min(Max(1,Width-60)/W,Max(1,Height-60)/H);
  Result := OffsetBy((Width-W*S)*0.5+FPan.X,(Height-H*S)*0.5+FPan.Y);
  Result.A := S;
  Result.D := S;
end;

function TSketchCanvas.ToPage(P: TPoint): TPointF;
var M: TSBMatrix;
begin
  M := View;
  Result := XY((P.X-M.TX)/M.A,(P.Y-M.TY)/M.D);
end;

function GuideCount(Extent,Step: Double): Integer;
begin
  Result := Floor(Extent/Step);
  // Decimal spacing can put an exact edge guide just below an integer quotient.
  if SameValue((Result+1)*Step,Extent) then Inc(Result);
end;

function TSketchCanvas.Snapped(P: TPointF): TPointF;
var Step: Double;
begin
  Result := P;
  if (Doc.Find('paper')=nil) or not Doc.Objects['paper'].Booleans['snap'] then Exit;
  Step := Doc.Objects['paper'].Floats['spacing'];
  Result.X := Round(P.X/Step)*Step;
  Result.Y := Round(P.Y/Step)*Step;
  if InRange(P.X,0,Doc.Arrays['page'].Floats[0]) and InRange(P.Y,0,Doc.Arrays['page'].Floats[1]) then begin
    Result.X := Min(Result.X,GuideCount(Doc.Arrays['page'].Floats[0],Step)*Step);
    Result.Y := Min(Result.Y,GuideCount(Doc.Arrays['page'].Floats[1],Step)*Step);
  end;
end;

procedure TSketchCanvas.PaintGuides(const M: TSBMatrix);
var
  I: Integer;
  W,H,Step: Double;
  Margins: TJSONArray;
  P,Q: TPoint;
begin
  if Preview or (Doc.Find('paper')=nil) or not Doc.Objects['paper'].Booleans['guides'] then Exit;
  W := Doc.Arrays['page'].Floats[0];
  H := Doc.Arrays['page'].Floats[1];
  Step := Doc.Objects['paper'].Floats['spacing'];
  Canvas.Pen.Width := 1;
  Canvas.Pen.Color := $00DAD6C7;
  Canvas.Pen.Style := psDot;
  // Keep major guides legible at low zoom. Snap still uses the exact interval.
  while Step*M.A<6 do Step := 2*Step;
  for I:=1 to GuideCount(W,Step) do
    Canvas.Line(Pixel(M,XY(I*Step,0)),Pixel(M,XY(I*Step,H)));
  for I:=1 to GuideCount(H,Step) do
    Canvas.Line(Pixel(M,XY(0,I*Step)),Pixel(M,XY(W,I*Step)));
  Margins := Doc.Objects['paper'].Arrays['margins'];
  Canvas.Pen.Color := Accent;
  P := Pixel(M,XY(Margins.Floats[0],Margins.Floats[1]));
  Q := Pixel(M,XY(W-Margins.Floats[2],H-Margins.Floats[3]));
  if (P.X<Q.X) and (P.Y<Q.Y) then Canvas.Rectangle(P.X,P.Y,Q.X,Q.Y);
  Canvas.Pen.Style := psSolid;
end;

procedure TSketchCanvas.Fit;
begin
  FZoom := 1;
  FPan := Point(0,0);
  Changed;
end;

procedure TSketchCanvas.ZoomBy(Factor: Double; Centre: TPoint);
var P: TPointF;
begin
  P := ToPage(Centre);
  FZoom := EnsureRange(FZoom*Factor,0.25,32.0);
  FPan := FPan + (Centre-Pixel(View,P));
  Changed;
end;

function TSketchCanvas.DoMouseWheel(Shift: TShiftState; WheelDelta: Integer; MousePos: TPoint): Boolean;
begin
  if WheelDelta>0 then ZoomBy(1.2,ScreenToClient(MousePos))
  else ZoomBy(1/1.2,ScreenToClient(MousePos));
  Result := True;
end;

function TSketchCanvas.Hit(P: TPointF): TJSONObject;
var I,Layer: Integer; Obj: TJSONObject; Tol: Double;
begin
  Tol := 4/View.A;
  for Layer:=0 to 1 do
    for I:=Items.Count-1 downto 0 do begin
      Obj := Items.Objects[I];
      if (Obj.Get('behind',False)=(Layer=1)) and Matches(Obj,P,P.X,P.Y,Tol,IdentityMatrix) then Exit(Obj);
    end;
  Result := nil;
end;

function TSketchCanvas.DragMatrix: TSBMatrix;
var A,B,Target: TPointF; SX,SY: Double;
begin
  A := ToPage(FOrigin)-FAnchor;
  B := ToPage(FLast)-FAnchor;
  case FGesture of
    gsMove: begin
      B := Snapped(FHandle+(B-A))-FHandle;
      Result := OffsetBy(B.X,B.Y);
    end;
    gsRotate: Result := Pivot(FAnchor,ArcTan2(B.Y,B.X)-ArcTan2(A.Y,A.X),1,1);
    gsResize:
      begin
        Target := FHandle+(B-A);
        B := Snapped(Target)-FAnchor;
        A := FHandle-FAnchor;
        // Keep the dragged coordinate if its guide reaches or crosses the fixed corner.
        if B.X*A.X<=0 then B.X := Target.X-FAnchor.X;
        if B.Y*A.Y<=0 then B.Y := Target.Y-FAnchor.Y;
        SX:=1; SY:=1;
        if Abs(A.X)>0.01 then SX := EnsureRange(B.X/A.X,0.01,100.0);
        if Abs(A.Y)>0.01 then SY := EnsureRange(B.Y/A.Y,0.01,100.0);
        if ssShift in GetKeyShiftState then begin SX:=Max(SX,SY); SY:=SX; end;
        Result := Pivot(FAnchor,0,SX,SY);
      end;
    else Result := IdentityMatrix;
  end;
end;

procedure TSketchCanvas.Paint;
var
  M,TM: TSBMatrix;
  I: Integer;
  R: TRectF;
  P,Q,Tip: TPoint;
  Centre,EndPoint: TPointF;
begin
  if (Width<=0) or (Height<=0) then Exit;
  M := View;
  if FDirty or (FBuffer.Width<>Width) or (FBuffer.Height<>Height) then begin
    FBuffer.SetSize(Width,Height);
    FBuffer.Canvas.Brush.Color := $00E3E3DC;
    FBuffer.Canvas.FillRect(ClientRect);
    PaintDrawing(Doc,FBuffer.Canvas,M.TX,M.TY,M.A);
    FDirty := False;
  end;
  Canvas.Draw(0,0,FBuffer);
  Canvas.Brush.Style := bsClear;
  PaintGuides(M);
  if Placing and SceneryCentre(FLast,Centre) then begin
    Tip := Pixel(M,Centre);
    TM := IdentityMatrix;
    TM.A := M.A*DrawingScale;
    TM.D := TM.A;
    TM.TX := Tip.X-100*TM.A;
    TM.TY := Tip.Y-100*TM.D;
    PaintView(FStamp,Canvas,TM,True);
  end;
  Canvas.Brush.Style := bsClear;
  Canvas.Pen.Color := Accent;
  Canvas.Pen.Width := 1;
  if (SelectionCount>0) and (FTool=stSelect) then begin
    R := SelectionBounds;
    TM := Compose(M,DragMatrix);
    for I:=0 to 3 do begin
      P := Pixel(TM,Corner(R,I));
      Q := Pixel(TM,Corner(R,(I+1) mod 4));
      Canvas.Line(P,Q);
    end;
    P := Pixel(TM,XY((R.Left+R.Right)/2,R.Top));
    Canvas.Line(P.X,P.Y,P.X,P.Y-22);
    Canvas.Brush.Style := bsSolid;
    Canvas.Brush.Color := clWhite;
    Canvas.Ellipse(P.X-5,P.Y-27,P.X+6,P.Y-16);
    for I:=0 to 3 do begin
      P := Pixel(TM,Corner(R,I));
      Canvas.Rectangle(P.X-4,P.Y-4,P.X+5,P.Y+5);
    end;
  end;
  if FPoints.Count=0 then Exit;
  EndPoint := Snapped(ToPage(FLast));
  Tip := Pixel(M,EndPoint);
  Canvas.Pen.Width := 2;
  P := Pixel(M,Pt(FPoints,0));
  case FTool of
    stRect: Canvas.Rectangle(Rect(Min(P.X,Tip.X),Min(P.Y,Tip.Y),Max(P.X,Tip.X),Max(P.Y,Tip.Y)));
    stEllipse: Canvas.Ellipse(Min(P.X,Tip.X),Min(P.Y,Tip.Y),Max(P.X,Tip.X),Max(P.Y,Tip.Y));
    else begin
      Canvas.MoveTo(P.X,P.Y);
      if (FTool=stCurve) and (FPoints.Count=2) then
        for I:=1 to 32 do begin
          Q := Pixel(M,CurveAt(Pt(FPoints,0),Pt(FPoints,1),EndPoint,I/32));
          Canvas.LineTo(Q.X,Q.Y);
        end
      else begin
        for I:=1 to FPoints.Count-1 do begin
          Q := Pixel(M,Pt(FPoints,I));
          Canvas.LineTo(Q.X,Q.Y);
        end;
        Canvas.LineTo(Tip.X,Tip.Y);
        if FTool=stPolygon then Canvas.LineTo(P.X,P.Y);
      end;
    end;
  end;
end;

procedure TSketchCanvas.FinishShape;
var Fill,Stroke: string; W: Double;
begin
  if (FTool=stPolygon) and (FPoints.Count<3) then Exit;
  Stroke := StyleInk[dsPlain];
  W := 0.35;
  if FTool in [stCurve,stLine] then Fill := 'none' else Fill := '#cce2d4';
  if FStyle in [dsMeadow..dsWater] then begin
    Fill := StyleInk[FStyle];
    if FStyle=dsPlatform then Stroke := '#726c59' else Stroke := 'none';
  end else if FStyle in [dsRoad..dsLeader] then begin
    Stroke := StyleInk[FStyle];
    if FStyle=dsRoad then W := 9 else if FStyle=dsHedge then W := 1.4 else W := 0.5;
  end;
  Add(TJSONObject.Create(['kind',Kinds[FTool],'points',FPoints.Clone,'fill',Fill,
    'stroke',Stroke,'width',W,'behind',FStyle in [dsMeadow..dsHedge]]));
end;

procedure TSketchCanvas.MouseDown(Button: TMouseButton; Shift: TShiftState; X,Y: Integer);
var P: TPointF; Q: TPoint; R: TRectF; I: Integer; Obj: TJSONObject; S: string;
begin
  inherited;
  if CanFocus then SetFocus;
  FOrigin := Point(X,Y);
  FLast := FOrigin;
  if Placing then begin
    if Button=mbLeft then DropScenery(FOrigin)
    else if Button=mbRight then Choose(stSelect);
    Exit;
  end;
  if (Button=mbMiddle) or ((Button=mbLeft) and (FTool=stPan)) then begin
    FGesture := gsPan;
    Exit;
  end;
  if (Button<>mbLeft) or FPreview then Exit;
  P := ToPage(FOrigin);
  if FTool<>stSelect then P := Snapped(P);
  case FTool of
    stSelect:
      begin
        if SelectionCount>0 then begin
          R := SelectionBounds;
          for I:=0 to 4 do begin
            Q := Pixel(View,Corner(R,I));
            if I=4 then Q.Y := Pixel(View,R.TopLeft).Y-22;
            if (Abs(Q.X-X)<=6) and (Abs(Q.Y-Y)<=6) then begin
              if I=4 then begin FGesture:=gsRotate; FAnchor:=Corner(R,4); end
              else begin
                FGesture := gsResize;
                FHandle := Corner(R,I);
                FAnchor := Corner(R,(I+2) mod 4);
              end;
              Exit;
            end;
          end;
        end;
        Obj := Hit(P);
        if (ssShift in Shift) or (ssCtrl in Shift) then begin
          if Obj<>nil then begin
            if FSelected.IndexOf(Obj)>=0 then FSelected.Remove(Obj) else FSelected.Add(Obj);
          end;
        end else if FSelected.IndexOf(Obj)<0 then begin
          FSelected.Clear;
          if Obj<>nil then FSelected.Add(Obj);
        end;
        if FSelected.IndexOf(Obj)>=0 then begin
          FGesture := gsMove;
          FHandle := SelectionBounds.TopLeft;
          FAnchor := XY(0,0);
        end;
        Changed(False);
      end;
    stText:
      begin
        S := 'Station';
        if Assigned(FEditLabel) and not FEditLabel(S) then Exit;
        Obj := TJSONObject.Create(['kind','text','points',TJSONArray.Create([Pair(P)]),
          'text',S,'font','Sans','size',14,'fill',StyleInk[FStyle],'stroke','none']);
        case FStyle of
          dsTitle: begin Obj.Strings['font'] := 'DejaVu Serif'; Obj.Integers['size'] := 34; end;
          dsLabel: Obj.Booleans['bold'] := True;
          dsNote: Obj.Integers['size'] := 12;
        end;
        Add(Obj);
      end;
    stCurve, stPolygon:
      begin
        if (FPoints.Count=0) or (P<>Pt(FPoints,FPoints.Count-1)) then FPoints.Add(Pair(P));
        if (FTool=stCurve) and (FPoints.Count=3) then FinishShape;
      end;
    else begin
      FPoints.Clear;
      FPoints.Add(Pair(P));
      FGesture := gsDraw;
    end;
  end;
  Invalidate;
end;

procedure TSketchCanvas.MouseMove(Shift: TShiftState; X,Y: Integer);
begin
  inherited;
  if Placing then begin
    HoverScenery(Point(X,Y));
    Exit;
  end;
  if FGesture=gsPan then begin
    FPan := FPan+(Point(X,Y)-FLast);
    FDirty := True;
  end;
  FLast := Point(X,Y);
  if (FGesture<>gsNone) or (FPoints.Count>0) then Invalidate;
end;

procedure TSketchCanvas.MouseLeave;
begin
  inherited;
  HoverScenery(Point(-1,-1));
end;

procedure TSketchCanvas.MouseUp(Button: TMouseButton; Shift: TShiftState; X,Y: Integer);
var M: TSBMatrix; EndPoint: TPointF;
begin
  inherited;
  FLast := Point(X,Y);
  try
    if FGesture=gsDraw then begin
      if (Abs(X-FOrigin.X)+Abs(Y-FOrigin.Y)>2) then begin
        EndPoint := Snapped(ToPage(FLast));
        if EndPoint=Pt(FPoints,0) then FPoints.Clear
        else begin
          FPoints.Add(Pair(EndPoint));
          FinishShape;
        end;
      end else FPoints.Clear;
    end else if (FGesture in [gsMove,gsRotate,gsResize]) and (FLast<>FOrigin) then begin
      M := DragMatrix;
      if (M.A<>1) or (M.D<>1) or (M.B<>0) or (M.C<>0) or (M.TX<>0) or (M.TY<>0) then
        Transform(M);
    end;
  finally
    FGesture := gsNone;
    Invalidate;
  end;
end;

procedure TSketchCanvas.DblClick;
begin
  if FTool=stPolygon then FinishShape
  else if FTool=stSelect then EditLettering(Self);
end;

procedure TSketchCanvas.KeyDown(var Key: Word; Shift: TShiftState);
var Step: Double;
begin
  inherited;
  if FPreview then Exit;
  if ssShift in Shift then Step:=1 else Step:=0.1;
  case Key of
    VK_ESCAPE: ClearSelection;
    VK_RETURN: if FTool=stPolygon then FinishShape;
    VK_DELETE, VK_BACK: Operate(opDelete);
    VK_LEFT: Transform(OffsetBy(-Step,0));
    VK_RIGHT: Transform(OffsetBy(Step,0));
    VK_UP: Transform(OffsetBy(0,-Step));
    VK_DOWN: Transform(OffsetBy(0,Step));
    else Exit;
  end;
  Key:=0;
end;

end.
