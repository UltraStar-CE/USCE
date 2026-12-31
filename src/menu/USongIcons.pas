unit USongIcons;

{$mode Delphi}{$H+}

interface

uses USongFeatures, URenderer, USong, UThemes, UMenuText;

type
  TSongIconTextures = array[TSongIcon] of TTexture;

  TSongIconRow = record
    Icons: TSongFeatures;
    LeftEdge, YearX: real;
    procedure Update(Item: TSong; Opacity: single; Number: TText = nil);
    procedure Layout(Number: TText = nil);
    procedure FitListText(Item: TText; const Template: TThemeText);
    procedure Draw(const Textures: TSongIconTextures; Offset: integer);
  private
    Voices: integer;
    Alpha, Y, W, H: real;
  end;

function CreateSongIcon(Kind: TSongIcon): TTexture;

implementation

uses Math, SysUtils, UScale, UIni, USongs, UText, UGraphic;

// Rasterize once at four times the design size. All masks share the same
// 24-unit square and are tinted by the theme at draw time.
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

  function Mic(CX: double): double;
  var Head: double;
  begin
    Head := Hypot(X-CX, Y-7.5);
    Result := Min(Head-3.85, Max(5.1-Head, Line(CX, 7.5, -CX*0.72, 19, 1.55)));
  end;

  // Mirror the paths vertically. Break the lower stroke at the crossing.
  function Shuffle: double;
  begin
    Result := Min(Line(-10, 6, -7, 6, 1.5), Line(-7, 6, 4.5, 18, 1.5));
    Result := Min(Result, Line(4.5, 18, 9, 18, 1.5));
    Result := Min(Result, Max(6-X, Abs(Y-18) + X - 11.6));
  end;

begin
  FillChar(Pixels, SizeOf(Pixels), 255);
  for J := 0 to Size - 1 do
    for I := 0 to Size - 1 do
    begin
      X := (I + 0.5) * 24 / Size - 12;
      Y := (J + 0.5) * 24 / Size;
      case Kind of
        sfVoices: D := Min(Mic(-7.8), Mic(7.8));
        sfVideo:
          begin
            D := Hypot(Max(0.0, Abs(X)-8), Max(0.0, Abs(Y-12)-5)) - 3.5;
            D := Max(D, Min(X+3.5, (5.5-X)*0.58 - Abs(Y-12)));
          end;
        sfRap:
          begin
            // A speech bubble with a cut-out rhythm.
            D := Hypot(Max(0.0, Abs(X)-6.5), Max(0.0, Abs(Y-10)-4)) - 4.8;
            D := Min(D, Max(Max(-7-X, Y+X-16), 16-Y));
            D := Max(D, -Line(-5, 8, -5, 12, 1.35));
            D := Max(D, -Line(0, 5.5, 0, 14.5, 1.35));
            D := Max(D, -Line(5, 7, 5, 13, 1.35));
          end;
        sfInstrumental:
          begin
            // Guitar body, sound hole, neck and headstock.
            D := Min(Hypot(X+5.8, Y-17.8)-5.8, Hypot(X+1.5, Y-13.5)-4.5);
            D := Min(D, Line(0, 12, 9, 3, 1.8));
            D := Min(D, Line(7.5, 4.5, 9, 3, 2.4));
            D := Min(D, Line(5, 2.5, 9.5, 7, 1.05));
            D := Max(D, 2.15-Hypot(X+2.7, Y-14.7));
          end;
        sfMedley:
          begin
            D := Shuffle;
            Y := 24 - Y;
            D := Min(D, Max(Shuffle, 2.15-Abs(X+1.25)));
          end;
      end;
      Pixels[(J*Size + I)*4 + 3] := Round(255 * EnsureRange(0.5 - D*Size/24, 0.0, 1.0));
    end;
  Result := Renderer.CreateTexture(PChar(@Pixels[0]), nil, Size, Size, TEXTURE_TYPE_TRANSPARENT);
end;

const Gap = 0.25;

procedure TSongIconRow.Update(Item: TSong; Opacity: single; Number: TText);
begin
  Icons := [];
  if not Item.Main and (Theme.Song.VideoIcon.W > 0) and (Theme.Song.VideoIcon.H > 0) then
    Icons := Item.Features * VisibleSongIcons(Ini.SongIcons, Songs.FeatureCounts, Songs.FeatureSongCount);
  Voices := Item.VoiceCount;
  Alpha := Opacity * Theme.Song.VideoIcon.Alpha;
  Layout(Number);
end;

procedure TSongIconRow.Layout(Number: TText);
var
  Icon: TSongIcon;
  Total, Limit, Factor: real;
  procedure RespectText(const Template: TThemeText);
  begin
    if (Template.Align <> 0) or (Template.W <= 0) or
       (Template.Y >= Y + H) or (Template.Y + Template.Size <= Y) then Exit;
    // A theme can inherit an icon deep inside its own text column.
    if LeftEdge < Template.X + Template.W / 2 then
      LeftEdge := Max(LeftEdge, Template.X + Template.W - Total);
  end;
begin
  YearX := Theme.Song.TextYear.X;
  if Icons = [] then Exit;
  LeftEdge := Theme.Song.VideoIcon.X;
  Y := Theme.Song.VideoIcon.Y;
  W := Min(Theme.Song.VideoIcon.W, Theme.Song.VideoIcon.H);
  H := W;
  LeftEdge := LeftEdge + (Theme.Song.VideoIcon.W - W)/2;
  Y := Y + (Theme.Song.VideoIcon.H - H)/2;
  ResolveLayoutRect(LeftEdge, Y, W, H, lsUniform);
  Total := -W * Gap;
  for Icon := Low(TSongIcon) to High(TSongIcon) do
    if Icon in Icons then Total := Total + W * (1 + Gap);

  if TSongMenuMode(Ini.SongMenu) = smList then
  begin
    LeftEdge := LeftEdge + W - Total;
    RespectText(Theme.Song.TextArtist);
    RespectText(Theme.Song.TextTitle);
  end
  else if (YearX > LeftEdge) and (Abs(Theme.Song.TextYear.Y - Y) < H) then
  begin
    // On a song card keep the year centered until the icons need more room.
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
      Total := Limit;
    end;
  end
  else if LeftEdge + Total > RenderW then
    LeftEdge := LeftEdge + W - Total;
  if (RenderW > 0) and (Total > RenderW) then
  begin
    Factor := RenderW / Total;
    Y := Y + H * (1-Factor)/2;
    W := W * Factor;
    H := H * Factor;
    Total := RenderW;
  end;
  LeftEdge := Max(0.0, Min(LeftEdge, RenderW - Total));
end;

procedure TSongIconRow.FitListText(Item: TText; const Template: TThemeText);
var Width: single;
begin
  Width := Template.W;
  if (Icons <> []) and (Template.Align = 0) and
     (Template.Y < Y + H) and (Template.Y + Template.Size > Y) then
    Width := Min(Width, Max(1.0, LeftEdge - Item.X - 4));
  if Item.W <> Width then
  begin
    Item.W := Width;
    Item.Text := Item.Text; // Reflow cached text tiles at the new width.
  end;
end;

procedure TSongIconRow.Draw(const Textures: TSongIconTextures; Offset: integer);
var
  Icon: TSongIcon;
  Left, Top: real;
  Tex: TTexture;
begin
  if Icons = [] then Exit;
  Left := LeftEdge;
  Top := Y + Offset;
  for Icon := Low(TSongIcon) to High(TSongIcon) do
    if Icon in Icons then
    begin
      Tex := Textures[Icon];
      if Tex = nil then Continue;
      Tex.X := Left; Tex.Y := Top; Tex.W := W; Tex.H := H;
      // Use the transparent margin above the mics for the count.
      if (Icon = sfVoices) and (Voices > 2) then Tex.Y := Top + H/7;
      Tex.Z := Theme.Song.VideoIcon.Z;
      Tex.ColR := Theme.Song.VideoIcon.ColR;
      Tex.ColG := Theme.Song.VideoIcon.ColG;
      Tex.ColB := Theme.Song.VideoIcon.ColB;
      Tex.Alpha := Alpha;
      Renderer.DrawTexture(Tex);
      if (Icon = sfVoices) and (Voices > 2) then
      begin
        SetFont(Theme.Song.TextArtist.Font, ftBold);
        SetFontItalic(false);
        SetFontColor(Tex.ColR, Tex.ColG, Tex.ColB, Tex.Alpha);
        DrawKeyLabel(IntToStr(Voices), Left+W*0.12, Top-H*0.19, Tex.Z,
          W*0.76, H*0.59, H*0.64, false, 0);
        ResetFont;
      end;
      Left := Left + W * (1 + Gap);
    end;
end;

end.
