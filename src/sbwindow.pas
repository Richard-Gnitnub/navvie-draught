// SPDX-License-Identifier: GPL-3.0-or-later
unit sbwindow;
{$mode objfpc}{$H+}{$B-}{$codepage utf8}

interface

uses Classes, SysUtils, Forms, Controls, Graphics, StdCtrls, ExtCtrls, Buttons,
  Spin, fpjson, sbcanvas, sbassets;

type
  ENoCalculatedTrack = class(Exception);
  TCaptureTrack = function: TJSONObject;
  TCapturePlan = function(const Content, Extent: string; Diagram: Boolean): TJSONObject;
  TUpdateArtwork = procedure(Visible: Boolean);
  TSketchboardForm = class(TForm)
  private
    FEditor: TSketchCanvas;
    FCapture: TCaptureTrack;
    FCapturePlan: TCapturePlan;
    FTemplates: TButton;
    FUpdateArtwork: TUpdateArtwork;
    FLastRevision: QWord;
    FShowArtwork: TCheckBox;
    FReturn, FBlank: TButton;
    FFile, FTitle: string;
    FSync: Boolean;
    FToolBar, FSidebar, FSetup: TPanel;
    FPanelToggle: TButton;
    FPanelHidden, FEditingPage: Boolean;
    FDimensions: array[0..6] of TEdit;
    FPageError: TLabel;
    FPageColour: TEdit;
    FGuides, FSnap: TCheckBox;
    FPickColour: TButton;
    FTools: array[TTool] of TSpeedButton;
    FSymbols: array[TScenery] of TSpeedButton;
    FStyles: array[TDrawStyle] of TSpeedButton;
    FScenery: TButton;
    FOperations: array[TOperation] of TButton;
    FHeader, FStatus, FScale, FSelection, FZoom, FInfo, FPaper: TLabel;
    FPage: TComboBox;
    FOrientation, FUpdate, FPreview, FUndo, FRedo, FExample: TButton;
    FFill, FStroke, FNoFill, FNoStroke, FText, FFont, FLeft, FRight: TButton;
    FWidth, FOpacity: TFloatSpinEdit;
    FWidthCaption, FOpacityCaption: TLabel;
    procedure BuildControls;
    procedure ChooseTemplates;
    procedure BuildPageSetup;
    procedure ShowPage;
    procedure ApplyPage(Sender: TObject);
    procedure BuildPalette;
    procedure SymbolDown(Sender: TObject; Button: TMouseButton; Shift: TShiftState; X,Y: Integer);
    procedure SymbolMove(Sender: TObject; Shift: TShiftState; X,Y: Integer);
    procedure SymbolUp(Sender: TObject; Button: TMouseButton; Shift: TShiftState; X,Y: Integer);
    procedure StyleClick(Sender: TObject);
    procedure ClickAction(Sender: TObject);
    procedure ToolClick(Sender: TObject);
    procedure OperationClick(Sender: TObject);
    procedure ChangePage(Sender: TObject);
    function EditLabel(var Value: string): Boolean;
    procedure EditFont(Sender: TObject);
    procedure EditColour(Sender: TObject);
    procedure EditNumber(Sender: TObject);
    procedure StateChanged(Sender: TObject);
    procedure QueryExit(Sender: TObject; var MayClose: Boolean);
    procedure ArtworkClick(Sender: TObject);
    procedure FormKey(Sender: TObject; var Key: Word; Shift: TShiftState);
    function Confirm: Boolean;
    function Save(AsNew: Boolean): Boolean;
    procedure WritePage(const Ext: string);
    procedure StartDrawing(Linked: Boolean = True);
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
    procedure LoadFile(const FileName: string; Example: Boolean = False);
    procedure UpdateTrack;
    procedure PublishArtwork(VisibleOnPad: Boolean);
    property Editor: TSketchCanvas read FEditor;
  end;

procedure OpenSketchboard(Owner: TComponent; Capture: TCaptureTrack; UpdateArtwork: TUpdateArtwork;
  AllowBlank: Boolean = True; CapturePlan: TCapturePlan = nil);
function HasTrackpadArtwork: Boolean;
procedure SetTrackpadVisibility(ShowItems: Boolean);
procedure DrawTrackpadArtwork(Target: TCanvas; OriginX, OriginY, PixelsPerMMX, PixelsPerMMY: Double);
function CanCloseSketchboard: Boolean;
function ExampleFile: string;

implementation

uses Dialogs, Math, StrUtils, LCLType, Types, LazUTF8, sbmodel, sbpaint;

const
  AppTitle = 'Open Sketchboard';
  FileMask = 'Sketchboard drawing|*.sketchboard';
  OpenMask = 'Drawings|*.sketchboard;*.sk9;*.SK9|'+FileMask+'|SK9 (page only)|*.sk9;*.SK9';
  DarkTeal = $003E3916;
  LightPanel = $00FAFBF9;
  ToolNames: array[TTool] of string =
    ('Select','Pan','Line','Curve','Rectangle','Ellipse','Polygon','Text');
  ToolHelp: array[TTool] of string = (
    'Shift-click to add objects. Drag a corner to resize or the top dot to rotate.',
    'Drag to pan. Scroll to zoom.',
    'Drag from the start to the end of the line.',
    'Click the start, the bend control and the end. Esc cancels.',
    'Drag from one corner to the opposite corner.',
    'Drag across the bounding box of the ellipse.',
    'Click corners. Double-click or press Enter to finish. Esc cancels.',
    'Click on the page to add lettering.');
  OpNames: array[TOperation] of string = ('Duplicate','Delete','Bring front','Send back','Group','Ungroup');
  Sizes: array[0..5,0..1] of Double = ((UsualPageWidth,UsualPageHeight),
    (210,148),(297,210),(420,297),(594,420),(279.4,215.9));
  acNew=1; acOpen=2; acSave=3; acSaveAs=4; acUndo=5; acRedo=6; acPreview=7; acPNG=8; acPDF=9;
  acExample=10; acUpdate=11; acRotateL=12; acRotateR=13; acImage=14; acFit=15;
  acZoomIn=16; acZoomOut=17; acReframe=18; acReturn=19;
  acScenery=20; acBlank=21; acPanel=22; acPage=23; acTitle=24; acTemplates=25;
  StyleName: array[TDrawStyle] of string = ('Plain','Meadow','Pasture','Field','Yard',
    'Platform','Water','Road','Hedge','Leader','Title','Label','Note');

var ActiveBoard: TSketchboardForm;

function ExampleFile: string;
var Dir: string;
begin
  Dir := ExtractFilePath(Application.ExeName);
  Result := Dir+'examples'+PathDelim+'willowbrook.sketchboard';
  if not FileExists(Result) then
    Result := ExpandFileName(Dir+'..'+PathDelim+'examples'+PathDelim+'willowbrook.sketchboard');
end;

function Title(Parent: TWinControl; const S: string; X,Y,W,H: Integer;
               Size: Integer=10; Bold: Boolean=False): TLabel;
begin
  Result := TLabel.Create(Parent);
  Result.Parent := Parent;
  Result.AutoSize := False;
  Result.SetBounds(X,Y,W,H);
  Result.ShowAccelChar := False;
  Result.Layout := tlCenter;
  Result.Caption := S;
  Result.Font.Size := Size;
  Result.Font.Color := DarkTeal;
  if Bold then Result.Font.Style := [fsBold];
end;

function Panel(Parent: TWinControl; Side: TAlign; Extent: Integer; Shade: TColor): TPanel;
begin
  Result := TPanel.Create(Parent);
  Result.Parent := Parent;
  Result.BevelOuter := bvNone;
  Result.ParentColor := False;
  Result.Color := Shade;
  if Side in [alLeft,alRight] then Result.Width:=Extent
  else Result.SetBounds(0,0,Parent.ClientWidth,Extent);
  Result.Align := Side;
end;

function Btn(Parent: TWinControl; const S: string; X,Y,W,ID: Integer;
             Action: TNotifyEvent): TButton;
begin
  Result := TButton.Create(Parent);
  Result.Parent := Parent;
  Result.SetBounds(X,Y,W,32);
  Result.Caption := S;
  Result.Tag := ID;
  Result.OnClick := Action;
end;

function NumberBox(Parent: TWinControl; Y: Integer; MinVal,MaxVal,Step: Double;
                   Action: TNotifyEvent): TFloatSpinEdit;
begin
  Result := TFloatSpinEdit.Create(Parent);
  Result.Parent := Parent;
  Result.SetBounds(132,Y,116,30);
  Result.MinValue := MinVal;
  Result.MaxValue := MaxVal;
  Result.Increment := Step;
  if Step>=1 then Result.DecimalPlaces := 0 else Result.DecimalPlaces := 2;
  Result.OnChange := Action;
end;

procedure DrawToolIcon(Icon: TBitmap; ID: Integer);
var C: TCanvas;
begin
  Icon.SetSize(26,26);
  C := Icon.Canvas;
  C.Brush.Color := LightPanel;
  C.FillRect(0,0,26,26);
  C.Brush.Style := bsClear;
  C.Pen.Width := 2;
  C.Pen.Color := DarkTeal;
  case ID of
    0: C.Polygon([Point(5,3),Point(22,14),Point(14,15),Point(10,22)]);
    1: begin
      C.Line(13,2,13,24); C.Line(2,13,24,13);
      C.Polyline([Point(9,6),Point(13,2),Point(17,6)]);
      C.Polyline([Point(9,20),Point(13,24),Point(17,20)]);
      C.Polyline([Point(6,9),Point(2,13),Point(6,17)]);
      C.Polyline([Point(20,9),Point(24,13),Point(20,17)]);
    end;
    2: begin C.Line(4,22,22,4); C.Rectangle(2,20,6,24); C.Rectangle(20,2,24,6); end;
    3: begin
      C.Polyline([Point(3,22),Point(4,15),Point(6,10),Point(10,6),Point(15,4),Point(23,3)]);
      C.Rectangle(2,2,6,6);
    end;
    4: C.Rectangle(2,5,24,21);
    5: C.Ellipse(2,5,24,21);
    6: C.Polygon([Point(3,9),Point(14,3),Point(23,12),Point(18,22),Point(6,20)]);
    7: begin C.Line(4,5,22,5); C.Line(13,5,13,22); C.Line(9,22,17,22); end;
    8: begin
      C.Rectangle(2,4,24,22);
      C.Polyline([Point(3,18),Point(9,11),Point(15,17),Point(19,13),Point(23,17)]);
      C.Ellipse(15,7,19,11);
    end;
  end;
end;

constructor TSketchboardForm.Create(AOwner: TComponent);
begin
  inherited CreateNew(AOwner,1);
  Name := 'OpenSketchboardForm';
  Caption := AppTitle;
  Position := poScreenCenter;
  SetBounds(0,0,Min(1320,Screen.WorkAreaWidth-30),Min(820,Screen.WorkAreaHeight-60));
  Constraints.MinWidth := 900;
  Constraints.MinHeight := 710;
  Font.Size := 10;
  KeyPreview := True;
  OnKeyDown := @FormKey;
  OnCloseQuery := @QueryExit;
  FTitle := 'Untitled';
  FEditor := TSketchCanvas.Create(Self);
  BuildControls;
  FEditor.Parent := Self;
  FEditor.Align := alClient;
  FEditor.OnChange := @StateChanged;
  FEditor.OnEditLabel := @EditLabel;
  StateChanged(Self);
end;

destructor TSketchboardForm.Destroy;
begin
  if ActiveBoard=Self then ActiveBoard:=nil;
  inherited;
end;

procedure TSketchboardForm.BuildControls;
var
  Bar,Footer: TPanel;
  T: TTool;
  Op: TOperation;
  B: TSpeedButton;
  I: Integer;
  function RightButton(ParentBar: TPanel; const Text: string; Distance,Y,W,ID: Integer): TButton;
  begin
    Result := Btn(ParentBar,Text,ParentBar.Width-Distance,Y,W,ID,@ClickAction);
    Result.Anchors := [akTop,akRight];
  end;
begin
  Bar := Panel(Self,alTop,56,DarkTeal);
  Title(Bar,AppTitle,16,0,182,56,13,True).Font.Color := clWhite;
  with Btn(Bar,'New',204,12,60,acNew,@ClickAction) do begin
    Hint := 'New drawing with current track when launched from Templot (Ctrl+N)';
    ShowHint := True;
  end;
  Btn(Bar,'Open',268,12,68,acOpen,@ClickAction);
  Btn(Bar,'Save',340,12,65,acSave,@ClickAction);
  Btn(Bar,'Save as',409,12,82,acSaveAs,@ClickAction);
  FUndo := Btn(Bar,'Undo',504,12,62,acUndo,@ClickAction);
  FRedo := Btn(Bar,'Redo',570,12,62,acRedo,@ClickAction);
  FHeader := Title(Bar,'',646,0,Max(0,Bar.Width-893),56,11,True);
  FHeader.Font.Color := clWhite;
  FHeader.Alignment := taCenter;
  FHeader.Anchors := [akLeft,akTop,akRight];
  FPreview := RightButton(Bar,'Preview',237,12,90,acPreview);
  RightButton(Bar,'PNG',141,12,61,acPNG);
  RightButton(Bar,'PDF',75,12,61,acPDF);
  Footer := Panel(Self,alBottom,42,LightPanel);
  Btn(Footer,'Page setup',10,5,106,acPage,@ClickAction);
  FPanelToggle := Btn(Footer,'Hide panel',120,5,106,acPanel,@ClickAction);
  FStatus := Title(Footer,'',236,0,Footer.Width-470,42,9);
  FStatus.Anchors := [akLeft,akTop,akRight];
  RightButton(Footer,'-',227,5,36,acZoomOut);
  FZoom := Title(Footer,'100%',Footer.Width-190,0,60,42,9,True);
  FZoom.Anchors := [akTop,akRight];
  FZoom.Alignment := taCenter;
  RightButton(Footer,'+',130,5,36,acZoomIn);
  RightButton(Footer,'Fit page',90,5,80,acFit);
  FToolBar := Panel(Self,alLeft,96,LightPanel);
  for I:=0 to 8 do begin
    B := TSpeedButton.Create(Self);
    B.Parent := FToolBar;
    B.Flat := True;
    B.SetBounds(4,10+I*59,88,56);
    B.Layout := blGlyphTop;
    B.Spacing := 4;
    DrawToolIcon(B.Glyph,I);
    B.Glyph.TransparentColor := LightPanel;
    B.Glyph.Transparent := True;
    if I=8 then begin
      B.Caption:='Picture';
      B.Tag:=acImage;
      B.OnClick:=@ClickAction;
    end else begin
      T := TTool(I);
      FTools[T] := B;
      B.GroupIndex := 1;
      B.Caption := ToolNames[T];
      B.Hint := ToolHelp[T];
      B.ShowHint := True;
      B.Tag := I;
      B.OnClick := @ToolClick;
    end;
  end;
  BuildPageSetup;
  FSidebar := Panel(Self,alRight,264,LightPanel);
  Title(FSidebar,'PAGE',16,10,100,24,9,True);
  FBlank := Btn(FSidebar,'New blank',127,3,121,acBlank,@ClickAction);
  FPage := TComboBox.Create(Self);
  FPage.Parent := FSidebar;
  FPage.SetBounds(16,40,105,30);
  FPage.Style := csDropDownList;
  FPage.Items.AddStrings(['Usual','A5','A4','A3','A2','Letter']);
  FPage.OnSelect := @ChangePage;
  FOrientation := Btn(FSidebar,'Landscape',127,38,121,0,@ChangePage);
  FPaper := Title(FSidebar,'',16,74,230,22,9);
  Btn(FSidebar,'Fit drawing to paper',16,101,232,acReframe,@ClickAction);
  Title(FSidebar,'TRACK PLAN',16,150,94,22,9,True);
  FShowArtwork := TCheckBox.Create(Self);
  FShowArtwork.Parent := FSidebar;
  FShowArtwork.Caption := 'Show on Trackpad';
  FShowArtwork.SetBounds(111,150,145,22);
  FShowArtwork.Checked := True;
  FShowArtwork.OnChange := @ArtworkClick;
  FScale := Title(FSidebar,'',16,176,230,24);
  FTemplates := Btn(FSidebar,'Templates…',139,173,109,acTemplates,@ClickAction);
  FTemplates.Name := 'ChooseTemplates';
  FUpdate := Btn(FSidebar,'Refresh track',16,206,110,acUpdate,@ClickAction);
  FReturn := Btn(FSidebar,'Back to Trackpad',130,206,118,acReturn,@ClickAction);
  Title(FSidebar,'ARTWORK',16,252,220,20,9,True);
  FSelection := Title(FSidebar,'',16,277,142,32,13,True);
  FScenery := Btn(FSidebar,'Scenery',158,276,90,acScenery,@ClickAction);
  FInfo := Title(FSidebar,'',16,310,232,44,9);
  FInfo.WordWrap := True;
  FExample := Btn(FSidebar,'Open Willowbrook example',16,570,232,acExample,@ClickAction);
  BuildPalette;
  FText := Btn(FSidebar,'Edit text',16,316,113,0,@FEditor.EditLettering);
  FFont := Btn(FSidebar,'Font',135,316,113,0,@EditFont);
  FFill := Btn(FSidebar,'Fill colour',16,316,113,0,@EditColour);
  FNoFill := Btn(FSidebar,'No fill',135,316,113,0,@EditColour);
  FStroke := Btn(FSidebar,'Outline',16,353,113,0,@EditColour);
  FNoStroke := Btn(FSidebar,'No outline',135,353,113,0,@EditColour);
  FWidthCaption := Title(FSidebar,'Line (mm)',16,391,114,29);
  FWidth := NumberBox(FSidebar,391,0.01,100,0.1,@EditNumber);
  FOpacityCaption := Title(FSidebar,'Opacity (%)',16,426,114,29);
  FOpacity := NumberBox(FSidebar,426,0,100,1,@EditNumber);
  FLeft := Btn(FSidebar,'Rotate -15°',16,465,113,acRotateL,@ClickAction);
  FRight := Btn(FSidebar,'Rotate +15°',135,465,113,acRotateR,@ClickAction);
  for Op:=Low(TOperation) to High(TOperation) do
    FOperations[Op] := Btn(FSidebar,OpNames[Op],16+(Ord(Op) mod 2)*119,
      503+(Ord(Op) div 2)*37,113,Ord(Op),@OperationClick);
end;

procedure TSketchboardForm.BuildPageSetup;
const
  Names: array[0..6] of string = ('PageWidth','PageHeight','MarginLeft','MarginTop',
    'MarginRight','MarginBottom','GuideSpacing');
  Labels: array[0..6] of string = ('Width','Height','Left margin','Top margin',
    'Right margin','Bottom margin','Guide spacing');
var I,Y: Integer;
begin
  FSetup := Panel(Self,alRight,264,LightPanel);
  FSetup.Visible := False;
  Title(FSetup,'PAGE SETUP  (mm)',16,10,232,26,10,True);
  for I:=0 to High(FDimensions) do begin
    Y := 44+I*38;
    FDimensions[I] := TEdit.Create(Self);
    with FDimensions[I] do begin
      Parent := FSetup;
      Name := Names[I];
      SetBounds(140,Y,108,30);
    end;
    Title(FSetup,Labels[I],16,Y,122,30).FocusControl := FDimensions[I];
  end;
  FPickColour := Btn(FSetup,'Page colour…',16,310,118,0,@EditColour);
  FPageColour := TEdit.Create(Self);
  FPageColour.Name := 'PageColour';
  FPageColour.Parent := FSetup;
  FPageColour.SetBounds(140,311,108,30);
  FGuides := TCheckBox.Create(Self);
  FGuides.Parent := FSetup;
  FGuides.SetBounds(16,354,230,28);
  FGuides.Caption := 'Show guides';
  FSnap := TCheckBox.Create(Self);
  FSnap.Parent := FSetup;
  FSnap.SetBounds(16,390,230,28);
  FSnap.Caption := 'Snap to guides';
  FPageError := Title(FSetup,'',16,434,232,56,9);
  FPageError.WordWrap := True;
  FPageError.Font.Color := clMaroon;
  Btn(FSetup,'Apply page',16,496,124,0,@ApplyPage);
  Btn(FSetup,'Done',146,496,102,acPage,@ClickAction);
  Btn(FSetup,'Add title',16,548,232,acTitle,@ClickAction);
end;

function PageDimension(Doc,Paper: TJSONObject; I: Integer): Double;
begin
  case I of
    0,1: Result := Doc.Arrays['page'].Floats[I];
    2..5: Result := Paper.Arrays['margins'].Floats[I-2];
    else Result := Paper.Floats['spacing'];
  end;
end;

procedure TSketchboardForm.ShowPage;
var I: Integer; Paper: TJSONObject;
begin
  Paper := PaperSettings(Editor.Doc);
  try
    for I:=0 to High(FDimensions) do
      FDimensions[I].Text := FloatToStr(PageDimension(Editor.Doc,Paper,I));
    FGuides.Checked := Paper.Booleans['guides'];
    FSnap.Checked := Paper.Booleans['snap'];
    FPageColour.Text := Paper.Strings['colour'];
    FPageError.Caption := '';
  finally
    Paper.Free;
  end;
end;

procedure TSketchboardForm.ApplyPage(Sender: TObject);
const
  SizeError = 'Page size must be 50 to 10000 mm.';
var I: Integer; Values: array[0..6] of Double; Paper: TJSONObject; Same: Boolean;
begin
  Paper := PaperSettings(Editor.Doc);
  try
    try
      Same := (FGuides.Checked=Paper.Booleans['guides']) and (FSnap.Checked=Paper.Booleans['snap'])
        and SameText(Trim(FPageColour.Text),Paper.Strings['colour']);
      for I:=0 to High(Values) do begin
        // The displayed value can be rounded. Keep the saved precision until edited.
        Values[I] := PageDimension(Editor.Doc,Paper,I);
        if Trim(FDimensions[I].Text)=FloatToStr(Values[I]) then Continue;
        Values[I] := StrToFloatDef(Trim(FDimensions[I].Text),-1);
        if IsNan(Values[I]) or IsInfinite(Values[I]) then Values[I] := -1;
        if I<2 then begin
          if (Values[I]<>Editor.Doc.Arrays['page'].Floats[I]) and
             not InRange(Values[I],50,10000) then raise EConvertError.Create(SizeError);
        end else if I<6 then begin
          Same := Same and (Paper.Arrays['margins'].Floats[I-2]=Values[I]);
          Paper.Arrays['margins'].Floats[I-2] := Values[I];
        end else begin
          Same := Same and (Paper.Floats['spacing']=Values[I]);
          Paper.Floats['spacing'] := Values[I];
        end;
      end;
      if Same then begin
        if (Values[0]<>Editor.Doc.Arrays['page'].Floats[0]) or
           (Values[1]<>Editor.Doc.Arrays['page'].Floats[1]) then Editor.Reframe(Values[0],Values[1])
        else ShowPage;
        Exit;
      end;
      Paper.Booleans['guides'] := FGuides.Checked;
      Paper.Booleans['snap'] := FSnap.Checked;
      Paper.Strings['colour'] := Trim(FPageColour.Text);
      Editor.Reframe(Values[0],Values[1],Paper);
    except
      on E: EConvertError do begin
        ShowPage;
        FPageError.Caption := E.Message;
      end;
    end;
  finally
    Paper.Free;
  end;
end;

procedure TSketchboardForm.BuildPalette;
var K: TScenery; S: TDrawStyle; B: TSpeedButton; D: TJSONObject; RGB: LongInt;
begin
  for K:=Low(TScenery) to High(TScenery) do begin
    B := TSpeedButton.Create(Self);
    FSymbols[K] := B;
    B.Parent := FSidebar;
    B.SetBounds(16+119*(Ord(K) mod 2),356+70*(Ord(K) div 2),113,66);
    B.Caption := SceneryNames[K];
    B.Tag := Ord(K);
    B.Layout := blGlyphTop;
    B.Spacing := 1;
    B.Glyph.SetSize(80,39);
    D := NewDrawing;
    try
      D.Arrays['items'].Add(NewScenery(K,20,9.75,0.2));
      PaintDrawing(D,B.Glyph.Canvas,0,0,2);
    finally
      D.Free;
    end;
    B.Glyph.TransparentColor := clWhite;
    B.Glyph.Transparent := True;
    B.OnMouseDown := @SymbolDown;
    B.OnMouseMove := @SymbolMove;
    B.OnMouseUp := @SymbolUp;
  end;
  for S:=dsMeadow to High(TDrawStyle) do begin
    B := TSpeedButton.Create(Self);
    FStyles[S] := B;
    B.Parent := FSidebar;
    B.Caption := StyleName[S];
    B.Tag := Ord(S);
    B.GroupIndex := 2;
    B.AllowAllUp := True;
    B.OnClick := @StyleClick;
    B.Glyph.SetSize(20,20);
    RGB := StrToInt('$'+Copy(StyleInk[S],2,6));
    B.Glyph.Canvas.Brush.Color := RGBToColor((RGB shr 16) and 255,(RGB shr 8) and 255,RGB and 255);
    B.Glyph.Canvas.Pen.Color := DarkTeal;
    B.Glyph.Canvas.Rectangle(0,0,20,20);
    B.Glyph.Transparent := False;
  end;
end;

procedure TSketchboardForm.SymbolDown(Sender: TObject; Button: TMouseButton; Shift: TShiftState; X,Y: Integer);
begin
  if Button<>mbLeft then Exit;
  Editor.PickScenery(TScenery(TControl(Sender).Tag));
  Editor.SetFocus;
end;

procedure TSketchboardForm.SymbolMove(Sender: TObject; Shift: TShiftState; X,Y: Integer);
begin
  if ssLeft in Shift then
    Editor.HoverScenery(Editor.ScreenToClient(TControl(Sender).ClientToScreen(Point(X,Y))));
end;

procedure TSketchboardForm.SymbolUp(Sender: TObject; Button: TMouseButton; Shift: TShiftState; X,Y: Integer);
begin
  if (Button=mbLeft) and not PtInRect(TControl(Sender).ClientRect,Point(X,Y)) then
    Editor.DropScenery(Editor.ScreenToClient(TControl(Sender).ClientToScreen(Point(X,Y))));
end;

procedure TSketchboardForm.StyleClick(Sender: TObject);
var B: TSpeedButton;
begin
  B := Sender as TSpeedButton;
  if B.Down then Editor.DrawStyle := TDrawStyle(B.Tag) else Editor.DrawStyle := dsPlain;
  Editor.SetFocus;
end;

procedure TSketchboardForm.StateChanged(Sender: TObject);
var
  T: TTool;
  Op: TOperation;
  Obj: TJSONObject;
  K,S: string;
  I,N: Integer;
  W,H: Double;
  Shape,IsText,ClosedShape: Boolean;
  Symbol: TScenery;
  Style: TDrawStyle;
  ShowSymbols: Boolean;
begin
  if FSync then Exit;
  FSync := True;
  try
    FToolBar.Visible := not Editor.Preview;
    FSidebar.Visible := not (Editor.Preview or FPanelHidden or FEditingPage);
    FSetup.Visible := FEditingPage and not (Editor.Preview or FPanelHidden);
    if FPanelHidden then FPanelToggle.Caption := 'Show panel' else FPanelToggle.Caption := 'Hide panel';
    if FEditingPage and (FLastRevision<>Editor.Revision) then ShowPage;
    if Editor.Preview then FPreview.Caption:='Edit page' else FPreview.Caption:='Preview';
    for T:=Low(TTool) to High(TTool) do FTools[T].Down := T=Editor.Tool;
    FUndo.Enabled := (Editor.UndoStack.Count>0) and not Editor.Preview;
    FRedo.Enabled := (Editor.RedoStack.Count>0) and not Editor.Preview;
    S := FTitle;
    if Editor.Modified then S := S+' *';
    Caption := S+' - '+AppTitle;
    FHeader.Caption := S;
    FZoom.Caption := IntToStr(Round(Editor.Zoom*100))+'%';
    FStatus.Caption := ToolHelp[Editor.Tool];
    W := Editor.Doc.Arrays['page'].Floats[0];
    H := Editor.Doc.Arrays['page'].Floats[1];
    FPage.ItemIndex := -1;
    for I:=0 to High(Sizes) do
      if (Abs(Sizes[I,0]-Max(W,H))<0.01) and (Abs(Sizes[I,1]-Min(W,H))<0.01) then FPage.ItemIndex := I;
    if W>=H then FOrientation.Caption := 'Landscape' else FOrientation.Caption := 'Portrait';
    FPaper.Caption := Format('%g × %g mm',[W,H]);
    FBlank.Visible := Assigned(FCapture);
    FUpdate.Visible := Assigned(FCapture);
    FTemplates.Visible := Assigned(FCapturePlan);
    if Assigned(FCapturePlan) then FScale.Width := 120;
    FReturn.Visible := Assigned(FUpdateArtwork);
    FShowArtwork.Visible := Assigned(FUpdateArtwork);
    FShowArtwork.Enabled := not Editor.Doc.Nulls['track'];
    if Assigned(FCapturePlan) and Editor.Doc.Nulls['track'] then FScale.Caption := 'No track'
    else if Assigned(FCapturePlan) then FScale.Caption := Format('1 : %.4g',[1/Editor.Doc.Arrays['placement'].Floats[2]])
    else if Editor.Doc.Nulls['track'] then FScale.Caption := 'No track on this sheet'
    else begin
      S := 'Saved snapshot';
      if Assigned(FCapture) then S:='Trackpad';
      FScale.Caption := Format('1 : %.4g    ·    %s',[1/Editor.Doc.Arrays['placement'].Floats[2],S]);
    end;
    N := Editor.SelectionCount;
    Obj := Editor.Selected;
    K := '';
    if Obj<>nil then K := Obj.Strings['kind'];
    if N=0 then FSelection.Caption := IntToStr(Editor.Items.Count)+' objects'
    else if N=1 then FSelection.Caption := UpperCase(K[1])+Copy(K,2,Length(K))
    else FSelection.Caption := IntToStr(N)+' selected';
    ShowSymbols := (N=0) and (Editor.Tool=stSelect);
    FScenery.Visible := not ShowSymbols;
    FInfo.Visible := N=0;
    FInfo.Caption := ToolHelp[Editor.Tool];
    if ShowSymbols then begin
      FInfo.Caption := 'Drag scenery onto the page or pick an item and click to place it.';
      if Editor.Placing then FStatus.Caption := 'Place on the page. Escape cancels.';
    end else if (N=0) and (Editor.Tool<>stPan) then
      FSelection.Caption := ToolNames[Editor.Tool]+' style';
    for Symbol:=Low(TScenery) to High(TScenery) do FSymbols[Symbol].Visible := ShowSymbols;
    I := 0;
    for Style:=dsMeadow to High(TDrawStyle) do begin
      FStyles[Style].Visible := (N=0) and (
        ((Style in [dsMeadow..dsWater]) and (Editor.Tool in [stPolygon,stRect,stEllipse])) or
        ((Style in [dsRoad..dsLeader]) and (Editor.Tool in [stLine,stCurve])) or
        ((Style in [dsTitle..dsNote]) and (Editor.Tool=stText)));
      FStyles[Style].Down := Editor.DrawStyle=Style;
      if FStyles[Style].Visible then begin
        FStyles[Style].SetBounds(16+119*(I mod 2),359+48*(I div 2),113,42);
        Inc(I);
      end;
    end;
    FExample.Visible := ShowSymbols and (Editor.Items.Count=0) and FileExists(ExampleFile);
    IsText := K='text';
    ClosedShape := (K='rect') or (K='polygon') or (K='ellipse');
    Shape := (K='line') or (K='curve') or ClosedShape;
    FText.Visible := IsText;
    FFont.Visible := IsText;
    FFill.Visible := IsText or ClosedShape;
    if IsText then begin
      FFill.Top := FStroke.Top;
      FFill.Caption := 'Text colour';
    end else begin
      FFill.Top := FNoFill.Top;
      FFill.Caption := 'Fill colour';
    end;
    FNoFill.Visible := ClosedShape;
    FNoStroke.Visible := ClosedShape;
    if ClosedShape then begin
      FNoFill.Enabled := (Obj.Get('fill','none')<>'none') and (Obj.Get('stroke','#233d43')<>'none');
      FNoStroke.Enabled := FNoFill.Enabled;
    end;
    FStroke.Visible := Shape;
    FWidthCaption.Visible := Shape;
    FWidth.Visible := Shape;
    if Shape then FWidth.Value := Obj.Get('width',0.3);
    FOpacityCaption.Visible := N>0;
    FOpacity.Visible := N>0;
    if Obj<>nil then FOpacity.Value := Obj.Get('opacity',1.0)*100 else FOpacity.Value := 100;
    FLeft.Visible := N>0;
    FRight.Visible := N>0;
    for Op:=Low(TOperation) to High(TOperation) do FOperations[Op].Visible := N>0;
    FOperations[opGroup].Enabled := Editor.CanGroup;
    FOperations[opUngroup].Enabled := K='group';
    if (N>1) and not Editor.CanGroup then FStatus.Caption := 'Group objects on the same side of the track.';
    if FLastRevision<>Editor.Revision then begin
      FLastRevision := Editor.Revision;
      if (ActiveBoard=Self) and FShowArtwork.Checked then PublishArtwork(True);
    end;
  finally
    FSync := False;
  end;
end;

procedure TSketchboardForm.ToolClick(Sender: TObject);
begin
  Editor.Choose(TTool(TControl(Sender).Tag));
  Editor.SetFocus;
end;

procedure TSketchboardForm.OperationClick(Sender: TObject);
begin
  Editor.Operate(TOperation(TControl(Sender).Tag));
  Editor.SetFocus;
end;

procedure TSketchboardForm.ChangePage(Sender: TObject);
var I: Integer; W,H: Double;
begin
  if FSync then Exit;
  I := FPage.ItemIndex;
  W := Editor.Doc.Arrays['page'].Floats[0];
  H := Editor.Doc.Arrays['page'].Floats[1];
  if Sender=FOrientation then Editor.Reframe(H,W)
  else if I>=0 then begin
    if W>=H then Editor.Reframe(Sizes[I,0],Sizes[I,1])
    else Editor.Reframe(Sizes[I,1],Sizes[I,0]);
  end;
end;

function TSketchboardForm.EditLabel(var Value: string): Boolean;
begin
  Result := InputQuery('Edit lettering','Text on the page',Value) and (Trim(Value)<>'');
  if Result and (UTF8Length(Value)>4096) then
    raise EConvertError.Create('A label can contain up to 4096 characters.');
end;

procedure TSketchboardForm.EditFont(Sender: TObject);
var D: TFontDialog; Obj: TJSONObject;
begin
  Obj := Editor.Selected;
  D := TFontDialog.Create(Self);
  try
    D.Font.Name := Obj.Strings['font'];
    D.Font.Size := Round(Obj.Floats['size']);
    if Obj.Get('bold',False) then D.Font.Style := [fsBold] else D.Font.Style := [];
    if D.Execute then Editor.SetFontInfo(D.Font.Name,D.Font.Size,fsBold in D.Font.Style);
  finally
    D.Free;
  end;
end;

procedure TSketchboardForm.EditColour(Sender: TObject);
var D: TColorDialog; K,S: string; RGB: LongInt;
begin
  if (Sender=FStroke) or (Sender=FNoStroke) then K:='stroke' else K:='fill';
  if (Sender=FNoFill) or (Sender=FNoStroke) then begin
    Editor.SetValue(K,TJSONString.Create('none'));
    Editor.SetFocus;
    Exit;
  end;
  if Sender=FPickColour then S := FPageColour.Text
  else S := Editor.Selected.Get(K,'#233d43');
  if S='none' then S:='#ffffff';
  D := TColorDialog.Create(Self);
  try
    RGB := StrToIntDef('$'+Copy(S,2,6),$ffffff);
    D.Color := RGBToColor((RGB shr 16) and 255,(RGB shr 8) and 255,RGB and 255);
    if D.Execute then begin
      RGB := ColorToRGB(D.Color);
      S := '#'+IntToHex(Red(RGB),2)+IntToHex(Green(RGB),2)+IntToHex(Blue(RGB),2);
      if Sender=FPickColour then FPageColour.Text := S
      else Editor.SetValue(K,TJSONString.Create(S));
    end;
  finally
    D.Free;
  end;
end;

procedure TSketchboardForm.EditNumber(Sender: TObject);
begin
  if FSync or (Editor=nil) then Exit;
  if Sender=FWidth then Editor.SetValue('width',TJSONFloatNumber.Create(FWidth.Value))
  else Editor.SetValue('opacity',TJSONFloatNumber.Create(FOpacity.Value/100));
end;

function TSketchboardForm.Confirm: Boolean;
begin
  if not Editor.Modified then Exit(True);
  case MessageDlg('Unsaved drawing','Save changes to '+FTitle+'?',mtConfirmation,
                  [mbYes,mbNo,mbCancel],0) of
    mrYes: Result := Save(False);
    mrNo: Result := True;
    else Result := False;
  end;
end;

procedure TSketchboardForm.StartDrawing(Linked: Boolean);
var D,Track: TJSONObject;
begin
  if not Confirm then Exit;
  D := NewDrawing;
  try
    if Linked and Assigned(FCapture) then begin
      Track := FCapture();
      try RefreshTrack(D,Track); finally Track.Free; end;
    end;
  except
    D.Free;
    raise;
  end;
  FFile := '';
  FTitle := 'Untitled';
  Editor.Replace(D);
end;

procedure TSketchboardForm.LoadFile(const FileName: string; Example: Boolean);
var D: TJSONObject;
begin
  if not Confirm then Exit;
  D := LoadDrawing(FileName);
  FTitle := ChangeFileExt(ExtractFileName(FileName),'');
  FFile := ExpandFileName(FileName);
  if SameText(ExtractFileExt(FFile),'.sk9') then begin
    FTitle := FTitle+' (SK9 page only)';
    FFile := '';
  end else if Example or SameFileName(FFile,ExampleFile) then begin
    FFile := '';
    FTitle := 'Willowbrook';
  end;
  Editor.Replace(D);
end;

function AskPath(Owner: TComponent; const Filter,Ext,Current: string): string;
var D: TSaveDialog;
begin
  Result := '';
  D := TSaveDialog.Create(Owner);
  try
    D.DefaultExt := Ext;
    D.Filter := Filter;
    D.FileName := ChangeFileExt(Current,'.'+Ext);
    D.Options := [ofOverwritePrompt,ofPathMustExist,ofEnableSizing];
    if not D.Execute then Exit;
    if not SameText(ExtractFileExt(D.FileName),'.'+Ext) then
      raise EConvertError.Create('Please use a .'+Ext+' filename.');
    if SameFileName(ExpandFileName(D.FileName),ExampleFile) then
      raise EConvertError.Create('Please save your own copy of the example.');
    Result := D.FileName;
  finally
    D.Free;
  end;
end;

function TSketchboardForm.Save(AsNew: Boolean): Boolean;
var Path: string;
begin
  Result := False;
  Path := FFile;
  if AsNew or not SameText(ExtractFileExt(Path),'.sketchboard') then begin
    if Path='' then Path:=FTitle;
    Path := AskPath(Self,FileMask,'sketchboard',Path);
  end;
  if Path='' then Exit;
  SaveDrawing(Editor.Doc,Path);
  FFile := Path;
  FTitle := ChangeFileExt(ExtractFileName(Path),'');
  Editor.MarkSaved;
  Result := True;
end;

procedure TSketchboardForm.WritePage(const Ext: string);
var Path: string;
begin
  Path := FFile;
  if Path='' then Path := FTitle;
  Path := AskPath(Self,UpperCase(Ext)+'|*.'+Ext,Ext,Path);
  if Path='' then Exit;
  Screen.Cursor := crHourGlass;
  try
    ExportDrawing(Editor.Doc,Path);
    FStatus.Caption := 'Exported '+Path;
  finally
    Screen.Cursor := crDefault;
  end;
end;

type
  TTemplateDialog = class(TForm)
  private
    FBoard: TSketchboardForm;
    FContent, FExtent, FMode: TComboBox;
    FSummary: TMemo;
    FPreview: TImage;
    FApply, FDetail: TButton;
    FPlan: TJSONObject;
    procedure UseDetail(Sender: TObject);
    procedure Preview(Sender: TObject);
  public
    constructor CreateFor(Board: TSketchboardForm);
    destructor Destroy; override;
  end;

constructor TTemplateDialog.CreateFor(Board: TSketchboardForm);
var
  Track: TJSONObject;
  CancelButton: TButton;

  function Choice(const Key, Text: string; X, W: Integer; const Values: array of string): TComboBox;
  var
    Value: string;
  begin
    Title(Self,Text,X,10,W,24,9,True);
    Result := TComboBox.Create(Self);
    Result.Name := Key;
    Result.Parent := Self;
    Result.SetBounds(X,36,W,30);
    Result.Style := csDropDownList;
    for Value in Values do
      case Value of
        'background': Result.Items.Add('All backgrounds');
        'group': Result.Items.Add('Template group');
        'control': Result.Items.Add('Control only');
        'combined': Result.Items.Add('Backgrounds and control');
        'selected': Result.Items.Add('Drawn templates');
        'shapes': Result.Items.Add('Background shapes');
        'boundary': Result.Items.Add('Export boundary');
      else
        Result.Items.Add(Value);
      end;
    Result.ItemIndex := 0;
  end;

begin
  inherited CreateNew(Board,1);
  FBoard := Board;
  Name := 'TemplateSelection';
  Caption := 'Choose templates and fit';
  Position := poOwnerFormCenter;
  BorderStyle := bsDialog;
  ClientWidth := 700;
  ClientHeight := 478;
  FContent := Choice('Templates','Draw',16,270,PlanContents);
  FMode := Choice('Mode','View',296,140,['Detail','Diagram']);
  FExtent := Choice('FitTo','Fit to',446,238,PlanExtents);
  FContent.ItemIndex := IndexStr('combined',PlanContents);
  FExtent.ItemIndex := IndexStr('selected',PlanExtents);
  if not Board.Editor.Doc.Nulls['track'] then begin
    Track := Board.Editor.Doc.Objects['track'];
    if Track.Integers['version']=2 then begin
      FContent.ItemIndex := IndexStr(Track.Strings['content'],PlanContents);
      FExtent.ItemIndex := IndexStr(Track.Strings['extent'],PlanExtents);
      FMode.ItemIndex := Ord(Track.Booleans['diagram']);
    end;
  end;
  FPreview := TImage.Create(Self);
  FPreview.Parent := Self;
  FPreview.SetBounds(16,80,400,330);
  FSummary := TMemo.Create(Self);
  FSummary.Name := 'Summary';
  FSummary.Parent := Self;
  FSummary.ReadOnly := True;
  FSummary.ScrollBars := ssAutoVertical;
  FSummary.SetBounds(432,80,252,330);
  FDetail := Btn(Self,'Use detail',16,428,120,0,@UseDetail);
  FDetail.Name := 'UseDetail';
  FApply := Btn(Self,'Apply and fit',434,428,134,0,nil);
  FApply.Name := 'ApplyPlan';
  FApply.ModalResult := mrOK;
  CancelButton := Btn(Self,'Cancel',580,428,104,0,nil);
  CancelButton.ModalResult := mrCancel;
  CancelButton.Cancel := True;
  FContent.OnChange := @Preview;
  FExtent.OnChange := @Preview;
  FMode.OnChange := @Preview;
  Preview(nil);
end;

destructor TTemplateDialog.Destroy;
begin
  FPlan.Free;
  inherited;
end;

procedure TTemplateDialog.UseDetail(Sender: TObject);
begin
  FMode.ItemIndex := 0;
  Preview(Sender);
end;

procedure TTemplateDialog.Preview(Sender: TObject);
var
  Draft: TJSONObject;
  Members, Bounds: TJSONArray;
  I: Integer;
  W,H,Zoom: Double;
  Bitmap: TBitmap;
begin
  FApply.Enabled := False;
  FDetail.Visible := FMode.ItemIndex=1;
  FreeAndNil(FPlan);
  FSummary.Clear;
  Bitmap := FPreview.Picture.Bitmap;
  Bitmap.SetSize(FPreview.Width,FPreview.Height);
  Bitmap.Canvas.Brush.Color := LightPanel;
  Bitmap.Canvas.FillRect(0,0,Bitmap.Width,Bitmap.Height);
  try
    FPlan := FBoard.FCapturePlan(PlanContents[FContent.ItemIndex],PlanExtents[FExtent.ItemIndex],FMode.ItemIndex=1);
    Draft := FBoard.Editor.Doc.Clone as TJSONObject;
    try
      RefreshTrack(Draft,FPlan,True);
      CheckDrawingSize(Length(Draft.AsJSON));
      Bounds := FPlan.Arrays['bounds'];
      Members := FPlan.Arrays['members'];
      FSummary.Lines.Add(FMode.Text+' / '+FContent.Text);
      FSummary.Lines.Add(Format('X   %g to %g mm',[Bounds.Floats[0]/100,Bounds.Floats[2]/100]));
      FSummary.Lines.Add(Format('Y   %g to %g mm',[Bounds.Floats[1]/100,Bounds.Floats[3]/100]));
      FSummary.Lines.Add('Drawn templates');
      for I := 0 to Members.Count-1 do FSummary.Lines.Add(Members.Strings[I]);
      W := Draft.Arrays['page'].Floats[0];
      H := Draft.Arrays['page'].Floats[1];
      Zoom := Min(Bitmap.Width/W,Bitmap.Height/H);
      PaintDrawing(Draft,Bitmap.Canvas,(Bitmap.Width-W*Zoom)/2,(Bitmap.Height-H*Zoom)/2,Zoom);
      FDetail.Visible := False;
      FApply.Enabled := True;
    finally
      Draft.Free;
    end;
  except
    on E: Exception do FSummary.Text := E.Message;
  end;
end;

procedure TSketchboardForm.ChooseTemplates;
var Dialog: TTemplateDialog;
begin
  if not Assigned(FCapturePlan) or Editor.Preview then Exit;
  Dialog := TTemplateDialog.CreateFor(Self);
  try
    if Dialog.ShowModal=mrOK then Editor.UpdateTrack(Dialog.FPlan,True);
  finally
    Dialog.Free;
  end;
end;

procedure TSketchboardForm.UpdateTrack;
var Track, Saved: TJSONObject;
begin
  if not Assigned(FCapture) or Editor.Preview then Exit;
  Saved := Editor.Doc.Find('track',jtObject) as TJSONObject;
  try
    if Assigned(Saved) and (Saved.Integers['version']=2) then begin
      if not Assigned(FCapturePlan) then
        raise ENoCalculatedTrack.Create('This host cannot refresh a template selection.');
      Track := FCapturePlan(Saved.Strings['content'],Saved.Strings['extent'],Saved.Booleans['diagram']);
    end else Track := FCapture();
  except
    on E: ENoCalculatedTrack do begin
      FStatus.Caption := E.Message;
      Exit;
    end;
  end;
  try
    Editor.UpdateTrack(Track);
    FStatus.Caption := 'Track refreshed in place. Use Fit drawing to paper if the plan extends beyond the sheet.';
  finally
    Track.Free;
  end;
end;

procedure TSketchboardForm.ClickAction(Sender: TObject);
var D: TOpenDialog; ID: Integer; Centre: TPoint;
begin
  ID := TControl(Sender).Tag;
  Centre := Point(Editor.Width div 2,Editor.Height div 2);
  case ID of
    acTitle: begin
      FEditingPage := False;
      Editor.Choose(stText);
      Editor.DrawStyle := dsTitle;
      StateChanged(Self);
    end;
    acPanel,acPage: begin
      if Editor.Preview then Editor.Preview := False;
      if ID=acPanel then FPanelHidden := not FPanelHidden
      else begin
        FEditingPage := FPanelHidden or not FEditingPage;
        FPanelHidden := False;
        if FEditingPage then ShowPage;
      end;
      StateChanged(Self);
    end;
    acNew: StartDrawing;
    acBlank: StartDrawing(False);
    acOpen,acImage:
      begin
        D := TOpenDialog.Create(Self);
        try
          D.Options := [ofFileMustExist,ofEnableSizing];
          if ID=acOpen then D.Filter := OpenMask
          else D.Filter := 'Pictures|*.png;*.jpg;*.jpeg;*.bmp';
          if D.Execute then begin
            if ID=acOpen then LoadFile(D.FileName)
            else Editor.PlacePicture(D.FileName);
          end;
        finally
          D.Free;
        end;
      end;
    acSave,acSaveAs: Save(ID=acSaveAs);
    acUndo,acRedo: Editor.Undo(ID=acRedo);
    acPreview: Editor.Preview := not Editor.Preview;
    acPNG: WritePage('png');
    acPDF: WritePage('pdf');
    acExample: LoadFile(ExampleFile,True);
    acUpdate: UpdateTrack;
    acTemplates: ChooseTemplates;
    acScenery: Editor.ClearSelection;
    acReturn: begin
      Close;
      if Owner is TForm then TForm(Owner).BringToFront;
      Exit;
    end;
    acRotateL: Editor.Rotate(-15);
    acRotateR: Editor.Rotate(15);
    acFit: Editor.Fit;
    acZoomIn: Editor.ZoomBy(1.25,Centre);
    acZoomOut: Editor.ZoomBy(0.8,Centre);
    acReframe: Editor.Reframe(Editor.Doc.Arrays['page'].Floats[0],Editor.Doc.Arrays['page'].Floats[1]);
  end;
  if Editor.CanFocus then Editor.SetFocus;
end;

procedure TSketchboardForm.FormKey(Sender: TObject; var Key: Word; Shift: TShiftState);
begin
  if (Key=VK_F6) or ((Key=VK_ESCAPE) and Editor.Preview) then begin
    Editor.Preview := not Editor.Preview;
    Key:=0;
    Exit;
  end;
  if not (ssCtrl in Shift) or (ActiveControl is TCustomEdit) then Exit;
  case Key of
    VK_N: StartDrawing;
    VK_S: Save(ssShift in Shift);
    VK_O: begin
      with TOpenDialog.Create(Self) do
      try
        Filter := OpenMask;
        if Execute then LoadFile(FileName);
      finally
        Free;
      end;
    end;
    VK_R: UpdateTrack;
    VK_Z,VK_Y: Editor.Undo((Key=VK_Y) or (ssShift in Shift));
    VK_A: Editor.SelectAll;
    VK_G: if ssShift in Shift then Editor.Operate(opUngroup) else Editor.Operate(opGroup);
    VK_D: Editor.Operate(opDuplicate);
    VK_0: Editor.Fit;
    else Exit;
  end;
  Key := 0;
end;

procedure TSketchboardForm.QueryExit(Sender: TObject; var MayClose: Boolean);
begin
  // The pad owns the linked form. Hiding it preserves its document and undo history.
  MayClose := (ActiveBoard=Self) or Confirm;
end;

function HasTrackpadArtwork: Boolean;
begin
  Result := (ActiveBoard<>nil) and not ActiveBoard.Editor.Doc.Nulls['track']
    and (ActiveBoard.Editor.Items.Count>0);
end;

procedure DrawTrackpadArtwork(Target: TCanvas; OriginX, OriginY, PixelsPerMMX, PixelsPerMMY: Double);
begin
  if HasTrackpadArtwork and ActiveBoard.FShowArtwork.Checked then
    PaintTrackpadArtwork(ActiveBoard.Editor.Doc,Target,OriginX,OriginY,PixelsPerMMX,PixelsPerMMY);
end;

procedure SetTrackpadVisibility(ShowItems: Boolean);
begin
  if ActiveBoard=nil then Exit;
  with ActiveBoard do begin
    if FShowArtwork.Checked=ShowItems then Exit;
    FSync := True;
    try FShowArtwork.Checked := ShowItems; finally FSync := False; end;
  end;
end;

procedure TSketchboardForm.PublishArtwork(VisibleOnPad: Boolean);
begin
  if (ActiveBoard<>Self) or not Assigned(FUpdateArtwork) then Exit;
  SetTrackpadVisibility(VisibleOnPad);
  FUpdateArtwork(VisibleOnPad and HasTrackpadArtwork);
end;

procedure TSketchboardForm.ArtworkClick(Sender: TObject);
begin
  if not FSync then PublishArtwork(FShowArtwork.Checked);
end;

procedure OpenSketchboard(Owner: TComponent; Capture: TCaptureTrack; UpdateArtwork: TUpdateArtwork;
  AllowBlank: Boolean; CapturePlan: TCapturePlan);
var Board: TSketchboardForm;
begin
  if ActiveBoard<>nil then begin
    ActiveBoard.Show;
    ActiveBoard.BringToFront;
    Exit;
  end;
  Board := TSketchboardForm.Create(Owner);
  try
    Board.FCapture := Capture;
    Board.FCapturePlan := CapturePlan;
    Board.FUpdateArtwork := UpdateArtwork;
    // An empty Trackpad must still allow Open and New blank.
    try
      Board.StartDrawing;
    except
      on E: ENoCalculatedTrack do begin
        if not AllowBlank then raise;
        Board.StateChanged(Board);
        Board.FStatus.Caption := E.Message;
      end;
    end;
    Board.Show;
    ActiveBoard := Board;
  except
    Board.Free;
    raise;
  end;
end;

function CanCloseSketchboard: Boolean;
begin
  Result := (ActiveBoard=nil) or ActiveBoard.Confirm;
end;

end.
