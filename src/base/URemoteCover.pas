{ Create bounded, metadata-free JPEG thumbnails on demand. Never send the source. }
unit URemoteCover;
{$mode Delphi}{$H+}
interface
uses Classes, SysUtils;
const
  RemoteCoverEdge = 192;
  RemoteCoverBytes = 32768;
  RemoteCoverInputBytes = 8 * 1024 * 1024;
function CoverFileAvailable(const FileName: string): boolean;
function CoverSupported(const FileName: string): boolean;
function CoverThumbnail(Source: TStream; const FileName: string): TMemoryStream;
implementation
uses {$IFDEF UNIX}BaseUnix,{$ENDIF} Types, Math, FPImage, FPReadJPEG, FPReadPNG, FPWriteJPEG;

// Replace the library's existence check with one metadata lookup. Decoding
// and validating image dimensions still happen only on demand.
function CoverFileAvailable(const FileName: string): boolean;
var
  {$IFDEF UNIX}Info: Stat;{$ELSE}Info: TUnicodeSearchRec;{$ENDIF}
begin
  Result := false;
  if not CoverSupported(FileName) then Exit;
  {$IFDEF UNIX}
  if fpStat(FileName, Info) = 0 then
    Result := fpS_ISREG(Info.st_mode) and (Info.st_size > 0) and (Info.st_size <= RemoteCoverInputBytes);
  {$ELSE}
  if (Pos('*', FileName) > 0) or (Pos('?', FileName) > 0) then Exit;
  if FindFirst(UTF8Decode(FileName), faAnyFile, Info) = 0 then
  try
    Result := ((Info.Attr and faDirectory) = 0) and (Info.Size > 0) and (Info.Size <= RemoteCoverInputBytes);
  finally
    FindClose(Info);
  end;
  {$ENDIF}
end;

function CoverSupported(const FileName: string): boolean;
var Ext: string;
begin
  Ext := LowerCase(ExtractFileExt(FileName));
  Result := (Ext = '.jpg') or (Ext = '.jpeg') or (Ext = '.png');
end;

// Only baseline JPEGs get the larger budget. Skip complete metadata segments
// so an embedded thumbnail cannot disguise a progressive main image.
function BaselineJPEG(Input: TMemoryStream): boolean;
var
  Marker: Byte;
  Len: Word;
begin
  Result := false;
  Input.Position := 2; // JPEG signature already checked
  while Input.Position < Input.Size do
  begin
    if Input.ReadByte <> $FF then Exit;
    repeat Marker := Input.ReadByte until Marker <> $FF;
    case Marker of
      $C0: Exit(true);
      $C4, $DB, $DD, $E0..$EF, $FE:
        begin
          Len := BEtoN(Input.ReadWord);
          if Len < 2 then Exit;
          Input.Seek(Len - 2, soCurrent);
        end;
      else Exit;
    end;
  end;
end;

function CoverThumbnail(Source: TStream; const FileName: string): TMemoryStream;
var
  Reader: TFPCustomImageReader;
  Writer: TFPWriterJPEG;
  Original, Small: TFPMemoryImage;
  Size: TPoint;
  Scale: double;
  X, Y: integer;
  Input: TMemoryStream;
  InputBytes: Int64;
begin
  InputBytes := Source.Size;
  if not CoverSupported(FileName) or (InputBytes <= 0) or (InputBytes > RemoteCoverInputBytes) then
    raise EReadError.Create('unsupported_cover');
  Input := TMemoryStream.Create;
  Reader := nil;
  Writer := nil;
  Original := nil;
  Small := nil;
  try
    // Probe and decode the same bytes even if a library refresh replaces the file.
    Input.CopyFrom(Source, InputBytes);
    Input.Position := 0;
    Reader := TFPReaderJPEG.Create;
    if Reader.CheckContents(Input) then
    begin
      TFPReaderJPEG(Reader).MinWidth := RemoteCoverEdge;
      TFPReaderJPEG(Reader).MinHeight := RemoteCoverEdge;
    end
    else
    begin
      FreeAndNil(Reader);
      Reader := TFPReaderPNG.Create;
      if not Reader.CheckContents(Input) then raise EReadError.Create('unsupported_cover');
    end;
    Input.Position := 0;
    Size := Reader.ImageSize(Input);
    // Baseline JPEG is downscaled during decode. PNG and progressive JPEG
    // can require full-resolution storage, so keep the smaller pixel limit.
    if (Size.X <= 0) or (Size.Y <= 0) or (Size.X > 4096) or (Size.Y > 4096) or
       ((Int64(Size.X) * Size.Y > 4194304) and
        not ((Reader is TFPReaderJPEG) and BaselineJPEG(Input))) then
      raise EReadError.Create('invalid_cover_dimensions');
    Input.Position := 0;
    Original := TFPMemoryImage.Create(0, 0);
    Original.LoadFromStream(Input, Reader);
    Scale := Min(1.0, RemoteCoverEdge / Max(Original.Width, Original.Height));
    Small := TFPMemoryImage.Create(Max(1, Round(Original.Width * Scale)),
      Max(1, Round(Original.Height * Scale)));
    for Y := 0 to Small.Height - 1 do
      for X := 0 to Small.Width - 1 do
        Small.Colors[X, Y] := Original.Colors[X * Original.Width div Small.Width,
          Y * Original.Height div Small.Height];
    Writer := TFPWriterJPEG.Create;
    Writer.CompressionQuality := 75;
    Result := TMemoryStream.Create;
    try
      Small.SaveToStream(Result, Writer);
      if (Result.Size = 0) or (Result.Size > RemoteCoverBytes) then
        raise EWriteError.Create('invalid_thumbnail_size');
      Result.Position := 0;
    except
      Result.Free;
      raise;
    end;
  finally
    Small.Free;
    Original.Free;
    Reader.Free;
    Writer.Free;
    Input.Free;
  end;
end;
end.
