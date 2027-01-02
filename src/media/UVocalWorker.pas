unit UVocalWorker;

{$mode delphi}{$H+}

interface

uses Classes, SysUtils, Process;

type
  TVocalSamples = array of Single;

  // One owner thread serializes inference. Cancel may be called during shutdown.
  TVocalWorker = class
  private
    FProcess: TProcess;
    FLock: TRTLCriticalSection;
    FCancelled: boolean;
    FTimeoutMs: LongWord;
    FDeadline: QWord;
    procedure CheckActive;
    procedure Receive(var Data; Size: integer);
  public
    constructor Create(TimeoutMs: LongWord = 30000);
    destructor Destroy; override;
    procedure Cancel;
    function Request(Kind, Rate: integer; const PCM: TVocalSamples;
      const Text: UTF8String = ''): TVocalSamples;
  end;

function VocalWorkerInstalled: boolean;
function VocalRuntimeInstalled(const Model: string): boolean;

implementation

{$IFDEF UNIX}
uses BaseUnix;
{$ENDIF}

type
  // Anonymous pipes block on a full buffer. Keep the owner free to enforce
  // the same deadline while sending PCM and waiting for the answer.
  TVocalSender = class(TThread)
  public
    Input: TStream;
    Header: array[0..3] of LongWord;
    PCM: TVocalSamples;
    Text: UTF8String;
    procedure Execute; override;
  end;

procedure TVocalSender.Execute;
{$IFDEF UNIX}
var Mask: TSigSet;
{$ENDIF}
begin
  {$IFDEF UNIX}
  // Cancelling a blocked write closes the other end. Block SIGPIPE only
  // on this short-lived thread so the game survives a failed worker.
  fpSigEmptySet(Mask);
  fpSigAddSet(Mask, SIGPIPE);
  fpSigProcMask(SIG_BLOCK, @Mask, nil);
  {$ENDIF}
  Input.WriteBuffer(Header, SizeOf(Header));
  Input.WriteBuffer(PCM[0], Length(PCM) * SizeOf(Single));
  if Text <> '' then Input.WriteBuffer(Text[1], Length(Text));
end;

function RuntimePath: string;
begin
  Result := ExtractFilePath(ExpandFileName(ParamStr(0))) + 'vocal-runtime' + PathDelim;
end;

function ModelPath: string;
begin
  Result := RuntimePath;
  {$IFDEF DARWIN}
  // Only nested executables belong under Contents/MacOS.
  if ExtractFileName(ExtractFileDir(ExcludeTrailingPathDelimiter(Result))) = 'MacOS' then
    Result := IncludeTrailingPathDelimiter(ExpandFileName(Result + '../../Resources/vocal-runtime'));
  {$ENDIF}
end;

function WorkerPath: string;
begin
  Result := RuntimePath + 'usce-vocals'{$IFDEF MSWINDOWS} + '.exe'{$ENDIF};
end;

function VocalWorkerInstalled: boolean;
begin
  Result := FileExists(WorkerPath);
end;

function VocalRuntimeInstalled(const Model: string): boolean;
begin
  Result := VocalWorkerInstalled and FileExists(ModelPath + Model + '.onnx');
end;

constructor TVocalWorker.Create(TimeoutMs: LongWord);
begin
  inherited Create;
  InitCriticalSection(FLock);
  FTimeoutMs := TimeoutMs;
  FProcess := TProcess.Create(nil);
  FProcess.Executable := WorkerPath;
  FProcess.CurrentDirectory := ModelPath;
  FProcess.Options := [poUsePipes{$IFDEF MSWINDOWS}, poNoConsole{$ENDIF}];
  // A 4-second stereo result is about 1.4 MB. Avoid polling tiny pipe
  // fragments on systems with coarse sleep granularity.
  FProcess.PipeBufferSize := 256 * 1024;
  FProcess.Execute;
end;

procedure TVocalWorker.Cancel;
begin
  EnterCriticalSection(FLock);
  try
    FCancelled := true;
    if Assigned(FProcess) and FProcess.Running then FProcess.Terminate(1);
  finally
    LeaveCriticalSection(FLock);
  end;
end;

destructor TVocalWorker.Destroy;
begin
  Cancel;
  FProcess.Free;
  DoneCriticalSection(FLock);
  inherited;
end;

procedure TVocalWorker.CheckActive;
begin
  if GetTickCount64 >= FDeadline then
    raise EReadError.Create('Vocal request timed out');
  EnterCriticalSection(FLock);
  try
    if FCancelled or not FProcess.Running then
      raise EReadError.Create('Vocal worker unavailable');
  finally
    LeaveCriticalSection(FLock);
  end;
end;

procedure TVocalWorker.Receive(var Data; Size: integer);
var
  P: PByte;
  N: integer;
begin
  P := @Data;
  while Size > 0 do
  begin
    CheckActive;
    N := FProcess.Output.NumBytesAvailable;
    if N = 0 then
    begin
      Sleep(1);
      Continue;
    end;
    if N > Size then N := Size;
    N := FProcess.Output.Read(P^, N);
    if N <= 0 then raise EReadError.Create('Incomplete vocal result');
    Inc(P, N);
    Dec(Size, N);
  end;
end;

function TVocalWorker.Request(Kind, Rate: integer; const PCM: TVocalSamples;
  const Text: UTF8String): TVocalSamples;
var
  Sender: TVocalSender;
  Count: LongWord;
begin
  Result := nil;
  if (Rate < 8000) or (Rate > 192000) or (Length(PCM) = 0) or Odd(Length(PCM)) or
    (Length(PCM) > Rate * 32) or (Length(Text) > 65536) then
    raise ERangeError.Create('Invalid vocal input');
  FDeadline := GetTickCount64 + FTimeoutMs;
  CheckActive;
  Sender := TVocalSender.Create(true);
  try
    Sender.Input := FProcess.Input;
    Sender.Header[0] := Kind;
    Sender.Header[1] := Rate;
    Sender.Header[2] := Length(PCM) div 2;
    Sender.Header[3] := Length(Text);
    Sender.PCM := PCM;
    Sender.Text := Text;
    try
      Sender.Start;
      while not Sender.Finished do
      begin
        CheckActive;
        Sleep(1);
      end;
      if Assigned(Sender.FatalException) then
        raise EWriteError.Create('Incomplete vocal request');
      Receive(Count, SizeOf(Count));
      if Count > 2 * 192000 * 16 then raise EReadError.Create('Oversize vocal result');
      SetLength(Result, Count);
      if Count > 0 then Receive(Result[0], Count * SizeOf(Single));
    except
      // Framing is no longer reliable. Unblock the sender before joining it
      // and never let a late response satisfy another request.
      Cancel;
      raise;
    end;
  finally
    Sender.Free;
  end;
end;

end.
