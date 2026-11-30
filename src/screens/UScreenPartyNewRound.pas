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
 * $URL: https://ultrastardx.svn.sourceforge.net/svnroot/ultrastardx/trunk/src/screens/UScreenPartyNewRound.pas $
 * $Id: UScreenPartyNewRound.pas 2246 2010-04-18 13:43:36Z tobigun $
 *}

unit UScreenPartyNewRound;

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
  TScreenPartyNewRound = class(TMenu)
    private
      FirstTeam: integer;
      VisibleRound:  Integer;
      RoundPrompt: integer;
      OriginalRoundPrompt: UTF8String;

      procedure ShowTeamPage;
    public
      //Texts:
      TextRound: array [0..6] of cardinal;

      TextWinner: array [0..6] of cardinal;

      TextNextRound: cardinal;
      TextNextRoundNo: cardinal;
      TextNextPlayer: array[0..2] of cardinal;

      //Statics
      StaticRound: array [0..6] of cardinal;

      //Scores
      TextScoreTeam: array[0..2] of cardinal;
      TextNameTeam: array[0..2] of cardinal;

      TextTeamPlayers: array[0..2] of cardinal;

      StaticTeam: array[0..2] of cardinal;
      StaticNextPlayer: array[0..2] of cardinal;



      constructor Create; override;
      function ParseInput(PressedKey: cardinal; CharCode: UCS4Char; PressedDown: boolean; Repeated: boolean = false): boolean; override;
      procedure OnShow; override;
      procedure Refresh;
      procedure ShowBlockedRound(const Reason: UTF8String);
  end;

const
  ID='ID_033';   //for help system

implementation

uses
  Math,
  UGraphic,
  UHelp,
  UIni,
  ULanguage,
  ULog,
  UMain,
  UParty,
  USong,
  UUnicodeUtils;

procedure UseRegularRound(Proceed: boolean; Data: Pointer);
begin
  if Proceed and Party.OfferRegularRound(true) then
    TScreenPartyNewRound(Data).OnShow;
end;

procedure TScreenPartyNewRound.ShowBlockedRound(const Reason: UTF8String);
begin
  if (Reason <> 'PARTY_ROSTER_PHONE_HANDOFF_PENDING') and Party.OfferRegularRound(false) then
    ScreenPopupCheck.ShowPopup(Language.Translate(Reason) + ' ' +
      Language.Translate('PARTY_OFFER_DUEL'), UseRegularRound, Self, false)
  else
    ScreenPopupError.ShowPopup(Language.Translate(Reason));
end;

function TScreenPartyNewRound.ParseInput(PressedKey: cardinal; CharCode: UCS4Char; PressedDown: boolean; Repeated: boolean = false): boolean;
var
  BlockReason: UTF8String;
begin
  Result := true;
  if (PressedDown) then
  begin // Key Down
    if (PressedKey = SDLK_LEFT) or (PressedKey = SDLK_RIGHT) then
    begin
      if (PressedKey = SDLK_LEFT) and (FirstTeam >= 3) then Dec(FirstTeam, 3)
      else if (PressedKey = SDLK_RIGHT) and (FirstTeam + 3 < Length(Party.RoundTeams)) then Inc(FirstTeam, 3)
      else Exit;
      ShowTeamPage;
      Exit;
    end;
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
          CheckFadeTo(@ScreenMain,'MSG_END_PARTY');
        end;

      SDLK_TAB:
        begin
          ScreenPopupHelp.ShowPopup();
        end;

      SDLK_RETURN:
        begin
          BlockReason := Party.RoundBlockReason;
          if BlockReason <> '' then
          begin
            ShowBlockedRound(BlockReason);
            Exit;
          end;
          AudioPlayback.PlaySound(SoundLib.Start);
          Party.CallBeforeSongSelect;
        end;

      SDLK_UP:
        begin
         if VisibleRound > 0 then
         begin
           Dec(VisibleRound);
           Refresh;
         end;
        end;

      SDLK_DOWN:
        begin
          if VisibleRound < (Length(Party.Rounds) - 7) then
          begin
            Inc(VisibleRound);
            Refresh;
          end;
        end;
    end;
  end;
end;

procedure TScreenPartyNewRound.Refresh;
var
  N, I: Integer;
  NumRounds: Integer;
begin
  //Set Visibility of Round Infos
  NumRounds := Length(Party.Rounds);

  N := VisibleRound;

  if ((NumRounds-7) < N) then
  begin
    N := NumRounds - 7;
    VisibleRound := N;
  end;

  if (N < 0) then
  begin
    N := 0;
    VisibleRound := 0;
  end;

  //Set Visibility of Round Infos
  for I := 0 to 6 do
  begin
    if (I <= High(Party.Rounds)) then
    begin
      Statics[StaticRound[I]].Visible := True;
      Text[TextRound[I]].Visible := True;
      Text[TextWinner[I]].Visible := True;

      // update texts:
      Text[TextRound[I]].Text := IntToStr(I + 1 + N)+') ' + Language.Translate('MODE_' + uppercase(Party.Modes[Party.Rounds[I + N].Mode].Name) + '_NAME');
      Text[TextWinner[I]].Text := Party.GetWinnerString(I + N);
    end
    else
    begin
      Statics[StaticRound[I]].Visible := False;
      Text[TextRound[I]].Visible := False;
      Text[TextWinner[I]].Visible := False;
    end;
  end;
end;

constructor TScreenPartyNewRound.Create;
var
  I, FirstThemeText: integer;
begin
  inherited Create;

  TextRound[0] := AddText (Theme.PartyNewRound.TextRound1);
  TextRound[1] := AddText (Theme.PartyNewRound.TextRound2);
  TextRound[2] := AddText (Theme.PartyNewRound.TextRound3);
  TextRound[3] := AddText (Theme.PartyNewRound.TextRound4);
  TextRound[4] := AddText (Theme.PartyNewRound.TextRound5);
  TextRound[5] := AddText (Theme.PartyNewRound.TextRound6);
  TextRound[6] := AddText (Theme.PartyNewRound.TextRound7);

  TextWinner[0] := AddText (Theme.PartyNewRound.TextWinner1);
  TextWinner[1] := AddText (Theme.PartyNewRound.TextWinner2);
  TextWinner[2] := AddText (Theme.PartyNewRound.TextWinner3);
  TextWinner[3] := AddText (Theme.PartyNewRound.TextWinner4);
  TextWinner[4] := AddText (Theme.PartyNewRound.TextWinner5);
  TextWinner[5] := AddText (Theme.PartyNewRound.TextWinner6);
  TextWinner[6] := AddText (Theme.PartyNewRound.TextWinner7);

  TextNextRound := AddText (Theme.PartyNewRound.TextNextRound);
  TextNextRoundNo := AddText (Theme.PartyNewRound.TextNextRoundNo);
  TextNextPlayer[0] := AddText (Theme.PartyNewRound.TextNextPlayer1);
  TextNextPlayer[1] := AddText (Theme.PartyNewRound.TextNextPlayer2);
  TextNextPlayer[2] := AddText (Theme.PartyNewRound.TextNextPlayer3);

  StaticRound[0] := AddStatic (Theme.PartyNewRound.StaticRound1);
  StaticRound[1] := AddStatic (Theme.PartyNewRound.StaticRound2);
  StaticRound[2] := AddStatic (Theme.PartyNewRound.StaticRound3);
  StaticRound[3] := AddStatic (Theme.PartyNewRound.StaticRound4);
  StaticRound[4] := AddStatic (Theme.PartyNewRound.StaticRound5);
  StaticRound[5] := AddStatic (Theme.PartyNewRound.StaticRound6);
  StaticRound[6] := AddStatic (Theme.PartyNewRound.StaticRound7);

  //Scores
  TextScoreTeam[0] := AddText (Theme.PartyNewRound.TextScoreTeam1);
  TextScoreTeam[1] := AddText (Theme.PartyNewRound.TextScoreTeam2);
  TextScoreTeam[2] := AddText (Theme.PartyNewRound.TextScoreTeam3);
  TextNameTeam[0] := AddText (Theme.PartyNewRound.TextNameTeam1);
  TextNameTeam[1] := AddText (Theme.PartyNewRound.TextNameTeam2);
  TextNameTeam[2] := AddText (Theme.PartyNewRound.TextNameTeam3);

  //Players
  TextTeamPlayers[0] := AddText (Theme.PartyNewRound.TextTeam1Players);
  TextTeamPlayers[1] := AddText (Theme.PartyNewRound.TextTeam2Players);
  TextTeamPlayers[2] := AddText (Theme.PartyNewRound.TextTeam3Players);

  StaticTeam[0] := AddStatic (Theme.PartyNewRound.StaticTeam1);
  StaticTeam[1] := AddStatic (Theme.PartyNewRound.StaticTeam2);
  StaticTeam[2] := AddStatic (Theme.PartyNewRound.StaticTeam3);
  StaticNextPlayer[0] := AddStatic (Theme.PartyNewRound.StaticNextPlayer1);
  StaticNextPlayer[1] := AddStatic (Theme.PartyNewRound.StaticNextPlayer2);
  StaticNextPlayer[2] := AddStatic (Theme.PartyNewRound.StaticNextPlayer3);

  FirstThemeText := Length(Text);
  LoadFromTheme(Theme.PartyNewRound);
  RoundPrompt := -1;
  for I := FirstThemeText to High(Text) do
    if Text[I].Text = Language.Translate('PARTY_ROUND_DESC') then
    begin
      RoundPrompt := I;
      OriginalRoundPrompt := Text[I].Text;
      Break;
    end;
end;

procedure TScreenPartyNewRound.OnShow;
begin
  inherited;
  FirstTeam := 0;
  if (Party.CurrentRound > 0) then
  begin
    if (Party.CurrentRound > 1) then
      VisibleRound := Party.CurrentRound - 2
    else
      VisibleRound := Party.CurrentRound - 1;
  end;

  Refresh;
  ShowTeamPage;
end;

procedure TScreenPartyNewRound.ShowTeamPage;
var
  Mode: TParty_ModeInfo;
  Option, Team, Index: integer;
  Visible, PrivateQuiz: boolean;

  function SingerNames(TeamIndex: integer; ActiveOnly: boolean): UTF8String;
  var
    Names: array of UTF8String;
    Voice, Singer, Slot: integer;
    Source: UTF8String;
  begin
    if ActiveOnly and Party.IsPassMicRound then
    begin
      Result := Language.Implode(Party.PassMicRoster(TeamIndex));
      Exit;
    end;
    if ActiveOnly then SetLength(Names, Min(Party.TeamVoiceCount, Length(Party.RoundTeams[TeamIndex].Players)))
    else SetLength(Names, Length(Party.RoundTeams[TeamIndex].Players));
    if ActiveOnly then
      for Voice := 0 to High(Names) do Names[Voice] := Party.TeamSingerName(TeamIndex, Voice)
    else
    begin
      for Singer := 0 to High(Names) do Names[Singer] := Party.RoundTeams[TeamIndex].Players[Singer].Name;
      if not PrivateQuiz and Party.RequiresTeamInputPreflight then
        for Voice := 0 to Party.TeamVoiceCount - 1 do
        begin
          Singer := Party.TeamSingerIndex(TeamIndex, Voice);
          if (Singer < 0) or (Singer > High(Names)) then Continue;
          Slot := TeamIndex * Party.TeamVoiceCount + Voice;
          if Party.TeamSingerPhoneId(Slot) <> '' then
            Source := Language.Translate('PARTY_HANDOFF_PHONE')
          else
            Source := Format(Language.Translate('PARTY_HANDOFF_MIC'), [Slot + 1]);
          Names[Singer] := Format('%s (%s)', [Names[Singer], Source]);
        end;
    end;
    Result := Language.Implode(Names);
  end;
begin


  if not Help.SetHelpID(ID) then
    Log.LogWarn('No Entry for Help-ID ' + ID, 'ScreenPartyNewRound');

  PrivateQuiz := Party.IsPrivateQuiz;
  if RoundPrompt >= 0 then
  begin
    if PrivateQuiz then Text[RoundPrompt].Text := Language.Translate('MODE_GUESSSONG_NAME')
    else Text[RoundPrompt].Text := OriginalRoundPrompt;
  end;

  for Team := 0 to High(TextScoreTeam) do
  begin
    Index := FirstTeam + Team;
    Visible := Index < Length(Party.RoundTeams);
    Text[TextScoreTeam[Team]].Visible := Visible;
    Text[TextNameTeam[Team]].Visible := Visible;
    Text[TextTeamPlayers[Team]].Visible := Visible;
    Text[TextNextPlayer[Team]].Visible := Visible and not PrivateQuiz;
    Statics[StaticTeam[Team]].Visible := Visible;
    Statics[StaticNextPlayer[Team]].Visible := Visible and not PrivateQuiz;
    if not Visible then Continue;
    Text[TextScoreTeam[Team]].Text := IntToStr(Party.Teams[Index].Score);
    Text[TextNameTeam[Team]].Text := UTF8String(Party.RoundTeams[Index].Name);
    Text[TextTeamPlayers[Team]].Text := SingerNames(Index, false);
    if not PrivateQuiz then
    begin
      if Party.TeamVoiceCount > 1 then
        Text[TextNextPlayer[Team]].SingleLineWidth := Max(0, Statics[StaticNextPlayer[Team]].Texture.W - 12)
      else
        Text[TextNextPlayer[Team]].SingleLineWidth := 0;
      Text[TextNextPlayer[Team]].Text := SingerNames(Index, true);
    end;
  end;

  Mode := Party.Modes[Party.Rounds[Party.CurrentRound].Mode];
  Text[TextNextRound].Text := Language.Translate('MODE_' + UpperCase(Mode.Name) + '_DESC');
  for Option := 0 to High(Mode.Options) do
    Text[TextNextRound].Text := StringReplace(Text[TextNextRound].Text,
      '{' + Mode.Options[Option].Key + '}',
      IntToStr(Party.Rounds[Party.CurrentRound].Options[Option]), [rfReplaceAll]);

  if Party.Rounds[Party.CurrentRound].Instruction <> '' then
    Text[TextNextRound].Text := Party.Rounds[Party.CurrentRound].Instruction;
  Text[TextNextRoundNo].Text := InttoStr(Party.CurrentRound + 1);

  if Length(Party.RoundTeams) > 3 then
    Text[TextNextRoundNo].Text := Text[TextNextRoundNo].Text + Format('  < %d/%d >',
      [FirstTeam div 3 + 1, (Length(Party.RoundTeams) + 2) div 3]);

end;

end.
