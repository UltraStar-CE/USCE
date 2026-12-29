unit UPlaylistName;

{$IFDEF FPC}{$MODE Delphi}{$ENDIF}

interface

const MaxPlaylistStemBytes = 200;

function PlaylistFileStem(const Name: UTF8String; Sequence: integer = 1;
  MaxBytes: integer = MaxPlaylistStemBytes): UTF8String;

implementation

uses SysUtils;

function PlaylistFileStem(const Name: UTF8String; Sequence, MaxBytes: integer): UTF8String;
var
  I: integer;
  Stem, Suffix: UTF8String;
begin
  // Only shorten the file name. Keep the collision counter outside the
  // truncated prefix, otherwise every retry can produce the same file.
  Suffix := '';
  if Sequence > 1 then Suffix := IntToStr(Sequence);
  I := MaxBytes - Length(Suffix);
  if I < 0 then I := 0;
  if I < Length(Name) then
    while (I > 0) and ((Ord(Name[I + 1]) and $C0) = $80) do Dec(I);
  Result := Copy(Name, 1, I) + Suffix;
  // Replace only ASCII bytes, leaving UTF-8 characters intact.
  for I := 1 to Length(Result) do
    if Result[I] in [#0..#31, '<', '>', ':', '"', '/', '\', '|', '?', '*'] then
      Result[I] := '_';

  // Windows treats device names as reserved even before another extension.
  I := Pos('.', Result);
  if I = 0 then I := Length(Result) + 1;
  Stem := UpperCase(TrimRight(Copy(Result, 1, I - 1)));
  if (Result = '') or (Stem = 'CON') or (Stem = 'PRN') or (Stem = 'AUX') or
     (Stem = 'NUL') or ((Length(Stem) = 4) and (Stem[4] in ['1'..'9']) and
     ((Copy(Stem, 1, 3) = 'COM') or (Copy(Stem, 1, 3) = 'LPT'))) then
    Result := '_' + Result;
end;

end.
