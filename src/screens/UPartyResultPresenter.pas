{* UltraStar Deluxe - Karaoke Game
 *
 * UltraStar Deluxe is the legal property of its developers, whose names
 * are too numerous to list here. Please refer to the COPYRIGHT
 * file distributed with this source distribution.
 *
 * This program is free software; you can redistribute it and/or
 * modify it under the terms of the GNU General Public License
 * as published by the Free Software Foundation; either version 2
 * of the License, or (at your option) any later version.
 *
 * This program is distributed in the hope that it will be useful,
 * but WITHOUT ANY WARRANTY; without even the implied warranty of
 * MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 * GNU General Public License for more details.
 *
 * You should have received a copy of the GNU General Public License
 * along with this program; see the file COPYING. If not, write to
 * the Free Software Foundation, Inc., 51 Franklin Street, Fifth Floor,
 * Boston, MA 02110-1301, USA.
 *
 * $URL: https://ultrastardx.svn.sourceforge.net/svnroot/ultrastardx/trunk/src/screens/UScreenScore.pas $
 * $Id: UScreenScore.pas 2246 2010-04-18 13:43:36Z tobigun $
 *}

unit UPartyResultPresenter;

interface

{$IFDEF FPC}
  {$MODE Delphi}
{$ENDIF}

uses
  UMenuStatic, UMenuText, USingScores, UThemes;

type
  TPartyResultSlot = record
    ThemeSlot: integer;
    TitleText: TText;
  end;

  TPartyResultCard = record
    Title: UTF8String;
    TitleSize: single;
    TitleLines, RowsPerPage, Pages: integer;
    TitleX, TitleY, HeaderRight, AvatarShift, RowTop, RowPitch: real;
    UnderAvatar: boolean;
  end;

  TPartyResultLayout = record
    Cards: array of TPartyResultCard;
    PageCount: integer;
    TitleTruncated: boolean;
  end;

  TPartyResultMemberRow = record
    NameText, ScoreText: TText;
    Background: TStatic;
  end;
  TPartyResultMemberRows = array[0..2] of TPartyResultMemberRow;

function PartyColumnTextWidth(Column: TText; LeftEdge, RightEdge: single): single;
procedure FitPartyTeamName(NameText, ScoreText: TText; Background: TStatic);
function PartyResultTitleTheme(Slot: integer): TThemeText;
function BuildPartyResultLayout(const Teams: TPartyScoreRows;
  const Slots: array of TPartyResultSlot): TPartyResultLayout;
procedure ApplyPartyResultHeading(const Card: TPartyResultCard; Slot, Score: integer;
  TitleText, TotalText: TText);
procedure DrawPartyResultMembers(const Card: TPartyResultCard; Page: integer;
  const Members: TPartyScoreContributions; const Rows: TPartyResultMemberRows);

implementation

uses Math, SysUtils, UMenuList, UScale, UText;

function PartyColumnTextWidth(Column: TText; LeftEdge, RightEdge: single): single;
begin
  case Column.Align of
    1: Result := 2 * Min(Column.X - LeftEdge, RightEdge - Column.X);
    2: Result := Column.X - LeftEdge;
  else
    Result := RightEdge - Column.X;
  end;
  Result := Max(1, Result);
end;

procedure FitPartyTeamName(NameText, ScoreText: TText; Background: TStatic);
var
  CardX, CardY, CardWidth, CardHeight, LeftEdge, RightEdge, ScoreLeft, ScoreWidth: single;
begin
  with Background.Texture do
  begin
    CardX := X;
    CardY := Y;
    CardWidth := W;
    CardHeight := H;
    ResolveLayoutRect(CardX, CardY, CardWidth, CardHeight, ScaleMode);
  end;
  if CardWidth <= 0 then Exit;
  LeftEdge := CardX + 8;
  RightEdge := CardX + CardWidth - 8;
  if ScoreText.Visible and (ScoreText.X > NameText.X) and
     (Abs(ScoreText.Y - NameText.Y) < Min(ScoreText.Size, NameText.Size)) then
  begin
    ScoreLeft := ScoreText.X;
    if ScoreText.Align <> 0 then
    begin
      ScoreWidth := MeasureTextMaxLineWidth(ScoreText.Text,
        ResolveThemeFont(ScoreText.FontFile, ScoreText.Font), ScoreText.Style, ScoreText.Size);
      if ScoreText.Align = 1 then ScoreWidth := ScoreWidth / 2;
      ScoreLeft := ScoreLeft - ScoreWidth;
    end;
    RightEdge := Min(RightEdge, ScoreLeft - 8);
  end;
  NameText.SingleLineWidth := PartyColumnTextWidth(NameText, LeftEdge, RightEdge);
end;

procedure LayoutTeamRows(var Card: TPartyResultCard; Slot: integer; HeaderHeight: real);
var
  RowHeight, LastRow, HeaderBottom: real;
  SlotY: integer;
begin
  with Card do
  begin
    RowHeight := Theme.Score.TextNotes[Slot].Size;
    SlotY := Theme.Score.SlotBounds[Slot].Y;
    TitleY := PartyResultTitleTheme(Slot).Y;
    if not Theme.Score.HasTeamTitle and UnderAvatar then
      TitleY := SlotY + RowHeight / 4;
    HeaderBottom := TitleY + HeaderHeight + RowHeight / 3;
    AvatarShift := 0;
    if UnderAvatar then
      AvatarShift := Max(0, HeaderBottom - Theme.Score.AvatarStatic[Slot].Y);
    RowTop := Max(Theme.Score.AvatarStatic[Slot].Y + AvatarShift, HeaderBottom);
    RowPitch := Theme.Score.TextLineBonus[Slot].Y - Theme.Score.TextNotes[Slot].Y;
    RowsPerPage := 1;
    if RowPitch <= 0 then Exit;
    LastRow := Theme.Score.TextGoldenNotes[Slot].Y;
    if Theme.Score.HorizontalBars then
    begin
      // Keep contribution rows below the full-width themed score track.
      with Theme.Score.StaticBackLevel[Slot] do
        RowTop := Max(RowTop, Y + H + RowHeight / 2);
      with Theme.Score.SlotBounds[Slot] do
        LastRow := Max(LastRow, Y + H - RowHeight * 2);
    end;
    RowsPerPage := Max(1, 1 + Floor((LastRow - RowTop) / RowPitch));
  end;
end;

function PartyResultTitleTheme(Slot: integer): TThemeText;
begin
  if Theme.Score.HasTeamTitle then
    Result := Theme.Score.TeamTitle[Slot]
  else
  begin
    Result := Theme.Score.TextName[Slot];
    // Automatic team headings are positioned at the left edge of their available space.
    Result.Align := 0;
  end;
end;

procedure LayoutTeamHeader(Slot: integer;
  out TitleX, TitleWidth, HeaderRight: real; out UnderAvatar: boolean);
var
  I: integer;
  AvatarLeft, AvatarRight, AwardX, Gutter, RectX, RectY, RectW, RectH: real;
begin
  with Theme.Score.AvatarStatic[Slot] do
  begin
    UnderAvatar := (W > 0) and (H > 0) and (Theme.Score.TextName[Slot].Y >= Y + H);
    RectX := X;
    RectY := Y;
    RectW := W;
    RectH := H;
    ResolveLayoutRect(RectX, RectY, RectW, RectH, ScaleMode);
    AvatarLeft := RectX;
    AvatarRight := RectX + RectW;
  end;
  TitleX := Theme.Score.TextName[Slot].X;
  AwardX := Theme.Score.TextNotesScore[Slot].X;
  Gutter := Max(1, Theme.Score.TextNotes[Slot].Size);
  if UnderAvatar then
  begin
    for I := 0 to High(Theme.Score.PlayerStatic[Slot]) do
      with Theme.Score.PlayerStatic[Slot, I] do
        if (Tex = 'AvatarFrame2') and (W > 0) then
        begin
          RectX := X;
          RectY := Y;
          RectW := W;
          RectH := H;
          ResolveLayoutRect(RectX, RectY, RectW, RectH, ScaleMode);
          AvatarLeft := RectX;
          AvatarRight := RectX + RectW;
          Break;
        end;
    TitleX := AvatarLeft;
    HeaderRight := AvatarRight;
  end
  else
  begin
    // Keep a stable right edge for the header, leaving the rest of the slot for contributions.
    HeaderRight := AvatarRight + (AwardX - AvatarRight) * 0.32;
  end;
  if (Theme.Score.StaticBackLevel[Slot].W > 0) and
     (Theme.Score.StaticBackLevel[Slot].X > TitleX) and
     not Theme.Score.HorizontalBars then
    AwardX := Theme.Score.StaticBackLevel[Slot].X;
  TitleWidth := Max(1, AwardX - TitleX - Gutter / 2);
  if Theme.Score.HasTeamTitle then
    with Theme.Score.TeamTitle[Slot] do
    begin
      TitleX := X;
      case Align of
        1: TitleWidth := 2 * Min(TitleX - Theme.Score.SlotBounds[Slot].X, AwardX - TitleX);
        2: TitleWidth := TitleX - Theme.Score.SlotBounds[Slot].X;
        else TitleWidth := AwardX - TitleX - Gutter / 2;
      end;
      if W > 0 then TitleWidth := Min(TitleWidth, W);
      TitleWidth := Max(1, TitleWidth);
    end;
end;

procedure FitTeamTitle(var Card: TPartyResultCard; const Caption: UTF8String;
  const Slot: TPartyResultSlot; Width: real);
var
  FirstLine, SecondLine: UTF8String;
  FontIndex, BreakAt, BestBreak: integer;
  BaseSize, FullWidth, FirstWidth, SecondWidth, Balance, BestBalance: real;
begin
  BaseSize := PartyResultTitleTheme(Slot.ThemeSlot).Size;
  Card.TitleSize := BaseSize;
  Card.TitleLines := 1;
  with Slot.TitleText do
  begin
    FontIndex := ResolveThemeFont(FontFile, Font);
    SetFontFamily(FontIndex);
    SetFontStyle(Style);
    SetFontSize(BaseSize);
    SetFontItalic(false);
    FullWidth := TextWidth(Caption);
    if FullWidth > Width then
    begin
      Card.TitleSize := BaseSize * EnsureRange(Width / FullWidth, 0.80, 1.0);
      SetFontSize(Card.TitleSize);
    end;
    if TextWidth(Caption) <= Width then
    begin
      Card.Title := Caption;
      Exit;
    end;

    BestBreak := 0;
    BestBalance := Width;
    for BreakAt := 2 to Length(Caption) - 1 do
      if Caption[BreakAt] = ' ' then
      begin
        FirstWidth := TextWidth(Copy(Caption, 1, BreakAt - 1));
        if FirstWidth > Width then Break;
        SecondWidth := TextWidth(Copy(Caption, BreakAt + 1, MaxInt));
        Balance := Abs(FirstWidth - SecondWidth);
        if (SecondWidth <= Width) and (Balance < BestBalance) then
        begin
          BestBreak := BreakAt;
          BestBalance := Balance;
        end;
      end;
    if BestBreak > 0 then
    begin
      FirstLine := Copy(Caption, 1, BestBreak - 1);
      SecondLine := Copy(Caption, BestBreak + 1, MaxInt);
      Card.Title := FirstLine + '\n' + SecondLine;
      Card.TitleLines := 2;
    end
    else
      Card.Title := FitTextToWidth(Caption, Width, FontIndex, Style, Card.TitleSize);
  end;
end;

function BuildPartyResultLayout(const Teams: TPartyScoreRows;
  const Slots: array of TPartyResultSlot): TPartyResultLayout;
var
  Team: integer;
  HeaderHeight, TitleWidth: real;
begin
  Result := Default(TPartyResultLayout);
  SetLength(Result.Cards, Length(Teams));
  Result.PageCount := 1;
  HeaderHeight := 0;
  for Team := 0 to High(Teams) do
    with Result.Cards[Team] do
    begin
      LayoutTeamHeader(Slots[Team].ThemeSlot, TitleX, TitleWidth, HeaderRight, UnderAvatar);
      FitTeamTitle(Result.Cards[Team], Teams[Team].Caption, Slots[Team], TitleWidth);
      HeaderHeight := Max(HeaderHeight, TitleSize * TitleLines);
      Result.TitleTruncated := Result.TitleTruncated or
        (StringReplace(Title, '\n', ' ', [rfReplaceAll]) <> Teams[Team].Caption);
    end;
  for Team := 0 to High(Teams) do
    with Result.Cards[Team] do
    begin
      LayoutTeamRows(Result.Cards[Team], Slots[Team].ThemeSlot, HeaderHeight);
      Pages := Max(1, (Length(Teams[Team].Contributions) + RowsPerPage - 1) div RowsPerPage);
      Result.PageCount := Max(Result.PageCount, Pages);
    end;
end;

procedure ApplyPartyResultHeading(const Card: TPartyResultCard; Slot, Score: integer;
  TitleText, TotalText: TText);
var
  TotalWidth: real;
begin
  with TitleText do
  begin
    X := Card.TitleX;
    Y := Card.TitleY;
    W := 0;
    H := 0;
    Size := Card.TitleSize;
    Text := Card.Title;
    Reflection := false;
  end;
  with TotalText do
  begin
    Size := Theme.Score.TextTotalScore[Slot].Size;
    Text := IntToStr(Score);
    if not Card.UnderAvatar and (Align = 0) then
    begin
      SetFontFamily(ResolveThemeFont(FontFile, Font));
      SetFontStyle(Style);
      SetFontSize(Size);
      SetFontItalic(false);
      TotalWidth := TextWidth(Text);
      if TotalWidth > Max(1, Card.HeaderRight - X) then
      begin
        Size := Size * Max(1, Card.HeaderRight - X) / TotalWidth;
        Text := IntToStr(Score);
      end;
    end;
  end;
end;

procedure DrawPartyResultMembers(const Card: TPartyResultCard; Page: integer;
  const Members: TPartyScoreContributions; const Rows: TPartyResultMemberRows);
var
  Member, FirstMember, Capacity: integer;

  function MeasureText(Item: UMenuText.TText; const Value: UTF8String): real;
  begin
    SetFontFamily(ResolveThemeFont(Item.FontFile, Item.Font));
    SetFontStyle(Item.Style);
    SetFontSize(Item.Size);
    SetFontItalic(false);
    Result := TextWidth(Value);
  end;

  procedure DrawMemberRow(Row: integer; const Caption: UTF8String; Points: integer;
    HasRaw: boolean; Raw: integer);
  var
    NameText, ScoreText: UMenuText.TText;
    BoxStatic: TStatic;
    Font, Template: integer;
    NameX, NameY, ValueY, BoxX, BoxY, ShiftX, ShiftY, NameSize, ScoreSize: real;
    LabelWidth, RawWidth, FullWidth: real;
    NameReflection, ScoreReflection: boolean;
    RawSuffix: UTF8String;

  begin
    Template := Row mod Length(Rows);
    NameText := Rows[Template].NameText;
    ScoreText := Rows[Template].ScoreText;
    BoxStatic := Rows[Template].Background;
    NameX := NameText.X;
    NameY := NameText.Y;
    ValueY := ScoreText.Y;
    BoxX := BoxStatic.Texture.X;
    BoxY := BoxStatic.Texture.Y;
    NameSize := NameText.Size;
    ScoreSize := ScoreText.Size;
    NameReflection := NameText.Reflection;
    ScoreReflection := ScoreText.Reflection;
    NameText.Reflection := false;
    ScoreText.Reflection := false;

    ShiftY := Card.RowTop + Row * Card.RowPitch - NameY;
    if Theme.Score.HorizontalBars then
      ShiftX := 0
    else if Card.UnderAvatar then
      ShiftX := Max(0, Card.HeaderRight + NameSize / 6 - BoxX)
    else
      ShiftX := Max(0, Card.HeaderRight + NameSize - BoxX);
    NameText.X := BoxX + ShiftX + BoxStatic.Texture.W + NameSize / 6;
    ScoreText.Size := ScoreSize * 0.90;

    NameText.Y := NameY + ShiftY;
    ScoreText.Y := ValueY + ShiftY;
    BoxStatic.Texture.X := BoxX + ShiftX;
    BoxStatic.Texture.Y := BoxY + ShiftY;
    ScoreText.Text := IntToStr(Points);
    LabelWidth := ScoreText.X - NameText.X - MeasureText(ScoreText, ScoreText.Text) - NameSize / 4;
    RawSuffix := '';
    if HasRaw then RawSuffix := ' (' + IntToStr(Raw) + ')';
    FullWidth := MeasureText(NameText, Caption + RawSuffix);
    if FullWidth > LabelWidth then
      NameText.Size := NameSize * EnsureRange(LabelWidth / FullWidth, 0.74, 1.0);
    Font := ResolveThemeFont(NameText.FontFile, NameText.Font);
    RawWidth := MeasureText(NameText, RawSuffix);
    NameText.Text := FitTextToWidth(Caption, Max(1, LabelWidth - RawWidth),
      Font, NameText.Style, NameText.Size) + RawSuffix;

    NameText.Visible := true;
    ScoreText.Visible := true;
    BoxStatic.Visible := true;
    BoxStatic.Draw;
    NameText.Draw;
    ScoreText.Draw;
    NameText.Visible := false;
    ScoreText.Visible := false;
    BoxStatic.Visible := false;

    NameText.X := NameX;
    NameText.Y := NameY;
    ScoreText.Y := ValueY;
    NameText.Size := NameSize;
    ScoreText.Size := ScoreSize;
    NameText.Reflection := NameReflection;
    ScoreText.Reflection := ScoreReflection;
    BoxStatic.Texture.X := BoxX;
    BoxStatic.Texture.Y := BoxY;
  end;

begin
  Capacity := Card.RowsPerPage;
  FirstMember := Min(Page, Card.Pages - 1) * Capacity;
  for Member := FirstMember to Min(High(Members), FirstMember + Capacity - 1) do
    with Members[Member] do
      DrawMemberRow(Member - FirstMember, LabelText, Points, HasRaw, Raw);
end;

end.
