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
  UMenu,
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
      Settings, Indices, Slides, Editable: TPartyOptionValues;
      procedure LoadPartyWidgets;
      procedure SaveAndReturn;
      procedure UpdatePartyValue;
    public
      constructor Create; override;
      constructor CreateParty;
      function ParseInput(PressedKey: cardinal; CharCode: UCS4Char; PressedDown: boolean; Repeated: boolean = false): boolean; override;
      procedure OnShow; override;
    protected
      procedure LoadWidgets; override;
  end;

const
  ID='ID_078';   //for help system

implementation

uses
  UGraphic,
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

constructor TScreenOptionsAdvanced.CreateParty;
begin
  inherited Create;
  PartyPage := true;
  Description := Language.Translate('PARTY_SETUP_DEFAULTS');
  WhereAmI := Language.Translate('PARTY_MODE');
  Load;
  Interaction := 0;
end;

procedure TScreenOptionsAdvanced.LoadPartyWidgets;
var
  I, J: integer;
  Labels: TPartyOptionLabels;
  procedure AllowSetup(Index: integer; const Key: UTF8String);
  begin
    Editable[Index] := Ord(Ini.PartyCanEdit(Key));
    AddSelectSlide('PARTY_DURING_SETUP', Editable[Index],
      [Language.Translate('PARTY_FIXED'), Language.Translate('PARTY_ADJUSTABLE')]);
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
  SetLength(Editable, Length(Schema) + 2);
  AddSelectSlide('PARTY_HIGHSCORES', Ini.PartyHighscores, IPartyHighscoresTranslated);
  AllowSetup(Length(Schema), 'individual_highscores');
  AddSelectSlide('PARTY_OPTION_AUDIENCE_REACTIONS', Ini.PartyReactions,
    [Language.Translate('OPTION_VALUE_OFF'), Language.Translate('OPTION_VALUE_ON')]);
  AllowSetup(Length(Schema) + 1, 'audience_reactions');
  AddSection('PARTY_ALL_RANDOM');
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
    if (I = High(Schema)) or (PartyOptionGroup(Schema, I) <> PartyOptionGroup(Schema, I + 1)) then
      AllowSetup(I, PartyOptionGroup(Schema, I));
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
    if Editable[Index] = 0 then Exit;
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
