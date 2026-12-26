program remote_media_transfer_test;
{$mode Delphi}{$H+}{$ASSERTIONS ON}
uses {$IFDEF UNIX}cthreads,{$ENDIF} Classes, SysUtils, fpjson, base64, FPImage,
 FPWritePNG, FPWriteJPEG, FPReadJPEG, URemoteCover, URemoteMediaTransfer;

procedure CheckCover(const Ext: string; PNG: boolean);
var
 Path: string;
 Original, Decoded: TFPMemoryImage;
 Writer: TFPCustomImageWriter;
 Reader: TFPReaderJPEG;
 Transfer: TRemoteMediaTransfer;
 Message: TJSONObject;
 Bytes: RawByteString;
 Buf: TMemoryStream;
 Deadline: QWord;
 Failed: boolean;

 function AwaitMeta: TJSONObject;
 begin
  Deadline := GetTickCount64 + 3000;
  repeat
   Result := Transfer.Peek;
   if Assigned(Result) then Exit;
   Sleep(1);
  until GetTickCount64 > Deadline;
  raise Exception.Create('cover timed out');
 end;
begin
 Path := GetTempFileName;
 DeleteFile(Path);
 Path := Path + Ext;
 Original := TFPMemoryImage.Create(512, 256);
 Decoded := TFPMemoryImage.Create(0, 0);
 if PNG then Writer := TFPWriterPNG.Create else Writer := TFPWriterJPEG.Create;
 Reader := TFPReaderJPEG.Create;
 Buf := TMemoryStream.Create;
 try
  Original.SaveToFile(Path, Writer);
  Assert(CoverFileAvailable(Path));
  Transfer := TRemoteMediaTransfer.Create('cover', Path, 'image/png', 0, -1, true);
  try
   Assert(Transfer.Peek(false) = nil);
   Assert(not Transfer.CoverRunning);
   Message := AwaitMeta;
   Assert(Message.Get('contentType', '') = 'image/jpeg');
   Assert(Message.Get('contentLength', 0) <= RemoteCoverBytes);
   Transfer.Accepted;
   Bytes := DecodeStringBase64(Transfer.Peek.Get('data', ''));
   Buf.WriteBuffer(Bytes[1], Length(Bytes));
   Buf.Position := 0;
   Decoded.LoadFromStream(Buf, Reader);
   Assert((Decoded.Width = 192) and (Decoded.Height = 96));
   Transfer.Accepted;
   Assert(Transfer.Peek.Get('type', '') = 'song.preview.end');
  finally Transfer.Free; end;
  Transfer := TRemoteMediaTransfer.Create('range', Path, 'image/png', 1, 3, true);
  try
   Message := AwaitMeta;
   Assert(Message.Get('statusCode', 0) = 206);
   Assert(Message.Get('contentLength', 0) = 3);
   Transfer.Accepted;
   Assert(DecodeStringBase64(Transfer.Peek.Get('data', '')) = Copy(Bytes, 2, 3));
  finally Transfer.Free; end;
  // Cancel before any metadata has been sent.
  TRemoteMediaTransfer.Create('cancel', Path, 'image/png', 0, -1, true).Free;
  with TFileStream.Create(Path, fmCreate) do
  try Size := RemoteCoverInputBytes + 1; finally Free; end;
  Assert(not CoverFileAvailable(Path));
  TFileStream.Create(Path, fmCreate).Free;
  Assert(not CoverFileAvailable(Path));
  Transfer := TRemoteMediaTransfer.Create('bad', Path, 'image/png', 0, -1, true);
  try
   Failed := false;
   try AwaitMeta; except on EReadError do Failed := true; end;
   Assert(Failed);
  finally Transfer.Free; end;
 finally
  DeleteFile(Path);
  Buf.Free;
  Reader.Free;
  Writer.Free;
  Decoded.Free;
  Original.Free;
 end;
end;

procedure CheckLargeJPEG;
var
 Original: TFPMemoryImage;
 Writer: TFPWriterJPEG;
 Input, Thumb: TMemoryStream;
begin
 Input := TMemoryStream.Create;
 Original := TFPMemoryImage.Create(3000, 3000);
 Writer := TFPWriterJPEG.Create;
 try
  Original.SaveToStream(Input, Writer);
  Input.Position := 0;
  Thumb := CoverThumbnail(Input, 'large.jpg');
  try Assert((Thumb.Size > 0) and (Thumb.Size <= RemoteCoverBytes)); finally Thumb.Free; end;
  Writer.ProgressiveEncoding := true;
  Input.Clear;
  Original.SaveToStream(Input, Writer);
  Input.Position := 0;
  try
   CoverThumbnail(Input, 'large.jpg').Free;
   Assert(false, 'Oversized progressive JPEG should retain the original limit');
  except
   on E: EReadError do Assert(E.Message = 'invalid_cover_dimensions');
  end;
 finally
  Writer.Free;
  Original.Free;
  Input.Free;
 end;
end;

var Path: string; Stream: TFileStream; Transfer: TRemoteMediaTransfer;
 Data, Received: RawByteString; Message: TJSONObject;
begin
 CheckCover('.jpg', false);
 CheckCover('.png', true);
 CheckCover('.jpg', true);
 CheckCover('.png', false);
 CheckLargeJPEG;
 Path := GetTempFileName;
 try
  Data := StringOfChar('x', 70000);
  Stream := TFileStream.Create(Path, fmCreate);
  try Stream.WriteBuffer(Data[1], Length(Data)); finally Stream.Free; end;
  Transfer := TRemoteMediaTransfer.Create('test', Path, 'audio/wav');
  try
   Message := Transfer.Peek;
   Assert(Message.Get('type', '') = 'song.preview.meta');
   Assert(Transfer.Peek = Message); Transfer.Accepted;
   Received := '';
   while not Transfer.Done do
   begin
    Message := Transfer.Peek;
    Assert(Transfer.Peek = Message);
    if Message.Get('type', '') = 'song.preview.chunk' then
     Received := Received + DecodeStringBase64(Message.Get('data', ''));
    Transfer.Accepted;
   end;
   Assert(Received = Data);
   Assert(Transfer.Peek = nil);
  finally Transfer.Free; end;
 finally DeleteFile(Path); end;
 WriteLn('Media transfer retries preserve chunks and complete exactly once');
end.
