{ Create bounded, metadata-free JPEG thumbnails on demand. Never send the source. }
unit URemoteCover;
{$mode Delphi}{$H+}
interface
uses Classes, SysUtils;
const
  RemoteCoverEdge = 192;
  RemoteCoverBytes = 32768;
function CoverSupported(const FileName: string): boolean;
function CoverThumbnail(Source: TStream; const FileName: string): TMemoryStream;
implementation
uses Types, Math, FPImage, FPReadJPEG, FPReadPNG, FPWriteJPEG;

function CoverSupported(const FileName: string): boolean;
var Ext: string;
begin
  Ext := LowerCase(ExtractFileExt(FileName));
  Result := (Ext = '.jpg') or (Ext = '.jpeg') or (Ext = '.png');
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
  if not CoverSupported(FileName) or (InputBytes <= 0) or (InputBytes > 8 * 1024 * 1024) then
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
    if SameText(ExtractFileExt(FileName), '.png') then
      Reader := TFPReaderPNG.Create
    else
    begin
      Reader := TFPReaderJPEG.Create;
      TFPReaderJPEG(Reader).MinWidth := RemoteCoverEdge;
      TFPReaderJPEG(Reader).MinHeight := RemoteCoverEdge;
    end;
    Size := Reader.ImageSize(Input);
    if (Size.X <= 0) or (Size.Y <= 0) or (Size.X > 4096) or (Size.Y > 4096) or
       (Int64(Size.X) * Size.Y > 4194304) then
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
