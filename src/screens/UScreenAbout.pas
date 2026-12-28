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
 * $URL: $
 * $Id: $
 *}

unit UScreenAbout;

interface

{$IFDEF FPC}
  {$MODE Delphi}
{$ENDIF}

{$I switches.inc}

uses
  UDisplay,
  UIni,
  UMenu,
  UMusic,
  UThemes,
  sdl2,
  SysUtils;

type
  TScreenAbout = class(TMenu)
    private
      ShowCreditsRequested: boolean;
    public
      TextOverview:    integer;
      procedure ShowCreditsInAbout;
      constructor Create; override;
      function ParseInput(PressedKey: cardinal; CharCode: UCS4Char; PressedDown: boolean; Repeated: boolean = false): boolean; override;
      procedure OnShow; override;
      procedure OnHide; override;

      procedure SetOverview;
  end;

const
  ID='ID_002';   //for help system

implementation

uses
  UCommon,
  UDataBase,
  UGraphic,
  UHelp,
  ULanguage,
  ULog,
  USong,
  USongs,
  UUnicodeUtils,
  Classes;

function TScreenAbout.ParseInput(PressedKey: cardinal; CharCode: UCS4Char; PressedDown: boolean; Repeated: boolean = false): boolean;
begin
  Result := true;
  if (PressedDown) then
  begin // Key Down
    // check normal keys
    case PressedKey of
      SDLK_C:
        begin
          if not ShowCreditsRequested then
            ShowCreditsInAbout
          else begin
            ShowCreditsRequested := false;
            SetOverview;
          end;
        end;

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
          Ini.Save;
          AudioPlayback.PlaySound(SoundLib.Back);
          FadeTo(@ScreenMain);
        end;
      SDLK_TAB:
        begin
          ScreenPopupHelp.ShowPopup();
        end;
      SDLK_RETURN:
        begin
          //Exit Button Pressed
          if Interaction = 1 then
          begin
            AudioPlayback.PlaySound(SoundLib.Back);
            FadeTo(@ScreenMain);
          end;

          // UltraStar Community Edition team credits
          if Interaction = 0 then
          begin
            if not ShowCreditsRequested then
              ShowCreditsInAbout
            else begin
              ShowCreditsRequested := false;
              SetOverview;
            end;
          end;
        end;
      SDLK_LEFT:
      begin
          InteractPrev;
      end;
      SDLK_RIGHT:
      begin
          InteractNext;
      end;
      SDLK_UP:
      begin
          InteractPrev;
      end;
      SDLK_DOWN:
      begin
          InteractNext;
      end;
    end;
  end;
end;

constructor TScreenAbout.Create;
begin
  inherited Create;

  TextOverview := AddText(Theme.AboutMain.TextOverview);

  LoadFromTheme(Theme.AboutMain);

  AddButton(Theme.AboutMain.ButtonCredits);
  AddButton(Theme.AboutMain.ButtonExit);

  Interaction := 0;
end;

procedure TScreenAbout.OnShow;
begin
  inherited;

  if not Help.SetHelpID(ID) then
    Log.LogWarn('No Entry for Help-ID ' + ID, 'ScreenAbout');

  if not ShowCreditsRequested then
    SetOverview;
end;

procedure TScreenAbout.SetOverview;
var
  Overview: UTF8String;
begin
  // Format overview
  Overview := Language.Translate('ABOUT_OVERVIEW');
  Text[0].Text := Overview;
end;

procedure TScreenAbout.ShowCreditsInAbout;
var
  S: UTF8String;
begin
  ShowCreditsRequested := true;
  S := 'UltraStar Community Edition:\n' +
    'Daniel Gruss, Tycho Schottdorf, Wiccio, Supergecki, Thallion\n\n' +
    'UltraStar Deluxe & UltraStar:\n' +
    'corvus5, Karl-Michael Schindler, Tobias Gunkel, s09bQ5, basisbit, Philipp Steinhardt, ' +
    'barbeque-squared, Jay Binks, Daniel Gruss, bohning, mog, complexlogic, RattleSN4K3, ' +
    'blindy, canni, brianch, eddie-0815, Alexander S., mota, AlexanderS, DeinAlptraum, ' +
    'daniel-j, Alexander Eckart, f1fth_freed0m, HermannDppes, TheNailDev, ePirat, memcopy, ' +
    'rhaamo, mezzox, Wiccio, Yannis4444, Benedikt Krueger, crazy_joker, davidus01, Jesper ' +
    'Almstrom, lotanrm, GaryCXJk, McLP, TheNotary, jose1711, nexus89, shazzzzam, tomkenner, ' +
    'mrtnmtth, sleumas2000, finn-wa, GogolNr1, Goostav5, gunchleoc, hoehermann, j-lag, jekatt, ' +
    'jmfergeau, mkinoo, pkerling, PonPonTheDreambunny, ricardosdl, sarrchri, tobijdc, andy5995, ' +
    'Bronkoknorb, Christoph, diogotcorreia, douardda, DoubleDee73, Kapouy, letscodehu, luto, ' +
    'Marcus Haehnel, mawiak, mobacon, philocalyst, qamil95, raulmt, samcarton, seigneurfuo, ' +
    'skerit, sresjure, taligentx, Travisrowe, Tycho Schottdorf, profoX, d0ccrazy, ' +
    'elBandito07, flokuep, hawkear,\n' +
    Format(Language.Translate('ABOUT_PROJECT_TEAM'), ['UltraStar Deluxe World Party MOD']);

  // Assign text to the about text control. Some code paths set Text[0],
  // some store the index in TextOverview — update both to be safe.
  if (Length(Text) > 0) then
    Text[0].Text := S;

  if (TextOverview >= 0) and (TextOverview < Length(Text)) then
    Text[TextOverview].Text := S;
end;

procedure TScreenAbout.OnHide;
begin
  inherited;
  ShowCreditsRequested := false;
end;

end.
