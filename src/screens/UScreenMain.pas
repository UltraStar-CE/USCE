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
 * $URL: svn://basisbit@svn.code.sf.net/p/ultrastardx/svn/trunk/src/screens/UScreenMain.pas $
 * $Id: UScreenMain.pas 3128 2015-08-28 01:45:23Z basisbit $
 *}

unit UScreenMain;

interface

{$IFDEF FPC}
  {$MODE Delphi}
{$ENDIF}

{$I switches.inc}

uses
  URemoteGuest,
  UConfig,
  UDisplay,
  UFiles,
  UMenu,
  UMusic,
  UScreenSong,
  USong,
  UThemes,
  MD5,
  sdl2,
  SysUtils;

type

  TScreenMain = class(TMenu)
  private
    Preview: array[0..5] of record
      Statics: array of integer;
      BaseX, BaseAlpha: array of real;
      Alpha: real;
    end;
    Guest: TRemoteGuest;
    GuestLabel: integer;
    PreviewTick: cardinal;
    TextSongLoadWarning: integer;
    LastFailedSongCount: integer;
    procedure DrawGuest;
    procedure GuestKey(Key: cardinal);
    procedure UpdatePreviews;
  public
    TextDescription:     integer;
    TextDescriptionLong: integer;

    constructor Create; override;
    destructor Destroy; override;
    function ParseInput(PressedKey: Cardinal; CharCode: UCS4Char;
      PressedDown: boolean; Repeated: boolean = false): boolean; override;
    function ParseMouse(MouseButton: integer; BtnDown: boolean; X, Y: integer): boolean; override;
    procedure OnShow; override;
    procedure SetInteraction(Num: integer); override;
    function Draw: boolean; override;
  end;

const
  ID = 'ID_001';   //for help system

var
  WantSoftwareRenderingMsg: boolean;

implementation

uses
  UCommon, UGraphic,
  Math,
  URemoteBridgeIPC,
  UHelp,
  UIni,
  ULanguage,
  ULog,
  UNote,
  UParty, UPlaylist,
  URenderer,
  USkins,
  USongs,
  UUnicodeUtils, USyncerWeb;

function TScreenMain.ParseInput(PressedKey: Cardinal; CharCode: UCS4Char;
  PressedDown: boolean; Repeated: boolean = false): boolean;
var
  SDL_ModState: word;
begin
  Result := true;

  if (PressedDown) then
  begin // Key Down
        // check normal keys
    if Guest <> nil then
    begin
      if not Repeated then GuestKey(PressedKey);
      Exit;
    end;
    case PressedKey of
      SDLK_J:
      begin
        Guest := TRemoteGuest.Create;
        SoundLib.PauseBgMusic;
        Exit;
      end;
      SDLK_S: begin
        FadeTo(@ScreenName, SoundLib.Start);
        Exit;
      end;

      SDLK_P: begin
        if (Ini.Players >= 1) and (Party.ModesAvailable) then
        begin
          FadeTo(@ScreenPartyOptions, SoundLib.Start);
          Exit;
        end;
      end;

      SDLK_R: begin
        UGraphic.UnLoadScreens();
        Theme.LoadTheme(Ini.Theme, Ini.Color);
        SoundLib.LoadSounds();
        SoundLib.StartBgMusic();
        UGraphic.LoadScreens(Log.Title);
      end;

      SDLK_F5: begin
        if not Repeated then Songs.LoadSongList;
        Exit;
      end;

      SDLK_T: begin
        FadeTo(@ScreenStatMain, SoundLib.Start);
        Exit;
      end;

      SDLK_O: begin
        FadeTo(@ScreenOptions, SoundLib.Start);
        Exit;
      end;

      SDLK_A: begin
        FadeTo(@ScreenAbout, SoundLib.Start);
        Exit;
      end;

      SDLK_C: begin
        ScreenAbout.ShowCreditsInAbout;
        FadeTo(@ScreenAbout, SoundLib.Start);
        Exit;
      end;

      SDLK_Q: begin
        Result := false;
        Exit;
      end;
    end;

    // check special keys
    case PressedKey of
      SDLK_ESCAPE,
      SDLK_BACKSPACE:
      begin
        Result := false;
      end;

      SDLK_TAB:
      begin
        ScreenPopupHelp.ShowPopup();
      end;

      SDLK_RETURN:
      begin
        // reset
        Party.bPartyGame := false;

        //Solo
        if (Interaction = 0) then
        begin
          if (Songs.SongList.Count >= 1) then
          begin
            PlayersPlay := ScreenName.ActivePlayerCount;

            if Ini.OnSongClick = sSelectPlayer then
              FadeTo(@ScreenSong)
            else
            begin
              ScreenName.Goto_SingScreen := false;
              FadeTo(@ScreenName, SoundLib.Start);
            end;
          end
          else if TSyncerClient.Enabled then FadeTo(@ScreenSong)
          else ScreenPopupError.ShowPopup(Language.Translate('ERROR_NO_SONGS'));
        end;

        //Party
        if Interaction = 1 then
        begin
          if (Songs.SongList.Count >= 1) then
          begin
            Party.bPartyGame := true;

            FadeTo(@ScreenPartyOptions, SoundLib.Start);
          end
          else //show error message, No Songs Loaded
            ScreenPopupError.ShowPopup(Language.Translate('ERROR_NO_SONGS'));
        end;

        if Interaction = 2 then
          FadeTo(@ScreenStatMain, SoundLib.Start);

        if Interaction = 3 then
          FadeTo(@ScreenOptions, SoundLib.Start);
        if Interaction = 4 then
          FadeTo(@ScreenAbout, SoundLib.Start);
        if Interaction = 5 then
          Result := false;
      end;
      {**
       * Up and Down could be done at the same time,
       * but I don't want to declare variables inside
       * functions like this one, called so many times
       *}
      SDLK_DOWN: InteractInc;
      SDLK_UP: InteractDec;
      SDLK_RIGHT: InteractNext;
      SDLK_LEFT: InteractPrev;
    end;
  end
  else // Key Up
    case PressedKey of
      SDLK_RETURN:
      begin
      end;
    end;
end;

function TScreenMain.ParseMouse(MouseButton: integer; BtnDown: boolean; X, Y: integer): boolean;
begin
  if Guest <> nil then
  begin
    if BtnDown and (MouseButton = SDL_BUTTON_RIGHT) then GuestKey(SDLK_ESCAPE);
    Exit(true);
  end;
  if (MouseButton = SDL_BUTTON_LEFT) and BtnDown and
    (X >= ScreenW div 32) and (X <= ScreenW * 11 div 32) and
    (Y >= ScreenH div 20) and (Y <= ScreenH div 8) then
    Exit(ParseInput(SDLK_J, 0, true));
  // default mouse behaviour
  Result := inherited ParseMouse(MouseButton, BtnDown, X, Y);
end;

constructor TScreenMain.Create;
var
  I, J, Index: integer;
begin
  inherited Create;
{**
 * Attention ^^:
 * New Creation Order needed because of LoadFromTheme
 * and Button Collections.
 * At First Custom Texts and Statics
 * Then LoadFromTheme
 * after LoadFromTheme the Buttons and Selects
 *}
  GuestLabel := AddText(0, 0, 0, 0, 16, 1, 1, 1, '');
  Text[GuestLabel].Visible := false;
  TextDescription     := AddText(Theme.Main.TextDescription);
  TextDescriptionLong := AddText(Theme.Main.TextDescriptionLong);
  TextSongLoadWarning := AddText(Theme.Main.TextSongLoadWarning);
  Text[TextSongLoadWarning].Visible := false;
  LastFailedSongCount := -1;

  LoadFromTheme(Theme.Main);

  for I := 0 to High(Theme.Main.Buttons) do
  begin
    AddButton(Theme.Main.Buttons[I]);
    if Length(Button[High(Button)].Text) > 0 then
      Button[High(Button)].Text[0].Text := Theme.Main.Description[I];
  end;

  AddButton(Theme.Main.ButtonAbout);
  AddButton(Theme.Main.ButtonExit);

  for I := 0 to High(Preview) do
  begin
    SetLength(Preview[I].Statics, Length(Theme.Main.Preview[I]));
    SetLength(Preview[I].BaseX, Length(Theme.Main.Preview[I]));
    SetLength(Preview[I].BaseAlpha, Length(Theme.Main.Preview[I]));
    for J := 0 to High(Preview[I].Statics) do
    begin
      Index := AddStatic(Theme.Main.Preview[I][J]);
      Preview[I].Statics[J] := Index;
      Preview[I].BaseX[J] := Statics[Index].Texture.X;
      Preview[I].BaseAlpha[J] := Statics[Index].Texture.Alpha;
      Statics[Index].Visible := false;
    end;
  end;

  Interaction := 0;

  WantSoftwareRenderingMsg := Renderer.SoftwareRendering;
end;

procedure TScreenMain.OnShow;
var
  I: integer;
begin
  inherited;
  PreviewTick := SDL_GetTicks;
  for I := 0 to High(Preview) do
    Preview[I].Alpha := Ord(I = Interaction);
  RemoteBridgeIPC.SendGameState('main_menu', 0, 0);

  // A direct return may have skipped the Party standings. Stop even with menu music off.
  AudioPlayback.Stop;
  SoundLib.StartBgMusic;

  if Party.bPartyGame or (ScreenSong.Mode in [smPartyClassic, smPartyTournament, smPartyFree]) then
  begin
    PlaylistMan.Mode := smAll;
    PlaylistMan.CurPlayList := -1;
  end;
  ScreenSong.Mode := smNormal;

  if not Help.SetHelpID(ID) then
    Log.LogWarn('No Entry for Help-ID ' + ID, 'ScreenMains');

 {**
  * Clean up TPartyGame here
  * at the moment there is no better place for this
  *}
  Party.Clear;
end;

procedure TScreenMain.UpdatePreviews;
var
  Now, Elapsed: cardinal;
  I, J, Index: integer;
  Step: real;
begin
  Now := SDL_GetTicks;
  if Now >= PreviewTick then Elapsed := Now - PreviewTick
  else Elapsed := cardinal(QWord(High(cardinal)) - PreviewTick + Now + 1);
  PreviewTick := Now;
  if Theme.Main.PreviewFadeTime > 0 then
    Step := Elapsed / (1000 * Theme.Main.PreviewFadeTime)
  else
    Step := 1;
  for I := 0 to High(Preview) do
  begin
    if I = Interaction then Preview[I].Alpha := Min(1, Preview[I].Alpha + Step)
    else Preview[I].Alpha := Max(0, Preview[I].Alpha - Step);
    for J := 0 to High(Preview[I].Statics) do
    begin
      Index := Preview[I].Statics[J];
      Statics[Index].Visible := Preview[I].Alpha > 0;
      Statics[Index].Texture.Alpha := Preview[I].BaseAlpha[J] * Preview[I].Alpha;
      Statics[Index].Texture.X := Preview[I].BaseX[J] + Theme.Main.PreviewSlideX * (1 - Preview[I].Alpha);
    end;
  end;
end;

destructor TScreenMain.Destroy;
begin
  Guest.Free;
  inherited;
end;

procedure TScreenMain.GuestKey(Key: cardinal);
var C: char;
begin
  if (Key >= SDLK_KP_2) and (Key <= SDLK_KP_9) then Key := SDLK_2 + (Key - SDLK_KP_2);
  if Key = SDLK_KP_ENTER then Key := SDLK_RETURN;
  if Key = SDLK_ESCAPE then
  begin
    FreeAndNil(Guest);
    SoundLib.StartBgMusic;
    Exit;
  end;
  if Guest.Phase = gpJoined then
  begin
    case Key of
      SDLK_UP: Guest.Navigate('up');
      SDLK_DOWN: Guest.Navigate('down');
      SDLK_LEFT: Guest.Navigate('left');
      SDLK_RIGHT: Guest.Navigate('right');
      SDLK_RETURN: Guest.Navigate('select');
      SDLK_BACKSPACE: Guest.Navigate('back');
    end;
    Exit;
  end;
  if Guest.Phase = gpConnecting then Exit;
  if Key = SDLK_RETURN then
  begin
    if Length(Guest.Code) = 4 then Guest.Join(Ini.RemoteBridgeServerUrl, Ini.Name[0]);
    Exit;
  end;
  if Key = SDLK_BACKSPACE then
  begin
    Guest.Phase := gpCode;
    if Guest.Code <> '' then Delete(Guest.Code, Length(Guest.Code), 1);
  end
  else if Key < 128 then
  begin
    C := UpCase(Chr(Key));
    if (Length(Guest.Code) < 4) and (Pos(C, 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789') > 0) then
      Guest.Code := Guest.Code + C;
  end;
end;

procedure TScreenMain.DrawGuest;
var WasBlending: boolean; I: integer;
  procedure Line(Y, Size: integer; const Value: UTF8String);
  begin
    if Value = '' then Exit;
    with Text[GuestLabel] do
    begin
      Visible := true;
      Align := 1;
      X := RenderW div 2;
      SingleLineWidth := RenderW * 8 div 10;
      if Guest = nil then
      begin
        X := RenderW * 6 div 32;
        SingleLineWidth := RenderW * 9 div 32;
      end;
    end;
    Text[GuestLabel].Y := RenderH * Y div 100;
    Text[GuestLabel].Size := Size;
    Text[GuestLabel].Text := Value;
    Text[GuestLabel].Draw;
    Text[GuestLabel].Visible := false;
  end;
begin
  WasBlending := Renderer.Blend;
  Renderer.Blend := true;
  if Guest = nil then
    Renderer.DrawQuad(RenderW div 32, RenderH div 20, 0, RenderW * 10 div 32,
      RenderH * 3 div 40, 0, 0, 0, 0.6)
  else
    Renderer.DrawQuad(0, 0, 0, RenderW, RenderH, 0, 0, 0, 0.55);
  Renderer.Blend := WasBlending;
  if Guest = nil then
  begin
    Line(7, 16, '[J]  ' + Language.Translate('REMOTE_JOIN'));
    Exit;
  end;
  Guest.Poll;
  if Guest.ErrorDetail <> '' then
  begin
    Log.LogWarn(Guest.ErrorDetail, 'Remote guest');
    Guest.ErrorDetail := '';
  end;
  if Guest.Phase = gpJoined then
  begin
    Line(8, 24, Guest.Screen);
    Line(18, 19, Guest.Roster);
    Line(30, 30, Guest.Song);
    if Guest.Count > 0 then
    begin
      for I := 0 to Guest.Count - 1 do
        if I = Guest.Selected then Line(42 + 7 * I, 22, '>  ' + Guest.Titles[I])
        else Line(42 + 7 * I, 18, Guest.Titles[I]);
    end
    else Line(46, 34, Guest.Lyrics);
    if Guest.Count = 0 then Line(60, 26, Guest.Scores);
    if Guest.Paused then Line(70, 18, Language.Translate('REMOTE_PAUSED'));
    if Guest.ReadyToStart then Line(81, 16, Language.Translate('REMOTE_START'))
    else if Guest.Controller then Line(81, 16, Language.Translate('REMOTE_KEYS'));
    Line(89, 15, Language.Translate('REMOTE_LEAVE'));
  end
  else
  begin
    Line(20, 32, Language.Translate('REMOTE_JOIN'));
    Line(33, 20, Language.Translate('REMOTE_CODE'));
    Line(44, 44, Guest.Code + StringOfChar('_', 4 - Length(Guest.Code)));
    if Guest.Phase = gpFailed then
    begin
      if Guest.Disconnected then Line(60, 18, Language.Translate('REMOTE_DISCONNECTED'))
      else Line(60, 18, Language.Translate(Guest.ErrorKey));
    end;
    if Guest.Phase = gpConnecting then Line(60, 18, Language.Translate('REMOTE_CONNECTING'));
    Line(75, 16, Language.Translate('REMOTE_JOIN_KEYS'));
  end;
end;

function TScreenMain.Draw: boolean;
begin
  UpdatePreviews;
  ScreenSong.ApplyLibraryRefresh;
  if Assigned(Songs) and (Songs.FailedSongCount <> LastFailedSongCount) then
  begin
    LastFailedSongCount := Songs.FailedSongCount;
    Text[TextSongLoadWarning].Visible := LastFailedSongCount > 0;
    Text[TextSongLoadWarning].Text := Format(Language.Translate('SONG_LOAD_WARNING'),
      [LastFailedSongCount]);
  end;
  if Guest = nil then Result := inherited Draw
  else Result := DrawBG;
  DrawGuest;

  if not ScreenPopupError.Visible then
  begin
    if WantSoftwareRenderingMsg then
    begin
      WantSoftwareRenderingMsg := false;
      ScreenPopupError.ShowPopup(Language.Translate('ERROR_SOFTWARE_RENDERING'));
    end
    // e.g. the configured audio input did not start and another one is used
    else if (AudioInputMessage <> '') then
    begin
      ScreenPopupError.ShowPopup(AudioInputMessage);
      AudioInputMessage := '';
    end;
  end;
end;

procedure TScreenMain.SetInteraction(Num: integer);
begin
  inherited SetInteraction(Num);
  if not Theme.Main.DynamicDescription then Exit;
  Text[TextDescription].Text     := Theme.Main.Description[Interaction];
  Text[TextDescriptionLong].Text := Theme.Main.DescriptionLong[Interaction];
end;

end.
