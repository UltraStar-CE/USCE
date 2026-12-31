unit UPreviewMediaLoad;

interface

{$IFDEF FPC}
  {$MODE Delphi}
{$ENDIF}

uses Classes, SysUtils, UMusic, UPath;

type
  TPreviewMediaLoad = class(TThread)
  private
    AllowDiskSnapshot: boolean;
    procedure ReadSnapshot;
  protected
    procedure Execute; override;
  public
    FileName: IPath;
    Data: TBytes;
    DiskSnapshot: IAudioFileSource;
    AudioModified: Int64;
    Discard, TooLarge: boolean;
    constructor Create(const Source: IPath; UseDiskSnapshot: boolean);
    procedure Cancel;
  end;

implementation

uses Math, ULoudnessWorker, UPreviewDiskSnapshot;

const
  PREVIEW_SNAPSHOT_LIMIT = 64 * 1024 * 1024;

constructor TPreviewMediaLoad.Create(const Source: IPath; UseDiskSnapshot: boolean);
begin
  inherited Create(true);
  FileName := Source;
  AllowDiskSnapshot := UseDiskSnapshot;
  Start;
end;

procedure TPreviewMediaLoad.Cancel;
begin
  Discard := true;
  Terminate;
end;

procedure TPreviewMediaLoad.Execute;
var
  Attempt: integer;
begin
  for Attempt := 1 to 5 do
  begin
    if Terminated then Exit;
    ReadSnapshot;
    if (Data <> nil) or (DiskSnapshot <> nil) or
       (TooLarge and not AllowDiskSnapshot) or Terminated then Exit;
    if Attempt < 5 then Sleep(100);
  end;
end;

procedure TPreviewMediaLoad.ReadSnapshot;
const
  BlockSize = 256 * 1024;
var
  Input: TBinaryFileStream;
  Info: TAudioFileStamp;
  Size, Offset: Int64;
  Count, Dest: integer;
  Snapshot: IAudioFileSource;
  Buffer: TBytes;
begin
  AudioModified := -1;
  try
    if AllowDiskSnapshot and GetAudioFileStamp(FileName, Info) then
      AudioModified := Info.Modified;
    Input := TBinaryFileStream.Create(FileName, fmOpenRead or fmShareDenyWrite);
    try
      Size := Input.Size;
      TooLarge := Size > PREVIEW_SNAPSHOT_LIMIT;
      if (Size <= 0) or (TooLarge and not AllowDiskSnapshot) then Exit;

      // Keep decoder handles off the original so editors can replace it on Windows.
      if TooLarge then
      begin
        Snapshot := TPreviewDiskSnapshot.Create;
        SetLength(Buffer, BlockSize);
      end
      else
        SetLength(Buffer, Size);

      Offset := 0;
      while Offset < Size do
      begin
        if Terminated then Exit;
        if TooLarge then Dest := 0 else Dest := Offset;
        Count := Input.Read(Buffer[Dest], Min(Size - Offset, BlockSize));
        if Count <= 0 then Exit;
        if TooLarge then Snapshot.GetStream.WriteBuffer(Buffer[0], Count);
        Inc(Offset, Count);
      end;
      if (Input.Size <> Size) or Terminated then Exit;
    finally
      Input.Free;
    end;
    if TooLarge then
    begin
      Snapshot.GetStream.Position := 0;
      DiskSnapshot := Snapshot;
    end
    else
      Data := Buffer;
  except
    // A file being replaced may be temporarily unavailable. Execute retries it.
    Exit;
  end;
end;

end.
