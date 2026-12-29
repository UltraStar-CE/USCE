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
 * $URL: svn://basisbit@svn.code.sf.net/p/ultrastardx/svn/trunk/src/menu/UMenuText.pas $
 * $Id: UMenuText.pas 2293 2010-04-23 22:39:26Z tobigun $
 *}

unit UMenuText;

interface

{$IFDEF FPC}
  {$MODE Delphi}
{$ENDIF}

{$I switches.inc}

uses
  math,
  SysUtils,
  sdl2,
  UText,
  UPath,
  UMenuInteract;

type
  TText = class
    private
      SelectBool:  boolean;
      TextString:  UTF8String;
      NamePrediction: UTF8String;
      NameEditing: boolean;
      TextTiles:   array of UTF8String;
      TextTileBoldStart: array of boolean;
      FitBaseSize: single;
      LastFitSize: single;

      STicks:      cardinal;
      SelectBlink: boolean;

      function GetLineCount: integer;
    public
      X:       single;
      Y:       single;
      Z:       single;
      MoveX:   single;       // some modifier for x - position that don't affect the single Y
      MoveY:   single;       // some modifier for y - position that don't affect the single Y
      W:       single;       // text wider than W is wrapped
      H:       single;       // text higher than H is decreased in font size
      Size:    single;
      ColR:    single;
      ColG:    single;
      ColB:    single;

      Alpha:   single;
      Int:     single;
      Font:    integer;
      FontFile: IPath;
      Style:   integer;
      Visible: boolean;
      KeyHintRowHeight: single;
      InlineMarkup: boolean; // opt in for generated rich text, never song/player metadata
      Align:   integer; // 0 = left, 1 = center, 2 = right
      SingleLineWidth: single; // optional display limit for a single-line editor

      // reflection
      Reflection:        boolean;
      ReflectionSpacing: single;

      NameEntryField: boolean;
      TeamNameField: boolean;
      NameSuggestionWidth: single;
      Writable: boolean;
      procedure TypeNameCharacter(const Value: UTF8String);
      procedure ApplyNameTemplate(const Value: UTF8String);
      procedure DeleteNameCharacter;
      procedure SuggestRecentName;
      function AcceptNameSuggestion: boolean;
      function CancelNameSuggestion: boolean;

      procedure SetSelect(Value: boolean);
      property Selected: boolean read SelectBool write SetSelect;

      procedure SetText(Value: UTF8String);
      property  Text: UTF8String read TextString write SetText;

      property LineCount: integer read GetLineCount;

      procedure DeleteLastLetter; //< Deletes the rightmost letter

      procedure Draw;
      procedure DrawEmphasized(Emphasized: boolean);
      constructor Create; overload;
      constructor Create(X, Y: single; const Text: UTF8String); overload;
      constructor Create(ParX, ParY, ParW, ParH: single; ParFont, ParStyle: integer; ParSize, ParColR, ParColG, ParColB: single; ParAlign: integer; const ParText: UTF8String; ParReflection: boolean; ParReflectionSpacing: single; ParZ: single; Writable: boolean); overload;

      function GetMouseOverArea: TMouseOverRect;
  end;

procedure DrawKeyFrame(X, Y, Z, W, H, R, G, B, A: real;
  Reflection: boolean; ReflectionSpacing: real);
function KeycapReflectionSpacing(Y, H, Spacing: real): real;
procedure DrawKeyLabel(const Key: UTF8String; X, Y, Z, W, H, MaxSize: real;
  Reflection: boolean; ReflectionSpacing: real);

implementation

uses
  UGraphic,
  UFont,
  URenderer,
  UIni,
  UThemes,
  URecentNames,
  UDisplay,
  UScale,
  UUnicodeStringHelper,
  UUnicodeUtils,
  StrUtils;

procedure TText.TypeNameCharacter(const Value: UTF8String);
var Edited: UTF8String;
begin
  NameEntryField := true;
  Edited := TypeNameInput(NameEditing, Text, Value);
  Text := Edited;
  NameEditing := true;
  SuggestRecentName;
end;

procedure TText.ApplyNameTemplate(const Value: UTF8String);
begin
  Text := Value;
  NameEditing := true;
  NamePrediction := '';
end;

procedure TText.DeleteNameCharacter;
begin
  NameEntryField := true;
  DeleteLastLetter;
  NameEditing := true;
  SuggestRecentName;
end;

procedure TText.SuggestRecentName;
begin
  NamePrediction := '';
  if Assigned(Ini) and (Theme.NameSuggestionAlpha > 0) then
  begin
    if TeamNameField then
      NamePrediction := PredictRecentName(Ini.RecentTeamNames, Text)
    else
      NamePrediction := PredictRecentName(Ini.RecentNames, Text);
  end;
end;

function TText.AcceptNameSuggestion: boolean;
var Value: UTF8String;
begin
  Result := NamePrediction <> '';
  if Result then
  begin
    Value := NamePrediction;
    NamePrediction := '';
    Text := Value;
    NameEditing := true;
  end;
end;

function TText.CancelNameSuggestion: boolean;
begin
  Result := NamePrediction <> '';
  NamePrediction := '';
end;

function InlineBoldStyle(BaseStyle: integer): integer;
begin
  if (BaseStyle = ftRegular) then
    Result := ftBold
  else
    Result := BaseStyle;
end;

function TextLineSpacingFactor(Style: integer): real;
begin
  if (Style = ftBold) then
    Result := 0.93
  else
    Result := 0.85;
end;

function InlineBoldStateAt(const Value: UTF8String; Position: cardinal): boolean;
var
  MarkerPos: integer;
  StartPos: integer;
begin
  Result := false;
  StartPos := 1;
  MarkerPos := PosEx('**', Value, StartPos);
  while (MarkerPos > 0) and (MarkerPos < integer(Position)) do
  begin
    Result := not Result;
    StartPos := MarkerPos + 2;
    MarkerPos := PosEx('**', Value, StartPos);
  end;
end;

// Bold chord hints already carry localized key names, such as Ctrl+F.
function InlineChord(const Text: UTF8String; Bold: boolean; out FirstKey, SecondKey: UTF8String): boolean;
var Separator: integer;
begin
  // A single key is explicit so ordinary bold text (e.g. "Type") stays unframed.
  if Bold and (Length(Text) > 2) and (Text[1] = '[') and (Text[Length(Text)] = ']') then
  begin
    FirstKey := Copy(Text, 2, Length(Text) - 2);
    SecondKey := '';
    Exit(true);
  end;
  Separator := Pos('+', Text);
  Result := Bold and (Separator > 1) and (Separator < Length(Text)) and
    (PosEx('+', Text, Separator + 1) = 0);
  if not Result then Exit;
  FirstKey := Trim(Copy(Text, 1, Separator - 1));
  SecondKey := Trim(Copy(Text, Separator + 1, MaxInt));
  Result := (FirstKey <> '') and (SecondKey <> '');
end;

function KeyHintWidth(const Key: UTF8String; FontSize: real): real;
begin
  Result := TextWidth(Key) + FontSize * 0.36;
end;

const
  KeyFrameStroke = 0.09;

procedure DrawKeyFrame(X, Y, Z, W, H, R, G, B, A: real;
  Reflection: boolean; ReflectionSpacing: real);
begin
  Renderer.DrawRoundedOutline(X, Y, Z, W, H, R, G, B, A, 0.20, KeyFrameStroke,
    Reflection, ReflectionSpacing);
end;

function KeycapReflectionSpacing(Y, H, Spacing: real): real;
var
  ScaleY: single;
  MirrorY: real;
begin
  ScaleY := GetLayoutScaleY;
  if ScaleY > 0 then
    Result := Max(2 / ScaleY, Spacing)
  else
    Result := Max(0, Spacing);
  MirrorY := Theme.KeycapFooterMirrorY(Y, H);
  if MirrorY >= 0 then
    Result := Max(Result, 2 * (MirrorY - Y - H));
end;

procedure DrawKeyLabel(const Key: UTF8String; X, Y, Z, W, H, MaxSize: real;
  Reflection: boolean; ReflectionSpacing: real);
var
  Font: TFont;
  Bounds: TBoundsDbl;
  OriginalSize, ScaleX, ScaleY, Inset, FitScale, Baseline, LabelX: real;
begin
  OriginalSize := GetFontSize;
  SetFontSize(MaxSize);
  Font := Fonts[CurrentFont.FontFamily][CurrentFont.FontStyle].Font;
  Bounds := Font.BBox(Key, false);
  ScaleX := GetLayoutScaleX;
  ScaleY := GetLayoutScaleY;
  if (ScaleX > 0) and (ScaleY > 0) and
     (Bounds.Right > Bounds.Left) and (Bounds.Top > Bounds.Bottom) then
  begin
    // Match the stroke's pixel sizing and leave at least its width as a gap.
    Inset := 2 * KeyFrameStroke * Min(W * ScaleX, H * ScaleY);
    FitScale := Min((W - 2 * Inset / ScaleX) / (Bounds.Right - Bounds.Left),
                    (H - 2 * Inset / ScaleY) / (Bounds.Top - Bounds.Bottom));
    if FitScale < 1 then
    begin
      SetFontSize(MaxSize * FitScale);
      Bounds := Font.BBox(Key, false);
    end;
    Baseline := Y + (H + Bounds.Top + Bounds.Bottom) / 2;
    LabelX := X + (W - Bounds.Right - Bounds.Left) / 2;
    if Reflection then
      Font.PrintWithReflectionBand(Key, LabelX, Baseline, Z, Y + H,
        Y + H + ReflectionSpacing, H * DEFAULT_REFLECTION_HEIGHT)
    else
    begin
      SetFontReflection(false, 0);
      Font.Print(Key, LabelX, Baseline, Z);
    end;
  end;
  SetFontSize(OriginalSize);
end;

procedure DrawKeyHint(const Key: UTF8String; X, Y, Z, FontSize, R, G, B, A, RowHeight: real;
  Reflection: boolean; ReflectionSpacing: real);
var
  Font: TFont;
  Bounds: TBoundsDbl;
  FrameY, FrameH, FrameW, FrameReflectionSpacing: real;
begin
  Font := Fonts[CurrentFont.FontFamily][CurrentFont.FontStyle].Font;
  FrameW := KeyHintWidth(Key, FontSize);
  FrameH := FontSize * 0.83;
  if RowHeight > 0 then
  begin
    // Keep the outline centered in the footer row.
    FrameH := Min(RowHeight, FontSize * 0.95);
    FrameY := Y + (RowHeight - FrameH) / 2;
  end
  else
  begin
    Bounds := Font.BBox(UTF8String('H'), false);
    FrameY := Y + Font.Ascender - (Bounds.Top + Bounds.Bottom + FrameH) / 2;
  end;

  // Match the caption's mirror line where there is room below the frame.
  FrameReflectionSpacing := KeycapReflectionSpacing(FrameY, FrameH, ReflectionSpacing - Font.Descender +
    2 * (Font.Ascender + Y - FrameY - FrameH));
  DrawKeyFrame(X, FrameY, Z, FrameW, FrameH, R, G, B, A, Reflection, FrameReflectionSpacing);
  DrawKeyLabel(Key, X, FrameY, Z, FrameW, FrameH, FontSize * 0.9, Reflection, FrameReflectionSpacing);
end;

function InlineTextWidth(const Value: UTF8String; BaseStyle: integer; FontSize: real;
    InitialBold: boolean = false): real;
var
  Bold: boolean;
  MarkerPos: integer;
  Segment: UTF8String;
  StartPos: integer;
  CurrentStyle: integer;

  procedure AddSegment(const Text: UTF8String);
  var FirstKey, SecondKey: UTF8String;
  begin
    if Text = '' then
      Exit;
    if Bold then
      CurrentStyle := InlineBoldStyle(BaseStyle)
    else
      CurrentStyle := BaseStyle;
    SetFontStyle(CurrentStyle);
    SetFontSize(FontSize);
    if InlineChord(Text, Bold, FirstKey, SecondKey) then
    begin
      Result := Result + KeyHintWidth(FirstKey, FontSize);
      if SecondKey <> '' then
        Result := Result + TextWidth(' + ') + KeyHintWidth(SecondKey, FontSize);
    end
    else
      Result := Result + TextWidth(Text);
  end;
begin
  Result := 0;
  Bold := InitialBold;
  StartPos := 1;
  MarkerPos := PosEx('**', Value, StartPos);
  while MarkerPos > 0 do
  begin
    Segment := Copy(Value, StartPos, MarkerPos - StartPos);
    AddSegment(Segment);
    Bold := not Bold;
    StartPos := MarkerPos + 2;
    MarkerPos := PosEx('**', Value, StartPos);
  end;
  AddSegment(Copy(Value, StartPos, Length(Value) - StartPos + 1));
  SetFontStyle(BaseStyle);
  SetFontSize(FontSize);
end;

procedure PrintInlineText(const Value: UTF8String; X, Y, Z: real; BaseStyle: integer;
    FontSize, R, G, B, A: single; InitialBold, Reflection: boolean; ReflectionSpacing, KeyHintRowHeight: real);
var
  Bold: boolean;
  FooterMirrorY: real;
  CurrentX: real;
  MarkerPos: integer;
  Segment: UTF8String;
  StartPos: integer;
  CurrentStyle: integer;

  procedure PrintSegment(const Text: UTF8String);
  var
    FirstKey, SecondKey: UTF8String;
    Font: TFont;
    CaptionSpacing: real;
  begin
    if Text = '' then
      Exit;
    if Bold then
      CurrentStyle := InlineBoldStyle(BaseStyle)
    else
      CurrentStyle := BaseStyle;
    SetFontStyle(CurrentStyle);
    SetFontSize(FontSize);
    CaptionSpacing := ReflectionSpacing;
    if FooterMirrorY >= 0 then
    begin
      Font := Fonts[CurrentFont.FontFamily][CurrentFont.FontStyle].Font;
      CaptionSpacing := Max(CaptionSpacing, 2 * (FooterMirrorY - Y - Font.Ascender) + Font.Descender);
    end;
    SetFontReflection(Reflection, CaptionSpacing);
    SetFontColor(R, G, B, A);
    SetFontZ(Z);
    if InlineChord(Text, Bold, FirstKey, SecondKey) then
    begin
      DrawKeyHint(FirstKey, CurrentX, Y, Z, FontSize, R, G, B, A, KeyHintRowHeight, Reflection, ReflectionSpacing);
      CurrentX := CurrentX + KeyHintWidth(FirstKey, FontSize);
      if SecondKey = '' then Exit;
      SetFontPos(CurrentX, Y);
      PrintText(' + ');
      CurrentX := CurrentX + TextWidth(' + ');
      DrawKeyHint(SecondKey, CurrentX, Y, Z, FontSize, R, G, B, A, KeyHintRowHeight, Reflection, ReflectionSpacing);
      CurrentX := CurrentX + KeyHintWidth(SecondKey, FontSize);
    end
    else
    begin
      SetFontPos(CurrentX, Y);
      PrintText(Text);
      CurrentX := CurrentX + TextWidth(Text);
    end;
  end;

begin
  FooterMirrorY := -1;
  if Reflection then
    FooterMirrorY := Theme.KeycapFooterMirrorY(Y, KeyHintRowHeight);
  Bold := InitialBold;
  CurrentX := X;
  StartPos := 1;
  MarkerPos := PosEx('**', Value, StartPos);
  while MarkerPos > 0 do
  begin
    Segment := Copy(Value, StartPos, MarkerPos - StartPos);
    PrintSegment(Segment);
    Bold := not Bold;
    StartPos := MarkerPos + 2;
    MarkerPos := PosEx('**', Value, StartPos);
  end;
  PrintSegment(Copy(Value, StartPos, Length(Value) - StartPos + 1));
  SetFontStyle(BaseStyle);
  SetFontSize(FontSize);
  SetFontColor(R, G, B, A);
end;

procedure TText.SetSelect(Value: boolean);
begin
  if SelectBool and not Value then
  begin
    AcceptNameSuggestion;
    NameEditing := false;
  end;
  SelectBool := Value;

  // set cursor visible
  SelectBlink := true;
  STicks := SDL_GetTicks() div 550;
end;

procedure TText.SetText(Value: UTF8String);
var
  DecFontSize: boolean = true; // how to handle strings that are too long to fit a given height, either decrease font size or cut off with ellipsis
  MaxSize:     single;

  function TileWidth(const Value: UTF8String; TextSize: single; InitialBold: boolean): real;
  begin
    if InlineMarkup then
      Result := InlineTextWidth(Value, Style, TextSize, InitialBold)
    else
    begin
      SetFontStyle(Style);
      SetFontSize(TextSize);
      Result := TextWidth(Value);
    end;
  end;

  function BuildTiles(TextSize: single; StoreTiles: boolean): word;
  var
    NextPos:     cardinal;  // next pos of a space etc.
    LastPos:     cardinal;  // last pos "
    LastBreak:   cardinal;  // last break
    isBreak:     boolean;   // true if the break is not caused because the text is out of the area
    FirstWord:   word;      // is first word after break?
    Len:         word;      // length of the tiles array

    function GetNextPos: boolean;
    var
      T1, {T2,} T3: cardinal;
    begin
      LastPos := NextPos;

      // next space (if width is given)
      if (W > 0) then
        T1 := PosEx(' ', Value, LastPos + 1)
      else
        T1 := Length(Value);

      {// next -
      T2 := PosEx('-', Value, LastPos + 1);}

      // next break
      T3 := PosEx('\n', Value, LastPos + 1);

      if T1 = 0 then
        T1 := Length(Value);
      {if T2 = 0 then
        T2 := Length(Value); }
      if T3 = 0 then
        T3 := Length(Value);

      // get nearest pos
      NextPos := min(T1, T3{min(T2, T3)});

      if (LastPos = cardinal(Length(Value))) then
        NextPos := 0;

      isBreak := (NextPos = T3) and (NextPos <> cardinal(Length(Value)));
      Result := (NextPos <> 0);
    end;

    procedure AddBreak(const From, bTo: cardinal);
    begin
      if (isBreak) or (bTo - From >= 1) then
      begin
        Inc(Len);
        if StoreTiles then
        begin
          SetLength(TextTiles, Len);
          SetLength(TextTileBoldStart, Len);
          TextTiles[Len-1] := Trim(Copy(Value, From, bTo - From));
          TextTileBoldStart[Len-1] := InlineMarkup and InlineBoldStateAt(Value, From);
        end;

        if isBreak then
          LastBreak := bTo + 2
        else
          LastBreak := bTo + 1;
        FirstWord := 0;
      end;
    end;
  begin
    isBreak := false;

    // exit if there is no need to create tiles
    if (SingleLineWidth > 0) or ((W <= 0) and (Pos('\n', Value) = 0)) then
    begin
      Len := 1;
      if StoreTiles then
      begin
        SetLength(TextTiles, 1);
        SetLength(TextTileBoldStart, 1);
        TextTiles[0] := Value;
        TextTileBoldStart[0] := false;
      end;
      Result := Len;
      Exit;
    end;

    if StoreTiles then
    begin
      SetLength(TextTiles, 0);
      SetLength(TextTileBoldStart, 0);
    end;
    Len := 0;

    // reset counter vars
    LastPos := 1;
    NextPos := 1;
    LastBreak := 1;
    FirstWord := 1;

    if (W > 0) then
    begin
      // set font properties
      SetFontFamily(ResolveThemeFont(FontFile, Font));
      SetFontStyle(Style);
      SetFontSize(TextSize);
    end;

    // go through text
    while GetNextPos do
    begin
      // break in text
      if isBreak then
      begin
        // look for break before the break
        if (TileWidth(Copy(Value, LastBreak, NextPos - LastBreak + 1),
            TextSize, InlineBoldStateAt(Value, LastBreak)) > W) and
            (NextPos - LastPos > 1) then
        begin
          isBreak := false;
          // not the first word after break, so we don't have to break within a word
          if (FirstWord > 1) then
            // add break before actual position, because there the text fits the area
            AddBreak(LastBreak, LastPos);
        end;

        isBreak := true;
        // add break from text
        AddBreak(LastBreak, NextPos);
      end
      // text comes out of the text area -> create break
      else if (TileWidth(Copy(Value, LastBreak, NextPos - LastBreak + 1),
          TextSize, InlineBoldStateAt(Value, LastBreak)) > W) then
      begin
        // not the first word after break, so we don't have to break within a word
        if (FirstWord > 1) then
          // add break before actual position, because there the text fits the area
          AddBreak(LastBreak, LastPos);
      end;
      Inc(FirstWord);
    end;
    // add ending
    AddBreak(LastBreak, Length(Value) + 1);
    Result := Len;
  end;

  function TextFits(TextSize: single): boolean;
  begin
    Result := (H <= 0) or
        (BuildTiles(TextSize, false) * TextSize * TextLineSpacingFactor(Style) <= H);
  end;

  function FindFitSize(MaximumSize: single): single;
  begin
    // Preserve the original whole-pixel decrement behavior. In particular,
    // integer theme sizes must not become fractional and blur in the renderer.
    Result := MaximumSize;
    while (Result > 1) and (not TextFits(Result)) do
      Result := Max(1, Result - 1);
  end;

begin
  // set TextString
  NamePrediction := '';
  NameEditing := false;
  TextString := Value;

  // set cursor visible
  SelectBlink := true;
  STicks := SDL_GetTicks() div 550;

  if (FitBaseSize <= 0) or ((LastFitSize > 0) and (Abs(Size - LastFitSize) > 0.05)) then
    FitBaseSize := Size;

  // if a height is given, there are only two ugly solutions (but prettier than overlapping text, e.g. artist/title in song menu)
  // a) decrease font size
  // b) cut off the last lines
  // until the text fits within the given height
  if (H > 0) and DecFontSize and (FitBaseSize > 0) then
  begin
    MaxSize := FitBaseSize;
    Size := FindFitSize(MaxSize);
    BuildTiles(Size, true);
  end
  else
    BuildTiles(Size, true);

  if (H > 0) and (not DecFontSize) and
      (Length(TextTiles) * Size * TextLineSpacingFactor(Style) > H) then
  begin
    SetLength(TextTiles, trunc(H / Size));
    SetLength(TextTileBoldStart, Length(TextTiles));
    if (Length(TextTiles) > 0) then
      TextTiles[High(TextTiles)] := TextTiles[High(TextTiles)] + '...';
  end;

  LastFitSize := Size;
end;

procedure TText.DeleteLastLetter;
begin
  SetText(UTF8Copy(TextString, 1, LengthUTF8(TextString)-1));
end;

function TText.GetLineCount: integer;
begin
  Result := Length(TextTiles);
end;

procedure TText.DrawEmphasized(Emphasized: boolean);
var OriginalStyle: integer;
begin
  OriginalStyle := Style;
  if Emphasized and (Style = ftRegular) then Style := ftBold;
  try Draw;
  finally Style := OriginalStyle; end;
end;

procedure TText.Draw;
var
  X2, Y2: single;
  tmpText2, Text2:  UTF8String;
  I:      integer;
  Ticks:  cardinal;
  Suffix: UTF8String;
  WideSuffix: UnicodeString;
  PrefixWidth: single;

  function VisibleLine(const Value: UTF8String): UTF8String;
  const Omitted = '...';
  var
    Limit: single;
    Count, LeftBound, RightBound, Middle: integer;
    Candidate: UTF8String;
  begin
    Limit := SingleLineWidth;
    if SelectBool and Writable then Limit := Limit - TextWidth('|');
    if TextWidth(Value) <= Limit then Exit(Value);
    Result := '';
    if TextWidth(Omitted) > Limit then Exit;
    Result := Omitted;
    Count := LengthUTF8(Value);
    LeftBound := 1;
    RightBound := Count - 1;
    while LeftBound <= RightBound do
    begin
      Middle := (LeftBound + RightBound) div 2;
      if SelectBool then Candidate := Omitted + UTF8Copy(Value, Count - Middle + 1, Middle)
      else Candidate := UTF8Copy(Value, 1, Middle) + Omitted;
      if TextWidth(Candidate) <= Limit then
      begin
        Result := Candidate;
        LeftBound := Middle + 1;
      end
      else RightBound := Middle - 1;
    end;
  end;
begin
  if Visible then
  begin
    SetFontFamily(ResolveThemeFont(FontFile, Font));
    SetFontStyle(Style);
    SetFontSize(Size);
    SetFontItalic(false);

    SetFontColor(ColR*Int, ColG*Int, ColB*Int, Alpha);

    // reflection
    if Reflection then
      SetFontReflection(true, ReflectionSpacing)
    else
      SetFontReflection(false,0);

    // if selected set blink...
    if SelectBool then
    begin
      Ticks := SDL_GetTicks() div 550;
      if Ticks <> STicks then
      begin // change visability
        STicks := Ticks;
        SelectBlink := Not SelectBlink;
      end;
    end;

    {if (false) then // no width set draw as one long string
    begin
      if not (SelectBool AND SelectBlink) then
        Text2 := Text
      else
        Text2 := Text + '|';

      case Align of
        0: X2 := X;
        1: X2 := X - TextWidth(Text2)/2;
        2: X2 := X - TextWidth(Text2);
      end;

      SetFontPos(X2, Y);
      PrintText(Text2);
      SetFontStyle(ftNormal); // reset to default
    end
    else
    begin}
    if (NamePrediction <> '') and SelectBool then
    begin
      if Length(TextTiles) <> 1 then NamePrediction := ''
      else
      begin
        WideSuffix := Copy(UTF8Decode(NamePrediction), Length(UTF8Decode(Text)) + 1, MaxInt);
        Suffix := UTF8Encode(WideSuffix);
        while (NameSuggestionWidth > 0) and (Suffix <> '') and
          (TextWidth(Text + Suffix) > NameSuggestionWidth) do
        begin
          SetLength(WideSuffix, Length(WideSuffix) - 1);
          if (Length(WideSuffix) > 0) and (Ord(WideSuffix[Length(WideSuffix)]) >= $D800) and (Ord(WideSuffix[Length(WideSuffix)]) <= $DBFF) then
            SetLength(WideSuffix, Length(WideSuffix) - 1);
          Suffix := UTF8Encode(WideSuffix);
        end;
        if Suffix = '' then NamePrediction := '';
        PrefixWidth := TextWidth(Text);
        case Align of
          1: X2 := X + MoveX - TextWidth(Text + Suffix) / 2;
          2: X2 := X + MoveX - TextWidth(Text + Suffix);
          else X2 := X + MoveX;
        end;
        SetFontPos(X2, Y + MoveY);
        SetFontZ(Z);
        PrintText(Text);
        SetFontColor(ColR*Int, ColG*Int, ColB*Int, Alpha * Theme.NameSuggestionAlpha);
        SetFontPos(X2 + PrefixWidth, Y + MoveY);
        PrintText(Suffix);
        SetFontColor(ColR*Int, ColG*Int, ColB*Int, Alpha);
        if Writable and SelectBlink then
        begin
          SetFontPos(X2 + PrefixWidth, Y + MoveY);
          PrintText('|');
        end;
        SetFontFamily(0);
        SetFontStyle(ftRegular);
        Exit;
      end;
    end;

    // now use always:
    // draw text as many strings
      Y2 := Y + MoveY;
      for I := 0 to High(TextTiles) do
      begin
        tmpText2 := TextTiles[I];
        if SingleLineWidth > 0 then tmpText2 := VisibleLine(tmpText2);

        if (not (SelectBool and SelectBlink)) or (I <> High(TextTiles)) then
        begin
          Text2 := tmpText2;
        end
        else
        begin
          if (Writable) then
            Text2 := tmpText2 + '|'
          else
            Text2 := tmpText2;
        end;

        if InlineMarkup and (TextTileBoldStart[I] or (Pos('**', tmpText2) > 0)) then
        begin
          case Align of
            1: X2 := X + MoveX - InlineTextWidth(tmpText2, Style, Size, TextTileBoldStart[I])/2; { centered }
            2: X2 := X + MoveX - InlineTextWidth(tmpText2, Style, Size, TextTileBoldStart[I]); { right aligned }
            else X2 := X + MoveX; { left aligned (default) }
          end;

          PrintInlineText(Text2, X2, Y2, Z, Style, Size, ColR*Int, ColG*Int, ColB*Int, Alpha,
            TextTileBoldStart[I], Reflection, ReflectionSpacing, KeyHintRowHeight);
        end
        else
        begin
          // Keep ordinary text byte-for-byte on the master drawing path.
          case Align of
            1: X2 := X + MoveX - TextWidth(tmpText2)/2; { centered }
            2: X2 := X + MoveX - TextWidth(tmpText2); { right aligned }
            else X2 := X + MoveX; { left aligned (default) }
          end;

          SetFontPos(X2, Y2);
          SetFontZ(Z);
          PrintText(Text2);
        end;

        {if Size >= 10 then
          Y2 := Y2 + Size * 0.93
        else}
        if (Style = ftBold) then
          Y2 := Y2 + Size * 0.93
        else
          Y2 := Y2 + Size * 0.85;
      end;

      // reset to default
      SetFontFamily(0);
      SetFontStyle(ftRegular);

    //end;
  end;
end;

constructor TText.Create;
begin
  Create(0, 0, '');
end;

constructor TText.Create(X, Y: single; const Text: UTF8String);
begin
  Create(X, Y, 0, 0, 0, ftRegular, 30, 0, 0, 0, 0, Text, false, 0, 0, false);
end;

constructor TText.Create(ParX, ParY, ParW, ParH: single;
                         ParFont, ParStyle: integer;
                         ParSize, ParColR, ParColG, ParColB: single;
                         ParAlign: integer;
                         const ParText: UTF8String;
                         ParReflection: boolean;
                         ParReflectionSpacing: single;
                         ParZ: single;
                         Writable: boolean);
begin
  inherited Create;
  Alpha := 1;
  X := ParX;
  Y := ParY;
  W := ParW;
  H := ParH;
  Z := ParZ;
  Font := ParFont;
  Style := ParStyle;
  Size := ParSize;
  InlineMarkup := false;
  Text := ParText;
  ColR := ParColR;
  ColG := ParColG;
  ColB := ParColB;
  Int := 1;
  Align := ParAlign;
  SelectBool := false;
  Visible := true;
  Reflection := ParReflection;
  ReflectionSpacing := ParReflectionSpacing;
  Writable := Writable;
end;

function TText.GetMouseOverArea: TMouseOverRect;
begin
  if not(Display.Cursor_HiddenByScreen) then
  begin
    if (Align = 0) then
    begin
      Result.X := X;
      Result.Y := Y;
      Result.W := TextWidth(Text);
      Result.H := Size;
    end;

    if (Align = 1) then
    begin
      Result.X := X -TextWidth(Text)/2;
      Result.Y := Y;
      Result.W := TextWidth(Text);
      Result.H := Size;
    end;

    if (Align = 2) then
    begin
      if (W <> 0) then
        Result.X := X - W
      else
        Result.X := X - TextWidth(Text);

      Result.Y := Y;

      if (W <> 0) then
        Result.W := W
      else
        Result.W := TextWidth(Text);

      Result.H := Size;
    end;
  end;
end;

end.
