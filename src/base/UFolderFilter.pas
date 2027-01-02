unit UFolderFilter;
{$mode Delphi}{$H+}
interface
uses Classes;

// Paths are relative to a configured SongDir. A leading slash anchors a query.
function NormalizeFolderPath(const Value: UTF8String): UTF8String;
function FolderQueryValue(const Value: UTF8String): UTF8String;
function MatchesFolderPath(const Folder, Query: UTF8String): boolean;
procedure AddFolderChoices(const Folder: UTF8String; Depth: integer; Choices: TStrings);

// Display the initial of the last component of a normalized folder path.
function FolderInitial(const Folder: UTF8String): UTF8String;

implementation
uses SysUtils, Character, UFilterTerms;

function FolderInitial(const Folder: UTF8String): UTF8String;
var
  First, Last, I: integer;
  Name: UnicodeString;
begin
  Last := Length(Folder);
  while (Last > 0) and (Folder[Last] = '/') do Dec(Last);
  First := Last;
  while (First > 0) and (Folder[First] <> '/') do Dec(First);
  Name := Trim(UTF8Decode(Copy(Folder, First + 1, Last - First)));
  if Name = '' then Exit('#');

  // Keep supplementary characters and any accents attached to the initial.
  I := 1;
  repeat
    if TCharacter.IsHighSurrogate(Name[I]) and (I < Length(Name)) and
       TCharacter.IsLowSurrogate(Name[I + 1]) then Inc(I);
    Inc(I);
  until (I > Length(Name)) or not (TCharacter.GetUnicodeCategory(Name, I) in
    [TUnicodeCategory.ucNonSpacingMark, TUnicodeCategory.ucCombiningMark,
     TUnicodeCategory.ucEnclosingMark]);
  Result := UTF8Encode(Copy(Name, 1, I - 1));
end;

function NormalizeFolderPath(const Value: UTF8String): UTF8String;
var I, Start: integer; Part, Text: UTF8String;
begin
  Text := StringReplace(Trim(Value), '\', '/', [rfReplaceAll]);
  Result := '/'; Start := 1;
  for I := 1 to Length(Text) + 1 do
    if (I > Length(Text)) or (Text[I] = '/') then
    begin
      Part := Copy(Text, Start, I - Start); Start := I + 1;
      if (Part = '') or (Part = '.') then Continue;
      Result := Result + Part + '/';
    end;
end;

function Fold(const Value: UTF8String): UTF8String;
begin Result := UTF8Encode(UnicodeLowerCase(UTF8Decode(Value))); end;

function FolderQueryValue(const Value: UTF8String): UTF8String;
begin
  Result := Value;
  if (Pos(',', Value) > 0) or (Pos(';', Value) > 0) or (Pos('"', Value) > 0) then
    Result := QuotedFilterValue(Value);
end;

function MatchesFolderPath(const Folder, Query: UTF8String): boolean;
var Start: integer; Term, Needle, Haystack: UTF8String; Anchored, Exact: boolean;
begin
  if Trim(Query) = '' then Exit(true);
  Start := 1;
  Haystack := Fold(NormalizeFolderPath(Folder));
  while NextNamedTerm(Query, Start, Term, Exact) do
  begin
    Anchored := Term[1] in ['/', '\'];
    Needle := Fold(NormalizeFolderPath(Term));
    if Anchored then Result := Pos(Needle, Haystack) = 1
    else Result := Pos(Needle, Haystack) > 0;
    if Result then Exit;
  end;
  Result := false;
end;

procedure AddFolderChoices(const Folder: UTF8String; Depth: integer; Choices: TStrings);
var I, Count: integer; N, Value: UTF8String;
begin
  if Depth = 0 then Exit;
  N := NormalizeFolderPath(Folder); Count := 0;
  if N = '/' then
  begin if Choices.IndexOf(N) < 0 then Choices.Add(N); Exit; end;
  for I := 2 to Length(N) do
    if N[I] = '/' then
    begin
      Inc(Count); Value := Copy(N, 1, I);
      if Choices.IndexOf(Value) < 0 then Choices.Add(Value);
      if (Depth = 1) and (Count = 1) then Exit;
    end;
end;
end.
