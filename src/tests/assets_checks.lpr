// SPDX-License-Identifier: GPL-3.0-or-later
program assets_checks;
{$mode objfpc}{$H+}{$assertions on}

uses Interfaces, SysUtils, Math, fpjson, sbmodel, sbassets;

const
  FileName = 'build/symbols/scenery.sketchboard';
  Widths: array[TScenery] of Double = (10.8, 22.4, 24, 24, 12, 15);
  Heights: array[TScenery] of Double = (11, 18, 9, 12, 7, 10);
  Colours: array[TScenery] of string =
    ('#679668','#bdd37d','#efaa67','#487878','#f5dfae','#a64936');

procedure CheckBounds(Symbol: TJSONObject; Kind: TScenery; W,H: Double);
var
  Parts,Points: TJSONArray;
  M: TSBMatrix;
  L,T,R,B,X,Y: Double;
  I,J: Integer;
  Found: Boolean;
begin
  Assert((Symbol.Strings['kind']='group') and not Symbol.Get('behind',False));
  M := MatrixOf(Symbol);
  L := Infinity; T := Infinity; R := -Infinity; B := -Infinity;
  Parts := Symbol.Arrays['items'];
  Assert(Parts.Count>=4, 'Missing detail');
  Found := False;
  for I:=0 to Parts.Count-1 do begin
    Assert(Parts.Objects[I].Find('data')=nil, 'Raster symbol');
    if Parts.Objects[I].Strings['fill']=Colours[Kind] then Found := True;
    Points := Parts.Objects[I].Arrays['points'];
    for J:=0 to Points.Count-1 do begin
      X := Points.Arrays[J].Floats[0];
      Y := Points.Arrays[J].Floats[1];
      L := Min(L,M.A*X+M.C*Y+M.TX); R := Max(R,M.A*X+M.C*Y+M.TX);
      T := Min(T,M.B*X+M.D*Y+M.TY); B := Max(B,M.B*X+M.D*Y+M.TY);
    end;
  end;
  Assert(Found,'Wrong palette');
  Assert((Abs((L+R)/2-60)<0.00001) and (Abs((T+B)/2-75)<0.00001),'Off centre');
  Assert((Abs(R-L-W)<0.00001) and (Abs(B-T-H)<0.00001),'Wrong size');
end;

procedure Reject(X,Y,Scale: Double);
begin
  try
    NewScenery(scShed,X,Y,Scale).Free;
    Assert(False,'Invalid placement accepted');
  except
    on E: EConvertError do Exit;
  end;
end;

var
  Doc,Loaded: TJSONObject;
  Items: TJSONArray;
  K: TScenery;
begin
  ForceDirectories('build/symbols');
  Doc := NewDrawing;
  try
    Items := Doc.Arrays['items'];
    for K:=Low(TScenery) to High(TScenery) do begin
      Assert(SceneryNames[K]<>'');
      Items.Add(NewScenery(K,60,75,0.2));
      CheckBounds(Items.Objects[Ord(K)],K,Widths[K],Heights[K]);
    end;
    Items.Add(NewScenery(scShed,60,75,0.1));
    Items.Add(NewScenery(scShed,60,75,0.05));
    Items.Objects[6].Arrays['items'].Objects[0].Strings['fill'] := '#933519';
    Assert(Items.Objects[7].Arrays['items'].Objects[0].Strings['fill']='#254448','Aliased symbols');
    SaveDrawing(Doc,FileName);
    Loaded := LoadDrawing(FileName);
    try
      Items := Loaded.Arrays['items'];
      Assert(Items.Count=8);
      Assert(Items.Objects[6].Arrays['items'].Objects[0].Strings['fill']='#933519');
      CheckBounds(Items.Objects[6],scShed,12,6);
      CheckBounds(Items.Objects[7],scShed,6,3);
      for K:=Low(TScenery) to High(TScenery) do
        CheckBounds(Items.Objects[Ord(K)],K,Widths[K],Heights[K]);
    finally
      Loaded.Free;
    end;
  finally
    Doc.Free;
  end;
  Reject(0,0,0); Reject(0,0,-1); Reject(0,0,1e-6); Reject(0,0,101);
  Reject(0,0,NaN); Reject(Infinity,0,0.2); Reject(0,1e8,0.2);
  WriteLn('PASS  Six editable scenery groups, anchors, palette, scale, independent copies, save/reopen and rejection');
end.
