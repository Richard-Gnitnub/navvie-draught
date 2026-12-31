// SPDX-License-Identifier: GPL-3.0-or-later
program window_checks;
{$mode objfpc}{$H+}{$assertions on}

uses Interfaces, Classes, Forms, SysUtils, Types, Controls, Buttons, StdCtrls, Graphics, fpjson,
  LCLType, LCLIntf, LMessages, sbmodel, sbwindow, sbpaint;

const
  Block = '{"version":1,"page":[297,210],"placement":[0,0,1],"track":null,'+
    '"items":[{"kind":"rect","points":[[40,60],[100,80]],"fill":"#ac5348","stroke":"#143368"}]}';
var
  Window: TSketchboardForm;
  Redraws: Integer;
  OnPad,NoRails: Boolean;
  Captures: Integer;

function Control(Parent: TWinControl; const Caption: string): TControl;
var I: Integer; C: TControl;
begin
  for I:=0 to Parent.ControlCount-1 do begin
    C := Parent.Controls[I];
    if C.Visible and (C.Caption=Caption) then Exit(C);
    if C is TWinControl then begin
      Result := Control(TWinControl(C),Caption);
      if Assigned(Result) then Exit;
    end;
  end;
  Result := nil;
end;

function Button(const Caption: string): TButton;
begin
  Result := Control(Window,Caption) as TButton;
  Assert(Assigned(Result), Caption);
end;

procedure CheckPalette;
var
  Tile: TSpeedButton;
  Target: TPoint;
  CentreX,CentreY: Integer;

  // Real mouse messages toggle grouped speed buttons before their click handlers.
  procedure Tap(C: TControl; X,Y: Word);
  begin
    C.Perform(LM_LBUTTONDOWN,MK_LBUTTON,MakeLParam(X,Y));
    C.Perform(LM_LBUTTONUP,0,MakeLParam(X,Y));
  end;

  procedure Pick(const Name: string);
  var B: TControl;
  begin
    B := Control(Window,Name);
    Assert((B is TSpeedButton) and B.Enabled,'Missing tile '+Name);
    Tap(B,10,10);
  end;

begin
  with Window.Editor do begin
    Replace(NewDrawing(297,210));
    CentreX := Width div 2;
    CentreY := Height div 2;
    Pick('Rectangle');
    Pick('Field');
    Perform(LM_LBUTTONDOWN,MK_LBUTTON,MakeLParam(150,150));
    Perform(LM_LBUTTONUP,0,MakeLParam(250,225));
    Assert((Selected.Strings['fill']='#f2e9c8') and (Selected.Strings['stroke']='none')
      and Selected.Booleans['behind'],'Field style');
    Pick('Curve');
    Pick('Road');
    Tap(Window.Editor,170,190);
    Tap(Window.Editor,225,160);
    Tap(Window.Editor,300,220);
    Assert((Selected.Strings['stroke']='#fff5de') and (Selected.Floats['width']=9)
      and Selected.Booleans['behind'],'Road style');
    Pick('Text');
    Pick('Title');
    OnEditLabel := nil;
    Tap(Window.Editor,160,120);
    Assert((Selected.Strings['font']='DejaVu Serif') and (Selected.Integers['size']=34)
      and (Selected.Strings['fill']='#143e40'),'Title style');
    Button('Scenery').Click;
    Tile := Control(Window,'Goods shed') as TSpeedButton;
    Assert(Assigned(Tile) and not Tile.Glyph.Empty,'Missing shed tile');
    Target := Tile.ScreenToClient(ClientToScreen(Point(CentreX,CentreY)));
    Tile.Perform(LM_LBUTTONDOWN,MK_LBUTTON,MakeLParam(10,10));
    Tile.Perform(LM_MOUSEMOVE,MK_LBUTTON,MakeLParam(Word(Target.X),Word(Target.Y)));
    Assert(Placing and (Items.Count=3),'Tile drag committed early');
    Tile.Perform(LM_LBUTTONUP,0,MakeLParam(Word(Target.X),Word(Target.Y)));
    Assert((Items.Count=4) and not Placing and (Selected.Strings['kind']='group'),
      'Tile release failed');
    with SelectionBounds do
      Assert((Abs(Left-136.5)<0.25) and (Abs(Top-99)<0.25) and (Abs(Width-24)<0.01),
        'Incorrect tile or screen position');
    Button('Scenery').Click;
    Pick('Tree');
    Assert(Placing and (Items.Count=4),'Tile tap lost pending placement');
    Tap(Window.Editor,200,250);
    Assert((Items.Count=5) and not Placing and (Selected.Strings['kind']='group'),
      'Pick and place failed');
    ValidateDrawing(Doc);
  end;
end;

function Field(const Name: string): TEdit;
begin
  Result := Window.FindComponent(Name) as TEdit;
  Assert(Assigned(Result) and Result.IsVisible,Name);
end;

procedure CheckPaper;
const
  Names: array[0..6] of string = ('PageWidth','PageHeight','MarginLeft','MarginTop',
    'MarginRight','MarginBottom','GuideSpacing');
  Lower: array[0..6] of Double = (50,50,0.5,0.5,0.5,0.5,5);
  Upper: array[0..6] of Double = (10000,10000,100,100,100,100,250);
var I: Integer; Before: string; Rev: QWord;

  procedure Refuse(const Value,Message: string);
  var Previous: string;
  begin
    Previous := Field(Names[I]).Text;
    Before := Window.Editor.Doc.AsJSON;
    Rev := Window.Editor.Revision;
    Field(Names[I]).Text := Value;
    Button('Apply page').Click;
    Assert((Before=Window.Editor.Doc.AsJSON) and (Rev=Window.Editor.Revision),Names[I]);
    Assert(Assigned(Control(Window,Message)),Message);
    Assert(Field(Names[I]).Text=Previous,'Invalid entry left in panel');
  end;

  procedure Apply(Value: Double);
  begin
    Field(Names[I]).Text := FloatToStr(Value);
    Button('Apply page').Click;
    case I of
      0,1: Assert(Window.Editor.Doc.Arrays['page'].Floats[I]=Value);
      2..5: Assert(Window.Editor.Doc.Objects['paper'].Arrays['margins'].Floats[I-2]=Value);
      6: Assert(Window.Editor.Doc.Objects['paper'].Floats['spacing']=Value);
    end;
    Assert(StrToFloat(Field(Names[I]).Text)=Value);
  end;

var Message: string;
begin
  Button('Landscape').Click;
  Button('Undo').Click;
  Rev := Window.Editor.Revision;
  Button('Page setup').Click;
  Button('Apply page').Click;
  Assert((Rev=Window.Editor.Revision) and not Window.Editor.Modified and
    (Window.Editor.RedoStack.Count=1) and (Window.Editor.Doc.Count=5),'Unchanged page altered history');
  for I:=0 to 6 do begin
    case I of
      0,1: Message := 'Page size must be 50 to 10000 mm.';
      2..5: Message := 'Margins must be 0.5 to 100 mm.';
      6: Message := 'Guide spacing must be 5 to 250 mm.';
    end;
    Apply(Lower[I]);
    Refuse(FloatToStr(Lower[I]-0.01),Message);
    Apply(Upper[I]);
    Refuse(FloatToStr(Upper[I]+0.01),Message);
    Refuse('abc',Message);
  end;
  try
    ExportDrawing(Window.Editor.Doc,'build/oversize.png');
    Assert(False,'Unbounded raster export');
  except
    on E: EConvertError do Assert(Pos('64 megapixels',E.Message)>0);
  end;
  Field('PageWidth').Text := '1010';
  Field('PageHeight').Text := '300';
  Button('Apply page').Click;
  Button('Done').Click;
  Button('Landscape').Click;
  Button('Page setup').Click;
  Assert((Field('PageWidth').Text='300') and (Field('PageHeight').Text='1010'));
  Button('Hide panel').Click;
  Application.ProcessMessages;
  Assert(not TEdit(Window.FindComponent('PageWidth')).IsVisible);
  Button('Show panel').Click;
  Assert(Field('PageWidth').Text='300');
  SaveDrawing(Window.Editor.Doc,'build/sheet.sketchboard');
  Before := Window.Editor.Doc.FormatJSON(AsCompressedJSON);
  Window.Editor.MarkSaved;
  Window.LoadFile('build/sheet.sketchboard');
  Assert(Before=Window.Editor.Doc.FormatJSON(AsCompressedJSON));
  Assert((Field('MarginRight').Text='100') and (Field('GuideSpacing').Text='250'));
  Button('Done').Click;
end;

procedure CheckPaperColour;
var Img: TPortableNetworkGraphic;
begin
  Button('New').Click;
  Button('Page setup').Click;
  Field('PageWidth').Text := '50';
  Field('PageHeight').Text := '50';
  Field('PageColour').Text := '#a0c0e0';
  Button('Apply page').Click;
  Field('PageColour').Text := '#abcd';
  Button('Apply page').Click;
  Assert(Field('PageColour').Text='#a0c0e0');
  Window.Editor.MarkSaved;
  SaveDrawing(Window.Editor.Doc,'build/colour.sketchboard');
  Window.LoadFile('build/colour.sketchboard');
  Assert(Field('PageColour').Text='#a0c0e0');
  ExportDrawing(Window.Editor.Doc,'build/colour.png');
  ExportDrawing(Window.Editor.Doc,'build/colour.pdf');
  Img := TPortableNetworkGraphic.Create;
  try
    Img.LoadFromFile('build/colour.png');
    Assert(ColorToRGB(Img.Canvas.Pixels[100,100])=RGBToColor(160,192,224),'Wrong paper colour');
  finally
    Img.Free;
  end;
  Button('Done').Click;
end;

procedure CheckGuides;
var Guides,Snap: TCheckBox; X,Y: Integer; Scale: Double;

  procedure DrawLine;
  begin
    with Window.Editor do begin
      TSpeedButton(Control(Window,'Line')).Click;
      Perform(LM_LBUTTONDOWN,MK_LBUTTON,MakeLParam(X,Y));
      Perform(LM_LBUTTONUP,0,MakeLParam(X+Round(35*Scale),Y+Round(24*Scale)));
      with SelectionBounds do
        Assert((Left=40) and (Top=60) and (Right=80) and (Bottom=80),'Guide snap');
    end;
  end;

begin
  Button('New').Click;
  Button('Page setup').Click;
  Guides := Control(Window,'Show guides') as TCheckBox;
  Snap := Control(Window,'Snap to guides') as TCheckBox;
  Assert(Assigned(Guides) and Assigned(Snap),'Guide controls');
  Guides.Checked := True;
  Snap.Checked := True;
  Field('GuideSpacing').Text := '20';
  Button('Apply page').Click;
  with Window.Editor do begin
    Scale := (Width-60)/260;
    X := 30+Round(42*Scale);
    Y := Height div 2-Round(33*Scale);
    DrawLine;
    Guides.Checked := False;
    Button('Apply page').Click;
    Assert(Snap.Checked and not Guides.Checked);
    DrawLine;
    Assert(Items.Count=2);
    SaveDrawing(Doc,'build/guides.sketchboard');
    MarkSaved;
    Window.LoadFile('build/guides.sketchboard');
    Assert(Snap.Checked and not Guides.Checked);
    Snap.Checked := False;
    Button('Apply page').Click;
    Button('Undo').Click;
    Assert(Snap.Checked);
    Button('Redo').Click;
    Assert(not Snap.Checked);
    MarkSaved;
  end;
  Button('Done').Click;
end;

type
  TLettering = class
    function Rename(var S: string): Boolean;
  end;

function TLettering.Rename(var S: string): Boolean;
begin
  S := 'Mill Lane';
  Result := True;
end;

procedure CheckFractionalPage(const Size: string);
const Path = 'build/fractional.sketchboard';
var W,H: Double; Artwork: string; Rev: QWord;
begin
  with Window.Editor do begin
    Replace(ParseDrawing(StringReplace(Block,'297,210',Size,[])));
    W := Doc.Arrays['page'].Floats[0];
    H := Doc.Arrays['page'].Floats[1];
    Artwork := Items.AsJSON;
    SaveDrawing(Doc,Path);
    Window.LoadFile(Path);
    Button('Page setup').Click;
    Rev := Revision;
    Button('Apply page').Click;
    Assert((Revision=Rev) and not Modified,'Unchanged fractional page altered history');
    Field('MarginLeft').Text := '3';
    Button('Apply page').Click;
    Assert((Doc.Find('paper')<>nil) and (Doc.Objects['paper'].Arrays['margins'].Floats[0]=3),
      'Margin rejected on fractional page');
    Assert((Doc.Arrays['page'].Floats[0]=W) and (Doc.Arrays['page'].Floats[1]=H),
      'Margin edit changed page size');
    Assert(Items.AsJSON=Artwork,'Margin edit refitted artwork');
    Button('Done').Click;
    MarkSaved;
  end;
end;

procedure CheckFractionalSettings;
const Path = 'build/fractional-settings.sketchboard';
var Sheet: TJSONObject; Rev: QWord; Settings: string;
begin
  Sheet := ParseDrawing(StringReplace(Block,'297,210','100.12345678901234,100',[]));
  try
    Sheet.Add('paper',PaperSettings(Sheet));
    Sheet.Objects['paper'].Arrays['margins'].Floats[1] := 5.123456789012345;
    Sheet.Objects['paper'].Floats['spacing'] := 25.12345678901234;
    SaveDrawing(Sheet,Path);
  finally
    Sheet.Free;
  end;
  Window.LoadFile(Path);
  with Window.Editor do begin
    Button('Page setup').Click;
    Settings := Doc.Objects['paper'].AsJSON;
    Rev := Revision;
    Button('Apply page').Click;
    Assert((Revision=Rev) and not Modified,'Unchanged fractional settings altered history');
    Field('PageWidth').Text := '120';
    Button('Apply page').Click;
    Assert((Doc.Arrays['page'].Floats[0]=120) and (Doc.Objects['paper'].AsJSON=Settings),
      'Resize changed fractional settings');
    Button('Done').Click;
    MarkSaved;
  end;
end;

procedure CheckTitle;
var Prompt: TLettering;
begin
  Window.Editor.Replace(ParseDrawing(StringReplace(Block,'297,210','25,49',[])));
  Button('Page setup').Click;
  Assert((Field('PageWidth').Text='25') and (Field('PageHeight').Text='49'));
  Field('MarginLeft').Text := '3';
  Button('Apply page').Click;
  Assert(Window.Editor.Doc.Objects['paper'].Arrays['margins'].Floats[0]=3);
  Field('PageWidth').Text := '49';
  Button('Apply page').Click;
  Assert(Field('PageWidth').Text='25');
  Button('Add title').Click;
  with Window.Editor do begin
    Prompt := TLettering.Create;
    try
      OnEditLabel := nil;
      Perform(LM_LBUTTONDOWN,MK_LBUTTON,MakeLParam(343,215));
      Perform(LM_LBUTTONUP,0,MakeLParam(343,215));
      Assert((Selected.Strings['kind']='text') and (Selected.Integers['size']=34));
      OnEditLabel := @Prompt.Rename;
      Button('Edit text').Click;
      SaveDrawing(Doc,'build/small.sketchboard');
      MarkSaved;
      Window.LoadFile('build/small.sketchboard');
      Assert((Doc.Arrays['page'].Floats[0]=25) and (Doc.Arrays['page'].Floats[1]=49));
      Assert(Items.Objects[1].Strings['text']='Mill Lane');
    finally
      OnEditLabel := nil;
      Prompt.Free;
    end;
  end;
end;

procedure CheckWindow;
var
  Glyph: TBitmap;
  X,Y,N: Integer;
  Title: TControl;
  Doc: TJSONObject;
begin
  Window := TSketchboardForm.Create(nil);
  try
    with Window.Editor do
      Assert((Doc.Arrays['page'].Floats[0]=260) and (Doc.Arrays['page'].Floats[1]=180)
        and Doc.Nulls['track'] and (Items.Count=0) and not Modified, 'New blank page');
    Window.Show;
    Application.ProcessMessages;
    CheckPaper;
    CheckPaperColour;
    CheckGuides;
    CheckFractionalPage('100.12345678901234,100');
    CheckFractionalPage('49,25.12345678901234');
    CheckFractionalSettings;
    CheckTitle;
    Window.LoadFile('examples/willowbrook.sketchboard',True);
    Window.Show;
    Application.ProcessMessages;
    Title := Control(Window,'Willowbrook');
    Assert(Assigned(Title) and (Title.Left+Title.Width<=Button('Preview').Left),'Header overlaps Preview');
    Glyph := (Control(Window,'Rectangle') as TSpeedButton).Glyph;
    N := 0;
    for Y:=0 to Glyph.Height-1 do
      for X:=0 to Glyph.Width-1 do
        if Glyph.Canvas.Pixels[X,Y]<>Glyph.Canvas.Pixels[0,0] then Inc(N);
    Assert(N>40,'Missing rectangle icon');
    Assert((Window.Editor.Items.Count=36) and (Control(Window,'Refresh track')=nil));
    Assert((Control(Window,'Show on Trackpad')=nil) and (Control(Window,'Back to Trackpad')=nil));
    Button('Preview').Click;
    Assert(Window.Editor.Preview);
    Button('Edit page').Click;
    Assert(not Window.Editor.Preview);
    Window.Editor.Replace(ParseDrawing(Block));
    Window.Editor.SelectAll;
    Button('No fill').Click;
    Assert((Window.Editor.Selected.Strings['fill']='none') and not Button('No outline').Enabled);
    Button('Undo').Click;
    Assert(not Window.Editor.Modified);
    Window.Editor.SelectAll;
    Button('No outline').Click;
    Assert((Window.Editor.Selected.Strings['stroke']='none') and not Button('No fill').Enabled);
    Button('Landscape').Click;
    Assert(Window.Editor.Doc.Arrays['page'].Integers[0]=210);
    Assert(Window.Editor.Doc.Arrays['page'].Integers[1]=297);
    ExportDrawing(Window.Editor.Doc,'build/portrait.pdf');
    ExportDrawing(Window.Editor.Doc,'build/portrait.png');
    SaveDrawing(Window.Editor.Doc,'build/portrait.sketchboard');
    Doc := LoadDrawing('build/portrait.sketchboard');
    try
      Assert(Doc.Arrays['items'].Objects[0].Strings['stroke']='none');
      Assert(Doc.Arrays['items'].Objects[0].Strings['fill']='#ac5348');
      Assert(Doc.Arrays['page'].Integers[1]=297);
    finally
      Doc.Free;
    end;
    CheckPalette;
  finally
    Window.Free;
  end;
end;

function ReadPlan: TJSONObject;
begin
  Inc(Captures);
  if NoRails then raise ENoCalculatedTrack.Create('No calculated track available.');
  Result := GetJSON('{"version":1,"rails":[[[0,0],[16000,5000]]],"sleepers":[]}') as TJSONObject;
end;

procedure Redraw(Visible: Boolean);
begin
  Inc(Redraws);
  OnPad := Visible;
end;

procedure CheckSavedPages;
const
  Path = 'build/saved.SK9';
  Index = '<Document><DefaultPageWidth>260</DefaultPageWidth>'+
    '<DefaultPageHeight>180</DefaultPageHeight></Document>';
  Narrow = '<Page Index="1"><PageWidth>297</PageWidth><PageHeight>210</PageHeight>'+
    '<PageColor>$00E0C0A0</PageColor><MarginLeft>3</MarginLeft><MarginTop>4</MarginTop>'+
    '<MarginRight>6</MarginRight><MarginBottom>7</MarginBottom><GridSize>15</GridSize>'+
    '<SnapToGrid>True</SnapToGrid><ShowMargins>True</ShowMargins></Page>';
  Wide = '<Page Index="1"><PageWidth>1010</PageWidth><PageHeight>300</PageHeight>'+
    '<Item><PageWidth>10</PageWidth></Item></Page>';
var Original: string; Rejected: Boolean; Rev: QWord;

  // Synthetic named streams. Page precedes index in the directory.
  procedure MakeSheet(const Page: string);
  const Header = 'STOR'#1#1;
  var S: TMemoryStream;
    procedure Entry(Offset,Size: Integer; const Name: string);
    begin
      S.WriteQWord(Offset);
      S.WriteQWord(Size);
      S.WriteDWord(Length(Name));
      S.WriteBuffer(Name[1],Length(Name));
    end;
  begin
    S := TMemoryStream.Create;
    try
      S.WriteBuffer(Header[1],6);
      S.WriteQWord(14);
      S.WriteDWord(2);
      Entry(79+Length(Index),Length(Page),'Page0001.xml');
      Entry(79,Length(Index),'Index.xml');
      S.WriteBuffer(Index[1],Length(Index));
      S.WriteBuffer(Page[1],Length(Page));
      SetString(Original,PChar(S.Memory),S.Size);
      S.SaveToFile(Path);
    finally
      S.Free;
    end;
  end;

  procedure Unchanged;
  var S: TStringStream;
  begin
    S := TStringStream.Create('');
    try
      S.LoadFromFile(Path);
      Assert(S.DataString=Original,'Changed SK9 input');
    finally
      S.Free;
    end;
  end;

  procedure Refuse(const Page: string);
  begin
    MakeSheet(Page);
    Rejected := False;
    try Window.LoadFile(Path); except on E: EConvertError do Rejected := True; end;
    Assert(Rejected and (Window.Editor.Revision=Rev),'Replaced drawing on invalid SK9');
    Unchanged;
  end;

begin
  Button('Page setup').Click;
  MakeSheet(Narrow);
  Window.LoadFile(Path);
  Unchanged;
  with Window.Editor.Doc do begin
    Assert((Arrays['page'].Floats[0]=297) and (Arrays['page'].Floats[1]=210));
    Assert(Objects['paper'].Strings['colour']='#A0C0E0');
  end;
  Assert(Pos('page only',Window.Caption)>0,'Scope of SK9 import not shown');
  Assert((Field('PageWidth').Text='297') and (Field('PageHeight').Text='210'));
  Assert((Field('MarginLeft').Text='3') and (Field('MarginTop').Text='4') and
    (Field('MarginRight').Text='6') and (Field('MarginBottom').Text='7'),'SK9 margins');
  Assert(Field('GuideSpacing').Text='15','SK9 guide spacing');
  Assert((Control(Window,'Snap to guides') as TCheckBox).Checked);
  Assert((Control(Window,'Show guides') as TCheckBox).Checked);
  MakeSheet(Wide);
  Window.LoadFile(Path);
  Unchanged;
  with Window.Editor.Doc do begin
    Assert((Arrays['page'].Floats[0]=1010) and (Arrays['page'].Floats[1]=300));
    Assert(Nulls['track'] and not HasTrackpadArtwork and (Window.Editor.Items.Count=0));
    Assert(Objects['paper'].Strings['colour']='#ffffff');
  end;
  Assert((Field('PageWidth').Text='1010') and (Field('PageHeight').Text='300'));
  Assert((Field('MarginLeft').Text='5') and (Field('GuideSpacing').Text='20'));
  Assert(not (Control(Window,'Snap to guides') as TCheckBox).Checked);
  Assert(not (Control(Window,'Show guides') as TCheckBox).Checked);
  Button('New').Click;
  Assert(not Window.Editor.Doc.Nulls['track']);
  Window.LoadFile(Path);
  Assert(Window.Editor.Doc.Nulls['track']);
  Rejected := False;
  try SaveDrawing(Window.Editor.Doc,Path); except on E: EConvertError do Rejected := True; end;
  Assert(Rejected,'Allowed JSON over SK9');
  Unchanged;
  Rev := Window.Editor.Revision;
  Refuse('<Page Index="1"><PageWidth>26</PageWidth></Page>');
  Refuse('<!DOCTYPE Page>'+Wide);
  Refuse(Wide+'<broken');
  Refuse('<Page Index="1"><IsDefaultPage>maybe</IsDefaultPage>'+
    '<PageWidth>200</PageWidth><PageHeight>140</PageHeight></Page>');
  MakeSheet('<Page Index="1"><IsDefaultPage>True</IsDefaultPage>'+
    '<SnapToGrid>True</SnapToGrid><ShowMargins>False</ShowMargins>'+
    '<PageWidth>400</PageWidth><PageHeight>200</PageHeight></Page>');
  Window.LoadFile(Path);
  Assert((Field('PageWidth').Text='260') and (Field('PageHeight').Text='180'));
  Assert((Control(Window,'Snap to guides') as TCheckBox).Checked,'SK9 snap with guides hidden');
  Assert(not (Control(Window,'Show guides') as TCheckBox).Checked,'SK9 guides hidden');
  Button('Done').Click;
end;

procedure CheckLink;
var
  Pad: TForm;
  Toggle: TCheckBox;
  Count: Integer;
begin
  Pad := TForm.CreateNew(nil);
  try
    OpenSketchboard(Pad,@ReadPlan,@Redraw);
    Window := Pad.FindComponent('OpenSketchboardForm') as TSketchboardForm;
    Assert((Captures=1) and (not Window.Editor.Doc.Nulls['track']));
    Button('New blank').Click;
    Assert((Captures=1) and Window.Editor.Doc.Nulls['track'] and (Window.Editor.Items.Count=0));
    Button('New').Click;
    Assert((Captures=2) and not Window.Editor.Doc.Nulls['track']);
    Window.LoadFile('build/portrait.sketchboard');
    Assert((Captures=2) and Window.Editor.Doc.Nulls['track'] and
      (Window.Editor.Doc.Arrays['page'].Integers[1]=297) and (Window.Editor.Items.Count=1));
    Window.LoadFile('examples/willowbrook.sketchboard',True);
    Assert((Captures=2) and (Window.Editor.Doc.Objects['track'].Arrays['rails'].Count>1));
    CheckSavedPages;
    Toggle := Control(Window,'Show on Trackpad') as TCheckBox;
    Assert(Assigned(Toggle) and Toggle.Checked, 'Artwork default off');
    Window.Editor.Replace(ParseDrawing(Block));
    Assert(not Toggle.Enabled and not HasTrackpadArtwork, 'Unplaced art projected');
    Button('Refresh track').Click;
    Assert(Toggle.Enabled and OnPad and HasTrackpadArtwork, 'Refresh lost artwork');
    Count := Redraws;
    Window.Editor.SelectAll;
    Button('+').Click;
    Button('Fit page').Click;
    Assert(Redraws=Count, 'View or selection redrew trackpad');
    Toggle.Checked := False;
    Assert(not OnPad and (Redraws=Count+1), 'Checkbox did not hide artwork once');
    Button('Rotate +15°').Click;
    Assert((Redraws=Count+1) and not OnPad, 'Hidden edit redrew trackpad');
    SetTrackpadVisibility(True);
    Assert(Toggle.Checked and (Redraws=Count+1), 'Trackpad toggle called itself');
    Button('Undo').Click;
    Button('Redo').Click;
    Assert(OnPad and (Redraws=Count+3), 'Undo or redo missed redraw');
    Button('Back to Trackpad').Click;
    Assert(not Window.Visible and HasTrackpadArtwork, 'Lost on return');
    OpenSketchboard(Pad,@ReadPlan,@Redraw);
    Assert(Window.Visible and (Window.Editor.UndoStack.Count=2), 'Lost undo history');
    Window.Editor.MarkSaved;
    Button('New').Click;
    Assert(not OnPad and not HasTrackpadArtwork, 'Stale artwork after New');
  finally
    Pad.Free;
  end;
  Assert(CanCloseSketchboard and not HasTrackpadArtwork, 'Stale owner');
  NoRails := True;
  Pad := TForm.CreateNew(nil);
  try
    OpenSketchboard(Pad,@ReadPlan,@Redraw);
    Window := Pad.FindComponent('OpenSketchboardForm') as TSketchboardForm;
    Assert(Window.Visible and Window.Editor.Doc.Nulls['track'] and not Window.Editor.Modified);
    Assert(Assigned(Control(Window,'No calculated track available.')));
    Window.LoadFile('build/portrait.sketchboard');
    Assert(Window.Editor.Items.Count=1);
  finally
    Pad.Free;
  end;
end;

begin
  Application.Initialize;
  Application.CaptureExceptions := False;
  CheckWindow;
  CheckLink;
  WriteLn('PASS  field, road and title styles, scenery tile drag and pick-and-place');
  WriteLn('PASS  Trackpad checkbox, refresh, redraw counts, hidden edits, return, history and replacement');
  WriteLn('PASS  real window, header, tool icon, preview, fill, outline, portrait export and reopen');
end.
