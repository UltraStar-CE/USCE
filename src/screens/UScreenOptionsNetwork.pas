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
 * $URL:  $
 * $Id: $
 *}

unit UScreenOptionsNetwork;

interface

{$IFDEF FPC}
  {$MODE Delphi}
{$ENDIF}

{$I switches.inc}

uses
  UCompanionViews,
  UDisplay,
  UIni,
  UMenu,
  UMusic,
  UThemes,
  sdl2;

type
  TScreenOptionsNetwork = class(TOptionsMenu)
  private
    RemoteDefaultViewIndex: integer;
    RemoteBridgeServerUrlIndex: integer;
    RemoteEditingSlide: integer;
    RemoteEditingOriginal: UTF8String;
    RemoteEditingText: UTF8String;

    procedure SelectCompanionView(ForwardDirection: boolean);
    function IsRemoteTextSlide(Slide: integer): boolean;
    function GetRemoteText(Slide: integer): UTF8String;
    function GetRemoteDefaultText(Slide: integer): UTF8String;
    function GetRemoteDisplayText(Slide: integer): UTF8String;
    procedure SetRemoteText(Slide: integer; const Value: UTF8String);
    procedure AddRemoteTextSlide(const Caption, Value: UTF8String; var Data: integer);
    procedure RefreshRemoteSlide(Slide: integer; const Value: UTF8String; Writable: boolean = false);
    procedure RefreshRemoteSlides;
    procedure StartRemoteTextEdit(Slide: integer);
    procedure StopRemoteTextEdit(Save: boolean);

  public
    constructor Create; override;
    function ParseInput(PressedKey: cardinal; CharCode: UCS4Char; PressedDown: boolean; Repeated: boolean = false): boolean; override;
    procedure OnShow; override;

  protected
    procedure LoadWidgets; override;
  end;

const
  ID='ID_079';   //for help system

implementation

uses
  UGraphic,
  UHelp,
  ULanguage,
  ULog,
  UMain,
  URemoteBridgeIPC,
  UUnicodeUtils,
  SysUtils;

type
  InteractionID = (
    iRemoteEnabledSlide,
    iRemoteDefaultViewSlide,
    iRemoteServerUrlSlide,
    iBackButton
  );

function SingleOption(const Value: UTF8String): TUTF8StringArray;
begin
  Result := nil;
  SetLength(Result, 1);
  Result[0] := Value;
end;

function TScreenOptionsNetwork.IsRemoteTextSlide(Slide: integer): boolean;
begin
  Result := Slide in [
    Ord(iRemoteServerUrlSlide)
  ];
end;

function TScreenOptionsNetwork.GetRemoteText(Slide: integer): UTF8String;
begin
  case InteractionID(Slide) of
    iRemoteServerUrlSlide:
      Result := Ini.RemoteBridgeServerUrl;
  else
    Result := '';
  end;
end;

function TScreenOptionsNetwork.GetRemoteDefaultText(Slide: integer): UTF8String;
begin
  case InteractionID(Slide) of
    iRemoteServerUrlSlide:
      Result := DEFAULT_REMOTE_BRIDGE_SERVER_URL;
  else
    Result := '';
  end;
end;

function TScreenOptionsNetwork.GetRemoteDisplayText(Slide: integer): UTF8String;
begin
  Result := GetRemoteText(Slide);
  if (Trim(Result) = '') then
    Result := GetRemoteDefaultText(Slide);
end;

procedure TScreenOptionsNetwork.SetRemoteText(Slide: integer; const Value: UTF8String);
begin
  case InteractionID(Slide) of
    iRemoteServerUrlSlide:
      begin
        Ini.RemoteBridgeServerUrl := Trim(Value);
        if (Ini.RemoteBridgeServerUrl = '') then
          Ini.RemoteBridgeServerUrl := DEFAULT_REMOTE_BRIDGE_SERVER_URL;
      end;
  end;

  RefreshRemoteSlide(Slide, GetRemoteDisplayText(Slide));
end;

procedure TScreenOptionsNetwork.AddRemoteTextSlide(const Caption, Value: UTF8String; var Data: integer);
var
  Slide: integer;
  Values: TUTF8StringArray;
begin
  Data := 0;
  Values := SingleOption(Value);
  Slide := AddSelectSlide(Caption, Data, Values);
  SelectsS[Slide].ShowArrows := false;
end;

procedure TScreenOptionsNetwork.RefreshRemoteSlide(Slide: integer; const Value: UTF8String; Writable: boolean);
begin
  if (Slide < 0) or (Slide > High(SelectsS)) then
    Exit;

  if (Length(SelectsS[Slide].TextOptT) = 0) then
    SetLength(SelectsS[Slide].TextOptT, 1);
  if Writable and (Value = '') then
    SelectsS[Slide].TextOptT[0] := ' '
  else
    SelectsS[Slide].TextOptT[0] := Value;
  SelectsS[Slide].ShowArrows := false;
  SelectsS[Slide].GenLines;
  SelectsS[Slide].SetSelectOpt(0);
  if (Length(SelectsS[Slide].TextOpt) > 0) then
  begin
    SelectsS[Slide].TextOpt[0].Writable := Writable;
    SelectsS[Slide].TextOpt[0].Selected := Writable;
  end;
end;

procedure TScreenOptionsNetwork.RefreshRemoteSlides;
begin
  SelectsS[Ord(iRemoteEnabledSlide)].SetSelectOpt(Ini.RemoteBridgeEnabled);
  SelectsS[Ord(iRemoteDefaultViewSlide)].SetSelectOpt(Ord(Ini.RemoteBridgeDefaultView));
  RefreshRemoteSlide(Ord(iRemoteServerUrlSlide), GetRemoteDisplayText(Ord(iRemoteServerUrlSlide)));
end;

const
  CompanionViewLabels: array[TCompanionView] of string = (
    'SING_OPTIONS_NETWORK_REMOTE_FULL', 'SING_OPTIONS_NETWORK_REMOTE_CATALOG', 'SING_OPTIONS_NETWORK_REMOTE_RADIO');

procedure TScreenOptionsNetwork.SelectCompanionView(ForwardDirection: boolean);
begin
  AudioPlayback.PlaySound(SoundLib.Option);
  if ForwardDirection then InteractInc else InteractDec;
  Ini.RemoteBridgeDefaultView := TCompanionView(RemoteDefaultViewIndex);
  RemoteBridgeIPC.UpdateCompanionViews;
end;

procedure TScreenOptionsNetwork.StartRemoteTextEdit(Slide: integer);
begin
  if not IsRemoteTextSlide(Slide) then
    Exit;

  RemoteEditingSlide := Slide;
  RemoteEditingOriginal := GetRemoteDisplayText(Slide);
  RemoteEditingText := RemoteEditingOriginal;
  RefreshRemoteSlide(Slide, RemoteEditingText, true);
  StartTextInput;
end;

procedure TScreenOptionsNetwork.StopRemoteTextEdit(Save: boolean);
begin
  if (RemoteEditingSlide < 0) then
    Exit;

  StopTextInput;
  if Save then
  begin
    SetRemoteText(RemoteEditingSlide, RemoteEditingText);
    Ini.Save;
    ApplyRemoteBridgeSettings;
  end
  else
    RefreshRemoteSlide(RemoteEditingSlide, GetRemoteDisplayText(RemoteEditingSlide));

  RemoteEditingSlide := -1;
  RemoteEditingOriginal := '';
  RemoteEditingText := '';
end;

function TScreenOptionsNetwork.ParseInput(PressedKey: cardinal; CharCode: UCS4Char; PressedDown: boolean; Repeated: boolean = false): boolean;
begin
  Result := true;

  if (PressedDown) then
  begin // Key Down

    if (RemoteEditingSlide >= 0) then
    begin
      if (IsPrintableChar(CharCode)) then
      begin
        RemoteEditingText := RemoteEditingText + UCS4ToUTF8String(CharCode);
        RefreshRemoteSlide(RemoteEditingSlide, RemoteEditingText, true);
        Exit;
      end;

      case PressedKey of
        SDLK_ESCAPE:
          StopRemoteTextEdit(false);
        SDLK_RETURN:
          StopRemoteTextEdit(true);
        SDLK_BACKSPACE:
          begin
            if LengthUTF8(RemoteEditingText) > 0 then
              UTF8Delete(RemoteEditingText, LengthUTF8(RemoteEditingText), 1);
            RefreshRemoteSlide(RemoteEditingSlide, RemoteEditingText, true);
          end;
        SDLK_TAB:
          ScreenPopupHelp.ShowPopup();
      end;
      Exit;
    end;

    // check special keys
    case PressedKey of
      SDLK_ESCAPE,
      SDLK_BACKSPACE:
        begin
          Ini.Save;
          ApplyRemoteBridgeSettings;
          AudioPlayback.PlaySound(SoundLib.Back);
          FadeTo(@ScreenOptions);
        end;
      SDLK_TAB:
        begin
          ScreenPopupHelp.ShowPopup();
        end;
      SDLK_RETURN:
        begin
          if IsRemoteTextSlide(SelInteraction) then
          begin
            StartRemoteTextEdit(SelInteraction);
            Exit;
          end;

          if (SelInteraction = ord(iBackButton)) then
          begin
            Ini.Save;
            ApplyRemoteBridgeSettings;
            AudioPlayback.PlaySound(SoundLib.Back);
            FadeTo(@ScreenOptions);
          end;
        end;
      SDLK_DOWN:
        begin
          if (SelInteraction = ord(iBackButton)) then
            Interaction := 0
          else
            InteractNext;
        end;
      SDLK_UP :
        begin
          if (SelInteraction = 0) then
            Interaction := ord(iBackButton)
          else
            InteractPrev;
        end;
      SDLK_RIGHT, SDLK_LEFT:
        begin
          if SelInteraction = Ord(iRemoteDefaultViewSlide) then
            SelectCompanionView(PressedKey = SDLK_RIGHT)
          else if SelInteraction = Ord(iRemoteEnabledSlide) then
          begin
            AudioPlayback.PlaySound(SoundLib.Option);
            if PressedKey = SDLK_RIGHT then InteractInc else InteractDec;
            Ini.RemoteBridgeEnabled := SelectsS[Ord(iRemoteEnabledSlide)].SelectOptInt;
          end;
        end;
    end;
  end;
end;

constructor TScreenOptionsNetwork.Create;
begin
  inherited Create;
  Description := Language.Translate('SING_OPTIONS_NETWORK_DESC');
  WhereAmI := Language.Translate('SING_OPTIONS_NETWORK_WHEREAMI');
  RemoteEditingSlide := -1;
  Load;

  Interaction := 0;
end;

procedure TScreenOptionsNetwork.OnShow;
begin
  inherited;

  if not Help.SetHelpID(ID) then
    Log.LogError('No Entry for Help-ID ' + ID + ' (ScreenOptionsNetwork)');

  RefreshRemoteSlides;
  Interaction := 0;
end;

procedure TScreenOptionsNetwork.LoadWidgets;
var
  View: TCompanionView;
  ViewLabels: TUTF8StringArray;
begin
  AllowGrid := true;
  AddSelectSlide('SING_OPTIONS_NETWORK_REMOTE_ENABLED', Ini.RemoteBridgeEnabled, ITabsTranslated);
  SetLength(ViewLabels, Ord(High(TCompanionView)) + 1);
  for View := Low(TCompanionView) to High(TCompanionView) do
    ViewLabels[Ord(View)] := Language.Translate(CompanionViewLabels[View]);
  RemoteDefaultViewIndex := Ord(Ini.RemoteBridgeDefaultView);
  AddSelectSlide('SING_OPTIONS_NETWORK_REMOTE_DEFAULT_VIEW', RemoteDefaultViewIndex, ViewLabels);
  SelectsS[Ord(iRemoteDefaultViewSlide)].ShowArrows := true;
  AddRemoteTextSlide('SING_OPTIONS_NETWORK_REMOTE_SERVER_URL', GetRemoteDisplayText(Ord(iRemoteServerUrlSlide)), RemoteBridgeServerUrlIndex);
  SelectsS[Ord(iRemoteServerUrlSlide)].FullWidth := true;
end;

end.
