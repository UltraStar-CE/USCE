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
 * $URL: svn://basisbit@svn.code.sf.net/p/ultrastardx/svn/trunk/src/base/USongs.pas $
 * $Id: USongs.pas 3103 2014-11-22 23:21:19Z k-m_schindler $
 *}

unit USongs;

interface

{$IFDEF FPC}
  {$MODE Delphi}
{$ENDIF}

{$I switches.inc}

uses
  SysUtils,
  Classes,
  {$IFDEF MSWINDOWS}
    Windows,
  {$ELSE}
    {$IFNDEF DARWIN}
    syscall,
    {$ENDIF}
    baseunix,
    UnixType,
  {$ENDIF}
  UPlatform,
  ULog,
  UCommon,
  UPath,
  UPlaylist,
  USong, USongFeatures,
  UIni,
  UCatCovers, ULibraryRefresh, ULibraryWatch;

type
  TSongFilter = (
    fltAll,
    fltTitle,
    fltArtist,
    fltLanguage,
    fltEdition,
    fltGenre,
    fltYear,
    fltCreator,
    fltTags,
    fltAge,
    fltProblem,
    fltFolder,
    fltLyrics,
    fltVoices,
    fltFeatures,
    fltPlaylist
  );

  TSongFilterRow = record
    Kind: TSongFilter;
    Query: UTF8String;
  end;
  TSongFilterRows = array of TSongFilterRow;
  TSongFilterMask = array of boolean;

  TScore = record
    Name:   UTF8String;
    Score:  integer;
    Length: string;
  end;

  TSongs = class
  private type
    TSongFile = record
      Name, Root: IPath;
      Header: TSong;
      Processed: boolean;
    end;
    TSongFiles = array of TSongFile;
  private
    fProcessing:         boolean;
    fTotalSongsToLoad:   integer;
    fSongsLoaded:        integer;
    fFailedSongFiles: TStringList;
    fReloadAfterLockdown: boolean;
    fRefresh: TLibraryRefresh;
    fRefreshAgain: boolean;
    fWatcher: TLibraryWatch;
    fWatchRoots: string;
    fOwnerThread: cardinal; // SDL_ThreadID returns a Uint32, not a native thread handle.
    function GetFailedSongCount: integer;
    procedure CountFeatures;
    procedure PollLibraryChanges;
    function RequestRefreshPaths(const Roots: TPathDynArray): boolean;
    function CollectSongFiles: TSongFiles;
    procedure int_LoadSongList;
    procedure LoadHeaders(const Files: TSongFiles);
    procedure UpdateSongLoadingProgress(Force: boolean = false);
  public
    SongList: TList;            // array of songs

    FeatureCounts: TFeatureCounts;
    FeatureSongCount: integer;
    LastRefreshMembershipChanged: boolean;
    Selected: integer;        // selected song index
    constructor Create();
    destructor  Destroy(); override;

    procedure LoadSongList;     // load all songs
    procedure ReplayDeferredReload;
    procedure StopRefresh;
    // Main-thread request; nil rescans configured roots. Busy requests return false.
    function RequestRefresh(const Target: IPath = nil): boolean;
    function RefreshReady: boolean;
    // Caller releases retired headers after dropping old UI/media references.
    function PublishRefresh(out Retired: TList; Reloaded: TList = nil): boolean;
    procedure Sort(Order: TSortingType);
    property  Processing: boolean read fProcessing;
    property FailedSongCount: integer read GetFailedSongCount;
  end;

  TCatSongs = class
    Song:       array of TSong; // array of categories with songs

    Selected:   integer; // selected song index
    Order:      integer; // order type (0=title)
    CatNumShow: integer; // Category Number being seen
    CatCount:   integer; // Number of Categorys
    LastVisChecked: integer; // The real index of the last song that had its VisibilityIndex updated
    LastVisIndex:   integer; // The VisibilityIndex of the last song that had this value updated

    procedure SortSongs();
    procedure Refresh;                                      // refreshes arrays by recreating them from Songs array
    procedure ShowCategory(Index: integer);                 // expands all songs in category
    procedure ClickCategoryButton(Index: integer);          // uses ShowCategory or ShowCategoryList
    procedure ShowCategoryList;                             // Hides all Songs And Show the List of all Categorys
    procedure ResetVisibleIndexCache;
    function FindNextVisible(SearchFrom: integer): integer; // Find Next visible Song
    function FindPreviousVisible(SearchFrom: integer): integer; // Find Previous visible Song
    function VisibleSongs: integer;                         // returns number of visible songs (for tabs)
    function VisibleIndex(Index: integer): integer;         // returns visible song index (skips invisible)

    function SetFilter(FilterStr: UTF8String; Filter: TSongFilter): cardinal;
    function SetFilters(const Rows: TSongFilterRows): cardinal;
    function PlaylistMask(const Query: UTF8String; PlaylistIndex: integer = -1): TSongFilterMask;
    function FilterMask(const Rows: TSongFilterRows; ExceptRow: integer): TSongFilterMask;
  end;

function FeaturePresetQuery(const Query: UTF8String; Saving: boolean): UTF8String;
function SongFeatureName(Feature: TSongFeature): UTF8String;

var
  Songs:    TSongs;    // all songs
  CatSongs: TCatSongs; // categorized songs

implementation

uses
  ULanguage, ULyricSearch, UFolderFilter, UFilterTerms, USongProblems,
  UAge,
  ULibraryLockdown,
  StrUtils,
  SDL2,
  UCommandLine,
  UFiles,
  UGraphic,
  UMain,
  UPathUtils,
  UNote,
  UFilesystem,
  UUnicodeUtils;

const
  FeatureNames: array[TSongFeature] of UTF8String =
    ('Multiple voices', 'Video', 'Rap', 'Instrumental', 'Medley', 'Freestyle', 'Golden notes');

function SongFeatureName(Feature: TSongFeature): UTF8String;
begin
  if Assigned(Language) then Result := Language.Translate('SONG_FEATURE_' + FeatureKeys[Feature])
  else Result := FeatureNames[Feature];
end;

function FeaturePresetQuery(const Query: UTF8String; Saving: boolean): UTF8String;
var
  I, First: integer;
  Term: UTF8String;
  Feature: TSongFeature;
begin
  Result := '';
  First := 1;
  for I := 1 to Length(Query) + 1 do
    if (I > Length(Query)) or (Query[I] in [',', ';']) then
    begin
      Term := Copy(Query, First, I - First);
      for Feature := Low(TSongFeature) to High(TSongFeature) do
      begin
        if Saving and (Trim(Term) <> '') and
           ((LowerCase(TransliterateToASCII(Trim(Term))) =
             LowerCase(TransliterateToASCII(SongFeatureName(Feature)))) or
            (LowerCase(TransliterateToASCII(Trim(Term))) = LowerCase(FeatureNames[Feature]))) then
          Term := StringReplace(Term, Trim(Term), '@' + FeatureKeys[Feature], [])
        else if not Saving and (Trim(Term) = '@' + FeatureKeys[Feature]) then
          Term := StringReplace(Term, '@' + FeatureKeys[Feature], SongFeatureName(Feature), [])
        else Continue;
        Break;
      end;
      Result := Result + Term;
      if I <= Length(Query) then Result := Result + Query[I];
      First := I + 1;
    end;
end;

var
  LastLoadingEventPumpTicks: cardinal = 0;

procedure PumpLoadingEvents;
const
  LoadingEventPumpIntervalMs = 50;
var
  Event: TSDL_Event;
  NowTicks: cardinal;
begin
  NowTicks := SDL_GetTicks;
  if (LastLoadingEventPumpTicks <> 0) and (NowTicks - LastLoadingEventPumpTicks < LoadingEventPumpIntervalMs) then
    Exit;

  while SDL_PollEvent(@Event) <> 0 do
    ;

  LastLoadingEventPumpTicks := NowTicks;
end;

constructor TSongs.Create();
begin
  inherited Create;
  fOwnerThread := SDL_ThreadID;

  SongList           := TList.Create();
  fFailedSongFiles := TStringList.Create;
  fFailedSongFiles.Sorted := true;
  fFailedSongFiles.CaseSensitive := true;
  fFailedSongFiles.Duplicates := dupIgnore;

  // Initial loading runs before the song screen is available.
  int_LoadSongList();
end;

destructor TSongs.Destroy();
begin
  StopRefresh;
  FreeAndNil(SongList);
  FreeAndNil(fFailedSongFiles);

  inherited;
end;

function TSongs.GetFailedSongCount: integer;
begin
  Result := fFailedSongFiles.Count;
end;

procedure TSongs.int_LoadSongList;
var
  I: integer;
  SongFiles: TSongFiles;
begin
  if LibraryLockdown.Active then
  begin
    fReloadAfterLockdown := true;
    Exit;
  end;
  SetLength(SongFiles, 0);
  try
    fProcessing := true;

    Log.LogStatus('Searching For Songs', 'SongList');

    fSongsLoaded := 0;
    fFailedSongFiles.Clear;
    fTotalSongsToLoad := 0;
    if Assigned(ScreenLoading) then
    begin
      ScreenLoading.SetDiscoveryProgress(0, 0, 0);
      ScreenLoading.SetSongLoadingProgress(0, 0);
      ScreenLoading.RefreshProgress(true);
    end;

    SongFiles := CollectSongFiles;

    fTotalSongsToLoad := Length(SongFiles);
    if Assigned(ScreenLoading) then
      ScreenLoading.SetDiscoveryProgress(1, 1, fTotalSongsToLoad);
    UpdateSongLoadingProgress(true);

    LoadHeaders(SongFiles);
    CountFeatures;

    if fTotalSongsToLoad > 0 then
      UpdateSongLoadingProgress(true);

    if assigned(CatSongs) then
      CatSongs.Refresh;

    if assigned(CatCovers) then
      CatCovers.Load;

    if assigned(ScreenSong)  then
    begin
      ScreenSong.GenerateThumbnails();
      ScreenSong.OnShow; // refresh ScreenSong
    end;

  finally
    for I := 0 to High(SongFiles) do SongFiles[I].Header.Free;
    SetLength(SongFiles, 0);
    Log.LogStatus('Search Complete', 'SongList');

    fProcessing         := false;
  end;
end;


procedure TSongs.StopRefresh;
begin
  FreeAndNil(fWatcher);
  fWatchRoots := '';
  FreeAndNil(fRefresh); // TLibraryRefresh terminates and joins before freeing its data.
  fRefreshAgain := false;
  fProcessing := false;
end;

procedure TSongs.LoadSongList;
begin
  if SDL_ThreadID <> fOwnerThread then Exit;
  if LibraryLockdown.Active then
    fReloadAfterLockdown := true
  else if not RequestRefresh then
    fRefreshAgain := true;
end;

// Only count published library snapshots, never a filtered song list.
procedure TSongs.CountFeatures;
var I: integer; Feature: TSongFeature;
begin
  FeatureSongCount := SongList.Count;
  FillChar(FeatureCounts, SizeOf(FeatureCounts), 0);
  for I := 0 to SongList.Count - 1 do
    for Feature in TSong(SongList[I]).Features do Inc(FeatureCounts[Feature]);
end;

procedure TSongs.PollLibraryChanges;
var Paths, Changed: TStringList; Roots: TPathDynArray;
  I: integer; AllRoots: boolean; Error: string;
begin
  if (SDL_ThreadID <> fOwnerThread) or LibraryLockdown.Active then Exit;
  Paths := TStringList.Create;
  Changed := TStringList.Create;
  try
    if Params.Song.IsSet then Paths.Add(Params.Song.ToUTF8)
    else for I := 0 to SongPaths.Count - 1 do Paths.Add((SongPaths[I] as IPath).GetAbsolutePath.ToUTF8);
    if (fWatcher = nil) or (Paths.Text <> fWatchRoots) then
    begin
      FreeAndNil(fWatcher);
      fWatchRoots := Paths.Text;
      if Paths.Count > 0 then fWatcher := TLibraryWatch.Create(Paths);
    end;
    if (fWatcher = nil) or (fRefresh <> nil) then Exit;
    if not fWatcher.TakeChanges(Changed, AllRoots, Error) then
    begin
      if Error <> '' then Log.LogError(Error, 'Library watcher');
      Exit;
    end;
    if Error <> '' then Log.LogError(Error, 'Library watcher');
    if AllRoots then RequestRefresh
    else
    begin
      SetLength(Roots, Changed.Count);
      for I := 0 to Changed.Count - 1 do Roots[I] := Path(UTF8String(Changed[I]));
      RequestRefreshPaths(Roots);
    end;
  finally Changed.Free; Paths.Free; end;
end;

function TSongs.RequestRefreshPaths(const Roots: TPathDynArray): boolean;
var FolderRoots: TPathDynArray; I: integer;
begin
  Result := false;
  if (SDL_ThreadID <> fOwnerThread) or LibraryLockdown.Active or
     (fRefresh <> nil) or (Length(Roots) = 0) then Exit;
  SetLength(FolderRoots, SongPaths.Count);
  for I := 0 to SongPaths.Count - 1 do FolderRoots[I] := SongPaths[I] as IPath;
  fRefresh := TLibraryRefresh.Create(Roots, FolderRoots, Ini.DefaultEncoding, Ini.AgeCountry);
  fProcessing := true;
  Result := true;
end;

function TSongs.RequestRefresh(const Target: IPath): boolean;
var Roots: TPathDynArray; I: integer;
begin
  if Target <> nil then
  begin
    SetLength(Roots, 1);
    Roots[0] := Target.GetAbsolutePath;
  end
  else if Params.Song.IsSet then
  begin
    SetLength(Roots, 1);
    Roots[0] := Params.Song;
  end
  else
  begin
    SetLength(Roots, SongPaths.Count);
    for I := 0 to SongPaths.Count - 1 do Roots[I] := SongPaths[I] as IPath;
  end;
  Result := RequestRefreshPaths(Roots);
end;

function TSongs.RefreshReady: boolean;
begin
  PollLibraryChanges;
  Result := false;
  if (SDL_ThreadID <> fOwnerThread) or (fRefresh = nil) or
     not fRefresh.Finished or LibraryLockdown.Active then Exit;
  if fRefreshAgain or (fRefresh.DefaultEncoding <> Ini.DefaultEncoding) or
     (fRefresh.AgeCountry <> Ini.AgeCountry) then
  begin
    FreeAndNil(fRefresh);
    fRefreshAgain := false;
    fProcessing := false;
    RequestRefresh;
    Exit;
  end;
  Result := true;
end;

function TSongs.PublishRefresh(out Retired: TList; Reloaded: TList): boolean;
var NewList: TList; Old: TSong; Name: IPath; I, Index: integer;
  Loaded: TStringList;
begin
  Result := false;
  Retired := nil;
  LastRefreshMembershipChanged := false;
  if not RefreshReady then Exit;
  fRefresh.WaitFor;
  try
    if fRefresh.Failure <> '' then Exit;
    NewList := TList.Create;
    Retired := TList.Create;
    for I := 0 to SongList.Count - 1 do
    begin
      Old := TSong(SongList[I]);
      Name := Old.Path.Append(Old.FileName);
      Index := fRefresh.Entries.IndexOf(TLibraryRefresh.Key(Name));
      if Index >= 0 then
      begin
        if fRefresh.Entries.Objects[Index] <> nil then
        begin
          NewList.Add(fRefresh.Entries.Objects[Index]);
          if Assigned(Reloaded) then Reloaded.Add(fRefresh.Entries.Objects[Index]);
        end;
        fRefresh.Entries.Objects[Index] := nil;
        Retired.Add(Old);
      end
      else if fRefresh.Covers(Name) and (fRefresh.Seen.IndexOf(TLibraryRefresh.Key(Name)) < 0) then
      begin
        LastRefreshMembershipChanged := true;
        Retired.Add(Old);
      end
      else
        NewList.Add(Old);
    end;
    for I := 0 to fRefresh.Entries.Count - 1 do
      if fRefresh.Entries.Objects[I] <> nil then
      begin
        LastRefreshMembershipChanged := true;
        NewList.Add(fRefresh.Entries.Objects[I]);
        if Assigned(Reloaded) then Reloaded.Add(fRefresh.Entries.Objects[I]);
        fRefresh.Entries.Objects[I] := nil;
      end;
    // Refreshes cover only part of the library. Retain failures outside that
    // scope and incomplete files still being written; clear fixed/deleted files.
    for I := fFailedSongFiles.Count - 1 downto 0 do
      if fRefresh.Covers(Path(UTF8String(fFailedSongFiles[I]))) and
         ((fRefresh.Seen.IndexOf(fFailedSongFiles[I]) < 0) or
          (fRefresh.Entries.IndexOf(fFailedSongFiles[I]) >= 0)) then
        fFailedSongFiles.Delete(I);
    if fRefresh.Failed.Count > 0 then
    begin
      Loaded := TStringList.Create;
      try
        Loaded.Sorted := true;
        Loaded.CaseSensitive := true;
        for I := 0 to NewList.Count - 1 do
        begin
          Old := TSong(NewList[I]);
          Loaded.Add(TLibraryRefresh.Key(Old.Path.Append(Old.FileName)));
        end;
        for I := 0 to fRefresh.Failed.Count - 1 do
          if Loaded.IndexOf(fRefresh.Failed[I]) < 0 then
            fFailedSongFiles.Add(fRefresh.Failed[I]);
      finally Loaded.Free; end;
    end;
    SongList.Free;
    SongList := NewList;
    CountFeatures;
    Result := true;
  finally
    FreeAndNil(fRefresh);
    fProcessing := false;
  end;
end;

procedure TSongs.ReplayDeferredReload;
begin
  if not fReloadAfterLockdown then
    Exit;

  fReloadAfterLockdown := false;
  LoadSongList;
end;

{$IF DEFINED(LINUX) OR DEFINED(DARWIN)}
// FindFirst/Next requests metadata for every entry, including unrelated
// media. Use the native directory type and stat only links or unknown types.
function NextSongEntry(Handle: PDir; const Dir: RawByteString;
  out Name: RawByteString; out IsDirectory: boolean): boolean;
const
  DT_UNKNOWN = 0;
  DT_DIR = 4;
  DT_REG = 8;
  DT_LNK = 10;
var
  Entry: PDirent;
  Info: Stat;
begin
  repeat
    Entry := fpReadDir(Handle^);
    if Entry = nil then Exit(false);
    // Match FindFirst('*', faDirectory), which excludes hidden entries.
    if Entry^.d_name[0] = '.' then Continue;
    Name := PAnsiChar(@Entry^.d_name[0]);
    case Entry^.d_type of
      DT_DIR: IsDirectory := true;
      DT_REG: IsDirectory := false;
      DT_UNKNOWN, DT_LNK:
        begin
          if fpStat(IncludeTrailingPathDelimiter(Dir) + Name, Info) <> 0 then Continue;
          IsDirectory := fpS_ISDIR(Info.st_mode);
          if not IsDirectory and not fpS_ISREG(Info.st_mode) then Continue;
        end;
      else Continue;
    end;
    if IsDirectory or EndsStr('.txt', Name) then Exit(true);
  until false;
end;
{$ENDIF}

function TSongs.CollectSongFiles: TSongFiles;
var
  I, Count, Dirs, Percent, NextStep: integer;
  Root: IPath;

  procedure Scan(const Dir: IPath);
  var
    {$IF DEFINED(LINUX) OR DEFINED(DARWIN)}
    Handle: PDir;
    NativeDir, NativeName: RawByteString;
    IsDirectory: boolean;
    {$ELSE}
    Iter: IFileIterator;
    Entry: TFileInfo;
    {$ENDIF}
    SubDirs: TPathDynArray;
    N, J: integer;

    procedure Collect(const ChildName: IPath; IsDir: boolean);
    begin
      if ChildName.ToUTF8 = '' then Exit;
      if IsDir then
      begin
        if (ChildName.ToUTF8 = '.') or (ChildName.ToUTF8 = '..') then Exit;
        if N = Length(SubDirs) then SetLength(SubDirs, 2 * N + 8);
        SubDirs[N] := Dir.Append(ChildName);
        Inc(N);
      end
      else
      begin
        if Count = Length(Result) then SetLength(Result, 2 * Count + 128);
        Result[Count].Name := Dir.Append(ChildName);
        Result[Count].Root := Root;
        Inc(Count);
        PumpLoadingEvents;
      end;
    end;

  begin
    Inc(Dirs);
    if Assigned(ScreenLoading) then
    begin
      if (Percent < 99) and (Dirs >= NextStep) then
      begin
        Inc(Percent);
        Inc(NextStep, 5 * (Percent + 1));
      end;
      ScreenLoading.SetDiscoveryProgress(Percent, 100, Count);
    end;
    PumpLoadingEvents;
    N := 0;
    SubDirs := nil;
    {$IF DEFINED(LINUX) OR DEFINED(DARWIN)}
    NativeDir := Dir.ToNative;
    Handle := fpOpenDir(NativeDir);
    if Handle = nil then Exit;
    try
      while NextSongEntry(Handle, NativeDir, NativeName, IsDirectory) do
        Collect(Path(NativeName), IsDirectory);
    finally
      fpCloseDir(Handle^);
    end;
    {$ELSE}
    Iter := FileSystem.FileFind(Dir.Append('*'), faDirectory);
    while Iter.HasNext do
    begin
      Entry := Iter.Next;
      if (Entry.Attr and faDirectory) <> 0 then
        Collect(Entry.Name, true)
      {$IFDEF MSWINDOWS}
      else if AnsiEndsText('.txt', Entry.Name.ToUTF8) then
      {$ELSE}
      else if EndsStr('.txt', Entry.Name.ToUTF8) then
      {$ENDIF}
        Collect(Entry.Name, false);
    end;
    Iter := nil;
    {$ENDIF}
    // Keep parent files first and walk children in their original order.
    for J := 0 to N - 1 do Scan(SubDirs[J]);
  end;

begin
  Result := nil;
  if Params.Song.IsSet then
  begin
    SetLength(Result, 1);
    Result[0].Name := Params.Song;
    Exit;
  end;
  if SongPaths = nil then Exit;

  Count := 0;
  Dirs := 0;
  Percent := 0;
  NextStep := 5;
  for I := 0 to SongPaths.Count - 1 do
  begin
    Root := SongFolderRoot(I);
    Scan(SongPaths[I] as IPath);
  end;
  SetLength(Result, Count);
end;

type
  THeaderWorker = class(TThread)
    Files: TSongs.TSongFiles;
    First, Stride, Completed: integer;
    constructor Create(const AFiles: TSongs.TSongFiles; AFirst, AStride: integer);
    procedure Execute; override;
  end;

procedure ReadSongFile(var Item: TSongs.TSongFile; CheckNotes: boolean);
begin
  Item.Header := TSong.Create(Item.Name, Item.Root);
  try
    if not Item.Header.Analyse(false, false, false, 0, CheckNotes) then
      FreeAndNil(Item.Header);
    Item.Processed := true;
  except
    FreeAndNil(Item.Header);
    raise;
  end;
end;

constructor THeaderWorker.Create(const AFiles: TSongs.TSongFiles; AFirst, AStride: integer);
begin
  inherited Create(true);
  Files := AFiles;
  First := AFirst;
  Stride := AStride;
  Start;
end;

procedure THeaderWorker.Execute;
var I: integer;
begin
  I := First;
  while (I < Length(Files)) and not Terminated do
  begin
    ReadSongFile(Files[I], false);
    InterlockedIncrement(Completed);
    Inc(I, Stride);
  end;
end;

procedure TSongs.LoadHeaders(const Files: TSongFiles);
const
  MaxWorkers = 8;
var
  Workers: array of THeaderWorker;
  I, N: integer;
  Busy: boolean;
begin
  // Full validation sets CurrentSong and builds playback tracks. Keep it serial.
  N := SDL_GetCPUCount;
  if N > MaxWorkers then N := MaxWorkers;
  if (N > 1) and (Length(Files) >= 256) and not Params.CheckSongs then
  begin
    SetLength(Workers, N);
    try
      for I := 0 to N - 1 do
      begin
        try
          Workers[I] := THeaderWorker.Create(Files, I, N);
        except
          on E: EThread do
          begin
            Log.LogWarn(E.Message, 'TSongs.LoadHeaders');
            Break; // The main thread will read any remaining files.
          end;
        end;
      end;
      repeat
        Busy := false;
        fSongsLoaded := 0;
        for I := 0 to N - 1 do
        begin
          if Workers[I] = nil then Break;
          if not Workers[I].Finished then Busy := true;
          Inc(fSongsLoaded, InterlockedCompareExchange(Workers[I].Completed, 0, 0));
        end;
        UpdateSongLoadingProgress;
        PumpLoadingEvents;
        if Busy then Sleep(10);
      until not Busy;
    finally
      for I := 0 to High(Workers) do
        if Assigned(Workers[I]) then Workers[I].Terminate;
      for I := 0 to High(Workers) do
        if Assigned(Workers[I]) then
        begin
          // Finished can precede the OS thread's final cleanup.
          Workers[I].WaitFor;
          Workers[I].Free;
        end;
    end;
  end;

  // Commit in discovery order. Also handle the serial case and any entries
  // left unprocessed if a worker stopped early.
  for I := 0 to High(Files) do
  begin
    if not Files[I].Processed then
    begin
      ReadSongFile(Files[I], Params.CheckSongs);
      Inc(fSongsLoaded);
      UpdateSongLoadingProgress;
      PumpLoadingEvents;
    end;
    if Files[I].Header <> nil then
    begin
      SongList.Add(Files[I].Header);
      Files[I].Header := nil;
    end
    else
    begin
      fFailedSongFiles.Add(TLibraryRefresh.Key(Files[I].Name));
      Log.LogError('AnalyseFile failed for "' + Files[I].Name.ToNative + '".');
    end;
  end;
end;

procedure TSongs.UpdateSongLoadingProgress(Force: boolean = false);
begin
  if not Assigned(ScreenLoading) then
    Exit;

  ScreenLoading.SetSongLoadingProgress(fSongsLoaded, fTotalSongsToLoad);
  if Force then
    ScreenLoading.RefreshProgress(true);
end;

(*
 * Comparison functions for sorting
 *)

function CompareByEdition(Song1, Song2: Pointer): integer;
begin
  Result := UTF8CompareText(TSong(Song1).Edition, TSong(Song2).Edition);
end;

function CompareByGenre(Song1, Song2: Pointer): integer;
begin
  Result := UTF8CompareText(TSong(Song1).Genre, TSong(Song2).Genre);
end;

function CompareByTitle(Song1, Song2: Pointer): integer;
begin
  Result := UTF8CompareText(TSong(Song1).Title, TSong(Song2).Title);
end;

function CompareByArtist(Song1, Song2: Pointer): integer;
begin
  Result := UTF8CompareText(TSong(Song1).Artist, TSong(Song2).Artist);
end;

function CompareByFolder(Song1, Song2: Pointer): integer;
begin
  Result := UTF8CompareText(TSong(Song1).Folder, TSong(Song2).Folder);
end;

function CompareByLanguage(Song1, Song2: Pointer): integer;
begin
  Result := UTF8CompareText(TSong(Song1).Language, TSong(Song2).Language);
end;

function CompareByYear(Song1, Song2: Pointer): integer;
begin
  if (TSong(Song1).Year > TSong(Song2).Year) then
    Result := 1
  else
    Result := 0;
end;

function CompareByYearReversed(Song1, Song2: Pointer): integer;
begin
  if (TSong(Song1).Year < TSong(Song2).Year) then
    Result := 1
  else
    Result := 0;
end;

procedure TSongs.Sort(Order: TSortingType);
var
  CompareFunc: TListSortCompare;
begin
  // FIXME: what is the difference between artist and artist2, etc.?
  case Order of
    sEdition: // by edition
      CompareFunc := CompareByEdition;
    sGenre: // by genre
      CompareFunc := CompareByGenre;
    sTitle: // by title
      CompareFunc := CompareByTitle;
    sArtist: // by artist
      CompareFunc := CompareByArtist;
    sFolder: // by folder
      CompareFunc := CompareByFolder;
    sArtist2: // by artist2
      CompareFunc := CompareByArtist;
    sLanguage: // by Language
      CompareFunc := CompareByLanguage;
    sYear: // by Year
      CompareFunc := CompareByYear;
    sYearReversed: //by year reversed
      CompareFunc := CompareByYearReversed;
    sDecade: // by Decade
      CompareFunc := CompareByYear;
    else
      Log.LogCritical('Unsupported comparison', 'TSongs.Sort');
      Exit; // suppress warning
  end; // case

  // Note: Do not use TList.Sort() as it uses QuickSort which is instable.
  // For example, if a list is sorted by title first and
  // by artist afterwards, the songs of an artist will not be sorted by title anymore.
  // The stable MergeSort guarantees to maintain this order. 
  MergeSort(SongList, CompareFunc);
end;

procedure TCatSongs.SortSongs();
begin
  case TSortingType(Ini.Sorting) of
    sEdition: begin
        Songs.Sort(sTitle);
        Songs.Sort(sArtist);
        Songs.Sort(sEdition);
      end;
    sGenre: begin
        Songs.Sort(sTitle);
        Songs.Sort(sArtist);
        Songs.Sort(sGenre);
      end;
    sLanguage: begin
        Songs.Sort(sTitle);
        Songs.Sort(sArtist);
        Songs.Sort(sLanguage);
      end;
    sFolder: begin
        Songs.Sort(sTitle);
        Songs.Sort(sArtist);
        Songs.Sort(sFolder);
      end;
    sTitle: begin
        Songs.Sort(sTitle);
      end;
    sArtist: begin
        Songs.Sort(sTitle);
        Songs.Sort(sArtist);
      end;
    sArtist2: begin
        Songs.Sort(sTitle);
        Songs.Sort(sArtist2);
      end;
    sYear: begin
        Songs.Sort(sTitle);
        Songs.Sort(sArtist);
        Songs.Sort(sYear);
      end;
    sYearReversed: begin
        Songs.Sort(sTitle);
        Songs.Sort(sArtist);
        Songs.Sort(sYearReversed);
    end;
    sDecade: begin
        Songs.Sort(sTitle);
        Songs.Sort(sArtist);
        Songs.Sort(sYear);
      end;
  end; // case
end;

procedure TCatSongs.Refresh;
var I, J, K, Offset: integer; Item, Card: TSong;
  Folders, Prefixes: TStringList; Caption: UTF8String;
begin
  CatNumShow := -1;
  SortSongs;
  // Category objects belong to this view, real songs belong to Songs.SongList.
  for I := 0 to High(Song) do if Song[I].Main then Song[I].Free;
  SetLength(Song, 0);
  Folders := TStringList.Create;
  Prefixes := TStringList.Create;
  try
    Folders.Sorted := true; Folders.CaseSensitive := true;
    for I := 0 to Songs.SongList.Count - 1 do
    begin
      Item := TSong(Songs.SongList[I]);
      Prefixes.Clear;
      AddFolderChoices(Item.FolderPath, Ini.FolderDisplay, Prefixes);
      for J := 0 to Prefixes.Count - 1 do
      begin
        K := Folders.IndexOf(Prefixes[J]);
        if K < 0 then Folders.AddObject(Prefixes[J], TObject(PtrInt(1)))
        else Folders.Objects[K] := TObject(PtrInt(Folders.Objects[K]) + 1);
      end;
    end;
    Offset := Folders.Count; CatCount := Offset;
    SetLength(Song, Offset + Songs.SongList.Count);
    for I := 0 to Offset - 1 do
    begin
      Card := TSong.Create;
      Card.Main := true; Card.Visible := true;
      Card.FolderPath := Folders[I];
      Caption := Copy(Folders[I], 2, Length(Folders[I]) - 2);
      if Caption = '' then Caption := Language.Translate('SONG_JUMPTO_TYPE1');
      Card.Artist := '[' + Caption + ']';
      Card.OrderNum := I + 1;
      Card.CatNumber := PtrInt(Folders.Objects[I]);
      if Folders[I] = '/' then Card.CatNumber := Songs.SongList.Count;
      if CatCovers.CoverExists(sFolder, Folders[I]) then
        Card.Cover := CatCovers.GetCover(sFolder, Folders[I])
      else if CatCovers.CoverExists(sFolder, Caption) then
        Card.Cover := CatCovers.GetCover(sFolder, Caption)
      else
        Card.Cover := CatCovers.GetCover(sFolder, Copy(Caption, 1, Pos('/', Caption + '/') - 1));
      Song[I] := Card;
    end;
    for I := 0 to Songs.SongList.Count - 1 do
    begin
      Item := TSong(Songs.SongList[I]); Song[Offset + I] := Item;
      Item.Main := false; Item.Visible := Ini.FolderDisplay = 0;
      Item.OrderNum := 0; Item.CatNumber := I + 1;
    end;
  finally Prefixes.Free; Folders.Free; end;
  ResetVisibleIndexCache;
  // Both sorting and the number of folder cards change playlist song IDs.
  // At startup the playlist manager is created after the first refresh.
  if Assigned(PlaylistMan) then PlaylistMan.ReindexAllPlaylists;
end;

procedure TCatSongs.ShowCategory(Index: integer);
var I: integer;
begin
  for I := 0 to High(Song) do
    if Song[I].Main and (Song[I].OrderNum = Index) then
    begin
      ScreenSongJumpto.SetFolderFilter(Song[I].FolderPath);
      Exit;
    end;
end;

procedure TCatSongs.ClickCategoryButton(Index: integer);
var
  Num: integer;
begin
  Num := CatSongs.Song[Index].OrderNum;
  if Num <> CatNumShow then
  begin
    ShowCategory(Num);
  end
  else
  begin
    ShowCategoryList;
  end;
end;

//Hide Categorys when in Category Hack
procedure TCatSongs.ShowCategoryList;
var
  S: integer;
begin
  // Hide All Songs Show All Cats
  for S := 0 to high(CatSongs.Song) do
    CatSongs.Song[S].Visible := CatSongs.Song[S].Main = (Ini.FolderDisplay > 0);
  CatSongs.Selected := CatNumShow; //Show last shown Category
  CatNumShow := -1;
  ResetVisibleIndexCache;
end;
//Hide Categorys when in Category Hack End

procedure TCatSongs.ResetVisibleIndexCache;
begin
  LastVisChecked := 0;
  LastVisIndex := 0;

  if Length(Song) > 0 then
    Song[0].VisibleIndex := 0;
end;

// Wrong song selected when tabs on bug
function TCatSongs.FindNextVisible(SearchFrom:integer): integer;// Find next Visible Song
var
  I: integer;
begin
  Result := -1;
  I := SearchFrom;
  while (Result = -1) do
  begin
    Inc (I);

    if (I > High(CatSongs.Song)) then
      I := Low(CatSongs.Song);

    if (I = SearchFrom) then // Make One Round and no song found->quit
      Break;

    if (CatSongs.Song[I].Visible) then
      Result := I;
  end;
end;

function TCatSongs.FindPreviousVisible(SearchFrom:integer): integer;// Find previous Visible Song
var
  I: integer;
begin
  Result := -1;
  I := SearchFrom;
  while (Result = -1) do
  begin
    Dec (I);

    if (I < Low(CatSongs.Song)) then
      I := High(CatSongs.Song);

    if (I = SearchFrom) then // Make One Round and no song found->quit
      Break;

    if (CatSongs.Song[I].Visible) then
      Result := I;
  end;
end;

// Wrong song selected when tabs on bug End

(**
 * Returns the number of visible songs.
 *)
function TCatSongs.VisibleSongs: integer;
begin
  if Length(Song) = 0 then Exit(0);
  Result := VisibleIndex(High(Song));
  if Song[High(Song)].Visible then
    Inc(Result);
end;

(**
 * Returns the index of a song in the subset of all visible songs.
 * If all songs are visible, the result will be equal to the Index parameter. 
 *)
function TCatSongs.VisibleIndex(Index: integer): integer;
begin
  if (Index < 0) or (Index > High(Song)) then Exit(-1);
  while LastVisChecked < Index do
  begin
    if Song[LastVisChecked].Visible then
      Inc(LastVisIndex);
    Inc(LastVisChecked);
    Song[LastVisChecked].VisibleIndex := LastVisIndex;
  end;
  Result := Song[Index].VisibleIndex;
end;

function TCatSongs.PlaylistMask(const Query: UTF8String; PlaylistIndex: integer): TSongFilterMask;
var P, I: integer; Item: TPlaylistItem;

  function MatchesName(const Value: UTF8String): boolean;
  var Start: integer; Term: UTF8String; Exact: boolean;
  begin
    Start := 1;
    while NextNamedTerm(Query, Start, Term, Exact) do
      if Exact then
      begin
        if Value = Term then Exit(true);
      end
      else if MatchesFilterTerms(LowerCase(TransliterateToASCII(Value)),
          LowerCase(TransliterateToASCII(Term)), false) then Exit(true);
    Result := false;
  end;

begin
  Result := nil;
  SetLength(Result, Length(Song));
  if PlaylistMan = nil then Exit;
  for P := 0 to High(PlaylistMan.Playlists) do
    if (P = PlaylistIndex) or ((PlaylistIndex < 0) and MatchesName(PlaylistMan.Playlists[P].Name)) then
      for Item in PlaylistMan.Playlists[P].Items do
      begin
        I := Item.SongID;
        if (I >= 0) and (I < Length(Song)) and not Song[I].Main then Result[I] := true;
      end;
end;

function TCatSongs.FilterMask(const Rows: TSongFilterRows; ExceptRow: integer): TSongFilterMask;
var Saved: TSongFilterMask; I, R, Category: integer;
begin
  Result := nil;
  // Nonempty SetFilter calls only change visibility. Never clear a filter here:
  // that path restores playlist order and rebuilds category objects.
  SetLength(Result, Length(Song));
  SetLength(Saved, Length(Song));
  Category := CatNumShow;
  for I := 0 to High(Song) do
  begin
    Saved[I] := Song[I].Visible;
    Result[I] := not Song[I].Main;
  end;
  try
    for R := 0 to High(Rows) do
      if (R <> ExceptRow) and (Trim(Rows[R].Query) <> '') then
      begin
        SetFilter(Rows[R].Query, Rows[R].Kind);
        for I := 0 to High(Song) do Result[I] := Result[I] and Song[I].Visible;
      end;
  finally
    for I := 0 to High(Song) do Song[I].Visible := Saved[I];
    CatNumShow := Category;
    ResetVisibleIndexCache;
  end;
end;

function TCatSongs.SetFilters(const Rows: TSongFilterRows): cardinal;
var I, R: integer; Mask: TSongFilterMask;
begin
  R := 0;
  while (R < Length(Rows)) and (Trim(Rows[R].Query) = '') do Inc(R);
  if R = Length(Rows) then
  begin
    SetFilter('', fltAll);
    Exit(VisibleSongs);
  end;
  Mask := FilterMask(Rows, -1);
  Result := 0;
  for I := 0 to High(Mask) do
  begin
    Song[I].Visible := Mask[I];
    if Mask[I] then Inc(Result);
  end;
  CatNumShow := -2;
  ResetVisibleIndexCache;
end;

function TCatSongs.SetFilter(FilterStr: UTF8String; Filter: TSongFilter): cardinal;
var
  I, J:      integer;
  TmpString: UTF8String;
  WordArray: array of UTF8String;
  FilterCopy, Phrase: UTF8String;
  Membership: TSongFilterMask;
  Voices: TVoiceCounts;
  Feature: TSongFeature;
  Wanted: TSongFeatures;
  AgeParts: TStringList;
  AgeQuery, AgeRegion: string;
  RegionSeparator: integer;
  AgeTerms: array of record
    Region: string;
    Unrated, Valid: boolean;
    Condition: TAgeCondition;
  end;

  function MatchesAgeCondition(SongAge: integer; const Condition: TAgeCondition): boolean;
  begin
    if SongAge < 0 then Exit(false);

    case Condition.Comparator of
      acEqual:           Result := SongAge = Condition.Value;
      acLess:            Result := SongAge < Condition.Value;
      acLessOrEqual:     Result := SongAge <= Condition.Value;
      acGreater:         Result := SongAge > Condition.Value;
      acGreaterOrEqual:  Result := SongAge >= Condition.Value;
    else
      Result := false;
    end;
  end;
begin
    if Assigned(PlayListMan) then
    begin
      if (Filter = fltAll) and (Trim(FilterStr) = '') then
        PlayListMan.RestoreSongOrder;
    end;

  if (Filter in [fltFolder, fltPlaylist]) and (Trim(FilterStr) <> '') then
  begin
    if Filter = fltPlaylist then Membership := PlaylistMask(FilterStr);
    Result := 0;
    for I := 0 to High(Song) do
    begin
      if Filter = fltPlaylist then Song[I].Visible := Membership[I]
      else Song[I].Visible := not Song[I].Main and MatchesFolderPath(Song[I].FolderPath, FilterStr);
      if Song[I].Visible then Inc(Result);
    end;
    CatNumShow := -2; ResetVisibleIndexCache; Exit;
  end;

  if Filter in [fltAll, fltLyrics] then Phrase := LyricQuery(FilterStr, Filter = fltLyrics);
  FilterStr := Trim(LowerCase(TransliterateToASCII(FilterStr)));
  FilterCopy := FilterStr;
  if Filter = fltVoices then Voices := ParseVoiceCounts(FilterCopy);
  if Filter = fltFeatures then
  begin
    Wanted := [];
    for Feature := Low(TSongFeature) to High(TSongFeature) do
      if MatchesFilterTerms(LowerCase(TransliterateToASCII(SongFeatureName(Feature))), FilterCopy, false) or
         MatchesFilterTerms(LowerCase(FeatureNames[Feature]), FilterCopy, false) then
        Include(Wanted, Feature);
  end;
  if (Filter = fltAge) and (FilterCopy <> '') then
  begin
    AgeParts := TStringList.Create;
    try
      AgeParts.StrictDelimiter := true;
      AgeParts.QuoteChar := #0;
      AgeParts.Delimiter := ',';
      AgeParts.DelimitedText := StringReplace(FilterCopy, ';', ',', [rfReplaceAll]);
      SetLength(AgeTerms, AgeParts.Count);
      for I := 0 to AgeParts.Count - 1 do
      begin
        AgeQuery := Trim(AgeParts[I]);
        AgeRegion := Ini.AgeCountry;
        RegionSeparator := Pos(':', AgeQuery);
        if RegionSeparator > 0 then
        begin
          AgeRegion := UpperCase(Trim(Copy(AgeQuery, 1, RegionSeparator - 1)));
          Delete(AgeQuery, 1, RegionSeparator);
          AgeQuery := Trim(AgeQuery);
        end;
        AgeTerms[I].Region := AgeRegion;
        AgeTerms[I].Unrated := AgeQuery = '?';
        AgeTerms[I].Valid := ParseAgeCondition(AgeQuery, AgeTerms[I].Condition);
      end;
    finally AgeParts.Free; end;
  end;

  if (FilterStr <> '') then
  begin
    Result := 0;

    // initialize word array
    SetLength(WordArray, 1);

    // Copy words to SearchStr
    I := Pos(' ', FilterStr);
    while (I <> 0) do
    begin
      WordArray[High(WordArray)] := Copy(FilterStr, 1, I-1);
      SetLength(WordArray, Length(WordArray) + 1);

      FilterStr := TrimLeft(Copy(FilterStr, I+1, Length(FilterStr)-I));
      I := Pos(' ', FilterStr);
    end;

    // Copy last word
    WordArray[High(WordArray)] := FilterStr;

    for I := 0 to High(Song) do
    begin
      if Song[i].Main then
      begin
        Song[i].Visible := false;
        Continue;
      end;

      if Filter = fltAge then
      begin
        Song[I].Visible := false;
        for J := 0 to High(AgeTerms) do
        begin
          if AgeTerms[J].Unrated then
            Song[I].Visible := AgeForRegion(Song[I].AgeRaw, AgeTerms[J].Region) < 0
          else
            Song[I].Visible := AgeTerms[J].Valid and MatchesAgeCondition(
              AgeForRegion(Song[I].AgeRaw, AgeTerms[J].Region), AgeTerms[J].Condition);
          if Song[I].Visible then Break;
        end;
        if Song[i].Visible then
          Inc(Result);
        Continue;
      end;

      case Filter of
        fltVoices, fltFeatures:
          begin
            if Filter = fltVoices then Song[I].Visible := Song[I].VoiceCount in Voices
            else Song[I].Visible := Song[I].Features * Wanted <> [];
            if Song[I].Visible then Inc(Result);
            Continue;
          end;
        fltLyrics:
          begin
            Song[I].Visible := (Phrase <> '') and (Pos(Phrase, Song[I].LyricsIndex.Folded) > 0);
            if Song[I].Visible then Inc(Result);
            Continue;
          end;
        fltAll:
          TmpString := Song[I].ArtistASCII + ' ' + Song[i].TitleASCII + ' ' + Song[i].LanguageASCII + ' ' + Song[i].EditionASCII + ' ' + Song[i].GenreASCII + ' ' + IntToStr(Song[i].Year) + ' ' + Song[i].CreatorASCII + ' ' + Song[i].TagsASCII; //+ ' ' + Song[i].Folder;
        fltTitle:
          TmpString := Song[I].TitleASCII;
        fltArtist:
          TmpString := Song[I].ArtistASCII;
        fltLanguage:
          TmpString := Song[I].LanguageASCII;
        fltEdition:
          TmpString := Song[I].EditionASCII;
        fltGenre:
          TmpString := Song[I].GenreASCII;
        fltYear:
          TmpString := IntToStr(Song[I].Year);
        fltCreator:
          TmpString := Song[I].CreatorASCII;
        fltTags:
          TmpString := Song[i].TagsASCII;
        fltProblem:
          if GetSongProblems.IsFlagged(Song[I].Path.Append(Song[I].FileName)) then
            TmpString := 'yes'
          else
            TmpString := 'no';
      end;

      if Filter in [fltTitle, fltArtist, fltLanguage, fltEdition, fltGenre, fltYear, fltCreator, fltTags, fltProblem] then
      begin
        Song[I].Visible := MatchesFilterTerms(TmpString, FilterCopy, Filter = fltYear);
        if Song[I].Visible then Inc(Result);
        Continue;
      end;
      Song[i].Visible := true;
      // Look for every searched word
      for J := 0 to High(WordArray) do
      begin
        Song[i].Visible := Song[i].Visible and
                           UTF8ContainsStr(TmpString, WordArray[J]);
      end;
      // Preserve metadata word matching. For lyrics require a contiguous
      // phrase so unrelated words scattered through a chart cannot match.
      if not Song[I].Visible and (Filter = fltAll) and (Phrase <> '') then
        Song[I].Visible := Pos(Phrase, Song[I].LyricsIndex.Folded) > 0;
      if Song[i].Visible then
        Inc(Result);
    end;
    CatNumShow := -2;
  end
  else
  begin
    for i := 0 to High(Song) do
    begin
      Song[i].Visible := (Ini.Tabs = 1) = Song[i].Main;
      CatNumShow := -1;
    end;
    Result := 0;
  end;
  ResetVisibleIndexCache;
end;

// -----------------------------------------------------------------------------

end.
