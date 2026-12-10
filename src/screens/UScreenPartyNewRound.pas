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
  {$CODEPAGE UTF8}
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
      RoundPrompt, ResultHeader, TeamPageHint: integer;
      OriginalRoundPrompt: UTF8String;
      MicEditReadyShown: boolean;
      PoolBlockReason: UTF8String;
      HandoffPage, HandoffPages: integer;
      HandoffHint: cardinal;
      HandoffSource: array[0..2] of cardinal;
      HandoffSlot: array[0..2] of integer;
      HandoffPhone: array[0..2] of boolean;
      HandoffName: array[0..2] of cardinal;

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
      function DrawFG: boolean; override;
      procedure OnShow; override;
      procedure OnShowFinish; override;
      procedure OnHide; override;
      procedure Refresh;
      procedure ShowBlockedRound(const Reason: UTF8String);
  end;

const
  ID='ID_033';   //for help system

implementation

uses
  Math,
  UCommon,
  UGraphic,
  UHelp,
  UIni,
  UInputSource,
  ULanguage,
  ULog,
  UMain,
  UMenuInteract,
  UMenuList,
  UMenuText,
  UParty,
  UPartyConfiguredRules,
  UPartyRace,
  UPartyResultPresenter,
  UPartyRoundResults,
  UPlaylist,
  URemoteBridgeIPC,
  UScale,
  USong,
  UText,
  UUnicodeUtils;

procedure UseRegularRound(Proceed: boolean; Data: Pointer);
begin
  if Proceed and Party.OfferRegularRound(true) then
    TScreenPartyNewRound(Data).OnShow;
end;

procedure UseLocalPartyMics(Proceed: boolean; Data: Pointer);
begin
  if Proceed and Party.UseLocalMicsForMissingPhones(true) then
    TScreenPartyNewRound(Data).ShowTeamPage;
end;

procedure TScreenPartyNewRound.ShowBlockedRound(const Reason: UTF8String);
begin
  if (Reason = 'PARTY_ROSTER_PHONE_EXPECTED') and Party.UseLocalMicsForMissingPhones(false) then
    ScreenPopupCheck.ShowPopup(Language.Translate('PARTY_ROSTER_USE_LOCAL_MICS'),
      UseLocalPartyMics, Self, false)
  else if (Reason <> 'PARTY_ROSTER_PHONE_HANDOFF_PENDING') and Party.OfferRegularRound(false) then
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
    if not Repeated and (PressedKey = SDLK_F8) and Party.CanEditRoundMics then
    begin
      ScreenPartyPlayer.ToggleRosterEdit(true, true);
      Exit;
    end;
    if ScreenPartyPlayer.RosterEditOpen then
      case PressedKey of
        SDLK_ESCAPE, SDLK_BACKSPACE:
          begin
            ScreenPartyPlayer.CloseFormation;
            Exit;
          end;
        SDLK_F9:
          begin
            if not Repeated then ScreenPartyPlayer.TransferFormation;
            Exit;
          end;
        SDLK_RETURN:
          if not ScreenPartyPlayer.RosterEditReady then Exit;
      end;
    if (PressedKey = SDLK_LEFT) or (PressedKey = SDLK_RIGHT) then
    begin
      if (PressedKey = SDLK_LEFT) and (FirstTeam >= 3) then Dec(FirstTeam, 3)
      else if (PressedKey = SDLK_RIGHT) and (FirstTeam + 3 < Length(Party.RoundTeams)) then Inc(FirstTeam, 3)
      else Exit;
      HandoffPage := 0;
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
      SDLK_PAGEUP, SDLK_PAGEDOWN:
        begin
          if (PressedKey = SDLK_PAGEUP) and (HandoffPage > 0) then Dec(HandoffPage)
          else if (PressedKey = SDLK_PAGEDOWN) and (HandoffPage + 1 < HandoffPages) then Inc(HandoffPage)
          else Exit;
          ShowTeamPage;
        end;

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
          // A blocked host can edit the selected playlist and retry without
          // reparsing a large unchanged medley pool on each Continue.
          if (PoolBlockReason <> '') and (PlaylistMan.Mode = smPlaylist) and
             (PlaylistMan.CurPlayList >= 0) and
             PlaylistMan.ReloadPlayList(PlaylistMan.CurPlayList) then
          begin
            PoolBlockReason := ScreenSong.PreparePartySongPool;
            ShowTeamPage;
          end;
          BlockReason := PoolBlockReason;
          if BlockReason = '' then BlockReason := Party.RoundBlockReason;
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

function RoundListCaption(Index: integer): UTF8String;
var
  Mode: TParty_ModeInfo;
  Detail: UTF8String;
  Count, MedleyOption: integer;
begin
  Mode := Party.Modes[Party.Rounds[Index].Mode];
  Result := Language.Translate('MODE_' + UpperCase(Mode.Name) + '_NAME');
  Detail := '';
  if Mode.PrivateQuiz and Party.RoundModeOption(Index, 'songs', Count) then
  begin
    if Count = 1 then Detail := Language.Translate('PARTY_ROUND_ONE_SONG')
    else Detail := Format(Language.Translate('PARTY_ROUND_SONG_COUNT'), [Count]);
  end
  else if Mode.ConfiguredKind = cpkRandom then
    with Party.Rounds[Index].ConfiguredPlan do
      if Voices = 0 then
      begin
        if Party.RoundModeOption(Index, 'pass_medley', MedleyOption) then
          if MedleyOption = 0 then Detail := Language.Translate('PARTY_ROUND_ONE_SONG')
          else if Party.RoundModeOption(Index, 'medley_songs', Count) then
            Detail := Format(Language.Translate('PARTY_ROUND_MAX_SONG_COUNT'), [Count]);
      end
      else if Medley > 0 then
      begin
        if Medley = 2 then Result := Language.Translate('PARTY_PASS_MICRO_MEDLEY')
        else Result := Language.Translate('PARTY_PASS_MEDLEY');
        Detail := Format(Language.Translate('PARTY_ROUND_CLIP_COUNT'), [MedleySongs]);
      end
      else
      begin
        case Survival of
          csHold: Exit(Language.Translate('MODE_HOLDTHELINE_NAME'));
          csPerfect: Exit(Language.Translate('PARTY_PERFECT_LINES_NAME'));
        end;
        if Handicap then Exit(Language.Translate('MODE_TEAMHANDICAP_NAME'));
        if PassMic then Exit(Language.Translate('PARTY_PASS_MIC'));
        if ShortSong then Exit(Language.Translate('MODE_SHORTSONG_NAME'));
        if Target = PartyRaceFull then Exit(Language.Translate('PARTY_OPTION_FULL'));
        Result := Language.Translate('PARTY_ROUND_SCORE_RACE');
        Detail := Format(Language.Translate('PARTY_ROUND_TARGET_POINTS'), [Target]);
      end;
  if Detail <> '' then Result := Result + ' (' + Detail + ')';
end;

function RoundResultCaption(Index: integer; Column: TText): UTF8String;
var
  Entry: TParty_TeamRanking;
  Tie: UTF8String;
  TiedTeams: integer;
begin
  if Party.Rounds[Index].CommittedResult.Outcome = proVoid then
    Exit(Language.Translate('PARTY_ROUND_NO_SCORE'));
  Result := Party.GetWinnerString(Index);
  Tie := Party.GetTieCaption(Party.Rounds[Index].Ranking);
  if Tie = '' then Exit;

  Result := Tie + ' ' + Result;
  if MeasureTextMaxLineWidth(Result, ResolveThemeFont(Column.FontFile, Column.Font),
    Column.Style, Column.Size) <= Column.SingleLineWidth then Exit;

  TiedTeams := 0;
  for Entry in Party.Rounds[Index].Ranking do
    if Entry.Rank = PR_First then Inc(TiedTeams);
  Result := Format(Language.Translate('PARTY_ROUND_TIE_COUNT'), [TiedTeams]);
end;

procedure TScreenPartyNewRound.Refresh;
const
  CompletedMark: UTF8String = '✓ ';
var
  I, Index: integer;
  Row: TMouseOverRect;
  Caption, Outcome: TText;
  LeftEdge, RightEdge, CaptionRight, ResultLeft: single;
  LabelText: UTF8String;
  HasResult, RowVisible, Played: boolean;
begin
  VisibleRound := Max(0, Min(VisibleRound, Length(Party.Rounds) - Length(TextRound)));
  HasResult := false;
  for I := 0 to High(TextRound) do
  begin
    Index := VisibleRound + I;
    RowVisible := Index <= High(Party.Rounds);
    Played := RowVisible and Party.Rounds[Index].AlreadyPlayed;
    Caption := Text[TextRound[I]];
    Outcome := Text[TextWinner[I]];
    Statics[StaticRound[I]].Visible := RowVisible;
    Caption.Visible := RowVisible;
    Outcome.Visible := Played;
    if not RowVisible then Continue;

    with Statics[StaticRound[I]].Texture do
    begin
      Row.X := X;
      Row.Y := Y;
      Row.W := W;
      Row.H := H;
      ResolveLayoutRect(Row.X, Row.Y, Row.W, Row.H, ScaleMode);
    end;
    LeftEdge := Max(0, Row.X + 8);
    RightEdge := RenderW - 12;
    if Row.W > 0 then RightEdge := Min(RightEdge, Row.X + Row.W - 8);
    CaptionRight := RightEdge;
    Outcome.Text := '';
    LabelText := IntToStr(Index + 1) + ') ' + RoundListCaption(Index);
    if Played then
    begin
      HasResult := true;
      ResultLeft := Outcome.X;
      if Outcome.Align <> 0 then ResultLeft := (LeftEdge + RightEdge) / 2;
      CaptionRight := Min(RightEdge, ResultLeft - 8);
      Outcome.SingleLineWidth := PartyColumnTextWidth(Outcome, ResultLeft, RightEdge);
      Outcome.Text := RoundResultCaption(Index, Outcome);
      if Party.Rounds[Index].CommittedResult.Outcome = proCompleted then
        LabelText := CompletedMark + LabelText;
    end;
    Caption.SingleLineWidth := PartyColumnTextWidth(Caption, LeftEdge, CaptionRight);
    Caption.Text := LabelText;
  end;
  if ResultHeader >= 0 then Text[ResultHeader].Visible := HasResult;
end;

constructor TScreenPartyNewRound.Create;
var
  I, FirstThemeText: integer;
  PageStyle: TThemeText;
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
  with Text[TextNextRound] do
    if W <= 0 then
      case Align of
        1: SingleLineWidth := Max(0, 2 * Min(X, RenderW - X) - RenderW / 8);
        2: SingleLineWidth := Max(0, X - 12);
      else
        SingleLineWidth := Max(0, RenderW - X - 12);
      end;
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
  ResultHeader := -1;
  for I := FirstThemeText to High(Text) do
    if Text[I].Text = Language.Translate('PARTY_ROUND_DESC') then
    begin
      RoundPrompt := I;
      OriginalRoundPrompt := Text[I].Text;
    end
    else if Text[I].Text = Language.Translate('PARTY_ROUND_WINNER') then
    begin
      ResultHeader := I;
      Text[I].Text := Language.Translate('PARTY_ROUND_RESULT');
      Text[I].Visible := false;
    end;

  PageStyle := Theme.PartyNewRound.TextTeam1Players;
  if RoundPrompt >= 0 then PageStyle := Theme.PartyNewRound.Text[RoundPrompt - FirstThemeText];
  PageStyle.Size := 16;
  PageStyle.Align := 2;
  PageStyle.W := 0;
  PageStyle.Reflection := false;
  PageStyle.Text := '';
  TeamPageHint := AddText(PageStyle);
  Text[TeamPageHint].Visible := false;

  HandoffHint := AddText(Theme.PartyNewRound.TextNextPlayer1);
  for I := 0 to High(HandoffName) do
  begin
    HandoffName[I] := AddText(Theme.PartyNewRound.TextNextPlayer1);
    HandoffSource[I] := AddText(Theme.PartyNewRound.TextNextPlayer1);
    Text[HandoffName[I]].Align := 0;
    Text[HandoffSource[I]].Align := 0;
    Text[HandoffName[I]].Reflection := false;
    Text[HandoffSource[I]].Reflection := false;
    Text[HandoffName[I]].Visible := false;
    Text[HandoffSource[I]].Visible := false;
  end;
  Text[HandoffHint].Align := 1;
  Text[HandoffHint].Reflection := false;
  Text[HandoffHint].Visible := false;
end;

procedure TScreenPartyNewRound.OnShow;
begin
  inherited;
  RemoteBridgeIPC.SendGameState('party_round', 0, 0);
  MicEditReadyShown := false;
  PoolBlockReason := ScreenSong.PreparePartySongPool;
  FirstTeam := 0;
  HandoffPage := 0;
  VisibleRound := 0;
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

procedure TScreenPartyNewRound.OnHide;
begin
  if ScreenPartyPlayer.RosterEditOpen then ScreenPartyPlayer.CloseFormation;
  inherited;
end;

procedure TScreenPartyNewRound.OnShowFinish;
begin
  inherited;
  if PoolBlockReason <> '' then ShowBlockedRound(PoolBlockReason);
end;

procedure TScreenPartyNewRound.ShowTeamPage;
var
  Mode: TParty_ModeInfo;
  Option, Team, Index: integer;
  Visible, PrivateQuiz, ShowHandoff, PassMic: boolean;
  HandoffRosters: array[0..2] of TUTF8StringDynArray;
  Singer, Source: UTF8String;
  PageCard: TMouseOverRect;

  function SingerNames(TeamIndex: integer; ActiveOnly: boolean): UTF8String;
  var
    Names: array of UTF8String;
    Voice, Singer: integer;
  begin
    if ActiveOnly then SetLength(Names, Min(Party.TeamVoiceCount, Length(Party.RoundTeams[TeamIndex].Players)))
    else SetLength(Names, Length(Party.RoundTeams[TeamIndex].Players));
    if ActiveOnly then
      for Voice := 0 to High(Names) do Names[Voice] := Party.TeamSingerName(TeamIndex, Voice)
    else
      for Singer := 0 to High(Names) do Names[Singer] := Party.RoundTeams[TeamIndex].Players[Singer].Name;
    Result := Language.Implode(Names);
  end;
begin


  if not Help.SetHelpID(ID) then
    Log.LogWarn('No Entry for Help-ID ' + ID, 'ScreenPartyNewRound');

  PrivateQuiz := Party.IsPrivateQuiz;
  ShowHandoff := not PrivateQuiz and Party.RequiresTeamInputPreflight;
  PassMic := ShowHandoff and Party.IsPassMicRound;
  if PassMic then
  begin
    HandoffPages := 1;
    for Team := 0 to High(HandoffRosters) do
      if FirstTeam + Team < Length(Party.RoundTeams) then
      begin
        HandoffRosters[Team] := Party.PassMicRoster(FirstTeam + Team);
        // Team Duel draws its later turns after loading the selected chart.
        if not Party.IsLegacyTeamDuel then
          HandoffPages := Max(HandoffPages, Length(HandoffRosters[Team]));
      end;
  end
  else if ShowHandoff then HandoffPages := Party.TeamVoiceCount
  else HandoffPages := 1;
  HandoffPage := EnsureRange(HandoffPage, 0, HandoffPages - 1);
  Text[HandoffHint].Visible := HandoffPages > 1;
  if Text[HandoffHint].Visible then
    Text[HandoffHint].Text := Format(Language.Translate('PARTY_HANDOFF_PAGE'), [HandoffPage + 1, HandoffPages]);
  for Team := 0 to High(TextScoreTeam) do
  begin
    Index := FirstTeam + Team;
    Visible := Index < Length(Party.RoundTeams);
    Text[TextScoreTeam[Team]].Visible := Visible;
    Text[TextNameTeam[Team]].Visible := Visible;
    Text[TextTeamPlayers[Team]].Visible := Visible;
    Text[TextNextPlayer[Team]].Visible := Visible and not PrivateQuiz and not ShowHandoff;
    Text[HandoffName[Team]].Visible := false;
    Text[HandoffSource[Team]].Visible := false;
    Statics[StaticTeam[Team]].Visible := Visible;
    Statics[StaticNextPlayer[Team]].Visible := Visible and not PrivateQuiz;
    if not Visible then Continue;
    Statics[StaticTeam[Team]].ApplyTeamColor(Team, Party.RoundTeams[Index].ColorIndex);
    Statics[StaticNextPlayer[Team]].ApplyTeamColor(Team, Party.RoundTeams[Index].ColorIndex);
    Text[TextScoreTeam[Team]].Text := IntToStr(Party.Teams[Index].Score);
    Text[TextNameTeam[Team]].Text := UTF8String(Party.RoundTeams[Index].Name);
    FitPartyTeamName(Text[TextNameTeam[Team]], Text[TextScoreTeam[Team]], Statics[StaticTeam[Team]]);
    Text[TextTeamPlayers[Team]].SingleLineWidth := Max(0, Statics[StaticTeam[Team]].Texture.W - 20);
    Text[TextTeamPlayers[Team]].Text := SingerNames(Index, false);
    if ShowHandoff then
    begin
      if PassMic then
      begin
        if HandoffPage >= Length(HandoffRosters[Team]) then Continue;
        Singer := HandoffRosters[Team][HandoffPage];
        HandoffSlot[Team] := Index;
      end
      else
      begin
        Singer := Party.TeamSingerName(Index, HandoffPage);
        HandoffSlot[Team] := Index * Party.TeamVoiceCount + HandoffPage;
      end;
      if Singer = '' then Continue;
      HandoffPhone[Team] := Party.TeamSingerPhoneId(HandoffSlot[Team]) <> '';
      if HandoffPhone[Team] then Source := Language.Translate('PARTY_HANDOFF_PHONE')
      else Source := Format(Language.Translate('PARTY_HANDOFF_MIC'), [HandoffSlot[Team] + 1]);
      if PassMic and (HandoffPages > 1) then
        Source := Format(Language.Translate('PARTY_HANDOFF_TURN'), [HandoffPage + 1]) + ' / ' + Source
      else if Party.TeamVoiceCount > 1 then
        Source := Format(Language.Translate('SING_VOICE_NUMBER'), [HandoffPage + 1]) + ' / ' + Source;
      Text[HandoffName[Team]].Text := Singer;
      Text[HandoffName[Team]].Visible := true;
      Text[HandoffSource[Team]].Text := Source;
      Text[HandoffSource[Team]].Visible := true;
    end
    else if Text[TextNextPlayer[Team]].Visible then
    begin
      Text[TextNextPlayer[Team]].SingleLineWidth := Max(0, Statics[StaticNextPlayer[Team]].Texture.W - 12);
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
  if PoolBlockReason <> '' then Text[TextNextRound].Text := Language.Translate(PoolBlockReason);
  Text[TextNextRoundNo].Text := InttoStr(Party.CurrentRound + 1);

  Text[TeamPageHint].Visible := Length(Party.RoundTeams) > Length(StaticTeam);
  if Text[TeamPageHint].Visible then
  begin
    with Statics[StaticTeam[0]].Texture do
    begin
      PageCard.X := X;
      PageCard.Y := Y;
      PageCard.W := W;
      PageCard.H := H;
      ResolveLayoutRect(PageCard.X, PageCard.Y, PageCard.W, PageCard.H, ScaleMode);
    end;
    Text[TeamPageHint].X := PageCard.X + PageCard.W - 8;
    Text[TeamPageHint].Y := PageCard.Y - 16;
    Text[TeamPageHint].Text := Language.Translate('PARTY_SETUP_TEAM_PAGE') + Format(' < %d/%d >',
      [FirstTeam div Length(StaticTeam) + 1, (Length(Party.RoundTeams) + High(StaticTeam)) div Length(StaticTeam)]);
  end;

end;

function TScreenPartyNewRound.DrawFG: boolean;
var
  Team: integer;
  Tile: array[0..2] of TMouseOverRect;
  Badge: array[0..2] of single;
  Left, Right, Bottom, TextLeft, TextWidth: single;
  Prompt: UTF8String;
begin
  if ScreenPartyPlayer.RosterEditOpen and not RemoteBridgeIPC.PartyRosterEditSupported then
    ScreenPartyPlayer.CloseFormation;
  if MicEditReadyShown <> ScreenPartyPlayer.RosterEditReady then
  begin
    MicEditReadyShown := ScreenPartyPlayer.RosterEditReady;
    ShowTeamPage;
  end;
  if RoundPrompt >= 0 then
  begin
    Prompt := OriginalRoundPrompt;
    if Party.IsPrivateQuiz then Prompt := Language.Translate('MODE_GUESSSONG_NAME')
    else if MicEditReadyShown then Prompt := Language.Translate('PARTY_ROUND_MICS_READY')
    else if ScreenPartyPlayer.RosterEditOpen then Prompt := Language.Translate('PARTY_ROUND_MICS_OPEN')
    else if RemoteBridgeIPC.PartyRosterEditSupported and Party.CanEditRoundMics then
      Prompt := Language.Translate('PARTY_ROUND_MICS_EDIT');
    if Text[RoundPrompt].Text <> Prompt then Text[RoundPrompt].Text := Prompt;
  end;
  Left := 800;
  Right := 0;
  Bottom := 0;
  for Team := 0 to High(Tile) do
  begin
    if not Statics[StaticNextPlayer[Team]].Visible then Continue;
    with Statics[StaticNextPlayer[Team]].Texture do
    begin
      Tile[Team].X := X;
      Tile[Team].Y := Y;
      Tile[Team].W := W;
      Tile[Team].H := H;
      with Tile[Team] do ResolveLayoutRect(X, Y, W, H, ScaleMode);
    end;
    with Tile[Team] do
    begin
      Left := Min(Left, X);
      Right := Max(Right, X + W);
      Bottom := Max(Bottom, Y + H);
      if not Text[HandoffName[Team]].Visible then Continue;
      Badge[Team] := Min(26, Min(H * 0.6, W * 0.2));
      TextLeft := X + W * 0.08 + Badge[Team];
      TextWidth := Max(1, X + W * 0.96 - TextLeft);
      Text[HandoffName[Team]].X := TextLeft;
      Text[HandoffName[Team]].Y := Y + H * 0.1;
      Text[HandoffName[Team]].Size := Min(22, H * 0.4);
      Text[HandoffName[Team]].SingleLineWidth := TextWidth;
      Text[HandoffSource[Team]].X := TextLeft;
      Text[HandoffSource[Team]].Y := Y + H * 0.54;
      Text[HandoffSource[Team]].Size := Min(15, H * 0.32);
      Text[HandoffSource[Team]].SingleLineWidth := TextWidth;
    end;
  end;
  if Text[HandoffHint].Visible then
  begin
    Text[HandoffHint].X := (Left + Right) / 2;
    Text[HandoffHint].Y := Bottom + 5;
    Text[HandoffHint].Size := 15;
  end;
  Result := inherited DrawFG;
  for Team := 0 to High(Tile) do
    if Text[HandoffName[Team]].Visible then
      with Tile[Team] do
        DrawPartyHandoffBadge(HandoffPhone[Team], HandoffSlot[Team], X + W * 0.035,
          Y + (H - Badge[Team]) / 2, Badge[Team]);
end;

end.
