unit UPlaylistName;

{$IFDEF FPC}{$MODE Delphi}{$ENDIF}

interface

function PlaylistFileStem(const Name: UTF8String): UTF8String;

implementation

uses SysUtils;

function PlaylistFileStem(const Name: UTF8String): UTF8String;
var
  I: integer;
  Stem: UTF8String;
begin
  Result := Name;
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
