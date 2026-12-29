unit USongIcons;

{$mode Delphi}{$H+}

interface

uses USongFeatures, URenderer, USong, UThemes;

type
  TSongIconTextures = array[TSongIcon] of TTexture;

  TSongIconRow = record
    Icons: TSongFeatures;
    Voices: integer;
    Alpha: single;
    procedure Update(Item: TSong; Opacity: single);
    function LeftEdge: real;
    procedure Draw(const Textures: TSongIconTextures; Offset: integer);
  private
    function VoiceLabelWidth: real;
    procedure Layout(out X, Y, W, H: real);
  end;

function CreateSongIcon(Kind: TSongIcon): TTexture;

implementation

uses Math, SysUtils, UScale, UIni, USongs, UFont, UText;

// Rasterize a common 24-unit silhouette once per screen. The same mask is
// tinted by the theme and mipmapped for small song-list rows.
function CreateSongIcon(Kind: TSongIcon): TTexture;
const Size = 96;
var
  Pixels: array[0..Size * Size * 4 - 1] of byte;
  I, J: integer;
  X, Y, D: double;

  function Line(A, B, C, E, Radius: double): double;
  var T: double;
  begin
    C := C - A;
    E := E - B;
    T := EnsureRange(((X - A)*C + (Y - B)*E) / (C*C + E*E), 0.0, 1.0);
    Result := Hypot(X - A - T*C, Y - B - T*E) - Radius;
  end;

  function Mic(CX, CY: double): double;
  var Head: double;
  begin
    Head := Hypot(X - CX, Y - CY);
    Result := Min(Head - 4.1, Max(5.3 - Head, Line(CX-2, CY+4, CX-6, CY+12, 1.65)));
  end;

begin
  FillChar(Pixels, SizeOf(Pixels), 255);
  for J := 0 to Size - 1 do
    for I := 0 to Size - 1 do
    begin
      X := (I + 0.5) * 24 / Size;
      Y := (J + 0.5) * 24 / Size;
      case Kind of
        sfVoices: D := Min(Mic(9, 6), Mic(19, 6));
        sfVideo:
          begin
            D := Hypot(Max(0.0, Abs(X-8.5)-5), Max(0.0, Abs(Y-12)-5)) - 2;
            D := Min(D, Max(Max(17.5-X, X-23), Abs(Y-12) - (X-14)*0.72));
          end;
        sfRap:
          begin
            D := Min(Mic(11, 8), Line(18, 8, 22, 8, 1.2));
            D := Min(D, Min(Line(17, 4, 20, 2, 1.1), Line(17, 12, 20, 14, 1.1)));
          end;
        sfInstrumental:
          begin
            D := Min(Line(8.5, 6, 8.5, 18, 1.35), Line(20, 4, 20, 16, 1.35));
            D := Min(D, Max(Max(7.15-X, X-21.35), Abs(Y - 7 + X*0.18)-2.4));
            D := Min(D, Min(Hypot((X-5.8)*0.84, Y-18.5), Hypot((X-17.3)*0.84, Y-16.5))-3.5);
          end;
        sfMedley:
          begin
            // Brackets mark the start and end of the waveform excerpt.
            D := Min(Line(2, 4, 2, 20, 1.25), Line(22, 4, 22, 20, 1.25));
            D := Min(D, Max(Abs(Abs(X-12)-8.5)-2.5, Abs(Abs(Y-12)-8)-1.25));
            D := Min(D, Line(7, 10, 7, 14, 1.45));
            D := Min(D, Line(12, 6, 12, 18, 1.45));
            D := Min(D, Line(17, 9, 17, 15, 1.45));
          end;
      end;
      Pixels[(J*Size + I)*4 + 3] := Round(255 * EnsureRange(0.5 - D*Size/24, 0.0, 1.0));
    end;
  Result := Renderer.CreateTexture(PChar(@Pixels[0]), nil, Size, Size, TEXTURE_TYPE_TRANSPARENT);
end;

procedure TSongIconRow.Update(Item: TSong; Opacity: single);
begin
  Icons := [];
  if Item.Main then Exit;
  Icons := Item.Features * VisibleSongIcons(Ini.SongIcons, Songs.FeatureCounts, Songs.SongList.Count);
  Voices := Item.VoiceCount;
  Alpha := Opacity;
end;

function TSongIconRow.VoiceLabelWidth: real;
begin
  Result := 0;
  if (sfVoices in Icons) and (Voices > 2) then
    Result := 0.55 + 0.5 * Ord(Voices >= 10);
end;

// Keep the existing theme anchor. List rows grow left from the right edge,
// selected-song cards grow right up to the year.
procedure TSongIconRow.Layout(out X, Y, W, H: real);
var
  Anchor: TThemeStatic;
  Units, Limit, Factor: real;
  Feature: TSongFeature;
begin
  Anchor := Theme.Song.VideoIcon;
  X := Anchor.X; Y := Anchor.Y; W := Anchor.W; H := Anchor.H;
  ResolveLayoutRect(X, Y, W, H, lsUniform);
  Units := VoiceLabelWidth;
  for Feature in Icons do Units := Units + 1.18;
  if TSongMenuMode(Ini.SongMenu) = smList then
    X := X + W - Units*W
  else if (Units > 0) and (W > 0) then
  begin
    Limit := Theme.Song.TextYear.X - X - Theme.Song.TextYear.Size;
    if (Limit > W) and (Abs(Theme.Song.TextYear.Y - Y) < H) then
    begin
      Factor := Min(1.0, Limit / (Units * W));
      Y := Y + H * (1-Factor)/2;
      W := W * Factor;
      H := H * Factor;
    end;
  end;
end;

function TSongIconRow.LeftEdge: real;
var Y, W, H: real;
begin
  Layout(Result, Y, W, H);
end;

procedure TSongIconRow.Draw(const Textures: TSongIconTextures; Offset: integer);
var
  Feature: TSongFeature;
  X, Y, W, H: real;
  Tex: TTexture;
  LabelText: UTF8String;
  Bounds: TBoundsDbl;
begin
  if Icons = [] then Exit;
  Layout(X, Y, W, H);
  if (W <= 0) or (H <= 0) then Exit;
  Y := Y + Offset;
  for Feature in Icons do
  begin
    Tex := Textures[Feature];
    if Tex = nil then Continue;
    Tex.X := X; Tex.Y := Y; Tex.W := W; Tex.H := H;
    Tex.Z := Theme.Song.VideoIcon.Z;
    Tex.ColR := Theme.Song.VideoIcon.ColR;
    Tex.ColG := Theme.Song.VideoIcon.ColG;
    Tex.ColB := Theme.Song.VideoIcon.ColB;
    Tex.Alpha := Alpha * Theme.Song.VideoIcon.Alpha;
    Renderer.DrawTexture(Tex);
    X := X + W*1.18;
    if (Feature = sfVoices) and (Voices > 2) then
    begin
      LabelText := IntToStr(Voices);
      SetFontFamily(Theme.Song.TextArtist.Font);
      SetFontStyle(ftBold);
      SetFontSize(H*0.88);
      SetFontColor(Tex.ColR, Tex.ColG, Tex.ColB, Tex.Alpha);
      SetFontZ(Tex.Z);
      SetFontItalic(false);
      SetFontReflection(false, 0);
      Bounds := Fonts[CurrentFont.FontFamily][CurrentFont.FontStyle].Font.BBox(LabelText, false);
      SetFontPos(X-W*0.12, Y+H/2 - Fonts[CurrentFont.FontFamily][CurrentFont.FontStyle].Font.Ascender +
        (Bounds.Top + Bounds.Bottom)/2);
      PrintText(LabelText);
      X := X + W * VoiceLabelWidth;
      ResetFont;
    end;
  end;
end;

end.
