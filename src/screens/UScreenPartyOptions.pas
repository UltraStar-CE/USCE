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
 * $URL: https://ultrastardx.svn.sourceforge.net/svnroot/ultrastardx/trunk/src/screens/UScreenPartyOptions.pas $
 * $Id: UScreenPartyOptions.pas 2146 2010-02-22 18:27:15Z k-m_schindler $
 *}

unit UScreenPartyOptions;

interface

{$IFDEF FPC}
  {$MODE Delphi}
{$ENDIF}

{$I switches.inc}

uses
  UDisplay,
  UFiles,
  UMenu,
  UMusic,
  UNote,
  sdl2,
  SysUtils,
  UThemes;

type
  TScreenPartyOptions = class(TMenu)
    private
      SelectMode:     cardinal;
      SelectLevel:     cardinal;
      SelectHighscores: cardinal;
      SelectReactions: cardinal;
      DifficultyChoice: integer;
      ReactionChoice: integer;

      Mode: integer;
    public
      constructor Create; override;
      function ParseInput(PressedKey: cardinal; CharCode: UCS4Char; PressedDown: boolean; Repeated: boolean = false): boolean; override;
      procedure OnShow; override;

      procedure InitClassic;
      procedure InitTournament;
      procedure InitTicTacToe;
  end;

const
  ID='ID_030';   //for help system

implementation

uses
  UGraphic,
  UHelp,
  UIni,
  ULanguage,
  ULog,
  UMain,
  UParty,
  ULockdownUI,
  URemoteBridgeIPC,
  USong,
  USongs,
  UUnicodeUtils;

function TScreenPartyOptions.ParseInput(PressedKey: cardinal; CharCode: UCS4Char; PressedDown: boolean; Repeated: boolean = false): boolean;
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

    // check special keys
    case PressedKey of
      SDLK_ESCAPE,
      SDLK_BACKSPACE :
        begin
          AudioPlayback.PlaySound(SoundLib.Back);
          FadeTo(@ScreenMain);
        end;

      SDLK_TAB:
        begin
          ScreenPopupHelp.ShowPopup();
        end;

      SDLK_RETURN:
        begin
          //Save Difficulty
          if Ini.FixedDifficulty = 0 then
            Ini.Difficulty := DifficultyChoice;
          Ini.PartyReactions := ReactionChoice;
          Party.ReactionsEnabled := ReactionChoice = 1;
          Ini.SaveLevel;
          Ini.Save;

          case Mode of
            0: InitClassic;
            1: InitTournament;
            2: InitTicTacToe;
          end;

        end;
      // Up and Down could be done at the same time,
      // but I don't want to declare variables inside
      // functions like this one, called so many times
      SDLK_DOWN:    InteractNext;
      SDLK_UP:      InteractPrev;
      SDLK_RIGHT:
        begin
          AudioPlayback.PlaySound(SoundLib.Option);
          InteractInc;
        end;
      SDLK_LEFT:
        begin
          AudioPlayback.PlaySound(SoundLib.Option);
          InteractDec;
        end;
    end;
  end;
end;

constructor TScreenPartyOptions.Create;
var
  ReactionsControl: TThemeSelectSlide;
begin
  inherited Create;

  Mode := 0;

  //Load Screen From Theme
  LoadFromTheme(Theme.PartyOptions);

  Theme.PartyOptions.SelectMode.oneItemOnly := true;
  Theme.PartyOptions.SelectMode.showArrows := true;
  SelectMode := AddSelectSlide(Theme.PartyOptions.SelectMode, Mode,
    [Language.Translate('PARTY_SESSION_REGULAR'), Language.Translate('PARTY_SESSION_CHAMPIONSHIP'),
     Language.Translate('PARTY_SESSION_TIC_TAC_TOE')]);

  Theme.PartyOptions.SelectLevel.oneItemOnly := true;
  Theme.PartyOptions.SelectLevel.showArrows := true;
  DifficultyChoice := Ini.EffectiveLevel(Ini.Difficulty);
  SelectLevel := AddSelectSlide(Theme.PartyOptions.SelectLevel, DifficultyChoice, Theme.ILevel);

  Theme.PartyOptions.SelectHighscores.oneItemOnly := true;
  Theme.PartyOptions.SelectHighscores.showArrows := true;
  SelectHighscores := AddSelectSlide(Theme.PartyOptions.SelectHighscores,
    Ini.PartyHighscores, IPartyHighscoresTranslated);
  ReactionsControl := Theme.PartyOptions.SelectHighscores;
  Inc(ReactionsControl.Y, ReactionsControl.H + 10);
  ReactionsControl.Text := Language.Translate('PARTY_OPTION_AUDIENCE_REACTIONS');
  ReactionChoice := Ini.PartyReactions;
  SelectReactions := AddSelectSlide(ReactionsControl, ReactionChoice,
    [Language.Translate('OPTION_VALUE_OFF'), Language.Translate('OPTION_VALUE_ON')]);

  Interaction := 0;
end;

procedure TScreenPartyOptions.OnShow;
begin
  inherited;

  if not Help.SetHelpID(ID) then
    Log.LogWarn('No Entry for Help-ID ' + ID, 'ScreenPartyOptions');

  Party.Clear;
  ScreenSong.Mode := smNormal;
  if ScreenSong.SelectingPartySongs then
  begin
    ScreenSong.SelectingPartySongs := false;
    RebuildLibrary(false);
  end;
  DifficultyChoice := Ini.EffectiveLevel(Ini.Difficulty);
  SelectsS[SelectLevel].SelectedOption := DifficultyChoice;
  SelectsS[SelectLevel].Visible := Ini.FixedDifficulty = 0;
  if not IsSelectable(Interaction) then InteractNext;
  SelectsS[SelectHighscores].Visible := Ini.PartyCanEdit('individual_highscores');
  SelectsS[SelectReactions].Visible := Ini.PartyCanEdit('audience_reactions');
  SelectsS[SelectHighscores].SelectedOption := Ini.PartyHighscores;
  ReactionChoice := Ini.PartyReactions;
  UpdateSelectSlideOptions(SelectReactions,
    [Language.Translate('OPTION_VALUE_OFF'), Language.Translate('OPTION_VALUE_ON')], ReactionChoice);


  // check if there are loaded modes
  if Party.ModesAvailable then
  begin
    RemoteBridgeIPC.SendGameState('party_options', 0, 0);
    Randomize;
  end
  else
  begin // no modes found
    ScreenPopupError.ShowPopup(Language.Translate('PARTY_NO_AVAILABLE_ROUNDS'));
    Display.AbortScreenChange;
  end;
end;

procedure TScreenPartyOptions.InitClassic;
begin
  ScreenSong.Mode := smPartyClassic;

  AudioPlayback.PlaySound(SoundLib.Start);
  //Go to Player Screen
  FadeTo(@ScreenPartyPlayer);
end;

procedure TScreenPartyOptions.InitTournament;
begin
  Party.SelectFormat(pfChampionship);
  ScreenSong.Mode := smPartyTournament;
  AudioPlayback.PlaySound(SoundLib.Start);
  FadeTo(@ScreenPartyTournamentPlayer);
end;

procedure TScreenPartyOptions.InitTicTacToe;
begin
  Party.SelectFormat(pfTicTacToe);
  ScreenSong.Mode := smPartyClassic;
  FadeTo(@ScreenPartyPlayer, SoundLib.Start);
end;

end.
