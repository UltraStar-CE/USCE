{* UltraStar Deluxe - Karaoke Game
 *
 * UltraStar Deluxe is the legal property of its developers, whose names
 * are too numerous to list here. Please refer to the COPYRIGHT
 * file distributed with this source distribution.
 *
 * This program is free software; you can redistribute it and/or
 * modify it under the terms of the GNU General Public License
 * as published by the Free Software Foundation; either version 2
 * of the License, or (at your option) any later version.
 *
 * This program is distributed in the hope that it will be useful,
 * but WITHOUT ANY WARRANTY; without even the implied warranty of
 * MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 * GNU General Public License for more details.
 *
 * You should have received a copy of the GNU General Public License
 * along with this program; see the file COPYING. If not, write to
 * the Free Software Foundation, Inc., 51 Franklin Street, Fifth Floor,
 * Boston, MA 02110-1301, USA.
 *
 * $URL: svn://basisbit@svn.code.sf.net/p/ultrastardx/svn/trunk/src/base/ULog.pas $
 * $Id: ULog.pas 3117 2015-08-15 01:23:56Z basisbit $
 *}

unit ULog;

interface

{$IFDEF FPC}
  {$MODE Delphi}
{$ENDIF}

{$I switches.inc}

uses
  Classes,
  UPath;

(*
 * LOG_LEVEL_[TYPE] defines the "minimum" index for logs of type TYPE. Each
 * level greater than this BUT less or equal than LOG_LEVEL_[TYPE]_MAX is of this type.  
 * This means a level "LOG_LEVEL_ERROR >= Level <= LOG_LEVEL_ERROR_MAX" e.g.
 * "Level := LOG_LEVEL_ERROR+2" is considered an error level.
 * This is nice for debugging if you have more or less important debug messages.
 * For example you can assign LOG_LEVEL_DEBUG+10 for the more important ones and
 * LOG_LEVEL_DEBUG+20 for less important ones and so on. By changing the log-level
 * you can hide the less important ones.  
 *)
const
  LOG_LEVEL_DEBUG_MAX    = MaxInt;
  LOG_LEVEL_DEBUG        = 50;
  LOG_LEVEL_INFO_MAX     = LOG_LEVEL_DEBUG-1;
  LOG_LEVEL_INFO         = 40;
  LOG_LEVEL_STATUS_MAX   = LOG_LEVEL_INFO-1;
  LOG_LEVEL_STATUS       = 30;
  LOG_LEVEL_WARN_MAX     = LOG_LEVEL_STATUS-1;
  LOG_LEVEL_WARN         = 20;
  LOG_LEVEL_ERROR_MAX    = LOG_LEVEL_WARN-1;
  LOG_LEVEL_ERROR        = 10;
  LOG_LEVEL_CRITICAL_MAX = LOG_LEVEL_ERROR-1;
  LOG_LEVEL_CRITICAL     =  0;
  LOG_LEVEL_NONE         = -1;

  // define level that Log(File)Level is initialized with
  LOG_LEVEL_DEFAULT      = LOG_LEVEL_WARN;
  LOG_FILE_LEVEL_DEFAULT = LOG_LEVEL_ERROR;

type
  TLog = class
  private
    ErrorCount, CrashCount: integer;
    SessionLogFile:        TextFile;
    SessionLogFileOpened:  boolean;
    SongLogFile:         TextFile;
    SongLogFileOpened:   boolean;
    BenchmarkFile:       TextFile;
    BenchmarkFileOpened: boolean;
    Lock:                TRTLCriticalSection;
    SessionLogBuffer: array[0..65535] of byte;
    SongLogBuffer: array[0..65535] of byte;
    LastFlushTime: QWord;
    SessionLogPending: boolean;
    SongLogPending: boolean;
    FileWriteFailed: boolean;

    LogLevel: integer;
    // level of messages written to the log-file
    LogFileLevel: integer;

    procedure WriteErrorEntry(const Text: string);
    procedure WriteReportEntry(const FileName, Text: string; var Count: integer);
    procedure LogToFile(const Text: string; const LogName: string;
            var LogFileOpened: boolean; var LogFile: TextFile;
            Immediate: boolean = false);

  public
    BenchmarkTimeStart:   array[0..31] of real;
    BenchmarkTimeLength:  array[0..31] of real;//TDateTime;

    Title: String; //Application Title

    // Write log message to log-file
    FileOutputEnabled: Boolean;

    constructor Create;

    // destuctor
    destructor Destroy; override;

    // benchmark
    procedure BenchmarkStart(Number: integer);
    procedure BenchmarkEnd(Number: integer);
    procedure LogBenchmark(const Text: string; Number: integer);

    procedure SetLogLevel(Level: integer);
    function GetLogLevel(): integer;
    procedure SetLogFileLevel(Level: integer);

    procedure LogMsg(const Text: string; Level: integer); overload;
    procedure LogMsg(const Msg, Context: string; Level: integer); overload;
    procedure LogDebug(const Msg, Context: string);
    procedure LogInfo(const Msg, Context: string);
    procedure LogStatus(const Msg, Context: string);
    procedure LogWarn(const Msg, Context: string);
    procedure LogError(const Text: string); overload;
    procedure LogError(const Msg, Context: string); overload;
    procedure LogExceptionReport(const Report: string);
    procedure FlushPending;
    procedure LogSongError(const LogMsg: string); overload;
    procedure LogSongError(const LogMsg, Context: string); overload;
    //Critical Error (Halt + MessageBox)
    procedure LogCritical(const Msg, Context: string);
    procedure CriticalError(const Text: string);
  end;

procedure DebugWriteln(const aString: String);
procedure LogWorkerException(const Context: string);

var
  Log:    TLog;

implementation

uses
  SysUtils,
  DateUtils,
  UIni,
  UMain,
  UTime,
  UCommon,
  UCommandLine,
  UPathUtils, UPlatform;

(*
 * Write to console if in debug mode (Thread-safe).
 * If debug-mode is disabled nothing is done. 
 *)
procedure DebugWriteln(const aString: string);
begin
  {$IFNDEF DEBUG}
  if not assigned(Params) or Params.Debug then
  begin
  {$ENDIF}
    ConsoleWriteLn(aString);
  {$IFNDEF DEBUG}
  end;
  {$ENDIF}
end;


procedure LogWorkerException(const Context: string);
var Report: string; I: integer; Trace: TBacktraceStrFunc;
begin
  // Called inside the worker's except block. Never replace its exception,
  // invoke a GUI on the worker, or recursively report a logging failure.
  try
    if not Assigned(Log) then Exit;
    Report := 'Worker: ' + Context + LineEnding;
    if ExceptObject <> nil then
    begin
      Report := Report + 'Exception class: ' + ExceptObject.ClassName + LineEnding;
      if ExceptObject is Exception then
        Report := Report + 'Message: ' + Exception(ExceptObject).Message + LineEnding;
    end;
    Trace := Platform.GetBacktraceFunction();
    Report := Report + 'Stack trace:' + LineEnding + Trace(ExceptAddr);
    for I := 0 to ExceptFrameCount - 1 do
      Report := Report + LineEnding + Trace(ExceptFrames[I]);
    Log.LogExceptionReport(Report);
  except
    // The original handler still receives the original exception.
  end;
end;

constructor TLog.Create;
begin
  inherited;
  LogLevel := LOG_LEVEL_DEFAULT;
  LogFileLevel := LOG_FILE_LEVEL_DEFAULT;
  FileOutputEnabled := false;
  SessionLogFileOpened := false;
  SongLogFileOpened := false;
  BenchmarkFileOpened := false;
  LastFlushTime := GetTickCount64;
  SessionLogPending := false;
  SongLogPending := false;
  FileWriteFailed := false;
  InitCriticalSection(Lock);
end;

destructor TLog.Destroy;
begin
  if BenchmarkFileOpened then
    try CloseFile(BenchmarkFile); except end;
  //if AnalyzeFileOpened then
  //  CloseFile(AnalyzeFile);
  if SessionLogFileOpened then
    try CloseFile(SessionLogFile); except end;
  if SongLogFileOpened then
    try CloseFile(SongLogFile); except end;
  DoneCriticalSection(Lock);

  inherited;
end;

procedure TLog.BenchmarkStart(Number: integer);
begin
  BenchmarkTimeStart[Number] := USTime.GetTime; //Time;
end;

procedure TLog.BenchmarkEnd(Number: integer);
begin
  BenchmarkTimeLength[Number] := USTime.GetTime {Time} - BenchmarkTimeStart[Number];
end;

procedure TLog.LogBenchmark(const Text: string; Number: integer);
var
  Minutes:      integer;
  Seconds:      integer;
  Miliseconds:  integer;

  MinutesS:     string;
  SecondsS:     string;
  MilisecondsS: string;

  ValueText:    string;
begin
  EnterCriticalSection(Lock);
  if (FileOutputEnabled and Params.Benchmark) then
  begin
    if not BenchmarkFileOpened then
    begin
      BenchmarkFileOpened := true;
      AssignFile(BenchmarkFile, LogPath.Append('Benchmark.log').ToNative);
      {$I-}
      Rewrite(BenchmarkFile);
      if IOResult = 0 then
        BenchmarkFileOpened := true;
      {$I+}

      //If File is opened write Date to Benchmark File
      If (BenchmarkFileOpened) then
      begin
        WriteLn(BenchmarkFile, Title + ' Benchmark File');
        WriteLn(BenchmarkFile, 'Date: ' + DatetoStr(Now) + ' Time: ' + TimetoStr(Now));
        WriteLn(BenchmarkFile, '-------------------');

        Flush(BenchmarkFile);
      end;
    end;

    if BenchmarkFileOpened then
    begin
      Miliseconds := Trunc(Frac(BenchmarkTimeLength[Number]) * 1000);
      Seconds := Trunc(BenchmarkTimeLength[Number]) mod 60;
      Minutes := Trunc((BenchmarkTimeLength[Number] - Seconds) / 60);
      //ValueText := FloatToStr(BenchmarkTimeLength[Number]);

      {
      ValueText := FloatToStr(SecondOf(BenchmarkTimeLength[Number]) +
                              MilliSecondOf(BenchmarkTimeLength[Number])/1000);
      if MinuteOf(BenchmarkTimeLength[Number]) >= 1 then
        ValueText := IntToStr(MinuteOf(BenchmarkTimeLength[Number])) + ':' + ValueText;
      WriteLn(FileBenchmark, Text + ': ' + ValueText + ' seconds');
      }

      if (Minutes = 0) and (Seconds = 0) then begin
        MilisecondsS := IntToStr(Miliseconds);
        ValueText := MilisecondsS + ' milliseconds';
      end;

      if (Minutes = 0) and (Seconds >= 1) then begin
        MilisecondsS := IntToStr(Miliseconds);
        while Length(MilisecondsS) < 3 do
          MilisecondsS := '0' + MilisecondsS;

        SecondsS := IntToStr(Seconds);

        ValueText := SecondsS + ',' + MilisecondsS + ' seconds';
      end;

      if Minutes >= 1 then begin
        MilisecondsS := IntToStr(Miliseconds);
        while Length(MilisecondsS) < 3 do
          MilisecondsS := '0' + MilisecondsS;

        SecondsS := IntToStr(Seconds);
        while Length(SecondsS) < 2 do
          SecondsS := '0' + SecondsS;

        MinutesS := IntToStr(Minutes);

        ValueText := MinutesS + ':' + SecondsS + ',' + MilisecondsS + ' minutes';
      end;

      WriteLn(BenchmarkFile, Text + ': ' + ValueText);
      Flush(BenchmarkFile);
    end;
  end;
  LeaveCriticalSection(Lock);
end;

procedure TLog.LogToFile(const Text: string; const LogName: string;
                        var LogFileOpened: boolean; var LogFile: TextFile;
                        Immediate: boolean);

  procedure WriteLogLine(const Line: string);
  begin
    WriteLn(LogFile, FormatDateTime('yyyy-mm-dd hh:nn:ss.zzz', Now) + ' ' + Line);
  end;

begin
  EnterCriticalSection(Lock);
  try
  if FileWriteFailed then
    Exit;
  if (FileOutputEnabled and not LogFileOpened) then
  begin
    AssignFile(LogFile, LogPath.Append(LogName).ToNative);
    {$I-}
    Rewrite(LogFile);
    if IOResult = 0 then
    begin
      LogFileOpened := true;
      if LogName = 'Session.log' then
        SetTextBuf(LogFile, SessionLogBuffer)
      else
        SetTextBuf(LogFile, SongLogBuffer);
    end;
    {$I+}

    // Write the session header once.
    if (LogFileOpened) then
    begin
      WriteLogLine(Title + ' ' + ChangeFileExt(LogName, '') + ' Log');
      WriteLogLine('Date: ' + DatetoStr(Now) + ' Time: ' + TimetoStr(Now));
      WriteLogLine('-------------------');

      Flush(LogFile);
    end;
  end;

  if LogFileOpened then
  begin
    try
      WriteLogLine(Text);
      if LogName = 'Session.log' then
        SessionLogPending := true
      else
        SongLogPending := true;
      if Immediate then
      begin
        Flush(LogFile);
        if LogName = 'Session.log' then
          SessionLogPending := false
        else
          SongLogPending := false;
      end;
    except
      // Keep the handle for close; reopening with Rewrite would truncate it.
      FileWriteFailed := true;
    end;
  end;
  finally
    LeaveCriticalSection(Lock);
  end;
end;

procedure TLog.FlushPending;
begin
  // Called from the main loop, including when no new messages arrive.
  if GetTickCount64 - LastFlushTime < 1000 then
    Exit;
  EnterCriticalSection(Lock);
  try
    LastFlushTime := GetTickCount64;
    if FileWriteFailed then
      Exit;
    try
      if SessionLogFileOpened and SessionLogPending then
      begin
        Flush(SessionLogFile);
        SessionLogPending := false;
      end;
      if SongLogFileOpened and SongLogPending then
      begin
        Flush(SongLogFile);
        SongLogPending := false;
      end;
    except
      // A failed log flush must not interrupt gameplay or its error dialog.
      FileWriteFailed := true;
    end;
  finally
    LeaveCriticalSection(Lock);
  end;
end;

procedure TLog.WriteErrorEntry(const Text: string);
begin
  WriteReportEntry('Error.log', Text, ErrorCount);
end;

procedure TLog.WriteReportEntry(const FileName, Text: string; var Count: integer);
var
  Details, Path: string;
  Stream: TFileStream;
begin
  if not FileOutputEnabled then Exit;
  EnterCriticalSection(Lock);
  try
    try
      // Only the first error of a new session starts a new list. A clean
      // restart leaves the previous report intact, even if Session.log fails.
      Path := LogPath.Append(FileName).ToNative;
      Details := IntToStr(Count + 1) + ') ' + FormatDateTime('hh:nn:ss', Now) +
        '  ' + Text + LineEnding;
      if (Count = 0) or not FileExists(Path) then
      begin
        Details := Title + ' - ' + FormatDateTime('yyyy-mm-dd hh:nn:ss', Now) + LineEnding + Details;
        Stream := TFileStream.Create(Path, fmCreate);
      end
      else
        Stream := TFileStream.Create(Path, fmOpenWrite or fmShareDenyWrite);
      try
        Stream.Seek(0, soEnd);
        Stream.WriteBuffer(Details[1], Length(Details) * SizeOf(Char));
        Inc(Count);
      finally
        Stream.Free;
      end;
    except
      // Report writing must never replace the original error.
    end;
  finally
    LeaveCriticalSection(Lock);
  end;
end;

procedure TLog.LogExceptionReport(const Report: string);
var
  Stack: integer;
begin
  if not FileOutputEnabled then Exit;
  // Keep the full trace across restarts, including those with device errors.
  WriteReportEntry('Crash.log', Report, CrashCount);
  Stack := Pos(LineEnding + 'Stack trace:', Report);
  if Stack > 0 then WriteErrorEntry(Copy(Report, 1, Stack - 1))
  else WriteErrorEntry(Report);
  try
    LogToFile('EXCEPTION: ' + Report, 'Session.log', SessionLogFileOpened, SessionLogFile, true);
  except
    // A logging failure must not replace the original exception dialog.
  end;
end;

procedure TLog.SetLogLevel(Level: integer);
begin
  LogLevel := Level;
end;

function TLog.GetLogLevel(): integer;
begin
  Result := LogLevel;
end;

procedure TLog.SetLogFileLevel(Level: integer);
begin
  LogFileLevel := Level;
end;

procedure TLog.LogMsg(const Text: string; Level: integer);
var
  LogMsg: string;
begin
  if ((Level <= LogLevel) or (Level <= LogFileLevel)) then
  begin
    if (Level <= LOG_LEVEL_CRITICAL_MAX) then
      LogMsg := 'CRITICAL: ' + Text
    else if (Level <= LOG_LEVEL_ERROR_MAX) then
      LogMsg := 'ERROR:  ' + Text
    else if (Level <= LOG_LEVEL_WARN_MAX) then
      LogMsg := 'WARN:   ' + Text
    else if (Level <= LOG_LEVEL_STATUS_MAX) then
      LogMsg := 'STATUS: ' + Text
    else if (Level <= LOG_LEVEL_INFO_MAX) then
      LogMsg := 'INFO:   ' + Text
    else
      LogMsg := 'DEBUG:  ' + Text;

    // output log-message
    if (Level <= LogLevel) then
    begin
      DebugWriteLn(LogMsg);
    end;
    
    // write message to log-file
    if (Level <= LogFileLevel) then
    begin
      if Level <= LOG_LEVEL_ERROR_MAX then WriteErrorEntry(LogMsg);
      LogToFile(LogMsg, 'Session.log', SessionLogFileOpened, SessionLogFile,
        Level <= LOG_LEVEL_ERROR_MAX);
    end;
  end;

  // exit application on criticial errors (cannot be turned off)
  if (Level <= LOG_LEVEL_CRITICAL_MAX) then
  begin
    ShowMessage(Text, mtError);
    Halt;
  end;
end;

procedure TLog.LogMsg(const Msg, Context: string; Level: integer);
begin
  LogMsg(Msg + ' ['+Context+']', Level);
end;

procedure TLog.LogDebug(const Msg, Context: string);
begin
  if {$IFDEF DEBUG_MODE}true or {$ENDIF}boolean(Ini.Debug) then begin
    LogMsg(Msg, Context, LOG_LEVEL_DEBUG);
  end
end;

procedure TLog.LogInfo(const Msg, Context: string);
begin
  LogMsg(Msg, Context, LOG_LEVEL_INFO);
end;

procedure TLog.LogStatus(const Msg, Context: string);
begin
  LogMsg(Msg, Context, LOG_LEVEL_STATUS);
end;

procedure TLog.LogWarn(const Msg, Context: string);
begin
  LogMsg(Msg, Context, LOG_LEVEL_WARN);
end;

procedure TLog.LogError(const Msg, Context: string);
begin
  LogMsg(Msg, Context, LOG_LEVEL_ERROR);
end;

procedure TLog.LogError(const Text: string);
begin
  LogMsg(Text, LOG_LEVEL_ERROR);
end;

procedure TLog.LogSongError(const LogMsg, Context: string);
begin
  LogSongError(LogMsg + ' ['+Context+']');
end;

procedure TLog.LogSongError(const LogMsg: string);
begin
  if (LOG_LEVEL_ERROR <= LogLevel) then
  begin
    DebugWriteLn(LogMsg);
  end;

  LogToFile(LogMsg, 'SongError.log', SongLogFileOpened, SongLogFile, true);
end;

procedure TLog.CriticalError(const Text: string);
begin
  LogMsg(Text, LOG_LEVEL_CRITICAL);
end;

procedure TLog.LogCritical(const Msg, Context: string);
begin
  LogMsg(Msg, Context, LOG_LEVEL_CRITICAL);
end;

end.
