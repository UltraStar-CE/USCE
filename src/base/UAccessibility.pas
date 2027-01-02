{* UltraStar Deluxe - Karaoke Game
 *
 * Accessibility support: speech output via NVDA (nvdaControllerClient.dll)
 * with SAPI as fallback when no screen reader is running.
 *
 * The game draws everything itself with OpenGL, so screen readers cannot
 * see anything. This unit watches which screen and which menu element is
 * active (once per frame, see TDisplay.Draw) and announces changes.
 *
 * This program is free software; you can redistribute it and/or
 * modify it under the terms of the GNU General Public License
 * as published by the Free Software Foundation; either version 2
 * of the License, or (at your option) any later version.
 *}

unit UAccessibility;

interface

{$IFDEF FPC}
  {$MODE Delphi}
  {$CODEPAGE UTF8} // the German string literals below are UTF-8
{$ENDIF}

{$I switches.inc}

uses
  SysUtils,
  UMenu;

function AccessibilityEnabled: boolean;

{ Speaks Text. If Interrupt is true, speech in progress is cancelled first. }
procedure AccSpeak(const Text: UTF8String; Interrupt: boolean = true);

{ Called once per frame with the screen that currently has the input focus
  (a popup if one is visible). Announces screen and focus changes. }
procedure AccUpdate(Screen: TMenu);

{ Forces the next AccUpdate to announce screen and focus again. }
procedure AccRepeat;

{ Keys on the sing screen. Returns true if the key was handled.
  F5: remaining time and score, F6: line announcement after/early/off,
  F7: guide tone on/off, F8: repeat the current/next line,
  F9: line ratings on/off. }
function AccSingKey(Key: integer): boolean;
procedure AccKaraokeToggled;

{ Called by the sing screen when a player gets the rating for a sung line
  (0..8, the same as the popup: 0 "Grausam!" .. 8 "Perfekt!"). }
procedure AccLineRating(PlayerIndex, Rating: integer);


implementation

uses
  Math,
  UNote,
  {$IFDEF MSWINDOWS}
  Windows,
  UPlatform,
  ComObj,
  Variants,
  {$ENDIF}
  UMenuButton,
  UMenuSelectSlide,
  UMenuText,
  USong,
  USongs,
  UThemes,
  UParty,
  ULanguage,
  UMusic,
  UIni,
  UPath,
  UGraphic,
  UScreenName,
  UScreenSingController,
  sdl2,
  ULog;

type
  // gives access to the protected interaction data of TMenu
  TMenuAccess = class(TMenu);

{$IFDEF MSWINDOWS}
type
  TNvdaTestIfRunning = function: longword; stdcall;
  TNvdaSpeakText     = function(Text: PWideChar): longword; stdcall;
  TNvdaCancelSpeech  = function: longword; stdcall;
  TNvdaBraille       = function(Text: PWideChar): longword; stdcall;

var
  NvdaLib:          HMODULE = 0;
  NvdaLoadTried:    boolean = false;
  NvdaTestIfRunning: TNvdaTestIfRunning = nil;
  NvdaSpeakText:    TNvdaSpeakText = nil;
  NvdaCancelSpeech: TNvdaCancelSpeech = nil;
  NvdaBraille:      TNvdaBraille = nil;

  Sapi:             OleVariant;
  SapiTried:        boolean = false;
{$ENDIF}

var
  LastScreen:   TMenu = nil;
  LastScreenKey: UTF8String = '';
  LastFocus:    UTF8String = '';
  ForceRepeat:  boolean = false;
  SpeechEnabled: boolean = false;

{$IFDEF MSWINDOWS}
procedure LoadNvda;
begin
  if NvdaLoadTried then
    Exit;
  NvdaLoadTried := true;
  NvdaLib := LoadLibraryW(PWideChar(Platform.GetExecutionDir.Append('nvdaControllerClient.dll').ToWide));
  if NvdaLib = 0 then
  begin
    Log.LogWarn('nvdaControllerClient.dll not found, using SAPI only', 'UAccessibility');
    Exit;
  end;
  NvdaTestIfRunning := TNvdaTestIfRunning(GetProcAddress(NvdaLib, 'nvdaController_testIfRunning'));
  NvdaSpeakText     := TNvdaSpeakText(GetProcAddress(NvdaLib, 'nvdaController_speakText'));
  NvdaCancelSpeech  := TNvdaCancelSpeech(GetProcAddress(NvdaLib, 'nvdaController_cancelSpeech'));
  NvdaBraille       := TNvdaBraille(GetProcAddress(NvdaLib, 'nvdaController_brailleMessage'));
  Log.LogStatus('NVDA controller client loaded', 'UAccessibility');
end;

function SpeakNvda(const W: WideString; Interrupt: boolean): boolean;
begin
  Result := false;
  LoadNvda;
  if not (Assigned(NvdaTestIfRunning) and Assigned(NvdaSpeakText)) then
    Exit;
  if NvdaTestIfRunning() <> 0 then
    Exit;
  if Interrupt and Assigned(NvdaCancelSpeech) then
    NvdaCancelSpeech();
  Result := NvdaSpeakText(PWideChar(W)) = 0;
  if Result and Assigned(NvdaBraille) then
    NvdaBraille(PWideChar(W));
end;

procedure SpeakSapi(const W: WideString; Interrupt: boolean);
const
  SVSFlagsAsync        = 1;
  SVSFPurgeBeforeSpeak = 2;
var
  Flags: integer;
begin
  if not SapiTried then
  begin
    SapiTried := true;
    try
      Sapi := CreateOleObject('SAPI.SpVoice');
    except
      on E: Exception do
      begin
        Sapi := Unassigned;
        Log.LogWarn('SAPI not available: ' + E.Message, 'UAccessibility');
      end;
    end;
  end;
  if VarIsEmpty(Sapi) then
    Exit;
  Flags := SVSFlagsAsync;
  if Interrupt then
    Flags := Flags or SVSFPurgeBeforeSpeak;
  try
    Sapi.Speak(W, Flags);
  except
    // never let speech output break the game
  end;
end;
{$ENDIF}

function AccessibilityEnabled: boolean;
begin
  Result := SpeechEnabled;
end;

procedure AccSpeak(const Text: UTF8String; Interrupt: boolean);
{$IFDEF MSWINDOWS}
var
  W: WideString;
{$ENDIF}
begin
  if Trim(Text) = '' then
    Exit;
  {$IFDEF MSWINDOWS}
  W := UTF8Decode(Text);
  if not SpeakNvda(W, Interrupt) then
    SpeakSapi(W, Interrupt);
  {$ENDIF}
end;

procedure AccRepeat;
begin
  ForceRepeat := true;
end;

// ---------------------------------------------------------------------------
// Describing screens and elements
// ---------------------------------------------------------------------------

// Announcements follow the game language: German if the game is set to
// German, English for every other language.
function IsGerman: boolean;
begin
  Result := Assigned(Ini) and (Ini.Language >= 0) and (Ini.Language <= High(ILanguage)) and
            SameText(ILanguage[Ini.Language], 'German');
end;

function L(const De, En: UTF8String): UTF8String;
begin
  if IsGerman then
    Result := De
  else
    Result := En;
end;

// "3 von 16" / "3 of 16"
function OfText(N, Total: integer): UTF8String;
begin
  Result := IntToStr(N) + L(' von ', ' of ') + IntToStr(Total);
end;

// "Titel von Interpret" / "Title by Artist"
function ByText(const Title, Artist: UTF8String): UTF8String;
begin
  Result := Title + L(' von ', ' by ') + Artist;
end;

procedure Append(var S: UTF8String; const Part: UTF8String; const Sep: UTF8String = ', ');
var
  P: UTF8String;
begin
  P := Trim(Part);
  if P = '' then
    Exit;
  if S = '' then
    S := P
  else if (Trim(Sep) <> '') and (S[Length(S)] in ['.', '?', '!', ':', ',']) then
    S := S + ' ' + P // don't double punctuation like "beenden?."
  else
    S := S + Sep + P;
end;

function ScreenName(Screen: TMenu): UTF8String;
var
  C: string;
begin
  C := Screen.ClassName;
  if      C = 'TScreenMain'                  then Result := L('Hauptmenü', 'Main menu')
  else if C = 'TScreenName'                  then Result := L('Spielernamen', 'Player names')
  else if C = 'TScreenLevel'                 then Result := L('Schwierigkeit', 'Difficulty')
  else if C = 'TScreenSong'                  then Result := L('Liedauswahl', 'Song selection')
  else if C = 'TScreenSongMenu'              then Result := L('Liedmenü', 'Song menu')
  else if C = 'TScreenSongJumpto'            then Result := L('Lied suchen', 'Search song')
  else if C = 'TScreenSingController'        then Result := L('Singen', 'Singing')
  else if C = 'TScreenScore'                 then Result := L('Punkte', 'Score')
  else if C = 'TScreenOptions'               then Result := L('Optionen', 'Options')
  else if C = 'TScreenOptionsGame'           then Result := L('Optionen Spiel', 'Game options')
  else if C = 'TScreenOptionsGraphics'       then Result := L('Optionen Grafik', 'Graphics options')
  else if C = 'TScreenOptionsSound'          then Result := L('Optionen Ton', 'Sound options')
  else if C = 'TScreenOptionsInput'          then Result := L('Optionen Eingabe', 'Input options')
  else if C = 'TScreenOptionsLyrics'         then Result := L('Optionen Liedtext', 'Lyrics options')
  else if C = 'TScreenOptionsThemes'         then Result := L('Optionen Design', 'Theme options')
  else if C = 'TScreenOptionsRecord'         then Result := L('Optionen Aufnahme', 'Recording options')
  else if C = 'TScreenOptionsAdvanced'       then Result := L('Optionen Erweitert', 'Advanced options')
  else if C = 'TScreenOptionsNetwork'        then Result := L('Optionen Netzwerk', 'Network options')
  else if C = 'TScreenOptionsWebcam'         then Result := L('Optionen Webcam', 'Webcam options')
  else if C = 'TScreenStatMain'              then Result := L('Statistik', 'Statistics')
  else if C = 'TScreenStatDetail'            then Result := L('Statistik Details', 'Statistics details')
  else if C = 'TScreenHighScores'            then Result := L('Bestenliste', 'High scores')
  else if C = 'TScreenAbout'                 then Result := L('Über', 'About')
  else if C = 'TScreenCredits'               then Result := L('Mitwirkende', 'Credits')
  else if C = 'TScreenEdit'                  then Result := 'Editor'
  else if C = 'TScreenEditSub'               then Result := 'Editor'
  else if C = 'TScreenEditConvert'           then Result := L('Konvertieren', 'Convert')
  else if C = 'TScreenOpen'                  then Result := L('Datei öffnen', 'Open file')
  else if C = 'TScreenLoading'               then Result := L('Lädt', 'Loading')
  else if C = 'TScreenPartyOptions'          then Result := L('Party-Optionen', 'Party options')
  else if C = 'TScreenPartyPlayer'           then Result := L('Party-Spieler', 'Party players')
  else if C = 'TScreenPartyRounds'           then Result := L('Party-Runden', 'Party rounds')
  else if C = 'TScreenPartyNewRound'         then Result := L('Neue Party-Runde', 'New party round')
  else if C = 'TScreenPartyScore'            then Result := L('Party-Punkte', 'Party score')
  else if C = 'TScreenPartyWin'              then Result := L('Party-Sieger', 'Party winner')
  else if C = 'TScreenPartyTournamentOptions' then Result := L('Turnier-Optionen', 'Tournament options')
  else if C = 'TScreenPartyTournamentPlayer' then Result := L('Turnier-Spieler', 'Tournament players')
  else if C = 'TScreenPartyTournamentRounds' then Result := L('Turnier-Runden', 'Tournament rounds')
  else if C = 'TScreenPartyTournamentWin'    then Result := L('Turnier-Zwischenstand', 'Tournament standings')
  else if C = 'TScreenPopupCheck'            then Result := L('Frage', 'Question')
  else if C = 'TScreenPopupError'            then Result := L('Fehler', 'Error')
  else if C = 'TScreenPopupInfo'             then Result := L('Hinweis', 'Information')
  else if C = 'TScreenPopupHelp'             then Result := L('Hilfe', 'Help')
  else if C = 'TScreenPopupInsertUser'       then Result := L('Benutzer eingeben', 'Enter user')
  else if C = 'TScreenPopupSendScore'        then Result := L('Punkte senden', 'Send score')
  else if C = 'TScreenPopupScoreDownload'    then Result := L('Punkte herunterladen', 'Download scores')
  else
  begin
    Result := C;
    if Copy(Result, 1, 7) = 'TScreen' then
      Delete(Result, 1, 7);
  end;
end;

function IsPopup(Screen: TMenu): boolean;
begin
  Result := (Copy(Screen.ClassName, 1, 12) = 'TScreenPopup') or
            (Screen.ClassName = 'TDuplicateSongPopup');
end;

function ButtonText(B: TButton): UTF8String;
var
  I: integer;
begin
  Result := '';
  for I := 0 to High(B.Text) do
    if Assigned(B.Text[I]) then
      Append(Result, B.Text[I].Text, ' ');
end;

function SelectSlideText(S: TSelectSlide): UTF8String;
var
  Value: UTF8String;
begin
  Result := '';
  if Assigned(S.Text) then
    Result := Trim(S.Text.Text);
  Value := '';
  if (S.SelectOptInt >= 0) and (S.SelectOptInt <= High(S.TextOptT)) then
    Value := S.TextOptT[S.SelectOptInt];
  if Result = '' then
    Result := Value
  else if Trim(Value) <> '' then
    Result := Result + ': ' + Trim(Value);
end;

function DescribeSong(Screen: TMenu): UTF8String;
var
  Idx: integer;
  Song: TSong;
begin
  Result := '';
  if not Assigned(CatSongs) then
    Exit;
  Idx := Screen.Interaction;
  if (Idx < 0) or (Idx > High(CatSongs.Song)) then
    Exit;
  Song := CatSongs.Song[Idx];
  if not Assigned(Song) then
    Exit;
  if Song.Main then
  begin
    Result := L('Ordner ', 'Folder ') + Song.Artist;
    if Song.CatNumber > 0 then
      Result := Result + ', ' + IntToStr(Song.CatNumber) + L(' Lieder', ' songs');
  end
  else
  begin
    Result := ByText(Song.Title, Song.Artist);
    if Song.isDuet then
      Append(Result, L('Duett', 'duet'));
  end;
  Append(Result, OfText(CatSongs.VisibleIndex(Idx) + 1, CatSongs.VisibleSongs));
end;

function DescribeFocus(Screen: TMenu): UTF8String;
var
  M: TMenuAccess;
  Sel, Num, Position, Total: integer;
  Singer, LabelText: UTF8String;
begin
  Result := '';
  if Screen.ClassName = 'TScreenSong' then
  begin
    Result := DescribeSong(Screen);
    Exit;
  end;

  M := TMenuAccess(Screen);
  Sel := M.SelInteraction;
  if (Sel < 0) or (Sel > High(M.Interactions)) then
    Exit;
  Num := M.Interactions[Sel].Num;
  case M.Interactions[Sel].Typ of
    iButton, iBCollectionChild:
      if (Num >= 0) and (Num <= High(M.Button)) then
      begin
        Result := ButtonText(M.Button[Num]);
        // the main menu shows a longer description of the focused button
        if (Screen.ClassName = 'TScreenMain') and
           (Sel >= Low(Theme.Main.DescriptionLong)) and (Sel <= High(Theme.Main.DescriptionLong)) and
           (AnsiCompareText(Trim(Theme.Main.DescriptionLong[Sel]), Trim(Result)) <> 0) then
          Append(Result, Theme.Main.DescriptionLong[Sel], '. ');
      end;
    iSelectS:
      if (Num >= 0) and (Num <= High(M.SelectsS)) then
        Result := SelectSlideText(M.SelectsS[Num]);
    iText:
      if (Num >= 0) and (Num <= High(M.Text)) then
        Result := M.Text[Num].Text;
  end;

  if Screen is TScreenName then
  begin
    LabelText := '';
    case TScreenName(Screen).FocusedControl(Position, Total, Singer) of
      ncPlayer: Result := L('Spieler ', 'Player ') + OfText(Position, Total) + ': ' + Singer;
      ncAvatar:
        begin
          Result := 'Avatar';
          if Total > 0 then Append(Result, OfText(Position, Total), ' ');
        end;
      ncName: LabelText := 'Name';
      ncColour: LabelText := L('Farbe', 'Colour');
      ncLevel: LabelText := L('Schwierigkeit', 'Level');
      ncVoice: LabelText := L('Stimme', 'Voice');
      ncMicrophone: LabelText := L('Mikrofon', 'Microphone');
    end;
    if (LabelText <> '') and (Pos(LabelText, Result) <> 1) then
      Result := LabelText + ': ' + Result;
  end;

  if Trim(Result) = '' then
    Result := L('Element ', 'Item ') + OfText(Sel + 1, Length(M.Interactions));
end;

// all visible static texts of a screen, used for popups (their message)
// The screen name comes first; a text equal to it (e.g. a popup title) is skipped.
function VisibleTexts(Screen: TMenu): UTF8String;
const
  LEGEND_Y = 540; // texts below this (theme coordinates, 800x600) are the key help bar (Y = 548)
  ROW_TOLERANCE = 10; // texts whose Y differs less than this form one row
type
  TItem = record
    S: UTF8String;
    X, Y: single;
  end;
var
  I, J: integer;
  Name, S: UTF8String;
  Items: array of TItem;
  Tmp: TItem;
  IsDup, IsPlaceholder: boolean;

  function Before(const A, B: TItem): boolean;
  begin
    if Abs(A.Y - B.Y) >= ROW_TOLERANCE then
      Result := A.Y < B.Y
    else
      Result := A.X < B.X;
  end;

begin
  Result := '';
  Items := nil;
  Name := ScreenName(Screen);
  for I := 0 to High(Screen.Text) do
  begin
    if not (Assigned(Screen.Text[I]) and Screen.Text[I].Visible) then
      Continue;
    if Screen.Text[I].Y > LEGEND_Y then
      Continue;
    // texts use a literal "\n" for line breaks
    S := Trim(StringReplace(Screen.Text[I].Text, '\n', ' ', [rfReplaceAll]));
    if (S = '') or (AnsiCompareText(S, Name) = 0) then
      Continue;
    // unfilled theme placeholders such as "Stat1"
    IsPlaceholder := (Length(S) > 4) and (Copy(S, 1, 4) = 'Stat') and
                     (StrToIntDef(Copy(S, 5, MaxInt), -1) >= 0);
    if IsPlaceholder then
      Continue;
    // skip repeated headings, but keep repeated numbers (e.g. two scores of 0)
    IsDup := false;
    if (Screen.ClassName <> 'TScreenHighScores') and (StrToIntDef(S, -1) < 0) then
      for J := 0 to High(Items) do
        if AnsiCompareText(Items[J].S, S) = 0 then
          IsDup := true;
    if IsDup then
      Continue;
    SetLength(Items, Length(Items) + 1);
    Items[High(Items)].S := S;
    Items[High(Items)].X := Screen.Text[I].X;
    Items[High(Items)].Y := Screen.Text[I].Y;
  end;

  // read in screen order: top to bottom, left to right (insertion sort)
  for I := 1 to High(Items) do
  begin
    Tmp := Items[I];
    J := I - 1;
    while (J >= 0) and Before(Tmp, Items[J]) do
    begin
      Items[J + 1] := Items[J];
      Dec(J);
    end;
    Items[J + 1] := Tmp;
  end;

  for I := 0 to High(Items) do
    if (I > 0) and (Abs(Items[I].Y - Items[I - 1].Y) < ROW_TOLERANCE) then
      Append(Result, Items[I].S, ' ')  // same row, e.g. "Team1 0"
    else
      Append(Result, Items[I].S, '. ');
end;

// overall rating shown on the score screen, same limits as TScreenScore.ShowRating
function RankText(Score: integer): UTF8String;
var
  Key: string;
begin
  if Score >= 9010 then Key := 'SING_SCORE_ULTRASTAR'
  else if Score >= 8510 then Key := 'SING_SCORE_SUPERSTAR'
  else if Score >= 7510 then Key := 'SING_SCORE_LEAD_SINGER'
  else if Score >= 6010 then Key := 'SING_SCORE_RISING_STAR'
  else if Score >= 5010 then Key := 'SING_SCORE_HOPEFUL'
  else if Score >= 4010 then Key := 'SING_SCORE_WANNABE'
  else if Score >= 2010 then Key := 'SING_SCORE_AMATEUR'
  else Key := 'SING_SCORE_TONE_DEAF';
  Result := Trim(Language.Translate(Key));
end;

function DescribeScores: UTF8String;
var
  I: integer;
  P: UTF8String;
begin
  Result := '';
  if Assigned(CurrentSong) then
    Result := ByText(CurrentSong.Title, CurrentSong.Artist);
  for I := 0 to Min(PlayersPlay, Length(Player)) - 1 do
  begin
    P := Player[I].Name;
    if Trim(P) = '' then
      P := L('Spieler ', 'Player ') + IntToStr(I + 1);
    P := P + ': ' + IntToStr(Player[I].ScoreTotalInt) + L(' Punkte, ', ' points, ') +
         RankText(Player[I].ScoreTotalInt) + '. ' +
         L('Noten ', 'Notes ') + IntToStr(Player[I].ScoreInt) +
         L(', Phrasenbonus ', ', line bonus ') + IntToStr(Player[I].ScoreLineInt) +
         L(', Goldene Noten ', ', golden notes ') + IntToStr(Player[I].ScoreGoldenInt);
    Append(Result, P, '. ');
  end;
end;

function PartyModeText(const ModeName, Suffix: string): UTF8String;
begin
  Result := Trim(Language.Translate('MODE_' + UpperCase(ModeName) + Suffix));
end;

// "Runde 1 von 7: Balken halten. Halte deine Leistung ... Es singen: Armin
//  gegen Player5. Stand: Team1 0, Team2 0"
function DescribePartyNewRound: UTF8String;
var
  R, M, I, NP: integer;
  Singers, Standing: UTF8String;
begin
  Result := '';
  if not Assigned(Party) then
    Exit;
  R := Party.CurrentRound;
  if (R >= 0) and (R <= High(Party.Rounds)) then
  begin
    Result := L('Runde ', 'Round ') + OfText(R + 1, Length(Party.Rounds));
    M := Party.Rounds[R].Mode;
    if (M >= 0) and (M <= High(Party.Modes)) then
    begin
      Result := Result + ': ' + PartyModeText(Party.Modes[M].Name, '_NAME');
      Append(Result, PartyModeText(Party.Modes[M].Name, '_DESC'), '. ');
    end;
  end;
  Singers := '';
  Standing := '';
  for I := 0 to High(Party.Teams) do
  begin
    NP := Party.Teams[I].NextPlayer;
    if (NP >= 0) and (NP <= High(Party.Teams[I].Players)) then
      Append(Singers, Party.Teams[I].Players[NP].Name, L(' gegen ', ' against '));
    Append(Standing, Party.Teams[I].Name + ' ' + IntToStr(Party.Teams[I].Score), ', ');
  end;
  if Singers <> '' then
    Append(Result, L('Es singen: ', 'Singing: ') + Singers, '. ');
  if Standing <> '' then
    Append(Result, L('Stand: ', 'Standings: ') + Standing, '. ');
end;

function ScreenContent(Screen: TMenu): UTF8String;
var
  C: string;
begin
  Result := '';
  C := Screen.ClassName;
  if C = 'TScreenScore' then
    Result := DescribeScores
  else if C = 'TScreenPartyNewRound' then
    Result := DescribePartyNewRound
  else if C = 'TScreenSingController' then
  begin
    if Assigned(CurrentSong) then
      Result := ByText(CurrentSong.Title, CurrentSong.Artist);
    Append(Result, L('F5 Restzeit, F6 Zeilenansage umschalten, F7 Führungston, F8 Zeile wiederholen, F9 Bewertung',
                     'F5 remaining time, F6 switch line announcement, F7 guide tone, F8 repeat line, F9 ratings'), '. ');
  end
  else if (C = 'TScreenStatMain') or (C = 'TScreenStatDetail') or
          (C = 'TScreenAbout') or (C = 'TScreenHighScores') or (C = 'TScreenCredits') or
          (C = 'TScreenSongMenu') or
          (C = 'TScreenPartyScore') or
          (C = 'TScreenPartyWin') then
    Result := VisibleTexts(Screen);
end;

// ---------------------------------------------------------------------------
// Singing aids
// ---------------------------------------------------------------------------

const
  GUIDE_CHANNEL = 0;
  GUIDE_PROGRAM = 73;   // General MIDI flute: clear, steady pitch
  GUIDE_VELOCITY = 90;

{$IFDEF MSWINDOWS}
const
  MIDI_MAPPER = UINT(-1);

function midiOutOpen(lphmo: PHandle; uDeviceID: UINT; dwCallback, dwInstance: PtrUInt;
  fdwOpen: DWORD): UINT; stdcall; external 'winmm.dll';
function midiOutShortMsg(hmo: THandle; dwMsg: DWORD): UINT; stdcall; external 'winmm.dll';
function midiOutClose(hmo: THandle): UINT; stdcall; external 'winmm.dll';
{$ENDIF}

type
  // when the next lyrics line is spoken
  TLineMode = (
    lmAfter,  // as soon as the current line has been sung
    lmEarly,  // as soon as the current line starts (overlaps singing it)
    lmOff
  );

var
  SingLineMode:      TLineMode = lmAfter;
  SingGuideOn:       boolean = false;  // play the target note as a MIDI tone
  SingRatingsOn:     boolean = true;   // speak the line rating of each singer
  PendingRatings:    UTF8String = '';  // ratings not spoken yet, see AccLineRating
  SingAnnouncedLine: array[0..IMaxPlayerCount-1] of integer;
  SingLastBeat:      integer = 0;
  SingLastSong:      TSong = nil;
  GuideMidi:         THandle = 0;
  GuideMidiTried:    boolean = false;
  GuidePitch:        integer = -1;


procedure MidiSend(Status, Data1, Data2: integer);
begin
  {$IFDEF MSWINDOWS}
  if GuideMidi <> 0 then
    midiOutShortMsg(GuideMidi, DWORD(Status or (Data1 shl 8) or (Data2 shl 16)));
  {$ENDIF}
end;

function GuideOpen: boolean;
begin
  {$IFDEF MSWINDOWS}
  if not GuideMidiTried then
  begin
    GuideMidiTried := true;
    if midiOutOpen(@GuideMidi, MIDI_MAPPER, 0, 0, 0) <> 0 then
    begin
      GuideMidi := 0;
      Log.LogWarn('Could not open MIDI output for the guide tone', 'UAccessibility');
    end
    else
      MidiSend($C0 or GUIDE_CHANNEL, GUIDE_PROGRAM, 0); // program change
  end;
  {$ENDIF}
  Result := GuideMidi <> 0;
end;

procedure GuideOff;
begin
  if GuidePitch >= 0 then
  begin
    MidiSend($80 or GUIDE_CHANNEL, GuidePitch, 0);
    GuidePitch := -1;
  end;
end;

procedure GuideClose;
begin
  GuideOff;
  {$IFDEF MSWINDOWS}
  if GuideMidi <> 0 then
    midiOutClose(GuideMidi);
  {$ENDIF}
  GuideMidi := 0;
  GuideMidiTried := false;
end;

procedure GuideOn(Pitch: integer);
begin
  if Pitch = GuidePitch then
    Exit;
  GuideOff;
  if not GuideOpen then
    Exit;
  MidiSend($90 or GUIDE_CHANNEL, Pitch, GUIDE_VELOCITY);
  GuidePitch := Pitch;
end;

function SingTrackValid(Track: integer): boolean;
begin
  Result := Assigned(CurrentSong) and (Track >= 0) and (Track < Length(CurrentSong.Tracks)) and
            (Length(CurrentSong.Tracks[Track].Lines) > 0);
end;

function SingTrackCount: integer;
begin
  if not Assigned(CurrentSong) then Exit(0);
  Result := Min(Length(CurrentSong.Tracks), Length(SingAnnouncedLine));
end;

function MultipleSungTracks: boolean;
var I, First: integer;
begin
  First := -1;
  for I := 0 to Min(PlayersPlay, Length(Player)) - 1 do
    if SingTrackValid(Player[I].Track) then
    begin
      if (First >= 0) and (First <> Player[I].Track) then Exit(true);
      First := Player[I].Track;
    end;
  Result := false;
end;

function GuideTrack: integer;
begin
  Result := 0;
  if (PlayersPlay > 0) and (Length(Player) > 0) and CurrentSong.isDuet then
    Result := Player[0].Track;
end;

function LineText(Track, LineIndex: integer): UTF8String;
var
  I: integer;
begin
  Result := '';
  if not SingTrackValid(Track) or (LineIndex < 0) or
     (LineIndex > High(CurrentSong.Tracks[Track].Lines)) then
    Exit;
  with CurrentSong.Tracks[Track].Lines[LineIndex] do
    for I := 0 to High(Notes) do
      Result := Result + Notes[I].Text;
  Result := Trim(StringReplace(Result, '~', '', [rfReplaceAll]));
end;

function LineFirstBeat(Track, LineIndex: integer): integer;
begin
  with CurrentSong.Tracks[Track].Lines[LineIndex] do
    if Length(Notes) > 0 then
      Result := Notes[0].StartBeat
    else
      Result := StartBeat;
end;

function LineLastBeat(Track, LineIndex: integer): integer;
begin
  with CurrentSong.Tracks[Track].Lines[LineIndex] do
    if Length(Notes) > 0 then
      Result := Notes[High(Notes)].StartBeat + Notes[High(Notes)].Duration
    else
      Result := EndBeat;
end;

// the line being sung on a track, or the next one if we are between lines
function CurrentOrNextLine(Track: integer): integer;
begin
  Result := CurrentSong.Tracks[Track].CurrentLine;
  if (Result >= 0) and (Result <= High(CurrentSong.Tracks[Track].Lines)) and
     (LyricsState.CurrentBeat >= LineLastBeat(Track, Result)) then
    Inc(Result);
end;

// name of singer I (index into Player); the tournament doesn't fill in Player[].Name
function SingerName(I: integer): UTF8String;
begin
  Result := '';
  if (I >= 0) and (I < Length(Player)) then
    Result := Player[I].Name;
  if Trim(Result) = '' then
    Result := L('Spieler ', 'Player ') + IntToStr(I + 1);
end;

// names of the singers of a duet track, e.g. "Armin und Lisa"
function TrackSingers(Track: integer): UTF8String;
var
  I: integer;
begin
  Result := '';
  for I := 0 to Min(PlayersPlay, Length(Player)) - 1 do
    if Player[I].Track = Track then
      Append(Result, SingerName(I), L(' und ', ' and '));
end;

// a line as it is spoken: in a duet with the names of the singers of its track
function SpokenLine(Track, LineIndex: integer): UTF8String;
var
  Names: UTF8String;
begin
  if not Assigned(ScreenSing) or not ScreenSing.AllowsLyricCue(Track, LineIndex) then Exit('');
  Result := LineText(Track, LineIndex);
  if (Result <> '') and (SingTrackCount > 1) then
  begin
    Names := TrackSingers(Track);
    if Names = '' then Exit('');
    if MultipleSungTracks then Result := Names + ': ' + Result;
  end;
end;

procedure AccLineRating(PlayerIndex, Rating: integer);
var
  S: UTF8String;
begin
  try
    if not AccessibilityEnabled then Exit;
    if not SingRatingsOn then
      Exit;
    S := Trim(Theme.Sing.LineBonusText[Max(0, Min(8, Rating))]);
    if S = '' then
      Exit;
    // one singer: just "Toll!"; several: "Armin Toll! Lisa Mies!"
    if PlayersPlay > 1 then
      S := SingerName(PlayerIndex) + ' ' + S;
    Append(PendingRatings, S, ', ');
  except
    // never let speech output break the game
  end;
end;

// Called every frame. Active = the sing screen has the focus.
procedure SingUpdate(Active: boolean);
var
  Beat, Cur, Target, I, T: integer;
  Text: UTF8String;
  Found, NewStart: boolean;
begin
  if not Active or (SingTrackCount = 0) or not Assigned(ScreenSing) or ScreenSing.Paused then
  begin
    PendingRatings := '';
    // leaving the sing screen frees the MIDI device; a pause only silences it
    if Active then
      GuideOff
    else
    begin
      GuideClose;
      SingLastSong := nil;
    end;
    Exit;
  end;

  Beat := LyricsState.CurrentBeat;
  // new song (also medley) or jump backwards (restart, seek): start over
  NewStart := (CurrentSong <> SingLastSong) or (Beat < SingLastBeat - 8);
  SingLastSong := CurrentSong;
  SingLastBeat := Beat;

  // announce the next line of each sung track (line 1 right at the start of the
  // song). In a duet each part comes with the names of its singers.
  for T := 0 to SingTrackCount - 1 do
  begin
    if NewStart then SingAnnouncedLine[T] := -1;
    if not SingTrackValid(T) then Continue;
    Cur := CurrentSong.Tracks[T].CurrentLine;
    if (Cur < 0) or (Cur > High(CurrentSong.Tracks[T].Lines)) then
      Continue;
    if NewStart then
      SingAnnouncedLine[T] := Cur - 1;
    if SingLineMode = lmOff then
      Continue;

    Target := -1;
    if SingLineMode = lmAfter then
    begin
      // CurrentLine can advance on the same beat as the previous note ends,
      // or between frames. Catch up only if we haven't already cued this line.
      if Beat >= LineLastBeat(T, Cur) then Target := Cur + 1
      else Target := Cur;
    end
    else if (Cur = 0) and (Beat < LineFirstBeat(T, 0)) then
      Target := 0
    else if (SingLineMode = lmEarly) and (Beat >= LineFirstBeat(T, Cur)) then
      Target := Cur + 1;
    if (Target > SingAnnouncedLine[T]) and (Target <= High(CurrentSong.Tracks[T].Lines)) then
    begin
      SingAnnouncedLine[T] := Target;
      Text := SpokenLine(T, Target);
      // "after": interrupt, the old line is no longer useful. "early": queue, so a
      // line that is still being read is not cut off. Never cut off the screen
      // announcement before line 1. In a duet always queue, so one part's line
      // doesn't cut off the other's.
      if Text <> '' then
      begin
        // a rating that is still waiting goes first, so the line doesn't cut it off
        if PendingRatings <> '' then
        begin
          Text := PendingRatings + ' ' + Text;
          PendingRatings := '';
        end;
        AccSpeak(Text, (Target > 0) and (SingLineMode = lmAfter) and not MultipleSungTracks);
      end;
    end;
  end;

  // ratings of the line just sung: queued behind the next line, never cut it off
  if PendingRatings <> '' then
  begin
    AccSpeak(PendingRatings, false);
    PendingRatings := '';
  end;

  // Follow the first singer's chosen voice, which may not be track zero.
  T := GuideTrack;
  if not SingTrackValid(T) then
  begin
    GuideOff;
    Exit;
  end;
  Cur := CurrentSong.Tracks[T].CurrentLine;
  if SingGuideOn and (Cur >= 0) and (Cur <= High(CurrentSong.Tracks[T].Lines)) then
  begin
    Found := false;
    with CurrentSong.Tracks[T].Lines[Cur] do
      for I := 0 to High(Notes) do
        if (Notes[I].NoteType in [ntNormal, ntGolden]) and
           (Beat >= Notes[I].StartBeat) and (Beat < Notes[I].StartBeat + Notes[I].Duration) then
        begin
          GuideOn(ChartMidiPitch(Notes[I].Tone,
            RelativeMidiPitchOffset + CurrentSong.Tracks[T].PitchLabelOffset));
          Found := true;
          Break;
        end;
    if not Found then
      GuideOff;
  end
  else
    GuideOff;
end;

procedure AccKaraokeToggled;
var
  Percent: integer;
begin
  if not AccessibilityEnabled then Exit;
  try
    if not Assigned(AudioPlayback) or not AudioPlayback.HasInstrumentalTrack then
      AccSpeak(L('Keine Instrumentalspur', 'No instrumental track'), true)
    else
    begin
      Percent := Round(100 * AudioPlayback.GetVocalsBalance);
      AccSpeak(L('Gesang ', 'Vocals ') + IntToStr(Percent) + L(' Prozent', ' percent'), true);
    end;
  except
    // Speech must not interrupt playback.
  end;
end;

function FormatDuration(Seconds: integer): UTF8String;

  function Units(N: integer; const One, Many: UTF8String): UTF8String;
  begin
    if N = 1 then
      Result := '1 ' + One
    else
      Result := IntToStr(N) + ' ' + Many;
  end;

begin
  if Seconds < 0 then
    Seconds := 0;
  if Seconds >= 60 then
    Result := Units(Seconds div 60, L('Minute', 'minute'), L('Minuten', 'minutes')) + ' ' +
              Units(Seconds mod 60, L('Sekunde', 'second'), L('Sekunden', 'seconds'))
  else
    Result := Units(Seconds, L('Sekunde', 'second'), L('Sekunden', 'seconds'));
end;

function AccSingKey(Key: integer): boolean;
var
  Msg, Name: UTF8String;
  I, Cur: integer;
begin
  Result := true;
  if not AccessibilityEnabled then Exit(false);
  case Key of
    SDLK_F5:
      begin
        Msg := L('Noch ', '') + FormatDuration(Round(LyricsState.TotalTime - LyricsState.GetCurrentTime())) +
               L('', ' left');
        for I := 0 to Min(PlayersPlay, Length(Player)) - 1 do
        begin
          Name := SingerName(I);
          Append(Msg, Name + ' ' + IntToStr(Player[I].ScoreTotalInt) + L(' Punkte', ' points'), '. ');
        end;
        AccSpeak(Msg, true);
      end;
    SDLK_F9:
      begin
        SingRatingsOn := not SingRatingsOn;
        PendingRatings := '';
        if SingRatingsOn then
          AccSpeak(L('Bewertung jeder Zeile an', 'Line ratings on'), true)
        else
          AccSpeak(L('Bewertung jeder Zeile aus', 'Line ratings off'), true);
      end;
    SDLK_F6:
      begin
        // cycle: after the line -> early -> off -> after ...
        if SingLineMode = High(TLineMode) then
          SingLineMode := Low(TLineMode)
        else
          Inc(SingLineMode);
        // the line in progress counts as announced, so switching doesn't repeat it
        for I := 0 to SingTrackCount - 1 do
          if SingTrackValid(I) then
            SingAnnouncedLine[I] := Max(SingAnnouncedLine[I], CurrentSong.Tracks[I].CurrentLine);
        case SingLineMode of
          lmAfter: AccSpeak(L('Zeilenansage nach jeder Zeile', 'Line announcement after each line'), true);
          lmEarly: AccSpeak(L('Zeilenansage früh, während der aktuellen Zeile',
                              'Line announcement early, during the current line'), true);
          lmOff:   AccSpeak(L('Zeilenansage aus', 'Line announcement off'), true);
        end;
      end;
    SDLK_F7:
      begin
        SingGuideOn := not SingGuideOn;
        if SingGuideOn then
        begin
          if GuideOpen then
            AccSpeak(L('Führungston an', 'Guide tone on'), true)
          else
          begin
            SingGuideOn := false;
            AccSpeak(L('Führungston nicht verfügbar, kein MIDI-Gerät',
                       'Guide tone not available, no MIDI device'), true);
          end;
        end
        else
        begin
          GuideClose;
          AccSpeak(L('Führungston aus', 'Guide tone off'), true);
        end;
      end;
    SDLK_F8:
      begin
        if SingTrackCount > 0 then
        begin
          Msg := '';
          for I := 0 to SingTrackCount - 1 do
          begin
            if not SingTrackValid(I) then Continue;
            Cur := CurrentOrNextLine(I);
            Append(Msg, SpokenLine(I, Cur), '. ');
          end;
          if Msg = '' then
            Msg := L('Keine Zeile', 'No line');
          AccSpeak(Msg, true);
        end;
      end;
  else
    Result := false;
  end;
end;

// ---------------------------------------------------------------------------

procedure AccUpdate(Screen: TMenu);
var
  Focus, ScreenKey, Msg, Content: UTF8String;
  ScreenChanged: boolean;
begin
  if not AccessibilityEnabled or not Assigned(Screen) then Exit;
  try
    Focus := DescribeFocus(Screen);
    Content := ScreenContent(Screen);
    // a changed content (e.g. next statistics page) is announced like a new screen
    ScreenKey := Screen.ClassName + '|' + Content;
    if IsPopup(Screen) then
      ScreenKey := ScreenKey + '|' + VisibleTexts(Screen);

    ScreenChanged := (Screen <> LastScreen) or (ScreenKey <> LastScreenKey);

    if ScreenChanged or ForceRepeat then
    begin
      Msg := ScreenName(Screen);
      if IsPopup(Screen) then
        Append(Msg, VisibleTexts(Screen), '. ');
      Append(Msg, Content, '. ');
      Append(Msg, Focus, '. ');
      AccSpeak(Msg, true);
    end

    else if Focus <> LastFocus then
      AccSpeak(Focus, true);
    LastScreen := Screen;
    LastScreenKey := ScreenKey;
    LastFocus := Focus;
    ForceRepeat := false;

    // after the screen announcement, so the first lyrics line is queued behind it
    SingUpdate(Screen.ClassName = 'TScreenSingController');
  except
    on E: Exception do
    begin
      // accessibility must never crash the game
      Log.LogWarn('AccUpdate: ' + E.Message, 'UAccessibility');
      LastScreen := Screen;
    end;
  end;
end;

{$IFDEF MSWINDOWS}
initialization
  SpeechEnabled := FindCmdLineSwitch('screenreader', true);
finalization
  GuideClose;
{$ENDIF}

end.
