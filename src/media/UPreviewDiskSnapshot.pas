unit UPreviewDiskSnapshot;

interface

{$IFDEF FPC}
  {$MODE Delphi}
{$ENDIF}

uses Classes, SysUtils, UMusic;

type
  TPreviewDiskSnapshot = class(TInterfacedObject, IAudioFileSource)
  private
    FLock: TRTLCriticalSection;
    FHandle: THandle;
    FStream: THandleStream;
  public
    constructor Create;
    destructor Destroy; override;
    function GetStream: TStream;
    function ReadAt(Offset: Int64; var Buffer; Count: Longint): Longint;
    function GetSize: Int64;
  end;

implementation

uses {$IFDEF MSWINDOWS}Windows,{$ELSE}BaseUnix,{$ENDIF} UPath;

constructor TPreviewDiskSnapshot.Create;
var
  ID: TGUID;
  TempPath: IPath;
begin
  inherited Create;
  FHandle := THandle(-1);
  InitCriticalSection(FLock);
  if CreateGUID(ID) <> 0 then
    raise EFCreateError.Create('Could not name temporary preview file');
  TempPath := Path(IncludeTrailingPathDelimiter(GetTempDir) + 'usce-preview-' + GUIDToString(ID));
  {$IFDEF MSWINDOWS}
  FHandle := CreateFileW(PWideChar(TempPath.ToWide), GENERIC_READ or GENERIC_WRITE,
    0, nil, CREATE_NEW, FILE_ATTRIBUTE_TEMPORARY or FILE_FLAG_DELETE_ON_CLOSE, 0);
  {$ELSE}
  FHandle := fpOpen(TempPath.ToNative, O_RDWR or O_CREAT or O_EXCL, &600);
  if (FHandle <> THandle(-1)) and (fpUnlink(TempPath.ToNative) <> 0) then
    raise EFCreateError.Create('Could not unlink temporary preview file');
  {$ENDIF}
  if FHandle = THandle(-1) then
    raise EFCreateError.Create('Could not create temporary preview file');
  FStream := THandleStream.Create(FHandle);
end;

destructor TPreviewDiskSnapshot.Destroy;
begin
  DoneCriticalSection(FLock);
  FStream.Free;
  if FHandle <> THandle(-1) then FileClose(FHandle);
  inherited;
end;

function TPreviewDiskSnapshot.GetStream: TStream;
begin
  Result := FStream;
end;

// The writer finishes before the snapshot is published. Playback and
// loudness analysis then read the same private file with separate cursors.
function TPreviewDiskSnapshot.ReadAt(Offset: Int64; var Buffer; Count: Longint): Longint;
begin
  EnterCriticalSection(FLock);
  try
    if FStream.Seek(Offset, soBeginning) < 0 then Exit(-1);
    Result := FStream.Read(Buffer, Count);
  finally
    LeaveCriticalSection(FLock);
  end;
end;

function TPreviewDiskSnapshot.GetSize: Int64;
begin
  EnterCriticalSection(FLock);
  try
    Result := FStream.Size;
  finally
    LeaveCriticalSection(FLock);
  end;
end;

end.
