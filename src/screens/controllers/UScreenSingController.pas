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
 *}



unit UScreenSingController;

interface

{$IFDEF FPC}
  {$MODE Delphi}
{$ENDIF}

{$I switches.inc}

uses
  UDisplayRoles,
  UVoiceParts,
  UPlayerLayout,
  UVoiceAssignments,
  UAvatars,
  UCommon,
  UFiles,
  UGraphicClasses,
  UIni,
  ULyrics,
  UMenu,
  UMusic,
  UPartyTeamOutcome,
  UPartyAudience,
  UPartyCheer,
  UPartyLineCheckpoints,
  UPartyMicHandoff,
  UPartyHandoffPresenter,
  UPartyTempo,
  UPath,
  URenderer,
  UScreenSingView,
  USingScores,
  USkins,
  USong,
  USongs,
  UThemes,
  UTime,
  UShortcutKeys,
  sdl2,
  SysUtils,
  UText;

type
  TLyricsSyncSource = class(TSyncSource)
    function GetClock(): real; override;
  end;

  TMusicSyncSource = class(TSyncSource)
    function GetClock(): real; override;
  end;

  TTimebarMode = (
    tbmCurrent,   // current song position
    tbmRemaining, // remaining time
    tbmTotal      // total time
  );

  TPracticeLoop = record
    HasStart, HasEnd: boolean;
    StartTime, EndTime: real;
    procedure SelectPoint(Position: real);
    function ReachedEnd(Position: real; Finished: boolean): boolean;
  end;

type
  TScreenSingController = class(TMenu)
  private
    StartNote:              TPos;
    fCountIn: boolean;
    PlaybackSeeked: boolean;
    fStartTime, fFirstNote, FLoadedAudioEnd: real;
    fScoringSeekStartBeat: integer;
    PartyLineCheckpoints: TPartyLineCheckpoints;
    FHidePerformanceLyrics, FHidePerformanceNotes: boolean;
    FRemoteLyricsVisible: boolean;
    FHiddenLyricLines: TLyricLineMask;
    FPlaybackRevision, FSongRevision: cardinal;
    FWaitForResumedFrame: boolean;
    FPartyMedleyComplete, FPartyMedleyFailed: boolean;
    FPartyReachedChartEnd: boolean;
    FCalibrating, FWaitingForVocals: boolean;
    FPartyHighscoreDecision, FPartyHighscoreAllowed: boolean;
    FPartyIndividualSaveRound: integer;
    FPartySpeedRound, FPartySpeedHighscores: boolean;
    FKeyTrack: TLines;
    FOriginalPhrase: TLine;
    FKeyLine: integer;
    FPlaybackMedleySong: TSong;
    FOriginalMedley: TMedley;
    FPerformanceMessageVisible: boolean;
    FPerformanceMessageEnd, FPerformanceMessageDuration: double;
    FPartyHandoff: TPartyHandoffPresenter;
    Audience: TSongAudience;
    procedure CancelMicCheck;
    procedure RestoreMedleyRange;

    procedure StartReplayTake;
    procedure SubmitRapLine(const Line: TLine);
    procedure UpdateReplayClock;
    procedure SeekTo(Position: real; DisqualifyScore: boolean = true;
      KeepScoreFeedback: boolean = false);
    procedure SeekByPlayer(Position, PreviousPosition: real);
    procedure SyncBackgroundVideo;
    procedure RepeatPracticePhrase;
    procedure LoadNextSong();
    procedure SongError();
    procedure ResetLinesAndLyrics();
    procedure RestoreKey;
    function FindKeyLine(var First, Last: real): integer;
    procedure ClearLyricEngines();
    procedure CalculateStartTime;
    procedure SaveLocalScores;
    procedure AnnounceRemoteSongStarted;
    procedure AnnounceRemoteSongPaused;
    procedure AnnounceRemoteSongResumed;
    procedure AnnounceRemoteSongEnded;
    procedure AnnounceRemoteSongPosition(const Reason: UTF8String);
    function ShowsRemoteLyrics: boolean;
    procedure SendRemoteLyrics;
    procedure SendRemoteScoreSheet;
    procedure SendRemoteScoreSnapshot(Force: boolean);
    function RemoteMediaStartUs: int64;
    function RemoteSongDurationUs: int64;
    procedure ResumeAfterScoringTail;
  protected
    procedure ResumeVideoAt(Position: real);
    function HasPendingDelayedScoring(EndBeat: integer;
      WaitForBeatMidpoint: boolean = false): boolean;
  public
    PracticeLoop: TPracticeLoop;
    ScoringTailActive: boolean;
    ScoringTailEndBeat: integer;
    CheckPlayerConfigOnNextSong: boolean;
    Paused:     boolean; //pause Mod
    NumEmptySentences: array of integer;
    // views
    fShowVisualization: boolean;
    fShowBackground: boolean;

    fCurrentVideo: IVideo;
    fVideoClip:    IVideo;
    fLyricsSync: TLyricsSyncSource;
    fMusicSync: TMusicSyncSource;
    fTimebarMode: TTimebarMode;

    PlayMidi: boolean;

    removeVoice: boolean;
    fShowWebcam: boolean;

    // TODO: delete this?
    Act_MD5Song: string;

    MedleyStart, MedleyEnd: real;

    Lyrics: TLyricEngine;
    VoiceLyrics: array of TLyricEngine;
    DisplayedVoices: array of integer;
    DisplayedVoiceBanks: array of integer;
    VoiceBankCounts: array[0..1] of integer;

    // score manager:
    Scores: TSingScores;
    TeamOutcome: TPartyTeamOutcome;

    //the song was sung to the end
    SungToEnd: boolean;

    // Performance display settings
    Settings: record
      Finish: Boolean; //< if true, screen will finish on next draw

      OscilloscopeVisible: Boolean; //< shows or hides oscilloscope
      LyricsVisible:       Boolean; //< shows or hides lyrics
      NotesVisible:        array [0..IMaxPlayerCount-1] of Boolean; //< if NotesVisible[playerIndex] is set the notes for the specified player are visible. By default all players notes are visible
      FeedbackVisible:     Boolean; //< rating popups and performance feedback
      ScoresVisible:       Boolean; //< shows or hides scores
      AvatarsVisible:      Boolean; //< shows or hides avatars
      TimeBarVisible:      Boolean; //< shows or hides timebar
      InputVisible:        Boolean; //< shows or hides input (sung notes)

    end;

    // MIDI
    ChannelOff  : integer;

    MidiFadeIn: boolean;
    MidiFadeOut: boolean;
    FadeTime: cardinal;

    InfoMessageBG: cardinal;
    InfoMessageText: cardinal;

    MessageTime: cardinal;
    MessageTimeFade: cardinal;

    TextMedleyFadeOut: boolean;
    TextMedleyFadeTime: cardinal;

    // names
    PlayerNames: array [1..IMaxPlayerCount] of UTF8String;
    PlayerDuetNames:array [1..IMaxPlayerCount] of UTF8String;

    Tex_Background: TTexture;
    Tex_BackgroundAspectRatio: single;
    // controls both background image and video
    BackgroundAspectCorrection: TAspectCorrection;
    PictureAspectCorrection: TAspectCorrection;
    FadeOut: boolean;

    procedure SendAudienceCue(const Phase, Caption: UTF8String; OnlyTeam: integer);
    procedure SetPerformanceEffects(HideLyrics, HideNotes, MuteMusic, MuteVocals: boolean);
    property PerformanceNotesHidden: boolean read FHidePerformanceNotes;
    function ShowsLyrics: boolean;
    function ShowsNotes(PlayerIndex: integer): boolean;
    procedure SetHiddenLyricLines(const Lines: TLyricLineMask);
    property PlaybackRevision: cardinal read FPlaybackRevision;
    function AudienceCaption: UTF8String;
    property PerformanceMessageVisible: boolean read FPerformanceMessageVisible;
    procedure SetPerformanceMessage(const Caption: UTF8String; WarningEnd: double = 0;
      WarningDuration: double = 0);
    function PerformanceMessageProgress: double;
    function PassMicTiming(Position: double): TPartyHandoffState;
    property SongRevision: cardinal read FSongRevision;
    property ScoringSeekStartBeat: integer read fScoringSeekStartBeat;
    function LastPracticeBeat: integer;
    function LocalHighscoresAllowed: boolean;
    function IndividualSavePending: boolean;
    procedure DecideIndividualSave(Allowed: boolean);
    function PartyTempoCaption: UTF8String;
    function PartySpeedHighscoresAllowed: boolean;
    procedure ClearSettings;
    procedure UpdatePlayerVisibility;
    procedure AllNotesVisible(visible: boolean);
    procedure ApplySettings; //< applies changes of settings record
    procedure EndSong;

    function UsesSelectedLocalRoster: boolean;
    procedure RefreshInputRoster(NewCount: integer);
    constructor Create; override;
    destructor Destroy; override;
    procedure OnShow; override;
    procedure OnShowFinish; override;
    procedure StartLoadedSong;
    procedure OnHide; override;
    function Draw: boolean; override;

    function ParseInput(PressedKey: cardinal; CharCode: UCS4Char;
      PressedDown: boolean; Repeated: boolean = false): boolean; override;

    function ParseMouse(MouseButton: integer; BtnDown: boolean; MouseX, MouseY: integer): boolean; override;

    function FinishedMusic: boolean;
    function PerformanceComplete: boolean;
    function PartySingingRoundComplete: boolean;
    procedure DispatchPartyLines(AtSongEnd: boolean = false);
    function ContinueDelayedScoring: boolean;

    procedure AutoSendScore;
    procedure AutoSaveScore;

    procedure Finish; virtual;
    procedure Pause; // toggle pause
    procedure UpdateMedleyStats(medley_end: boolean);
    procedure OnSentenceEnd(Track: integer; SentenceIndex: cardinal; OnlyPlayer: integer = -1; ShowEffects: boolean = true);     // for linebonus + singbar
    procedure ClearVoiceLyrics;
    procedure ConfigureVoiceLyrics;
    procedure LayoutVoiceLyrics(AllVoices: boolean = false);
    procedure DrawDisplayRole(Role: TDisplayRole);
    procedure DrawCurrentVideo;
    procedure PositionVoiceLyrics(DisplayIndex: integer);
    procedure OnSentenceChange(Track: integer; SentenceIndex: cardinal);  // for golden notes
    property CountIn: boolean read fCountIn write fCountIn;
    class procedure PrepareInstrumental(Song: TSong); static;
    property WaitingForVocals: boolean read FWaitingForVocals;
    property FirstNote: real read fFirstNote;
  end;

var screenSingViewRef: TScreenSingView;
    TotalTime:              real;

const
  ID='ID_022';   //for help system

implementation

uses
  UJoystick,
  UCommandLine,
  UContinuousPlayback,
  UDatabase,
  UScreenScore,
  UDisplay,
  UDLLManager,
  UDraw,
  UGraphic,
  UHelp,
  ULanguage,
  ULog,
  UNote,
  URecord,
  UReplayPCM, UWordSyncText, UVocalWorker,
  UResultReplay,
  URemoteBridgeIPC,
  URemoteRelayProtocol,
  UAudioCalibrationSessions,
  UInputSource,
  UParty,
  UPathUtils,
  UUnicodeUtils,
  UWebcam,
  UWebSDK,
  Classes,
  fpjson,
  Math;

const
  MINIMUM_START_TIME = 3;

var
  RemoteSongSeq: integer = 0;
  LastRemoteScoreSnapshotTick: cardinal = 0;

const
  REMOTE_SCORE_SNAPSHOT_MS = 500;

// method for input parsing. if false is returned, getnextwindow
// should be checked to know the next window to load;

function TScreenSingController.ParseInput(PressedKey: Cardinal; CharCode: UCS4Char;
  PressedDown: boolean; Repeated: boolean = false): boolean;
var
  SDL_ModState: word;
  ResumeAfterHelp: boolean;
  VoiceIndex: integer;
  IntroPosition, SeekStart, PlaybackPosition: real;
begin
  Result := true;
  if FWaitingForVocals then
  begin
    if PressedDown and (PressedKey = SDLK_ESCAPE) then
    begin
      FWaitingForVocals := false;
      CancelMicCheck;
    end;
    Exit;
  end;
  if FCalibrating then
  begin
    if PressedDown and not Repeated then
      case PressedKey of
        SDLK_ESCAPE: CancelMicCheck;
        SDLK_SPACE:
          begin
            ScreenName.CloseDelayMeasurement;
            AudioInputProcessor.SkipMicDelays(PlayersPlay);
            FCalibrating := false;
            StartLoadedSong;
          end;
        SDLK_RETURN, SDLK_KP_ENTER:
          if ScreenName.ConfirmRequiredDelays then
          begin
            FCalibrating := false;
            StartLoadedSong;
          end;
      end;
    Exit;
  end;
  if ScreenContinuousPlayback.HandlePlaybackKey(PressedKey, PressedDown, Repeated) then Exit;
  if (PressedDown) then
  begin // key down

    SDL_ModState := ShortcutModState and (KMOD_LSHIFT + KMOD_RSHIFT
    + KMOD_LCTRL + KMOD_RCTRL + KMOD_LALT  + KMOD_RALT);

    // Controller X uses a non-printing key. A keyboard refresh must not reset scores.
    if ControllerKeyInput and (PressedKey = SDLK_AC_REFRESH) then PressedKey := SDLK_R;

    // check normal keys
    case PressedKey of
      SDLK_Q:
      begin
        // when not ask before exit then finish now
        if (Ini.AskbeforeDel <> 1) then
          Finish
        // else just pause and let the popup make the work
        else if not Paused then
          Pause;

        Result := false;
        Exit;
      end;

      // restart song
      SDLK_R:
      begin
        if ScreenSong.Mode = smMedley then Exit;
        // R explicitly starts a fresh attempt; timeline seeking preserves scores.
        for VoiceIndex := 0 to High(Player) do Player[VoiceIndex].ResetScores;
        SeekTo(fStartTime);
        PlaybackSeeked := false;
        SungToEnd := false;
        StartReplayTake;
        PartyLineCheckpoints.Reset;
        if Party.HasSingingRules then
        begin
          ClearSettings;
          Party.CallBeforeSing(true);
        end;
        AnnounceRemoteSongStarted;

        Exit;
      end;

      // show visualization
      SDLK_V:
      begin
        if fShowWebcam then
        begin
          Webcam.Release;
          fShowWebCam:=false;
        end;
        if ((fShowBackground = true) and (Ini.VideoEnabled = 1) and CurrentSong.Video.IsSet())
                             or (fShowVisualization and not CurrentSong.Background.IsSet()) then //switch to video
        begin
          Log.LogStatus('decided to switch to video', 'UScreenSing.ParseInput');
          fShowBackground := false;
          fCurrentVideo := nil;
          fShowVisualization := false;
          fCurrentVideo := fVideoClip;
          if (Assigned(fCurrentVideo)) then
          begin
            fCurrentVideo.SetAspectCorrection(BackgroundAspectCorrection);
            SyncBackgroundVideo;
          end;
          Log.LogStatus('finished switching to video', 'UScreenSing.ParseInput');
        end
        else
        begin
          if fShowVisualization and CurrentSong.Background.IsSet() then
          begin //switch to Background only
            Log.LogStatus('decided to switch to background', 'UScreenSing.ParseInput');
            fShowBackground := true;
            fCurrentVideo := nil;
            fShowVisualization := false;
            Log.LogStatus('finished switching to background', 'UScreenSing.ParseInput');
          end
          else
          begin //Video is currently visible, change to visualization
            Log.LogStatus('decided to switch to visualization', 'UScreenSing.ParseInput');
            fShowVisualization := true;
            fCurrentVideo := Visualization.Open(PATH_NONE);
            fCurrentVideo.play;
            Log.LogStatus('finished switching to visualization', 'UScreenSing.ParseInput');
          end;
        end;
        Exit;
      end;

      // show Webcam
      SDLK_W:
      begin
        if (fShowWebCam = false) then
        begin
          Webcam.Restart;
          if (Webcam.Capture = nil) then
          begin
            fShowWebCam := false;
            ScreenPopupError.ShowPopup(Language.Translate('SING_OPTIONS_WEBCAM_NO_WEBCAM'))
          end
          else
            fShowWebCam := true;
        //  ChangeEffectLastTick := SDL_GetTicks;
        //  SelectsS[WebcamParamsSlide].Visible := true;
        //  LastTickFrame := SDL_GetTicks;
        end
        else
        begin
          Webcam.Release;
          fShowWebcam := false;
          SyncBackgroundVideo;
        end;

        Exit;
      end;

      // pause
      SDLK_P:
      begin
        Pause;
        Exit;
      end;

      // toggle time display: running time/remaining time/total time / SHIFT: show/hide time bar
      SDLK_T:
      begin
        if (SDL_ModState = KMOD_LSHIFT) then
        begin
          if Party.bPartyGame or not (ScreenSong.Mode in [smNormal, smMedley]) then
            Exit;

          ScreenSing.Settings.TimeBarVisible := not ScreenSing.Settings.TimeBarVisible;
          Exit;
        end
        else
        begin
          if (fTimebarMode = High(TTimebarMode)) then
            fTimebarMode := Low(TTimebarMode)
          else
            Inc(fTimebarMode);

          Ini.SingTimebarMode := Ord(fTimebarMode);
          Ini.SaveSingTimebarMode;
          Exit;
        end;
      end;

      // skip intro / SHIFT: show/hide score display
      SDLK_S:
      begin
        if (SDL_ModState = KMOD_LSHIFT) then
        begin
          if Party.bPartyGame or not (ScreenSong.Mode in [smNormal, smMedley]) then
            Exit;

          ScreenSing.Settings.ScoresVisible := not ScreenSing.Settings.ScoresVisible;
          Exit;
        end
        else
        begin
          if (not CurrentSong.isDuet and (GetTimeFromBeat(Lyrics.GetUpperLine().StartNote) - AudioPlayback.Position > 6)) then
          begin
            SeekTo(GetTimeFromBeat(Lyrics.GetUpperLine().StartNote) - 5, false);
          end
          else if CurrentSong.isDuet then
          begin
            IntroPosition := 1.0E20;
            for VoiceIndex := 0 to High(VoiceLyrics) do
              if VoiceLyrics[VoiceIndex].GetUpperLine <> nil then
                IntroPosition := Min(IntroPosition,
                  GetTimeFromBeat(VoiceLyrics[VoiceIndex].GetUpperLine.StartNote));
            if (IntroPosition < 1.0E20) and (IntroPosition - AudioPlayback.Position > 6) then
              SeekTo(IntroPosition - 5, false);
          end;
          Exit;
        end;
      end;

      // SHIFT: show/hide oscilloscope
      SDLK_O:
      begin
        if (SDL_ModState = KMOD_LSHIFT) then
        begin
          if Party.bPartyGame or not (ScreenSong.Mode in [smNormal, smMedley]) then
            Exit;

          ScreenSing.Settings.OscilloscopeVisible := not ScreenSing.Settings.OscilloscopeVisible;
          Exit;
        end;
      end;

      // SHIFT: show/hide notes
      SDLK_N:
      begin
        if (SDL_ModState = KMOD_LSHIFT) then
        begin
          if Party.bPartyGame or not (ScreenSong.Mode in [smNormal, smMedley]) then
            Exit;

          if (ScreenSing.Settings.NotesVisible[0]) then begin
            // if first player is currently visible, set all players to not visible
            AllNotesVisible(false);
          end else begin
            // else set all players to visible
            AllNotesVisible(true);
          end;
          Exit;
        end;
      end;

      // SHIFT: show/hide notes
      SDLK_L:
      begin
        if (SDL_ModState = KMOD_LSHIFT) then
        begin
          if Party.bPartyGame or not (ScreenSong.Mode in [smNormal, smMedley]) then
            Exit;

          ScreenSing.Settings.LyricsVisible := not ScreenSing.Settings.LyricsVisible;
          Exit;
        end;
      end;

      // SHIFT: show/hide avatars and player names
      SDLK_A:
      begin
        if (SDL_ModState = KMOD_LSHIFT) then
        begin
          if Party.bPartyGame or not (ScreenSong.Mode in [smNormal, smMedley]) then
            Exit;

          ScreenSing.Settings.AvatarsVisible := not ScreenSing.Settings.AvatarsVisible;
          Exit;
        end
        else
        begin
          if fShowBackground then
            PictureAspectCorrection := TAspectCorrection((Ord(PictureAspectCorrection)+1) mod (Ord(High(TAspectCorrection))+1))
          else
          begin
            BackgroundAspectCorrection := TAspectCorrection((Ord(BackgroundAspectCorrection)+1) mod (Ord(High(TAspectCorrection))+1));
            if Assigned(fCurrentVideo) then
              fCurrentVideo.SetAspectCorrection(BackgroundAspectCorrection);
          end;
        end;
      end;

      // SHIFT: show/hide microphone input/sung notes
      SDLK_I:
      begin
        if (SDL_ModState = KMOD_LSHIFT) then
        begin
          if Party.bPartyGame or not (ScreenSong.Mode in [smNormal, smMedley]) then
            Exit;

          ScreenSing.Settings.InputVisible := not ScreenSing.Settings.InputVisible;
          Exit;
        end;
      end;

      // SHIFT: show/hide (toggle) all display elements
      SDLK_H:
      begin
        if (SDL_ModState = KMOD_LSHIFT) then
        begin
          if Party.bPartyGame or not (ScreenSong.Mode in [smNormal, smMedley]) then
            Exit;

          if (ScreenSing.Settings.NotesVisible[0]) then begin
            // if first player is currently visible, set all players to not visible
            AllNotesVisible(false);
          end else begin
            // else set all players to visible
            AllNotesVisible(true);
          end;
          // synchronize show/hide of all other elements with NotesVisible
          ScreenSing.Settings.LyricsVisible       := (ScreenSing.Settings.NotesVisible[0]);
          ScreenSing.Settings.ScoresVisible       := (ScreenSing.Settings.NotesVisible[0]);
          ScreenSing.Settings.AvatarsVisible      := (ScreenSing.Settings.NotesVisible[0]);
          ScreenSing.Settings.TimeBarVisible      := (ScreenSing.Settings.NotesVisible[0]);
          ScreenSing.Settings.InputVisible        := (ScreenSing.Settings.NotesVisible[0]);
          ScreenSing.Settings.OscilloscopeVisible := (ScreenSing.Settings.NotesVisible[0]);
          Exit;
        end;
      end;
    end;

    // check special keys
    case PressedKey of
      SDLK_ESCAPE,
      SDLK_BACKSPACE:
      begin
        // record sound hack:
        //Sound[0].BufferLong
        if ScreenSong.Mode = smMedley then
        begin
          // Escape during the fade still abandons the whole Party round.
          if Party.bPartyGame then FPartyMedleyFailed := true
          else PlaylistMedley.NumMedleySongs := PlaylistMedley.CurrentMedleySong;
        end;

        Finish;
        FadeOut := true;
        AudioPlayback.PlaySound(SoundLib.Back);
      end;

      SDLK_SPACE:
      begin
        Pause;
      end;

      SDLK_K:
      begin
        AudioPlayback.ToggleKaraoke;
        SendRemoteScoreSnapshot(true);
      end;

      SDLK_RIGHT:
      begin
        if ((SDL_ModState and KMOD_LCTRL) <> 0) then
        begin
          SeekTo(Min(AudioPlayback.Position + 5.0, LyricsState.TotalTime));
        end;

      end;

      SDLK_LEFT:
      begin
        if SDL_ModState = KMOD_LCTRL then
        begin
          SeekStart := fStartTime;
          if ScreenSong.Mode = smMedley then
            SeekStart := MedleyStart;
          PlaybackPosition := AudioPlayback.Position;
          if PlaybackPosition > SeekStart then
            SeekByPlayer(Max(SeekStart, PlaybackPosition - 5.0), PlaybackPosition);
        end;
      end;

      SDLK_TAB:
      begin
        if IsVisualizationShortcut(SDL_ModState) then // change visualization preset
        begin
          if fShowVisualization then
            fCurrentVideo.Position := now; // move to a random position

          if (fShowWebcam) then
          begin
            if (Ini.WebCamEffect < 10) then
              Ini.WebCamEffect := Ini.WebCamEffect + 1
            else
              Ini.WebCamEffect := 0;
          end;
        end
        else // show help popup
        begin
          ResumeAfterHelp := not Paused;
          if ResumeAfterHelp then
            Pause;
          ScreenPopupHelp.ShowPopup(ResumeAfterHelp);
        end;
      end;
    end;
  end;
end;

procedure TPracticeLoop.SelectPoint(Position: real);
begin
  if HasEnd then
    Self := Default(TPracticeLoop)
  else if not HasStart then
  begin
    HasStart := true;
    StartTime := Position;
  end
  else if Position <> StartTime then
  begin
    HasEnd := true;
    EndTime := Max(StartTime, Position);
    StartTime := Min(StartTime, Position);
  end;
end;

function TPracticeLoop.ReachedEnd(Position: real; Finished: boolean): boolean;
begin
  Result := HasEnd and (Finished or (Position >= EndTime));
end;

function TScreenSingController.LastPracticeBeat: integer;
begin
  Result := High(integer);
  if PracticeLoop.HasEnd then
    Result := ScoringBeatAtOrAfter(PracticeLoop.EndTime) - 1;
end;

function TScreenSingController.ParseMouse(MouseButton: integer; BtnDown: boolean;
  MouseX, MouseY: integer): boolean;
var LocalX, LocalY, StartTime, EndTime, Position: real;
begin
  if FWaitingForVocals then Exit(true);
  if FCalibrating then
  begin
    if BtnDown and (MouseButton = SDL_BUTTON_LEFT) and (ScreenW > 0) and (ScreenH > 0) then
      ParseInput(ScreenName.DelayClick(MouseX * RenderW / ScreenW, MouseY * RenderH / ScreenH), 0, true);
    Exit(true);
  end;
  if (MouseButton = SDL_BUTTON_LEFT) and BtnDown and ShowFinish and
     not FadeOut and Settings.TimeBarVisible and (ScreenW > 0) then
  begin
    LocalX := MouseX * RenderW / ScreenW;
    LocalY := MouseY * RenderH / ScreenH;
    with Theme.Sing.StaticTimeProgress do
      if (W > 0) and (LocalX >= X) and (LocalX <= X + W) and
         (LocalY >= Y - 4) and (LocalY <= Y + H + 4) then
      begin
        StartTime := CurrentSong.Start;
        EndTime := LyricsState.TotalTime;
        if ScreenSong.Mode = smMedley then StartTime := MedleyStart;
        if EndTime > StartTime then
        begin
          Position := StartTime + (EndTime - StartTime) * (LocalX - X) / W;
          if ((ShortcutModState and KMOD_CTRL) <> 0) and
             (ScreenSong.Mode = smNormal) and not Party.bPartyGame then
          begin
            if AudioPlayback.Length > StartTime then
              PracticeLoop.SelectPoint(Min(Position, AudioPlayback.Length));
          end
          else
            SeekByPlayer(Position, AudioPlayback.Position);
        end;
        Exit(true);
      end;
  end;
  Result := inherited ParseMouse(MouseButton, BtnDown, MouseX, MouseY);
end;

procedure TScreenSingController.SyncBackgroundVideo;
begin
  // Visualization and camera views stop advancing the song video.
  if Assigned(fCurrentVideo) and not fShowVisualization then
    ResumeVideoAt(CurrentSong.VideoGAP + AudioPlayback.Position);
end;

procedure TScreenSingController.ResumeVideoAt(Position: real);
begin
  fCurrentVideo.Position := Position;
  FWaitForResumedFrame := true;
end;

procedure TScreenSingController.DrawCurrentVideo;
begin
  // A normal seek holds the last uploaded texture. After a hidden interval
  // that texture can be minutes old, so leave the background visible instead.
  if FWaitForResumedFrame and not fShowVisualization then
  begin
    if not fCurrentVideo.HasFrameAtPosition then Exit;
    FWaitForResumedFrame := false;
  end;
  fCurrentVideo.Draw;
end;

procedure TScreenSingController.SetPerformanceMessage(const Caption: UTF8String;
  WarningEnd, WarningDuration: double);
begin
  if Caption <> '' then
    screenSingViewRef.WriteMessage(Caption)
  else if FPerformanceMessageVisible then
    screenSingViewRef.CloseMessage;
  FPerformanceMessageVisible := Caption <> '';
  FPerformanceMessageEnd := WarningEnd;
  FPerformanceMessageDuration := 0;
  if FPerformanceMessageVisible and not IsNan(WarningDuration) and not IsInfinite(WarningDuration) and
     (WarningDuration > 0) and not IsNan(WarningEnd) and not IsInfinite(WarningEnd) then
    FPerformanceMessageDuration := WarningDuration;
end;

function TScreenSingController.PassMicTiming(Position: double): TPartyHandoffState;
begin
  Result := FPartyHandoff.Timing(Position, MedleyEnd, ScreenSong.Mode);
end;

function TScreenSingController.PerformanceMessageProgress: double;
var
  Remaining: double;
begin
  Result := -1;
  if not FPerformanceMessageVisible or (FPerformanceMessageDuration <= 0) then Exit;
  Remaining := FPerformanceMessageEnd - LyricsState.FrameTime;
  if (Remaining > 0) and (Remaining <= FPerformanceMessageDuration) then
    Result := 1 - Remaining / FPerformanceMessageDuration;
end;

procedure TScreenSingController.SeekByPlayer(Position, PreviousPosition: real);
begin
  if Position < PreviousPosition then
    ClearRewoundScores(Self, ScoringBeatAtOrAfter(Position), ScoringBeatAtOrAfter(PreviousPosition));
  SeekTo(Position);
end;

procedure TScreenSingController.SeekTo(Position: real; DisqualifyScore, KeepScoreFeedback: boolean);
var I: integer; Color: TRGB; VideoPosition: real;
begin
  SetPerformanceEffects(false, false, false, false);
  SetPerformanceMessage('');
  FPartyHandoff.ResetWarning;
  DiscardTake;
  AudioInputProcessor.Sound[0].ResetRap;
  Audience.Seek(Position);
  Inc(FPlaybackRevision);
  ResetSungPitchReference;
  fScoringSeekStartBeat := ScoringBeatAtOrAfter(Position);
  if DisqualifyScore then
  begin
    PlaybackSeeked := true;
    for I := 0 to High(Player) do
    begin
      Player[I].ScoreLast := Player[I].Score + Player[I].ScoreGolden;
      Player[I].LastSentencePerfect := false;
      if KeepScoreFeedback then Scores.SetScore(I, Player[I].ScoreTotalInt);
    end;
    if not KeepScoreFeedback then
    begin
      Scores.KillAllPopUps;
      Scores.ClearPlayers;
      Color.R := 0; Color.G := 0; Color.B := 0;
      for I := 0 to PlayersPlay - 1 do
      begin
        Scores.AddPlayer(Tex_ScoreBG[I], Color, Player[I].ScoreTotalInt);
        Scores.SetRemainingScore(I, Player[I].ScoreRemaining / MAX_SONG_SCORE,
          Player[I].Score + Player[I].ScoreGolden + Player[I].ScoreLine);
      end;
      Scores.Init;
    end;
    GoldenRec.KillAll;
  end;
  // Resume detection at the destination without scoring the skipped beats.
  for I := 0 to High(Player) do
  begin
    Player[I].DetectionReady := false;
    SetLength(Player[I].SentenceEffectsShown, 0);
    // Draw the new pass from its destination, independently of stored points.
    Player[I].HighNote := -1;
    Player[I].LengthNote := 0;
    SetLength(Player[I].Note, 0);
  end;
  StopSingClicks;
  AudioPlayback.SetPosition(Position);
  LyricsState.SetCurrentTime(Position);
  ResumeAfterScoringTail;
  LyricsState.UpdateBeats;
  ClearLyricEngines;
  ResetLinesAndLyrics;
  UpdateSingingLines(Self);
  fCountIn := (ScreenSong.Mode <> smMedley) and (Position < CurrentSong.Start);
  if Assigned(fCurrentVideo) then
  begin
    VideoPosition := Position;
    if fCountIn then VideoPosition := CurrentSong.Start;
    fCurrentVideo.Position := CurrentSong.VideoGAP + VideoPosition;
  end;
  AnnounceRemoteSongPosition('seek');
end;

procedure TScreenSingController.RepeatPracticePhrase;
var Finished: boolean;
begin
  if not PracticeLoop.HasEnd or not ShowFinish or Paused or FadeOut or Settings.Finish then Exit;
  Finished := AudioPlayback.Finished;
  if not PracticeLoop.ReachedEnd(LyricsState.GetCurrentTime(), Finished) then Exit;
  Sing(Self);
  // A point inside a beat can precede its scoring midpoint at zero delay.
  if HasPendingDelayedScoring(LastPracticeBeat, not Finished) then Exit;
  FinishPracticePassScoring(Self);
  SeekTo(PracticeLoop.StartTime, true, true);
  if Finished then AudioPlayback.Play;
end;

function TScreenSingController.UsesSelectedLocalRoster: boolean;
begin
  Result := (ScreenSong.Mode in [smNormal, smMedley]) and not Party.bPartyGame;
end;

procedure TScreenSingController.RefreshInputRoster(NewCount: integer);
var I, OldCount: integer; Color: TRGB; Levels: array[0..UIni.IMaxPlayerCount-1] of integer;
  Names: array[0..UIni.IMaxPlayerCount-1] of UTF8String;
begin
  if (ScreenSong.Mode <> smNormal) or Party.bPartyGame or FadeOut or
    ScoringTailActive or not ShowFinish then Exit;
  NewCount := EnsureRange(NewCount,0,UIni.IMaxPlayerCount);
  OldCount := PlayersPlay;
  // Keep live singer records through input loss; the next song resets the roster.
  if NewCount <= OldCount then Exit;
  for I := 0 to High(Player) do
  begin
    Levels[I] := Player[I].Level;
    Names[I] := Player[I].Name;
  end;
  ScreenName.LoadPlayersFromIni(true);
  for I := 0 to Min(OldCount,NewCount)-1 do
  begin
    Player[I].Level := Levels[I];
    Player[I].Name := Names[I];
  end;
  for I := OldCount to NewCount-1 do
  begin
    Player[I].HighNote := -1;
    Player[I].LengthNote := 0;
    SetLength(Player[I].Note, 0);
    Player[I].ResetScores;
    Player[I].Track := VoiceAssignments.VoiceForPlayer(I,CurrentSong.VoiceCount);
    Player[I].InputSource := Ord(PlayerInputSource(I));
  end;
  Scores.KillAllPopUps;
  Scores.ClearPlayers;
  Color.R:=0; Color.G:=0; Color.B:=0;
  for I:=0 to NewCount-1 do Scores.AddPlayer(Tex_ScoreBG[I],Color,Player[I].ScoreTotalInt);
  Scores.Init;
  if (OldCount=0) and (NewCount>0) then
  begin
    UpdatePlayerVisibility;
    AudioInput.CaptureStart(NewCount, false, ScreenName.LocalPlayerCount);
  end;
  if ScreenContinuousPlayback.Session.Active then ScreenContinuousPlayback.Session.Scored:=true;
  SendRemoteScoreSnapshot(true);
  RemoteBridgeIPC.SendGameState('singing',RemoteSongSeq,0);
  Log.LogStatus(Format('players %d -> %d',[OldCount,NewCount]),'Input roster');
end;

procedure TScreenSingController.Pause;
begin
  AudioInputProcessor.Sound[0].ResetRap;
  if (not Paused) then  // enable pause
  begin
    // pause time
    Paused := true;

    LyricsState.Pause();
    StopSingClicks;

    // pause music
      AudioPlayback.Pause;

    // pause video
    if (fCurrentVideo <> nil) then
      fCurrentVideo.Pause;

    AnnounceRemoteSongPaused;
  end
  else              // disable pause
  begin
    LyricsState.Start();

    // play music
      if not ScoringTailActive or not AudioPlayback.Finished then
        AudioPlayback.Play;

    // video
    if (fCurrentVideo <> nil) then
      fCurrentVideo.Pause;

    Paused := false;
    AnnounceRemoteSongResumed;
  end;
  UpdateReplayClock;
  if ScreenContinuousPlayback.Session.Active then
    ScreenContinuousPlayback.Session.Paused := Paused;
end;

constructor TScreenSingController.Create;
begin
  inherited Create;
  ScreenSing := self;
  screenSingViewRef := TScreenSingView.Create();
  CheckPlayerConfigOnNextSong := true;
  // Preserve video framing; still images fill the stage without distortion.
  BackgroundAspectCorrection := acoLetterBox;
  PictureAspectCorrection := acoCrop;

  ClearSettings;
end;

destructor TScreenSingController.Destroy;
begin
  FreeAndNil(screenSingViewRef);
  Lyrics.Free;
  ClearVoiceLyrics;
  fLyricsSync.Free;
  fMusicSync.Free;
  Scores.Free;
  Tex_Background.Free;
  inherited;
end;

procedure TScreenSingController.OnShow;
var
  BadPlayer, I: integer;

begin
  inherited;
  SoundLib.PauseBgMusic;

  PracticeLoop := Default(TPracticeLoop);
  ScoringTailActive := false;
  FPartyReachedChartEnd := false;
  PartyLineCheckpoints.Reset;
  RemoteBridgeIPC.RefreshRemoteInputs(true);
  if UsesSelectedLocalRoster then
  begin
    // Input loss preserves this song's scores, but must not retain next-song lanes.
    ScreenName.LoadPlayersFromIni(true);
    if ScreenContinuousPlayback.Session.Active then
      ScreenContinuousPlayback.Session.Scored := PlayersPlay > 0;
  end;
  Log.LogStatus('Begin', 'OnShow');

  // Drop any pitch history from the previous song, otherwise the trace would
  // briefly show the last song's notes before it scrolls away.
  ResetSungPitchReference;

  if not Help.SetHelpID(ID) then
    Log.LogWarn('No Entry for Help-ID ' + ID, 'ScreenSingController');

  FadeOut := false;

  screenSingViewRef.CloseMessage();

  //the song was sung to the end
  SungToEnd := false;
  PlaybackSeeked := false;
  TeamOutcome.Reset;
  FPartyHighscoreDecision := false;
  FPartyIndividualSaveRound := 0;
  FPartySpeedRound := Party.SpeedChangesEnabled;
  FPartySpeedHighscores := Party.SpeedHighscoresEnabled;

  ClearSettings;
  Party.CallBeforeSing;
  Party.LockRoundRoster;

  // prepare players
  SetLength(Player, PlayersPlay);

  //Reset Player Medley stats
  if (ScreenSong.Mode = smMedley) then
  begin
    FPartyMedleyComplete := false;
    FPartyMedleyFailed := false;
    PlaylistMedley.CurrentMedleySong:=1;

    PlaylistMedley.NumPlayer := PlayersPlay;
    SetLength(PlaylistMedley.Stats, 0);
  end;

  fTimebarMode := TTimebarMode(Ini.SingTimebarMode);

  if (ScreenSong.Mode = smMedley) then
    CatSongs.Selected := PlaylistMedley.Song[PlaylistMedley.CurrentMedleySong-1];

  ScreenSong.MarkSongStarted;
  CurrentSong := CatSongs.Song[CatSongs.Selected];

  {for I := 0 to High(screenSingViewRef.StaticDuet) do
    Statics[screenSingViewRef.StaticDuet[I]].Visible := CurrentSong.isDuet;}
  Statics[screenSingViewRef.StaticLyricsBarDuet].Visible := CurrentSong.isDuet;

  Statics[screenSingViewRef.SongNameStatic].Visible := false;
  Text[screenSingViewRef.SongNameText].Visible := false;

  BadPlayer := 0;
  if (PlayersPlay > 0) and not UsesSelectedLocalRoster and not Party.RequiresTeamInputPreflight then
    BadPlayer := AudioInputProcessor.CheckPlayersConfig(PlayersPlay);

  if (BadPlayer <> 0) and CheckPlayerConfigOnNextSong then
  begin
    ScreenPopupError.ShowPopup(
        Format(Language.Translate('ERROR_PLAYER_NO_DEVICE_ASSIGNMENT'),
        [BadPlayer]));
    // do not show the warning again, unless something sets this to true again
    CheckPlayerConfigOnNextSong := false;
  end;

  // deactivate pause
  Paused := false;

  LoadNextSong();

  Log.LogStatus('End', 'OnShow');
end;

procedure TScreenSingController.OnShowFinish;
begin
  StartLoadedSong;
end;

procedure TScreenSingController.RestoreKey;
begin
  if Length(FKeyTrack.Lines) = 0 then Exit;
  FKeyTrack.Lines[FKeyLine].Notes := FOriginalPhrase.Notes;
  FOriginalPhrase := Default(TLine);
  FKeyTrack := Default(TLines);
end;

// Never change key in the middle of a held note. Start with one
// single-voice phrase and leave the opening and closing lines alone.
function TScreenSingController.FindKeyLine(var First, Last: real): integer;
var
  I, J: integer;
  A, B: real;
  Pitched: TPartyCheerScore;
begin
  Result := -1;
  if Length(CurrentSong.Tracks) <> 1 then Exit;
  Pitched.Start(SingingNoteSpans(true), First, Last, 1);
  with CurrentSong.Tracks[0] do
    for I := 1 to System.High(Lines) - 1 do
    begin
      if Length(Lines[I].Notes) = 0 then Continue;
      A := GetTimeFromBeat(Lines[I].Notes[0].StartBeat);
      B := GetTimeFromBeat(Lines[I].Notes[System.High(Lines[I].Notes)].EndBeat);
      if (A < First + PartyTempoWarning) or (B > Last - 1) or
        (B - A < 3) or (B - A > 15) then Continue;
      if not SungTempoWindow(Pitched, A, B) then Continue;
      for J := 0 to System.High(Lines[I].Notes) do
        with Lines[I].Notes[J] do
        begin
          if (Tone > System.High(integer) - 2) or (DisplayTone > System.High(integer) - 2) then Exit;
        end;
      First := A;
      Last := B;
      Exit(I);
    end;
end;

procedure TScreenSingController.CancelMicCheck;
begin
  FCalibrating := false;
  ScreenName.CloseDelayMeasurement;
  if ScreenContinuousPlayback.Session.Active then
  begin
    ScreenContinuousPlayback.Stop;
    Exit;
  end;
  Party.CancelSingStart;
  AudioInput.CaptureStop;
  FadeOut := true;
  FadeTo(@ScreenSong);
end;

procedure TScreenSingController.UpdateReplayClock;
var Position: real;
begin
  // Lyrics can be offset by AVDelay. A recording follows the backing audio.
  Position := AudioPlayback.Position;
  SetTakeClock(MonotonicMicroseconds, Position, not Paused and not AudioPlayback.Finished);
end;

procedure TScreenSingController.SubmitRapLine(const Line: TLine);
var
  I: integer;
  First, Last, Origin: Int64;
  Metadata: UTF8String;
  Mic: TCaptureBuffer;
begin
  if (PlayersPlay <> 1) or (Length(Line.Notes) = 0) then Exit;
  Mic := AudioInputProcessor.Sound[0];
  if not Assigned(Mic.RapTiming) or (PlayerInputSource(0) <> pisLocal) then Exit;
  Origin := LocalCaptureOriginUs(0);
  if Origin = 0 then Exit;
  First := Round(GetTimeFromBeat(Line.Notes[0].StartBeat) * 1000000) - 300000;
  Last := Round(GetTimeFromBeat(Line.Notes[High(Line.Notes)].EndBeat) * 1000000);
  Metadata := IntToStr(Round(1000000 * IThresholdVals[Ini.ThresholdIndex] /
    (1 shl EnsureRange(Ini.MicBoost, 0, 3))));
  for I := 0 to High(Line.Notes) do
    with Line.Notes[I] do
    begin
      if ScoreExcluded or not (NoteType in [ntRap, ntRapGolden]) then Exit;
      Metadata := Metadata + #9 + IntToStr(Round(GetTimeFromBeat(StartBeat)*1000 - First/1000))
        + ':' + ModelFragment(Text);
    end;
  Mic.LockAnalysisBuffer;
  try
    Mic.RapTiming.Submit(Origin + First, Origin + Last, Metadata);
  finally
    Mic.UnlockAnalysisBuffer;
  end;
end;

procedure TScreenSingController.StartReplayTake;
var
  PlayerIndex: integer;
  Recording: boolean;
begin
  if (Ini.RecordMix = 1) and (ScreenSong.Mode = smNormal) and not Party.bPartyGame and
     not ScreenContinuousPlayback.Session.Active and not LyricsState.Tempo.Active and
     (AudioPlayback.Length > 0) and (AudioPlayback.Length <= MaxReplaySeconds) then
  begin
    Recording := false;
    for PlayerIndex := 0 to PlayersPlay - 1 do
      if (PlayerIndex <= High(AudioInputProcessor.Sound)) and
         (PlayerInputSource(PlayerIndex) = pisLocal) then
      begin
        if not Recording then BeginTake(AudioPlayback.Length);
        IncludeMic(AudioInputProcessor.Sound[PlayerIndex],
          Ini.MicDelay + ConfiguredPlayerDelayMs(PlayerIndex));
        Recording := true;
      end;
    if Recording then
    begin
      screenSingViewRef.WriteMessage(Language.Translate('REPLAY_RECORDING'));
      UpdateReplayClock;
    end;
  end;
end;

procedure TScreenSingController.StartLoadedSong;
var
  PlayerIndex: integer;
  Missing: cardinal;
  BlockReason: UTF8String;
  TempoFirst, TempoLast: real;
  KeyOption, J: integer;
  KeyChange: boolean;
  KaraokePath: IPath;
begin
  ResultReplay.Clear;
  BlockReason := Party.RoundBlockReason;
  if BlockReason <> '' then
  begin
    Party.CancelSingStart;
    AudioInput.CaptureStop;
    FadeTo(@ScreenSong);
    ScreenPopupError.ShowPopup(Language.Translate(BlockReason));
    Exit;
  end;
  if ScreenContinuousPlayback.Session.Active and
    (ScreenContinuousPlayback.Session.Stage = psAdvance) then Exit;
  // Capture is linked now, including the actual team/phone assignments.
  // Gate every start here, including songs advanced by the queue.
  if FCalibrating then Exit;
  Missing := AudioInputProcessor.MissingMicDelays(PlayersPlay);
  if (Missing <> 0) and (Ini.SfxVolume <> 0) and (Ini.MaxFramerateGet >= 30) then
  begin
    // Keep the test tones out of voice passthrough and saved takes.
    for PlayerIndex := 0 to PlayersPlay - 1 do
      AudioInputProcessor.Sound[PlayerIndex].MonitorOnly := true;
    ScreenName.StartDelayMeasurement(Missing);
    FCalibrating := ScreenName.DelayMeasurementOpen;
    if FCalibrating then Exit;
    // An unavailable test output must not prevent ordinary playback.
    AudioInputProcessor.SkipMicDelays(PlayersPlay);
  end;
  // Do not advance lyrics, scoring or the mic clock ahead of the first
  // instrumental block. Poll from Draw so the UI stays responsive.
  FWaitingForVocals := AudioPlayback.BufferingVocals(fFirstNote - fStartTime);
  if FWaitingForVocals then
  begin
    screenSingViewRef.WriteMessage(Language.Translate('SING_LOADING'));
    Exit;
  end;
  // hide cursor on singscreen show
  Display.SetCursor;

  // clear the scores of all players
  for PlayerIndex := 0 to High(Player) do
    with Player[PlayerIndex] do
    begin
      if AudioInputProcessor.Sound[PlayerIndex].MonitorOnly then
      begin
        AudioInputProcessor.Sound[PlayerIndex].ResetAnalysis;
        AudioInputProcessor.Sound[PlayerIndex].MonitorOnly := false;
      end;
      ResetScores;
      ScoreLast := 0;
      LastSentencePerfect := false;
    end;

  StopSingClicks;
  // prepare music
  // Important: AudioPlayback must not be initialized in onShow() as TScreenSong
  // uses stops AudioPlayback in onHide() which interferes with TScreenSings onShow.
  PlayMidi := false;
  MidiFadeIn := false;

  KaraokePath := nil;
  if Assigned(CurrentSong.Karaoke) and (CurrentSong.Karaoke <> PATH_NONE) then
    KaraokePath := CurrentSong.Path.Append(CurrentSong.Karaoke);
  TempoLast := FLoadedAudioEnd;
  if (CurrentSong.Finish > 0) and ((TempoLast <= 0) or (CurrentSong.Finish / 1000 < TempoLast)) then
    TempoLast := CurrentSong.Finish / 1000;
  RestoreKey;
  TempoFirst := Max(CurrentSong.Start, Max(fFirstNote, fStartTime));
  KeyChange := Party.bPartyGame and (ScreenSong.Mode in [smPartyClassic, smPartyFree]) and
    Party.CurrentModeOption('key_change', KeyOption) and (KeyOption = 1);
  if FPartySpeedRound or KeyChange then TempoLast := Party.SpeedChangeWindowEnd(CurrentSong.Start, TempoLast);
  if KeyChange then
  begin
    FKeyLine := FindKeyLine(TempoFirst, TempoLast);
    KeyChange := FKeyLine >= 0;
  end;
  if FPartySpeedRound and not KeyChange and (ScreenSong.Mode in [smPartyClassic, smPartyFree]) then
    if not SelectPartyTempoWindow(SingingNoteSpans, TempoFirst, TempoLast) then TempoLast := 0;
  AudioPlayback.Open(CurrentSong.Path.Append(CurrentSong.Audio), KaraokePath, nil, nil,
    (FPartySpeedRound or KeyChange) and (ScreenSong.Mode in [smPartyClassic, smPartyFree]),
    TempoFirst, TempoLast, KeyChange, -1, true);
  LyricsState.Tempo := AudioPlayback.TempoPlan;
  // Only an actual playback change restricts a normal performance's highscore.
  if not LyricsState.Tempo.Active then FPartySpeedRound := false;
  if KeyChange and (LyricsState.Tempo.KeyEnd > 0) then
  begin
    // Keep a reference to the original line array even if a different
    // song is selected during cancellation. Never write chart files.
    FKeyTrack := CurrentSong.Tracks[0];
    FOriginalPhrase := FKeyTrack.Lines[FKeyLine];
    with FKeyTrack.Lines[FKeyLine] do
    begin
      Notes := Copy(FOriginalPhrase.Notes);
      for J := 0 to High(Notes) do
      begin
        if not IsUnpitchedNote(Notes[J].NoteType) then Inc(Notes[J].Tone, 2);
        Inc(Notes[J].DisplayTone, 2);
      end;
    end;
    FPartySpeedRound := true;
    FPartySpeedHighscores := false;
  end;

  if ScreenContinuousPlayback.Session.Active and (AudioPlayback.Length <= 0) then
  begin
    SongError;
    Exit;
  end;

  if ScreenSong.Mode = smMedley then
    AudioPlayback.SetVolume(0.1)
  else
    AudioPlayback.SetVolume(1.0);
  //AudioPlayback.Position := CurrentSong.Start;
    if ((fStartTime < CurrentSong.Start) and (fStartTime > 0)) then
      AudioPlayback.StartTime := CurrentSong.Start;
  AudioPlayback.Position := LyricsState.GetCurrentTime();


  // set time
  if (CurrentSong.Finish > 0) then
    LyricsState.TotalTime := CurrentSong.Finish / 1000
  else
  begin
    LyricsState.TotalTime := AudioPlayback.Length;
  end;

  LyricsState.UpdateBeats();

  // synchronize music
  if Ini.SyncTo = Ord(stLyrics) then
    AudioPlayback.SetSyncSource(fLyricsSync)
  else
    AudioPlayback.SetSyncSource(nil);

  // synchronize lyrics (do not set this before AudioPlayback is initialized)
  if LyricsState.Tempo.Active or (Ini.SyncTo = Ord(stMusic)) then
    LyricsState.SetSyncSource(fMusicSync, LyricsState.Tempo.Active)
  else
    LyricsState.SetSyncSource(nil);

  // start lyrics
  LyricsState.Start(true);

  // start music
  if ScreenSong.Mode = smMedley then
    AudioPlayback.FadeIn(CurrentSong.Medley.FadeIn_time, 1.0)
  else
    AudioPlayback.Play();
  StartReplayTake;
  if GetEnvironmentVariable('USCE_RAP_TIMING') = '1' then
    AudioInputProcessor.Sound[0].MonitorRap((PlayersPlay = 1) and (ScreenSong.Mode = smNormal) and
      (PlayerInputSource(0) = pisLocal) and not Party.bPartyGame and not LyricsState.Tempo.Active and
      VocalRuntimeInstalled('wordsync4'));
  AnnounceRemoteSongStarted;

  // Send Score
  Act_MD5Song := CurrentSong.MD5;

  // start timer
  CountSkipTimeSet;

end;

procedure TScreenSingController.SongError();
var
  I, len:  integer;

begin
  if (ScreenSong.Mode = smMedley) and Party.IsPassMicRound then
  begin
    RestoreMedleyRange;
    if PlaylistMedley.CurrentMedleySong = 1 then
    begin
      ScreenSong.Mode := smPartyClassic;
      Display.AbortScreenChange;
      ScreenPopupError.ShowPopup(Language.Translate('PARTY_MEDLEY_CLIP_UNAVAILABLE'));
    end
    else
    begin
      FPartyMedleyFailed := true;
      Finish;
    end;
    Exit;
  end;
  if ScreenContinuousPlayback.Session.Active then
  begin
    ScreenContinuousPlayback.SongFailed;
    Exit;
  end;
  if ScreenSong.Mode <> smMedley then
  begin
    // error loading song -> go back to previous screen and show some error message
    Display.AbortScreenChange;

    // single song mode -> there is no screen to go back to, quit
    if Params.Song.IsSet then
    begin
      ExitCode := 1;
      Display.Fade := 0;
      Display.NextScreenWithCheck := nil;
      Display.CheckOK := true;
      Exit;
    end;

    // select new song in party mode
    if ScreenSong.Mode in [smPartyClassic, smPartyFree] then
      ScreenSong.SelectRandomSong();

    if (Length(CurrentSong.LastError) > 0) then
      ScreenPopupError.ShowPopup(Format(Language.Translate(CurrentSong.LastError), [CurrentSong.ErrorLineNo]))
    else
      ScreenPopupError.ShowPopup(Language.Translate('ERROR_CORRUPT_SONG'));
    // FIXME: do we need this?
    CurrentSong.Path := CatSongs.Song[CatSongs.Selected].Path;
    Exit;
  end
  else
  begin
    if (PlaylistMedley.CurrentMedleySong<PlaylistMedley.NumMedleySongs) then
    begin
      //Error Loading Song in Medley Mode -> skip actual Medley Song an go on if possible
      len := Length(PlaylistMedley.Song);
      for I := PlaylistMedley.CurrentMedleySong - 1 to len - 2 do
        PlaylistMedley.Song[I] := PlaylistMedley.Song[I+1];

      SetLength(PlaylistMedley.Song, Len-1);
      Dec(PlaylistMedley.NumMedleySongs);
      LoadNextSong;
      Exit;
    end
    else
    begin
      if (PlaylistMedley.NumMedleySongs=1) then
      begin
        //Error Loading Song in Medley Mode -> Go back to Song Screen and Show some Error Message
        Display.AbortScreenChange;

        // select new song in party mode
        if ScreenSong.Mode in [smPartyClassic, smPartyFree] then
          ScreenSong.SelectRandomSong();

        if (Length(CurrentSong.LastError) > 0) then
          ScreenPopupError.ShowPopup(Format(Language.Translate(CurrentSong.LastError), [CurrentSong.ErrorLineNo]))
        else
          ScreenPopupError.ShowPopup(Language.Translate('ERROR_CORRUPT_SONG'));

        // FIXME: do we need this?
        CurrentSong.Path := CatSongs.Song[CatSongs.Selected].Path;
        Exit;
      end
      else
      begin
        //Error Loading Song in Medley Mode -> Finish actual round
        len := Length(PlaylistMedley.Song);
        SetLength(PlaylistMedley.Song, len-1);
        Dec(PlaylistMedley.NumMedleySongs);
        Finish;
        Exit;
      end;
    end;
  end;
end;

procedure TScreenSingController.RestoreMedleyRange;
begin
  if not Assigned(FPlaybackMedleySong) then Exit;
  FPlaybackMedleySong.Medley := FOriginalMedley;
  FPlaybackMedleySong := nil;
end;

class procedure TScreenSingController.PrepareInstrumental(Song: TSong);
begin
  if Assigned(Song) and not Song.Main and Assigned(Song.Audio) and
     (ScreenSong.Mode = smNormal) and (Ini.VocalsVolume < 100) and
     (not Assigned(Song.Karaoke) or (Song.Karaoke = PATH_NONE)) then
    AudioPlayback.PrepareVocals(Song.Path.Append(Song.Audio), Song.Start)
  else
    AudioPlayback.PrepareVocals(nil, 0);
end;

procedure TScreenSingController.LoadNextSong();
var
  PlayerIndex, TeamVoices, TrackIndex, SongCount, ClipSeconds, ClipEnd: integer;
  Color:      TRGB;
  Index:      integer;
  VideoFile:  IPath;
  BgFile:     IPath;
  success:    boolean;
  AudioEnd:   real;
  MedleyRange: TMedley;

  function CurrentSongHasNotes: boolean;
  var
    TrackIndex: integer;
    LineIndex:  integer;
  begin
    Result := false;

    for TrackIndex := 0 to High(CurrentSong.Tracks) do
    begin
      for LineIndex := 0 to High(CurrentSong.Tracks[TrackIndex].Lines) do
      begin
        if Length(CurrentSong.Tracks[TrackIndex].Lines[LineIndex].Notes) > 0 then
        begin
          Result := true;
          Exit;
        end;
      end;
    end;
  end;

begin
  AudioInputProcessor.Sound[0].MonitorRap(false);
  FWaitingForVocals := false;
  RestoreMedleyRange;
  SetPerformanceEffects(false, false, false, false);
  Inc(FPlaybackRevision);
  SetPerformanceMessage('');
  Inc(FSongRevision);
  SetHiddenLyricLines(nil);
  ResetSungPitchReference;
  // background texture (garbage disposal)
  fScoringSeekStartBeat := 0;
  FreeAndNil(Tex_Background);

  // Medley entries reuse this screen without OnHide. Release both references
  // before choosing the next song's video, picture or visualization.
  fCurrentVideo := nil;
  fVideoClip := nil;
  FWaitForResumedFrame := false;
  fShowBackground := false;
  fShowVisualization := false;

  // setup score manager
  Scores.ClearPlayers; // clear old player values
  Color.R := 0;
  Color.G := 0;
  Color.B := 0;

  // add new players
  for Index := 0 to PlayersPlay - 1 do
  begin
    Scores.AddPlayer(Tex_ScoreBG[Index], Color);
  end;

  Scores.Init; // get positions for players

  // FIXME: sets path and filename to ''
  ResetSingTemp;

  PlaylistMedley.ApplausePlayed := false;

  if ScreenSong.Mode = smMedley then
  begin
    if length(PlaylistMedley.Song) >= PlaylistMedley.CurrentMedleySong then
    begin
      CatSongs.Selected := PlaylistMedley.Song[PlaylistMedley.CurrentMedleySong-1];
    end
    else
    begin
      SongError;
      Exit;
    end;
  end;

  CurrentSong := CatSongs.Song[CatSongs.Selected];
  if (not Assigned(AudioPlayback)) or (AudioPlayback.Length = 0) or (CurrentSong.Path.Append(CurrentSong.Audio).ToNative <> AudioPlayback.GetFileName) then
  begin
    if (not Assigned(CurrentSong.Karaoke)) or (CurrentSong.Karaoke = PATH_NONE) then
      AudioPlayback.Open(CurrentSong.Path.Append(CurrentSong.Audio), nil)
    else
      AudioPlayback.Open(CurrentSong.Path.Append(CurrentSong.Audio), CurrentSong.Path.Append(CurrentSong.Karaoke));
  end;

  AudioEnd := 0;
  if Assigned(AudioPlayback) then
    AudioEnd := AudioPlayback.Length; // unfortunately only works when the song is already playing

  // Keep the decoder length across the screen transition. Analyse may update #END.
  FLoadedAudioEnd := AudioEnd;
  if (CurrentSong.Finish > 0) and (CurrentSong.Finish / 1000 < AudioEnd) then
    AudioEnd := CurrentSong.Finish / 1000;

  success := false;
  // FIXME: bad style, put the try-except into loadsong() and not here
  try
    success := CurrentSong.Analyse(false, false, true, AudioEnd, true); // and CurrentSong.LoadSong();
  except
    on E: EInOutError do Log.LogWarn(E.Message, 'TScreenSing.LoadNextSong');
  end;

  if (not success) then
  begin
    SongError();
    Exit;
  end;

  TeamVoices := Party.TeamChartVoiceCount;
  if (TeamVoices > 1) or Party.HasSharedLines then
  begin
    success := Length(CurrentSong.Tracks) = TeamVoices;
    for TrackIndex := 0 to High(CurrentSong.Tracks) do
      if CurrentSong.Tracks[TrackIndex].ScoreValue <= 0 then success := false;
    if not success then
    begin
      CurrentSong.LastError := 'PARTY_TEAM_DUET_REQUIRED';
      SongError();
      Exit;
    end;
  end;

  if ScreenSong.Mode = smMedley then
  begin
    if not CurrentSong.TryMedleyRange(AudioEnd, MedleyRange) then
    begin
      SongError();
      Exit;
    end;
  end;

  if ScreenContinuousPlayback.Session.Active and
    ((AudioEnd <= 0) or not CurrentSongHasNotes) then
  begin
    SongError;
    Exit;
  end;

  ConfigureVoiceLyrics;
  CalculateStartTime;
  // Reuse setup work, or start here when setup was skipped.
  PrepareInstrumental(CurrentSong);
  if (fStartTime < CurrentSong.Start) then
  begin
    fCountIn := true;
    AudioPlayback.Position := fStartTime;
    if (fStartTime > 0) then
      AudioPlayback.StartTime := CurrentSong.Start;
  end
  else
    fCountIn := false;

  // Set up Medley timings
  if ScreenSong.Mode = smMedley then
  begin
    if Party.PassMedleyOptions(SongCount, ClipSeconds) then
    begin
      if not CurrentSong.TryMedleyClipEnd(MedleyRange, ClipSeconds, ClipEnd) or
         (GetTimeFromBeat(ClipEnd) > AudioEnd) then
      begin
        SongError;
        Exit;
      end;
      MedleyRange.EndBeat := ClipEnd;
    end;
    FPlaybackMedleySong := CurrentSong;
    FOriginalMedley := CurrentSong.Medley;
    CurrentSong.Medley := MedleyRange;
    CurrentSong.SetMedleyMode();

    if (PlaylistMedley.NumMedleySongs > 1) then
      Text[screenSingViewRef.SongNameText].Text := IntToStr(PlaylistMedley.CurrentMedleySong) +
        '/' + IntToStr(PlaylistMedley.NumMedleySongs) + ': ' +
        CurrentSong.Artist + ' - ' + CurrentSong.Title
    else
      Text[screenSingViewRef.SongNameText].Text := CurrentSong.Artist + ' - ' + CurrentSong.Title;

    //medley start and end timestamps
    StartNote := FindNote(CurrentSong.Medley.StartBeat - round(CurrentSong.BPM*CurrentSong.Medley.FadeIn_time/60));
    MedleyStart := GetTimeFromBeat(CurrentSong.Tracks[StartNote.track].Lines[StartNote.line].Notes[0].StartBeat);

    //check Medley-Start
    if (MedleyStart+CurrentSong.Medley.FadeIn_time*0.5>GetTimeFromBeat(CurrentSong.Medley.StartBeat)) then
      MedleyStart := GetTimeFromBeat(CurrentSong.Medley.StartBeat) - CurrentSong.Medley.FadeIn_time;
    if MedleyStart<0 then
      MedleyStart := 0;

    MedleyEnd := GetTimeFromBeat(CurrentSong.Medley.EndBeat) + CurrentSong.Medley.FadeOut_time;
  end;

  {*
   * == Background ==
   * We have five types of backgrounds:
   *   + Blank        : Nothing has been set, this is our fallback
   *   + Picture      : Picture has been set, and exists - otherwise we fallback
   *   + Video        : Video has been set, and exists - otherwise we fallback
   *   + Visualization: + Off                 : No visualization
   *                    + WhenNoVideo         : Overwrites blank and picture
   *                    + WhenNoVideoAndImage : Overwrites blank
   *                    + On                  : Overwrites blank, picture and video
   *}

  {*
   * set background to: video
   * Note: ffmpeg / this is also used for many background formats"
   *}
  VideoFile := CurrentSong.Path.Append(CurrentSong.Video);
  if (Ini.VideoEnabled = 1) and CurrentSong.Video.IsSet() and VideoFile.IsFile then
  begin
    fVideoClip := VideoPlayback.Open(VideoFile);
    if (fVideoClip <> nil) then
    begin
      fCurrentVideo := fVideoClip;
      fCurrentVideo.SetAspectCorrection(BackgroundAspectCorrection);
      fShowVisualization := false;
      if ScreenSong.Mode = smMedley then
        fCurrentVideo.Position := CurrentSong.VideoGAP + MedleyStart
      else
        fCurrentVideo.Position := CurrentSong.VideoGAP + CurrentSong.Start;
      fCurrentVideo.Play;
    end;
  end;

  {*
   * set background to: picture
   *}
  if (CurrentSong.Background.IsSet) then
  begin
    BgFile := CurrentSong.Path.Append(CurrentSong.Background);
    try
      Tex_Background := Renderer.LoadTexture(BgFile);
      Tex_BackgroundAspectRatio := Tex_Background.W / Tex_Background.H;
      fShowBackground := fCurrentVideo = nil;
    except
      Log.LogError('Background could not be loaded: ' + BgFile.ToNative);
      FreeAndNil(Tex_Background);
    end;
  end
  else
  begin
    FreeAndNil(Tex_Background);
  end;

  {*
   * set background to: visualization (Overwrites all)
   *}
  if (TVisualizerOption(Ini.VisualizerOption) in [voOn]) then
  begin
    fShowVisualization := true;
    fCurrentVideo := Visualization.Open(PATH_NONE);
    if (fCurrentVideo <> nil) then
      fCurrentVideo.Play;
  end

  {*
   * set background to: visualization (if video and image is not set)
   *}
  else if (TVisualizerOption(Ini.VisualizerOption) in [voWhenNoVideoAndImage]) and
     (not CurrentSong.Background.IsSet) and (fVideoClip = nil) then
  begin
    fShowVisualization := true;
    fCurrentVideo := Visualization.Open(PATH_NONE);
    if fCurrentVideo <> nil then
      fCurrentVideo.Play;
  end

  {*
   * set background to: visualization (Videos are still shown)
   *}
  else if ((TVisualizerOption(Ini.VisualizerOption) in [voWhenNoVideo]) and
     (fVideoClip = nil)) then
  begin
    fShowVisualization := true;
    fCurrentVideo := Visualization.Open(PATH_NONE);
    if fCurrentVideo <> nil then
      fCurrentVideo.Play;
  end;

  // prepare lyrics timer
  ScoringTailActive := false;
  Ini.ReloadDelays;
  LyricsState.Reset();

  if ScreenSong.Mode = smMedley then
  begin
    LyricsState.SetCurrentTime(MedleyStart);
    LyricsState.StartTime := CurrentSong.Gap;
    LyricsState.TotalTime := MedleyEnd;
  end
  else
  begin
    LyricsState.SetCurrentTime(fStartTime);
    LyricsState.StartTime := CurrentSong.Gap;
    if CurrentSong.Finish > 0 then
      LyricsState.TotalTime := CurrentSong.Finish / 1000
    else
      LyricsState.TotalTime := AudioPlayback.Length;
  end;

  LyricsState.UpdateBeats();

  for PlayerIndex := 0 to High(Player) do
    Player[PlayerIndex].DetectionReady := false;

  // prepare and start voice-capture
  if PlayersPlay > 0 then
  begin
    if UsesSelectedLocalRoster then
      AudioInput.CaptureStart(PlayersPlay, false, ScreenName.LocalPlayerCount)
    else
      AudioInput.CaptureStart;
  end;

  // main text
  ClearLyricEngines;

  SetLength(NumEmptySentences, Length(CurrentSong.Tracks));
  for PlayerIndex := 0 to High(CurrentSong.Tracks) do
  begin
    if CurrentSong.isDuet then
    begin
      while not VoiceLyrics[PlayerIndex].IsQueueFull and
        (VoiceLyrics[PlayerIndex].LineCounter <= High(CurrentSong.Tracks[PlayerIndex].Lines)) do
        VoiceLyrics[PlayerIndex].AddLine(@CurrentSong.Tracks[PlayerIndex].Lines[
          VoiceLyrics[PlayerIndex].LineCounter]);
    end
    else
      while not Lyrics.IsQueueFull and (Lyrics.LineCounter <= High(CurrentSong.Tracks[0].Lines)) do
        Lyrics.AddLine(@CurrentSong.Tracks[0].Lines[Lyrics.LineCounter]);
    GoldenRec.SentenceChange(PlayerIndex);
    NumEmptySentences[PlayerIndex] := 0;
    for Index := 0 to High(CurrentSong.Tracks[PlayerIndex].Lines) do
      if CurrentSong.Tracks[PlayerIndex].Lines[Index].ScoreValue = 0 then
        Inc(NumEmptySentences[PlayerIndex]);
  end;

  screenSingViewRef.PrepareGapCountdown;
  // The choir plans its cues against each team's assigned track in CallSongLoaded.
  VoiceAssignments.SelectSong(CurrentSong);
  for PlayerIndex := 0 to High(Player) do
  begin
    if Party.TeamVoiceCount > 1 then
      VoiceAssignments.SetVoice(PlayerIndex, Party.TeamSingerTrack(PlayerIndex), CurrentSong.VoiceCount);
    Player[PlayerIndex].Track := VoiceAssignments.VoiceForPlayer(PlayerIndex, CurrentSong.VoiceCount);
  end;
  FPartyHandoff.Prepare(CurrentSong, ScreenSong.Mode);
  Party.CallSongLoaded;

  if (ScreenSong.Mode = smMedley) and (PlaylistMedley.CurrentMedleySong>1) then
    StartLoadedSong;
end;

// Forces the notes (lines) and lyrics to reset to the start of the song
procedure TScreenSingController.ResetLinesAndLyrics();
var
  i1: integer;

begin
  for i1 := 0 to High(CurrentSong.Tracks) do
  begin
    CurrentSong.Tracks[i1].CurrentLine := 0;
    OnSentenceChange(i1, 0);
  end;
end;

procedure TScreenSingController.ClearLyricEngines();
var I: integer;
begin
  Lyrics.Clear(CurrentSong.BPM);
  for I := 0 to High(VoiceLyrics) do VoiceLyrics[I].Clear(CurrentSong.BPM);
end;

procedure TScreenSingController.ClearVoiceLyrics;
var I: integer;
begin
  for I := 0 to High(VoiceLyrics) do VoiceLyrics[I].Free;
  SetLength(VoiceLyrics, 0);
end;

procedure TScreenSingController.ConfigureVoiceLyrics;
var I: integer;
  Col: TRGB;
begin
  // Medleys reuse this screen and can switch between duet and solo songs.
  if not CurrentSong.isDuet then
  begin
    with SoloLyricBar do
    begin
      Lyrics.UpperLineX := UpperX;
      Lyrics.UpperLineY := UpperY;
      Lyrics.UpperLineW := UpperW;
      Lyrics.UpperLineH := UpperH;
      Lyrics.LowerLineX := LowerX;
      Lyrics.LowerLineY := LowerY;
      Lyrics.LowerLineW := LowerW;
      Lyrics.LowerLineH := LowerH;
    end;
    Lyrics.UpdateLineMetrics;
    Lyrics.FontFamily := Ini.LyricsFont;
    Lyrics.FontStyle := Ini.LyricsStyle;

    Col := Theme.Sing.LyricActive;
    Lyrics.LineColor_act.R := Col.R;
    Lyrics.LineColor_act.G := Col.G;
    Lyrics.LineColor_act.B := Col.B;
    Lyrics.LineColor_act.A := 1;

    Col := Theme.Sing.LyricCurrent;
    Lyrics.LineColor_en.R := Col.R;
    Lyrics.LineColor_en.G := Col.G;
    Lyrics.LineColor_en.B := Col.B;
    Lyrics.LineColor_en.A := 1;

    Col := Theme.Sing.LyricNext;
    Lyrics.LineColor_dis.R := Col.R;
    Lyrics.LineColor_dis.G := Col.G;
    Lyrics.LineColor_dis.B := Col.B;
    Lyrics.LineColor_dis.A := 1;
  end;

  ClearVoiceLyrics;
  SetLength(VoiceLyrics, CurrentSong.VoiceCount);
  for I := 0 to High(VoiceLyrics) do
  begin
    VoiceLyrics[I] := TLyricEngine.Create(0, 0, 1, 1, 0, 0, 1, 1);
    VoiceLyrics[I].FontFamily := Ini.LyricsFont;
    VoiceLyrics[I].FontStyle := Ini.LyricsStyle;
    Col := GetPlayerColor(Ini.PlayerColor[I mod UIni.IMaxPlayerCount]);
    if not Theme.Sing.LyricUsePlayerColors then Col := Theme.Sing.LyricActive;
    VoiceLyrics[I].LineColor_act.R := Col.R;
    VoiceLyrics[I].LineColor_act.G := Col.G;
    VoiceLyrics[I].LineColor_act.B := Col.B;
    VoiceLyrics[I].LineColor_act.A := 1;
    Col := Theme.Sing.LyricCurrent;
    VoiceLyrics[I].LineColor_en.R := Col.R;
    VoiceLyrics[I].LineColor_en.G := Col.G;
    VoiceLyrics[I].LineColor_en.B := Col.B;
    VoiceLyrics[I].LineColor_en.A := 1;
    Col := Theme.Sing.LyricNext;
    VoiceLyrics[I].LineColor_dis.R := Col.R;
    VoiceLyrics[I].LineColor_dis.G := Col.G;
    VoiceLyrics[I].LineColor_dis.B := Col.B;
    VoiceLyrics[I].LineColor_dis.A := 1;
    VoiceLyrics[I].PreviewAlpha := Theme.Sing.VoicePreviewAlpha;
  end;
end;

procedure TScreenSingController.DrawDisplayRole(Role: TDisplayRole);
begin
  if FCalibrating then Exit;
  case Role of
    drLyrics: SingDrawLyrics(true);
    drVideo:
      if Assigned(fCurrentVideo) and not fShowVisualization and not fShowWebCam then
        DrawCurrentVideo;
  end;
end;

procedure TScreenSingController.LayoutVoiceLyrics(AllVoices: boolean);
var
  I, J, FirstPlayer, LocalPlayers, Count, Bank, CenterBank, TrackIndex: integer;
  PlayerBanks: array of integer;
  Used: array[0..1] of boolean;
  AssignedElsewhere, LargeChart: boolean;
  ScreenMasks: TVoiceScreenMasks;
  ScreenBit: byte;
  CenterY: real;
begin
  FirstPlayer := GetFirstPlayerIndexForScreen(PlayersPlay, Screens, ScreenAct);
  LocalPlayers := GetScreenPlayerCount(PlayersPlay, Screens, ScreenAct);
  LargeChart := not AllVoices and (Length(VoiceLyrics) > SongVoicesPerScreen);
  ScreenBit := 1 shl (ScreenAct - 1);
  if LargeChart then
  begin
    SetLength(ScreenMasks, Length(VoiceLyrics));
    for J := 0 to PlayersPlay - 1 do
    begin
      TrackIndex := Player[J].Track;
      ScreenMasks[TrackIndex] := ScreenMasks[TrackIndex] or
        (1 shl (GetPlayerScreen(J, PlayersPlay, Screens) - 1));
    end;
    ScreenMasks := FitVoiceScreens(ScreenMasks, Screens);
  end;
  SetLength(PlayerBanks, LocalPlayers);
  CenterBank := 0;
  for J := 0 to LocalPlayers - 1 do
  begin
    with Statics[screenSingViewRef.PlayerFrameSlots[LocalPlayers, J]].Texture do
      CenterY := Y + H / 2;
    if CenterY < RenderH / 2 - 0.01 then PlayerBanks[J] := 0
    else if CenterY > RenderH / 2 + 0.01 then PlayerBanks[J] := 1
    else
    begin
      PlayerBanks[J] := CenterBank;
      CenterBank := 1 - CenterBank;
    end;
  end;
  SetLength(DisplayedVoices, 0);
  SetLength(DisplayedVoiceBanks, 0);
  VoiceBankCounts[0] := 0;
  VoiceBankCounts[1] := 0;
  for I := 0 to High(VoiceLyrics) do
  begin
    if LargeChart and ((ScreenMasks[I] and ScreenBit) = 0) then Continue;
    Used[0] := false;
    Used[1] := false;
    AssignedElsewhere := false;
    if not AllVoices then
    for J := 0 to PlayersPlay - 1 do
      if Player[J].Track = I then
      begin
        if (J >= FirstPlayer) and (J < FirstPlayer + LocalPlayers) then
          Used[PlayerBanks[J - FirstPlayer]] := true
        else AssignedElsewhere := true;
      end;
    // An unassigned song part must not disappear. Shared voices can appear in both halves.
    if not (Used[0] or Used[1] or AssignedElsewhere) then
    begin
      if VoiceBankCounts[0] <= VoiceBankCounts[1] then Used[0] := true
      else Used[1] := true;
    end;
    // A large chart shows each part once per screen and fits six in each bank.
    if LargeChart then
    begin
      if Used[0] and Used[1] then
      begin
        Used[0] := VoiceBankCounts[0] <= VoiceBankCounts[1];
        Used[1] := not Used[0];
      end;
      if VoiceBankCounts[0] = SongVoicesPerScreen div 2 then
      begin
        Used[0] := false;
        Used[1] := true;
      end
      else if VoiceBankCounts[1] = SongVoicesPerScreen div 2 then
      begin
        Used[0] := true;
        Used[1] := false;
      end;
    end;
    for Bank := 0 to 1 do
      if Used[Bank] then
      begin
        Inc(VoiceBankCounts[Bank]);
        Count := Length(DisplayedVoices);
        SetLength(DisplayedVoices, Count + 1);
        SetLength(DisplayedVoiceBanks, Count + 1);
        DisplayedVoices[Count] := I;
        DisplayedVoiceBanks[Count] := Bank;
      end;
  end;
end;

procedure TScreenSingController.PositionVoiceLyrics(DisplayIndex: integer);
var
  I, Count, Columns, Rows, Bank, Cell: integer;
  X, Y, W, H, Gutter: real;
  Engine: TLyricEngine;
begin
  Engine := VoiceLyrics[DisplayedVoices[DisplayIndex]];
  Bank := DisplayedVoiceBanks[DisplayIndex];
  Count := VoiceBankCounts[Bank];
  GetVoiceGrid(Count * 2, Columns, Rows);
  Cell := 0;
  for I := 0 to DisplayIndex - 1 do
    if DisplayedVoiceBanks[I] = Bank then Inc(Cell);
  Engine.Compact := Count > 1;
  if Bank = 0 then
  begin
    X := Theme.LyricBarDuetP1.UpperX;
    Y := Theme.LyricBarDuetP1.UpperY;
    W := Theme.LyricBarDuetP1.UpperW;
    H := Theme.LyricBarDuetP1.LowerY + Theme.LyricBarDuetP1.LowerH - Y;
  end
  else
  begin
    X := Theme.LyricBarDuetP2.UpperX;
    Y := Theme.LyricBarDuetP2.UpperY;
    W := Theme.LyricBarDuetP2.UpperW;
    H := Theme.LyricBarDuetP2.LowerY + Theme.LyricBarDuetP2.LowerH - Y;
  end;
  Gutter := 0;
  if Theme.Sing.VoiceLabelVisible then Gutter := Theme.Sing.VoiceLabelGutter;
  Engine.UpperLineX := X + (Cell mod Columns) * W / Columns + Gutter;
  Engine.UpperLineY := Y + (Cell div Columns) * H / Rows;
  Engine.UpperLineW := Max(1, W / Columns - Gutter - Theme.Sing.VoiceCellPadding);
  Engine.UpperLineH := H / Rows;
  Engine.LowerLineX := Engine.UpperLineX;
  Engine.LowerLineW := Engine.UpperLineW;
  Engine.LowerLineY := Engine.UpperLineY;
  Engine.LowerLineH := Engine.UpperLineH;
  if not Engine.Compact then
  begin
    Engine.UpperLineH := H / 2;
    Engine.LowerLineY := Y + H / 2;
    Engine.LowerLineH := H / 2;
  end;
  Engine.UpdateLineMetrics;
end;

procedure TScreenSingController.CalculateStartTime;
var
  I, J, StartBeat: integer;
begin
  StartBeat := MaxInt;
  for I := Low(CurrentSong.Tracks) to High(CurrentSong.Tracks) do
    for J := 0 to High(CurrentSong.Tracks[I].Lines) do
      if Length(CurrentSong.Tracks[I].Lines[J].Notes) > 0 then
      begin
        StartBeat := Min(StartBeat, CurrentSong.Tracks[I].Lines[J].Notes[0].StartBeat);
        Break;
      end;
  if StartBeat = MaxInt then StartBeat := 0;
  fFirstNote := (CurrentSong.GAP / 1000) + ((StartBeat * 60) / CurrentSong.BPM);
  if ((fFirstNote - CurrentSong.Start) < MINIMUM_START_TIME) then
    fStartTime := fFirstNote - MINIMUM_START_TIME
  else
    fStartTime := CurrentSong.Start;
end;

procedure TScreenSingController.AnnounceRemoteSongStarted;
var I: integer;
begin
  for I := 0 to High(Player) do Player[I].InputSource := Ord(PlayerInputSource(I));
  Audience.Reset;
  Inc(RemoteSongSeq);
  LastRemoteScoreSnapshotTick := 0;
  RemoteBridgeIPC.SendSongStarted(
    RemoteSongSeq,
    CatSongs.Selected,
    RemoteMediaStartUs,
    RemoteSongDurationUs,
    CurrentSong.Title,
    CurrentSong.Artist
  );
  RemoteBridgeIPC.SendGameState('singing', RemoteSongSeq, 0);
  SendRemoteScoreSheet;
  SendRemoteLyrics;
  SendRemoteScoreSnapshot(true);
  Audience.Start(fStartTime);
end;

procedure TScreenSingController.AnnounceRemoteSongPaused;
begin
  Audience.Pause;
  if (RemoteSongSeq > 0) then
  begin
    RemoteBridgeIPC.SendSongPaused(RemoteSongSeq, RemoteMediaStartUs, RemoteSongDurationUs);
    RemoteBridgeIPC.SendGameState('paused', RemoteSongSeq, 0);
  end;
end;

procedure TScreenSingController.AnnounceRemoteSongResumed;
begin
  if (RemoteSongSeq > 0) then
  begin
    RemoteBridgeIPC.SendSongResumed(RemoteSongSeq, RemoteMediaStartUs, RemoteSongDurationUs);
    RemoteBridgeIPC.SendGameState('singing', RemoteSongSeq, 0);
  end;
end;

procedure TScreenSingController.AnnounceRemoteSongEnded;
var I: integer; Source: TPlayerInputSource;
begin
  for I := 0 to High(Player) do
  begin
    Source := PlayerInputSource(I);
    if Source <> pisNone then Player[I].InputSource := Ord(Source);
  end;
  if (RemoteSongSeq > 0) then
  begin
    SendRemoteScoreSnapshot(true);
    RemoteBridgeIPC.SendSongEnded(RemoteSongSeq, RemoteMediaStartUs, RemoteSongDurationUs);
    RemoteBridgeIPC.SendGameState('song_ended', RemoteSongSeq, 0);
  end;
end;

procedure TScreenSingController.AnnounceRemoteSongPosition(const Reason: UTF8String);
var HostStateUs: int64;
begin
  if (RemoteSongSeq <= 0) then
    Exit;

  HostStateUs := GetTickCount64 * 1000;
  RemoteBridgeIPC.SendJsonMessage(
    '{"type":"song.position","protocol":1' +
    ',"hostStateUs":' + IntToStr(HostStateUs) +
    ',"songSeq":' + IntToStr(RemoteSongSeq) +
    ',"mediaStartUs":' + IntToStr(RemoteMediaStartUs) +
    ',"durationUs":' + IntToStr(RemoteSongDurationUs) +
    ',"reason":"' + RemoteJsonEscape(Reason) + '"' +
    '}'
  );
end;

function TScreenSingController.ShowsRemoteLyrics: boolean;
begin
  Result := not Party.bPartyGame or ShowsLyrics;
end;

procedure TScreenSingController.SendRemoteLyrics;
var
  TrackIndex, I, CaptureOffsetMs: integer;
  RestUntilUs: int64;
  VoiceAssignments: string;
  LineIndex: integer;
  NoteIndex: integer;
  TracksJson: string;
  Track: TJSONObject;
  Notes: TRemoteLyricNotes;
  Note: PLineFragment;
  LyricText: UTF8String;
  Concealed: boolean;
begin
  if (RemoteSongSeq <= 0) or (Length(CurrentSong.Tracks) = 0) then
    Exit;

  FRemoteLyricsVisible := ShowsRemoteLyrics;
  TracksJson := '[';
  for TrackIndex := 0 to High(CurrentSong.Tracks) do
  begin
    if (TrackIndex > 0) then
      TracksJson := TracksJson + ',';

    LineIndex := CurrentSong.Tracks[TrackIndex].CurrentLine;
    Concealed := not FRemoteLyricsVisible or (Party.bPartyGame and (TrackIndex = 0) and
      (LineIndex >= 0) and (LineIndex < Length(FHiddenLyricLines)) and
      FHiddenLyricLines[LineIndex]);
    if (LineIndex >= 0) and (LineIndex <= CurrentSong.Tracks[TrackIndex].High) then
      LyricText := CurrentSong.Tracks[TrackIndex].Lines[LineIndex].Lyric
    else
      LyricText := '';

    Notes := nil;
    RestUntilUs := 0;
    if (LineIndex >= 0) and (LineIndex < CurrentSong.Tracks[TrackIndex].High) and
       (CurrentSong.Tracks[TrackIndex].Lines[LineIndex + 1].HighNote >= 0) then
      RestUntilUs := Round(GetTimeFromBeat(CurrentSong.Tracks[TrackIndex].Lines[LineIndex + 1].Notes[0].StartBeat) * 1000000);
    if (LineIndex >= 0) and (LineIndex <= CurrentSong.Tracks[TrackIndex].High) then
    begin
      SetLength(Notes, CurrentSong.Tracks[TrackIndex].Lines[LineIndex].HighNote + 1);
      for NoteIndex := 0 to CurrentSong.Tracks[TrackIndex].Lines[LineIndex].HighNote do
      begin
        Note := @CurrentSong.Tracks[TrackIndex].Lines[LineIndex].Notes[NoteIndex];
        Notes[NoteIndex].Text := Note.Text;
        Notes[NoteIndex].StartUs := Round(GetTimeFromBeat(Note.StartBeat) * 1000000);
        Notes[NoteIndex].EndUs := Round(GetTimeFromBeat(Note.StartBeat + Note.Duration) * 1000000);
        Notes[NoteIndex].Pitched := not Note.ScoreExcluded and not IsUnpitchedNote(Note.NoteType);
      end;
    end;
    Track := RemoteLyricTrack(TrackIndex, LineIndex, RestUntilUs, LyricText, Notes, Concealed);
    try
      TracksJson := TracksJson + Track.AsJSON;
    finally
      Track.Free;
    end;
  end;
  TracksJson := TracksJson + ']';

  VoiceAssignments := '[';
  for I := 0 to High(Player) do
  begin
    if I > 0 then VoiceAssignments := VoiceAssignments + ',';
    TrackIndex := 0;
    if CurrentSong.isDuet then TrackIndex := Player[I].Track;
    CaptureOffsetMs := ConfiguredPhoneCaptureOffsetMs(I);
    if CaptureOffsetMs = UnavailablePhoneCaptureOffset then
      CaptureOffsetMs := Ini.MicDelay + ConfiguredPlayerDelayMs(I);
    VoiceAssignments := VoiceAssignments + '{"slot":' + IntToStr(I + 1) +
      ',"track":' + IntToStr(TrackIndex) + ',"thresholdShiftUs":' +
        IntToStr(Round((LyricsState.StartTime - CurrentSong.GAP + CaptureOffsetMs) * 1000)) + '}';
  end;
  VoiceAssignments := VoiceAssignments + ']';

  RemoteBridgeIPC.SendJsonMessage(
    '{"type":"song.lyrics","protocol":1' +
    ',"songSeq":' + IntToStr(RemoteSongSeq) +
    ',"mediaStartUs":' + IntToStr(RemoteMediaStartUs) +
    RemoteScoringClockFields +
    ',"playerTracks":' + VoiceAssignments +
    ',"tracks":' + TracksJson +
    '}'
  );
end;

procedure TScreenSingController.SendRemoteScoreSheet;
var
  TrackIndex: integer;
  LineIndex: integer;
  NoteIndex: integer;
  Beat: integer;
  TracksJson: string;
  BeatsJson: string;
  NeedComma: boolean;
  Note: PLineFragment;
begin
  if (RemoteSongSeq <= 0) or (Length(CurrentSong.Tracks) = 0) then
    Exit;

  TracksJson := '[';
  for TrackIndex := 0 to High(CurrentSong.Tracks) do
  begin
    if (TrackIndex > 0) then
      TracksJson := TracksJson + ',';

    BeatsJson := '[';
    NeedComma := false;
    for LineIndex := 0 to CurrentSong.Tracks[TrackIndex].High do
    begin
      for NoteIndex := 0 to CurrentSong.Tracks[TrackIndex].Lines[LineIndex].HighNote do
      begin
        Note := @CurrentSong.Tracks[TrackIndex].Lines[LineIndex].Notes[NoteIndex];
        if (Note.NoteType = ntFreestyle) or (Note.Duration <= 0) then
          Continue;

        for Beat := Note.StartBeat to Note.StartBeat + Note.Duration - 1 do
        begin
          if NeedComma then
            BeatsJson := BeatsJson + ',';
          NeedComma := true;
          BeatsJson := BeatsJson +
            '[' + IntToStr(Beat) +
            ',' + IntToStr(Note.Tone) +
            ',' + IntToStr(Ord(Note.NoteType)) +
            ']';
        end;
      end;
    end;
    BeatsJson := BeatsJson + ']';

    TracksJson := TracksJson +
      '{"track":' + IntToStr(TrackIndex) +
      ',"beats":' + BeatsJson +
      '}';
  end;
  TracksJson := TracksJson + ']';

  RemoteBridgeIPC.SendJsonMessage(
    '{"type":"score.sheet"' +
    ',"tracks":' + TracksJson +
    '}'
  );
end;

procedure TScreenSingController.SendRemoteScoreSnapshot(Force: boolean);
var
  Tick: cardinal;
  I: integer;
  PlayersJson: string;
begin
  if (RemoteSongSeq <= 0) then
    Exit;

  Tick := SDL_GetTicks;
  if (not Force) and (Tick - LastRemoteScoreSnapshotTick < REMOTE_SCORE_SNAPSHOT_MS) then
    Exit;

  LastRemoteScoreSnapshotTick := Tick;
  PlayersJson := '[';
  for I := 0 to High(Player) do
  begin
    if (I > 0) then
      PlayersJson := PlayersJson + ',';
    PlayersJson := PlayersJson +
      '{"slot":' + IntToStr(I + 1) +
      ',"score":' + IntToStr(Player[I].ScoreInt) +
      ',"scoreLine":' + IntToStr(Player[I].ScoreLineInt) +
      ',"scoreGolden":' + IntToStr(Player[I].ScoreGoldenInt) +
      ',"scoreTotal":' + IntToStr(Player[I].ScoreTotalInt) +
      ',"phonePitchedMs":' + IntToStr(Player[I].PhonePitchedMs) +
      ',"phoneAboveHalfMs":' + IntToStr(Player[I].PhoneAboveHalfMs) +
      ',"phoneBoostMisses":' + IntToStr(Player[I].PhoneBoostMisses) +
      '}';
  end;
  PlayersJson := PlayersJson + ']';

  RemoteBridgeIPC.SendJsonMessage(
    '{"type":"score.snapshot","protocol":1' +
    RemoteAudioSourceField +
    RemoteScoringClockFields +
    ',"songSeq":' + IntToStr(RemoteSongSeq) +
    ',"mediaStartUs":' + IntToStr(RemoteMediaStartUs) +
    ',"durationUs":' + IntToStr(RemoteSongDurationUs) +
    ',"players":' + PlayersJson +
    '}'
  );
end;

function TScreenSingController.RemoteMediaStartUs: int64;
begin
  Result := Round(AudioPlayback.Position * 1000000);
  if (Result < 0) then
    Result := 0;
end;

function TScreenSingController.RemoteSongDurationUs: int64;
var
  Duration: real;
begin
  Duration := LyricsState.TotalTime;
  if (Duration <= 0) and Assigned(AudioPlayback) then
    Duration := AudioPlayback.Length;
  Result := Round(Duration * 1000000);
  if (Result < 0) then
    Result := 0;
end;

procedure TScreenSingController.ClearSettings;
var DisplayOptions: TContinuousDisplay;
begin
  SetPerformanceEffects(false, false, false, false);
  Settings.Finish := False;
  Settings.LyricsVisible := True;
  Settings.TimeBarVisible := True;
  UpdatePlayerVisibility;
  if Assigned(ScreenContinuousPlayback) and (ScreenSong.Mode = smNormal) then
  begin
    DisplayOptions := ContinuousDisplay(PlayersPlay > 0,
      ScreenContinuousPlayback.SongDisplay, ScreenContinuousPlayback.SingingDisplay);
    Settings.LyricsVisible := DisplayOptions.Lyrics;
    Settings.TimeBarVisible := DisplayOptions.Progress;
  end;
end;

procedure TScreenSingController.UpdatePlayerVisibility;
var DisplayOptions: TContinuousDisplay;
begin
  DisplayOptions := ContinuousDisplay(PlayersPlay > 0, 0, 0);
  if Assigned(ScreenContinuousPlayback) and (ScreenSong.Mode = smNormal) then
    DisplayOptions := ContinuousDisplay(PlayersPlay > 0,
      ScreenContinuousPlayback.SongDisplay, ScreenContinuousPlayback.SingingDisplay);
  AllNotesVisible(DisplayOptions.Notes);
  Settings.InputVisible := DisplayOptions.Notes;
  Settings.OscilloscopeVisible := Boolean(Ini.Oscilloscope) and DisplayOptions.Notes;
  Settings.ScoresVisible := DisplayOptions.PlayerInfo;
  Settings.AvatarsVisible := DisplayOptions.PlayerInfo;
  Settings.FeedbackVisible := DisplayOptions.Feedback;
end;

procedure TScreenSingController.AllNotesVisible(visible: boolean);
var
  I: integer;
begin
  for I := 0 to High(ScreenSing.Settings.NotesVisible) do begin
    ScreenSing.Settings.NotesVisible[I] := visible;
  end;
end;

{ applies changes of settings record }
procedure TScreenSingController.ApplySettings;
begin
  //
end;

function TScreenSingController.AudienceCaption: UTF8String;
begin
  Result := Audience.Caption;
end;

procedure TScreenSingController.SendAudienceCue(const Phase, Caption: UTF8String; OnlyTeam: integer);
begin
  SendSongAudienceCue(RemoteSongSeq, Phase, Caption, OnlyTeam);
end;

procedure TScreenSingController.SetPerformanceEffects(HideLyrics, HideNotes, MuteMusic, MuteVocals: boolean);
begin
  if HideNotes and not FHidePerformanceNotes and Assigned(GoldenRec) then
    GoldenRec.KillAll;
  FHidePerformanceLyrics := HideLyrics;
  FHidePerformanceNotes := HideNotes;
  if Assigned(AudioPlayback) then AudioPlayback.SetPerformanceMute(MuteMusic, MuteVocals);
end;

function TScreenSingController.ShowsLyrics: boolean;
begin
  Result := Settings.LyricsVisible and not FHidePerformanceLyrics and not Audience.HidesLyrics;
end;

function TScreenSingController.ShowsNotes(PlayerIndex: integer): boolean;
begin
  Result := Settings.NotesVisible[PlayerIndex] and not FHidePerformanceNotes;
end;

procedure TScreenSingController.SetHiddenLyricLines(const Lines: TLyricLineMask);
begin
  FHiddenLyricLines := Lines;
  if Assigned(Lyrics) then Lyrics.SetHiddenLines(Lines);
  if (Length(VoiceLyrics) > 0) and Assigned(VoiceLyrics[0]) then
    VoiceLyrics[0].SetHiddenLines(Lines);
end;

procedure TScreenSingController.EndSong;
begin
  SetPerformanceMessage('');
  Settings.Finish := True;
end;

procedure TScreenSingController.OnHide;
begin
  AudioInputProcessor.Sound[0].MonitorRap(false);
  FWaitingForVocals := false;
  if Display.NextScreen <> @ScreenName then AudioPlayback.PrepareVocals(nil, 0);
  if FCalibrating then
  begin
    ScreenName.CloseDelayMeasurement;
    FCalibrating := false;
    AudioInput.CaptureStop;
  end;
  DiscardTake;
  RestoreKey;
  Audience.Reset;
  if LyricsState.Tempo.Active then
  begin
    if AudioPlayback.TempoPlan.Active then AudioPlayback.Close;
    LyricsState.SetSyncSource(nil);
    LyricsState.Tempo := Default(TPartyTempo);
  end;
  RestoreMedleyRange;
  if (ScreenSong.Mode = smMedley) and Party.bPartyGame then
    ScreenSong.Mode := smPartyClassic;
  SetPerformanceEffects(false, false, false, false);
  SetPerformanceMessage('');
  SetHiddenLyricLines(nil);
  StopSingClicks;
  RemoteBridgeIPC.SendJsonMessage(
    '{"type":"audio.stop","protocol":1,"reason":"sing_screen_left"}'
  );


  // close video files
  fVideoClip := nil;
  fCurrentVideo := nil;

  // background texture
  FreeAndNil(Tex_Background);
  if fShowWebcam then
        begin
          Webcam.Release;
          fShowWebCam:=false;
        end;
  Background.OnFinish;
  Display.SetCursor;
end;

function TScreenSingController.Draw: boolean;
var
  RapPercent: integer;
  ErrorKey: string;
begin
  if FWaitingForVocals then
  begin
    if not FadeOut and not AudioPlayback.BufferingVocals(fFirstNote - fStartTime) then
    begin
      FWaitingForVocals := false;
      screenSingViewRef.CloseMessage;
      StartLoadedSong;
    end;
    if FWaitingForVocals then
    begin
      Background.Draw;
      screenSingViewRef.FadeMessage;
      Exit(true);
    end;
  end;
  if FCalibrating then
  begin
    ScreenName.UpdateDelayMeasurement;
    Exit(true);
  end;
  if not Paused and not FadeOut and Assigned(AudioInputProcessor.Sound[0].RapTiming) then
  begin
    RapPercent := AudioInputProcessor.Sound[0].RapTiming.TakeScore;
    if (RapPercent >= 0) and not FPerformanceMessageVisible then
      screenSingViewRef.WriteMessage(Language.Translate('SING_OPTIONS_ADVANCED_SCORE_WEIGHT_RAP') +
        ' ' + IntToStr(RapPercent) + '%');
  end;
  RepeatPracticePhrase;
  if ShowFinish and not FadeOut and not Settings.Finish and Party.IsLegacyTeamDuel then
    FPartyHandoff.AdvanceLegacy(LyricsState.GetCurrentTime, Scores, SetPerformanceMessage);
  Audience.Update(not (Paused or FadeOut), PlaybackSeeked);
  if not FadeOut and (FRemoteLyricsVisible <> ShowsRemoteLyrics) then SendRemoteLyrics;
  if fShowWebcam then
  begin
    ErrorKey := Webcam.CaptureErrorKey;
    if ErrorKey <> '' then
    begin
      Webcam.Release;
      fShowWebcam := false;
      SyncBackgroundVideo;
      ScreenPopupError.ShowPopup(Language.Translate(ErrorKey));
    end;
  end;
  SendRemoteScoreSnapshot(false);
  Result := true;
  if not ScreenContinuousPlayback.Session.Active or
    (ScreenContinuousPlayback.Session.Stage <> psAdvance) then
    Result := screenSingViewRef.Draw();
  if Display.CurrentScreen = @ScreenSing then ScreenContinuousPlayback.Update;

end;

function TScreenSingController.PartyTempoCaption: UTF8String;
var
  Seconds: integer;
  Key, Rate: UTF8String;
begin
  Result := '';
  if FadeOut or ScoringTailActive or not LyricsState.Tempo.Active then Exit;
  case LyricsState.Tempo.Status(LyricsState.GetCurrentTime, Seconds) of
    1: if LyricsState.Tempo.KeyEnd > 0 then Key := 'PARTY_KEY_WARNING'
       else if LyricsState.Tempo.Rate > 1 then Key := 'PARTY_SPEED_FASTER'
       else Key := 'PARTY_SPEED_SLOWER';
    2: if LyricsState.Tempo.KeyEnd > 0 then Key := 'PARTY_KEY_ACTIVE' else Key := 'PARTY_SPEED_ACTIVE';
  else
    Exit;
  end;
  if LyricsState.Tempo.Rate > 1 then Rate := '1.15' else Rate := '0.85';
  Result := StringReplace(Language.Translate(Key), '{seconds}', IntToStr(Seconds), [rfReplaceAll]);
  Result := StringReplace(Result, '{rate}', Rate, [rfReplaceAll]);
end;

function TScreenSingController.FinishedMusic: boolean;
begin
  Result := AudioPlayback.Finished;
end;

function TScreenSingController.PerformanceComplete: boolean;
begin
  if FPartyReachedChartEnd then Exit(true);
  if (ScreenSong.Mode = smMedley) and Party.bPartyGame then Exit(FPartyMedleyComplete);
  Result := SungToEnd and not PlaybackSeeked and not Settings.Finish and not PracticeLoop.HasEnd and
    (FinishedMusic or ((CurrentSong.Finish > 0) and
      (LyricsState.GetCurrentTime * 1000 >= CurrentSong.Finish)));
end;

function TScreenSingController.PartySingingRoundComplete: boolean;
begin
  Result := PerformanceComplete or
    ((ScreenSong.Mode <> smMedley) and Settings.Finish and
     not PlaybackSeeked and not PracticeLoop.HasEnd);
end;

procedure TScreenSingController.DispatchPartyLines(AtSongEnd: boolean);
begin
  if FadeOut or PlaybackSeeked or Settings.Finish or PracticeLoop.HasEnd or
     not Party.HasLineCheckpoint then Exit;
  PartyLineCheckpoints.Dispatch(NumEmptySentences, AtSongEnd, OnSentenceEnd, Settings.Finish);
end;

procedure TScreenSingController.ResumeAfterScoringTail;
begin
  if not ScoringTailActive then Exit;
  ScoringTailActive := false;
  if LyricsState.Tempo.Active or (Ini.SyncTo = Ord(stMusic)) then
    LyricsState.SetSyncSource(fMusicSync, LyricsState.Tempo.Active);
  if Ini.SyncTo = Ord(stLyrics) then AudioPlayback.SetSyncSource(fLyricsSync);
  if not Paused then AudioPlayback.Play;
end;

function TScreenSingController.HasPendingDelayedScoring(EndBeat: integer;
  WaitForBeatMidpoint: boolean): boolean;
var
  PlayerIndex, TrackIndex, LineIndex, LastBeat, TargetBeat: integer;
begin
  Result := false;
  for PlayerIndex := 0 to PlayersPlay - 1 do
  begin
    if not Player[PlayerIndex].DetectionReady or
      (not WaitForBeatMidpoint and not Player[PlayerIndex].LocalCaptureWindowPending and
       (Ini.MicDelay + Player[PlayerIndex].DetectionDelay <= 0)) then Continue;
    TrackIndex := 0;
    if CurrentSong.isDuet then
      TrackIndex := Player[PlayerIndex].Track;
    LastBeat := Low(integer);
    for LineIndex := 0 to CurrentSong.Tracks[TrackIndex].High do
      with CurrentSong.Tracks[TrackIndex].Lines[LineIndex] do
        if HighNote >= 0 then
          LastBeat := Max(LastBeat, Notes[HighNote].StartBeat + Notes[HighNote].Duration);
    TargetBeat := Min(LastBeat, EndBeat);
    if Player[PlayerIndex].DetectionBeat < TargetBeat then
      Exit(true);
  end;
end;

function TScreenSingController.ContinueDelayedScoring: boolean;
var EndTime: real;
begin
  Result := false;
  if Settings.Finish or FadeOut then Exit;
  EndTime := AudioPlayback.Length;
  if CurrentSong.Finish > 0 then
    EndTime := Min(EndTime, CurrentSong.Finish / 1000);
  if ScreenSong.Mode = smMedley then
    EndTime := Min(EndTime, MedleyEnd);
  ScoringTailEndBeat := Min(Floor(GetMidBeat(EndTime - CurrentSong.Gap / 1000)), LastPracticeBeat);
  Result := HasPendingDelayedScoring(ScoringTailEndBeat);
  if not Result then Exit;
  if Paused then Exit;
  if not ScoringTailActive then
  begin
    ScoringTailActive := true;
    // Let scoring catch up independently of playback. A song with an explicit
    // finish point can still have audio to carry into the results screens.
    // ScoringTailEndBeat keeps that audio from extending the scoring range.
    AudioPlayback.SetSyncSource(nil);
    LyricsState.SetSyncSource(nil);
    LyricsState.SetCurrentTime(EndTime);
    LyricsState.Start;
  end;
  Sing(Self);
end;

function TScreenSingController.PartySpeedHighscoresAllowed: boolean;
begin
  Result := not FPartySpeedRound or (FPartySpeedHighscores and PerformanceComplete);
end;

function TScreenSingController.LocalHighscoresAllowed: boolean;
begin
  if AudienceRoundKind = pakChallenge then Exit(false);
  if FPartyHighscoreDecision then Exit(FPartyHighscoreAllowed);
  if not PartySpeedHighscoresAllowed then Exit(false);
  if Length(TeamOutcome.Rows) > 0 then Exit(false);
  Result := (PlayersPlay > 0) and SungToEnd and not PlaybackSeeked and not PracticeLoop.HasEnd and
    ((ScreenSong.Mode = smNormal) or
     ((ScreenSong.Mode in [smPartyClassic, smPartyFree]) and not CurrentSong.isDuet and
      Party.LocalHighscoresEnabled));
  if Result and (ScreenSong.Mode in [smPartyClassic, smPartyFree]) and Party.HasLineCheckpoint then
    Result := Party.RawHighscoresEnabled and PerformanceComplete and
      (CurrentSong.VoiceCount = 1) and HasStandardScoreFactors;
end;

function TScreenSingController.IndividualSavePending: boolean;
begin
  Result := Party.bPartyGame and (FPartyIndividualSaveRound > 0) and
    (FPartyIndividualSaveRound = Party.CurrentRound + 1);
end;

procedure TScreenSingController.DecideIndividualSave(Allowed: boolean);
begin
  if not IndividualSavePending then Exit;
  FPartyIndividualSaveRound := 0;
  if Allowed then SaveLocalScores;
end;

procedure TScreenSingController.Finish;
var
  I, J:     integer;
  len, num: integer;
  PartyMedleyClipComplete: boolean;

begin
  if ScreenContinuousPlayback.Session.Active and
    (ScreenContinuousPlayback.Session.Stage <> psSong) then Exit;
  if FadeOut then Exit;
  Audience.Finish(not Paused);
  SetPerformanceEffects(false, false, false, false);
  AnnounceRemoteSongEnded;
  Log.LogStatus('TScreenSingController.Finish', 'TScreenSingController.Finish');
  if PlayersPlay > 0 then
  begin
    AudioInputProcessor.RememberPhoneDelays;
    AudioInput.CaptureStop;
  end;

  AudioPlayback.SetSyncSource(nil);

  if PerformanceComplete then DispatchPartyLines(true);
  if (ScreenSong.Mode in [smPartyClassic, smPartyFree]) and PartySingingRoundComplete then
    TeamOutcome.Capture(Scores);
  if Party.bPartyGame then
  begin
    // Keep the same decision when leaving the highscore screen after round commit.
    FPartyHighscoreAllowed := LocalHighscoresAllowed;
    FPartyHighscoreDecision := true;
    if FPartyHighscoreAllowed and (Party.HighscorePolicy = PartyHighscoreAsk) then
    begin
      FPartyHighscoreAllowed := false;
      if PerformanceComplete then
        for I := 0 to PlayersPlay - 1 do
          if (Player[I].ScoreTotalInt > 0) and (Party.CurrentSingerName(I) <> '') then
          begin
            FPartyIndividualSaveRound := Party.CurrentRound + 1;
            Break;
          end;
    end;
  end;
  if LocalHighscoresAllowed then
  begin
    SaveLocalScores;

    if (ScreenSong.Mode = smNormal) and (Length(DllMan.Websites) > 0) then
    begin
      AutoSendScore;
      AutoSaveScore;
    end;
  end;

  if Ini.ShowRapScore = 1 then
    for I := 0 to PlayersPlay - 1 do
      Player[I].CollectUnpitchedScore(ScreenSong.Mode = smMedley);

  // Keep the chart and medley boundaries available after stopping the lyric clock.
  FPartyReachedChartEnd := (Party.bPartyGame or (ScreenSong.Mode = smPartyTournament)) and
    (CurrentSong.Finish > 0) and PerformanceComplete;
  PartyMedleyClipComplete := (ScreenSong.Mode = smMedley) and Party.bPartyGame and
    (LyricsState.GetCurrentTime >= GetTimeFromBeat(CurrentSong.Medley.EndBeat));
  LyricsState.Stop();
  LyricsState.SetSyncSource(nil);

  // kill all stars and effects
  GoldenRec.KillAll;

  SetFontItalic(false);

  if ScreenSong.Mode = smMedley then
  begin
    if not FadeOut then
    begin
      if Party.bPartyGame and (FPartyMedleyFailed or PlaybackSeeked or Settings.Finish or
         not PartyMedleyClipComplete) then
      begin
        Party.CallAfterSing;
        FadeOut := true;
        Exit;
      end;
      if Length(PlaylistMedley.Stats) = 0 then
        UpdateMedleyStats(false);

      for I := 0 to PlayersPlay - 1 do
        PlaylistMedley.Stats[Length(PlaylistMedley.Stats) - 1].Player[I] := Player[I];

      Inc(PlaylistMedley.CurrentMedleySong);
      if PlaylistMedley.CurrentMedleySong <= PlaylistMedley.NumMedleySongs then
      begin
        LoadNextSong;
      end
      else
      begin
        //build sums
        len := Length(PlaylistMedley.Stats);
        num := PlaylistMedley.NumPlayer;

        SetLength(PlaylistMedley.Stats, len + 1);
        SetLength(PlaylistMedley.Stats[len].Player, num);
        for I := 0 to num - 1 do
        begin
          PlaylistMedley.Stats[len].Player[I].Name := PlaylistMedley.Stats[0].Player[I].Name;
          PlaylistMedley.Stats[len].Player[I].Level := PlaylistMedley.Stats[0].Player[I].Level;
          PlaylistMedley.Stats[len].Player[I].TeamID := PlaylistMedley.Stats[0].Player[I].TeamID;
          PlaylistMedley.Stats[len].Player[I].PlayerID := PlaylistMedley.Stats[0].Player[I].PlayerID;
          PlaylistMedley.Stats[len].Player[I].HighNote := -1;
          PlaylistMedley.Stats[len].Player[I].LengthNote := 0;
          SetLength(PlaylistMedley.Stats[len].Player[I].Note, 0);
          PlaylistMedley.Stats[len].Player[I].ResetScores;
        end;

        for J := 0 to len - 1 do
        begin
          for I := 0 to num - 1 do
          begin
            with PlaylistMedley.Stats[len].Player[I].Unpitched do
            begin
              HasRap := HasRap or PlaylistMedley.Stats[J].Player[I].Unpitched.HasRap;
              HasFreestyle := HasFreestyle or PlaylistMedley.Stats[J].Player[I].Unpitched.HasFreestyle;
              Regular := Regular + PlaylistMedley.Stats[J].Player[I].Unpitched.Regular / len;
              Golden := Golden + PlaylistMedley.Stats[J].Player[I].Unpitched.Golden / len;
            end;
            PlaylistMedley.Stats[len].Player[I].Score :=
              PlaylistMedley.Stats[len].Player[I].Score +
              PlaylistMedley.Stats[J].Player[I].Score;

            PlaylistMedley.Stats[len].Player[I].ScoreLine :=
              PlaylistMedley.Stats[len].Player[I].ScoreLine +
              PlaylistMedley.Stats[J].Player[I].ScoreLine;

            PlaylistMedley.Stats[len].Player[I].ScoreGolden :=
              PlaylistMedley.Stats[len].Player[I].ScoreGolden +
              PlaylistMedley.Stats[J].Player[I].ScoreGolden;
          end; //of for I
        end; //of for J

        //build mean on sum
        for I := 0 to num - 1 do
        begin
          PlaylistMedley.Stats[len].Player[I].Score := round(
            PlaylistMedley.Stats[len].Player[I].Score / len);

          PlaylistMedley.Stats[len].Player[I].ScoreLine := round(
            PlaylistMedley.Stats[len].Player[I].ScoreLine / len);

          PlaylistMedley.Stats[len].Player[I].ScoreGolden := round(
            PlaylistMedley.Stats[len].Player[I].ScoreGolden / len);
        end;

        if Party.bPartyGame then
        begin
          for I := 0 to num - 1 do Player[I] := PlaylistMedley.Stats[len].Player[I];
          FPartyMedleyComplete := true;
        end;
        if Party.bPartyGame then
          Party.CallAfterSing
        else
        begin
          PrepareScoreScreen;
          FadeTo(@ScreenScore);
        end;
        FadeOut := true;
      end;
    end;
  end
  else
  begin
    SetLength(PlaylistMedley.Stats, 1);
    SetLength(PlaylistMedley.Stats[0].Player, PlayersPlay);
    for I := 0 to PlayersPlay - 1 do
      PlaylistMedley.Stats[0].Player[I] := Player[I];

    PlaylistMedley.Stats[0].SongArtist := CurrentSong.Artist;
    PlaylistMedley.Stats[0].SongTitle := CurrentSong.Title;

    if not FadeOut then
    begin
      // single song mode -> quit instead of showing the score screen, unless asked for
      if Params.Song.IsSet and not Params.ShowScores then
      begin
        Display.Fade := 0;
        Display.NextScreenWithCheck := nil;
        Display.CheckOK := true;
      end
      else if ScreenContinuousPlayback.Session.Active then
        ScreenContinuousPlayback.SongFinished
      else if PlayersPlay = 0 then
        FadeTo(@ScreenSong)
      // Explicit -showscores takes precedence over a saved Skip policy.
      else if not Params.Song.IsSet and (ScreenSong.Mode = smNormal) and
        ScreenContinuousPlayback.BeginNormalResults then
      begin
        // The configured result policy owns the transition.
      end
      else if Length(TeamOutcome.Rows) > 0 then
      begin
        Party.CompleteSingingRound;
        PrepareScoreScreen;
        FadeTo(@ScreenScore);
      end
      else if Party.bPartyGame or (ScreenSong.Mode = smPartyTournament) then
        Party.CallAfterSing
      else
      begin
        PrepareScoreScreen;
        FadeTo(@ScreenScore);
      end;
    end;

    FadeOut := true;
  end;

end;

procedure TScreenSingController.OnSentenceEnd(Track: integer; SentenceIndex: cardinal; OnlyPlayer: integer; ShowEffects: boolean); //ToDo: split and redo
var
  PlayerIndex: integer;
  CurrentPlayer: PPLayer;
  CurrentScore: real;
  Line:      PLine;
  LinePerfection: real;  // perfection of singing performance on the current line
  LineScore: real;
  LineBonus, BonusChange: real;
  MaxSongScore: integer; // max. points for the song (without line bonus)
  MaxLineScore: real;    // max. points for the current line
begin
  Line := @CurrentSong.Tracks[Track].Lines[SentenceIndex];
  if ShowEffects and (PlayersPlay = 1) and (Track = Player[0].Track) and (OnlyPlayer <= 0) then
    SubmitRapLine(Line^);

  // check for empty sentence
  if Line.ScoreValue <= 0 then
    Exit;

  // set max song score
  MaxSongScore := MAX_SONG_SCORE - MAX_SONG_LINE_BONUS;

  // Note: ScoreValue is the sum of all note values of the song
  MaxLineScore := MaxSongScore * (Line.ScoreValue / CurrentSong.Tracks[Track].ScoreValue);

  for PlayerIndex := 0 to High(Player) do
  begin
    if ((OnlyPlayer < 0) or (OnlyPlayer = PlayerIndex)) and
       ((not CurrentSong.isDuet) or (Player[PlayerIndex].Track = Track)) then
    begin
      CurrentPlayer := @Player[PlayerIndex];
      CurrentScore  := CurrentPlayer.Score + CurrentPlayer.ScoreGolden;

      // line bonus

      // points for this line
      if not GetPlayerSentenceScore(PlayerIndex, Track, SentenceIndex, LineScore) then
        LineScore := CurrentScore - CurrentPlayer.ScoreLast;

      LinePerfection := CalculateLinePerfection(LineScore, MaxLineScore);

      // line-bonus points (same for each line, no matter how long the line is)
      LineBonus := MAX_SONG_LINE_BONUS / (Length(CurrentSong.Tracks[Track].Lines) -
        NumEmptySentences[Track]);
      LineBonus := LineBonus * LinePerfection;
      // Per-beat changes revise the bonus silently. Still show the line's
      // rating once when this playback pass reaches its end.
      if ShowEffects then
      begin
        if CurrentPlayer.SentenceEffectsShown[Track][SentenceIndex] then Continue;
        CurrentPlayer.SentenceEffectsShown[Track][SentenceIndex] := true;
      end;
      // apply line-bonus
      BonusChange := LineBonus - CurrentPlayer.SentenceBonus[Track][SentenceIndex];
      CurrentPlayer.ScoreLine := CurrentPlayer.ScoreLine + BonusChange;
      CurrentPlayer.SentenceBonus[Track][SentenceIndex] := LineBonus;
      if (Line.HighNote >= 0) and (Line.HighNote < Length(Line.Notes)) then
        CurrentPlayer.UpdateReopenedLineBonus(Track,
          Line.Notes[Line.HighNote].StartBeat + Line.Notes[Line.HighNote].Duration, BonusChange);
      CurrentPlayer.SentenceFinalized[Track][SentenceIndex] := true;

      // spawn rating pop-up
      if Scores <> nil then
        if ShowEffects then Scores.SpawnPopUp(PlayerIndex, LinePerfection, CurrentPlayer.ScoreTotalInt)
        else Scores.SetScore(PlayerIndex, CurrentPlayer.ScoreTotalInt);

      if (Scores <> nil) then
        Scores.SetRemainingScore(PlayerIndex,
          CurrentPlayer.ScoreRemaining / MAX_SONG_SCORE,
          CurrentPlayer.Score + CurrentPlayer.ScoreGolden + CurrentPlayer.ScoreLine);

      // PerfectLineTwinkle (effect), part 1
      if ShowEffects and Settings.FeedbackVisible and (Ini.EffectSing = 1) then
        CurrentPlayer.LastSentencePerfect := (LinePerfection >= 1);

      // refresh last score
      CurrentPlayer.ScoreLast := CurrentScore;
    end;
  end;

  // PerfectLineTwinkle (effect), part 2
  if ShowEffects and Settings.FeedbackVisible and (Ini.EffectSing = 1) and not FHidePerformanceNotes then
  begin
    GoldenRec.SpawnPerfectLineTwinkle;

    for PlayerIndex := 0 to High(Player) do
    begin
      CurrentPlayer := @Player[PlayerIndex];
      CurrentPlayer.LastSentencePerfect := false;
    end;
  end;

end;

 // Called on sentence change
 // SentenceIndex: index of the new active sentence
procedure TScreenSingController.OnSentenceChange(Track: integer; SentenceIndex: cardinal);  //ToDo: split and redo
var
  tmp_Lyric: TLyricEngine;
begin
  // goldenstarstwinkle
  GoldenRec.SentenceChange(Track);

  if CurrentSong.isDuet then
    tmp_Lyric := VoiceLyrics[Track]
  else
    tmp_Lyric := Lyrics;

  // fill lyrics queue and set upper line to the current sentence
  while (tmp_Lyric.GetUpperLineIndex() < SentenceIndex) or
    (not tmp_Lyric.IsQueueFull) do
  begin
    // add the next line to the queue or a dummy if no more lines are available
    if (tmp_Lyric.LineCounter <= High(CurrentSong.Tracks[Track].Lines)) then
    begin
      tmp_Lyric.AddLine(@CurrentSong.Tracks[Track].Lines[tmp_Lyric.LineCounter]);
    end
    else
      tmp_Lyric.AddLine(nil);
  end;

  SendRemoteLyrics;
end;

function TLyricsSyncSource.GetClock(): real;
begin
  Result := LyricsState.GetCurrentTime();
end;

function TMusicSyncSource.GetClock(): real;
begin
  Result := AudioPlayback.Position;
end;

procedure TScreenSingController.UpdateMedleyStats(medley_end: boolean);   //TODO: view or controller? unsure
var
  len, num, I : integer;

begin
  len := Length(PlaylistMedley.Stats);
  num := PlaylistMedley.NumPlayer;

  if (PlaylistMedley.CurrentMedleySong > len) and
    (PlaylistMedley.CurrentMedleySong <= PlaylistMedley.NumMedleySongs) then
  begin
    inc(len);
    SetLength(PlaylistMedley.Stats, len);
    SetLength(PlaylistMedley.Stats[len - 1].Player, num);
    PlaylistMedley.Stats[len-1].SongArtist := CurrentSong.Artist;
    PlaylistMedley.Stats[len-1].SongTitle := CurrentSong.Title;
  end;

  if PlaylistMedley.CurrentMedleySong <= PlaylistMedley.NumMedleySongs then
    for I := 0 to num - 1 do
      PlaylistMedley.Stats[len - 1].Player[I] := Player[I];

  if medley_end and not PlaylistMedley.ApplausePlayed and
    (PlaylistMedley.CurrentMedleySong<=PlaylistMedley.NumMedleySongs) then
  begin
    PlaylistMedley.ApplausePlayed:=true;

    AudioPlayback.Fade(CurrentSong.Medley.FadeOut_time, 0.1);
    AudioPlayback.PlaySound(SoundLib.Applause);
  end;
end;


procedure TScreenSingController.SaveLocalScores;
var
  I: integer;
  Sung: boolean;
  Name1, Name2, CombinedName: UTF8String;
  Score1, Score2, CombinedScore, CombinedMask, ScoreLevel: integer;
begin
  Sung := false;

  if ScreenSing.SungToEnd then
  begin
    if not CurrentSong.isDuet or (Ini.DuetScores in [1, 3]) then
    begin
      for I := 0 to PlayersPlay - 1 do
      begin
        Score1 := Round(Player[I].ScoreTotalInt);
        if Score1 > 0 then
        begin
          Name1 := Player[I].Name;
          ScoreLevel := Player[I].Level;
          if ScreenSong.Mode in [smPartyClassic, smPartyFree] then
          begin
            Name1 := Party.CurrentSingerName(I);
            if Name1 = '' then Continue;
            ScoreLevel := Ini.EffectiveLevel(Ini.Difficulty);
          end;
          DataBase.AddScore(CurrentSong, ScoreLevel,
              Length(CurrentSong.Tracks), 1 shl Player[I].Track,
              Name1, Score1);
          Sung := true;
        end;
      end;
    end;

    if CurrentSong.isDuet and (Ini.DuetScores in [2, 3]) then
    begin
      I := 0;
      while I < PlayersPlay - 1 do
      begin
        if (Player[I].Level = Player[I + 1].Level) and
          (Player[I].Track <> Player[I + 1].Track) then
        begin
          Name1 := Player[I].Name;
          Name2 := Player[I + 1].Name;
          Score1 := Round(Player[I].ScoreTotalInt);
          Score2 := Round(Player[I + 1].ScoreTotalInt);

          if UTF8CompareStr(Name1, Name2) <= 0 then
            CombinedName := Format('%s & %s', [Name1, Name2])
          else
            CombinedName := Format('%s & %s', [Name2, Name1]);

          CombinedScore := (Score1 + Score2) div 2;
          if CombinedScore > 0 then
          begin
            CombinedMask := (1 shl Player[I].Track) or
                (1 shl Player[I + 1].Track);
            DataBase.AddScore(CurrentSong, Player[I].Level,
                Length(CurrentSong.Tracks), CombinedMask,
                CombinedName, CombinedScore);
            Sung := true;
          end;
        end;

        Inc(I, 2);
      end;
    end;
  end;

  if Sung then
    DataBase.WriteScore(CurrentSong);
end;

procedure TScreenSingController.AutoSendScore;
var
  SendInfo: TSendInfo;
  SendStatus: byte;
  Send: boolean;
  TotalScore: integer;
  PlayerIndex, IndexWeb, IndexUser: integer;
begin
  if CurrentSong.isDuet then
    Exit;

  for PlayerIndex := 1 to PlayersPlay do
  begin
    for IndexWeb := 0 to High(DataBase.NetworkUser) do
    begin
      for IndexUser := 0 to High(DataBase.NetworkUser[IndexWeb].Userlist) do
      begin
        Send := false;
        TotalScore := player[PlayerIndex - 1].ScoreTotalInt;

        case (player[PlayerIndex - 1].Level) of
          0: if (TotalScore >= DataBase.NetworkUser[IndexWeb].UserList[IndexUser].AutoScoreEasy)
              and (DataBase.NetworkUser[IndexWeb].UserList[IndexUser].AutoMode = 1)
              and (DataBase.NetworkUser[IndexWeb].UserList[IndexUser].AutoPlayer = PlayerIndex - 1) then
                Send := true;

          1: if (TotalScore >= DataBase.NetworkUser[IndexWeb].UserList[IndexUser].AutoScoreMedium)
              and (DataBase.NetworkUser[IndexWeb].UserList[IndexUser].AutoMode = 1)
              and (DataBase.NetworkUser[IndexWeb].UserList[IndexUser].AutoPlayer = PlayerIndex - 1) then
                Send := true;

          2: if (TotalScore >= DataBase.NetworkUser[IndexWeb].UserList[IndexUser].AutoScoreHard)
              and (DataBase.NetworkUser[IndexWeb].UserList[IndexUser].AutoMode = 1)
              and (DataBase.NetworkUser[IndexWeb].UserList[IndexUser].AutoPlayer = PlayerIndex - 1) then
                Send := true;
        end;

        if (Send) then
        begin

          DllMan.LoadWebsite(IndexWeb);

          SendInfo.Username := DataBase.NetworkUser[IndexWeb].UserList[IndexUser].Username;
          SendInfo.Password := DataBase.NetworkUser[IndexWeb].UserList[IndexUser].Password;
          SendInfo.ScoreInt := player[PlayerIndex - 1].ScoreInt;
          SendInfo.ScoreLineInt := player[PlayerIndex - 1].ScoreLineInt;
          SendInfo.ScoreGoldenInt := player[PlayerIndex - 1].ScoreGoldenInt;
          SendInfo.MD5Song := Act_MD5Song;
          SendInfo.Level := player[PlayerIndex - 1].Level;

          SendStatus := DllMan.WebsiteSendScore(SendInfo);

          case SendStatus of
            0: ScreenPopupError.ShowPopup(Language.Translate('WEBSITE_NO_CONNECTION'));
            2: ScreenPopupError.ShowPopup(Language.Translate('WEBSITE_LOGIN_ERROR'));
            3: ScreenPopupInfo.ShowPopup(Language.Translate('WEBSITE_OK_SEND'));
            4: ScreenPopupError.ShowPopup(Language.Translate('WEBSITE_ERROR_SCORE'));
            5: ScreenPopupError.ShowPopup(Language.Translate('WEBSITE_ERROR_SCORE_DUPLICATED'));
            7: ScreenPopupError.ShowPopup(Language.Translate('WEBSITE_ERROR_SONG'));
            WEBSITE_STATUS_NONSTANDARD_SCORE_FACTORS:
              ScreenPopupError.ShowPopup(Language.Translate('WEBSITE_ERROR_NONSTANDARD_SCORE_FACTORS'));
          end;

       end;
      end;
    end;
  end;
end;

procedure TScreenSingController.AutoSaveScore;
var
  SendInfo: TSendInfo;
  ScoreFile: TextFile;
  EncryptText: string;
  WebName: UTF8String;
  Save: boolean;
  TotalScore: integer;
  PlayerIndex, IndexWeb, IndexUser: integer;
begin
  if CurrentSong.isDuet then
    Exit;

  for PlayerIndex := 1 to PlayersPlay do
  begin
    for IndexWeb := 0 to High(DataBase.NetworkUser) do
    begin
      for IndexUser := 0 to High(DataBase.NetworkUser[IndexWeb].Userlist) do
      begin
        Save := false;
        TotalScore := player[PlayerIndex - 1].ScoreTotalInt;

        case (player[PlayerIndex - 1].Level) of
          0: if (TotalScore >= DataBase.NetworkUser[IndexWeb].UserList[IndexUser].AutoScoreEasy)
              and (DataBase.NetworkUser[IndexWeb].UserList[IndexUser].AutoMode = 2)
              and (DataBase.NetworkUser[IndexWeb].UserList[IndexUser].AutoPlayer = PlayerIndex - 1) then
                Save := true;

          1: if (TotalScore >= DataBase.NetworkUser[IndexWeb].UserList[IndexUser].AutoScoreMedium)
              and (DataBase.NetworkUser[IndexWeb].UserList[IndexUser].AutoMode = 2)
              and (DataBase.NetworkUser[IndexWeb].UserList[IndexUser].AutoPlayer = PlayerIndex - 1) then
                Save := true;

          2: if (TotalScore >= DataBase.NetworkUser[IndexWeb].UserList[IndexUser].AutoScoreHard)
              and (DataBase.NetworkUser[IndexWeb].UserList[IndexUser].AutoMode = 2)
              and (DataBase.NetworkUser[IndexWeb].UserList[IndexUser].AutoPlayer = PlayerIndex - 1) then
                Save := true;
        end;

        if (Save) then
        begin

          if not HasStandardScoreFactors then
          begin
            ScreenPopupError.ShowPopup(Language.Translate('WEBSITE_ERROR_NONSTANDARD_SCORE_FACTORS'));
            Exit;
          end;

          DllMan.LoadWebsite(IndexWeb);

          SendInfo.Username := DataBase.NetworkUser[IndexWeb].UserList[IndexUser].Username;
          SendInfo.Password := DataBase.NetworkUser[IndexWeb].UserList[IndexUser].Password;
          SendInfo.ScoreInt := player[PlayerIndex - 1].ScoreInt;
          SendInfo.ScoreLineInt := player[PlayerIndex - 1].ScoreLineInt;
          SendInfo.ScoreGoldenInt := player[PlayerIndex - 1].ScoreGoldenInt;
          SendInfo.MD5Song := Act_MD5Song;
          SendInfo.Level := player[PlayerIndex - 1].Level;

          WebName := DataBase.NetworkUser[IndexWeb].Website;
          EncryptText := DllMan.WebsiteEncryptScore(SendInfo);

          AssignFile(ScoreFile, WebScoresPath.Append(WebName + '.usc').ToNative);

          if FileExists(WebScoresPath.Append(WebName + '.usc').ToNative) then
            Append(ScoreFile)
          else
            Rewrite(ScoreFile);

          WriteLn(ScoreFile, DatetoStr(Now) + '|' + TimetoStr(Now) + '|' + EncryptText);

          Flush(ScoreFile);
          Close(ScoreFile);

          ScreenPopupInfo.ShowPopup(Language.Translate('WEBSITE_SAVE_SCORE'));

       end;
      end;
    end;
  end;
end;

end.
