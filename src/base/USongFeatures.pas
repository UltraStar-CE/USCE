unit USongFeatures;

{$mode Delphi}{$H+}
interface

uses UVoiceParts;

type
  TSongFeature = (sfVoices, sfVideo, sfRap, sfInstrumental, sfMedley, sfFreestyle, sfGolden);
  TSongFeatures = set of TSongFeature;
  TSongIcon = sfVoices..sfMedley;
  TSongIconModes = array[TSongIcon] of integer;
  TFeatureCounts = array[TSongFeature] of integer;
  TVoiceCounts = set of 1..SupportedSongVoices;

const
  FeatureKeys: array[TSongFeature] of string =
    ('VOICES', 'VIDEO', 'RAP', 'INSTRUMENTAL', 'MEDLEY', 'FREESTYLE', 'GOLDEN');
  IconModes: array[0..2] of UTF8String = ('Off', 'Auto', 'Always');

function VisibleSongIcons(const Modes: TSongIconModes; const Counts: TFeatureCounts; Total: integer): TSongFeatures;
function ParseVoiceCounts(const Query: UTF8String): TVoiceCounts;

implementation

uses SysUtils;

function VisibleSongIcons(const Modes: TSongIconModes; const Counts: TFeatureCounts; Total: integer): TSongFeatures;
var Icon: TSongIcon;
begin
  Result := [];
  for Icon := Low(TSongIcon) to High(TSongIcon) do
    if (Modes[Icon] = 2) or ((Modes[Icon] = 1) and (Int64(Counts[Icon]) * 10 <= Int64(Total) * 9)) then
      Include(Result, Icon);
end;

function ParseVoiceCounts(const Query: UTF8String): TVoiceCounts;
var
  I, First, Dash, Lo, Hi, Count, N: integer;
  Term, Values: UTF8String;
  Space: boolean;
begin
  Result := [];
  // Spaces separate counts except on either side of a range delimiter.
  SetLength(Values, Length(Query));
  N := 0;
  Space := false;
  for I := 1 to Length(Query) do
  begin
    if Query[I] in [' ', #9] then
    begin
      Space := true;
      Continue;
    end;
    if Space and (N > 0) and (Values[N] <> '-') and (Query[I] <> '-') then
    begin
      Inc(N);
      Values[N] := ' ';
    end;
    Space := false;
    Inc(N);
    Values[N] := Query[I];
  end;
  First := 1;
  for I := 1 to N + 1 do
    if (I > N) or (Values[I] in [',', ';', ' ']) then
    begin
      Term := Copy(Values, First, I - First);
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
