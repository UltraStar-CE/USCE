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
  UCommon, UDataBase, UPartyOptions, UPartyPhoneIdentity, UPartyRoundResults, UPartyRace,
  UPartyTournament, UPartyTicTacToe,
  UPartyLegacyRules, UPartyConfiguredRules, UPartyConfiguredPlayback, UPartyConfiguredPresentation;

type
  { array holds ids of modes or Party_Round_Random
    its length defines the number of rounds
    it is used as argument for TPartyGame.StartParty }
  ARounds = array of integer;
  TPartyAudienceTargets = array of UTF8String;
  TPartyFormat = (pfRegular, pfChampionship, pfTicTacToe);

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
    DefaultTarget, DefaultCues, SingingOptionCount: integer;
    ThresholdRanking: boolean;
    RawHighscores: boolean;
    LegacyRule: TPartyLegacyRule;
    ConfiguredKind: TConfiguredPartyKind;
    PrivateQuiz: boolean;
    SessionOption: UTF8String;
    SessionOptionDefault: integer;
    PersonalPerformance: boolean;

    CanNonParty: Boolean; //< is playable when not in party mode
    CanParty: Boolean;    //< is playable in party mode

    // one bit in the following settings stands for
    // a player or team count
    // PlayerCount = 2 or 4 indicates that the mode is playable with 2 and 3 players per team
    // TeamCount = 1 or 2 or 4 or 8 or 16 or 32 indicates that the mode is playable with 1 to 6 teams
    PlayerCount: Integer;   //< playable with one, two, three etc. players per team
    TeamCount: Integer;     //< playable with one, two, three etc. different teams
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
    ColorIndex: integer;
    Score: Word;          //< current score
    JokersLeft: Integer;  //< jokers this team has left

    NextPlayer: Integer;  //Id of the player that plays the next (the current) song

    Players: array of TParty_PlayerInfo;
  end;

  TPartyTeams = array of TParty_TeamInfo;

  { record used by TPartyGame to store round specific data }
  TParty_Round = record
    Mode:   Integer;
    RandomChallenge: boolean;
    Teams: TPartyTeams;
    Options: TPartyOptionValues;
    Instruction: UTF8String;
    UnavailableReason: UTF8String;
    VoiceCount: integer;
    SharedLines: boolean;
    ChoirRoster: TPartyChoirPhones;
    SingingRules: TPartyRace;
    ConfiguredPlan: TConfiguredPartyPlan;
    LineCheckpointEnabled: boolean;
    AlreadyPlayed: Boolean; //< true if round was already played
    Ranking: AParty_TeamRanking;
    CommittedResult, PendingAwards: TPartyRoundResult;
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
    FConfiguredPresentation: TPartyConfiguredPresentation;
    FConfiguredPlayback: TConfiguredPartyPlayback;
    FConfiguredSurvival: TConfiguredSurvivalState;
    FConfiguredHalfReached: boolean;

    FHostedHighscorePolicy: integer;
    FSessionFormat: TPartyFormat;
    FChampionship: TPartyTournament;
    FTicTacToe: TTicTacToeBoard;
    FTileModes: array[TTicTacToeTile] of integer;
    FTilePlans: array[TTicTacToeTile] of TConfiguredPartyPlan;
    FTileOptions: array[TTicTacToeTile] of TPartyOptionValues;
    FPerformanceHistory: TIndividualScoreBaselines;
    FPerformanceLibraryAverage: double;

    TimesPlayed: array of Integer; //< times every mode was played in current party game (for random mode calculation)

    function PerformanceBaseline(const Singer: UTF8String): double;
    procedure StartLegacyRule(Mode: integer);
    procedure AdvanceLegacyRule;
    function CommitCurrentRound(var Candidate: TPartyRoundResult): boolean;
    function PointsForRank(Rank: integer): integer;
    function RoundWinnerString(const Ranking: AParty_TeamRanking;
      const Standings: TPartyTeams): UTF8String;
    function DrawSessionMode(Custom: integer; var Settings: TPartyOptionValues): integer;
    function GetRandomPlayer(Team: integer; LocalOnly: boolean): integer;

    { returns true if a mode is playable with current playerconfig }
    function ModePlayable(I: integer): boolean;
    function RosterFitsMode(const Mode: TParty_ModeInfo): boolean;
    procedure ReplaceRoster(const NewTeams: TPartyTeams);

    function ActiveMode: integer;
    function GetRoundTeams: TPartyTeams;
    procedure PlanSingingRound(Index: integer; const Roster: TPartyTeams; SingleMic: boolean = false);
    procedure PrepareCurrentRound;
    function ConfiguredScores(CheckTarget: boolean): TPartyRaceScores;
    procedure UpdateConfiguredRound(Finishing: boolean);
    procedure CheckConfiguredHold;

    procedure StartSingingRules;
    procedure QueueHandicapLine(Track, EndBeat: integer; const Singers: TPartyLineSingers);
    function UpdateNativeRace: TPartyRaceScores;
    procedure FinishNativeRace;
    function TeamRosterBlockReason: UTF8String;
  public
    bPartyGame: boolean; //< are we playing party or standard mode

    //Teams: TTeamInfo;
    Rounds: array of TParty_Round;    //< holds info which modes are played in this party game (if started)
    Teams: TPartyTeams;  //< holds info of teams playing in current round

    FormationDefaults: TPartyOptionValues;
    ReactionsEnabled: boolean;
    Modes: array of TParty_ModeInfo;  //< holds info of registered party modes

    ShufflePool, ShuffleOrder: CardinalArray;
    NextShuffleIndex: cardinal;
    function NextRandomSong(const Candidates: CardinalArray): integer;
    function LocalHighscoresEnabled: boolean;
    function HighscorePolicy: integer;
    procedure SetHostedHighscorePolicy(Individual: integer);
    function CurrentSingerName(Team: integer): UTF8String;
    function TeamVoiceCount: integer;
    function HasSharedLines: boolean;
    function TeamChartVoiceCount: integer;
    function TeamSingerTrack(Slot: integer): integer;
    function ChoirPhones(RequireRecentAudio: boolean): TPartyChoirPhones;
    function FreezeChoirRoster: TPartyChoirPhones;
    function ScoredChoirRoster: TPartyChoirPhones;
    function TeamSingerName(Team, Voice: integer): UTF8String;
    function TeamSingerIndex(Team, Voice: integer): integer;
    function LocalTeamSingerSlot(Slot: integer): boolean;
    function TeamSingerParticipantId(Slot: integer): UTF8String;
    function AudienceCueTargets(OnlyTeam: integer = 0): TPartyAudienceTargets;
    function TeamSingerPhoneId(Slot: integer): UTF8String;
    function IsPrivateQuiz: boolean;
    function RequiresTeamInputPreflight: boolean;
    function IsPassMicRound: boolean;
    function IsLegacyTeamDuel: boolean;
    function PassMicRoster(Team: integer): TUTF8StringDynArray;
    function PassMedleyOptions(out SongCount, ClipSeconds: integer): boolean;
    function SetTeamVoices(Voices: integer): boolean;
    function SetSharedLines: boolean;
    function ConfigureSingingRules(Voices, Cues, Target: integer; Handicap, LegacyRanking: boolean): boolean;
    function TeamInputsReady: boolean;
    function RoundBlockReason: UTF8String;
    function OfferRegularRound(Apply: boolean; FromUnavailableQuiz: boolean = false): boolean;
    function RefreshMicHandoff: boolean;
    procedure RefreshRoundRoster;
    procedure LockRoundRoster;
    procedure CancelSingStart;
    procedure CancelQuizRound(RoundId: integer);

    property CurrentRound: Integer read CurRound;
    property SessionFormat: TPartyFormat read FSessionFormat;
    property Championship: TPartyTournament read FChampionship;
    property TicTacToe: TTicTacToeBoard read FTicTacToe;
    property RoundRosterLocked: boolean read FRoundRosterLocked;
    // The round owns these records. Callers must treat them as read-only.
    property RoundTeams: TPartyTeams read GetRoundTeams;

    constructor Create;

    { set the attributes of Info to default values }
    procedure RegisterStockPresets;
    procedure RefreshChoirOption;
    procedure DrawLegacyRule;
    procedure DefaultModeInfo(var Info: TParty_ModeInfo);

    { registers a new mode, returns true on success
      (mode name does not already exist) }
    function RegisterMode(Info: TParty_ModeInfo): Boolean;

    { returns true if modes are available for
      players and teams that are currently set
      up. if there are no teams set up it returns
      if there are any party modes available }
    function FormationOptions: TPartyModeOptions;
    function ModesAvailable: Boolean;

    { returns an array with the name of all available modes (that
      are playable with current player configuration }
    function GetAvailableModes: AParty_ModeList;

    { clears all party specific data previously stored }
    procedure Clear(KeepFormat: boolean = false);
    procedure SelectFormat(Value: TPartyFormat);
    function BoardOption(const Key: UTF8String): boolean;
    function StartTicTacToe: boolean;
    function SelectTicTacToeTile(Tile: integer): boolean;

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
    function RoundModeOption(RoundIndex: integer; const Key: UTF8String; out Value: integer): boolean;
    function CurrentModeOption(const Key: UTF8String; out Value: integer): boolean;
    function HasLineCheckpoint: boolean;
    function HasSingingRules: boolean;
    function RawHighscoresEnabled: boolean;
    function SpeedChangesEnabled: boolean;
    function SpeedHighscoresEnabled: boolean;
    function SpeedChangeWindowEnd(First, Last: real): real;
    function VoidRound: boolean;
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
    procedure FinishAudienceChoice;
    function CanEditRoster: boolean;
    function CanEditRoundMics: boolean;
    function ApplyRoundMics(const NewTeams: TPartyTeams): boolean;
    function UseLocalMicsForMissingPhones(Apply: boolean): boolean;
    function RemainingRoundsAllow(Candidate: TPartyGame): boolean;
    procedure ReplaceCompletedRoster(const NewTeams: TPartyTeams);
    function StandingsTeams: TPartyTeams;
    function CheerScore(Team, RawSinging: integer): TPartyCheerBreakdown;
    function CurrentRoundPoints(Team: integer): integer;

    { returns true if last round was already played }
    function GameFinished: Boolean;

    { Party lifecycle entry points called by the screens. }
    procedure CallBeforeSongSelect;
    procedure CallAfterSongSelect;
    procedure CallBeforeSing(Restart: boolean = false);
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
    function BestWinStreak(const TeamId: UTF8String): integer;
    function GetWinnerString(Round: integer): UTF8String;


    destructor  Destroy; override;
  end;

const
  { minimal amount of teams for party mode }
  Party_Teams_Min = 1;

  { maximal amount of teams for party mode }


  { minimal amount of players for party mode }
  Party_Players_Min = 1;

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
  UBeatTimer,
  UIni,
  UGraphic,
  ULanguage,
  ULog,
  URecord,
  UVoiceParts,
  URemoteInput,
  UPhoneAudio,
  URemoteBridgeIPC,
  UDisplay,
  UMusic,
  USong,
  USongs,
  UPartySongPool,
  UNote,
  UPartyAudience,
  UPartyQuizRules,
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
  FChampionship.Free;
  FTicTacToe.Free;
  inherited;
end;

{ clears all party specific data previously stored }
procedure TPartyGame.Clear(KeepFormat: boolean);
  var
    I: Integer;
begin
  if not KeepFormat then SelectFormat(pfRegular);
  FreeAndNil(FTicTacToe);
  bPartyGame := false; // no party game
  CurRound := low(integer);

  bPartyStarted := false; //game not startet

  FormationDefaults := nil;
  FPerformanceHistory := nil;
  FPerformanceLibraryAverage := 5000;
  FLegacyRule := Default(TPartyLegacyState);
  ReactionsEnabled := Assigned(Ini) and (Ini.PartyReactions = 1);
  FHostedHighscorePolicy := -1;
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

  ShufflePool := nil;
  ShuffleOrder := nil;
  NextShuffleIndex := 0;
end;

procedure TPartyGame.SelectFormat(Value: TPartyFormat);
begin
  if FSessionFormat = Value then Exit;
  FreeAndNil(FChampionship);
  FreeAndNil(FTicTacToe);
  FSessionFormat := Value;
  if Value = pfChampionship then FChampionship := TPartyTournament.Create;
end;

// Board claims require a singing result. Keep the shared singing options
// and Personal Performance, excluding separate quiz and audience activities.
function TPartyGame.BoardOption(const Key: UTF8String): boolean;
var
  Mode: TParty_ModeInfo;
begin
  for Mode in Modes do
    if (Mode.SessionOption <> '') and not Mode.PersonalPerformance and
       ((Key = Mode.SessionOption) or (Pos(Mode.SessionOption + '_', Key) = 1)) then Exit(false);
  Result := true;
end;

function TPartyGame.StartTicTacToe: boolean;
var
  Custom, I, Tile, Mode: integer;
  Settings: TPartyOptionValues;
  UsesPerformance: boolean;
begin
  Result := false;
  if bPartyStarted or (SessionFormat <> pfTicTacToe) or
    (Length(Teams) <> TicTacToeTeamCount) then Exit;
  Custom := -1;
  for I := 0 to High(Modes) do
    if Modes[I].Name = Party_Formation_Mode then Custom := I;
  if (Custom < 0) or not ModePlayable(Custom) then Exit;
  Settings := ResolvePartyOptions(Modes[Custom].Options, FormationDefaults);
  for I := 0 to High(Settings) do
    if not BoardOption(Modes[Custom].Options[I].Key) then Settings[I] := 0;

  UsesPerformance := false;
  for Tile := Low(FTileModes) to High(FTileModes) do
  begin
    Mode := DrawSessionMode(Custom, Settings);
    if Mode < 0 then Exit;
    FTileModes[Tile] := Mode;
    FTilePlans[Tile] := Default(TConfiguredPartyPlan);
    FTileOptions[Tile] := nil;
    if Mode = Custom then FTileOptions[Tile] := Copy(Settings);
    UsesPerformance := UsesPerformance or Modes[Mode].PersonalPerformance;
  end;
  if UsesPerformance and Assigned(DataBase) then
    FPerformanceHistory := DataBase.GetIndividualScoreBaselines(FPerformanceLibraryAverage);
  FTicTacToe := TTicTacToeBoard.Create;
  bPartyStarted := true;
  bPartyGame := true;
  Result := true;
end;

function TPartyGame.SelectTicTacToeTile(Tile: integer): boolean;
var RoundIndex: integer;
begin
  Result := false;
  if not bPartyStarted or not Assigned(FTicTacToe) then Exit;
  RoundIndex := Length(Rounds);
  if not FTicTacToe.TrySelectTile(FTicTacToe.Turn, Tile, RoundIndex) then Exit;
  SetLength(Rounds, RoundIndex + 1);
  Rounds[RoundIndex].Mode := FTileModes[Tile];
  Rounds[RoundIndex].Options := Copy(FTileOptions[Tile]);
  Rounds[RoundIndex].VoiceCount := 1;
  // NextRound needs the handoff rule before choosing local or phone singers.
  Rounds[RoundIndex].ConfiguredPlan := FTilePlans[Tile];
  if (Modes[FTileModes[Tile]].ConfiguredKind <> cpkNone) and
     (FTilePlans[Tile].Voices = 0) then PlanSingingRound(RoundIndex, Teams);
  Result := NextRound = RoundIndex;
  if Result then
  begin
    FTilePlans[Tile] := Rounds[RoundIndex].ConfiguredPlan;
    FTileOptions[Tile] := Copy(Rounds[RoundIndex].Options);
  end;
end;

{ private: GetRandomPlayer - returns a random player
                             that does not play to often ;) }
function TPartyGame.GetRandomPlayer(Team: integer; LocalOnly: boolean): integer;
var
  I, Fewest, Count: integer;
begin
  Result := 0;
  Fewest := High(integer);
  Count := 0;
  for I := 0 to High(Teams[Team].Players) do
    with Teams[Team].Players[I] do
    begin
      if LocalOnly and (PhoneMic or (Name = '')) then Continue;
      if TimesPlayed > Fewest then Continue;
      if TimesPlayed < Fewest then Count := 0;
      Fewest := TimesPlayed;
      Inc(Count);
      if Random(Count) = 0 then Result := I;
    end;
end;

function TPartyGame.PointsForRank(Rank: integer): integer;
begin
  Result := 0;
  case Length(Teams) of
    1, 2: if Rank = PR_First then Result := 1;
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
  Info.SingingOptionCount := 0;
  Info.ThresholdRanking := false;
  Info.Name := 'undefined';
  Info.Options := nil;
  Info.RawHighscores := false;
  Info.LegacyRule := plrNone;
  Info.ConfiguredKind := cpkNone;
  Info.PrivateQuiz := false;
  Info.SessionOption := '';
  Info.SessionOptionDefault := 1;
  Info.PersonalPerformance := false;
  Info.CanNonParty := false;
  Info.CanParty := false;
  Info.PlayerCount := High(Integer); //< no restrictions either on player count
  Info.TeamCount := High(Integer);   //< nor on team count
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
    if Rule = plrHoldRating then Mode.TeamCount := Mode.TeamCount and not 1;
    SetLength(Mode.Options, 1);
    Mode.Options[0].Key := Key;
    Mode.Options[0].LabelText := LabelText;
    Mode.Options[0].DefaultValue := DefaultValue;
    SetLength(Mode.Options[0].Values, Length(Values));
    for I := 0 to High(Values) do Mode.Options[0].Values[I] := Values[I];
    RegisterMode(Mode);
  end;
  procedure AddConfigured(const Name: string; Kind: TConfiguredPartyKind);
  var Mode: TParty_ModeInfo;
  begin
    DefaultModeInfo(Mode);
    Mode.Name := Name;
    Mode.CanParty := true;
    Mode.ConfiguredKind := Kind;
    Mode.RawHighscores := true;
    if Kind = cpkHandicap then Mode.TeamCount := 1 shl (2 - 1);
    Mode.Options := ConfiguredPartyOptions(Kind, SupportedSongVoices, PartyScoredChoirSupported, true);
    Mode.SingingOptionCount := Length(Mode.Options);
    RegisterMode(Mode);
  end;
const
  HideNotes = 2;
var
  TeamDuel, Performance: TParty_ModeInfo;
begin
  Add('Duel', 0, 0);
  DefaultModeInfo(Performance);
  Performance.Name := 'PersonalPerformance';
  Performance.CanParty := true;
  Performance.PersonalPerformance := true;
  Performance.SessionOption := 'personal_performance';
  Performance.SessionOptionDefault := 0;
  RegisterMode(Performance);
  AddConfigured('RandomTargetTeam', cpkRandom);
  AddConfigured('TeamHandicap', cpkHandicap);
  DefaultModeInfo(TeamDuel);
  TeamDuel.Name := 'teamduel';
  TeamDuel.CanParty := true;
  TeamDuel.PlayerCount := High(Integer) and not 1; // At least two members on every team.
  RegisterMode(TeamDuel);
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
    ValueLabels := TPartyOptionLabels.Create('OPTION_VALUE_OFF', 'PARTY_RULE_AVAILABLE');
    DefaultValue := Activity.SessionOptionDefault;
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

function CanHandOff(const Team: TParty_TeamInfo): boolean;
var Member, LocalCount: integer;
begin
  LocalCount := 0;
  for Member := 0 to High(Team.Players) do
    if not Team.Players[Member].PhoneMic and (Team.Players[Member].Name <> '') then Inc(LocalCount);
  Result := LocalCount >= 2;
end;

procedure SingingCapacity(const Roster: TPartyTeams; out MaxVoices: integer; out CanPass: boolean);
var Team: integer;
begin
  MaxVoices := UIni.IMaxPlayerCount div Max(1, Length(Roster));
  CanPass := false;
  for Team := 0 to High(Roster) do
  begin
    MaxVoices := Min(MaxVoices, Length(Roster[Team].Players));
    CanPass := CanPass or CanHandOff(Roster[Team]);
  end;
end;

// The starting singer is chosen later. Every possible rotation must have a
// usable lane. Phone owners are assigned to their lanes at round start.
function HasSingingInputs(const Roster: TPartyTeams; Voices: integer): boolean;
var
  Counts: array[0..UIni.IMaxPlayerCount - 1] of integer;
  Team, Slot, PhoneLimit: integer;
  Singer: TParty_PlayerInfo;
  Cable, Phone: boolean;
begin
  Result := false;
  if (Voices < 1) or (Length(Roster) * Voices > Length(Counts)) then Exit;
  AudioInputProcessor.CountPhysicalChannels(Counts);
  PhoneLimit := RemoteBridgeIPC.PhoneMicSlotLimit;
  for Team := 0 to High(Roster) do
  begin
    Cable := false;
    Phone := false;
    for Singer in Roster[Team].Players do
      if Singer.PhoneMic then Phone := true else Cable := true;
    if Phone and (not PhoneAudio.SupportsOwnerChecks or ((Team + 1) * Voices > PhoneLimit)) then Exit;
    if Cable then
      for Slot := Team * Voices to (Team + 1) * Voices - 1 do
        if Counts[Slot] <> 1 then Exit;
  end;
  Result := true;
end;

// Leads rotate after the draw. Check live ownership and audio at preflight.
function HasChoirCandidates(const Roster: TPartyTeams): boolean;
var
  Team: TParty_TeamInfo;
  Singer: TParty_PlayerInfo;
  Found: boolean;
begin
  for Team in Roster do
  begin
    Found := false;
    for Singer in Team.Players do
      if Singer.PhoneMic and (Singer.ParticipantId <> '') then
      begin
        Found := true;
        Break;
      end;
    if not Found then Exit(false);
  end;
  Result := true;
end;

function TPartyGame.DrawSessionMode(Custom: integer; var Settings: TPartyOptionValues): integer;
var
  Candidates: ARounds;
  I, J, Count, Fewest, Chosen, RuleCount, MaxVoices, MinIndex, MaxIndex: integer;
  Enabled, CanPass: boolean;
  Key: UTF8String;
  procedure Consider(Index: integer);
  begin
    if TimesPlayed[Index] > Fewest then Exit;
    if TimesPlayed[Index] < Fewest then Count := 0;
    Fewest := TimesPlayed[Index];
    Candidates[Count] := Index;
    Inc(Count);
  end;
begin
  // Count each singing challenge alongside the optional activities. The custom
  // mode itself is the plain score race. Board tiles retain their own draw.
  RuleCount := 0;
  if (Custom >= 0) and (SessionFormat = pfRegular) then
    RuleCount := Modes[Custom].SingingOptionCount;
  SetLength(Candidates, Length(Modes) + RuleCount);
  SetLength(TimesPlayed, Length(Candidates));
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
    if Enabled and ModePlayable(I) then Consider(I);
  end;
  if RuleCount > 0 then
  begin
    SingingCapacity(Teams, MaxVoices, CanPass);
    for J := 0 to RuleCount - 1 do
    begin
      Key := Modes[Custom].Options[J].Key;
      if Settings[J] = Modes[Custom].Options[J].DefaultValue then Continue;
      if (J < High(Settings)) and (Modes[Custom].Options[J+1].CoverageFor = Key) and
         (Settings[J] > 0) and (Settings[J+1] = 0) then Continue;
      if Modes[Custom].Options[J].RandomValue = 0 then Continue;
      if ((Key = 'pass_mic') or (Key = 'pass_medley')) and
         (not CanPass or not HasSingingInputs(Teams, 1)) then Continue;
      if (Key = 'team_voices') and (Settings[J] > MaxVoices) then Continue;
      if ((Key = 'shared_lines') or (Key = 'choir')) and (MaxVoices < 2) then Continue;
      if (Key = 'shared_lines') and not HasSingingInputs(Teams, 2) then Continue;
      if (Key = 'choir') and not HasChoirCandidates(Teams) then Continue;
      if ((Key = 'handicap') or (Key = 'blind_lead')) and (Length(Teams) < 2) then Continue;
      Consider(Length(Modes) + J);
    end;
  end;
  if Count = 0 then Exit(-1);
  Chosen := Candidates[Random(Count)];
  Inc(TimesPlayed[Chosen]);
  Result := Chosen;
  if Chosen >= Length(Modes) then Result := Custom;
  if (RuleCount = 0) or (Result <> Custom) then Exit;

  // Keep the host's limits and parameters, but only apply the selected rule.
  MinIndex := -1;
  MaxIndex := -1;
  for J := 0 to RuleCount - 1 do
    with Modes[Custom].Options[J] do
    begin
      if Key = 'min_target' then MinIndex := J;
      if Key = 'max_target' then MaxIndex := J;
      if (RandomValue <> 0) and (J <> Chosen - Length(Modes)) then
        Settings[J] := DefaultValue;
    end;
  // A low target can end the song before the scheduled tempo or key change.
  if (Chosen >= Length(Modes)) and (MinIndex >= 0) and (MaxIndex >= 0) then
  begin
    Key := Modes[Custom].Options[Chosen - Length(Modes)].Key;
    if (Key = 'speed_changes') or (Key = 'key_change') then Settings[MinIndex] := Settings[MaxIndex];
  end;
end;

procedure TPartyGame.RefreshChoirOption;
var
  I, J: integer;
begin
  // Rebuild only the custom round, preserving the registered activities and their order.
  for I := 0 to High(Modes) do
    if Modes[I].ConfiguredKind = cpkRandom then
    begin
      Modes[I].Options := ConfiguredPartyOptions(cpkRandom, SupportedSongVoices,
        PartyScoredChoirSupported, true);
      Modes[I].SingingOptionCount := Length(Modes[I].Options);
      for J := 0 to High(Modes) do
        if Modes[J].SessionOption <> '' then AddActivityOption(Modes[I].Options, Modes[J]);
    end;
end;

function TPartyGame.RegisterMode(Info: TParty_ModeInfo): Boolean;
  var
    Len: integer;
    LowerName: String;
    I: integer;
begin
  Result := false;

  if (Info.Name <> 'undefined') and PartyOptionsValid(Info.Options) then
  begin
    LowerName := lowercase(Info.Name);
    for I := 0 to high(Modes) do
      if (LowerName = lowercase(Modes[I].Name)) then
        exit; //< no success (name already exist)

    // add new mode to array and append and clear a new TimesPlayed element
    Len := Length(Modes);
    SetLength(Modes, Len + 1);
    SetLength(TimesPlayed, Len + 1);

    Modes[Len] := Info;
    // Build the organizer's choices regardless of registration order.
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
begin
  if NeedsRemoteAudience(Modes[I].SessionOption) and (not Assigned(RemoteBridgeIPC) or not RemoteBridgeIPC.HasPartyClientsForAudience) then Exit(false);
  if (Modes[I].SessionOption = 'rapid_tap') and not RemoteBridgeIPC.PartyCheerSupported then Exit(false);
  Result := RosterFitsMode(Modes[I]);
end;

function TPartyGame.RosterFitsMode(const Mode: TParty_ModeInfo): boolean;
var
  Team: TParty_TeamInfo;
begin
  if Length(Teams) = 0 then Exit(true);
  if Mode.TeamCount and (1 shl (Length(Teams) - 1)) = 0 then Exit(false);
  for Team in Teams do
    if (Length(Team.Players) = 0) or (Mode.PlayerCount and (1 shl (Length(Team.Players) - 1)) = 0) then
      Exit(false);
  Result := true;
end;

{ returns true if modes are available for
  players and teams that are currently set
  up. if there are no teams set up it returns
  if there are any party modes available }
function TPartyGame.FormationOptions: TPartyModeOptions;
var Mode: TParty_ModeInfo;
begin
  for Mode in Modes do
    if Mode.Name = Party_Formation_Mode then Exit(Mode.Options);
  Result := nil;
end;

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
    if Assigned(Ini) then Teams[Result].ColorIndex := Ini.TeamColor[Result];
    Teams[Result].Score := 0;
    if Assigned(Ini) then
      Teams[Result].JokersLeft := EnsureRange(Ini.PartyJokers, 0, MaxPartyJokers)
    else
      Teams[Result].JokersLeft := MaxPartyJokers;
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
    I, J, Mode, Custom: integer;
    Settings, PoolSettings: TPartyOptionValues;
    UsesPerformance: boolean;
begin
  Result := false;

  if (SessionFormat = pfRegular) and (not bPartyStarted) and (Length(Rounds) > 0) and (Length(Modes) > 0) and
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
    UsesPerformance := false;

    for I := 0 to High(Rounds) do
    begin
      // copy round or select a random round
      Mode := Rounds[I];
      Self.Rounds[I].RandomChallenge := Mode = Party_Round_Random;
      Settings := nil;
      if I < Length(Options) then Settings := Options[I];
      if (Mode = Party_Round_Random) and (Custom >= 0) then
      begin
        // Only Random may replace the selected singing rules with a quiz or audience activity.
        // Probe the chosen library, folder or playlist once for the whole draw.
        if PoolSettings = nil then
        begin
          PoolSettings := ResolvePartyOptions(RandomPartySchema(Modes[Custom].Options), FormationDefaults);
          for J := 0 to High(PoolSettings) do
            if (Modes[Custom].Options[J].Key = 'team_voices') and (PoolSettings[J] > 1) and
               (not HasSingingInputs(Teams, PoolSettings[J]) or
                not PartyPoolHasVoices(PoolSettings[J])) then PoolSettings[J] := 1;
        end;
        Settings := Copy(PoolSettings);
        Mode := DrawSessionMode(Custom, Settings);
        if (Mode >= 0) and (Mode <> Custom) then
          Settings := ActivitySettings(Modes[Mode], Modes[Custom], Settings);
      end
      else if (Mode < 0) or (Mode > High(Modes)) then
        Mode := DrawSessionMode(-1, Settings);
      if (Mode < 0) or not RosterFitsMode(Modes[Mode]) then
      begin
        Self.Rounds := nil;
        Exit;
      end;
      Self.Rounds[I].Mode := Mode;
      UsesPerformance := UsesPerformance or Modes[Mode].PersonalPerformance;
      Self.Rounds[I].Options := ResolvePartyOptions(Modes[Mode].Options, Settings);

      PlanSingingRound(I, Teams);
      Self.Rounds[I].Instruction := '';
      Self.Rounds[I].AlreadyPlayed := false;
      Self.Rounds[I].VoiceCount := 1;
      Self.Rounds[I].SharedLines := false;
      Self.Rounds[I].ChoirRoster := nil;
      Self.Rounds[I].SingingRules := Default(TPartyRace);
      Self.Rounds[I].LineCheckpointEnabled := false;
      Self.Rounds[I].RankingSet := false;
      Self.Rounds[I].CommittedResult := Default(TPartyRoundResult);
      Self.Rounds[I].PendingAwards := Default(TPartyRoundResult);
      Self.Rounds[I].WinnerSnapshot := '';

      SetLength(Self.Rounds[I].Ranking, 0);
    end;

    if UsesPerformance and Assigned(DataBase) then
      FPerformanceHistory := DataBase.GetIndividualScoreBaselines(FPerformanceLibraryAverage);

    // get the party started!11
    bPartyStarted := true;
    bPartyGame := true;
    CurRound := low(integer); //< set not to -1 to indicate that party game is not finished

    // first round
    NextRound;

    Result := True;
  end;
end;

function TPartyGame.RoundModeOption(RoundIndex: integer; const Key: UTF8String; out Value: integer): boolean;
var
  Mode, Option: integer;
begin
  Result := false;
  Value := 0;
  if not bPartyStarted or (RoundIndex < 0) or (RoundIndex > High(Rounds)) then Exit;
  Mode := Rounds[RoundIndex].Mode;
  if (Mode < 0) or (Mode > High(Modes)) then Exit;
  for Option := 0 to High(Modes[Mode].Options) do
    if Modes[Mode].Options[Option].Key = Key then
    begin
      Value := Rounds[RoundIndex].Options[Option];
      Exit(true);
    end;
end;

function TPartyGame.CurrentModeOption(const Key: UTF8String; out Value: integer): boolean;
begin
  Result := RoundModeOption(CurRound, Key, Value);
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

function TPartyGame.HasSingingRules: boolean;
var
  Mode: integer;
begin
  Mode := ActiveMode;
  Result := (Mode >= 0) and ((Modes[Mode].ConfiguredKind <> cpkNone) or (Modes[Mode].LegacyRule <> plrNone) or
    (Rounds[CurRound].SingingRules.Target > 0) or (Rounds[CurRound].SingingRules.Cues > 0));
end;

function TPartyGame.SpeedChangesEnabled: boolean;
var
  Mode, Value: integer;
begin
  Mode := ActiveMode;
  Result := bPartyGame and (Mode >= 0) and
    CurrentModeOption('speed_changes', Value) and (Value = 1);
end;

function TPartyGame.SpeedHighscoresEnabled: boolean;
var
  Mode, Value: integer;
begin
  Mode := ActiveMode;
  Result := bPartyGame and (Mode >= 0) and
    CurrentModeOption('speed_highscores', Value) and (Value = 1);
end;

function TPartyGame.SpeedChangeWindowEnd(First, Last: real): real;
var
  Mode, Value: integer;
begin
  Result := Last;
  Mode := ActiveMode;
  if (Mode >= 0) and CurrentModeOption('short_song', Value) and (Value = 1) then
    Result := (First + Last) / 2;
end;

function TPartyGame.RawHighscoresEnabled: boolean;
var
  Mode: integer;
begin
  Mode := ActiveMode;
  Result := (HighscorePolicy in [2, PartyHighscoreAsk]) and (Mode >= 0) and Modes[Mode].RawHighscores;
end;

function TPartyGame.VoidRound: boolean;
var
  Mode: integer;
begin
  Mode := ActiveMode;
  Result := (Mode >= 0);
  if Result then
  begin
    Rounds[CurRound].Ranking := nil;
    Rounds[CurRound].RankingSet := true;
  end;
end;

procedure TPartyGame.CallOnLine(Track, Line, EndBeat, Maximum: integer; const Singers: TPartyLineSingers);
var
  Mode, Lane: integer;
  Singer: TPartyLineSinger;
  ExactScores: array of double;
  Known, Failed: array of boolean;
  Scores: TPartyRaceScores;
begin
  Mode := ActiveMode;
  if (Mode < 0) or not HasLineCheckpoint then Exit;
  if Rounds[CurRound].SingingRules.Handicap then QueueHandicapLine(Track, EndBeat, Singers);
  if Modes[Mode].ConfiguredKind <> cpkRandom then Exit;
  with Rounds[CurRound].ConfiguredPlan do
  begin
    if Shared then
    begin
      SetLength(ExactScores, Length(Player));
      for Lane := 0 to High(ExactScores) do ExactScores[Lane] := -1;
      for Singer in Singers do
        if (Singer.Player >= 1) and (Singer.Player <= Length(ExactScores)) then
          ExactScores[Singer.Player - 1] := Singer.ExactScore;
      FConfiguredPresentation.SettleLine(Track, Line, ExactScores);
    end;
    if ShortSong and not FConfiguredHalfReached then
      FConfiguredHalfReached := ConfiguredPastHalfway(GetTimeFromBeat(EndBeat),
        CurrentSong.Start, LyricsState.TotalTime);
    if (Survival <> csPerfect) or (Track <> 1) or (Line <= FConfiguredSurvival.LastLine) then Exit;
  end;
  SetLength(Known, Length(RoundTeams));
  SetLength(Failed, Length(Known));
  for Singer in Singers do
    if (Singer.Player >= 1) and (Singer.Player <= Length(Known)) then
    begin
      Known[Singer.Player - 1] := true;
      Failed[Singer.Player - 1] := not Singer.Perfect;
    end;
  for Lane := 0 to High(Known) do
    if not Known[Lane] and (FConfiguredSurvival.Eliminated[Lane] = 0) then Exit;
  Scores := ConfiguredScores(false);
  if Length(Scores) <> Length(Known) then Exit;
  FConfiguredSurvival.LastLine := Line;
  FConfiguredSurvival.Evaluated := true;
  FConfiguredSurvival.Eliminate(Failed, Scores);
  if FConfiguredSurvival.Active <= 1 then UpdateConfiguredRound(false);
end;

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
      Teams[I].NextPlayer := GetRandomPlayer(I,
        Rounds[CurRound].ConfiguredPlan.PassMic and CanHandOff(Teams[I]));
    FRoundRosterLocked := false;
    RefreshRoundRoster;
    PrepareCurrentRound;
    if not IsPrivateQuiz then RefreshMicHandoff;
  end;
end;

procedure TPartyGame.PlanSingingRound(Index: integer; const Roster: TPartyTeams; SingleMic: boolean);
var
  MaxVoices: integer;
  CanPassMic: boolean;
begin
  with Rounds[Index] do
  begin
    if Modes[Mode].ConfiguredKind = cpkRandom then
    begin
      SingingCapacity(Roster, MaxVoices, CanPassMic);
      if SingleMic then
      begin
        MaxVoices := 1;
        CanPassMic := false;
      end;
      DrawCompatibleSingingOptions(Modes[Mode].Options, Options, MaxVoices, CanPassMic,
        Length(Roster), (Length(Roster) = 1) and (Length(Roster[0].Players) = 1));
    end;
    ConfiguredPlan := DrawConfiguredPartyPlan(Modes[Mode].ConfiguredKind, Modes[Mode].Options, Options);
  end;
end;

procedure TPartyGame.PrepareCurrentRound;
var
  Mode: integer;
  SharedFallback: boolean;
begin
  with Rounds[CurRound] do
  begin
    Instruction := '';
    UnavailableReason := '';
  end;
  Mode := ActiveMode;
  if Mode < 0 then Exit;
  with Rounds[CurRound].SingingRules do
  begin
    Target := Modes[Mode].DefaultTarget;
    Cues := Modes[Mode].DefaultCues;
    LegacyRanking := Modes[Mode].ThresholdRanking;
  end;
  if Modes[Mode].ConfiguredKind = cpkNone then
  begin
    Rounds[CurRound].ConfiguredPlan := Default(TConfiguredPartyPlan);
    Exit;
  end;
  with Rounds[CurRound] do
  begin
    if ConfiguredPlan.Voices = 0 then
      PlanSingingRound(CurRound, RoundTeams);
    UnavailableReason := ConfiguredPartyBlockReason(ConfiguredPlan);
    if UnavailableReason <> '' then Exit;
    FPreparingRound := true;
    try
      ConfigureSingingRules(ConfiguredPlan.Voices, ConfiguredPlan.Cues, ConfiguredPlan.Target,
        ConfiguredPlan.Handicap, false);
      SharedFallback := ConfiguredPlan.Shared and (not ConfiguredPlan.CanShareLines or not SetSharedLines);
      ConfiguredPlan.Shared := ConfiguredPlan.Shared and not SharedFallback;
      LineCheckpointEnabled := ConfiguredPlan.Shared or ConfiguredPlan.ShortSong or
        (ConfiguredPlan.Survival = csPerfect);
      if Modes[Mode].ConfiguredKind = cpkRandom then
        Instruction := ConfiguredPartyInstruction(ConfiguredPlan, SharedFallback);
    finally
      FPreparingRound := false;
    end;
  end;
end;

function TPartyGame.CommitCurrentRound(var Candidate: TPartyRoundResult): boolean;
var
  Entry: TParty_TeamRanking;
  Kind: TPartyRoundKind;
  Winner: UTF8String;
  Stored: TPartyRoundResult;
begin
  Result := false;
  if ActiveMode < 0 then Exit;
  Kind := prkSinging;
  if IsPrivateQuiz then Kind := prkQuiz;
  if SessionFormat = pfRegular then
    for Entry in Candidate.Ranking do
      Candidate.Points[Entry.Team] := PointsForRank(Entry.Rank);
  Winner := RoundWinnerString(Candidate.Ranking, RoundTeams);
  Stored := Rounds[CurRound].CommittedResult;
  if not TryCommitPartyRound(Stored, CurRound, Kind, Candidate) then Exit;
  if Assigned(FTicTacToe) and not FTicTacToe.TryApplyRound(Stored) then Exit;
  Rounds[CurRound].CommittedResult := Stored;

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
  Candidate := MakePartyQuizRoundResult(RoundId, Points);
  Result := CommitCurrentRound(Candidate);
end;

function TPartyGame.CheerScore(Team, RawSinging: integer): TPartyCheerBreakdown;
begin
  Result := CombinePartyCheerScore(RawSinging, CheerPoints(Team), HasRoundCheers);
end;

function TPartyGame.PerformanceBaseline(const Singer: UTF8String): double;
var
  Name: UnicodeString;
  History: TIndividualScoreBaseline;
  Total, Count: int64;
begin
  Name := UTF8Decode(Trim(Singer));
  Total := 0;
  Count := 0;
  for History in FPerformanceHistory do
    if WideCompareText(UTF8Decode(Trim(History.Singer)), Name) = 0 then
    begin
      Inc(Total, History.Total);
      Inc(Count, History.Count);
    end;
  if Count = 0 then Exit(FPerformanceLibraryAverage);
  Result := Total / Count;
end;

procedure TPartyGame.CompleteSingingRound;
var
  Mode, Lane: integer;
  Rows: TPartyScoreRows;
  Scores, CheerTotals: TPartyRoundScores;
  CheerScores: TPartyCheerBreakdowns;
  Baselines: TPartyPerformanceBaselines;
  Candidate: TPartyRoundResult;
  Outcome: TPartyRoundOutcome;
  Eligible: boolean;
begin
  Mode := ActiveMode;
  if not bPartyGame or (Mode < 0) or IsPrivateQuiz then Exit;
  SetLength(Scores, Length(Player));
  for Lane := 0 to High(Player) do Scores[Lane] := Player[Lane].ScoreTotalInt;
  Eligible := ScreenSing.PartySingingRoundComplete;
  if Modes[Mode].ConfiguredKind = cpkRandom then
  begin
    if Eligible then
    begin
      UpdateConfiguredRound(true);
      // Preserve the published totals before clearing the presentation.
      if (TeamVoiceCount = 1) or (SessionFormat = pfTicTacToe) then
        Rows := ScreenSing.Scores.CurrentTeamRows;
    end;
    FConfiguredPlayback.ClearEffects;
    FConfiguredPresentation.Clear;
  end
  else if Rounds[CurRound].SingingRules.Target > 0 then FinishNativeRace;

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
    begin
      if Modes[Mode].PersonalPerformance then
      begin
        SetLength(Baselines, Length(Scores));
        for Lane := 0 to High(Scores) do
          Baselines[Lane] := PerformanceBaseline(CurrentSingerName(Lane));
        SetRanking(RankPartyPerformance(Scores, Baselines));
      end
      else
        SetRanking(RankPartyScores(Scores, prmDense));
    end;
    if Length(Rounds[CurRound].Ranking) > 0 then Outcome := proCompleted;
  end;
  Candidate := MakePartyRoundResult(CurRound, prkSinging, Scores, Rounds[CurRound].Ranking, Outcome);
  if (SessionFormat = pfTicTacToe) and (Outcome = proCompleted) then
  begin
    if Length(Rows) = Length(RoundTeams) then
    begin
      SetLength(Candidate.BoardScores, Length(Rows));
      for Lane := 0 to High(Rows) do Candidate.BoardScores[Lane] := Rows[Lane].Value;
    end
    else if Length(Scores) = Length(RoundTeams) then
      Candidate.BoardScores := Copy(Scores);
  end;
  if (Outcome = proCompleted) and (Length(Rows) > 0) and
     (Length(Rows) = Length(RoundTeams)) and Rows[0].HasChoirBonus then
  begin
    SetLength(Candidate.ChoirScores, Length(Rows));
    for Lane := 0 to High(Rows) do
    begin
      Candidate.ChoirScores[Lane].Total := Rows[Lane].Value;
      Candidate.ChoirScores[Lane].Bonus := Rows[Lane].ChoirBonus;
    end;
  end;
  Candidate.CheerScores := CheerScores;
  Candidate.PerformanceBaselines := Baselines;
  if (AudienceRoundKind = pakVote) and (Outcome = proCompleted) and
     (Length(Scores) = Length(RoundTeams)) then
    Rounds[CurRound].PendingAwards := Candidate
  else
    CommitCurrentRound(Candidate);
end;

procedure TPartyGame.FinishAudienceChoice;
var
  Candidate: TPartyRoundResult;
  Totals: TPartyRoundScores;
  I, MedalMax: integer;
begin
  if (ActiveMode < 0) or (AudienceRoundKind <> pakVote) then Exit;
  Candidate := Rounds[CurRound].PendingAwards;
  if Candidate.Outcome <> proCompleted then Exit;
  MedalMax := AudienceMedalMax;
  SetLength(Totals, Length(Candidate.RawScores));
  SetLength(Candidate.CheerScores, Length(Totals));
  for I := 0 to High(Totals) do
  begin
    Candidate.CheerScores[I] := CombineAudienceChoice(Candidate.RawScores[I],
      CheerPoints(I), AudienceCount(I), MedalMax, HasRoundCheers);
    Totals[I] := Candidate.CheerScores[I].Total;
  end;
  Candidate.Ranking := RankPartyScores(Totals, prmDense);
  if SessionFormat = pfTicTacToe then Candidate.BoardScores := Copy(Totals);
  if CommitCurrentRound(Candidate) then
    Rounds[CurRound].PendingAwards := Default(TPartyRoundResult);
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
  // A departing singer must not strand the party. Keep manual voice and
  // handoff rules and let the round preflight offer the host a Duel.
  for RoundIndex := CurRound + 1 to High(Rounds) do
    if not Candidate.RosterFitsMode(Modes[Rounds[RoundIndex].Mode]) then Exit(false);
  Result := true;
end;

function TPartyGame.CanEditRoundMics: boolean;
var
  Team: TParty_TeamInfo;
  Member: TParty_PlayerInfo;
begin
  Result := false;
  if not bPartyStarted or FRoundRosterLocked or (ActiveMode < 0) or IsPrivateQuiz then Exit;
  for Team in Teams do
    for Member in Team.Players do
      if Member.ParticipantId <> '' then Exit(true);
end;

function TPartyGame.ApplyRoundMics(const NewTeams: TPartyTeams): boolean;
var
  Updated: TPartyTeams;
  Team, Member, ProposedTeam, MaxVoices, RoundIndex: integer;
  Proposed: TParty_PlayerInfo;
  Found, CanPass: boolean;
begin
  Result := false;
  if not CanEditRoundMics or (Length(NewTeams) <> Length(Teams)) then Exit;
  Updated := Copy(Teams);
  for Team := 0 to High(Updated) do
  begin
    ProposedTeam := 0;
    while (ProposedTeam < Length(NewTeams)) and
          (NewTeams[ProposedTeam].FormationId <> Updated[Team].FormationId) do Inc(ProposedTeam);
    if ProposedTeam = Length(NewTeams) then Exit;
    if (Updated[Team].Name <> NewTeams[ProposedTeam].Name) or
       (Length(Updated[Team].Players) <> Length(NewTeams[ProposedTeam].Players)) then Exit;
    Updated[Team].Players := Copy(Updated[Team].Players);
    for Member := 0 to High(Updated[Team].Players) do
    begin
      if Updated[Team].Players[Member].ParticipantId = '' then Continue;
      Found := false;
      for Proposed in NewTeams[ProposedTeam].Players do
        if Proposed.ParticipantId = Updated[Team].Players[Member].ParticipantId then
        begin
          Updated[Team].Players[Member].PhoneMic := Proposed.PhoneMic;
          Found := true;
          Break;
        end;
      if not Found then Exit;
    end;
  end;
  // Keep explicit handoffs playable. Random handoffs can adapt below.
  SingingCapacity(Updated, MaxVoices, CanPass);
  if not CanPass then
    for RoundIndex := CurRound to High(Rounds) do
      if Rounds[RoundIndex].ConfiguredPlan.PassMic and
         ((RoundIndex = CurRound) or not Rounds[RoundIndex].RandomChallenge) then Exit;
  ReplaceRoster(Updated);
  RefreshRoundRoster;
  RefreshMicHandoff;
  Result := true;
end;

function TPartyGame.UseLocalMicsForMissingPhones(Apply: boolean): boolean;
var
  Team, Voice, Slot, Member: integer;
  LocalCounts: array[0..UIni.IMaxPlayerCount - 1] of integer;
  Room: TPartyMicOwners;
  Owner: TPartyMicOwner;
  PhoneId: UTF8String;
  Connected, ChangedTeam: boolean;
  Updated: TPartyTeams;
  function CanVacate(const Id: UTF8String): boolean;
  var
    Retired: TPartyMicOwner;
    RosterTeam: TParty_TeamInfo;
    Singer: TParty_PlayerInfo;
  begin
    if Id = '' then Exit(true);
    // RefreshMicHandoff can move enrolled phones, never unrelated guests.
    for Retired in FRetiredMicOwners do
      if Retired.PlayerId = Id then Exit(true);
    for RosterTeam in RoundTeams do
      for Singer in RosterTeam.Players do
        if Singer.PhoneMic and (Singer.ParticipantId = Id) then Exit(true);
    Result := false;
  end;
begin
  Result := false;
  if not CanEditRoundMics then Exit;
  AudioInputProcessor.CountPhysicalChannels(LocalCounts);
  RemoteBridgeIPC.PartyMicOwners(Room);
  if Apply then Updated := Copy(Teams);
  for Team := 0 to High(RoundTeams) do
  begin
    ChangedTeam := false;
    for Voice := 0 to TeamVoiceCount - 1 do
    begin
      Slot := Team * TeamVoiceCount + Voice;
      if Slot > High(LocalCounts) then Exit(false);
      PhoneId := TeamSingerPhoneId(Slot);
      if (PhoneId = '') or (LocalCounts[Slot] <> 1) or
         not CanVacate(RemoteInputProcessor.AssignedPlayerId(Slot)) then Continue;
      Connected := false;
      for Owner in Room do
        if Owner.Connected and (Owner.PlayerId = PhoneId) then
        begin
          Connected := true;
          Break;
        end;
      if Connected then Continue;
      if not Apply then Exit(true);
      Member := TeamSingerIndex(Team, Voice);
      if not ChangedTeam then
        Updated[Team].Players := Copy(Teams[Team].Players);
      Updated[Team].Players[Member].PhoneMic := false;
      ChangedTeam := true;
      Result := true;
    end;
  end;
  if Result then
  begin
    ReplaceRoster(Updated);
    RefreshRoundRoster;
    RefreshMicHandoff;
  end;
end;

procedure TPartyGame.ReplaceCompletedRoster(const NewTeams: TPartyTeams);
begin
  if CanEditRoster then ReplaceRoster(NewTeams);
end;

procedure TPartyGame.ReplaceRoster(const NewTeams: TPartyTeams);
var
  Updated: TPartyTeams;
  OldTeam, NewTeam: TParty_TeamInfo;
  OldMember, NewMember: TParty_PlayerInfo;
  Active, StillOnMic, CanPass: boolean;
  I, Count, OldIndex, LocalIndex, Tint, MaxVoices: integer;
  UsedColors: array of boolean;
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
  // Reserve existing colors before assigning new teams, even after reordering.
  SetLength(UsedColors, GetPlayerColorOptionCount + 1);
  for OldTeam in Teams do
    if (OldTeam.ColorIndex >= 0) and (OldTeam.ColorIndex <= High(UsedColors)) then
      for NewTeam in Updated do
        if NewTeam.FormationId = OldTeam.FormationId then UsedColors[OldTeam.ColorIndex] := true;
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
      Updated[I].ColorIndex := Teams[OldIndex].ColorIndex;
      Updated[I].Score := Teams[OldIndex].Score;
      Updated[I].JokersLeft := Teams[OldIndex].JokersLeft;
    end
    else
    begin
      Tint := Updated[I].ColorIndex;
      if (Tint < 0) or (Tint > High(UsedColors)) or UsedColors[Tint] then
      begin
        Tint := 1;
        while (Tint <= High(UsedColors)) and UsedColors[Tint] do Inc(Tint);
      end;
      if Tint <= High(UsedColors) then
      begin
        Updated[I].ColorIndex := Tint;
        UsedColors[Tint] := true;
      end;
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
  // Only adapt invalid future Random challenges. Keep compatible plans,
  // including their announced targets, and all manual choices intact.
  SingingCapacity(Teams, MaxVoices, CanPass);
  for I := CurRound + 1 to High(Rounds) do
    with Rounds[I].ConfiguredPlan do
      if Rounds[I].RandomChallenge and
         ((PassMic and (not CanPass or not HasSingingInputs(Teams, 1))) or
          ((Voices > 1) and ((Voices > MaxVoices) or not HasSingingInputs(Teams, Voices)))) then
        PlanSingingRound(I, Teams, true);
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
  if Assigned(FTicTacToe) then Exit(FTicTacToe.Finished);
  if Assigned(FChampionship) then Exit(FChampionship.TournamentFinish);
  Result := (bPartyStarted and (CurRound = -1));
end;

procedure TPartyGame.CallBeforeSongSelect;
begin
  if IsPrivateQuiz then
  begin
    LockRoundRoster;
    Display.FadeTo(@ScreenPartyQuiz);
  end
  else Display.FadeTo(@ScreenSong);
end;

procedure TPartyGame.CallAfterSongSelect;
begin
  ScreenSong.StartSong;
end;

procedure TPartyGame.StartLegacyRule(Mode: integer);
var
  LineEnds: TPartyRoundScores;
  Count, Index, ChartEndBeat, Threshold: integer;
  Rule: TPartyLegacyRule;
begin
  FLegacyRule := Default(TPartyLegacyState);
  Rule := Modes[Mode].LegacyRule;
  if Rule = plrNone then Exit;
  Threshold := 0;
  if Length(Modes[Mode].Options) > 0 then Threshold := Modes[Mode].Options[0].DefaultValue;
  if Length(Rounds[CurRound].Options) > 0 then Threshold := Rounds[CurRound].Options[0];
  ChartEndBeat := 0;
  if Assigned(CurrentSong) and
     (Length(CurrentSong.Tracks) > 0) then
  begin
    Count := 0;
    if Rule = plrMissedLines then SetLength(LineEnds, Length(CurrentSong.Tracks[0].Lines));
    for Index := 0 to High(CurrentSong.Tracks[0].Lines) do
      with CurrentSong.Tracks[0].Lines[Index] do
      begin
        if Length(Notes) = 0 then Continue;
        ChartEndBeat := Notes[High(Notes)].StartBeat + Notes[High(Notes)].Duration;
        if (Rule = plrMissedLines) and (ScoreValue > 0) then
        begin
          LineEnds[Count] := ChartEndBeat;
          Inc(Count);
        end;
      end;
    SetLength(LineEnds, Count);
  end;
  FLegacyRule.Start(Rule, Threshold, Length(Player), LineEnds, ChartEndBeat);
end;

procedure TPartyGame.AdvanceLegacyRule;
var
  Scores: TPartyRoundScores;
  Ratings: array of double;
  Lane: integer;
begin
  if FLegacyRule.Rule = plrNone then Exit;
  if FLegacyRule.Rule = plrHoldRating then
  begin
    SetLength(Ratings, Length(Player));
    for Lane := 0 to High(Player) do Ratings[Lane] := ScreenSing.Scores.Players[Lane].RBPos;
  end
  else if FLegacyRule.Rule = plrMissedLines then
  begin
    SetLength(Scores, Length(Player));
    for Lane := 0 to High(Player) do Scores[Lane] := Player[Lane].ScoreTotalInt;
  end;
  FLegacyRule.Advance(LyricsState.MidBeat, Scores, Ratings);
  if FLegacyRule.Reached then ScreenSing.EndSong;
end;

procedure TPartyGame.DrawLegacyRule;
var
  Lane, Marker: integer;
  Layout: TScorePosition;
  X, Y: real;
  Caption: UTF8String;
begin
  if (ActiveMode < 0) or not (FLegacyRule.Rule in [plrMissedLines, plrHoldRating]) then Exit;
  for Lane := 0 to High(Player) do
  begin
    if not ScreenSing.Scores.PlayerIsOnCurrentScreen(Lane) then Continue;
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
var Mode: integer;
begin
  Mode := ActiveMode;
  if Mode < 0 then Exit;
  StartLegacyRule(Mode);
  if Modes[Mode].ConfiguredKind <> cpkRandom then Exit;
  FConfiguredPlayback.SongLoaded(Rounds[CurRound].ConfiguredPlan);
  FConfiguredPresentation.SongLoaded;
end;

procedure TPartyGame.CallBeforeSing(Restart: boolean);
var
  Lane, Mode, Voices: integer;
begin
  Mode := ActiveMode;
  if Mode >= 0 then
  begin
    if Restart then StartLegacyRule(Mode);
    StartSingingRules;
    if Modes[Mode].ConfiguredKind = cpkRandom then
    begin
      FConfiguredHalfReached := false;
      FConfiguredSurvival.Start(Length(RoundTeams));
      if Restart then
      begin
        Rounds[CurRound].RankingSet := false;
        Rounds[CurRound].Ranking := nil;
        FConfiguredPlayback.Restart;
        FConfiguredPresentation.Restart;
      end
      else with Rounds[CurRound].ConfiguredPlan do FConfiguredPresentation.Start(Choir, Shared, PassMic);
    end;
  end;

  if bPartyGame and (CurRound >= 0) then
  begin
    Voices := TeamVoiceCount;
    PlayersPlay := Length(RoundTeams) * Voices;
    SetLength(Player, PlayersPlay);
    for Lane := 0 to PlayersPlay - 1 do
    begin
      Player[Lane].Name := TeamSingerName(Lane div Voices, Lane mod Voices);
      Player[Lane].Level := Ini.EffectiveLevel(Ini.Difficulty);
      Player[Lane].Track := TeamSingerTrack(Lane);
      ScreenSing.PlayerNames[Lane + 1] := Player[Lane].Name;
      ScreenSing.PlayerDuetNames[Lane + 1] := Player[Lane].Name;
    end;
  end;

  if ScreenSong.Mode = smPartyTournament then
  begin
    PlayersPlay := 2;
    SetLength(Player, PlayersPlay);
    for Lane := 0 to PlayersPlay - 1 do
    begin
      if Lane = 0 then Player[Lane].Name := Championship.Next.NamePlayer1
      else Player[Lane].Name := Championship.Next.NamePlayer2;
      Player[Lane].Level := Ini.EffectiveLevel(Ini.Difficulty);
      ScreenSing.PlayerNames[Lane + 1] := Player[Lane].Name;
      ScreenSing.PlayerDuetNames[Lane + 1] := Player[Lane].Name;
    end;
  end;

end;

function TPartyGame.ConfiguredScores(CheckTarget: boolean): TPartyRaceScores;
var
  Team, Lane, Voices: integer;
  Adjusted: TPartyRaceScores;
begin
  Result := nil;
  Voices := TeamVoiceCount;
  if (Voices < 1) or (Length(Player) <> Length(RoundTeams) * Voices) then Exit;
  SetLength(Result, Length(RoundTeams));
  with Rounds[CurRound].SingingRules do
    if Handicap then
    begin
      for Team := 0 to High(Result) do Result[Team] := Points[Team] div (10 * Voices);
      while Length(Pending) > 0 do
      begin
        Result := ApplyRaceCheckpoint(Rounds[CurRound].SingingRules, Voices, FConfiguredSurvival.Eliminated);
        if CheckTarget and (Target < PartyRaceFull) then
        begin
          Adjusted := Copy(Result);
          FConfiguredPresentation.ModifyScores(Adjusted);
          if PartyRaceTargetReached(Adjusted, Target) then Exit(Adjusted);
        end;
      end;
    end
    else
      for Team := 0 to High(Result) do
      begin
        for Lane := Team * Voices to (Team + 1) * Voices - 1 do
          Inc(Result[Team], Player[Lane].ScoreTotalInt);
        Result[Team] := Result[Team] div Voices;
      end;
  FConfiguredPresentation.ModifyScores(Result);
end;

procedure TPartyGame.CheckConfiguredHold;
var
  Lane, Beat: integer;
  Threshold, Rating: double;
  Failed: array of boolean;
  Scores: TPartyRaceScores;
begin
  if (FConfiguredPlayback.FirstScoredBeat >= FConfiguredPlayback.LastScoredBeat) or
     (Length(Player) <> Length(RoundTeams)) then Exit;
  Beat := FConfiguredPlayback.LastScoredBeat;
  for Lane := 0 to High(Player) do
    if FConfiguredSurvival.Eliminated[Lane] = 0 then
    begin
      if not Player[Lane].DetectionReady or (Player[Lane].EvaluatedNotePotential <= 0) then Exit;
      Beat := Min(Beat, Player[Lane].DetectionBeat);
    end;
  if (Beat < FConfiguredPlayback.FirstScoredBeat) or (Beat <= FConfiguredSurvival.LastBeat) then Exit;
  FConfiguredSurvival.LastBeat := Beat;
  FConfiguredSurvival.Evaluated := true;
  SetLength(Failed, Length(Player));
  Threshold := ConfiguredHoldThreshold(Beat, FConfiguredPlayback.FirstScoredBeat,
    FConfiguredPlayback.LastScoredBeat);
  for Lane := 0 to High(Player) do
    if FConfiguredSurvival.Eliminated[Lane] = 0 then
    begin
      Rating := EnsureRange((Player[Lane].Score + Player[Lane].ScoreGolden) /
        Player[Lane].EvaluatedNotePotential, 0, 1);
      if Rating > 1 - 1e-10 then Rating := 1;
      Failed[Lane] := Rating + 1e-12 < Threshold;
    end;
  Scores := ConfiguredScores(false);
  if Length(Scores) = Length(Failed) then FConfiguredSurvival.Eliminate(Failed, Scores);
end;

procedure TPartyGame.UpdateConfiguredRound(Finishing: boolean);
var
  Scores, Presented: TPartyRaceScores;
  Team: integer;
  ShouldRank: boolean;
  Lane: integer;
  Hidden: cardinal;
  Visible, Changed: boolean;
begin
  if Rounds[CurRound].RankingSet then Exit;
  if not Finishing then
  begin
    FConfiguredPlayback.UpdateEffects;
    FConfiguredPresentation.Update;
  end;
  with Rounds[CurRound].ConfiguredPlan do
  begin
    if not Finishing and (Survival = csHold) then CheckConfiguredHold;
    Scores := ConfiguredScores(Survival = csNone);
    if Length(Scores) = 0 then Exit;
    Presented := Copy(Scores);
    if Survival <> csNone then
      for Team := 0 to High(Presented) do
        if FConfiguredSurvival.Eliminated[Team] > 0 then Presented[Team] := FConfiguredSurvival.Frozen[Team];
    if not Finishing and (BlindLead > 0) then
    begin
      Hidden := BlindLeadHiddenMask(Presented, BlindLead);
      Changed := false;
      for Lane := 0 to High(Player) do
      begin
        Visible := Hidden and (cardinal(1) shl (Lane div TeamVoiceCount)) = 0;
        if ScreenSing.Settings.NotesVisible[Lane] = Visible then Continue;
        ScreenSing.Settings.NotesVisible[Lane] := Visible;
        Changed := true;
      end;
      if Changed then ScreenSing.ApplySettings;
    end;
    FConfiguredPresentation.Publish(Presented, FConfiguredSurvival.Eliminated);
    if Survival = csNone then
      ShouldRank := Finishing or FConfiguredHalfReached or PartyRaceTargetReached(Scores, Target)
    else
      // A solo survival round runs until elimination or the song ends.
      ShouldRank := Finishing or FConfiguredHalfReached or
        (FConfiguredSurvival.Active <= Ord(Length(Scores) > 1));
    if not ShouldRank then Exit;
    if (Handicap and not Rounds[CurRound].SingingRules.Evaluated) or
       ((Survival <> csNone) and not FConfiguredSurvival.Evaluated) then
    begin
      if Finishing then VoidRound;
      Exit;
    end;
    if Survival = csNone then SetRanking(RankPartyRace(Scores, Target, false))
    else SetRanking(FConfiguredSurvival.Ranking(Scores));
  end;
  FConfiguredPlayback.ClearEffects;
  if not Finishing then
  begin
    FConfiguredPresentation.ClearSingingCues;
    if not ScreenSing.PerformanceComplete then ScreenSing.EndSong;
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
  if Modes[Mode].ConfiguredKind = cpkRandom then UpdateConfiguredRound(false)
  else if Rounds[CurRound].SingingRules.Target > 0 then UpdateNativeRace;
end;

function TPartyGame.HighscorePolicy: integer;
begin
  if FHostedHighscorePolicy >= 0 then Exit(FHostedHighscorePolicy);
  if Assigned(Ini) then Exit(Ini.PartyHighscores);
  Result := 0;
end;

procedure TPartyGame.SetHostedHighscorePolicy(Individual: integer);
begin
  if (Individual >= 0) and (Individual <= PartyHighscoreAsk) then FHostedHighscorePolicy := Individual;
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
    ((HighscorePolicy in [2, PartyHighscoreAsk]) or SameText(Modes[Mode].Name, 'Duel') or
      Modes[Mode].PersonalPerformance);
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

procedure TPartyGame.CancelQuizRound(RoundId: integer);
begin
  if (RoundId = CurRound) and IsPrivateQuiz and not Rounds[CurRound].AlreadyPlayed then
    FRoundRosterLocked := false;
end;

procedure TPartyGame.CancelSingStart;
begin
  if (ActiveMode >= 0) and not IsPrivateQuiz and not Rounds[CurRound].AlreadyPlayed then
    FRoundRosterLocked := false;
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

function TPartyGame.FreezeChoirRoster: TPartyChoirPhones;
var
  Value: integer;
begin
  Result := nil;
  if CurrentModeOption('choir', Value) and (Value = 2) then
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
  Decision: TPreparedPitch;
  Active: boolean;
  TeamIndex, MemberIndex, Singer, Count, SingingSlots, MicSlotLimit: integer;
  NowUs: Int64;
  Samples: array[0..4095] of SmallInt;
  Gate: LongInt;
begin
  Result := nil;
  if not PartyScoredChoirSupported or (ActiveMode < 0) or not Assigned(RemoteBridgeIPC) or
     not RemoteBridgeIPC.PartyMicOwners(Owners) then Exit;
  SingingSlots := Length(RoundTeams) * TeamVoiceCount;
  MicSlotLimit := RemoteBridgeIPC.PhoneMicSlotLimit;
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
           (Owner.Slot > SingingSlots) and (Owner.Slot <= MicSlotLimit) and
           (RemoteInputProcessor.AssignedPlayerId(Owner.Slot - 1) = Owner.PlayerId) then
        begin
          if RequireRecentAudio and not RemoteBridgeIPC.RecentPitch(Owner.Slot - 1, Owner.PlayerId, Decision)
            and not PhoneAudio.ReadCaptureWindow(Owner.Slot - 1,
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
  // Audience Choice still needs the performing IDs after the round is committed.
  if not bPartyGame or (CurRound < 0) or (CurRound > High(Rounds)) or (Slot < 0) then Exit;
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

function TPartyGame.IsLegacyTeamDuel: boolean;
var
  Mode: integer;
begin
  Mode := ActiveMode;
  Result := bPartyGame and (Mode >= 0) and
    SameText(Modes[Mode].Name, 'teamduel');
end;

function TPartyGame.IsPassMicRound: boolean;
var
  Mode, Value, SongCount, ClipSeconds: integer;
begin
  Mode := ActiveMode;
  Result := bPartyGame and (Mode >= 0) and
    (IsLegacyTeamDuel or PassMedleyOptions(SongCount, ClipSeconds) or
     (CurrentModeOption('pass_mic', Value) and (Value = 1)));
end;

function TPartyGame.PassMicRoster(Team: integer): UCommon.TUTF8StringDynArray;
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
  if not CurrentModeOption('pass_medley', Kind) then Exit(false);
  if Kind = 3 then Kind := Rounds[CurRound].ConfiguredPlan.Medley;
  if Kind = 0 then Exit(false);
  if not CurrentModeOption('medley_songs', SongCount) then Exit(false);
  if Kind = 2 then
    if not CurrentModeOption('micro_seconds', ClipSeconds) then Exit(false);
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

function TPartyGame.SetTeamVoices(Voices: integer): boolean;
var
  Mode: integer;
begin
  Mode := ActiveMode;
  Result := FPreparingRound and (Mode >= 0) and
    (Voices >= 1) and (Voices <= SupportedSongVoices);
  if Result then
  begin
    Rounds[CurRound].VoiceCount := Voices;
    Result := TeamInputsReady;
  end;
end;

function TPartyGame.SetSharedLines: boolean;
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
  if not FPreparingRound or (Mode < 0) or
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

function TPartyGame.ConfigureSingingRules(Voices, Cues, Target: integer; Handicap, LegacyRanking: boolean): boolean;
var
  Mode: integer;
begin
  Mode := ActiveMode;
  Result := FPreparingRound and (Mode >= 0) and
    (Voices >= 1) and (Voices <= SupportedSongVoices) and (Cues in [0..3]) and
    (Target >= 0) and (Target <= PartyRaceFull) and ((Target > 0) or not Handicap);
  if not Result then Exit;
  SetTeamVoices(Voices);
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
    else VoidRound;
  end;
end;

function TPartyGame.TeamRosterBlockReason: UTF8String;
var
  Team, Voice, Slot, MicSlotLimit: integer;
  HasHandoff: boolean;
begin
  Result := '';
  if not RequiresTeamInputPreflight then Exit;
  if IsPassMicRound and (TeamVoiceCount <> 1) then Exit('PARTY_PASS_MIC_ONE_VOICE');
  if Length(RoundTeams) * TeamVoiceCount > UIni.IMaxPlayerCount then Exit('PARTY_TEAM_VOICE_CAPACITY_UNAVAILABLE');
  MicSlotLimit := RemoteBridgeIPC.PhoneMicSlotLimit;
  for Team := 0 to High(RoundTeams) do
    for Voice := 0 to TeamVoiceCount - 1 do
    begin
      if TeamSingerName(Team, Voice) = '' then Exit('PARTY_TEAM_VOICE_ROSTER_UNAVAILABLE');
      Slot := Team * TeamVoiceCount + Voice;
      if (Slot >= MicSlotLimit) and (TeamSingerPhoneId(Slot) <> '') then
        Exit('PARTY_ROSTER_PHONE_LANE_UNAVAILABLE');
    end;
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
  if not PlanPartyMicHandoff(Desired, Enrolled, Room, Reserved, Assignments,
    RemoteBridgeIPC.PhoneMicSlotLimit) then Exit;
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

function TPartyGame.OfferRegularRound(Apply: boolean; FromUnavailableQuiz: boolean): boolean;
var
  I: integer;
begin
  Result := false;
  if (ActiveMode < 0) or (FRoundRosterLocked and not (FromUnavailableQuiz and IsPrivateQuiz)) or
     SameText(Modes[ActiveMode].Name, 'Duel') then Exit;
  for I := 0 to High(Modes) do
    if SameText(Modes[I].Name, 'Duel') and ModePlayable(I) then
    begin
      if Apply then
      begin
        // Keep the scheduled singers, prior standings and all later rounds.
        FRoundRosterLocked := false;
        Rounds[CurRound].Mode := I;
        Rounds[CurRound].Options := ResolvePartyOptions(Modes[I].Options, nil);
        Rounds[CurRound].VoiceCount := 1;
        Rounds[CurRound].SharedLines := false;
        Rounds[CurRound].SingingRules := Default(TPartyRace);
        Rounds[CurRound].LineCheckpointEnabled := false;
        PrepareCurrentRound;
        RefreshMicHandoff;
      end;
      Exit(true);
    end;
end;

function TPartyGame.RoundBlockReason: UTF8String;
var
  Team, Voice, Index, Slot, ChoirOption, Option: integer;
  HasParticipant, HandoffReady: boolean;
  function EveryTeamRepresented(const Phones: TPartyChoirPhones): boolean;
  var
    Phone: TPartyChoirPhone;
    TeamIndex: integer;
    Represented: boolean;
  begin
    for TeamIndex := 0 to High(RoundTeams) do
    begin
      Represented := false;
      for Phone in Phones do
        if Phone.Team = TeamIndex + 1 then Represented := true;
      if not Represented then Exit(false);
    end;
    Result := true;
  end;
begin
  Result := '';
  if ActiveMode < 0 then Exit;
  Result := Rounds[CurRound].UnavailableReason;
  if (Result = '') and not IsPrivateQuiz then Result := TeamRosterBlockReason;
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
  if CurrentModeOption('choir', ChoirOption) and
     (ChoirOption = 2) then
  begin
    if not EveryTeamRepresented(ChoirPhones(true)) then
    begin
      // A connected phone can resume capture. Let the host retry without
      // permanently changing the challenge because of one missing window.
      if not Rounds[CurRound].RandomChallenge or EveryTeamRepresented(ChoirPhones(false)) then
        Exit('PARTY_CHOIR_INPUTS_UNAVAILABLE');
      // The only phone singer may now be leading or disconnected. Keep
      // the announced race and remove just the optional Choir challenge.
      with Rounds[CurRound] do
      begin
        for Option := 0 to High(Modes[Mode].Options) do
          if Modes[Mode].Options[Option].Key = 'choir' then Options[Option] := 0;
        ConfiguredPlan.Choir := false;
        Instruction := ConfiguredPartyInstruction(ConfiguredPlan, false);
      end;
      Exit;
    end;
  end;
end;

procedure TPartyGame.CallAfterSing(FromTeamResults: boolean);
var
  ShowHighscores: boolean;
  Outcome: TPartyRoundOutcome;
begin
  ShowHighscores := bPartyGame and not FromTeamResults and (AudienceRoundKind <> pakVote) and
    ScreenSing.LocalHighscoresAllowed;
  if bPartyStarted and (CurRound >= 0) and (CurRound <= High(Rounds)) then
    CompleteSingingRound;

  if bPartyGame then
  begin
    if ShowHighscores then
    begin
      DataBase.ReadScore(CurrentSong);
      ShowHighscores := Length(CurrentSong.Score[Ini.EffectiveLevel(Ini.Difficulty)]) > 0;
    end;
    // Choose before fading: redirecting from an empty highscore OnShow can
    // bypass initialization of the replacement Party results screen.
    if ShowHighscores then Display.FadeTo(@ScreenHighScores)
    else Display.FadeTo(@ScreenPartyScore);
  end
  else if ScreenSong.Mode = smPartyTournament then
  begin
    Outcome := proVoid;
    if ScreenSing.PerformanceComplete then Outcome := proCompleted;
    Championship.RecordRound(MakePartyRoundResult(0, prkSinging,
      [Player[0].ScoreTotalInt, Player[1].ScoreTotalInt], nil, Outcome));
    Display.FadeTo(@ScreenPartyTournamentWin);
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

function TPartyGame.BestWinStreak(const TeamId: UTF8String): integer;
var
  I, Streak, Winner, FirstPlaces: integer;
  Entry: TParty_TeamRanking;
begin
  Result := 0;
  if TeamId = '' then Exit;
  Streak := 0;
  for I := 0 to High(Rounds) do
  begin
    if Rounds[I].CommittedResult.Outcome <> proCompleted then Continue;
    // Rankings use the slots from that round. Teams can move or be replaced.
    Winner := -1;
    FirstPlaces := 0;
    for Entry in Rounds[I].CommittedResult.Ranking do
      if Entry.Rank = PR_First then
      begin
        Inc(FirstPlaces);
        Winner := Entry.Team;
      end;
    if (FirstPlaces = 1) and (Length(Rounds[I].CommittedResult.Ranking) > 1) and
       (Winner >= 0) and (Winner < Length(Rounds[I].Teams)) and
       (Rounds[I].Teams[Winner].FormationId = TeamId) then
    begin
      Inc(Streak);
      if Streak > Result then Result := Streak;
    end
    else
      Streak := 0;
  end;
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

end.
