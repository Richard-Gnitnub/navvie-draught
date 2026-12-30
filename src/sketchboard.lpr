// SPDX-License-Identifier: GPL-3.0-or-later
program sketchboard;
{$mode objfpc}{$H+}
uses
  {$IFDEF UNIX}cthreads,{$ENDIF}
  Interfaces, Forms, SysUtils, sbwindow;
var
  Board: TSketchboardForm;
begin
  Application.Initialize;
  Application.Title := 'Open Sketchboard';
  Application.CreateForm(TSketchboardForm, Board);
  if ParamCount>0 then
    try
      if ParamStr(1)='--example' then Board.LoadFile(ExampleFile,True)
      else Board.LoadFile(ExpandFileName(ParamStr(1)));
    except
      on E: Exception do begin WriteLn(StdErr,E.Message); ExitCode:=1; Exit; end;
    end;
  Application.Run;
end.
