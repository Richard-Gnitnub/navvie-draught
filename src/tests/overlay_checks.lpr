// SPDX-License-Identifier: GPL-3.0-or-later
program overlay_checks;

{$mode objfpc}{$H+}{$assertions on}

uses Interfaces, SysUtils, Types, Graphics, fpjson, sbmodel, sbpaint;

// SB-RETURN-R01 negative controls. Rebuild this check with each isolated
// sbpaint.pas change. Each must compile and fail a pixel assertion.
// 1. Omit the PaintView call in PaintTrackpadArtwork.
// 2. Remove the minus sign before PixelsPerMMY.
// 3. Set View.A to PixelsPerMMX, ignoring P.Floats[2].
// 4. Remove the Backdrop = nil condition guarding DrawTrack.
// 5. Replace the backdrop copy with C.AggClearAll(255, 255, 255).
// 6. Iterate Behind from False to True.

const
  // Paper origin of model (0,0) = (20,16) mm. Two model mm per paper mm.
  Scene = '{"version":1,"page":[50,40],"placement":[20,16,0.5],"track":{"version":1,' +
    '"rails":[[[-2400,-2000],[2800,-2000]]],' +
    '"sleepers":[[[2000,-2400],[2800,-2400],[2800,-1600],[2000,-1600]]]},' +
    '"items":[{"kind":"rect","stroke":"none","fill":"#fe8711","points":[[14,10],[22,14]]},' +
    '{"kind":"rect","stroke":"none","fill":"#415369","behind":true,"points":[[18,12],[27,19]]},' +
    '{"kind":"rect","stroke":"none","fill":"#fe8711","points":[[-5,-5],[6,2]]},' +
    '{"kind":"group","opacity":0.5,"transform":[0,1,-1,0,40,4],"items":[' +
    '{"kind":"rect","stroke":"none","fill":"#ff0000","points":[[0,0],[4,10]]}]},' +
    '{"kind":"image","points":[[5,27],[20,32]],' +
    '"data":"iVBORw0KGgoAAAANSUhEUgAAAAMAAAABCAYAAAAb4BS0AAAAEklEQVR4nGP4z8DwH4gbgJgBACNsBH1qIcB0AAAAAElFTkSuQmCC"}]}';

procedure CheckOverlay;
var
  B: TBitmap;
  Doc: TJSONObject;
  Before: string;
  Front, Back: TColor;

  procedure Clear;
  begin
    B.Canvas.Brush.Color := clBlue;
    B.Canvas.FillRect(0, 0, 160, 180);
    B.Canvas.Brush.Color := clLime;
    B.Canvas.FillRect(160, 0, 240, 180);
  end;

  procedure Expect(X, Y: Integer; Colour: TColor; Tolerance: Integer = 0);
  var
    Actual: TColor;
  begin
    Actual := B.Canvas.Pixels[X,Y];
    Assert((Abs(Red(Actual)-Red(Colour)) <= Tolerance) and
      (Abs(Green(Actual)-Green(Colour)) <= Tolerance) and
      (Abs(Blue(Actual)-Blue(Colour)) <= Tolerance),
      Format('At %d,%d expected %x, found %x',
      [X, Y, Colour, Actual]));
  end;

begin
  Doc := ParseDrawing(Scene);
  B := TBitmap.Create;
  try
    B.SetSize(240, 180);
    Front := RGBToColor($fe,$87,$11);
    Back := RGBToColor($41,$53,$69);
    Before := Doc.AsJSON;
    Clear;
    PaintTrackpadArtwork(Doc, B.Canvas, 100, 80, 2, -1.5);
    Expect(19, 32, clBlue); // artwork stops at the paper edge
    Expect(20, 31, clBlue);
    Expect(20, 32, Front);
    // Model rectangle (-12,12)..(4,4) covers [76,108) x [62,74).
    Expect(75, 65, clBlue);
    Expect(76, 62, Front);
    Expect(107, 73, Front); // foreground remains above the later behind item
    Expect(108, 73, Back);
    Expect(114, 88, Back);
    Expect(114, 89, clBlue);
    Expect(115, 110, clBlue); // captured rail absent
    Expect(145, 107, clBlue); // captured sleeper absent
    // Integer alpha compositing can round 50% by one intensity level.
    Expect(150, 48, RGBToColor(128,0,127), 1);
    Expect(170, 48, RGBToColor(128,127,0), 1);
    Expect(43, 120, clRed); // opaque interior before bilinear blend
    Expect(97, 120, clBlue); // transparent picture edge
    Expect(180, 100, clLime);
    Assert(B.Canvas.Brush.Color = clLime);
    Assert(Doc.AsJSON = Before, 'Painting changed the drawing');

    Clear;
    Doc.Nulls['track'] := True;
    PaintTrackpadArtwork(Doc, B.Canvas, 110, 90, -3, 2);
    Expect(145, 113, Front);
    Expect(80, 80, Back);
    Expect(35, 130, RGBToColor(128,0,127), 1);
    Expect(80, 65, clBlue);

    Clear;
    B.Canvas.ClipRect := Types.Rect(84, 64, 93, 70);
    B.Canvas.Clipping := True;
    PaintTrackpadArtwork(Doc, B.Canvas, 100, 80, 2, -1.5);
    B.Canvas.Clipping := False;
    Expect(83, 67, clBlue);
    Expect(84, 67, Front);
    Expect(93, 67, clBlue);

    // Zoom around (-8,8) mm. A full sheet would need 32 GB.
    Clear;
    PaintTrackpadArtwork(Doc, B.Canvas, 8120, 8090, 1000, -1000);
    Expect(120, 90, Front);
    Clear;
    PaintTrackpadArtwork(Doc, B.Canvas, 1e10, -1e10, 1000, -1000);
    PaintTrackpadArtwork(Doc, B.Canvas, 100, 80, 0, -1.5);
    Expect(80, 65, clBlue);
  finally
    B.Free;
    Doc.Free;
  end;
end;

begin
  CheckOverlay;
  WriteLn('PASS  trackpad registration, signed scales, clipping, layers, alpha, embedded picture, no captured track');
end.
