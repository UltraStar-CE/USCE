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
 * $URL: https://ultrastardx.svn.sourceforge.net/svnroot/ultrastardx/branches/experimental/Lua/src/screens/UScreenPartyOptions.pas $
 * $Id: UScreenPartyOptions.pas 2036 2009-12-14 20:59:44Z whiteshark0 $
 *}

unit UScreenPartyTournamentOptions;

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
  UThemes,
  sdl2,
  SysUtils;

type
  TScreenPartyTournamentOptions = class(TMenu)
    private
      SelectHeatSize: integer;
      HeatChoice: integer;
      FMinFormatSize: integer;
      SelectRoundsFinal: cardinal;
      SelectRounds2Final: cardinal;
      SelectRounds4Final: cardinal;
      SelectRounds8Final: cardinal;

      RoundFinalCount:  integer;
      Round2FinalCount: integer;
      Round4FinalCount: integer;
      Round8FinalCount: integer;

      procedure UpdateRows;
      function UpdateTournament: boolean;
    public
      constructor Create; override;
      function ParseInput(PressedKey: cardinal; CharCode: UCS4Char; PressedDown: boolean; Repeated: boolean = false): boolean; override;
      procedure OnShow; override;
  end;

const
  ID='ID_037';   //for help system
  IRoundCount:  array[0..2] of UTF8String = ('1', '3', '5');

implementation

uses
  UGraphic, URecord, UChallengeGroups, Math,
  UHelp,
  UIni,
  ULanguage,
  ULog,
  UMain,
  UNote,
  UPartyTournament,
  UPlaylist,
  USong,
  USongs,
  UUnicodeUtils;

function TScreenPartyTournamentOptions.UpdateTournament: boolean;
var
  FormatSize: integer;
begin
  FormatSize := FMinFormatSize + HeatChoice;
  if FormatSize >= ChallengeMinHeatSize then
  begin
    if AudioInputProcessor.ConsecutiveInputCount < FormatSize then
    begin
      ScreenPopupError.ShowPopup(Format(Language.Translate('CHALLENGE_HEAT_NEEDS_MICS'), [FormatSize]));
      Exit(false);
    end;
    FreeAndNil(PartyTournament.Groups);
    PartyTournament.Groups := TChallengeGroups.Create;
    Result := PartyTournament.Groups.Configure(PartyTournament.PlayersCount, FormatSize,
      StrToInt(IRoundCount[RoundFinalCount]));
    if not Result then FreeAndNil(PartyTournament.Groups);
    Exit;
  end;

  if PartyTournament.PlayersCount > ChallengeBracketMaxEntrants then Exit(false);
  FreeAndNil(PartyTournament.Groups);
  if (SelectsS[SelectRounds8Final].Visible) then
    PartyTournament.Rounds[0] := StrToInt(IRoundCount[Round8FinalCount]);

  if (SelectsS[SelectRounds4Final].Visible) then
    PartyTournament.Rounds[1] := StrToInt(IRoundCount[Round4FinalCount]);

  if (SelectsS[SelectRounds2Final].Visible) then
    PartyTournament.Rounds[2] := StrToInt(IRoundCount[Round2FinalCount]);

  PartyTournament.Rounds[3] := StrToInt(IRoundCount[RoundFinalCount]);
  Result := true;
end;

function TScreenPartyTournamentOptions.ParseInput(PressedKey: cardinal; CharCode: UCS4Char; PressedDown: boolean; Repeated: boolean = false): boolean;
var
  I, J : integer;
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
          FadeTo(@ScreenPartyTournamentPlayer);
        end;

      SDLK_TAB:
        begin
          ScreenPopupHelp.ShowPopup();
        end;

      SDLK_RETURN:
      begin
        if not Repeated and UpdateTournament then
          FadeTo(@ScreenPartyTournamentRounds, SoundLib.Start);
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
          UpdateRows;
        end;
      SDLK_LEFT:
        begin
          AudioPlayback.PlaySound(SoundLib.Option);
          InteractDec;
          UpdateRows;
        end;
    end;
  end;
end;

constructor TScreenPartyTournamentOptions.Create;
var Control: TThemeSelectSlide;
begin
  inherited Create;

  //Load Screen From Theme
  LoadFromTheme(Theme.PartyTournamentOptions);

  Theme.PartyTournamentOptions.SelectRoundsFinal.oneItemOnly := true;
  Theme.PartyTournamentOptions.SelectRoundsFinal.showArrows := true;
  SelectRoundsFinal := AddSelectSlide(Theme.PartyTournamentOptions.SelectRoundsFinal, RoundFinalCount, IRoundCount);

  Control := Theme.PartyTournamentOptions.SelectRoundsFinal;
  Control.Text := Language.Translate('CHALLENGE_SINGERS_PER_HEAT');
  Control.Y := Theme.PartyTournamentOptions.SelectRounds2Final.Y;
  SelectHeatSize := AddSelectSlide(Control, HeatChoice, ['2']);

  Theme.PartyTournamentOptions.SelectRounds2Final.oneItemOnly := true;
  Theme.PartyTournamentOptions.SelectRounds2Final.showArrows := true;
  SelectRounds2Final := AddSelectSlide(Theme.PartyTournamentOptions.SelectRounds2Final, Round2FinalCount, IRoundCount);

  Theme.PartyTournamentOptions.SelectRounds4Final.oneItemOnly := true;
  Theme.PartyTournamentOptions.SelectRounds4Final.showArrows := true;
  SelectRounds4Final := AddSelectSlide(Theme.PartyTournamentOptions.SelectRounds4Final, Round4FinalCount, IRoundCount);

  Theme.PartyTournamentOptions.SelectRounds8Final.oneItemOnly := true;
  Theme.PartyTournamentOptions.SelectRounds8Final.showArrows := true;
  SelectRounds8Final := AddSelectSlide(Theme.PartyTournamentOptions.SelectRounds8Final, Round8FinalCount, IRoundCount);

  Interaction := 0;
end;

procedure TScreenPartyTournamentOptions.OnShow;
var Count, I: integer; Choices: array of UTF8String;
begin
  inherited;

  if not Help.SetHelpID(ID) then
    Log.LogError('No Entry for Help-ID ' + ID + ' (ScreenPartyTournamentOptions)');

  FMinFormatSize := ChallengeMinFormatSize(PartyTournament.PlayersCount);
  Count := EnsureRange(AudioInputProcessor.ConsecutiveInputCount, FMinFormatSize, PartyTournament.PlayersCount);
  SetLength(Choices, Count - FMinFormatSize + 1);
  for I := 0 to High(Choices) do Choices[I] := IntToStr(I + FMinFormatSize);
  HeatChoice := 0;
  UpdateSelectSlideOptions(SelectHeatSize, Choices, HeatChoice);
  SelectsS[SelectHeatSize].Visible := Count >= 3;
  with Theme.PartyTournamentOptions do
    if Count >= 3 then
    begin
      SelectsS[Self.SelectRounds2Final].SetY(SelectRounds4Final.Y);
      SelectsS[Self.SelectRounds4Final].SetY(SelectRounds8Final.Y);
      SelectsS[Self.SelectRounds8Final].SetY(2 * SelectRounds8Final.Y - SelectRounds4Final.Y);
    end
    else
    begin
      SelectsS[Self.SelectRounds2Final].SetY(SelectRounds2Final.Y);
      SelectsS[Self.SelectRounds4Final].SetY(SelectRounds4Final.Y);
      SelectsS[Self.SelectRounds8Final].SetY(SelectRounds8Final.Y);
    end;
  Interaction := 0;
  UpdateRows;
end;

procedure TScreenPartyTournamentOptions.UpdateRows;
var
  IsBracket: boolean;
begin
  IsBracket := FMinFormatSize + HeatChoice = 2;
  if not IsBracket then
    SelectsS[SelectRoundsFinal].Text.Text := Language.Translate('CHALLENGE_SONGS_PER_SINGER')
  else
    SelectsS[SelectRoundsFinal].Text.Text := Language.Translate('PARTY_MODE_TOURNAMENT_ROUNDS_FINAL');
  SelectsS[SelectRounds2Final].Visible := IsBracket and (PartyTournament.PlayersCount > 2);
  SelectsS[SelectRounds4Final].Visible := IsBracket and (PartyTournament.PlayersCount > 4);
  SelectsS[SelectRounds8Final].Visible := IsBracket and (PartyTournament.PlayersCount > 8);
end;

end.
