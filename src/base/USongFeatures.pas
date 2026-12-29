unit USongFeatures;

{$mode Delphi}{$H+}
interface

uses UVoiceParts;

type
  TSongFeature = (sfVoices, sfVideo, sfRap, sfInstrumental, sfFreestyle, sfGolden, sfMedley);
  TSongFeatures = set of TSongFeature;
  TVoiceCounts = set of 1..SupportedSongVoices;

function ParseVoiceCounts(const Query: UTF8String): TVoiceCounts;

implementation

uses SysUtils;

function ParseVoiceCounts(const Query: UTF8String): TVoiceCounts;
var
  I, First, Dash, Lo, Hi, Count: integer;
  Term: string;
begin
  Result := [];
  First := 1;
  for I := 1 to Length(Query) + 1 do
    if (I > Length(Query)) or (Query[I] in [',', ';', ' ']) then
    begin
      Term := Copy(Query, First, I - First);
      First := I + 1;
      if Term = '' then Continue;
      Dash := Pos('-', Term);
      if Dash = 0 then
      begin
        if not TryStrToInt(Term, Lo) then Continue;
        Hi := Lo;
      end
      else if not TryStrToInt(Copy(Term, 1, Dash - 1), Lo) or
              not TryStrToInt(Copy(Term, Dash + 1, MaxInt), Hi) then Continue;
      if (Lo < 1) or (Hi > SupportedSongVoices) or (Lo > Hi) then Continue;
      for Count := Lo to Hi do Include(Result, Count);
    end;
end;

end.
