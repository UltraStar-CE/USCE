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
 * $URL: https://ultrastardx.svn.sourceforge.net/svnroot/ultrastardx/trunk/src/base/UFiles.pas $
 * $Id: UFiles.pas 2510 2010-06-13 09:03:10Z tobigun $
 *}

unit UFiles;

interface

{$IFDEF FPC}
  {$MODE Delphi}
{$ENDIF}
{$I switches.inc}

uses
  SysUtils,
  Classes,
  ULog,
  UMusic,
  USongs,
  USong,
  UPath;

procedure ResetSingTemp;

type
  TSaveSongResult = (ssrOK, ssrFileError, ssrEncodingError);

{**
 * Throws a TEncodingException if the song's fields cannot be encoded in the
 * requested encoding.
 *}
function SaveSong(const Song: TSong; const Tracks: array of TLines; const Name: IPath; Relative: boolean): TSaveSongResult;

implementation

uses
  FGL,
  UText,
  UIni,
  UNote,
  UPlatform,
  UUnicodeUtils,
  UTextEncoding;

//--------------------
// Resets the temporary Sentence Arrays for each Player and some other Variables
//--------------------
procedure ResetSingTemp;
var
  Count:  integer;
begin
  SetLength(CurrentSong.Tracks, Length(Player));
  for Count := 0 to High(Player) do begin
    SetLength(CurrentSong.Tracks[Count].Lines, 1);
    SetLength(CurrentSong.Tracks[Count].Lines[0].Notes, 0);
    CurrentSong.Tracks[Count].Lines[0].Lyric := '';
    Player[Count].Score := 0;
    Player[Count].LengthNote := 0;
    Player[Count].HighNote := -1;
  end;
end;

//--------------------
// Saves a Song
//--------------------
function SaveSong(const Song: TSong; const Tracks: array of TLines; const Name: IPath; Relative: boolean): TSaveSongResult;
var
  CurrentLine:      integer;
  CurrentNote:      integer;
  CurrentTrack:     integer;
  Line:             AnsiString;
  RelativeSubTime: integer;
  NoteState: AnsiString;
  SongFile: TTextFileStream;
  OldFile: TMemTextFileStream;
  LineBreak: RawByteString;
  Headers: array of RawByteString;
  HeaderIndex: Integer;

  function EncodeToken(const Str: UTF8String): RawByteString;
  var
    Success: boolean;
  begin
    Success := EncodeStringUTF8(Str, Result, Song.Encoding);
    if (not Success) then
      SaveSong := ssrEncodingError;
  end;

  procedure AddHeader(const Header: RawByteString);
  begin
    SetLength(Headers, Length(Headers) + 1);
    Headers[High(Headers)] := Header;
  end;

  // Use the original order only when the generated header bytes are unchanged.
  procedure PreserveHeaderOrder;
  var
    HeaderIndices: TFPGMap<string, Integer>;
    OrderedHeaders: array of RawByteString;
    Header: RawByteString;
    Index, Match, OriginalIndex: Integer;
    ReadOK: Boolean;

    function HeaderKey(const Value: RawByteString): string;
    var
      Separator: Integer;
    begin
      Separator := Pos(':', Value);
      if Separator > 0 then
        Result := UpperCase(Trim(Copy(Value, 1, Separator)))
      else
        Result := Value; // unnamed custom header
    end;

  begin
    HeaderIndices := TFPGMap<string, Integer>.Create;
    try
      HeaderIndices.OnKeyCompare := CompareStr;
      HeaderIndices.Sorted := True;
      HeaderIndices.Duplicates := dupIgnore;
      for Index := 0 to High(Headers) do
        HeaderIndices.Add(HeaderKey(Headers[Index]), Index);
      if HeaderIndices.Count <> Length(Headers) then
        Exit;

      SetLength(OrderedHeaders, Length(Headers));
      for Index := 0 to High(Headers) do
      begin
        Header := OldFile.ReadLine(ReadOK);
        if (Index = 0) and (Copy(Header, 1, Length(UTF8_BOM)) = RawByteString(UTF8_BOM)) then
          Delete(Header, 1, Length(UTF8_BOM));
        if (not ReadOK) or (Header = '') or (Header[1] <> '#') then
          Exit;
        Match := HeaderIndices.IndexOf(HeaderKey(Header));
        if Match < 0 then
          Exit;
        OriginalIndex := HeaderIndices.Data[Match];
        if OriginalIndex < 0 then
          Exit;
        if (Length(Header) <> Length(Headers[OriginalIndex])) or
           (CompareByte(Header[1], Headers[OriginalIndex][1], Length(Header)) <> 0) then
          Exit;
        if (Index = 0) and (OriginalIndex <> 0) and
           ((Pos('#VERSION:', Headers[0]) = 1) or (Pos('#ENCODING:', Headers[0]) = 1)) then
          Exit;
        HeaderIndices.Data[Match] := -1;
        OrderedHeaders[Index] := Headers[OriginalIndex];
      end;

      Header := OldFile.ReadLine(ReadOK);
      if ReadOK and ((Header = '') or (Header[1] <> '#')) then
        Headers := OrderedHeaders;
    finally
      HeaderIndices.Free;
    end;
  end;

  procedure AddCustomHeaders;
    var
      I: integer;
      Line: RawByteString;
  begin
    for I := 0 to High(Song.CustomTags) do
    begin
      Line := EncodeToken(Song.CustomTags[I].Content);
      if (Length(Song.CustomTags[I].Tag) > 0) then
        Line := EncodeToken(Song.CustomTags[I].Tag) + ':' + Line;

      AddHeader('#' + Line);
    end;

  end;

begin
  //  Relative := true; // override (idea - use shift+S to save with relative)
  Result := ssrOK;

  try
    if Song.FormatVersion.MinVersion(1,0,0,true) then
    begin
      // Only save version if it is at least 1.0.0
      AddHeader('#VERSION:' + EncodeToken(Song.FormatVersion.VersionString));
      // RELATIVE was removed in format 1.0.0
      Relative := False;
    end
    else
    begin
      // Only save Encoding if Version is below 1.0.0
      // do not save "auto" encoding tag
      if (Song.Encoding <> encAuto) then
        AddHeader('#ENCODING:' + EncodingName(Song.Encoding));
    end;
    AddHeader('#TITLE:'    + EncodeToken(Song.Title));
    AddHeader('#ARTIST:'   + EncodeToken(Song.Artist));

    if Song.Language    <> 'Unknown' then    AddHeader('#LANGUAGE:'  + EncodeToken(Song.Language));
    if Song.Edition     <> 'Unknown' then    AddHeader('#EDITION:'   + EncodeToken(Song.Edition));
    if Song.Genre       <> 'Unknown' then    AddHeader('#GENRE:'     + EncodeToken(Song.Genre));
    if Song.Year        <> 0         then    AddHeader('#YEAR:'      + IntToStr(Song.Year));
    if Song.Creator     <> ''        then    AddHeader('#CREATOR:'   + EncodeToken(Song.Creator));
    if Song.Tags        <> ''        then    AddHeader('#TAGS:'      + EncodeToken(Song.Tags));
    if Song.AgeRaw <> '' then AddHeader('#AGE:' + Song.AgeRaw);

    if Song.FormatVersion.MinVersion(1,0,0) then
      AddHeader('#AUDIO:' + EncodeToken(Song.Audio.ToUTF8));
    if Song.FormatVersion.MaxVersion(2,0,0) then
       AddHeader('#MP3:' + EncodeToken(Song.Audio.ToUTF8));
    if Assigned(Song.Karaoke) and (Song.Karaoke <> PATH_NONE()) and Song.Karaoke.IsSet            then    AddHeader('#INSTRUMENTAL:'+ EncodeToken(Song.Karaoke.ToUTF8));
    if Assigned(Song.Vocals) and (Song.Vocals <> PATH_NONE()) and Song.Vocals.IsSet               then    AddHeader('#VOCALS:'      + EncodeToken(Song.Vocals.ToUTF8));

    if Song.Cover.IsSet              then    AddHeader('#COVER:'       + EncodeToken(Song.Cover.ToUTF8));
    if Song.Background.IsSet         then    AddHeader('#BACKGROUND:'  + EncodeToken(Song.Background.ToUTF8));
    if Song.Video.IsSet              then    AddHeader('#VIDEO:'       + EncodeToken(Song.Video.ToUTF8));

    if Song.VideoGAP    <> 0.0       then    AddHeader('#VIDEOGAP:'    + FloatToStr(Song.VideoGAP));
    if Song.NotesGAP    <> 0         then    AddHeader('#NOTESGAP:'    + IntToStr(Song.NotesGAP));
    if Song.Start       <> 0.0       then    AddHeader('#START:'       + FloatToStr(Song.Start));
    if Song.Finish      <> 0         then    AddHeader('#END:'         + IntToStr(Song.Finish));
    if not Song.isDuet and Relative  then    AddHeader('#RELATIVE:yes');

    if Song.HasPreview and (Song.PreviewStart >= 0.0) then // also allow writing 0.0 preview if set
      AddHeader('#PREVIEWSTART:' + FloatToStr(Song.PreviewStart));

    if (Song.Medley.Source=msTag) and not Relative and (Song.Medley.EndBeat - Song.Medley.StartBeat > 0) then
    begin
      AddHeader('#MEDLEYSTARTBEAT:' + IntToStr(Song.Medley.StartBeat));
      AddHeader('#MEDLEYENDBEAT:' + IntToStr(Song.Medley.EndBeat));
    end;

    AddHeader('#BPM:' + FloatToStr(Song.BPM / 4));
    AddHeader('#GAP:' + FloatToStr(Song.GAP));

    if Song.isDuet then
    begin
      for CurrentTrack := 0 to High(Tracks) do
        AddHeader('#P' + IntToStr(CurrentTrack + 1) + ':' + EncodeToken(Song.DuetNames[CurrentTrack]));
    end;

    // write custom header tags
    AddCustomHeaders;

    // keep the line endings of the file we overwrite
    // (detected only here, so loading songs is not slowed down)
    LineBreak := '';
    if Name.IsFile then
    begin
      try
        OldFile := TMemTextFileStream.Create(Name, fmOpenRead);
        try
          LineBreak := OldFile.DetectLineBreak();
          PreserveHeaderOrder;
        finally
          OldFile.Free;
        end;
      except
        LineBreak := '';
      end;
    end;

    SongFile := TMemTextFileStream.Create(Name, fmCreate);
    try
      if (LineBreak <> '') then
        SongFile.LineBreak := LineBreak;
      for HeaderIndex := 0 to High(Headers) do
        SongFile.WriteLine(Headers[HeaderIndex]);

      RelativeSubTime := 0;

      for CurrentTrack := 0 to High(Tracks) do
      begin
        if Song.isDuet then
        begin
          Line := 'P' + IntToStr(CurrentTrack+1);
          SongFile.WriteLine(Line);
        end;

        for CurrentLine := 0 to Tracks[CurrentTrack].High do
        begin
          for CurrentNote := 0 to Tracks[CurrentTrack].Lines[CurrentLine].HighNote do
          begin
            with Tracks[CurrentTrack].Lines[CurrentLine].Notes[CurrentNote] do
            begin
              //Golden + Freestyle Note Patch
              case Tracks[CurrentTrack].Lines[CurrentLine].Notes[CurrentNote].NoteType of
                ntFreestyle: NoteState := 'F ';
                ntNormal: NoteState := ': ';
                ntGolden: NoteState := '* ';
                ntRap: NoteState:= 'R ';
                ntRapGolden: NoteState:='G ';
              end; // case
              Line := NoteState + IntToStr(StartBeat - RelativeSubTime) + ' '
                                + IntToStr(Duration) + ' '
                                + IntToStr(Tone) + ' '
                                + EncodeToken(Text);

              SongFile.WriteLine(Line);
            end; // with
          end; // CurrentNote

          if CurrentLine < Tracks[CurrentTrack].High then // don't write end of last sentence
          begin
            if not Relative then
              Line := '- ' + IntToStr(Tracks[CurrentTrack].Lines[CurrentLine+1].StartBeat)
            else
            begin
              Line := '- ' + IntToStr(Tracks[CurrentTrack].Lines[CurrentLine+1].StartBeat - RelativeSubTime) +
                ' ' + IntToStr(Tracks[CurrentTrack].Lines[CurrentLine+1].StartBeat - RelativeSubTime);
              RelativeSubTime := Tracks[CurrentTrack].Lines[CurrentLine+1].StartBeat;
            end;
            SongFile.WriteLine(Line);
          end;
        end; // CurrentLine
      end;

      SongFile.WriteLine('E');
    finally
      SongFile.Free;
    end;
  except
    Result := ssrFileError;
  end;
end;

end.
