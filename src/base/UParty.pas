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
 * $URL: https://ultrastardx.svn.sourceforge.net/svnroot/ultrastardx/trunk/src/base/UParty.pas $
 * $Id: UParty.pas 2581 2010-07-18 10:33:05Z whiteshark0 $
 *}

unit UParty;

interface

{$IFDEF FPC}
  {$MODE DELPHI}
{$ENDIF}

{$I switches.inc}

uses
  ULua, UCommon, UPartyOptions, UPartyPhoneIdentity, UPartyRoundResults, UPartyRace,
  UPartyLegacyRules;

type
  { array holds ids of modes or Party_Round_Random
    its length defines the number of rounds
    it is used as argument for TPartyGame.StartParty }
  ARounds = array of integer;
  TPartyAudienceTargets = array of UTF8String;

  TParty_TeamRanking = UPartyRoundResults.TParty_TeamRanking;
  AParty_TeamRanking = UPartyRoundResults.AParty_TeamRanking;

  TParty_RoundList = record
    Index: integer;
    Name: UTF8String;
  end;
  AParty_ModeList = array of TParty_RoundList;
  TPartyLineSinger = record
    ExactScore: double;
    Player, Score: integer;
    Perfect: boolean;
  end;
  TPartyLineSingers = array of TPartyLineSinger;
  TPartyChoirPhone = record
    Id: UTF8String;
    Team, Slot: integer;
  end;
  TPartyChoirPhones = array of TPartyChoirPhone;

  TParty_ModeInfo = record
    Name: String; // name of this mode
    Options: TPartyModeOptions;
    DefaultTarget, DefaultCues: integer;
    ThresholdRanking: boolean;
    RawHighscores: boolean;
    LegacyRule: TPartyLegacyRule;
    PrivateQuiz: boolean;
    SessionOption: UTF8String;
    Parent: Integer;   // Id of owning plugin

    CanNonParty: Boolean; //< is playable when not in party mode
    CanParty: Boolean;    //< is playable in party mode

    // one bit in the following settings stands for
    // a player or team count
    // PlayerCount = 2 or 4 indicates that the mode is playable with 2 and 3 players per team
    // TeamCount = 1 or 2 or 4 or 8 or 16 or 32 indicates that the mode is playable with 1 to 6 teams
    PlayerCount: Integer;   //< playable with one, two, three etc. players per team
    TeamCount: Integer;     //< playable with one, two, three etc. different teams


    Functions: record // lua functions that will be called at specific events
      PrepareRound: String; // called once, before the intro; optional instruction text
      QuizStart, QuizGuess, QuizScores, QuizPhase: string;
      BeforeSongSelect: String; // default actions are executed if functions = nil
      AfterSongSelect: String;

      BeforeSing: String;
      SongLoaded: String;
      OnSing: String;
      OnLine: String;
      AfterSing: String;
    end;
  end;

  { used by TPartyGame to store player specific data }
  TParty_PlayerInfo = record
    Name: String;         //< Playername
    ParticipantId: UTF8String;
    PhoneMic: boolean;
    TimesPlayed: Integer; //< How often this Player has Sung
  end;

  { used by TPartyGame to store team specific data }
  TParty_TeamInfo = record
    FormationId: UTF8String;
    Name:  String;        //< name of the Team
    Score: Word;          //< current score
    JokersLeft: Integer;  //< jokers this team has left

    NextPlayer: Integer;  //Id of the player that plays the next (the current) song

    Players: array of TParty_PlayerInfo;
  end;

  TPartyTeams = array of TParty_TeamInfo;

  { record used by TPartyGame to store round specific data }
  TParty_Round = record
    Mode:   Integer;
    Teams: TPartyTeams;
    Options: TPartyOptionValues;
    Instruction: UTF8String;
    UnavailableReason: UTF8String;
    VoiceCount: integer;
    SharedLines: boolean;
    ChoirRoster: TPartyChoirPhones;
    SingingRules: TPartyRace;
    LineCheckpointEnabled: boolean;
    AlreadyPlayed: Boolean; //< true if round was already played
    Ranking: AParty_TeamRanking;
    CommittedResult: TPartyRoundResult;
    UseDefaultResultsScreen: boolean;
    WinnerSnapshot: UTF8String;
    RankingSet: Boolean; //< true if Self.Ranking is already set
  end;

  TPartyGame = class
  private
    FRetiredTeams: TPartyTeams;
    FRetiredMicOwners: TPartyMicOwners;
    CurRound: Integer;   //< indicates which of the elements of Rounds is played next (at the moment)

    bPartyStarted: Boolean;
    FPreparingRound: boolean;
    FRoundRosterLocked: boolean;
    FMicRequestId: UTF8String;
    FMicRetryAt: QWord;
    FMicNeedsAck: boolean;
    FLegacyRule: TPartyLegacyState;
    FHostedHighscorePolicy, FHostedTeamHighscorePolicy: integer;

    TimesPlayed: array of Integer; //< times every mode was played in current party game (for random mode calculation)

    procedure StartLegacyRule(Mode: integer);
    procedure AdvanceLegacyRule;
    function CommitCurrentRound(var Candidate: TPartyRoundResult): boolean;
    function PointsForRank(Rank: integer): integer;
    function RoundWinnerString(const Ranking: AParty_TeamRanking;
      const Standings: TPartyTeams): UTF8String;
    function DrawSessionMode(Custom: integer; const Settings: TPartyOptionValues): integer;
    function GetRandomPlayer(Team: integer): integer;

    { returns true if a mode is playable with current playerconfig }
    function ModePlayable(I: integer): boolean;

    function CallLua(Parent: Integer; Func: String):Boolean;

    function ActiveMode: integer;
    function GetRoundTeams: TPartyTeams;
    procedure PrepareCurrentRound;
    procedure StartSingingRules;
    procedure QueueHandicapLine(Track, EndBeat: integer; const Singers: TPartyLineSingers);
    function UpdateNativeRace: TPartyRaceScores;
    procedure FinishNativeRace;
    function TeamRosterBlockReason: UTF8String;
  public
    bPartyGame: boolean; //< are we playing party or standard mode

    //Teams: TTeamInfo;
    Rounds: array of TParty_Round;    //< holds info which modes are played in this party game (if started)
    Teams: TPartyTeams;  //< holds info of teams playing in current round (private for easy manipulation of lua functions)

    FormationDefaults: TPartyOptionValues;
    ReactionsEnabled: boolean;
    Modes: array of TParty_ModeInfo;  //< holds info of registered party modes

    SungPartySongs: array of integer;
    ShufflePool, ShuffleOrder: CardinalArray;
    NextShuffleIndex: cardinal;
    function NextRandomSong(const Candidates: CardinalArray): integer;
    function LocalHighscoresEnabled: boolean;
    function HighscorePolicy: integer;
    function TeamHighscorePolicy: integer;
    procedure SetHostedHighscorePolicies(Individual, Team: integer);
    function CurrentSingerName(Team: integer): UTF8String;
    function TeamVoiceCount: integer;
    function HasSharedLines: boolean;
    function TeamChartVoiceCount: integer;
    function TeamSingerTrack(Slot: integer): integer;
    function ChoirPhones(RequireRecentAudio: boolean): TPartyChoirPhones;
    function FreezeChoirRoster(Owner: integer): TPartyChoirPhones;
    function ScoredChoirRoster: TPartyChoirPhones;
    function TeamSingerName(Team, Voice: integer): UTF8String;
    function TeamSingerIndex(Team, Voice: integer): integer;
    function LocalTeamSingerSlot(Slot: integer): boolean;
    function TeamSingerParticipantId(Slot: integer): UTF8String;
    function AudienceCueTargets(OnlyTeam: integer = 0): TPartyAudienceTargets;
    function TeamSingerPhoneId(Slot: integer): UTF8String;
    function OwnsCurrentRound(Owner: integer): boolean;
    function IsPrivateQuiz: boolean;
    function RequiresTeamInputPreflight: boolean;
    function IsPassMicRound: boolean;
    function IsLegacyTeamDuel: boolean;
    function PassMicRoster(Team: integer): TUTF8StringDynArray;
    function PassMedleyOptions(out SongCount, ClipSeconds: integer): boolean;
    function SetTeamVoices(Owner, Voices: integer): boolean;
    function SetSharedLines(Owner: integer): boolean;
    function ConfigureSingingRules(Owner, Voices, Cues, Target: integer; Handicap, LegacyRanking: boolean): boolean;
    function TeamInputsReady: boolean;
    function SetRoundUnavailable(Owner: integer; const Reason: UTF8String): boolean;
    function RoundBlockReason: UTF8String;
    function OfferRegularRound(Apply: boolean): boolean;
    function RefreshMicHandoff: boolean;
    procedure RefreshRoundRoster;
    procedure LockRoundRoster;

    property CurrentRound: Integer read CurRound;
    property RoundRosterLocked: boolean read FRoundRosterLocked;
    // The round owns these records. Callers must treat them as read-only.
    property RoundTeams: TPartyTeams read GetRoundTeams;

    constructor Create;

    { set the attributes of Info to default values }
    procedure RegisterStockPresets;
    procedure DrawLegacyRule;
    procedure DefaultModeInfo(var Info: TParty_ModeInfo);

    { registers a new mode, returns true on success
      (mode name does not already exist) }
    function RegisterMode(Info: TParty_ModeInfo): Boolean;

    { returns true if modes are available for
      players and teams that are currently set
      up. if there are no teams set up it returns
      if there are any party modes available }
    function ModesAvailable: Boolean;

    { returns an array with the name of all available modes (that
      are playable with current player configuration }
    function GetAvailableModes: AParty_ModeList;

    { clears all party specific data previously stored }
    procedure Clear;

    { adds a team to the team array, returning its id
      can only be called when game is not already started }
    function AddTeam(Name: String): Integer;

    { adds a player to the player array, returning its id
      can only be called when game is not already started }
    function AddPlayer(Team: Integer; Name: String; const PhoneId: UTF8String = ''): Integer; overload;
    function AddPlayer(Team: Integer; Name: String; const ParticipantId: UTF8String;
      PhoneMic: boolean): Integer; overload;

    { starts a new PartyGame, returns true on success
      before a call of this function teams and players
      has to be added by AddTeam and AddPlayer }

    function StartGame(Rounds: ARounds; const Options: TPartyRoundOptionValues = nil): Boolean;
    function CurrentModeOption(Owner: integer; const Key: UTF8String; out Value: integer): boolean;
    function HasLineCheckpoint: boolean;
    function HasLineCallback: boolean;
    function SetLineCheckpointEnabled(Owner: integer; Enabled: boolean): boolean;
    function RawHighscoresEnabled: boolean;
    function SpeedChangesEnabled: boolean;
    function SpeedHighscoresEnabled: boolean;
    function SpeedChangeWindowEnd(First, Last: real): real;
    function VoidRound(Owner: integer): boolean;
    procedure CallOnLine(Track, Line, EndBeat, Maximum: integer; const Singers: TPartyLineSingers);

    { sets the winner(s) of current round
      returns true on success }
    function SetRanking(Ranking: AParty_TeamRanking): Boolean;

    { increases players TimesPlayed value }
    procedure IncTimesPlayed;

    { increases round counter by 1 and clears all round specific information;
      returns the number of the current round or -1 if last round has already
      been played }
    function NextRound: integer;

    function CompleteQuizRound(RoundId: integer; const Points: array of integer): boolean;
    procedure CompleteSingingRound;
    function CanEditRoster: boolean;
    function RemainingRoundsAllow(Candidate: TPartyGame): boolean;
    procedure ReplaceCompletedRoster(const NewTeams: TPartyTeams);
    function StandingsTeams: TPartyTeams;
    function CheerScore(Team, RawSinging: integer): TPartyCheerBreakdown;
    function CurrentRoundPoints(Team: integer): integer;

    { true if in a Party Game (not in standard mode) }
    property PartyGame: Boolean read BPartyGame;


    { returns true if last round was already played }
    function GameFinished: Boolean;

    { call plugins defined function and/or default procedure
      only default procedure is called when no function is defined by plugin
      if plugins function returns true then default is called after plugins
      function was executed}
    procedure CallBeforeSongSelect;
    procedure CallAfterSongSelect;
    procedure CallBeforeSing;
    procedure CallSongLoaded;
    procedure CallOnSing;
    procedure CallAfterSing(FromTeamResults: boolean = false);

    { returns an array[1..6] of TParty_TeamRanking.
      the index stands for the placing,
      team is the team number (in the team array)
      rank is correct rank if some teams have the
      same score.
      }
    function GetTeamRanking: AParty_TeamRanking;

    { returns a string like "Team 1 (and Team 2) win" }
    function GetTieCaption(const Ranking: AParty_TeamRanking): UTF8String;
    function GetWinnerString(Round: integer): UTF8String;

    procedure SaveSungPartySong(ID: integer);
    function SongNotSungAndNotDuet(ID, N_DuetSongs: integer): boolean;

    destructor  Destroy; override;
  end;

const
  { minimal amount of teams for party mode }
  Party_Teams_Min = 2;

  { maximal amount of teams for party mode }


  { minimal amount of players for party mode }
  Party_Players_Min = 1;

  { amount of jokers each team gets at the beginning of the game }
  Party_Count_Jokers = 5;

  { to indicate that element (mode) should set randomly in ARounds array }
  Party_Round_Random = -1;
  Party_Formation_Mode = 'RandomTargetTeam';

  { values for TParty_TeamRanking.Rank }
  PR_First = 1;
  PR_Second = 2;
  PR_Third = 3;

  StandardModus = 0; //Modus Id that will be played in non-party mode

var
  Party: TPartyGame;

function PartyScoredChoirSupported: boolean;

implementation

uses
  UDataBase,
  UIni,
  UGraphic,
  ULanguage,
  ULog,
  ULuaCore,
  URecord,
  UVoiceParts,
  URemoteInput,
  UPhoneAudio,
  URemoteBridgeIPC,
  UDisplay,
  UMusic,
  USong,
  USongs,
  UNote,
  UPartyAudience,
  UPartyQuizRules,
  UPartyTournament,
  UScreenScore,
  USingScores,
  URenderer,
  UText,
  Math,
  SysUtils;

function PartyScoredChoirSupported: boolean;
begin
  Result := Assigned(Ini) and (Ini.RemoteBridgeEnabled = 1) and
    PhoneAudio.SupportsOwnerChecks and PhoneAudio.SupportsCaptureTimestamps;
end;

//-------------
// Just the constructor
//-------------
constructor TPartyGame.Create;
begin
  inherited;

  Clear;
end;

destructor TPartyGame.Destroy;
begin
  inherited;
end;

{ clears all party specific data previously stored }
procedure TPartyGame.Clear;
  var
    I: Integer;
begin
  bPartyGame := false; // no party game
  CurRound := low(integer);

  bPartyStarted := false; //game not startet

  FormationDefaults := nil;
  FLegacyRule := Default(TPartyLegacyState);
  ReactionsEnabled := Assigned(Ini) and (Ini.PartyReactions = 1);
  FHostedHighscorePolicy := -1;
  FHostedTeamHighscorePolicy := -1;
  FRetiredTeams := nil;
  FRetiredMicOwners := nil;
  SetLength(Teams, 0); //remove team info
  SetLength(Rounds, 0); //remove round info
  FMicRequestId := '';
  FMicRetryAt := 0;
  FMicNeedsAck := false;
  FRoundRosterLocked := false;

  // clear times played
  for I := 0 to High(TimesPlayed) do
    TimesPlayed[I] := 0;

  SetLength(SungPartySongs, 0);
  ShufflePool := nil;
  ShuffleOrder := nil;
  NextShuffleIndex := 0;
end;

{ private: GetRandomPlayer - returns a random player
                             that does not play to often ;) }
function TPartyGame.GetRandomPlayer(Team: integer): integer;
var
  I, R: integer;
  lowestTP: Integer;
  NumPwithLTP: Integer;
begin
  LowestTP := high(Integer);
  NumPwithLTP := 0;
  Result := 0;

  // search for players that have less played yet
  for I := 0 to High(Teams[Team].Players) do
  begin
    if (Teams[Team].Players[I].TimesPlayed < lowestTP) then
    begin
      lowestTP := Teams[Team].Players[I].TimesPlayed;
      NumPwithLTP := 1;
    end
    else if (Teams[Team].Players[I].TimesPlayed = lowestTP) then
    begin
      Inc(NumPwithLTP);
    end;
  end;

  // create random number
  R := Random(NumPwithLTP);

  // search for selected random player
  for I := 0 to High(Teams[Team].Players) do
  begin
    if Teams[Team].Players[I].TimesPlayed = lowestTP then
    begin
      if (R = 0) then
      begin // found selected player
        Result := I;
        Break;
      end;

      Dec(R);
    end;
  end;
end;

function TPartyGame.PointsForRank(Rank: integer): integer;
begin
  Result := 0;
  case Length(Teams) of
    2: if Rank = PR_First then Result := 1;
    3..UIni.IMaxPlayerCount: case Rank of
         PR_First: Result := 3;
         PR_Second: Result := 1;
         3: if Length(Teams) > 3 then Result := 1;
       end;
  end;
end;

function TPartyGame.CurrentRoundPoints(Team: integer): integer;
begin
  Result := 0;
  if (CurRound < 0) or (CurRound > High(Rounds)) or (Team < 0) or
     (Team > High(Rounds[CurRound].CommittedResult.Points)) then Exit;
  Result := Rounds[CurRound].CommittedResult.Points[Team];
end;

{ set the attributes of Info to default values }
procedure TPartyGame.DefaultModeInfo(var Info: TParty_ModeInfo);
begin
  Info.DefaultTarget := 0;
  Info.DefaultCues := 0;
  Info.ThresholdRanking := false;
  Info.Name := 'undefined';
  Info.Options := nil;
  Info.RawHighscores := false;
  Info.LegacyRule := plrNone;
  Info.PrivateQuiz := false;
  Info.SessionOption := '';
  Info.Parent := -1; //< not loaded by plugin (e.g. Duell)
  Info.CanNonParty := false;
  Info.CanParty := false;
  Info.PlayerCount := High(Integer); //< no restrictions either on player count
  Info.TeamCount := High(Integer);   //< nor on team count
  Info.Functions.BeforeSongSelect := ''; //< use default functions
  Info.Functions.AfterSongSelect  := '';
  Info.Functions.BeforeSing       := '';
  Info.Functions.SongLoaded       := '';
  Info.Functions.PrepareRound     := '';
  Info.Functions.QuizStart        := '';
  Info.Functions.QuizGuess        := '';
  Info.Functions.QuizScores       := '';
  Info.Functions.QuizPhase        := '';
  Info.Functions.OnSing           := '';
  Info.Functions.OnLine           := '';
  Info.Functions.AfterSing        := '';
end;

procedure TPartyGame.RegisterStockPresets;
  procedure Add(const Name: string; Target, Cues: integer; Rule: TPartyLegacyRule = plrNone);
  var
    Mode: TParty_ModeInfo;
  begin
    DefaultModeInfo(Mode);
    Mode.Name := Name;
    Mode.CanParty := true;
    Mode.CanNonParty := true;
    Mode.DefaultTarget := Target;
    Mode.DefaultCues := Cues;
    Mode.LegacyRule := Rule;
    Mode.ThresholdRanking := Target > 0;
    RegisterMode(Mode);
  end;
  procedure AddLegacy(const Name: string; Rule: TPartyLegacyRule; Cues: integer;
    const Key, LabelText: UTF8String; const Values: array of integer; DefaultValue: integer);
  var
    Mode: TParty_ModeInfo;
    I: integer;
  begin
    DefaultModeInfo(Mode);
    Mode.Name := Name;
    Mode.CanParty := true;
    Mode.CanNonParty := Rule <> plrHoldRating;
    Mode.LegacyRule := Rule;
    Mode.DefaultCues := Cues;
    if Rule = plrMissedLines then Mode.TeamCount := 1 shl (2 - 1);
    if Rule = plrHoldRating then Mode.PlayerCount := (1 shl 6) - 1;
    SetLength(Mode.Options, 1);
    Mode.Options[0].Key := Key;
    Mode.Options[0].LabelText := LabelText;
    Mode.Options[0].DefaultValue := DefaultValue;
    SetLength(Mode.Options[0].Values, Length(Values));
    for I := 0 to High(Values) do Mode.Options[0].Values[I] := Values[I];
    RegisterMode(Mode);
  end;
const
  HideLyrics = 1;
  HideNotes = 2;
  Targets: array[0..2] of integer = (2000, 5000, 7000);
var
  I: integer;
  TeamDuel: TParty_ModeInfo;
begin
  Add('Duel', 0, 0);
  DefaultModeInfo(TeamDuel);
  TeamDuel.Name := 'teamduel';
  TeamDuel.CanParty := true;
  TeamDuel.PlayerCount := $3E; // Two through six members on every team.
  RegisterMode(TeamDuel);
  Add('Blind', 0, HideNotes);
  Add('BlindLyrics', 0, HideLyrics);
  Add('BlindTotal', 0, HideLyrics or HideNotes);
  Add('deaf', 0, 0, plrDeaf);
  Add('shortsong', 0, 0, plrShortSong);
  for I := Low(Targets) to High(Targets) do
  begin
    Add(IntToStr(Targets[I]) + 'points', Targets[I], 0);
    Add(IntToStr(Targets[I]) + 'PointsBlind', Targets[I], HideNotes);
  end;
  AddLegacy('500blind', plrBlindLead, 0, 'lead', 'PARTY_OPTION_BLIND_LEAD', [250, 500, 750, 1000], 500);
  AddLegacy('1000blind', plrBlindLead, 0, 'lead', 'PARTY_OPTION_BLIND_LEAD', [250, 500, 750, 1000], 1000);
  AddLegacy('holdtheline', plrHoldRating, 0, 'full_rating_percent',
    'PARTY_OPTION_FULL_RATING_PERCENT', [50, 60, 75, 90, 100], 75);
  AddLegacy('holdthelineblind', plrHoldRating, HideNotes, 'full_rating_percent',
    'PARTY_OPTION_FULL_RATING_PERCENT', [50, 60, 75, 90, 100], 75);
  AddLegacy('hardcore', plrMissedLines, 0, 'missed_lines', 'PARTY_OPTION_MISSED_LINES', [1, 2, 3, 4, 5], 3);
  RegisterStockQuiz(Self);
  RegisterStockAudience(Self);
end;

procedure AddActivityOption(var Options: TPartyModeOptions; const Activity: TParty_ModeInfo);
var
  Index, I: integer;
begin
  for Index := 0 to High(Options) do
    if Options[Index].Key = Activity.SessionOption then Exit;
  Index := Length(Options);
  SetLength(Options, Index + 1);
  with Options[Index] do
  begin
    Key := Activity.SessionOption;
    LabelText := 'MODE_' + UpperCase(Activity.Name) + '_NAME';
    Values := TPartyOptionValues.Create(0, 1);
    ValueLabels := TPartyOptionLabels.Create('OPTION_VALUE_OFF', 'OPTION_VALUE_ON');
  end;
  for I := 0 to High(Activity.Options) do
  begin
    Inc(Index);
    SetLength(Options, Index + 1);
    Options[Index] := Activity.Options[I];
    with Options[Index] do
    begin
      ActivityKey := Activity.SessionOption;
      Key := ActivityKey + '_' + Key;
      if MaximumKey <> '' then MaximumKey := ActivityKey + '_' + MaximumKey;
    end;
  end;
end;

function ActivitySettings(const Activity, Custom: TParty_ModeInfo;
  const Settings: TPartyOptionValues): TPartyOptionValues;
var
  I, J: integer;
begin
  Result := ResolvePartyOptions(Activity.Options, nil);
  for I := 0 to High(Activity.Options) do
    for J := 0 to High(Custom.Options) do
      if (Custom.Options[J].ActivityKey = Activity.SessionOption) and
         (Custom.Options[J].Key = Activity.SessionOption + '_' + Activity.Options[I].Key) then
      begin
        Result[I] := Settings[J];
        Break;
      end;
end;

function TPartyGame.DrawSessionMode(Custom: integer; const Settings: TPartyOptionValues): integer;
var
  Candidates: ARounds;
  I, J, Count, Fewest: integer;
  Enabled: boolean;
begin
  SetLength(Candidates, Length(Modes));
  Count := 0;
  Fewest := High(integer);
  for I := 0 to High(Modes) do
  begin
    if Custom < 0 then
      Enabled := not Modes[I].PrivateQuiz and (Modes[I].SessionOption = '')
    else
      Enabled := I = Custom;
    if (Custom >= 0) and (Modes[I].SessionOption <> '') then
      for J := 0 to High(Settings) do
        if Modes[Custom].Options[J].Key = Modes[I].SessionOption then
        begin
          Enabled := Settings[J] = 1;
          Break;
        end;
    if not Enabled or not ModePlayable(I) or (TimesPlayed[I] > Fewest) then Continue;
    if TimesPlayed[I] < Fewest then Count := 0;
    Fewest := TimesPlayed[I];
    Candidates[Count] := I;
    Inc(Count);
  end;
  if Count = 0 then Exit(-1);
  Result := Candidates[Random(Count)];
  Inc(TimesPlayed[Result]);
end;

{ registers a new mode, returns true on success
  (mode name does not already exist) }
function TPartyGame.RegisterMode(Info: TParty_ModeInfo): Boolean;
  var
    Len: integer;
    LowerName: String;
    I: integer;
begin
  Result := false;

  if (Info.Name <> 'undefined') and PartyOptionsValid(Info.Options) then
  begin
    // search for a plugin w/ same name
    LowerName := lowercase(Info.Name); // case sensitive search
    for I := 0 to high(Modes) do
      if (LowerName = lowercase(Modes[I].Name)) then
        exit; //< no success (name already exist)

    // add new mode to array and append and clear a new TimesPlayed element
    Len := Length(Modes);
    SetLength(Modes, Len + 1);
    SetLength(TimesPlayed, Len + 1);

    Modes[Len] := Info;
    // Build the organizer's choices in either plugin registration order.
    for I := 0 to Len do
      if (Info.Name = Party_Formation_Mode) and (Modes[I].SessionOption <> '') then
        AddActivityOption(Modes[Len].Options, Modes[I])
      else if (Info.SessionOption <> '') and (Modes[I].Name = Party_Formation_Mode) then
        AddActivityOption(Modes[I].Options, Info);
    TimesPlayed[Len] := 0;

    Result := True;
  end;
end;

{ returns true if a mode is playable with current playerconfig }
function NeedsRemoteAudience(const Option: string): boolean;
begin
  Result := (Option = 'audience_choice') or (Option = 'rapid_tap') or
    (Option = 'spectator_challenge');
end;

function TPartyGame.ModePlayable(I: integer): boolean;
  var
    J: integer;
begin
  if NeedsRemoteAudience(Modes[I].SessionOption) and (not Assigned(RemoteBridgeIPC) or not RemoteBridgeIPC.HasPartyClientsForAudience) then Exit(false);
  if (Modes[I].SessionOption = 'rapid_tap') and not RemoteBridgeIPC.PartyCheerSupported then Exit(false);
  if (Length(Teams) = 0) then
    Result := true
  else
  begin
    if (Modes[I].TeamCount and (1 shl (Length(Teams) - 1)) <> 0) then
    begin
      Result := true;

      for J := 0 to High(Teams) do
        Result := Result and (Modes[I].PlayerCount and (1 shl (Length(Teams[J].Players) - 1)) <> 0);
    end
    else
      Result := false;
  end;
end;

{ returns true if modes are available for
  players and teams that are currently set
  up. if there are no teams set up it returns
  if there are any party modes available }
function TPartyGame.ModesAvailable: Boolean;
  var
    I: integer;
    CountTeams: integer;
begin
  CountTeams := Length(Teams);
  if CountTeams = 0 then
  begin
    Result := (Length(Modes) > 0);
  end
  else
  begin
    Result := false;
    for I := 0 to High(Modes) do
    begin
      Result := ModePlayable(I);

      if Result then
        Exit;
    end;
  end;
end;       

{ returns an array with the name of all available modes (that
  are playable with current player configuration }
function TPartyGame.GetAvailableModes: AParty_ModeList;
  var
    I: integer;
    Len: integer;
begin
  Result := nil;
  Len := 0;
  SetLength(Result, Len + 1);
  Result[Len].Index := Party_Round_Random;
  Result[Len].Name := Language.Translate('MODE_RANDOM_NAME');

  for I := 0 to High(Modes) do
    if (ModePlayable(I)) then
    begin
      Inc(Len);
      SetLength(Result, Len + 1);
      Result[Len].Index := I;
      Result[Len].Name := Language.Translate('MODE_' + Uppercase(Modes[I].Name) + '_NAME');
    end;
end;

{ adds a team to the team array, returning its id
  can only be called when game is not already started }
function TPartyGame.AddTeam(Name: String): Integer;
begin
  Result := -1;
  if (not bPartyStarted) and (Length(Name) > 0) and (Length(Teams) < UIni.IMaxPlayerCount) then
  begin
    Result := Length(Teams);
    SetLength(Teams, Result + 1);

    Teams[Result].FormationId := 'team-' + IntToStr(Result + 1);
    Teams[Result].Name := Name;
    Teams[Result].Score := 0;
    Teams[Result].JokersLeft := Party_Count_Jokers;
    Teams[Result].NextPlayer := -1;
  end;
end;

{ adds a player to the player array, returning its id
  can only be called when game is not already started }
function TPartyGame.AddPlayer(Team: Integer; Name: String; const PhoneId: UTF8String): Integer;
begin
  Result := AddPlayer(Team, Name, PhoneId, PhoneId <> '');
end;

function TPartyGame.AddPlayer(Team: Integer; Name: String; const ParticipantId: UTF8String;
  PhoneMic: boolean): Integer;
begin
  Result := -1;

  if (not bPartyStarted) and (Team >= 0) and (Team <= High(Teams)) and
     (Length(Teams[Team].Players) < UIni.IMaxPlayerCount) and (Name <> '') then
  begin
    // append element to players array
    Result := Length(Teams[Team].Players);
    SetLength(Teams[Team].Players, Result + 1);

    // fill w/ data
    Teams[Team].Players[Result].Name := Name;
    Teams[Team].Players[Result].ParticipantId := ParticipantId;
    Teams[Team].Players[Result].PhoneMic := PhoneMic and (ParticipantId <> '');
    Teams[Team].Players[Result].TimesPlayed := 0;
  end;
end;

{ starts a new PartyGame, returns true on success
  before a call of this function teams and players
  has to be added by AddTeam and AddPlayer }
function TPartyGame.StartGame(Rounds: ARounds; const Options: TPartyRoundOptionValues): Boolean;
  var
    I, Mode, Custom: integer;
    Settings: TPartyOptionValues;
begin
  Result := false;

  if (not bPartyStarted) and (Length(Rounds) > 0) and (Length(Modes) > 0) and
     (Length(Teams) >= Party_Teams_Min) then
  begin
    // check teams for minimal player count
    for I := 0 to High(Teams) do
      if (Length(Teams[I].Players) < Party_Players_Min) then
        exit;

    Custom := -1;
    for I := 0 to High(Modes) do
      if Modes[I].Name = Party_Formation_Mode then Custom := I;

    // create rounds array
    SetLength(Self.Rounds, Length(Rounds));

    for I := 0 to High(Rounds) do
    begin
      // copy round or select a random round
      Mode := Rounds[I];
      Settings := nil;
      if I < Length(Options) then Settings := Options[I];
      if (Mode = Party_Round_Random) and (Custom >= 0) then
      begin
        Mode := Custom;
        Settings := FormationDefaults;
      end;
      if (Mode >= 0) and (Mode = Custom) then
      begin
        Settings := ResolvePartyOptions(Modes[Custom].Options, Settings);
        Mode := DrawSessionMode(Custom, Settings);
        if (Mode >= 0) and (Mode <> Custom) then
          Settings := ActivitySettings(Modes[Mode], Modes[Custom], Settings);
      end
      else if (Mode < 0) or (Mode > High(Modes)) then
        Mode := DrawSessionMode(-1, nil);
      if Mode < 0 then
      begin
        Self.Rounds := nil;
        Exit;
      end;
      Self.Rounds[I].Mode := Mode;
      Self.Rounds[I].Options := ResolvePartyOptions(Modes[Mode].Options, Settings);
      if Mode = Custom then
        DrawCompatibleSingingOptions(Modes[Mode].Options, Self.Rounds[I].Options);

      Self.Rounds[I].AlreadyPlayed := false;
      Self.Rounds[I].VoiceCount := 1;
      Self.Rounds[I].SharedLines := false;
      Self.Rounds[I].ChoirRoster := nil;
      Self.Rounds[I].SingingRules := Default(TPartyRace);
      Self.Rounds[I].LineCheckpointEnabled := Modes[Mode].Functions.OnLine <> '';
      Self.Rounds[I].RankingSet := false;
      Self.Rounds[I].CommittedResult := Default(TPartyRoundResult);
      Self.Rounds[I].UseDefaultResultsScreen := true;
      Self.Rounds[I].WinnerSnapshot := '';

      SetLength(Self.Rounds[I].Ranking, 0);
    end;

    // get the party started!11
    bPartyStarted := true;
    bPartyGame := true;
    CurRound := low(integer); //< set not to -1 to indicate that party game is not finished

    // first round
    NextRound;

    Result := True;
  end;
end;

function TPartyGame.CurrentModeOption(Owner: integer; const Key: UTF8String; out Value: integer): boolean;
var
  Mode, Option: integer;
begin
  Result := false;
  Value := 0;
  if not bPartyStarted or (CurRound < 0) or (CurRound > High(Rounds)) then Exit;
  Mode := Rounds[CurRound].Mode;
  if (Mode < 0) or (Mode > High(Modes)) or (Modes[Mode].Parent <> Owner) then Exit;
  for Option := 0 to High(Modes[Mode].Options) do
    if Modes[Mode].Options[Option].Key = Key then
    begin
      Value := Rounds[CurRound].Options[Option];
      Exit(true);
    end;
end;

function TPartyGame.ActiveMode: integer;
begin
  Result := -1;
  if not bPartyStarted or (CurRound < 0) or (CurRound > High(Rounds)) then Exit;
  if Rounds[CurRound].AlreadyPlayed then Exit;
  if (Rounds[CurRound].Mode >= 0) and (Rounds[CurRound].Mode <= High(Modes)) then
    Result := Rounds[CurRound].Mode;
end;

function TPartyGame.HasLineCheckpoint: boolean;
begin
  Result := (ActiveMode >= 0) and (Rounds[CurRound].SingingRules.Handicap or
    Rounds[CurRound].LineCheckpointEnabled);
end;

function TPartyGame.HasLineCallback: boolean;
var
  Mode: integer;
begin
  Mode := ActiveMode;
  Result := (Mode >= 0) and ((Modes[Mode].Functions.OnLine <> '') or
    (Rounds[CurRound].SingingRules.Target > 0) or (Rounds[CurRound].SingingRules.Cues > 0));
end;

function TPartyGame.SetLineCheckpointEnabled(Owner: integer; Enabled: boolean): boolean;
var
  Mode: integer;
begin
  Mode := ActiveMode;
  Result := (Mode >= 0) and (Modes[Mode].Parent = Owner) and
    (Modes[Mode].Functions.OnLine <> '');
  if Result then Rounds[CurRound].LineCheckpointEnabled := Enabled;
end;

function TPartyGame.SpeedChangesEnabled: boolean;
var
  Mode, Value: integer;
begin
  Mode := ActiveMode;
  Result := bPartyGame and (Mode >= 0) and
    CurrentModeOption(Modes[Mode].Parent, 'speed_changes', Value) and (Value = 1);
end;

function TPartyGame.SpeedHighscoresEnabled: boolean;
var
  Mode, Value: integer;
begin
  Mode := ActiveMode;
  Result := bPartyGame and (Mode >= 0) and
    CurrentModeOption(Modes[Mode].Parent, 'speed_highscores', Value) and (Value = 1);
end;

function TPartyGame.SpeedChangeWindowEnd(First, Last: real): real;
var
  Mode, Value: integer;
begin
  Result := Last;
  Mode := ActiveMode;
  if (Mode >= 0) and CurrentModeOption(Modes[Mode].Parent, 'short_song', Value) and (Value = 1) then
    Result := (First + Last) / 2;
end;

function TPartyGame.RawHighscoresEnabled: boolean;
var
  Mode: integer;
begin
  Mode := ActiveMode;
  Result := (HighscorePolicy = 2) and (Mode >= 0) and Modes[Mode].RawHighscores;
end;

function TPartyGame.VoidRound(Owner: integer): boolean;
var
  Mode: integer;
begin
  Mode := ActiveMode;
  Result := (Mode >= 0) and (Modes[Mode].Parent = Owner);
  if Result then
  begin
    Rounds[CurRound].Ranking := nil;
    Rounds[CurRound].RankingSet := true;
  end;
end;

procedure TPartyGame.CallOnLine(Track, Line, EndBeat, Maximum: integer; const Singers: TPartyLineSingers);
var
  Mode, I, Top: integer;
  Plugin: TLuaPlugin;
  State: Plua_State;

  procedure IntegerField(const Key: PChar; Value: integer);
  begin
    lua_pushinteger(State, Value);
    lua_setfield(State, -2, Key);
  end;

begin
  Mode := ActiveMode;
  if not HasLineCheckpoint then Exit;
  if Rounds[CurRound].SingingRules.Target > 0 then
  begin
    QueueHandicapLine(Track, EndBeat, Singers);
    Exit;
  end;
  Plugin := LuaCore.GetPluginById(Modes[Mode].Parent);
  if not Assigned(Plugin) then Exit;
  State := Plugin.LuaState;
  if (State = nil) or not lua_checkstack(State, 5) then Exit;
  Top := lua_gettop(State);
  lua_createtable(State, 0, 5);
  IntegerField('track', Track);
  IntegerField('line', Line);
  IntegerField('endBeat', EndBeat);
  lua_pushnumber(State, GetTimeFromBeat(EndBeat));
  lua_setfield(State, -2, 'endSeconds');
  IntegerField('maximum', Maximum);
  lua_createtable(State, Length(Singers), 0);
  for I := 0 to High(Singers) do
  begin
    lua_pushinteger(State, I + 1);
    lua_createtable(State, 0, 3);
    IntegerField('player', Singers[I].Player);
    IntegerField('score', Singers[I].Score);
    lua_pushnumber(State, Singers[I].ExactScore);
    lua_setfield(State, -2, 'exactScore');
    lua_pushboolean(State, Singers[I].Perfect);
    lua_setfield(State, -2, 'perfect');
    lua_settable(State, -3);
  end;
  lua_setfield(State, -2, 'singers');
  if not Plugin.CallFunctionByName(Modes[Mode].Functions.OnLine, 1, 0) then
    if Plugin.LuaState = State then lua_settop(State, Top);
end;

{ sets the winner(s) of current round
  returns true on success }
function TPartyGame.SetRanking(Ranking: AParty_TeamRanking): Boolean;
var
  Team: integer;
  Entry: TParty_TeamRanking;
  Ordered: AParty_TeamRanking;
  Seen: array of boolean;
begin
  Result := false;
  if ActiveMode < 0 then Exit;
  SetLength(Ordered, Length(RoundTeams));
  SetLength(Seen, Length(Teams));
  for Team := 0 to High(Ordered) do
  begin
    Ordered[Team].Team := Team;
    Ordered[Team].Rank := Length(Ordered);
  end;
  for Entry in Ranking do
  begin
    Team := Entry.Team;
    if (Team < 0) or (Team > High(Ordered)) then Exit;
    if Seen[Team] or (Entry.Rank < 1) or (Entry.Rank > Length(Ordered)) then Exit;
    Ordered[Team] := Entry;
    Seen[Team] := true;
  end;
  Rounds[CurRound].Ranking := Ordered;
  Rounds[CurRound].RankingSet := true;
  Result := true;
end;

{ increases players TimesPlayed value }
procedure TPartyGame.IncTimesPlayed;
var
  Team, Voice, Singer: integer;
begin
  for Team := 0 to High(Teams) do
    for Voice := 0 to TeamVoiceCount - 1 do
    begin
      Singer := TeamSingerIndex(Team, Voice);
      if Singer >= 0 then Inc(Teams[Team].Players[Singer].TimesPlayed);
    end;
end;

{ increases round counter by 1 and clears all round specific information;
  returns the number of the current round or -1 if last round has already
  been played }
function TPartyGame.NextRound: integer;
  var I: Integer;
begin
  if not bPartyStarted or (CurRound = -1) then Exit(-1);
  if (CurRound >= 0) and not Rounds[CurRound].AlreadyPlayed then Exit(CurRound);

  // increase round counter
  Inc(CurRound);
  if (CurRound < -1) then // we start first round
    CurRound := 0;

  if (CurRound > High(Rounds)) then
    CurRound := -1; //< last round played

  Result := CurRound;

  // some lines concerning the next round
  if (CurRound >= 0) then
  begin
    // select player
    for I := 0 to High(Teams) do
      Teams[I].NextPlayer := GetRandomPlayer(I);
    FRoundRosterLocked := false;
    RefreshRoundRoster;
    PrepareCurrentRound;
    if not IsPrivateQuiz then RefreshMicHandoff;
  end;
end;

procedure TPartyGame.PrepareCurrentRound;
var
  Mode, Top: integer;
  Plugin: TLuaPlugin;
  State: Plua_State;
begin
  Rounds[CurRound].Instruction := '';
  Rounds[CurRound].UnavailableReason := '';
  Mode := ActiveMode;
  if Mode < 0 then Exit;
  with Rounds[CurRound].SingingRules do
  begin
    Target := Modes[Mode].DefaultTarget;
    Cues := Modes[Mode].DefaultCues;
    LegacyRanking := Modes[Mode].ThresholdRanking;
  end;
  if Modes[Mode].Functions.PrepareRound = '' then Exit;
  Plugin := LuaCore.GetPluginById(Modes[Mode].Parent);
  if not Assigned(Plugin) then Exit;
  State := Plugin.LuaState;
  if State = nil then Exit;
  Top := lua_gettop(State);
  FPreparingRound := true;
  try
    if Plugin.CallFunctionByName(Modes[Mode].Functions.PrepareRound, 0, 1) then
      if lua_type(State, -1) = LUA_TSTRING then
        Rounds[CurRound].Instruction := lua_tostring(State, -1);
  finally
    FPreparingRound := false;
    if Plugin.LuaState = State then lua_settop(State, Top);
  end;
end;

function TPartyGame.CommitCurrentRound(var Candidate: TPartyRoundResult): boolean;
var
  Entry: TParty_TeamRanking;
  Kind: TPartyRoundKind;
  Winner: UTF8String;
begin
  Result := false;
  if ActiveMode < 0 then Exit;
  Kind := prkSinging;
  if IsPrivateQuiz then Kind := prkQuiz;
  for Entry in Candidate.Ranking do
    Candidate.Points[Entry.Team] := PointsForRank(Entry.Rank);
  Winner := RoundWinnerString(Candidate.Ranking, RoundTeams);
  if not TryCommitPartyRound(Rounds[CurRound].CommittedResult, CurRound, Kind, Candidate) then Exit;

  if (Kind = prkSinging) and (Candidate.Outcome = proCompleted) then IncTimesPlayed;
  for Entry in Candidate.Ranking do
  begin
    Inc(Teams[Entry.Team].Score, Candidate.Points[Entry.Team]);
    Rounds[CurRound].Teams[Entry.Team].Score := Teams[Entry.Team].Score;
  end;
  Rounds[CurRound].Ranking := Candidate.Ranking;
  Rounds[CurRound].WinnerSnapshot := Winner;
  Rounds[CurRound].AlreadyPlayed := true;
  Result := true;
end;

function TPartyGame.CompleteQuizRound(RoundId: integer; const Points: array of integer): boolean;
var
  Candidate: TPartyRoundResult;
  Score: integer;
begin
  Result := false;
  if (RoundId <> CurRound) or not IsPrivateQuiz or
     (Length(Points) <> Length(RoundTeams)) then Exit;
  for Score in Points do
    if Score < 0 then Exit;
  Candidate := MakePartyRoundResult(RoundId, prkQuiz, Points,
    RankPartyScores(Points, prmDense), proCompleted);
  Result := CommitCurrentRound(Candidate);
end;

function TPartyGame.CheerScore(Team, RawSinging: integer): TPartyCheerBreakdown;
begin
  Result := CombinePartyCheerScore(RawSinging, CheerPoints(Team), HasRoundCheers);
end;

procedure TPartyGame.CompleteSingingRound;
var
  Mode, Lane: integer;
  Scores, CheerTotals: TPartyRoundScores;
  CheerScores: TPartyCheerBreakdowns;
  Candidate: TPartyRoundResult;
  Outcome: TPartyRoundOutcome;
  Eligible: boolean;
begin
  Mode := ActiveMode;
  if not bPartyGame or (Mode < 0) or IsPrivateQuiz then Exit;
  SetLength(Scores, Length(Player));
  for Lane := 0 to High(Player) do Scores[Lane] := Player[Lane].ScoreTotalInt;
  Eligible := ScreenSing.PartySingingRoundComplete;
  if Rounds[CurRound].SingingRules.Target > 0 then
  begin
    FinishNativeRace;
    Rounds[CurRound].UseDefaultResultsScreen := true;
  end
  else
    with Modes[Mode] do
      Rounds[CurRound].UseDefaultResultsScreen := CallLua(Parent, Functions.AfterSing);

  Outcome := proVoid;
  if Eligible then
  begin
    if (Modes[Mode].LegacyRule in [plrMissedLines, plrHoldRating]) and FLegacyRule.Reached then
      SetRanking(FLegacyRule.Ranking);
    if (AudienceRoundKind = pakCheer) and (Length(Scores) = Length(RoundTeams)) then
    begin
      SetLength(CheerScores, Length(Scores));
      SetLength(CheerTotals, Length(Scores));
      // Rapid Tap has one singing lane per team, in the same order as RoundTeams.
      for Lane := 0 to High(Scores) do
      begin
        CheerScores[Lane] := CheerScore(Lane, Scores[Lane]);
        CheerTotals[Lane] := CheerScores[Lane].Total;
      end;
      SetRanking(RankPartyScores(CheerTotals, prmDense));
    end
    else if not Rounds[CurRound].RankingSet and (Length(Scores) = Length(RoundTeams)) then
      SetRanking(RankPartyScores(Scores, prmDense));
    if Length(Rounds[CurRound].Ranking) > 0 then Outcome := proCompleted;
  end;
  Candidate := MakePartyRoundResult(CurRound, prkSinging, Scores, Rounds[CurRound].Ranking, Outcome);
  Candidate.CheerScores := CheerScores;
  CommitCurrentRound(Candidate);
end;

function TPartyGame.CanEditRoster: boolean;
begin
  Result := bPartyStarted and (CurRound >= 0) and (CurRound < High(Rounds)) and
    Rounds[CurRound].AlreadyPlayed;
end;

function TPartyGame.RemainingRoundsAllow(Candidate: TPartyGame): boolean;
var
  RoundIndex: integer;
begin
  if not CanEditRoster or (Length(Candidate.Teams) < Party_Teams_Min) then Exit(false);
  Candidate.Modes := Modes;
  for RoundIndex := CurRound + 1 to High(Rounds) do
    if not Candidate.ModePlayable(Rounds[RoundIndex].Mode) then Exit(false);
  Result := true;
end;

procedure TPartyGame.ReplaceCompletedRoster(const NewTeams: TPartyTeams);
var
  Updated: TPartyTeams;
  OldTeam, NewTeam: TParty_TeamInfo;
  OldMember, NewMember: TParty_PlayerInfo;
  Active, StillOnMic: boolean;
  I, Count, OldIndex, LocalIndex: integer;
  function PlayedRound(const TeamId: UTF8String): boolean;
  var
    Round: integer;
    Team: TParty_TeamInfo;
  begin
    for Round := 0 to CurRound do
      if Rounds[Round].AlreadyPlayed then
        for Team in Rounds[Round].Teams do
          if Team.FormationId = TeamId then Exit(true);
    Result := false;
  end;
begin
  if not CanEditRoster then Exit;
  Updated := Copy(NewTeams);
  for OldTeam in Teams do
  begin
    Active := false;
    for NewTeam in NewTeams do Active := Active or (NewTeam.FormationId = OldTeam.FormationId);
    if not Active and PlayedRound(OldTeam.FormationId) then
    begin
      Count := Length(FRetiredTeams);
      SetLength(FRetiredTeams, Count + 1);
      FRetiredTeams[Count] := OldTeam;
    end;
    for OldMember in OldTeam.Players do
      if OldMember.PhoneMic then
      begin
        StillOnMic := false;
        for NewTeam in NewTeams do
          for NewMember in NewTeam.Players do
            StillOnMic := StillOnMic or (NewMember.PhoneMic and
              (NewMember.ParticipantId = OldMember.ParticipantId));
        for I := 0 to High(FRetiredMicOwners) do
          StillOnMic := StillOnMic or (FRetiredMicOwners[I].PlayerId = OldMember.ParticipantId);
        if not StillOnMic then
        begin
          Count := Length(FRetiredMicOwners);
          SetLength(FRetiredMicOwners, Count + 1);
          FRetiredMicOwners[Count].PlayerId := OldMember.ParticipantId;
        end;
      end;
  end;
  for I := 0 to High(Updated) do
  begin
    OldIndex := -1;
    for Count := 0 to High(Teams) do
      if Teams[Count].FormationId = Updated[I].FormationId then
      begin
        OldIndex := Count;
        Break;
      end;
    if OldIndex >= 0 then
    begin
      Updated[I].Score := Teams[OldIndex].Score;
      Updated[I].JokersLeft := Teams[OldIndex].JokersLeft;
    end;
    Updated[I].Players := Copy(Updated[I].Players);
    LocalIndex := 0;
    for Count := 0 to High(Updated[I].Players) do
      if Updated[I].Players[Count].ParticipantId = '' then
      begin
        if OldIndex < 0 then Continue;
        while (LocalIndex < Length(Teams[OldIndex].Players)) and
              (Teams[OldIndex].Players[LocalIndex].ParticipantId <> '') do Inc(LocalIndex);
        if LocalIndex < Length(Teams[OldIndex].Players) then
        begin
          Updated[I].Players[Count].TimesPlayed := Teams[OldIndex].Players[LocalIndex].TimesPlayed;
          Inc(LocalIndex);
        end;
      end
      else
        for OldTeam in Teams do
          for OldMember in OldTeam.Players do
            if OldMember.ParticipantId = Updated[I].Players[Count].ParticipantId then
              Updated[I].Players[Count].TimesPlayed := OldMember.TimesPlayed;
  end;
  Teams := Updated;
end;

function TPartyGame.StandingsTeams: TPartyTeams;
var
  I: integer;
begin
  Result := Copy(Teams);
  SetLength(Result, Length(Teams) + Length(FRetiredTeams));
  for I := 0 to High(FRetiredTeams) do Result[Length(Teams) + I] := FRetiredTeams[I];
end;

{ returns true if last round was already played }
function TPartyGame.GameFinished: Boolean;
begin
  Result := (bPartyStarted and (CurRound = -1));
end;

{ private: calls the specified function Func from lua plugin Parent
           if both exist.
           return true if default function should be called
           (function or plugin does not exist, or function returns
           true) }
function TPartyGame.CallLua(Parent: integer; Func: string): boolean;
var
  Plugin: TLuaPlugin;
  State: Plua_State;
  Top: integer;
begin
  Result := true;
  if (Parent < 0) or (Func = '') then Exit;
  Plugin := LuaCore.GetPluginById(Parent);
  if not Assigned(Plugin) then Exit;
  State := Plugin.LuaState;
  if State = nil then Exit;
  Top := lua_gettop(State);
  try
    if Plugin.CallFunctionByName(Func, 0, 1) then
      Result := lua_toboolean(State, -1);
  finally
    if Plugin.LuaState = State then lua_settop(State, Top);
  end;
end;

{ call plugins defined function and/or default procedure
  only default procedure is called when no function is defined by plugin
  if plugins function returns true then default is called after plugins
  function was executed}
procedure TPartyGame.CallBeforeSongSelect;
  var
    ExecuteDefault: boolean;
begin
  if IsPrivateQuiz then
  begin
    LockRoundRoster;
    Display.FadeTo(@ScreenPartyQuiz);
    Exit;
  end;
  if not bPartyStarted then
    ExecuteDefault := true
  else if (CurRound >= 0) then
  begin
    // we set screen song to party mode
    // plugin should not have to do this if it
    // don't want default procedure to be executed
    //ScreenSong.Mode := smPartyClassic;

    with Modes[Rounds[CurRound].Mode] do
      ExecuteDefault := (CallLua(Parent, Functions.BeforeSongSelect));
  end
  else
    ExecuteDefault := true;

  // execute default function:
  if ExecuteDefault then
  begin
    // display song select screen
    Display.FadeTo(@ScreenSong);
  end;
end;

procedure TPartyGame.CallAfterSongSelect;
  var
    ExecuteDefault: boolean;
begin
  if not bPartyStarted then
    ExecuteDefault := true
  else if (CurRound >= 0) then
  begin
    with Modes[Rounds[CurRound].Mode] do
      ExecuteDefault := (CallLua(Parent, Functions.AfterSongSelect));
  end
  else
    ExecuteDefault := true;

  // execute default function:
  if ExecuteDefault then
  begin
    // display sing screen
    ScreenSong.StartSong;
  end;
end;

procedure TPartyGame.StartLegacyRule(Mode: integer);
var
  InitialScores, LineEnds: TPartyRoundScores;
  Lane, Count, Index, ChartEndBeat, Threshold: integer;
  Rule: TPartyLegacyRule;
begin
  FLegacyRule := Default(TPartyLegacyState);
  Rule := Modes[Mode].LegacyRule;
  if Rule = plrNone then Exit;
  Threshold := 0;
  if Length(Modes[Mode].Options) > 0 then Threshold := Modes[Mode].Options[0].DefaultValue;
  if Length(Rounds[CurRound].Options) > 0 then Threshold := Rounds[CurRound].Options[0];
  if Rule in [plrHoldRating, plrMissedLines] then
  begin
    SetLength(InitialScores, Length(Player));
    for Lane := 0 to High(Player) do InitialScores[Lane] := Player[Lane].ScoreTotalInt;
  end;
  ChartEndBeat := 0;
  if (Rule in [plrHoldRating, plrMissedLines, plrShortSong]) and Assigned(CurrentSong) and
     (Length(CurrentSong.Tracks) > 0) then
  begin
    Count := 0;
    if Rule in [plrMissedLines, plrShortSong] then SetLength(LineEnds, Length(CurrentSong.Tracks[0].Lines));
    for Index := 0 to High(CurrentSong.Tracks[0].Lines) do
      with CurrentSong.Tracks[0].Lines[Index] do
      begin
        if Length(Notes) = 0 then Continue;
        ChartEndBeat := Notes[High(Notes)].StartBeat + Notes[High(Notes)].Duration;
        if (Rule = plrShortSong) or ((Rule = plrMissedLines) and (ScoreValue > 0)) then
        begin
          LineEnds[Count] := ChartEndBeat;
          Inc(Count);
        end;
      end;
    SetLength(LineEnds, Count);
  end;
  FLegacyRule.Start(Rule, Threshold, InitialScores, LineEnds, ChartEndBeat);
end;

procedure TPartyGame.AdvanceLegacyRule;
var
  Scores: TPartyRoundScores;
  Ratings: array of double;
  Lane: integer;
  Hidden: cardinal;
  Visible, Changed: boolean;
begin
  if FLegacyRule.Rule = plrNone then Exit;
  if FLegacyRule.Rule = plrDeaf then
  begin
    if FLegacyRule.AdvanceMute(GetTickCount64) and Assigned(AudioPlayback) then
      AudioPlayback.SetPerformanceMute(FLegacyRule.Muted, FLegacyRule.Muted);
    Exit;
  end;
  if FLegacyRule.Rule = plrHoldRating then
  begin
    SetLength(Ratings, Length(Player));
    for Lane := 0 to High(Player) do Ratings[Lane] := ScreenSing.Scores.Players[Lane].RBPos;
  end
  else if FLegacyRule.Rule in [plrBlindLead, plrMissedLines] then
  begin
    SetLength(Scores, Length(Player));
    for Lane := 0 to High(Player) do Scores[Lane] := Player[Lane].ScoreTotalInt;
  end;
  if FLegacyRule.Rule = plrBlindLead then
  begin
    if (Length(Scores) < 2) or (Length(Scores) > 3) then Exit;
    Hidden := BlindLeadHiddenMask(Scores, FLegacyRule.Threshold);
    Changed := false;
    for Lane := 0 to High(Scores) do
    begin
      Visible := Hidden and (cardinal(1) shl Lane) = 0;
      if ScreenSing.Settings.NotesVisible[Lane] = Visible then Continue;
      ScreenSing.Settings.NotesVisible[Lane] := Visible;
      Changed := true;
    end;
    if Changed then ScreenSing.ApplySettings;
    Exit;
  end;
  FLegacyRule.Advance(LyricsState.MidBeat, Scores, Ratings);
  if FLegacyRule.Reached then ScreenSing.EndSong;
end;

procedure TPartyGame.DrawLegacyRule;
var
  Lane, Marker, Position: integer;
  Layout: TScorePosition;
  X, Y: real;
  Caption: UTF8String;
begin
  if (ActiveMode < 0) or not (FLegacyRule.Rule in [plrMissedLines, plrHoldRating]) then Exit;
  for Lane := 0 to High(Player) do
  begin
    Position := ScreenSing.Scores.Players[Lane].Position;
    if (Position = High(byte)) or ((Screens > 1) and ((Position shr 7) + 1 <> ScreenAct)) then Continue;
    Layout := GetScorePositionForPlayer(Lane);
    if FLegacyRule.Rule = plrMissedLines then
    begin
      for Marker := 0 to FLegacyRule.Misses[Lane] - 1 do
        Renderer.DrawQuad(Layout.BGX + 5 + 5 * Marker, Layout.BGY + Layout.BGH - 10,
          0, 2, 8, 1, 1, 1, 0.8);
    end
    else
    begin
      Y := Layout.RBY + Layout.RBH;
      if FLegacyRule.Eliminated[Lane] = 0 then
      begin
        X := Layout.RBX + FLegacyRule.RatingLimit * Layout.RBW;
        Renderer.DrawTriangle(X - 5, Y + 10, X, Y, X + 5, Y + 10, 0, 0, 1, 0, 1);
      end
      else
      begin
        Caption := Language.Translate('PARTY_SURVIVAL_OUT');
        SetFontSize(18);
        SetFontStyle(1);
        SetFontItalic(false);
        SetFontColor(1, 0, 0, 1);
        SetFontPos(Layout.RBX + (Layout.RBW - TextWidth(Caption)) / 2, Y - 3);
        PrintText(Caption);
      end;
    end;
  end;
end;

procedure TPartyGame.CallSongLoaded;
var
  Mode: integer;
begin
  Mode := ActiveMode;
  if Mode >= 0 then
  begin
    StartLegacyRule(Mode);
    CallLua(Modes[Mode].Parent, Modes[Mode].Functions.SongLoaded);
  end;
end;

procedure TPartyGame.CallBeforeSing;
  var
    Lane: integer;
    ExecuteDefault: boolean;
begin
  if not bPartyStarted then
    ExecuteDefault := true
  else if (CurRound >= 0) then
  begin
    with Modes[Rounds[CurRound].Mode] do
      ExecuteDefault := (CallLua(Parent, Functions.BeforeSing));
  end
  else
    ExecuteDefault := true;

  if ActiveMode >= 0 then StartSingingRules;

  //set correct playersplay
  if (bPartyGame) then
    PlayersPlay := Length(RoundTeams) * TeamVoiceCount;

  if ScreenSong.Mode = smPartyTournament then
  begin
    PlayersPlay := 2;
    if Assigned(PartyTournament.Groups) then
    begin
      PartyTournament.Groups.CurrentHeat(PartyTournament.PlayingHeat);
      PlayersPlay := Length(PartyTournament.PlayingHeat.Entrants);
    end;
    SetLength(Player, PlayersPlay);
    for Lane := 0 to PlayersPlay - 1 do
    begin
      if Assigned(PartyTournament.Groups) then
        Player[Lane].Name := ScreenPartyTournamentPlayer.PlayersName[PartyTournament.PlayingHeat.Entrants[Lane]]
      else if Lane = 0 then Player[Lane].Name := PartyTournament.Next.NamePlayer1
      else Player[Lane].Name := PartyTournament.Next.NamePlayer2;
      Player[Lane].Level := Ini.Difficulty;
      ScreenSing.PlayerNames[Lane + 1] := Player[Lane].Name;
      ScreenSing.PlayerDuetNames[Lane + 1] := Player[Lane].Name;
    end;
  end;

  // execute default function:
  if ExecuteDefault then
  begin
    //nothing atm
    { to-do : compartmentalize TSingScreen.OnShow into
              functions for init of a specific part of
              sing screen.
              these functions should be called here before
              sing screen is shown, or it should be called
              by plugin if it wants to define a custom
              singscreen start up. }
  end;
end;

procedure TPartyGame.CallOnSing;
var
  Mode: integer;
begin
  Mode := ActiveMode;
  if Mode < 0 then Exit;
  if Modes[Mode].LegacyRule <> plrNone then
  begin
    AdvanceLegacyRule;
    Exit;
  end;
  if Rounds[CurRound].SingingRules.Target > 0 then
    UpdateNativeRace
  else
    with Modes[Mode] do CallLua(Parent, Functions.OnSing);
end;

function TPartyGame.HighscorePolicy: integer;
begin
  if FHostedHighscorePolicy >= 0 then Exit(FHostedHighscorePolicy);
  if Assigned(Ini) then Exit(Ini.PartyHighscores);
  Result := 0;
end;

function TPartyGame.TeamHighscorePolicy: integer;
begin
  if FHostedTeamHighscorePolicy >= 0 then Exit(FHostedTeamHighscorePolicy);
  if Assigned(Ini) then Exit(Ini.PartyTeamSaveAction);
  Result := 1;
end;

procedure TPartyGame.SetHostedHighscorePolicies(Individual, Team: integer);
begin
  if (Individual >= 0) and (Individual <= 2) then FHostedHighscorePolicy := Individual;
  if (Team >= 0) and (Team <= 2) then FHostedTeamHighscorePolicy := Team;
end;

function TPartyGame.LocalHighscoresEnabled: boolean;
var Mode: integer;
begin
  if IsPassMicRound then Exit(false);
  Result := false;
  if (HighscorePolicy = 0) or not bPartyGame or not bPartyStarted or
    (CurRound < 0) or (CurRound >= Length(Rounds)) then Exit;
  Mode := Rounds[CurRound].Mode; // random rounds already contain their resolved mode
  Result := (Mode >= 0) and (Mode < Length(Modes));
  if not Result then Exit;
  // Shared-singer modes cannot produce an individual highscore.
  Result := (Modes[Mode].PlayerCount and 1 <> 0) and
    ((HighscorePolicy = 2) or SameText(Modes[Mode].Name, 'Duel'));
end;

function TPartyGame.CurrentSingerName(Team: integer): UTF8String;
begin
  Result := TeamSingerName(Team, 0);
end;

function TPartyGame.GetRoundTeams: TPartyTeams;
begin
  if bPartyGame and (CurRound >= 0) and (CurRound <= High(Rounds)) then
    Result := Rounds[CurRound].Teams
  else
    Result := Teams;
end;

procedure TPartyGame.RefreshRoundRoster;
var
  Team: integer;
begin
  if FRoundRosterLocked or (ActiveMode < 0) then Exit;
  Rounds[CurRound].Teams := Copy(Teams);
  for Team := 0 to High(Teams) do
    Rounds[CurRound].Teams[Team].Players := Copy(Teams[Team].Players);
end;

procedure TPartyGame.LockRoundRoster;
begin
  if ActiveMode >= 0 then FRoundRosterLocked := true;
end;

function TPartyGame.TeamVoiceCount: integer;
begin
  Result := 1;
  if bPartyGame and (CurRound >= 0) and (CurRound <= High(Rounds)) and
     (Rounds[CurRound].VoiceCount >= 1) and (Rounds[CurRound].VoiceCount <= SupportedSongVoices) then
    Result := Rounds[CurRound].VoiceCount;
end;

function TPartyGame.HasSharedLines: boolean;
begin
  Result := bPartyGame and (ActiveMode >= 0) and Rounds[CurRound].SharedLines;
end;

function TPartyGame.TeamChartVoiceCount: integer;
begin
  if HasSharedLines then Exit(1);
  Result := TeamVoiceCount;
end;

function TPartyGame.TeamSingerTrack(Slot: integer): integer;
begin
  Result := Slot mod TeamChartVoiceCount;
end;

function TPartyGame.FreezeChoirRoster(Owner: integer): TPartyChoirPhones;
var
  Value: integer;
begin
  Result := nil;
  if OwnsCurrentRound(Owner) and CurrentModeOption(Owner, 'choir', Value) and (Value = 2) then
  begin
    Result := ChoirPhones(true);
    Rounds[CurRound].ChoirRoster := Result;
  end;
end;

function TPartyGame.ScoredChoirRoster: TPartyChoirPhones;
begin
  Result := nil;
  if ActiveMode >= 0 then Result := Rounds[CurRound].ChoirRoster;
end;

function TPartyGame.ChoirPhones(RequireRecentAudio: boolean): TPartyChoirPhones;
var
  Owners: TPartyMicOwners;
  Owner: TPartyMicOwner;
  Member: TParty_PlayerInfo;
  Active: boolean;
  TeamIndex, MemberIndex, Singer, Count, SingingSlots: integer;
  NowUs: Int64;
  Samples: array[0..4095] of SmallInt;
  Gate: LongInt;
begin
  Result := nil;
  if not PartyScoredChoirSupported or (ActiveMode < 0) or not Assigned(RemoteBridgeIPC) or
     not RemoteBridgeIPC.PartyMicOwners(Owners) then Exit;
  SingingSlots := Length(RoundTeams) * TeamVoiceCount;
  NowUs := Int64(GetTickCount64) * 1000;
  for TeamIndex := 0 to High(RoundTeams) do
    for MemberIndex := 0 to High(RoundTeams[TeamIndex].Players) do
    begin
      Member := RoundTeams[TeamIndex].Players[MemberIndex];
      if not Member.PhoneMic or (Member.ParticipantId = '') then Continue;
      Active := false;
      for Singer := 0 to TeamVoiceCount - 1 do
        if TeamSingerIndex(TeamIndex, Singer) = MemberIndex then Active := true;
      if Active then Continue;
      for Owner in Owners do
        if Owner.Connected and (Owner.PlayerId = Member.ParticipantId) and
           (Owner.Slot > SingingSlots) and (Owner.Slot <= 12) and
           (RemoteInputProcessor.AssignedPlayerId(Owner.Slot - 1) = Owner.PlayerId) then
        begin
          if RequireRecentAudio and not PhoneAudio.ReadCaptureWindow(Owner.Slot - 1,
            NowUs - 250000, @Samples[0], Length(Samples), Gate, Owner.PlayerId) then Continue;
          Count := Length(Result);
          SetLength(Result, Count + 1);
          Result[Count].Id := Owner.PlayerId;
          Result[Count].Team := TeamIndex + 1;
          Result[Count].Slot := Owner.Slot;
          Break;
        end;
    end;
end;

function TPartyGame.TeamSingerName(Team, Voice: integer): UTF8String;
var
  Index: integer;
begin
  Result := '';
  Index := TeamSingerIndex(Team, Voice);
  if Index >= 0 then Result := RoundTeams[Team].Players[Index].Name;
end;

function TPartyGame.TeamSingerIndex(Team, Voice: integer): integer;
begin
  Result := -1;
  if (Team < 0) or (Team >= Length(RoundTeams)) then Exit;
  with RoundTeams[Team] do
    if (NextPlayer >= 0) and (NextPlayer < Length(Players)) and
       (Voice >= 0) and (Voice < Length(Players)) then
      Result := (NextPlayer + Voice) mod Length(Players);
end;

function TPartyGame.LocalTeamSingerSlot(Slot: integer): boolean;
begin
  Result := (Slot >= 0) and (Slot < Length(RoundTeams) * TeamVoiceCount) and
    RequiresTeamInputPreflight and (TeamSingerPhoneId(Slot) = '');
end;

function TPartyGame.TeamSingerParticipantId(Slot: integer): UTF8String;
var
  Team, Index, Voices: integer;
begin
  Result := '';
  if (not bPartyGame) or (ActiveMode < 0) or (Slot < 0) then Exit;
  Voices := TeamVoiceCount;
  Team := Slot div Voices;
  Index := TeamSingerIndex(Team, Slot mod Voices);
  if Index >= 0 then Result := RoundTeams[Team].Players[Index].ParticipantId;
end;

function TPartyGame.AudienceCueTargets(OnlyTeam: integer): TPartyAudienceTargets;
var
  Team, Member, Voice, Count: integer;
  Id: UTF8String;
  Singing: boolean;
begin
  Result := nil;
  if (not bPartyGame) or (ActiveMode < 0) then Exit;
  for Team := 0 to High(RoundTeams) do
  begin
    if (OnlyTeam <> 0) and (Team + 1 <> OnlyTeam) then Continue;
    for Member := 0 to High(RoundTeams[Team].Players) do
    begin
      Id := RoundTeams[Team].Players[Member].ParticipantId;
      if Id = '' then Continue;
      Singing := false;
      for Voice := 0 to TeamVoiceCount - 1 do
        if TeamSingerIndex(Team, Voice) = Member then Singing := true;
      if Singing then Continue;
      Count := Length(Result);
      SetLength(Result, Count + 1);
      Result[Count] := Id;
    end;
  end;
end;

function TPartyGame.TeamSingerPhoneId(Slot: integer): UTF8String;
var
  Team, Index, Voices: integer;
begin
  Result := '';
  if (not bPartyGame) or (ActiveMode < 0) or (Slot < 0) then Exit;
  Voices := TeamVoiceCount;
  Team := Slot div Voices;
  Index := TeamSingerIndex(Team, Slot mod Voices);
  if (Index >= 0) and RoundTeams[Team].Players[Index].PhoneMic then
    Result := RoundTeams[Team].Players[Index].ParticipantId;
end;

function TPartyGame.OwnsCurrentRound(Owner: integer): boolean;
var
  Mode: integer;
begin
  Mode := ActiveMode;
  Result := (Mode >= 0) and (Modes[Mode].Parent = Owner);
end;

function TPartyGame.IsLegacyTeamDuel: boolean;
var
  Mode: integer;
begin
  Mode := ActiveMode;
  Result := bPartyGame and (Mode >= 0) and (Modes[Mode].Parent = -1) and
    SameText(Modes[Mode].Name, 'teamduel');
end;

function TPartyGame.IsPassMicRound: boolean;
var
  Mode, Value, SongCount, ClipSeconds: integer;
begin
  Mode := ActiveMode;
  Result := bPartyGame and (Mode >= 0) and
    (IsLegacyTeamDuel or PassMedleyOptions(SongCount, ClipSeconds) or
     (CurrentModeOption(Modes[Mode].Parent, 'pass_mic', Value) and (Value = 1)));
end;

function TPartyGame.PassMicRoster(Team: integer): TUTF8StringDynArray;
var
  Singer, Index, First, Count: integer;
  Roster: TParty_TeamInfo;
begin
  Result := nil;
  First := TeamSingerIndex(Team, 0);
  if First < 0 then Exit;
  Roster := RoundTeams[Team];
  SetLength(Result, Length(Roster.Players));
  Result[0] := Roster.Players[First].Name;
  Count := 1;
  // A phone belongs to its singer. Only a physical lane can be passed.
  if not Roster.Players[First].PhoneMic then
    for Singer := 1 to High(Roster.Players) do
    begin
      Index := (First + Singer) mod Length(Roster.Players);
      if Roster.Players[Index].PhoneMic or (Roster.Players[Index].Name = '') then Continue;
      Result[Count] := Roster.Players[Index].Name;
      Inc(Count);
    end;
  SetLength(Result, Count);
end;

function TPartyGame.PassMedleyOptions(out SongCount, ClipSeconds: integer): boolean;
var
  Mode, Kind: integer;
begin
  SongCount := 0;
  ClipSeconds := 0;
  Mode := ActiveMode;
  if not bPartyGame or (Mode < 0) then Exit(false);
  if not CurrentModeOption(Modes[Mode].Parent, 'pass_medley', Kind) or (Kind = 0) then Exit(false);
  if not CurrentModeOption(Modes[Mode].Parent, 'medley_songs', SongCount) then Exit(false);
  if Kind = 2 then
    if not CurrentModeOption(Modes[Mode].Parent, 'micro_seconds', ClipSeconds) then Exit(false);
  Result := (SongCount >= 2) and
    ((Kind = 1) or ((Kind = 2) and (ClipSeconds >= 8) and (ClipSeconds <= 16)));
end;

function TPartyGame.RequiresTeamInputPreflight: boolean;
var
  Slot: integer;
begin
  if IsPassMicRound or (TeamVoiceCount > 1) then Exit(true);
  for Slot := 0 to High(RoundTeams) do
    if TeamSingerParticipantId(Slot) <> '' then Exit(true);
  Result := false;
end;

function TPartyGame.IsPrivateQuiz: boolean;
var
  Mode: integer;
begin
  Mode := ActiveMode;
  Result := (Mode >= 0) and Modes[Mode].PrivateQuiz;
end;

function TPartyGame.SetTeamVoices(Owner, Voices: integer): boolean;
var
  Mode: integer;
begin
  Mode := ActiveMode;
  Result := FPreparingRound and (Mode >= 0) and (Modes[Mode].Parent = Owner) and
    (Voices >= 1) and (Voices <= SupportedSongVoices);
  if Result then
  begin
    Rounds[CurRound].VoiceCount := Voices;
    Result := TeamInputsReady;
  end;
end;

function TPartyGame.SetSharedLines(Owner: integer): boolean;
var
  Mode, Team, Singers, Slot, TeamCount: integer;
  Counts: array[0..UIni.IMaxPlayerCount - 1] of integer;
  Owners: TPartyMicOwners;
  Phone: TPartyMicOwner;
  PhoneId: UTF8String;
  Ready, PhoneReady: boolean;
begin
  Result := false;
  Mode := ActiveMode;
  TeamCount := Length(RoundTeams);
  if not FPreparingRound or (Mode < 0) or (Modes[Mode].Parent <> Owner) or
     (TeamCount = 0) or (TeamVoiceCount <> 1) or IsPassMicRound then Exit;
  Singers := Min(SupportedSongVoices, UIni.IMaxPlayerCount div TeamCount);
  for Team := 0 to High(RoundTeams) do
    Singers := Min(Singers, Length(RoundTeams[Team].Players));
  if Singers < 2 then Exit;
  AudioInputProcessor.CountPhysicalChannels(Counts);
  Owners := nil;
  if PhoneAudio.SupportsOwnerChecks and Assigned(RemoteBridgeIPC) then
    RemoteBridgeIPC.PartyMicOwners(Owners);
  // A phone may move to its song slot during the normal round preflight.
  while Singers >= 2 do
  begin
    Rounds[CurRound].VoiceCount := Singers;
    Ready := true;
    for Slot := 0 to TeamCount * Singers - 1 do
    begin
      PhoneId := TeamSingerPhoneId(Slot);
      if PhoneId = '' then Ready := Counts[Slot] = 1
      else
      begin
        PhoneReady := false;
        for Phone in Owners do
          if Phone.Connected and (Phone.PlayerId = PhoneId) and (Phone.Slot > 0) then
            PhoneReady := true;
        Ready := PhoneReady;
      end;
      if not Ready then Break;
    end;
    if Ready then
    begin
      Rounds[CurRound].SharedLines := true;
      Exit(true);
    end;
    Dec(Singers);
  end;
  Rounds[CurRound].VoiceCount := 1;
end;

function TPartyGame.ConfigureSingingRules(Owner, Voices, Cues, Target: integer; Handicap, LegacyRanking: boolean): boolean;
var
  Mode: integer;
begin
  Mode := ActiveMode;
  Result := FPreparingRound and (Mode >= 0) and (Modes[Mode].Parent = Owner) and
    (Voices >= 1) and (Voices <= SupportedSongVoices) and (Cues in [0..3]) and
    (Target >= 0) and (Target <= PartyRaceFull) and ((Target > 0) or not Handicap);
  if not Result then Exit;
  SetTeamVoices(Owner, Voices);
  Rounds[CurRound].SingingRules.Cues := Cues;
  Rounds[CurRound].SingingRules.Target := Target;
  Rounds[CurRound].SingingRules.Handicap := Handicap;
  Rounds[CurRound].SingingRules.LegacyRanking := LegacyRanking;
  if Target > 0 then Rounds[CurRound].LineCheckpointEnabled := false;
end;

procedure TPartyGame.StartSingingRules;
var
  Voice: integer;
begin
  with Rounds[CurRound].SingingRules do
  begin
    if Target > 0 then
    begin
      Pending := nil;
      Ranking := nil;
      Points := nil;
      SetLength(Points, Length(RoundTeams));
      Evaluated := false;
      ScreenSing.Scores.SetPartyRows(nil);
    end;
    if Cues = 0 then Exit;
    if (Cues and 1) <> 0 then ScreenSing.Settings.LyricsVisible := false;
    if (Cues and 2) <> 0 then
      for Voice := 0 to High(ScreenSing.Settings.NotesVisible) do
        ScreenSing.Settings.NotesVisible[Voice] := false;
  end;
  ScreenSing.ApplySettings;
end;

procedure TPartyGame.QueueHandicapLine(Track, EndBeat: integer; const Singers: TPartyLineSingers);
var
  Scores: TPartyRaceScores;
  Present: array of boolean;
  Singer: TPartyLineSinger;
  Team, Voices: integer;
begin
  Voices := TeamVoiceCount;
  with Rounds[CurRound].SingingRules do
  begin
    if not Handicap or (Track < 1) or (Track > Voices) or (Length(Ranking) > 0) then Exit;
    SetLength(Scores, Length(Points));
    SetLength(Present, Length(Scores));
    for Singer in Singers do
    begin
      if (Singer.Player < 1) or (Singer.Player > Length(Scores) * Voices) then Exit;
      Team := (Singer.Player - 1) div Voices;
      Inc(Scores[Team], Singer.Score);
      Present[Team] := true;
    end;
    for Team := 0 to High(Present) do
      if not Present[Team] then Exit;
  end;
  QueueRaceCheckpoint(Rounds[CurRound].SingingRules, EndBeat, Scores);
end;

function TPartyGame.UpdateNativeRace: TPartyRaceScores;
var
  Team, Voice, Voices: integer;
  Rows: TPartyScoreRows;
  Changed, Reached: boolean;
  Roster: TPartyTeams;
begin
  Result := nil;
  Roster := RoundTeams;
  Voices := TeamVoiceCount;
  if Length(Player) <> Length(Roster) * Voices then Exit;
  with Rounds[CurRound].SingingRules do
  begin
    if Length(Ranking) > 0 then Exit;
    SetLength(Result, Length(Roster));
    Reached := false;
    if Handicap then
    begin
      for Team := 0 to High(Result) do Result[Team] := Points[Team] div (10 * Voices);
      while Length(Pending) > 0 do
      begin
        Result := ApplyRaceCheckpoint(Rounds[CurRound].SingingRules, Voices);
        Reached := PartyRaceTargetReached(Result, Target);
        if Reached then Break;
      end;
    end
    else
    begin
      for Team := 0 to High(Result) do
      begin
        for Voice := 0 to Voices - 1 do
          Inc(Result[Team], Player[Team * Voices + Voice].ScoreTotalInt);
        Result[Team] := Result[Team] div Voices;
      end;
      Reached := PartyRaceTargetReached(Result, Target);
    end;
    if Reached then Ranking := RankPartyRace(Result, Target, LegacyRanking);
  end;

  if Rounds[CurRound].SingingRules.LegacyRanking then
  begin
    if Reached and not ScreenSing.PerformanceComplete then ScreenSing.EndSong;
    Exit;
  end;
  Rows := Copy(ScreenSing.Scores.CurrentTeamRows);
  Changed := Length(Rows) <> Length(Result);
  if Changed then
  begin
    SetLength(Rows, Length(Result));
    for Team := 0 to High(Rows) do
    begin
      Rows[Team].Caption := Roster[Team].Name;
      for Voice := 0 to Voices - 1 do Include(Rows[Team].Members, Team * Voices + Voice);
    end;
  end;
  for Team := 0 to High(Rows) do
    if Changed or (Rows[Team].Value <> Result[Team]) then
    begin
      Changed := true;
      Rows[Team].Value := Result[Team];
      Rows[Team].Maximum := Max(PartyRaceFull, Result[Team]);
    end;
  if Changed then ScreenSing.Scores.SetPartyRows(Rows);
  if Reached and not ScreenSing.PerformanceComplete then ScreenSing.EndSong;
end;

procedure TPartyGame.FinishNativeRace;
var
  Scores: TPartyRaceScores;
  Mode: integer;
begin
  Mode := Rounds[CurRound].Mode;
  with Rounds[CurRound].SingingRules do
  begin
    if (Length(Ranking) = 0) and (ScreenSing.PerformanceComplete or Handicap) then
    begin
      Scores := UpdateNativeRace;
      if (Length(Ranking) = 0) and ScreenSing.PerformanceComplete and
         (not Handicap or Evaluated) then Ranking := RankPartyRace(Scores, Target, LegacyRanking);
    end;
    if Length(Ranking) > 0 then SetRanking(Ranking)
    else VoidRound(Modes[Mode].Parent);
  end;
end;

function TPartyGame.TeamRosterBlockReason: UTF8String;
var
  Team, Voice: integer;
  HasHandoff: boolean;
begin
  Result := '';
  if not RequiresTeamInputPreflight then Exit;
  if IsPassMicRound and (TeamVoiceCount <> 1) then Exit('PARTY_PASS_MIC_ONE_VOICE');
  if Length(RoundTeams) * TeamVoiceCount > UIni.IMaxPlayerCount then Exit('PARTY_TEAM_VOICE_CAPACITY_UNAVAILABLE');
  for Team := 0 to High(RoundTeams) do
    for Voice := 0 to TeamVoiceCount - 1 do
      if TeamSingerName(Team, Voice) = '' then Exit('PARTY_TEAM_VOICE_ROSTER_UNAVAILABLE');
  if IsPassMicRound then
  begin
    HasHandoff := false;
    for Team := 0 to High(RoundTeams) do
      if Length(PassMicRoster(Team)) > 1 then
      begin
        HasHandoff := true;
        Break;
      end;
    if not HasHandoff then Exit('PARTY_PASS_MIC_NO_HANDOFF');
  end;
end;

function TPartyGame.TeamInputsReady: boolean;
var
  Slot, SingerCount, Previous: integer;
  Counts: array[0..UIni.IMaxPlayerCount - 1] of integer;
  PhoneId, AssignedId: UTF8String;
begin
  if not RequiresTeamInputPreflight then Exit(true);
  Result := false;
  SingerCount := Length(RoundTeams) * TeamVoiceCount;
  if TeamRosterBlockReason <> '' then Exit;
  AudioInputProcessor.CountPhysicalChannels(Counts);
  for Slot := 0 to SingerCount - 1 do
  begin
    PhoneId := TeamSingerPhoneId(Slot);
    AssignedId := RemoteInputProcessor.AssignedPlayerId(Slot);
    if PhoneId = '' then
    begin
      if (Counts[Slot] <> 1) or
         ((AssignedId <> '') and (IsPassMicRound or (AssignedId <> TeamSingerParticipantId(Slot)))) then Exit;
    end
    else
    begin
      if not PhoneAudio.SupportsOwnerChecks or
         (PartyPhoneStatus(PhoneId, AssignedId) <> ppsMatched) then Exit;
      for Previous := 0 to Slot - 1 do
        if TeamSingerPhoneId(Previous) = PhoneId then Exit;
    end;
  end;
  Result := true;
end;

function TPartyGame.SetRoundUnavailable(Owner: integer; const Reason: UTF8String): boolean;
var
  Mode: integer;
begin
  Mode := ActiveMode;
  Result := FPreparingRound and (Mode >= 0) and (Modes[Mode].Parent = Owner) and (Reason <> '');
  if Result then Rounds[CurRound].UnavailableReason := Reason;
end;

function TPartyGame.RefreshMicHandoff: boolean;
var
  Desired, Enrolled, Room: TPartyMicOwners;
  Occupant: TPartyMicOwner;
  Team: TParty_TeamInfo;
  Singer: TParty_PlayerInfo;
  Assignments: TPartyMicAssignments;
  Reserved: TPartyMicReservations;
  LocalCounts: array[0..High(TPartyMicReservations)-1] of integer;
  Slot, Count, SingerCount: integer;
  PhoneId: UTF8String;
  Listed: boolean;
  NowTicks: QWord;
begin
  if (ActiveMode < 0) or (Rounds[CurRound].UnavailableReason <> '') then Exit(true);
  if TeamRosterBlockReason <> '' then Exit(false);
  Desired := nil;
  SingerCount := Length(RoundTeams) * TeamVoiceCount;
  for Slot := 0 to SingerCount - 1 do
  begin
    PhoneId := TeamSingerPhoneId(Slot);
    if PhoneId = '' then Continue;
    Count := Length(Desired);
    SetLength(Desired, Count + 1);
    Desired[Count].PlayerId := PhoneId;
    Desired[Count].Slot := Slot + 1;
    Desired[Count].Connected := true;
  end;
  Enrolled := Copy(FRetiredMicOwners);
  for Team in RoundTeams do
    for Singer in Team.Players do
      if Singer.PhoneMic then
      begin
        Listed := false;
        for Occupant in Enrolled do Listed := Listed or (Occupant.PlayerId = Singer.ParticipantId);
        if Listed then Continue;
        Count := Length(Enrolled);
        SetLength(Enrolled, Count + 1);
        Enrolled[Count].PlayerId := Singer.ParticipantId;
      end;
  if (Length(Enrolled) = 0) and not FMicNeedsAck then Exit(true);
  Result := false;
  NowTicks := GetTickCount64;
  if FMicRequestId <> '' then
    case RemoteBridgeIPC.PartyMicRequestStatus(FMicRequestId) of
      pmrsAccepted:
        begin
          FMicRequestId := '';
          FMicNeedsAck := false;
          FMicRetryAt := 0;
        end;
      pmrsRejected: FMicRequestId := '';
      pmrsPending: if NowTicks < FMicRetryAt then Exit;
    end;
  if not RemoteBridgeIPC.PartyMicOwners(Room) then Exit(Length(Desired) = 0);
  for Slot := 0 to High(Enrolled) do
    for Occupant in Room do
      if Occupant.PlayerId = Enrolled[Slot].PlayerId then Enrolled[Slot] := Occupant;
  AudioInputProcessor.CountPhysicalChannels(LocalCounts);
  RemoteBridgeIPC.PublishPartyMicInputs(SingerCount, LocalCounts, Desired);
  for Slot := Low(Reserved) to High(Reserved) do
    Reserved[Slot] := (Slot <= SingerCount) or (LocalCounts[Slot - 1] <> 0);
  if not PlanPartyMicHandoff(Desired, Enrolled, Room, Reserved, Assignments) then Exit;
  if (Length(Assignments) <> 0) or FMicNeedsAck then
  begin
    if NowTicks < FMicRetryAt then Exit;
    FMicRequestId := RemoteBridgeIPC.RequestPartyMicAssignment(Assignments);
    FMicNeedsAck := true;
    FMicRetryAt := NowTicks + 1500;
    Exit;
  end;
  for Slot := 0 to High(Desired) do
    if RemoteInputProcessor.AssignedPlayerId(Desired[Slot].Slot - 1) <> Desired[Slot].PlayerId then Exit;
  Result := true;
end;

function TPartyGame.OfferRegularRound(Apply: boolean): boolean;
var
  I: integer;
begin
  Result := false;
  if (ActiveMode < 0) or FRoundRosterLocked or SameText(Modes[ActiveMode].Name, 'Duel') then Exit;
  for I := 0 to High(Modes) do
    if SameText(Modes[I].Name, 'Duel') and ModePlayable(I) then
    begin
      if Apply then
      begin
        // Keep the scheduled singers, prior standings and all later rounds.
        Rounds[CurRound].Mode := I;
        Rounds[CurRound].Options := ResolvePartyOptions(Modes[I].Options, nil);
        Rounds[CurRound].VoiceCount := 1;
        Rounds[CurRound].SharedLines := false;
        Rounds[CurRound].SingingRules := Default(TPartyRace);
        Rounds[CurRound].LineCheckpointEnabled := Modes[I].Functions.OnLine <> '';
        PrepareCurrentRound;
        RefreshMicHandoff;
      end;
      Exit(true);
    end;
end;

function TPartyGame.RoundBlockReason: UTF8String;
var
  Team, Voice, Index, Slot, ChoirOption: integer;
  HasParticipant, HandoffReady, Represented: boolean;
  Phones: TPartyChoirPhones;
  Phone: TPartyChoirPhone;
begin
  Result := '';
  if ActiveMode < 0 then Exit;
  Result := Rounds[CurRound].UnavailableReason;
  if Result = '' then Result := TeamRosterBlockReason;
  if Result <> '' then Exit;
  // A scheduled Rapid Tap round can still run as a singing round if its audience leaves.
  if (Modes[ActiveMode].SessionOption <> 'rapid_tap') and
     NeedsRemoteAudience(Modes[ActiveMode].SessionOption) and
     (not Assigned(RemoteBridgeIPC) or not RemoteBridgeIPC.HasPartyClientsForAudience) then
    Exit('PARTY_AUDIENCE_UNAVAILABLE');
  if IsPrivateQuiz then Exit;
  HandoffReady := RefreshMicHandoff;
  HasParticipant := false;
  for Team := 0 to High(RoundTeams) do
    for Voice := 0 to TeamVoiceCount - 1 do
    begin
      Index := TeamSingerIndex(Team, Voice);
      if Index < 0 then Continue;
      Slot := Team * TeamVoiceCount + Voice;
      if TeamSingerParticipantId(Slot) <> '' then HasParticipant := true;
      case PartyPhoneStatus(TeamSingerPhoneId(Slot),
        RemoteInputProcessor.AssignedPlayerId(Slot)) of
        ppsMissing, ppsDifferent: Exit('PARTY_ROSTER_PHONE_EXPECTED');
        ppsMatched:
          begin
            if not PhoneAudio.SupportsOwnerChecks then Exit('PARTY_ROSTER_PHONE_UNSUPPORTED');
          end;
      end;
    end;
  if not TeamInputsReady then
  begin
    if IsPassMicRound then Result := 'PARTY_PASS_MIC_CABLE_REQUIRED'
    else if HasParticipant then Result := 'PARTY_MIXED_INPUTS_UNAVAILABLE'
    else Result := 'PARTY_TEAM_INPUTS_UNAVAILABLE';
  end;
  if Result <> '' then Exit;
  if not HandoffReady then Exit('PARTY_ROSTER_PHONE_HANDOFF_PENDING');
  if CurrentModeOption(Modes[ActiveMode].Parent, 'choir', ChoirOption) and
     (ChoirOption = 2) then
  begin
    Phones := ChoirPhones(true);
    for Team := 0 to High(RoundTeams) do
    begin
      Represented := false;
      for Phone in Phones do
        if Phone.Team = Team + 1 then Represented := true;
      if not Represented then Exit('PARTY_CHOIR_INPUTS_UNAVAILABLE');
    end;
  end;
end;

procedure TPartyGame.CallAfterSing(FromTeamResults: boolean);
  var
    ExecuteDefault, ShowHighscores: boolean;
    Scores: array of integer;
    Lane: integer;
begin
  ShowHighscores := bPartyGame and not FromTeamResults and (AudienceRoundKind <> pakVote) and
    ScreenSing.LocalHighscoresAllowed;
  ExecuteDefault := true;
  if bPartyStarted and (CurRound >= 0) and (CurRound <= High(Rounds)) then
  begin
    CompleteSingingRound;
    ExecuteDefault := Rounds[CurRound].UseDefaultResultsScreen;
  end;

  if ExecuteDefault then
  begin
    if bPartyGame then
    begin
      if ShowHighscores then
      begin
        DataBase.ReadScore(CurrentSong);
        ShowHighscores := Length(CurrentSong.Score[Ini.Difficulty]) > 0;
      end;
      // Choose before fading: redirecting from an empty highscore OnShow can
      // bypass initialization of the replacement Party results screen.
      if ShowHighscores then
        Display.FadeTo(@ScreenHighScores)
      else
        Display.FadeTo(@ScreenPartyScore);
    end
    else //display standard score screen
    begin
      if (ScreenSong.Mode = smPartyTournament) then
      begin
        if Assigned(PartyTournament.Groups) then
        begin
          SetLength(Scores, Length(Player));
          for Lane := 0 to High(Player) do Scores[Lane] := Player[Lane].ScoreTotalInt;
          PartyTournament.Groups.RecordHeat(PartyTournament.PlayingHeat.Id, Scores, ScreenSing.PerformanceComplete);
          Display.FadeTo(@ScreenPartyTournamentRounds);
          Exit;
        end;
        PartyTournament.RecordSong(Player[0].ScoreTotalInt, Player[1].ScoreTotalInt, ScreenSing.SungToEnd);
        Display.FadeTo(@ScreenPartyTournamentWin);
      end
      else
      begin
        PrepareScoreScreen;
        Display.FadeTo(@ScreenScore);
      end;
    end;
  end;
end;

{ returns an array[1..6] of integer. the index stands for the placing,
  value is the team number (in the team array) }
function TPartyGame.GetTeamRanking: AParty_TeamRanking;
  var
  Standings: TPartyTeams;
    I, J: Integer;
    Temp: TParty_TeamRanking;
    Rank: Integer;
begin
  Standings := StandingsTeams;
  Result := nil;
  SetLength(Result, Length(Standings));

  // fill ranking array
  for I := 0 to High(Result) do
  begin
    Result[I].Team := I;
    Result[I].Rank := 0;
  end;

  // bubble sort by score
  J := High(Result);
  repeat
    for I := 0 to J - 1 do
      if (Standings[Result[I].Team].Score < Standings[Result[I+1].Team].Score) then
      begin
        Temp := Result[I];
        Result[I] := Result[I+1];
        Result[I+1] := Temp;
      end;
    Dec(J);
  until J <= 0;

  // set rank field
  Rank := 1; //first rank has id 1
  for I := 0 to High(Result) do
  begin
    Result[I].Rank := Rank;

    if (I < High(Result)) and (Standings[Result[I].Team].Score <> Standings[Result[I+1].Team].Score) then
      Inc(Rank); // next rank if next team has different score 
  end; 
end;

{ returns a string like "Team 1 (and Team 2) win"
  if Round is in range from 0 to high(Rounds) then
  result is name of winners of specified round.
  if Round is -1 the result is name of winners of
  the whole party game}
function TPartyGame.GetTieCaption(const Ranking: AParty_TeamRanking): UTF8String;
var
  Entry: TParty_TeamRanking;
  Winners: integer;
begin
  Result := '';
  Winners := 0;
  for Entry in Ranking do
    if Entry.Rank = PR_First then
      Inc(Winners);
  if Winners < 2 then
    Exit;
  Result := Language.Translate('PARTY_SCORE_TIE');
  if Result = 'PARTY_SCORE_TIE' then
    Result := 'Tie!';
end;

function TPartyGame.GetWinnerString(Round: integer): UTF8String;
begin
  if Round = -1 then
    Exit(RoundWinnerString(GetTeamRanking, StandingsTeams));
  if (Round < 0) or (Round > High(Rounds)) then
    Exit(Language.Translate('PARTY_NOBODY'));
  if not Rounds[Round].AlreadyPlayed then
    Exit(Language.Translate('PARTY_NOTPLAYEDYET'));
  Result := Rounds[Round].WinnerSnapshot;
end;

function TPartyGame.RoundWinnerString(const Ranking: AParty_TeamRanking;
  const Standings: TPartyTeams): UTF8String;
var
  Winners: array of UTF8String;
  I: integer;
begin
  Result := '';
  if (Ranking <> nil) then
  begin
    SetLength(Winners, 0);
    for I := 0 to High(Ranking) do
    begin
      if (Ranking[I].Rank = PR_First) and (Ranking[I].Team >= 0) and (Ranking[I].Team <= High(Standings)) then
      begin
        SetLength(Winners, Length(Winners) + 1);
        Winners[high(Winners)] := UTF8String(Standings[Ranking[I].Team].Name);
      end;
    end;

    if (Length(Winners) > 0) then
      Result := Language.Implode(Winners);
  end;

  if (Length(Result) = 0) then
    Result := Language.Translate('PARTY_NOBODY');
end;

function TPartyGame.NextRandomSong(const Candidates: CardinalArray): integer;
begin
  Result := NextShuffled(Candidates, ShufflePool, ShuffleOrder, NextShuffleIndex);
end;

procedure TPartyGame.SaveSungPartySong(ID: integer);
begin
  SetLength(SungPartySongs, Length(SungPartySongs) + 1);
  SungPartySongs[High(SungPartySongs)] := ID;
end;

function TPartyGame.SongNotSungAndNotDuet(ID, N_DuetSongs: integer): boolean;
var
  I: integer;
  Sung: boolean;
begin
  Sung := false;

  if (CatSongs.Song[ID].isDuet) then
  begin
    Result := false;
    Exit;
  end;

  for I := 0 to High(SungPartySongs) do
  begin
    if (SungPartySongs[I] = ID) then
      Sung := true;
  end;

  if (Sung) then
  begin
    if (Songs.SongList.Count - High(Party.SungPartySongs) - N_DuetSongs <= 1) then
      Result := true
    else
      Result := false
  end
  else
    Result := true;

end;

end.
