unit UInputSource;
{$mode Delphi}{$H+}
interface
uses UScale;
type TPlayerInputSource = (pisNone, pisLocal, pisDirect, pisServer);
  TInputBadgeScreen = (ibsSetup, ibsSing, ibsScore);
function PlayerInputSource(PlayerIndex: integer; LocalCount: integer = -1): TPlayerInputSource;
procedure DrawInputSourceBadge(Source: TPlayerInputSource; X, Y, W, H: single;
  Screen: TInputBadgeScreen = ibsSetup; Opacity: single = 1;
  LayoutMode: TLayoutScaleMode = lsStretch; MicConflict: boolean = false);
procedure DrawMicConflictBadge(X, Y, Size, Opacity: single);
procedure DrawPartyHandoffBadge(Phone: boolean; Slot: integer; X, Y, Size: single);
procedure ReleaseInputSourceBadges;
implementation
uses Math, SysUtils, Types, UIni, URecord, URemoteInput, UPhoneAudio, URenderer,
  UCommon, UThemes, USkins, USong, UGraphic, UParty, UPath, fpjson, jsonparser;
var CachedAt: array[0..IMaxPlayerCount-1] of QWord;
    CachedSource: array[0..IMaxPlayerCount-1] of TPlayerInputSource;
    Glyphs: array[pisLocal..pisServer] of TTexture;
    MicConflictGlyph: TTexture;
    HandsetGlyph: TTexture;
function PlayerInputSource(PlayerIndex: integer; LocalCount: integer): TPlayerInputSource;
var Local: TBooleanDynArray; Data: TJSONData; ExpectedOwner: UTF8String;
begin
  Result := pisNone;
  if (PlayerIndex < 0) or (PlayerIndex >= IMaxPlayerCount) then Exit;
  ExpectedOwner := '';
  if Assigned(Party) then ExpectedOwner := Party.TeamSingerPhoneId(PlayerIndex);
  if (ExpectedOwner <> '') and (not PhoneAudio.SupportsOwnerChecks or
     (RemoteInputProcessor.AssignedPlayerId(PlayerIndex) <> ExpectedOwner)) then Exit;
  if (not Assigned(Party) or not Party.LocalTeamSingerSlot(PlayerIndex)) and
     RemoteInputProcessor.HasAssignedPlayer(PlayerIndex) then
  begin
    if (CachedAt[PlayerIndex] = 0) or (GetTickCount64 - CachedAt[PlayerIndex] >= 100) then
    begin
      CachedAt[PlayerIndex] := GetTickCount64;
      CachedSource[PlayerIndex] := pisServer;
      Data := nil;
      try
        try
          if PhoneAudio.Enabled then
          begin
            Data := GetJSON(string(PhoneAudio.Status(PlayerIndex)));
            if (Data is TJSONObject) and (TJSONObject(Data).Get('audioRoute', '') = 'direct') then
              CachedSource[PlayerIndex] := pisDirect;
          end;
        except end;
      finally Data.Free; end;
    end;
    Exit(CachedSource[PlayerIndex]);
  end;
  CachedAt[PlayerIndex] := 0;
  if (LocalCount < 0) and Assigned(ScreenName) and Assigned(ScreenSong) and
     Assigned(Party) and not Party.bPartyGame and (ScreenSong.Mode in [smNormal, smMedley]) then
    LocalCount := ScreenName.LocalPlayerCount;
  if (LocalCount >= 0) and (PlayerIndex >= LocalCount) then Exit;
  AudioInputProcessor.CheckPlayersConfig(IMaxPlayerCount, Local);
  if Local[PlayerIndex] then Result := pisLocal;
end;
function SegmentDistance(X,Y,X1,Y1,X2,Y2: double): double;
var T, DX, DY: double;
begin
  DX:=X2-X1; DY:=Y2-Y1;
  T:=EnsureRange(((X-X1)*DX+(Y-Y1)*DY)/Max(0.0001,DX*DX+DY*DY),0.0,1.0);
  Result:=Hypot(X-X1-T*DX,Y-Y1-T*DY);
end;

function ArcDistance(X,Y,CX,CY,Radius,A,B: double): double;
var Angle: double;
begin
  Angle:=ArcTan2(Y-CY,X-CX);
  if Angle<0 then Angle:=Angle+2*Pi;
  if (Angle>=A) and (Angle<=B) then Result:=Abs(Hypot(X-CX,Y-CY)-Radius)
  else Result:=Min(Hypot(X-CX-Cos(A)*Radius,Y-CY-Sin(A)*Radius),
    Hypot(X-CX-Cos(B)*Radius,Y-CY-Sin(B)*Radius));
end;

function CreateBadgeGlyph(Source: TPlayerInputSource; Handset: boolean = false): TTexture;
const Resolution=96;
var Pixels: array[0..Resolution*Resolution*4-1] of byte;
  PX,PY,I,Offset: integer; X,Y,D,Coverage: double;
begin
  // Rasterize once with subpixel coverage, then use the renderer's filtered
  // texture path. No platform-specific line rasterization or extra assets.
  for PY:=0 to Resolution-1 do
    for PX:=0 to Resolution-1 do
    begin
      X:=(PX+0.5)*24/Resolution; Y:=(PY+0.5)*24/Resolution;
      if Handset then
      begin
        D := Abs(Hypot(Max(Abs(X - 12) - 4, 0), Max(Abs(Y - 12) - 7, 0)) - 2) - 0.8;
        D := Min(D, Hypot(X - 12, Y - 18) - 1);
      end
      else if Source=pisLocal then
      begin
        D:=SegmentDistance(X,Y,10,6,10,11)-2.5;
        D:=Min(D,ArcDistance(X,Y,10,11,5,0,Pi)-0.8);
        D:=Min(D,SegmentDistance(X,Y,5,9,5,11)-0.8);
        D:=Min(D,SegmentDistance(X,Y,15,9,15,11)-0.8);
        D:=Min(D,SegmentDistance(X,Y,10,16,10,20)-0.8);
        D:=Min(D,SegmentDistance(X,Y,10,20,18,20)-0.8);
        D:=Min(D,SegmentDistance(X,Y,18,20,18,17)-0.8);
      end
      else
      begin
        D:=Hypot(X-12,Y-20)-1.2;
        for I:=1 to 3 do D:=Min(D,ArcDistance(X,Y,12,20,I*5,Pi*1.25,Pi*1.75)-0.85);
        if Source=pisServer then
        begin
          // Clear a small area behind the exclamation mark for legibility.
          if (X>18) and (Y>10) then D:=100;
          D:=Min(D,SegmentDistance(X,Y,21,11,21,16)-0.9);
          D:=Min(D,Hypot(X-21,Y-19)-1);
        end;
      end;
      Coverage:=EnsureRange(0.5-D*Resolution/24,0.0,1.0);
      Offset:=(PY*Resolution+PX)*4;
      Pixels[Offset]:=255; Pixels[Offset+1]:=255; Pixels[Offset+2]:=255;
      Pixels[Offset+3]:=Round(Coverage*255);
    end;
  Result:=Renderer.CreateTexture(PChar(@Pixels[0]),nil,Resolution,Resolution,TEXTURE_TYPE_TRANSPARENT);
end;

procedure ReleaseInputSourceBadges;
var Source: TPlayerInputSource;
begin
  for Source:=pisLocal to pisServer do FreeAndNil(Glyphs[Source]);
  FreeAndNil(MicConflictGlyph);
  FreeAndNil(HandsetGlyph);
end;

procedure DrawPartyHandoffBadge(Phone: boolean; Slot: integer; X, Y, Size: single);
var
  Texture: TTexture;
  Col: TRGB;
begin
  if Size <= 0 then Exit;
  Col := Theme.InputSourceBadges[Ord(ibsSetup)].Color;
  if Phone then
  begin
    if HandsetGlyph = nil then HandsetGlyph := CreateBadgeGlyph(pisDirect, true);
    Texture := HandsetGlyph;
  end
  else
  begin
    if Glyphs[pisLocal] = nil then Glyphs[pisLocal] := CreateBadgeGlyph(pisLocal);
    Texture := Glyphs[pisLocal];
    if (Slot >= 0) and (Slot < IMaxPlayerCount) then
    begin
      Col := GetPlayerColor(Ini.PlayerColor[Slot]);
      Col.R := 0.35 + 0.65 * Col.R;
      Col.G := 0.35 + 0.65 * Col.G;
      Col.B := 0.35 + 0.65 * Col.B;
    end;
  end;
  Texture.X := X;
  Texture.Y := Y;
  Texture.Z := 1;
  Texture.W := Size;
  Texture.H := Size;
  Texture.ScaleMode := lsUniform;
  Texture.Alpha := 1;
  Texture.ColR := Col.R;
  Texture.ColG := Col.G;
  Texture.ColB := Col.B;
  Renderer.DrawTexture(Texture);
end;

function CreateMicConflictGlyph: TTexture;
const Resolution = 64;
var
  Pixels: array[0..Resolution * Resolution * 4 - 1] of byte;
  PX, PY, Offset: integer;
  X, Y, Shape, Mark: double;
begin
  for PY := 0 to Resolution - 1 do
    for PX := 0 to Resolution - 1 do
    begin
      X := (PX + 0.5) * 24 / Resolution;
      Y := (PY + 0.5) * 24 / Resolution;
      Shape := Abs(Max(Y - 22, (Abs(X - 12) - (Y - 3) * 0.55) / 1.14)) - 1.1;
      Mark := Min(SegmentDistance(X, Y, 12, 10, 12, 13.8) - 1.3,
        Hypot(X - 12, Y - 17.1) - 1.13);
      Shape := Min(Shape, Mark);
      Offset := (PY * Resolution + PX) * 4;
      Pixels[Offset] := 255;
      Pixels[Offset + 1] := 255;
      Pixels[Offset + 2] := 255;
      Pixels[Offset + 3] := Round(EnsureRange(0.5 - Shape * Resolution / 24, 0.0, 1.0) * 255);
    end;
  Result := Renderer.CreateTexture(PChar(@Pixels[0]), nil, Resolution, Resolution,
    TEXTURE_TYPE_TRANSPARENT);
end;

procedure DrawMicConflictBadge(X, Y, Size, Opacity: single);
var
  Style: TInputSourceBadgeTheme;
  Texture, CustomTexture: TTexture;
  TextureFile: IPath;
begin
  Style := Theme.InputSourceBadges[Ord(ibsSetup)];
  CustomTexture := nil;
  if Style.ConflictTexture <> '' then
  begin
    TextureFile := Skin.GetTextureFileName(Style.ConflictTexture);
    if TextureFile.IsFile then
      CustomTexture := Renderer.GetTexture(TextureFile, TEXTURE_TYPE_TRANSPARENT);
  end;
  Texture := CustomTexture;
  if Texture = nil then
  begin
    if MicConflictGlyph = nil then MicConflictGlyph := CreateMicConflictGlyph;
    Texture := MicConflictGlyph;
  end;
  try
    Texture.X := X;
    Texture.Y := Y;
    Texture.Z := 1;
    Texture.W := Size;
    Texture.H := Size;
    Texture.ScaleMode := lsUniform;
    Texture.Alpha := Opacity;
    Texture.ColR := Style.ConflictColor.R;
    Texture.ColG := Style.ConflictColor.G;
    Texture.ColB := Style.ConflictColor.B;
    Renderer.DrawTexture(Texture);
  finally
    CustomTexture.Free;
  end;
end;

procedure DrawInputSourceBadge(Source: TPlayerInputSource; X, Y, W, H: single;
  Screen: TInputBadgeScreen; Opacity: single; LayoutMode: TLayoutScaleMode;
  MicConflict: boolean);
var Size,Inset,WarningX: single; Style: TInputSourceBadgeTheme; Texture: TTexture; Custom: string;
begin
  if (Source=pisNone) or (W<=0) or (H<=0) then Exit;
  ResolveLayoutRect(X,Y,W,H,LayoutMode);
  Style:=Theme.InputSourceBadges[Ord(Screen)];
  if not Style.Visible or (Style.Alpha<=0) or (Opacity<=0) then Exit;
  Inset:=Min(Style.Inset,Min(W,H)*0.1);
  Size:=Min(Style.Size,Min(W,H)-2*Inset);
  if Size<=0 then Exit;
  if Style.Corner in [1,3] then X:=X+W-Size-Inset else X:=X+Inset;
  if Style.Corner in [2,3] then Y:=Y+H-Size-Inset else Y:=Y+Inset;
  case Source of
    pisLocal: Custom:=Style.LocalTexture;
    pisDirect: Custom:=Style.DirectTexture;
    pisServer: Custom:=Style.ServerTexture;
  end;
  if Custom<>'' then Texture:=Renderer.GetTexture(Skin.GetTextureFileName(Custom),TEXTURE_TYPE_TRANSPARENT)
  else
  begin
    if Glyphs[Source]=nil then Glyphs[Source]:=CreateBadgeGlyph(Source);
    Texture:=Glyphs[Source];
  end;
  try
    Texture.X:=X; Texture.Y:=Y; Texture.Z:=1; Texture.W:=Size; Texture.H:=Size;
    Texture.ScaleMode:=lsUniform;
    Texture.Alpha:=Style.Alpha*EnsureRange(Opacity,0.0,1.0);
    if Source=pisServer then
    begin
      Texture.ColR:=Style.ServerColor.R; Texture.ColG:=Style.ServerColor.G; Texture.ColB:=Style.ServerColor.B;
    end
    else
    begin
      Texture.ColR:=Style.Color.R; Texture.ColG:=Style.Color.G; Texture.ColB:=Style.Color.B;
    end;
    Renderer.DrawTexture(Texture);
  finally
    if Custom<>'' then Texture.Free;
  end;
  if MicConflict then
  begin
    if Style.Corner in [1,3] then WarningX := X - Size * 1.1
    else WarningX := X + Size * 1.1;
    DrawMicConflictBadge(WarningX, Y, Size, Opacity);
  end;
end;
end.
