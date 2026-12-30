// SPDX-License-Identifier: GPL-3.0-or-later
unit sbassets;
{$mode objfpc}{$H+}{$B-}

interface

uses fpjson;

type
  TScenery = (scTree, scGrove, scHalt, scShed, scBox, scCottage);

const
  SceneryNames: array[TScenery] of string =
    ('Tree', 'Grove', 'Halt', 'Goods shed', 'Signal box', 'Cottage');

// X and Y are the centre on paper. Scale is paper mm per model mm.
function NewScenery(Kind: TScenery; X, Y, Scale: Double): TJSONObject;

implementation

uses SysUtils, Math;

function NewScenery(Kind: TScenery; X, Y, Scale: Double): TJSONObject;
const
  Ink = '#254448';
  Bark = '#47684d';
var
  Parts: TJSONArray;
  I: Integer;

  // All parts use model millimetres. A single transform places the group.
  procedure Shape(const Form, Fill, Stroke: string; const XY: array of Double;
    Width: Double = 1);
  var
    P: TJSONArray;
    J: Integer;
  begin
    P := TJSONArray.Create;
    Parts.Add(TJSONObject.Create(['kind',Form, 'points',P, 'fill',Fill,
      'stroke',Stroke, 'width',Width]));
    for J := 0 to Length(XY) div 2 - 1 do
      P.Add(TJSONArray.Create([XY[2*J], XY[2*J+1]]));
  end;

  procedure Box(L,T,R,B: Double; const Colour: string; const Edge: string = 'none');
  begin
    Shape('rect',Colour,Edge,[L,T,R,B]);
  end;

  procedure Crown(CX,CY,R: Double; const Base,Light: string);
  begin
    Shape('ellipse','#244632','none',[CX-R+3,CY-R+4,CX+R+3,CY+R+4]);
    Parts.Objects[Parts.Count-1].Add('opacity',0.2);
    Shape('ellipse',Base,Bark,[CX-R,CY-R,CX+R,CY+R],0.85);
    Shape('ellipse',Light,'none',[CX-0.88*R,CY-0.88*R,CX+0.45*R,CY+0.44*R]);
    Shape('ellipse','#e1ebac','none',[CX-0.6*R,CY-0.62*R,CX-0.28*R,CY-0.3*R]);
  end;

  procedure Roof(W,H: Double; const Sunny,Shade: string);
  begin
    Box(-W,-H,W,H,Ink);
    Box(-W+1.4,-H+1.4,W-1.4,H-1.4,Shade);
    Shape('polygon',Sunny,Ink,[-W+1,-H+1,W-1,-H+1,W-6,0,-W+6,0]);
    Shape('line','none',Ink,[-W+1,H-1,-W+6,0]);
    Shape('line','none',Ink,[W-1,H-1,W-6,0]);
    Box(-W+2,-H+1.3,W-2,-H+2.3,'#f9e7be');
  end;

  procedure Chimney(CX,CY: Double);
  begin
    Box(CX-2,CY-2,CX+5,CY+6,'#55463a');
    Box(CX-3,CY-4,CX+3,CY+3,'#e9b389',Ink);
    Box(CX-1.6,CY-2.5,CX+1.6,CY+1.5,'#694640');
  end;

begin
  if IsNan(Scale) or IsNan(X) or IsNan(Y) or (Scale <= 1e-6) or (Scale > 100)
    or (Abs(X) > 1e7) or (Abs(Y) > 1e7) then
    raise EConvertError.Create('Invalid scenery placement or scale.');
  Parts := TJSONArray.Create;
  Result := TJSONObject.Create(['kind','group', 'items',Parts, 'behind',False,
    'transform',TJSONArray.Create([Scale,0,0,Scale,X,Y])]);
  try
    case Kind of
      scTree: Crown(-1.5,-2,25.5,'#679668','#9fbe7d');
      scGrove: begin
        Crown(-30,-8,26,'#678c61','#9fba70');
        Crown(-6,-25,20,'#82a055','#bdd37d');
        Crown(30,-13,23,'#568260','#90b375');
        Crown(13,20,21,'#95ab61','#c7d679');
        Crown(-20,21,20,'#548c69','#8cb787');
      end;
      scHalt: begin
        Roof(60,22.5,'#efaa67','#ba603f');
        Chimney(-45,-10);
        Chimney(45,-10);
      end;
      scShed: begin
        Roof(60,30,'#91b5ac','#487878');
        for I := -1 to 1 do begin
          Box(I*32-8,-20,I*32+8,-8,'#d3e8dd',Ink);
          Box(I*32-0.5,-20,I*32+0.5,-8,Ink);
        end;
      end;
      scBox: begin
        Box(-30,-17.5,30,17.5,'#f5dfae',Ink);
        for I := -2 to 2 do Box(I*10-4,10,I*10+4,15,Ink);
        Roof(28,10,'#8ba0a4','#526574');
      end;
      scCottage: begin
        Roof(37.5,25,'#d88965','#a64936');
        Chimney(-24,-11);
        Box(-10,8,10,20,'#f6d7a2',Ink);
        Shape('polygon','#c96949',Ink,[-12,9,0,1,12,9]);
        Box(-6,11,6,18,Ink);
      end;
    end;
  except
    Result.Free;
    raise;
  end;
end;

end.
