// SPDX-License-Identifier: GPL-3.0-or-later
program window_checks;
{$mode objfpc}{$H+}{$assertions on}

uses Interfaces, Forms, SysUtils, Types, Controls, Buttons, StdCtrls, Graphics, fpjson,
  LCLType, LCLIntf, LMessages, sbmodel, sbwindow, sbpaint;

const
  Block = '{"version":1,"page":[297,210],"placement":[0,0,1],"track":null,'+
    '"items":[{"kind":"rect","points":[[40,60],[100,80]],"fill":"#ac5348","stroke":"#143368"}]}';
var
  Window: TSketchboardForm;
  Redraws: Integer;
  OnPad: Boolean;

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
    Replace(NewDrawing);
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

procedure CheckWindow;
var
  Glyph: TBitmap;
  X,Y,N: Integer;
  Title: TControl;
  Doc: TJSONObject;
begin
  Window := TSketchboardForm.Create(nil);
  try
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
  Result := GetJSON('{"version":1,"rails":[[[0,0],[16000,5000]]],"sleepers":[]}') as TJSONObject;
end;

procedure Redraw(Visible: Boolean);
begin
  Inc(Redraws);
  OnPad := Visible;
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
