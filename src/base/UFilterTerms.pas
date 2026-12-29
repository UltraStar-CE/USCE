unit UFilterTerms;

{$mode delphi}

interface

function NextFilterTerm(const Query: UTF8String; SpaceSeparates: boolean; var First: integer;
  out Term: UTF8String): boolean;

// Inputs have already been case-folded and transliterated by the song library.
function MatchesFilterTerms(const Value, Query: UTF8String; ExactYears: boolean): boolean;

// Last editable choice; spaces separate years, but remain part of names.
function FilterTermStart(const Query: UTF8String; SpaceSeparates: boolean; QuotedTerms: boolean = false): integer;
function CompleteFilterTerm(const Query, Value: UTF8String; SpaceSeparates: boolean; QuotedTerms: boolean = false): UTF8String;

implementation

uses SysUtils;

function FilterTermStart(const Query: UTF8String; SpaceSeparates: boolean; QuotedTerms: boolean = false): integer;
var I: integer; Quoted: boolean;
begin
  Result := 1; Quoted := false;
  for I := 1 to Length(Query) do
  begin
    if QuotedTerms and (Query[I] = '"') then Quoted := not Quoted;
    if not Quoted and ((Query[I] in [',', ';']) or (SpaceSeparates and (Query[I] = ' '))) then Result := I + 1;
  end;
  while (Result <= Length(Query)) and (Query[Result] = ' ') do Inc(Result);
end;

function CompleteFilterTerm(const Query, Value: UTF8String; SpaceSeparates: boolean; QuotedTerms: boolean = false): UTF8String;
begin
  Result := Copy(Query, 1, FilterTermStart(Query, SpaceSeparates, QuotedTerms) - 1) + Value + ', ';
end;

function MatchesWords(const Value, Query: UTF8String): boolean;
var I, First: integer; Word: UTF8String;
begin
  Result := true;
  First := 1;
  for I := 1 to Length(Query) + 1 do
    if (I > Length(Query)) or (Query[I] = ' ') then
    begin
      Word := Copy(Query, First, I - First);
      if (Word <> '') and (Pos(Word, Value) = 0) then Exit(false);
      First := I + 1;
    end;
end;

function NextFilterTerm(const Query: UTF8String; SpaceSeparates: boolean; var First: integer;
  out Term: UTF8String): boolean;
var I: integer;
begin
  for I := First to Length(Query) + 1 do
    if (I > Length(Query)) or (Query[I] in [',', ';']) or
       (SpaceSeparates and (Query[I] = ' ')) then
    begin
      Term := Trim(Copy(Query, First, I - First));
      First := I + 1;
      if Term <> '' then Exit(true);
    end;
  Result := false;
end;

function MatchesFilterTerms(const Value, Query: UTF8String; ExactYears: boolean): boolean;
var First, Year: integer; Term: UTF8String;
begin
  if Trim(Query) = '' then Exit(true);
  First := 1;
  while NextFilterTerm(Query, ExactYears, First, Term) do
    if ExactYears then
    begin
      if TryStrToInt(Term, Year) and (Year > 0) and (IntToStr(Year) = Value) then Exit(true);
    end
    else if MatchesWords(Value, Term) then Exit(true);
  Result := false;
end;

end.
