{ One media transfer, advanced by its owning I/O scheduler. }
unit URemoteMediaTransfer;
{$mode Delphi}{$H+}
interface
uses Classes, SysUtils, fpjson, base64, URemoteMediaStream;
type
 TMediaClock = function: int64 of object;
 TCoverWorker = class(TThread)
 private
  FPath: string;
  FFirst, FLast: int64;
  FReader: TRemoteMediaStream;
  procedure Execute; override;
 public
  constructor Create(const Path: string; First, Last: int64);
  destructor Destroy; override;
 end;
 TRemoteMediaTransfer = class
 private
  FReader: TRemoteMediaStream;
  FCover: TCoverWorker;
  FCoverPath: string;
  FFirst, FLast: int64;
  FPending: TJSONObject;
  FRequestId: string;
  FStage, FCredit: integer;
  FLimited, FAllowCreditPause: boolean;
  FNowUs: TMediaClock;
  FLastProgressUs: int64;
  procedure PrepareMeta(const ContentType: string; Partial: boolean);
 public
  GameAudio: boolean;
  constructor CreatePage(const RequestId: string; Page: TJSONObject);
  constructor Create(const RequestId, ResolvedPath, ContentType: string;
    RangeStart: int64 = 0; RangeEnd: int64 = -1; IsCover: boolean = false);
  destructor Destroy; override;
  procedure RequireCredit(Clock: TMediaClock; AllowCreditPause: boolean);
  procedure Grant(Bytes: Int64);
  function CoverRunning: boolean;
  function PreviewIdleUs: int64;
  function Peek(StartCover: boolean = true): TJSONObject;
  procedure Accepted;
  function Done: boolean;
 end;
implementation
constructor TCoverWorker.Create(const Path: string; First, Last: int64);
begin
 inherited Create(true);
 FPath := Path;
 FFirst := First;
 FLast := Last;
 Start;
end;
procedure TCoverWorker.Execute;
begin
 FReader := TRemoteMediaStream.Create(FPath, FFirst, FLast, true);
end;
destructor TCoverWorker.Destroy;
begin
 inherited;
 FReader.Free;
end;
constructor TRemoteMediaTransfer.Create(const RequestId, ResolvedPath, ContentType: string;
  RangeStart, RangeEnd: int64; IsCover: boolean);
begin
 inherited Create;
 FRequestId := RequestId;
 if IsCover then
 begin
  FCoverPath := ResolvedPath;
  FFirst := RangeStart;
  FLast := RangeEnd;
 end
 else
 begin
  FReader := TRemoteMediaStream.Create(ResolvedPath, RangeStart, RangeEnd);
  PrepareMeta(ContentType, (RangeStart <> 0) or (RangeEnd <> -1));
 end;
end;
constructor TRemoteMediaTransfer.CreatePage(const RequestId: string; Page: TJSONObject);
begin
 inherited Create;
 FRequestId := RequestId;
 FReader := TRemoteMediaStream.CreatePage(Page.AsJSON);
 PrepareMeta('application/json', false);
end;
procedure TRemoteMediaTransfer.PrepareMeta(const ContentType: string; Partial: boolean);
var Status: integer;
begin
 Status := 200;
 if Partial then Status := 206;
 FPending := TJSONObject.Create(['type', 'song.preview.meta', 'requestId', FRequestId,
   'statusCode', Status, 'contentType', ContentType, 'contentLength', FReader.Remaining]);
 if Status = 206 then FPending.Add('contentRange', Format('bytes %d-%d/%d',
   [FReader.Start, FReader.Start + FReader.Remaining - 1, FReader.Total]));
 FStage := 0;
end;
destructor TRemoteMediaTransfer.Destroy;
begin FCover.Free; FPending.Free; FReader.Free; inherited; end;
function TRemoteMediaTransfer.Done: boolean;
begin Result := FStage = 3; end;
procedure TRemoteMediaTransfer.RequireCredit(Clock: TMediaClock; AllowCreditPause: boolean);
begin
 FLimited := true;
 FNowUs := Clock;
 FAllowCreditPause := AllowCreditPause;
 FLastProgressUs := FNowUs();
end;
procedure TRemoteMediaTransfer.Grant(Bytes: Int64);
begin
 if not FLimited or (Bytes <= 0) or (Bytes > 262144 - FCredit) then Exit;
 Inc(FCredit, integer(Bytes));
end;
function TRemoteMediaTransfer.CoverRunning: boolean;
begin
 Result := Assigned(FCover) and not FCover.Finished;
end;
function TRemoteMediaTransfer.PreviewIdleUs: int64;
begin
 Result := 0;
 if not FAllowCreditPause or GameAudio or Assigned(FPending) or (FStage <> 1) then Exit;
 if (FCredit < 32768) and (FCredit < FReader.Remaining) then
   Result := FNowUs() - FLastProgressUs;
end;
function TRemoteMediaTransfer.Peek(StartCover: boolean): TJSONObject;
var Chunk: RawByteString;
begin
 if Done then Exit(nil);
 // A browser can stop reading audio for minutes while its buffer drains.
 // Keep the timeout for blocked sends, relay requests and non-audio data.
 if FLimited and (not FAllowCreditPause or Assigned(FPending)) and
    (FNowUs() - FLastProgressUs > 30000000) then
  raise Exception.Create('media_credit_timeout');
 if FCoverPath <> '' then
 begin
  if not StartCover then Exit(nil);
  FCover := TCoverWorker.Create(FCoverPath, FFirst, FLast);
  FCoverPath := '';
 end;
 if Assigned(FCover) then
 begin
  if not FCover.Finished then Exit(nil);
  FCover.WaitFor;
  if not Assigned(FCover.FReader) then raise EReadError.Create('cover_unavailable');
  FReader := FCover.FReader;
  FCover.FReader := nil;
  PrepareMeta('image/jpeg', (FCover.FFirst <> 0) or (FCover.FLast <> -1));
  FreeAndNil(FCover);
 end;
 if FPending = nil then
 begin
  if FReader.Remaining > 0 then
  begin
   if FLimited and (FCredit < 32768) and (FCredit < FReader.Remaining) then
    Exit(nil);
   Chunk := FReader.ReadChunk;
   if FLimited then Dec(FCredit, Length(Chunk));
   if FAllowCreditPause then FLastProgressUs := FNowUs();
   FPending := TJSONObject.Create(['type', 'song.preview.chunk', 'requestId', FRequestId,
     'data', EncodeStringBase64(Chunk)]);
  end
  else
  begin
   FStage := 2;
   FPending := TJSONObject.Create(['type', 'song.preview.end', 'requestId', FRequestId]);
  end;
 end;
 Result := FPending;
end;
procedure TRemoteMediaTransfer.Accepted;
begin
 if FPending = nil then Exit;
 if FLimited then FLastProgressUs := FNowUs();
 FreeAndNil(FPending);
 if FStage = 0 then FStage := 1
 else if FStage = 2 then FStage := 3;
end;
end.
