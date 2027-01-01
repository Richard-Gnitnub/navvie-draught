// SPDX-License-Identifier: GPL-3.0-or-later
program paint_checks;

{$mode objfpc}{$H+}{$assertions on}{$codepage utf8}

uses Interfaces, Classes, SysUtils, Types, Graphics, FPImage, FPReadPNG,
  Process, fpjson, sbmodel, sbpaint;

const
  // A 3x1 RGBA strip with opaque, half-transparent and clear red samples.
  Red = 'iVBORw0KGgoAAAANSUhEUgAAAAMAAAABCAYAAAAb4BS0AAAAEklEQVR4nGP4z8DwH4gbgJgBACNsBH1qIcB0AAAAAElFTkSuQmCC';
  Scene = '{"version":1,"page":[80,60],"placement":[5,30,1],"track":{"version":1,' +
    '"rails":[[[0,1000],[6500,1000]]],"sleepers":[[[700,1200],[900,1200],[900,800],[700,800]]]},' +
    '"items":[{"kind":"rect","stroke":"none","fill":"#226699","behind":true,"points":[[2,17],[20,23]]},' +
    '{"kind":"ellipse","stroke":"none","fill":"#ffcc33","points":[[27,18],[23,22]]},' +
    '{"kind":"group","transform":[1,0,0,1,40,10],"opacity":0.5,"items":[' +
    '{"kind":"image","transform":[0,1,-1,0,0,0],"points":[[0,0],[15,5]],"data":"' + Red + '"}]},' +
    '{"kind":"curve","stroke":"#ff0000","width":0.6,"points":[[5,45],[10,35],[15,45]]},' +
    '{"kind":"polygon","stroke":"none","fill":"#0055aa","points":[[25,45],[35,45],[35,35]]},' +
    '{"kind":"text","font":"DejaVu Sans","size":18,"bold":true,"fill":"#112233",' +
    '"transform":[0,1,-1,0,70,25],"points":[[0,0]],"text":"Café\nRail"}]}';
  DiagramPDF = 'build/paint/diagram.pdf';
  ScenePDF = 'build/paint/scene.pdf';
  PNGName = 'build/paint/willowbrook.png';
  PDFName = 'build/paint/willowbrook.pdf';

procedure CheckProjectedPaths;
const
  // At 10 pixels/mm these X coordinates fall one 24-bit wrap away from the view.
  Drawing = '{"version":1,"page":[25,25],"placement":[0,0,1],"track":null,"items":[' +
    '{"kind":"rect","fill":"#ff0000","stroke":"none","points":[[1677731.6,1],[1677739.6,9]]},' +
    '{"kind":"rect","fill":"#0000ff","stroke":"none","points":[[-1677711.6,11],[1677739.6,15]]},' +
    '{"kind":"line","width":1,"stroke":"#ff0000","points":[[-1677711.6,20],[1677739.6,20]]},' +
    '{"kind":"line","width":1,"stroke":"#000000","transform":[1,1,0,1,0,10],' +
    '"points":[[-1677711.6,0],[1677739.6,0]]}]}';
var
  Doc: TJSONObject;
  B: TBitmap;
begin
  Doc := ParseDrawing(Drawing);
  B := TBitmap.Create;
  try
    B.SetSize(250,250);
    PaintDrawing(Doc, B.Canvas, 0, 0, 10);
    Assert(B.Canvas.Pixels[140,50] = clWhite, 'Off-page rectangle wrapped into view');
    Assert((B.Canvas.Pixels[5,130] = clBlue) and (B.Canvas.Pixels[245,130] = clBlue),
      'Clipping lost a fill across the viewport');
    Assert((B.Canvas.Pixels[5,200] = clRed) and (B.Canvas.Pixels[245,200] = clRed),
      'Clipping lost a stroke across the viewport');
    // The shear puts this line at y = x + 100 pixels. Clamping endpoints loses the offset.
    Assert((B.Canvas.Pixels[120,220] = clBlack) and (B.Canvas.Pixels[180,180] = clWhite),
      'Clipping changed a transformed diagonal');
  finally
    B.Free;
    Doc.Free;
  end;
end;

procedure CheckDiagram;
const
  Drawing = '{"version":1,"page":[80,60],"placement":[5,40,1],"items":[],' +
    '"track":{"version":2,"content":"group","extent":"selected","diagram":true,' +
    '"members":["2 (ID 9)","3 (ID 10)","4 (ID 11)"],"bounds":[0,-300,6500,1500],"sleepers":[],' +
    '"rails":[[[0,0],[6500,0]],[[0,500],[6500,500]],[[0,1000],[6500,1000]],[[0,1500],[6500,1500]],' +
    '[[0,200],[6500,200]],[[0,-300],[6500,-300]]]}}';
var
  Doc: TJSONObject;
  B: TBitmap;
begin
  Doc := ParseDrawing(Drawing);
  B := TBitmap.Create;
  try
    B.SetSize(800,600);
    PaintDrawing(Doc,B.Canvas,0,0,10);
    Assert(B.Canvas.Pixels[250,375] <> clWhite, 'First diagram missing');
    Assert(B.Canvas.Pixels[250,275] <> clWhite, 'Second diagram missing');
    Assert(B.Canvas.Pixels[250,325] = clWhite, 'Diagram joined separate templates');
    ExportDrawing(Doc, DiagramPDF);
    // Opposite winding must not erase the 0 to 2 mm overlap with the first template.
    Assert(B.Canvas.Pixels[250,420] <> clWhite, 'Third diagram missing');
    Assert(B.Canvas.Pixels[250,390] <> clWhite, 'Overlapping diagrams cancelled');
    Doc.Objects['track'].Booleans['diagram'] := False;
    PaintDrawing(Doc,B.Canvas,0,0,10);
    Assert(B.Canvas.Pixels[250,375] = clWhite, 'Detail filled in');
    Assert(B.Canvas.Pixels[250,350] <> clWhite, 'Detail rail missing');
  finally
    B.Free;
    Doc.Free;
  end;
end;

procedure CheckScene;
var
  Doc: TJSONObject;
  B: TBitmap;
  Size: TPoint;
  X, Y, Dark: Integer;

  procedure Expect(I, J: Integer; Color: TColor);
  begin
    Assert(B.Canvas.Pixels[I,J] = Color, Format('Expected %x at %d,%d. Found %x',
      [Color, I, J, B.Canvas.Pixels[I,J]]));
  end;

begin
  Doc := ParseDrawing(Scene);
  B := TBitmap.Create;
  try
    B.SetSize(820,620);
    B.Canvas.Brush.Color := clGray;
    B.Canvas.FillRect(0,0,820,620);
    PaintDrawing(Doc, B.Canvas, 0, 0, 10);
    Expect(801,601,clGray);
    Expect(35,75,clWhite);
    Expect(80,190,RGBToColor($22,$66,$99));
    Expect(130,190,RGBToColor($ca,$bc,$aa));
    Expect(130,200,RGBToColor($26,$38,$3d));
    Expect(250,200,RGBToColor($ff,$cc,$33));
    Expect(351,101,RGBToColor(255,127,127));
    Expect(375,175,RGBToColor(255,191,191));
    Expect(375,225,clWhite);
    Expect(420,110,clWhite);
    Expect(100,400,clRed);
    Expect(100,449,clWhite);
    Expect(340,420,RGBToColor(0,$55,$aa));
    Size := LabelSize(Doc.Arrays['items'].Objects[5]);
    Assert((Size.X > 900) and (Size.X < 2500) and (Size.Y > 1100) and (Size.Y < 2000));
    // The two lines must rotate into separate columns to the left of x = 70 mm.
    for X := 0 to 1 do begin
      Dark := 0;
      for Y := 255 to 360 do
        if B.Canvas.Pixels[665-X*75,Y] <> clWhite then Inc(Dark);
      Assert(Dark > 10, 'Missing rotated text column');
    end;
    ExportDrawing(Doc, ScenePDF);
    // A zoomed page is larger than the target. Only a small viewport is needed.
    B.SetSize(120,120);
    PaintDrawing(Doc, B.Canvas, -24940, -19940, 1000);
    Expect(60,60,RGBToColor($ff,$cc,$33));
  finally
    B.Free;
    Doc.Free;
  end;
end;

procedure CheckRenderedPDF;
var
  PNG: TPortableNetworkGraphic;
  Log: string;
  procedure Expect(X,Y,R,G,B: Integer);
  var Sample: TColor;
  begin
    Sample := PNG.Canvas.Pixels[X,Y];
    Assert((Abs(Graphics.Red(Sample)-R)<=1) and (Abs(Green(Sample)-G)<=1) and
      (Abs(Blue(Sample)-B)<=1), Format('PDF colour mismatch at %d,%d',[X,Y]));
  end;
begin
  Assert(RunCommand('pdftoppm',['-r','254','-png','-singlefile',ScenePDF,'build/paint/rendered'],Log),Log);
  PNG := TPortableNetworkGraphic.Create;
  try
    PNG.LoadFromFile('build/paint/rendered.png');
    Assert((Abs(PNG.Width-800)<=2) and (Abs(PNG.Height-600)<=2));
    Expect(80,190,$22,$66,$99);
    Expect(130,190,$ca,$bc,$aa);
    Expect(130,200,$26,$38,$3d);
    Expect(250,200,$ff,$cc,$33);
    Expect(375,175,255,191,191);
    Expect(100,400,255,0,0);
    Expect(340,420,0,$55,$aa);
    Assert(RunCommand('pdftoppm',['-r','254','-png','-singlefile',DiagramPDF,'build/paint/diagram'],Log),Log);
    PNG.LoadFromFile('build/paint/diagram.png');
    Expect(250,390,$26,$38,$3d);
  finally
    PNG.Free;
  end;
end;

function BytesOfFile(const Path: string): string;
var
  Stream: TFileStream;
begin
  Stream := TFileStream.Create(Path, fmOpenRead);
  try
    SetLength(Result, Stream.Size);
    Stream.ReadBuffer(Result[1], Length(Result));
  finally
    Stream.Free;
  end;
end;

procedure CheckExport;
var
  Doc: TJSONObject;
  PNG: TFPMemoryImage;
  Reader: TFPReaderPNG;
  PDFData: string;
  Roof: TFPColor;
begin
  Doc := LoadDrawing('examples/willowbrook.sketchboard');
  PNG := TFPMemoryImage.Create(0,0);
  Reader := TFPReaderPNG.Create;
  try
    ExportDrawing(Doc, PNGName);
    PNG.LoadFromFile(PNGName,Reader);
    Assert((PNG.Width = 3508) and (PNG.Height = 2481));
    Assert(Pos('pHYs'#0#0#$2e#$23#0#0#$2e#$23#1, BytesOfFile(PNGName)) > 0);
    // Station roof, RGB #B36145. Check channels independently of LCL's pixel format.
    Roof := PNG.Colors[1750,1000];
    Assert((Roof.Red shr 8 = $b3) and (Roof.Green shr 8 = $61) and (Roof.Blue shr 8 = $45));
    ExportDrawing(Doc, PDFName);
    PDFData := BytesOfFile(PDFName);
    Assert((Pos('%PDF-',PDFData) = 1) and (Pos('/Count 1',PDFData) > 0));
    Assert(Pos('/MediaBox [0 0 842 595]',PDFData) > 0);
    Assert((Pos('/Width 3508',PDFData) = 0) and (Pos('/Height 2481',PDFData) = 0));
    Assert((Pos('/ExtGState',PDFData) > 0) and (Pos('/SMask',PDFData) > 0));
    PDFData := BytesOfFile(ScenePDF);
    Assert(Pos('5 20 m'#10'70 20 l'#10'S'#10,PDFData) > 0, 'Expected a stroked rail');
    Assert(Pos(' 0.24 w'#10,PDFData) > 0);
    Assert(Pos('15 45 c'#10,PDFData) > 0, 'Expected a cubic curve');
    Assert(Pos('q 0 1 -1 0 40 10 cm'#10,PDFData) > 0, 'Expected transformed picture');
    Assert(Pos('/SMask',PDFData) > 0, 'Expected alpha masks');
  finally
    Reader.Free;
    PNG.Free;
    Doc.Free;
  end;
end;

begin
  ForceDirectories('build/paint');
  CheckProjectedPaths;
  CheckDiagram;
  CheckScene;
  CheckRenderedPDF;
  CheckExport;
  WriteLn('PASS  layers, geometry, clipped zoom, rotated picture and labels, Willowbrook PNG and vector PDF');
end.
