unit USongIcons;

{$mode Delphi}{$H+}

interface

uses USongFeatures, URenderer, USong, UThemes, UMenuText;

type
  TSongSymbol = (ssDuet, ssMulti, ssMany, ssVideo);
  TSongIconTextures = array[TSongSymbol] of TTexture;

  TSongIconRow = record
    Icons: TSongFeatures;
    LeftEdge, YearX: real;
    procedure Update(Item: TSong; Opacity: single; Number: TText = nil);
    procedure Draw(const Textures: TSongIconTextures; Offset: integer);
  private
    Voices: integer;
    Alpha, Y, W, H: real;
    Labels: array[sfRap..sfMedley] of UTF8String;
    function Width(Icon: TSongIcon): real;
  end;

function CreateSongIcon(Kind: TSongSymbol): TTexture;

implementation

uses Math, SysUtils, UScale, UIni, USongs, UText, ULanguage;

// Leave space above the crossing for a one- or two-digit voice count.
const SymbolWidths: array[TSongSymbol] of integer = (26, 34, 43, 24);

function VoiceSymbol(Count: integer): TSongSymbol;
begin
  if Count < 3 then Result := ssDuet
  else if Count < 10 then Result := ssMulti
  else Result := ssMany;
end;

function CreateSongIcon(Kind: TSongSymbol): TTexture;
const Size = 96;
var
  Pixels: array[0..Size * Size * 4 - 1] of byte;
  I, J: integer;
  X, Y, D, Span: double;

  function Line(A, B, C, E, Radius: double): double;
  var T: double;
  begin
    C := C - A;
    E := E - B;
    T := EnsureRange(((X - A)*C + (Y - B)*E) / (C*C + E*E), 0.0, 1.0);
    Result := Hypot(X - A - T*C, Y - B - T*E) - Radius;
  end;

  function Mic(CX: double): double;
  var Head: double;
  begin
    Head := Hypot(X-CX, Y-7);
    Result := Min(Head-4.45, Max(6-Head, Line(CX, 7, -CX*0.69, 22, 1.65)));
  end;

begin
  FillChar(Pixels, SizeOf(Pixels), 255);
  Span := SymbolWidths[Kind];
  for J := 0 to Size - 1 do
    for I := 0 to Size - 1 do
    begin
      X := (I + 0.5) * Span / Size - Span/2;
      Y := (J + 0.5) * 24 / Size;
      if Kind = ssVideo then
      begin
        D := Hypot(Max(0.0, Abs(X)-8), Max(0.0, Abs(Y-12)-5)) - 3.5;
        D := Max(D, Min(X+3.5, (5.5-X)*0.58 - Abs(Y-12)));
      end
      else
        D := Min(Mic(Span/2-5), Mic(5-Span/2));
      Pixels[(J*Size + I)*4 + 3] := Round(255 * EnsureRange(0.5 - D*Size/24, 0.0, 1.0));
    end;
  Result := Renderer.CreateTexture(PChar(@Pixels[0]), nil, Size, Size, TEXTURE_TYPE_TRANSPARENT);
end;

function TSongIconRow.Width(Icon: TSongIcon): real;
begin
  case Icon of
    sfVoices: Result := W * SymbolWidths[VoiceSymbol(Voices)] / 24;
    sfVideo: Result := W;
    sfRap: Result := W * 1.55;
    sfInstrumental: Result := W * 2;
    sfMedley: Result := W * 2.6;
  end;
end;

const Gap = 0.25;

procedure TSongIconRow.Update(Item: TSong; Opacity: single; Number: TText);
var
  Icon: TSongIcon;
  Total, Limit, Factor: real;
begin
  Icons := [];
  YearX := Theme.Song.TextYear.X;
  if Item.Main or (Theme.Song.VideoIcon.W <= 0) or (Theme.Song.VideoIcon.H <= 0) then Exit;
  Icons := Item.Features * VisibleSongIcons(Ini.SongIcons, Songs.FeatureCounts, Songs.SongList.Count);
  if Icons = [] then Exit;
  Voices := Item.VoiceCount;
  Alpha := Opacity * Theme.Song.VideoIcon.Alpha;
  LeftEdge := Theme.Song.VideoIcon.X;
  Y := Theme.Song.VideoIcon.Y;
  W := Theme.Song.VideoIcon.W;
  H := Theme.Song.VideoIcon.H;
  ResolveLayoutRect(LeftEdge, Y, W, H, lsUniform);
  Total := -W * Gap;
  for Icon := Low(TSongIcon) to High(TSongIcon) do
    if Icon in Icons then
    begin
      Total := Total + Width(Icon) + W * Gap;
      case Icon of
        sfRap, sfMedley: Labels[Icon] := SongFeatureName(Icon);
        sfInstrumental: Labels[Icon] := Language.Translate('SONG_ICON_INSTRUMENTAL');
      end;
    end;

  if TSongMenuMode(Ini.SongMenu) = smList then
    LeftEdge := LeftEdge + W - Total
  else if (YearX > LeftEdge) and (Abs(Theme.Song.TextYear.Y - Y) < H) then
  begin
    // On a song card keep the year centered until the labels need more room.
    if (Number <> nil) and (Theme.Song.TextYear.Align = 1) and
       (Number.X > YearX) and (Number.Align = 2) then
    begin
      SetFont(Number.Font, Number.Style);
      SetFontSize(Number.Size);
      Limit := Number.X - TextWidth(Number.Text) - Theme.Song.TextYear.Size - 4;
      ResetFont;
      YearX := Max(YearX, Min(Limit, LeftEdge + Total + Theme.Song.TextYear.Size));
    end;
    Limit := YearX - LeftEdge - Theme.Song.TextYear.Size;
    if (Limit > 0) and (Total > Limit) then
    begin
      Factor := Limit / Total;
      Y := Y + H * (1-Factor)/2;
      W := W * Factor;
      H := H * Factor;
    end;
  end;
end;

procedure TSongIconRow.Draw(const Textures: TSongIconTextures; Offset: integer);
var
  Icon: TSongIcon;
  Left, Top, Size: real;
  Tex: TTexture;
begin
  if (Icons = []) or (W <= 0) or (H <= 0) then Exit;
  Left := LeftEdge;
  Top := Y + Offset;
  SetFont(Theme.Song.TextArtist.Font, ftBold);
  SetFontItalic(false);
  with Theme.Song.VideoIcon do SetFontColor(ColR, ColG, ColB, Self.Alpha);
  for Icon := Low(TSongIcon) to High(TSongIcon) do
    if Icon in Icons then
    begin
      Size := Width(Icon);
      if Icon in [sfVoices, sfVideo] then
      begin
        if Icon = sfVoices then Tex := Textures[VoiceSymbol(Voices)]
        else Tex := Textures[ssVideo];
        if Tex <> nil then
        begin
          Tex.X := Left; Tex.Y := Top; Tex.W := Size; Tex.H := H;
          Tex.Z := Theme.Song.VideoIcon.Z;
          Tex.ColR := Theme.Song.VideoIcon.ColR;
          Tex.ColG := Theme.Song.VideoIcon.ColG;
          Tex.ColB := Theme.Song.VideoIcon.ColB;
          Tex.Alpha := Alpha;
          Renderer.DrawTexture(Tex);
        end;
        if (Icon = sfVoices) and (Voices > 2) then
          DrawKeyLabel(IntToStr(Voices), Left+W*0.32, Top-H*0.205, Theme.Song.VideoIcon.Z,
            Size-W*0.64, H*0.75, H*0.78, false, 0);
      end
      else
      begin
        with Theme.Song.VideoIcon do
          Renderer.DrawRoundedOutline(Left, Top+Self.H*0.1, Z,
            Size, Self.H*0.8, ColR, ColG, ColB, Self.Alpha, 0.22, 0.065, false, 0);
        DrawKeyLabel(Labels[Icon], Left, Top+H*0.1, Theme.Song.VideoIcon.Z, Size, H*0.8, H*0.78, false, 0);
      end;
      Left := Left + Size + W * Gap;
    end;
  ResetFont;
end;

end.
