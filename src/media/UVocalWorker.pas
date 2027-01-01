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
    procedure Receive(var Data; Size: integer);
  public
    constructor Create;
    destructor Destroy; override;
    procedure Cancel;
    function Request(Kind, Rate: integer; const PCM: TVocalSamples;
      const Text: UTF8String = ''): TVocalSamples;
  end;

function VocalRuntimeInstalled(const Model: string): boolean;

implementation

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

function VocalRuntimeInstalled(const Model: string): boolean;
begin
  Result := FileExists(WorkerPath) and FileExists(ModelPath + Model + '.onnx');
end;

constructor TVocalWorker.Create;
begin
  inherited Create;
  FProcess := TProcess.Create(nil);
  FProcess.Executable := WorkerPath;
  FProcess.CurrentDirectory := ModelPath;
  FProcess.Options := [poUsePipes{$IFDEF MSWINDOWS}, poNoConsole{$ENDIF}];
  FProcess.Execute;
end;

procedure TVocalWorker.Cancel;
begin
  if Assigned(FProcess) and FProcess.Running then FProcess.Terminate(1);
end;

destructor TVocalWorker.Destroy;
begin
  Cancel;
  FProcess.Free;
  inherited;
end;

procedure TVocalWorker.Receive(var Data; Size: integer);
var
  P: PByte;
  N: integer;
  Deadline: QWord;
begin
  P := @Data;
  Deadline := GetTickCount64 + 30000;
  while Size > 0 do
  begin
    N := FProcess.Output.NumBytesAvailable;
    if N = 0 then
    begin
      if not FProcess.Running or (GetTickCount64 > Deadline) then
        raise EReadError.Create('Vocal worker unavailable');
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
  Header: array[0..3] of LongWord;
  Count: LongWord;
begin
  Result := nil;
  if (Rate < 8000) or (Rate > 192000) or (Length(PCM) = 0) or Odd(Length(PCM)) or
    (Length(PCM) > Rate * 32) or (Length(Text) > 65536) then
    raise ERangeError.Create('Invalid vocal input');
  Header[0] := Kind;
  Header[1] := Rate;
  Header[2] := Length(PCM) div 2;
  Header[3] := Length(Text);
  FProcess.Input.WriteBuffer(Header, SizeOf(Header));
  FProcess.Input.WriteBuffer(PCM[0], Length(PCM) * SizeOf(Single));
  if Text <> '' then FProcess.Input.WriteBuffer(Text[1], Length(Text));
  Receive(Count, SizeOf(Count));
  if Count > 2 * 192000 * 16 then raise EReadError.Create('Oversize vocal result');
  SetLength(Result, Count);
  if Count > 0 then Receive(Result[0], Count * SizeOf(Single));
end;

end.
