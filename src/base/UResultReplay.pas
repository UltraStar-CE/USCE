unit UResultReplay;

{$mode delphi}

interface

uses UReplayMix;

type
  TResultReplay = record
  private
    Worker: TReplayMix;
    Playing, Pending, Joined: boolean;
    function MixReady(Wait: boolean = false): boolean;
    function SavePair: UTF8String;
  public
    procedure Prepare;
    procedure Clear;
    function DeferPreview: boolean;
    function OpenMix: boolean;
    procedure Update(var PreviewEnd: real);
    function HandleSave(Key: cardinal; PressedDown, Repeated: boolean): boolean;
    function Hint: UTF8String;
  end;

var
  ResultReplay: TResultReplay;

implementation

uses SysUtils, SDL2, UPath, ULanguage, UNote, UMusic, UReplayPCM, UPlatform,
  UGraphic, UDisplay, UShortcutKeys;

function TResultReplay.MixReady(Wait: boolean): boolean;
begin
  // Finished is only a polling hint. Join once on the main thread before
  // reading Wave, even when a preview, repeated saves and cleanup all run.
  if Worker = nil then Exit(false);
  if not Joined and (Wait or Worker.Finished) then
  begin
    Worker.WaitFor;
    Joined := true;
  end;
  Result := Joined;
end;

procedure TResultReplay.Clear;
begin
  Pending := false;
  if Worker = nil then Exit;
  Worker.Terminate;
  MixReady(true);
  if Playing then AudioPlayback.Close;
  Playing := false;
  FreeAndNil(Worker);
  Joined := false;
end;

procedure TResultReplay.Prepare;
var Take: TVoiceMix; Backing: IPath;
begin
  // OnShow runs before the outgoing screen's OnHide, including a direct
  // transition from singing to highscores. Keep the same mix across both.
  if Assigned(Worker) then Exit;
  Take := EndTake;
  if Take = nil then Exit;
  Backing := nil;
  if Assigned(CurrentSong.Karaoke) and (CurrentSong.Karaoke <> PATH_NONE) then
    Backing := CurrentSong.Path.Append(CurrentSong.Karaoke);
  Worker := TReplayMix.Create(Backing, CurrentSong.Path.Append(CurrentSong.Audio), Take);
end;

function TResultReplay.DeferPreview: boolean;
begin
  Pending := Assigned(Worker) and not MixReady;
  Result := Pending;
end;

function TResultReplay.OpenMix: boolean;
begin
  Result := MixReady and (Worker.Wave <> nil) and
    AudioPlayback.Open(Path('replay.wav'), nil, Worker.Wave);
  Playing := Result;
end;

procedure TResultReplay.Update(var PreviewEnd: real);
begin
  // Only retry a preview that was already due at the screen transition.
  // Never poll for the end of the original song to trigger a new preview.
  if Pending and MixReady then
  begin
    Pending := false;
    ScreenSong.StartFinishedSong(CurrentSong, PreviewEnd, true);
  end;
end;

function TResultReplay.Hint: UTF8String;
begin
  if Worker = nil then Exit('');
  if MixReady and (Worker.Wave = nil) then Exit(Language.Translate('REPLAY_FAILED'));
  Result := Language.Translate('REPLAY_SAVE');
end;

function TResultReplay.SavePair: UTF8String;
var Folder, Audio, Image: IPath; Stem: UTF8String;
begin
  Result := '';
  if not MixReady(true) or (Worker.Wave = nil) then Exit;
  Folder := Platform.GetGameUserPath.Append('Replays');
  if not Folder.CreateDirectory(true) then Exit;
  // Reserve a new directory so a second save cannot overwrite a pair.
  Stem := FormatDateTime('yyyy-mm-dd_hh-nn-ss-zzz', Now);
  Folder := Folder.Append(Stem);
  if not Folder.CreateDirectory then Exit;
  Audio := Folder.Append(Stem + '.wav');
  Image := Folder.Append(Stem + '.jpg');
  try
    if not Display.WriteScreenshot(Image) then Exit;
    Worker.Save(Audio);
    Result := Stem;
  finally
    if Result = '' then
    begin
      if Image.IsFile then Image.DeleteFile;
      if Audio.IsFile then Audio.DeleteFile;
    end;
  end;
end;

function TResultReplay.HandleSave(Key: cardinal; PressedDown, Repeated: boolean): boolean;
var Stem: UTF8String;
begin
  Result := Assigned(Worker) and (Key = SDLK_S) and
    ((ShortcutModState and KMOD_CTRL) <> 0) and
    ((ShortcutModState and (KMOD_SHIFT or KMOD_ALT)) = 0);
  if not Result or not PressedDown or Repeated or (Display.NextScreen <> nil) then Exit;
  try
    Stem := SavePair;
  except
    on E: Exception do Stem := '';
  end;
  if Stem = '' then
    Display.ShowScreenshotNotice(Language.Translate('REPLAY_SAVE_FAILED'))
  else
    Display.ShowScreenshotNotice(Language.Translate('REPLAY_SAVED') + '  Replays/' + Stem);
end;

end.
