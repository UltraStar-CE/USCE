program LyricSearchTest;
{$mode Delphi}{$H+}{$codepage utf8}
uses {$IFDEF UNIX}cthreads, cwstring,{$ENDIF}
  Classes, SysUtils, USong, USongs, UTextEncoding, ULyricSearch;

procedure Check(OK: boolean; const Msg: string);
begin
  if not OK then raise Exception.Create(Msg);
end;

procedure Load(Item: TSong; const Chart: RawByteString; Encoding: UTextEncoding.TEncoding);
var S: TMemoryStream;
begin
  S := TMemoryStream.Create;
  try
    if Chart <> '' then S.WriteBuffer(Chart[1], Length(Chart));
    S.Position := Length(Chart) div 2;
    Item.LyricsIndex.Load(S, Encoding);
    Check(S.Position = Length(Chart) div 2, 'stream position changed');
  finally S.Free; end;
end;

var LibraryList: TCatSongs; A, B: TSong; Rows: TSongFilterRows;
begin
  SetMultiByteConversionCodePage(CP_UTF8);
  LibraryList := TCatSongs.Create;
  A := TSong.Create;
  B := TSong.Create;
  try
    SetLength(LibraryList.Song, 2);
    LibraryList.Song[0] := A;
    LibraryList.Song[1] := B;
    Load(A, 'P1'#10': 0 1 0 Hel'#10'P2'#10': 0 1 0 one '#10 +
      'P1'#10': 1 1 0 lo'#10'P2'#10': 1 1 0 two', encUTF8);
    Check(A.LyricsIndex.Text = 'Hello'#10'one two', 'resume each voice with its own spacing');
    Load(A, ': 0 2 0 Silver  pencil', encUTF8);
    Check(A.LyricsIndex.Folded = 'silver pencil', 'collapse spaces after folding');
    Check(A.LyricsIndex.Excerpt('pencil', 0) = '...pencil', 'space mapping');
    A.TitleASCII := 'quiet train';
    B.TitleASCII := 'silver pencil';
    A.GenreASCII := 'pop';
    B.GenreASCII := 'rock';
    Load(A, '#TITLE:Other'#13#10'P1'#10': 0 2 0 Sil'#10'* 2 1 4 ver'#10 +
      ': 3 2 0 ~'#13'- 5'#10'F 6 1 -2 pen'#10'R 7 3 0 cil'#10 +
      'P3'#10'G 8 2 0 Straße'#10': 10 5 0  café'#10'E'#10': 11 2 1 ignore', encUTF8);
    Check(A.LyricsIndex.Text = 'Silver pencil'#10'Straße café', 'syllables, markers or parts');
    Check(A.LyricsIndex.Excerpt('pencil', 40) = 'Silver pencil', 'context must stay on one voice');
    Check(A.LyricsIndex.Excerpt('cafe', 0) = '...café', 'map folded text to original bytes');
    Check(LibraryList.SetFilter('ca', fltAll) = 0, 'short general search stays metadata-only');
    Check(LibraryList.SetFilter('ca', fltLyrics) = 1, 'short explicit lyric query');
    Check(LibraryList.SetFilter('train quiet', fltAll) = 1, 'metadata word order');
    Check(LibraryList.SetFilter('SILVER pencil', fltAll) = 2, 'metadata plus lyrics');
    Check(LibraryList.SetFilter('SILVER  pencil', fltLyrics) = 1, 'lyrics only');
    Check(LibraryList.SetFilter('strasse cafe', fltLyrics) = 1, 'accent folding');
    Check(LibraryList.SetFilter('pencil strasse', fltAll) = 0, 'must not join different voices');
    Check(LibraryList.SetFilter('pencil silver', fltLyrics) = 0, 'phrase order');
    Check(LibraryList.SetFilter('silver', fltTitle) = 1, 'metadata filters stay scoped');
    SetLength(Rows, 2);
    Rows[0].Kind := fltAll;
    Rows[0].Query := 'silver';
    Rows[1].Kind := fltGenre;
    Rows[1].Query := 'pop';
    Check((LibraryList.SetFilters(Rows) = 1) and A.Visible, 'combine phrase and genre');
    Load(A, ': 0 2 1 Gr'#$FC#$DF'e', encCP1252);
    Check(A.LyricsIndex.Excerpt('grusse', 10) = 'Grüße', 'legacy text without final newline');
    Check(LibraryList.SetFilter('silver', fltLyrics) = 0, 'replaced text must not match');
    Load(A, '', encUTF8);
    Check(A.LyricsIndex.Text = '', 'empty replacement');
  finally
    A.Free;
    B.Free;
    LibraryList.Free;
  end;
  WriteLn('PASS: lyric search, voice boundaries, excerpts and combined filters');
end.
