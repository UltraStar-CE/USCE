unit UScreenPartyTicTacToe;

{$IFDEF FPC}{$MODE Delphi}{$ENDIF}
{$I switches.inc}

interface

uses UMenu, UPartyTicTacToe;

type
  TScreenPartyTicTacToe = class(TMenu)
  private
    FTitle, FTeams, FStatus, FHelp: integer;
    FMark: array[TTicTacToeTile] of integer;
    FSelected: TTicTacToeTile;
    function TileHeight: integer;
    function TileWidth: integer;
    function BoardLeft: integer;
    function BoardTop: integer;
    procedure ContinueParty;
  public
    constructor Create; override;
    procedure OnShow; override;
    function Draw: boolean; override;
    function ParseInput(PressedKey: cardinal; CharCode: UCS4Char; PressedDown: boolean;
      Repeated: boolean = false): boolean; override;
    function ParseMouse(MouseButton: integer; BtnDown: boolean; X, Y: integer): boolean; override;
  end;

implementation

uses Math, SysUtils, sdl2, UCommon, UGraphic, ULanguage, UMusic, UParty, URemoteBridgeIPC,
  UHelp, ULog, UMenuBackground, URenderer, UThemes;

const
  Mark: array[TTicTacToeTeam] of UTF8String = ('', 'X', 'O');

constructor TScreenPartyTicTacToe.Create;
var
  Style: TThemeText;
  Tile: TTicTacToeTile;
begin
  inherited;
  AddBackground(Theme.PartyNewRound.Background);
  Style := Theme.PartyNewRound.TextNextRoundNo;
  Style.Align := 1;
  Style.ColR := 1;
  Style.ColG := 1;
  Style.ColB := 1;
  Style.Text := '';
  Style.Size := 28;
  FTitle := AddText(Style);
  for Tile := Low(TTicTacToeTile) to High(TTicTacToeTile) do FMark[Tile] := AddText(Style);
  Style.Size := 18;
  FTeams := AddText(Style);
  FStatus := AddText(Style);
  Style.Size := 14;
  FHelp := AddText(Style);
end;

function TScreenPartyTicTacToe.TileHeight: integer;
begin
  Result := RenderH div 6;
end;

function TScreenPartyTicTacToe.TileWidth: integer;
begin
  Result := EnsureRange(Round(TileHeight * ScreenH * RenderW / (RenderH * ScreenW)), 1, RenderW div 4);
end;

function TScreenPartyTicTacToe.BoardLeft: integer;
begin
  Result := (RenderW - 3 * TileWidth) div 2;
end;

function TScreenPartyTicTacToe.BoardTop: integer;
begin
  Result := RenderH * 22 div 100;
end;

procedure TScreenPartyTicTacToe.OnShow;
var
  Board: TTicTacToeBoard;
  Tile: TTicTacToeTile;
  Owner: TTicTacToeTeam;
begin
  inherited;
  if not Help.SetHelpID('ID_086') then
    Log.LogWarn('No Entry for Help-ID ID_086', 'ScreenPartyTicTacToe');
  Board := Party.TicTacToe;
  if not Assigned(Board) then Exit;
  if Assigned(RemoteBridgeIPC) then RemoteBridgeIPC.SendGameState('party_tic_tac_toe', 0, 0);

  Text[FTitle].X := RenderW div 2;
  Text[FTitle].Y := RenderH * 8 div 100;
  Text[FTitle].Text := Language.Translate('PARTY_SESSION_TIC_TAC_TOE');
  Text[FTeams].X := RenderW div 2;
  Text[FTeams].Y := RenderH * 15 div 100;
  Text[FTeams].SingleLineWidth := RenderW - 64;
  Text[FTeams].Text := Format(Language.Translate('PARTY_TIC_TAC_TOE_TEAMS'),
    [Party.Teams[0].Name, Party.Teams[1].Name]);

  FSelected := Low(TTicTacToeTile);
  for Tile := High(TTicTacToeTile) downto Low(TTicTacToeTile) do
  begin
    Owner := Board.Owner[Tile];
    if Owner = ptUnclaimed then FSelected := Tile;
    Text[FMark[Tile]].Text := Mark[Owner];
  end;

  Text[FStatus].X := RenderW div 2;
  Text[FStatus].Y := RenderH * 79 div 100;
  Text[FStatus].SingleLineWidth := RenderW - 64;
  Text[FHelp].X := RenderW div 2;
  Text[FHelp].Y := RenderH * 86 div 100;
  Text[FHelp].SingleLineWidth := RenderW - 64;
  if Board.Finished then
  begin
    if Board.Winner = ptUnclaimed then
      Text[FStatus].Text := Language.Translate('PARTY_TIC_TAC_TOE_DRAW')
    else
      Text[FStatus].Text := Format(Language.Translate('PARTY_TIC_TAC_TOE_WIN'),
        [Party.Teams[Ord(Board.Winner) - 1].Name]);
    Text[FHelp].Text := Language.Translate('PARTY_TIC_TAC_TOE_FINISH');
  end
  else
  begin
    Text[FStatus].Text := Format(Language.Translate('PARTY_TIC_TAC_TOE_TURN'),
      [Party.Teams[Ord(Board.Turn) - 1].Name]);
    Text[FHelp].Text := Language.Translate('PARTY_TIC_TAC_TOE_PICK');
  end;
end;

function TScreenPartyTicTacToe.Draw: boolean;
var
  Board: TTicTacToeBoard;
  Tile: TTicTacToeTile;
  Width, Height, X, Y: integer;
  Team: TTicTacToeTeam;
  Color: TRGB;
  WasBlending: boolean;
begin
  if not TMenuBackground.SuppressDrawing then
  begin
    Renderer.SetClearColor(0, 0, 0, 1);
    Renderer.ClearFrameBuffer(CLEAR_COLOR or CLEAR_DEPTH);
  end;
  DrawBG;
  WasBlending := Renderer.Blend;
  Renderer.Blend := true;
  Renderer.DrawQuad(RenderW div 8, RenderH * 4 div 100, 0, RenderW * 3 div 4,
    RenderH * 89 div 100, 0, 0, 0, 0.62);
  Renderer.Blend := WasBlending;
  Board := Party.TicTacToe;
  Width := TileWidth;
  Height := TileHeight;
  if Assigned(Board) then
    for Tile := Low(TTicTacToeTile) to High(TTicTacToeTile) do
    begin
      X := BoardLeft + (Tile mod 3) * Width;
      Y := BoardTop + (Tile div 3) * Height;
      Text[FMark[Tile]].X := X + Width div 2;
      Text[FMark[Tile]].Y := Y + Height div 2 - 14;
      Team := Board.Owner[Tile];
      if (Tile = FSelected) and not Board.Finished then
        Renderer.DrawQuad(X + 1, Y + 1, 0, Width - 2, Height - 2, 1, 1, 1, 1);
      if Team = ptUnclaimed then
        Renderer.DrawQuad(X + 4, Y + 4, 0, Width - 8, Height - 8, 0.2, 0.22, 0.25, 1)
      else
      begin
        Color := GetPlayerColor(Party.Teams[Ord(Team) - 1].ColorIndex);
        Renderer.DrawQuad(X + 4, Y + 4, 0, Width - 8, Height - 8,
          Color.R * 0.6, Color.G * 0.6, Color.B * 0.6, 1);
      end;
    end;
  DrawFG;
  Result := true;
end;

procedure TScreenPartyTicTacToe.ContinueParty;
begin
  if not Assigned(Party.TicTacToe) then Exit;
  if Party.TicTacToe.Finished then FadeTo(@ScreenMain, SoundLib.Back)
  else if Party.SelectTicTacToeTile(FSelected) then FadeTo(@ScreenPartyNewRound, SoundLib.Start);
end;

function TScreenPartyTicTacToe.ParseInput(PressedKey: cardinal; CharCode: UCS4Char;
  PressedDown: boolean; Repeated: boolean): boolean;
begin
  Result := true;
  if not PressedDown then Exit;
  case PressedKey of
    SDLK_LEFT: FSelected := (FSelected div 3) * 3 + (FSelected + 2) mod 3;
    SDLK_RIGHT: FSelected := (FSelected div 3) * 3 + (FSelected + 1) mod 3;
    SDLK_UP: FSelected := (FSelected + 6) mod TicTacToeTileCount;
    SDLK_DOWN: FSelected := (FSelected + 3) mod TicTacToeTileCount;
    SDLK_RETURN: if not Repeated then ContinueParty;
    SDLK_TAB: if not Repeated then ScreenPopupHelp.ShowPopup;
    SDLK_Q: Result := false;
    SDLK_ESCAPE, SDLK_BACKSPACE:
      if not Repeated then
        if Assigned(Party.TicTacToe) and Party.TicTacToe.Finished then ContinueParty
        else CheckFadeTo(@ScreenMain, 'MSG_END_PARTY');
  end;
end;

function TScreenPartyTicTacToe.ParseMouse(MouseButton: integer; BtnDown: boolean; X, Y: integer): boolean;
var Width, Height: integer;
begin
  Result := true;
  if not BtnDown then Exit;
  if MouseButton = SDL_BUTTON_RIGHT then Exit(ParseInput(SDLK_ESCAPE, 0, true));
  if MouseButton <> SDL_BUTTON_LEFT then Exit;
  Width := TileWidth;
  Height := TileHeight;
  X := Round(X * RenderW / ScreenW) - BoardLeft;
  Y := Round(Y * RenderH / ScreenH) - BoardTop;
  if (X < 0) or (Y < 0) or (X >= 3 * Width) or (Y >= 3 * Height) then Exit;
  FSelected := (Y div Height) * 3 + X div Width;
  ContinueParty;
end;

end.
