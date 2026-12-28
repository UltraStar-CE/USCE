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
 * $URL: svn://basisbit@svn.code.sf.net/p/ultrastardx/svn/trunk/src/screens/UScreenOptionsAdvanced.pas $
 * $Id: UScreenOptionsAdvanced.pas 2338 2010-05-03 21:58:30Z k-m_schindler $
 *}

unit UScreenOptionsAdvanced;

interface

{$IFDEF FPC}
  {$MODE Delphi}
{$ENDIF}

{$I switches.inc}

uses
  UDisplay,
  UFiles,
  UIni,
  UMenu, UMenuSelectSlide,
  UMusic,
  UPartyOptions,
  UThemes,
  sdl2;

type
  TScreenOptionsAdvanced = class(TOptionsMenu)
    private
      PartyPage: boolean;
      PartyButton, JokerCountSlide: integer;
      Schema: TPartyModeOptions;
      Settings, Indices, Slides: TPartyOptionValues;
      ShowInSetup: array of boolean;
      Eyes: TVisibilityIcons;
      procedure LoadPartyWidgets;
      procedure SaveAndReturn;
      procedure UpdatePartyValue;
    public
      constructor Create; override;
      constructor CreateParty;
      destructor Destroy; override;
      function ParseInput(PressedKey: cardinal; CharCode: UCS4Char; PressedDown: boolean; Repeated: boolean = false): boolean; override;
      procedure OnShow; override;
    protected
      procedure LoadWidgets; override;
      procedure LoadLegend; override;
  end;

const
  ID='ID_078';   //for help system

implementation

uses
  UGraphic, URenderer, UScale, Math,
  UParty, UPartyConfiguredRules,
  UHelp,
  ULanguage,
  ULog,
  UUnicodeUtils,
  SysUtils;

type
  InteractionID = (
    iScreenFadeSlide,
    iEffectSingSlide,
    iOnSongClickSlide,
    iAskBeforeDelSlide,
    iPartyPopupSlide,
    iSingScoresSlide,
    iDuetScoresSlide,
    iTopScoresSlide,
    iBackButton
  );

function TScreenOptionsAdvanced.ParseInput(PressedKey: cardinal; CharCode: UCS4Char; PressedDown: boolean; Repeated: boolean = false): boolean;
begin
  Result := true;
  if (PressedDown) then
  begin // Key Down
    // check normal keys
    case PressedKey of
      SDLK_Q:
        begin
          Result := false;
          Exit;
        end;
    end;

    if (Interactions[SelInteraction].Typ = iSelectS) and
       (Interactions[SelInteraction].Num = JokerCountSlide) then
      case PressedKey of
        SDLK_PLUS, SDLK_EQUALS, SDLK_KP_PLUS: PressedKey := SDLK_RIGHT;
        SDLK_MINUS, SDLK_KP_MINUS: PressedKey := SDLK_LEFT;
      end;

    // check special keys
    case PressedKey of
      SDLK_ESCAPE,
      SDLK_BACKSPACE :
        begin
          SaveAndReturn;
        end;
      SDLK_V:
        if PartyPage and not Repeated and (Interactions[SelInteraction].Typ = iSelectS) then
          SelectsS[Interactions[SelInteraction].Num].ToggleVisibility;
      SDLK_TAB:
      begin
        ScreenPopupHelp.ShowPopup();
      end;
      SDLK_RETURN:
        begin
          if Interactions[SelInteraction].Typ = iButton then
          begin
            if not PartyPage and (Interactions[SelInteraction].Num = PartyButton) then
            begin
              FreeAndNil(ScreenOptionsParty);
              ScreenOptionsParty := TScreenOptionsAdvanced.CreateParty;
              FadeTo(@ScreenOptionsParty);
            end
            else SaveAndReturn;
          end;
        end;
      SDLK_DOWN:
        InteractNext;
      SDLK_UP :
        InteractPrev;
      SDLK_RIGHT:
        begin
          if Interactions[SelInteraction].Typ = iSelectS then
          begin
            AudioPlayback.PlaySound(SoundLib.Option);
            InteractInc;
            if PartyPage then UpdatePartyValue;
          end;
        end;
      SDLK_LEFT:
        begin
          if Interactions[SelInteraction].Typ = iSelectS then
          begin
            AudioPlayback.PlaySound(SoundLib.Option);
            InteractDec;
            if PartyPage then UpdatePartyValue;
          end;
        end;
    end;
  end;
end;

constructor TScreenOptionsAdvanced.Create;
begin
  inherited Create;
  JokerCountSlide := -1;
  Description := Language.Translate('SING_OPTIONS_ADVANCED_DESC');
  WhereAmI := Language.Translate('SING_OPTIONS_ADVANCED_WHEREAMI');
  Load;
  Interaction := 0;
end;

// One pair of smooth, tintable icons for all the rows in this menu.
function SetupEye(Shown: boolean): TTexture;
const Size = 64;
var
  Pixels: array[0..Size * Size * 4 - 1] of byte;
  I, J: integer;
  X, Y, D, Slash, Along: double;
begin
  FillChar(Pixels, SizeOf(Pixels), 255);
  for J := 0 to Size - 1 do
    for I := 0 to Size - 1 do
    begin
      X := (I + 0.5) * 24 / Size - 12;
      Y := (J + 0.5) * 24 / Size - 12;
      D := Min(Abs(Hypot(X, Abs(Y) + 4.5) - 11.5) - 1, Hypot(X, Y) - 3.2);
      if not Shown then
      begin
        Along := EnsureRange((X + Y) / 2, -9.0, 9.0);
        Slash := Hypot(X - Along, Y - Along);
        D := Min(Slash - 1, Max(D, 2.6 - Slash));
      end;
      Pixels[(J * Size + I) * 4 + 3] := Round(255 * EnsureRange(0.5 - D * Size / 24, 0.0, 1.0));
    end;
  Result := Renderer.CreateTexture(PChar(@Pixels[0]), nil, Size, Size, TEXTURE_TYPE_TRANSPARENT);
  if Result <> nil then Result.ScaleMode := lsUniform;
end;

destructor TScreenOptionsAdvanced.Destroy;
begin
  Eyes[false].Free;
  Eyes[true].Free;
  inherited;
end;

constructor TScreenOptionsAdvanced.CreateParty;
begin
  inherited Create;
  PartyPage := true;
  Eyes[false] := SetupEye(false);
  Eyes[true] := SetupEye(true);
  Description := Language.Translate('PARTY_SETUP_DEFAULTS');
  WhereAmI := Language.Translate('PARTY_MODE');
  Load;
  Interaction := 0;
end;

procedure TScreenOptionsAdvanced.LoadLegend;
var
  Cap: TThemeStatic;
  Caption: TThemeText;
begin
  inherited;
  if not PartyPage or (Length(Theme.OptionsSub.LegendStatic) = 0) or
     (Length(Theme.OptionsSub.LegendText) = 0) then Exit;
  Cap := Theme.OptionsSub.LegendStatic[High(Theme.OptionsSub.LegendStatic)];
  Caption := Theme.OptionsSub.LegendText[High(Theme.OptionsSub.LegendText)];
  Cap.X := Caption.X + 100;
  Cap.KeyCap := 'V';
  Caption.X := Cap.X + Cap.W + 8;
  Caption.Text := Language.Translate('PARTY_SETUP_VISIBILITY');
  AddStatic(Cap);
  Text[AddText(Caption)].SingleLineWidth := Max(1, 796 - Caption.X);
end;

procedure TScreenOptionsAdvanced.LoadPartyWidgets;
var
  I, J, GroupStart: integer;
  Labels: TPartyOptionLabels;
  procedure BindSetup(Index: integer; const Key: UTF8String);
  begin
    ShowInSetup[Index] := Ini.PartyCanEdit(Key);
    SelectsS[High(SelectsS)].BindVisibility(ShowInSetup[Index], Eyes);
  end;
begin
  AddSelectSlide('SING_OPTIONS_ADVANCED_PARTYPOPUP', Ini.PartyPopup, IPartyPopupTranslated);
  JokerCountSlide := AddSelectSlide('PARTY_JOKERS', Ini.PartyJokers, CreateNumericOptionArray(0, MaxPartyJokers));
  AddSelectSlide('PARTY_JOKER_CHOICE', Ini.PartyJokerChoice,
    [Language.Translate('PARTY_JOKER_RANDOM'), Language.Translate('PARTY_JOKER_CHOOSE')]);
  AddSelectSlide('PARTY_JOKER_COST', Ini.PartyJokerCost,
    [Language.Translate('PARTY_JOKER_ALWAYS'), Language.Translate('PARTY_JOKER_SCORED')]);

  Schema := RandomPartySchema(Party.FormationOptions);
  Settings := Ini.LoadPartyRandomOptions(Schema);
  SetLength(Indices, Length(Schema));
  SetLength(Slides, Length(Schema));
  SetLength(ShowInSetup, Length(Schema) + 2);
  AddSelectSlide('PARTY_HIGHSCORES', Ini.PartyHighscores, IPartyHighscoresTranslated);
  BindSetup(Length(Schema), 'individual_highscores');
  AddSelectSlide('PARTY_OPTION_AUDIENCE_REACTIONS', Ini.PartyReactions,
    [Language.Translate('OPTION_VALUE_OFF'), Language.Translate('OPTION_VALUE_ON')]);
  BindSetup(Length(Schema) + 1, 'audience_reactions');
  AddSection('PARTY_ALL_RANDOM');
  GroupStart := 0;
  for I := 0 to High(Schema) do
  begin
    Indices[I] := PartyOptionIndex(Schema[I], Settings[I]);
    SetLength(Labels, Length(Schema[I].Values));
    for J := 0 to High(Labels) do
    begin
      Labels[J] := IntToStr(Schema[I].Values[J]);
      if (Schema[I].CoverageFor <> '') or
         ((I < High(Schema)) and (Schema[I + 1].CoverageFor <> '')) then
        Labels[J] := Labels[J] + '%';
      if (J < Length(Schema[I].ValueLabels)) and (Schema[I].ValueLabels[J] <> '') then
        Labels[J] := Language.Translate(Schema[I].ValueLabels[J]);
    end;
    Slides[I] := AddSelectSlide(Schema[I].LabelText, Indices[I], Labels);
    if (I = 0) or (PartyOptionGroup(Schema, I) <> PartyOptionGroup(Schema, I - 1)) then
    begin
      GroupStart := I;
      BindSetup(I, PartyOptionGroup(Schema, I));
    end
    else SelectsS[Slides[I]].BindVisibility(ShowInSetup[GroupStart], Eyes);
  end;
end;

procedure TScreenOptionsAdvanced.UpdatePartyValue;
var I, J: integer;
begin
  for I := 0 to High(Schema) do
    if Slides[I] = Interactions[SelInteraction].Num then
    begin
      SetPartyOptionValue(Schema, Settings, I, Schema[I].Values[Indices[I]]);
      for J := 0 to High(Schema) do
      begin
        Indices[J] := PartyOptionIndex(Schema[J], Settings[J]);
        SelectsS[Slides[J]].SelectedOption := Indices[J];
      end;
      Exit;
    end;
end;

procedure TScreenOptionsAdvanced.SaveAndReturn;
var I: integer;
  procedure SaveEditable(Index: integer; const Key: UTF8String);
  begin
    if not ShowInSetup[Index] then Exit;
    if Ini.PartyEditable <> '' then Ini.PartyEditable := Ini.PartyEditable + ',';
    Ini.PartyEditable := Ini.PartyEditable + Key;
  end;
begin
  AudioPlayback.PlaySound(SoundLib.Back);
  if PartyPage then
  begin
    Ini.PartyEditable := '';
    SaveEditable(Length(Schema), 'individual_highscores');
    SaveEditable(Length(Schema) + 1, 'audience_reactions');
    for I := 0 to High(Schema) do SaveEditable(I, PartyOptionGroup(Schema, I));
    Ini.SavePartyRandomOptions(Schema, Settings);
    FadeTo(@ScreenOptionsAdvanced);
  end
  else FadeTo(@ScreenOptions);
  Ini.Save;
end;

procedure TScreenOptionsAdvanced.OnShow;
begin
  inherited;

  Interaction := 0;

  if not Help.SetHelpID(ID) then
    Log.LogWarn('No Entry for Help-ID ' + ID, 'ScreenOptionsAdvanced');
end;

procedure TScreenOptionsAdvanced.LoadWidgets;
var
  NoteType: TNoteType;
  Weight: integer;
  DefaultSuffix: UTF8String;
  WeightOptions: array[0..MaxScoreFactor] of UTF8String;
begin
  if PartyPage then
  begin
    LoadPartyWidgets;
    Exit;
  end;
  AddSelectSlide('SING_OPTIONS_ADVANCED_SCREENFADE', Ini.ScreenFade, IScreenFadeTranslated);
  AddSelectSlide('SING_OPTIONS_ADVANCED_EFFECTSING', Ini.EffectSing, IEffectSingTranslated);
  AddSelectSlide('SING_OPTIONS_ADVANCED_ONSONGCLICK', Ini.OnSongClick, IOnSongClickTranslated);
  AddSelectSlide('SING_OPTIONS_ADVANCED_ASKBEFOREDEL', Ini.AskBeforeDel, IAskbeforeDelTranslated);
  AddSelectSlide('SING_OPTIONS_ADVANCED_SINGSCORES', Ini.SingScores, ISingScoresTranslated);
  AddSelectSlide('SING_OPTIONS_ADVANCED_DUETSCORES', Ini.DuetScores, IDuetScoresTranslated);
  AddSelectSlide('SING_OPTIONS_ADVANCED_TOPSCORES', Ini.TopScores, ITopScoresTranslated);

  AddSection('PARTY_MODE');
  PartyButton := AddButton('PARTY_SETUP_DEFAULTS');

  DefaultSuffix := ' (' + Language.Translate('OPTION_VALUE_DEFAULT') + ')';
  for Weight := Low(WeightOptions) to High(WeightOptions) do
    WeightOptions[Weight] := IntToStr(Weight) + '%';

  AddSection('SING_OPTIONS_ADVANCED_SCORING');
  AddSelectSlide('SING_OPTIONS_ADVANCED_SHOW_RAP_SCORE', Ini.ShowRapScore, ITabsTranslated);
  for NoteType := Low(TNoteType) to High(TNoteType) do
  begin
    Weight := StandardScoreFactor[NoteType];
    WeightOptions[Weight] := WeightOptions[Weight] + DefaultSuffix;
    AddSelectSlide('SING_OPTIONS_ADVANCED_SCORE_WEIGHT_' +
      UpperCase(ScoreFactorName[NoteType]), ScoreFactor[NoteType], WeightOptions);
    WeightOptions[Weight] := IntToStr(Weight) + '%';
  end;
end;

end.
