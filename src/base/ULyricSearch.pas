unit ULyricSearch;

{$mode Delphi}{$H+}
interface

uses Classes, UTextEncoding, USongFeatures;

type
  TLyricIndex = record
    Text, Folded: UTF8String;
    NoteFeatures: TSongFeatures;
    procedure Load(Stream: TStream; Encoding: UTextEncoding.TEncoding);
    function Excerpt(const Query: UTF8String; Context: integer): UTF8String;
  end;

function LyricQuery(const Value: UTF8String; LyricsOnly: boolean): UTF8String;

implementation

uses SysUtils, UUnicodeUtils, UVoiceParts;

function FoldLyrics(const Value: UTF8String): UTF8String;
var I, N: integer;
begin
  // Fold spaces after transliteration. Keep newlines as voice boundaries.
  Result := LowerCase(TransliterateToASCII(Value));
  N := 0;
  for I := 1 to Length(Result) do
  begin
    if (Result[I] = ' ') and (N > 0) and (Result[N] = ' ') then Continue;
    Inc(N);
    Result[N] := Result[I];
  end;
  SetLength(Result, N);
end;

function LyricQuery(const Value: UTF8String; LyricsOnly: boolean): UTF8String;
var I, N: integer;
begin
  // Single letters in the general search would match almost every song.
  Result := Trim(Value);
  if not LyricsOnly and (LengthUTF8(Result) < 3) then Exit('');
  Result := LowerCase(TransliterateToASCII(Result));
  N := 0;
  for I := 1 to Length(Result) do
  begin
    if Result[I] in [#9, #10, #13, ' '] then
    begin
      if (N = 0) or (Result[N] = ' ') then Continue;
      Result[I] := ' ';
    end;
    Inc(N);
    Result[N] := Result[I];
  end;
  SetLength(Result, N);
end;

// Read the chart already in memory. Keep syllables together, put one space
// between phrases and never join the end of one part to the next voice.
procedure TLyricIndex.Load(Stream: TStream; Encoding: UTextEncoding.TEncoding);
var
  Source, Words: RawByteString;
  I, N, J, Used: SizeInt;
  Saved: Int64;
  Voice, Marker: integer;
  Parts: array[1..SupportedSongVoices] of record
    Data: RawByteString;
    Count: SizeInt;
    Space: boolean;
  end;

  procedure Append(C: AnsiChar);
  begin
    with Parts[Voice] do
    begin
      if Count = Length(Data) then SetLength(Data, Count * 2 + 64);
      Inc(Count);
      Data[Count] := C;
    end;
  end;
begin
  Text := '';
  Folded := '';
  NoteFeatures := [];
  if (Stream.Size = 0) or (Stream.Size > High(integer)) then Exit;
  N := Stream.Size;
  SetLength(Source, N);
  Saved := Stream.Position;
  try
    Stream.Position := 0;
    Stream.ReadBuffer(Source[1], N);
  finally
    Stream.Position := Saved;
  end;
  SetLength(Words, N);
  I := 1;
  Used := 0;
  Voice := 1;
  for J := 1 to SupportedSongVoices do
  begin
    Parts[J].Count := 0;
    Parts[J].Space := false;
  end;
  while I <= N do
  begin
    while (I <= N) and (Source[I] in [' ', #9, #10, #13]) do Inc(I);
    if I > N then Break;
    case Source[I] of
      'E': Break;
      'P':
        begin
          J := I;
          while (I <= N) and not (Source[I] in [#10, #13]) do Inc(I);
          if TryParseVoiceMarker(Copy(Source, J, I-J), Marker) and
             (Marker <= SupportedSongVoices) then Voice := Marker;
        end;
      '-': Parts[Voice].Space := true;
      ':', '*', 'F', 'R', 'G':
        begin
          case Source[I] of
            'R': Include(NoteFeatures, sfRap);
            'G': NoteFeatures := NoteFeatures + [sfRap, sfGolden];
            '*': Include(NoteFeatures, sfGolden);
            'F': Include(NoteFeatures, sfFreestyle);
          end;
          Inc(I);
          // Skip beat, duration and pitch, then exactly one delimiter.
          for J := 1 to 3 do
          begin
            while (I <= N) and (Source[I] in [' ', #9]) do Inc(I);
            while (I <= N) and not (Source[I] in [' ', #9, #10, #13]) do Inc(I);
          end;
          if (I <= N) and (Source[I] in [' ', #9]) then Inc(I);
          while (I <= N) and not (Source[I] in [#10, #13]) do
          begin
            with Parts[Voice] do
            if Source[I] in [' ', #9] then Space := true
            else if Source[I] <> '~' then
            begin
              if Space and (Count > 0) then Append(' ');
              Space := false;
              Append(Source[I]);
            end;
            Inc(I);
          end;
        end;
    end;
    while (I <= N) and not (Source[I] in [#10, #13]) do Inc(I);
  end;
  for J := 1 to SupportedSongVoices do
    with Parts[J] do
    begin
      if Count = 0 then Continue;
      if Used > 0 then
      begin
        Inc(Used);
        Words[Used] := #10;
      end;
      Move(Data[1], Words[Used + 1], Count);
      Inc(Used, Count);
    end;
  SetLength(Words, Used);
  Text := DecodeStringUTF8(Words, Encoding);
  Folded := FoldLyrics(Text);
end;

function TLyricIndex.Excerpt(const Query: UTF8String; Context: integer): UTF8String;
var
  Chars: UCS4String;
  Hit, First, Last, L, R: integer;

  // Transliteration can expand one character into several bytes. Map the
  // two ends only for the selected song instead of storing offsets per byte.
  function OriginalChar(Offset: integer): integer;
  var Lo, Hi, Mid: integer;
  begin
    Lo := 0;
    Hi := LengthUCS4(Chars) - 1;
    while Lo < Hi do
    begin
      Mid := (Lo + Hi) div 2;
      if Length(FoldLyrics(UCS4ToUTF8String(UCS4Copy(Chars, 0, Mid+1)))) < Offset then
        Lo := Mid + 1
      else Hi := Mid;
    end;
    Result := Lo;
  end;

begin
  Result := '';
  if Query = '' then Exit;
  Hit := Pos(Query, Folded);
  if Hit = 0 then Exit;
  Chars := UTF8ToUCS4String(Text);
  First := OriginalChar(Hit);
  Last := OriginalChar(Hit + Length(Query) - 1);
  L := First;
  R := Last;
  while (L > 0) and (L > First - Context) and (Chars[L-1] <> 10) do Dec(L);
  while (R+1 < LengthUCS4(Chars)) and (R < Last + Context) and (Chars[R+1] <> 10) do Inc(R);
  // Avoid starting or ending the surrounding context halfway through a word.
  while (L < First) and (L > 0) and (Chars[L-1] > 32) do Inc(L);
  while (R > Last) and (R+1 < LengthUCS4(Chars)) and (Chars[R+1] > 32) do Dec(R);
  Result := Trim(UCS4ToUTF8String(UCS4Copy(Chars, L, R-L+1)));
  if (L > 0) and (Chars[L-1] <> 10) then Result := '...' + Result;
  if (R+1 < LengthUCS4(Chars)) and (Chars[R+1] <> 10) then Result := Result + '...';
end;

end.
