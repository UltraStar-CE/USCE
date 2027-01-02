unit UPartySongPool;

{$IFDEF FPC}{$MODE Delphi}{$ENDIF}

interface

uses UMedleySelection, USong, UPath;

type
  TPartyMedleySongs = array of TSong;
  TPartySongPool = class
  private
    FSelectedMedley: TMedleySongIndices;
    FIntroMedley: array of TSong;
    FIntroMedleyClipSeconds: integer;
    function MedleySongEligible(SongIndex: integer): boolean;
    function DrawMedley(const Candidates: TMedleySongIndices; SongCount, ClipSeconds: integer;
      var Selected: TMedleySongIndices): boolean;
  public
    procedure ClearSelection;
    function Prepare(Mode: TSingMode): UTF8String;
    function Pick(Mode: TSingMode; AllCategories: boolean; out ErrorReason: UTF8String; Previous: TSong = nil): integer;
    function MedleySongs: TPartyMedleySongs;
    function PreparePlayback(var Mode: TSingMode): boolean;
  end;

function PartySongEligible(Mode: TSingMode; Song: TSong): boolean;

function PartyPoolHasVoices(VoiceCount: integer): boolean;

function MedleyReplaced(const Previous, Current: array of TSong): boolean;

procedure LimitPartySongChoice(KeepSearch: boolean = true);

function PartySongFiles: TPathDynArray;

implementation

uses UCommon, UNote, UParty, USongs;

function PartySongEligible(Mode: TSingMode; Song: TSong): boolean;
begin
  if (Mode in [smPartyClassic, smPartyFree]) and (Party.TeamChartVoiceCount > 1) then
    Exit(Song.VoiceCount = Party.TeamChartVoiceCount);
  Result := not (Mode in [smPartyClassic, smPartyFree, smPartyTournament]) or not Song.isDuet;
end;

// The library already contains only the host's confirmed songs.
procedure LimitPartySongChoice(KeepSearch: boolean);
var I: integer;
begin
  for I := 0 to High(CatSongs.Song) do
    CatSongs.Song[I].Visible := not CatSongs.Song[I].Main and
      PartySongEligible(smPartyClassic, CatSongs.Song[I]) and
      (not KeepSearch or (CatSongs.CatNumShow = -1) or CatSongs.Song[I].Visible);
  CatSongs.CatNumShow := -2;
  CatSongs.ResetVisibleIndexCache;
end;

function TPartySongPool.MedleySongEligible(SongIndex: integer): boolean;
var
  Song, PreviousSong: TSong;
  SongCount, ClipSeconds, EndBeat: integer;
  Range: TMedley;
begin
  if not Party.PassMedleyOptions(SongCount, ClipSeconds) then Exit(false);
  Song := CatSongs.Song[SongIndex];
  if Song.VoiceCount <> 1 then Exit(false);
  PreviousSong := CurrentSong;
  try
    Result := Song.Analyse(false, false, false, 0, true) and
      Assigned(Song.Audio) and Song.Path.Append(Song.Audio).IsFile and
      Song.TryMedleyRange(0, Range) and Song.TryMedleyClipEnd(Range, ClipSeconds, EndBeat);
  finally
    CurrentSong := PreviousSong;
  end;
end;

function TPartySongPool.DrawMedley(const Candidates: TMedleySongIndices; SongCount, ClipSeconds: integer;
  var Selected: TMedleySongIndices): boolean;
var
  I, Index: integer;
begin
  // Opening the playlist or category can reorder the song array. Reuse the
  // intro draw only while all its song objects are still in the current pool.
  Result := (Length(FIntroMedley) = SongCount) and (ClipSeconds = FIntroMedleyClipSeconds);
  if Result then
  begin
    SetLength(Selected, SongCount);
    for I := 0 to High(FIntroMedley) do
    begin
      Result := false;
      for Index in Candidates do
        if (CatSongs.Song[Index] = FIntroMedley[I]) and
           CatSongs.Song[Index].Path.Append(CatSongs.Song[Index].Audio).IsFile then
        begin
          Selected[I] := Index;
          Result := true;
          Break;
        end;
      if not Result then Break;
    end;
  end;
  FIntroMedley := nil;
  if not Result then
  begin
    Selected := nil;
    Result := DrawRandomMedley(Candidates, SongCount, true, MedleySongEligible, Selected);
  end;
end;

function CurrentPool(AllCategories: boolean = true): TMedleySongIndices;
var I, Count: integer;
begin
  Result := nil;
  SetLength(Result, Length(CatSongs.Song));
  Count := 0;
  for I := 0 to High(CatSongs.Song) do
    if not CatSongs.Song[I].Main and (AllCategories or CatSongs.Song[I].Visible) then
    begin
      Result[Count] := I;
      Inc(Count);
    end;
  SetLength(Result, Count);
end;

function PartySongFiles: TPathDynArray;
var Indices: TMedleySongIndices; I: integer;
begin
  Indices := CurrentPool;
  Result := nil;
  SetLength(Result, Length(Indices));
  for I := 0 to High(Indices) do
    with CatSongs.Song[Indices[I]] do
      Result[I] := Path.Append(FileName);
end;

function PartyPoolHasVoices(VoiceCount: integer): boolean;
var
  Index: integer;
  Song: TSong;
begin
  Result := false;
  if not Assigned(CatSongs) then Exit;
  for Index in CurrentPool do
  begin
    Song := CatSongs.Song[Index];
    if (Song.VoiceCount = VoiceCount) and Assigned(Song.Audio) and
       Song.Path.Append(Song.Audio).IsFile then Exit(true);
  end;
end;

function TPartySongPool.Prepare(Mode: TSingMode): UTF8String;
var
  SongCount, ClipSeconds, I, VoiceCount: integer;
  Draft: TMedleySongIndices;
  Medley: boolean;
begin
  Result := '';
  FIntroMedley := nil;
  if (Mode <> smPartyClassic) or Party.IsPrivateQuiz then Exit;
  VoiceCount := Party.TeamChartVoiceCount;
  Medley := Party.PassMedleyOptions(SongCount, ClipSeconds);
  if Medley then
  begin
    if not DrawRandomMedley(CurrentPool, SongCount, true, MedleySongEligible, Draft) then
      Exit('PARTY_MEDLEY_POOL_TOO_SMALL');
    SetLength(FIntroMedley, Length(Draft));
    for I := 0 to High(Draft) do FIntroMedley[I] := CatSongs.Song[Draft[I]];
    FIntroMedleyClipSeconds := ClipSeconds;
    Exit;
  end;
  if (VoiceCount > 1) and not PartyPoolHasVoices(VoiceCount) then
    Result := 'PARTY_MULTIPART_POOL_EMPTY';
end;

procedure TPartySongPool.ClearSelection;
begin
  FSelectedMedley := nil;
end;

function TPartySongPool.MedleySongs: TPartyMedleySongs;
var
  I: integer;
begin
  Result := nil;
  SetLength(Result, Length(FSelectedMedley));
  for I := 0 to High(FSelectedMedley) do
    Result[I] := CatSongs.Song[FSelectedMedley[I]];
end;

// A draw contains distinct songs. Shuffling the same set costs no joker.
function MedleyReplaced(const Previous, Current: array of TSong): boolean;
var
  Song: TSong;
  I: integer;
begin
  for Song in Current do
  begin
    I := 0;
    while (I < Length(Previous)) and (Previous[I] <> Song) do Inc(I);
    if I = Length(Previous) then Exit(true);
  end;
  Result := false;
end;

function TPartySongPool.Pick(Mode: TSingMode; AllCategories: boolean; out ErrorReason: UTF8String; Previous: TSong): integer;
var
  I, Count, SongCount, ClipSeconds: integer;
  Candidates: CardinalArray;
  MedleyPool: TMedleySongIndices;
begin
  ErrorReason := '';
  ClearSelection;
  if (Mode = smPartyClassic) and Party.PassMedleyOptions(SongCount, ClipSeconds) then
  begin
    MedleyPool := CurrentPool(AllCategories);
    if DrawMedley(MedleyPool, SongCount, ClipSeconds, FSelectedMedley) then
      Exit(FSelectedMedley[0]);
    ErrorReason := 'PARTY_MEDLEY_POOL_TOO_SMALL';
    Exit(-1);
  end;

  SetLength(Candidates, Length(CatSongs.Song));
  Count := 0;
  for I := 0 to High(CatSongs.Song) do
    if not CatSongs.Song[I].Main and (AllCategories or CatSongs.Song[I].Visible) and
       PartySongEligible(Mode, CatSongs.Song[I]) then
    begin
      Candidates[Count] := I;
      Inc(Count);
    end;
  SetLength(Candidates, Count);
  Result := Party.NextRandomSong(Candidates);
  // A new shuffle can start with the previous song.
  if (Count > 1) and (CatSongs.Song[Result] = Previous) then
    Result := Party.NextRandomSong(Candidates);
  if Result < 0 then ErrorReason := 'SONG_JUMPTO_NOSONGSFOUND';
end;

function TPartySongPool.PreparePlayback(var Mode: TSingMode): boolean;
var
  SongCount, ClipSeconds: integer;
begin
  if (Mode = smPartyClassic) and Party.PassMedleyOptions(SongCount, ClipSeconds) then
  begin
    if Length(FSelectedMedley) <> SongCount then Exit(false);
    PlaylistMedley.Song := FSelectedMedley;
    PlaylistMedley.NumMedleySongs := SongCount;
    Mode := smMedley;
  end;
  Result := true;
end;

end.
