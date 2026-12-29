unit USyncerWeb;

{$mode Delphi}{$H+}

interface

uses Classes, UPath, USongs, USong, FPHTTPClient;

type
  TSyncerSong = record
    ID: Int64;
    Artist, Title, Language, Creator: UTF8String;
  end;
  TSyncerSongs = array of TSyncerSong;
  TSyncerOperation = (soSearch, soDownload, soLocate, soLikes);
  TSyncerChart = record
    Folder, Filename: IPath;
    Artist, Title: UTF8String;
  end;
  TSyncerCharts = array of TSyncerChart;

  TSyncerClient = class(TThread)
  private
    FAddress: UTF8String;
    FRows: TSongFilterRows;
    FCharts: TPathDynArray;
    FSongID: Int64;
    FPort: integer;
    FLocal: TSyncerCharts;
    procedure ReadLikes(Client: TFPHTTPClient; Body: TMemoryStream);
  protected
    procedure Execute; override;
  public
    Operation: TSyncerOperation;
    Songs: TSyncerSongs;
    ResponseCode: integer;
    Likes: TStringList;
    Succeeded, PortRequired, StatusUnknown: boolean;
    Chart: IPath;
    constructor Create(Kind: TSyncerOperation; const Rows: TSongFilterRows;
      SongID: Int64 = 0; const Charts: TPathDynArray = nil; const Local: TSyncerCharts = nil);
    destructor Destroy; override;
    class function BeginLikes: TSyncerClient; static;
    class function LikesForSong(Likes: TStringList; Song: TSong): integer; static;
    class function Enabled: boolean; static;
    class function SongFolder: IPath; static;
    class function ChartID(const Folder, Chart: IPath): Int64; static;
  end;

function SyncerChartNameKey(const Artist, Title: UTF8String): UTF8String;
function EncodeQuery(const Query: UTF8String): UTF8String;
function SyncerSupportsFilters(const Rows: TSongFilterRows): boolean;

implementation

uses SysUtils, StrUtils, UFilterTerms, UUnicodeUtils, Sockets, fpjson, jsonparser, UFilesystem, UIni, ULibraryLockdown
  {$IFDEF WINDOWS}, Registry, Windows{$ENDIF}
  {$IFDEF LINUX}, IniFiles{$ENDIF}
  {$IFDEF DARWIN}, MacTypes, CFBase, CFString, CFPreferences{$ENDIF};

type
  TResponseBuffer = class(TMemoryStream)
    function Write(const Buffer; Count: Longint): Longint; override;
  end;

// With port 0 Syncer only records the assigned port in its local startup log.
// Never use a host from the log as a network destination.
function LoggedPort(const Tail: RawByteString): integer;
const Marker = '] Webserver is now running on http://';
var I, Start, Last: integer; Line: string;
begin
  Result := 0;
  Last := Length(Tail);
  for I := Last downto 0 do
    if (I = 0) or (Tail[I] = #10) then
    begin
      Line := Trim(Copy(Tail, I + 1, Last - I));
      Last := I - 1;
      if Pos('[INFO] [webserver.py:', Line) = 0 then Continue;
      if EndsStr('] Webserver was stopped.', Line) then Exit;
      Start := Pos(Marker, Line);
      if Start = 0 then Continue;
      Start := LastDelimiter(':', Line);
      Result := StrToIntDef(Copy(Line, Start + 1, MaxInt), 0);
      if (Result < 1) or (Result > 65535) then Result := 0;
      Exit;
    end;
end;

// Only a candidate key. The .usdb song_id still decides the match.
function SyncerSupportsFilters(const Rows: TSongFilterRows): boolean;
var Row: TSongFilterRow;
begin
  Result := false;
  for Row in Rows do
    if Trim(Row.Query) <> '' then
    begin
      // Only offer searches that MatchesFields can evaluate in full.
      if not (Row.Kind in [fltAll, fltArtist, fltTitle, fltLanguage, fltEdition,
        fltGenre, fltCreator, fltYear]) then Exit(false);
      Result := true;
    end;
end;

function SyncerChartNameKey(const Artist, Title: UTF8String): UTF8String;
var
  Name: UnicodeString;
  I, Last: integer;
begin
  Name := Trim(WideStringLowerCase(UTF8Decode(Title)));
  if Copy(Name, Length(Name) - 6, 7) = ' [duet]' then
    Name := TrimRight(Copy(Name, 1, Length(Name) - 7));
  Name := Trim(WideStringLowerCase(UTF8Decode(Artist))) + #1 + Name;
  // Syncer fixes apostrophes and paired single quotes when writing headers.
  Last := 0;
  for I := 1 to Length(Name) do
  begin
    case Name[I] of
      #96, #$00B4, #$2032, #$2018, #$2019: Name[I] := #39;
    end;
    if (Name[I] = #39) and (Last > 0) and (Name[Last] = #39) then Name[Last] := #34
    else
    begin
      Inc(Last);
      Name[Last] := Name[I];
    end;
  end;
  SetLength(Name, Last);
  Result := UTF8Encode(Name);
end;

function RunningSyncerPort: integer;
const TailSize = 2 * 1024 * 1024;
var
  Root: {$IFDEF WINDOWS}UnicodeString{$ELSE}string{$ENDIF};
  Handle: THandle;
  Size: Int64;
  Count: integer;
  Tail: RawByteString;
begin
  Result := 0;
  {$IFDEF WINDOWS}
  Root := SysUtils.GetEnvironmentVariable(UnicodeString('LOCALAPPDATA'));
  if Root = '' then Exit;
  Root := Root + '\bohning';
  {$ELSE}
  {$IFDEF DARWIN}
  Root := SysUtils.GetEnvironmentVariable('HOME') + '/Library/Application Support';
  {$ELSE}
  Root := SysUtils.GetEnvironmentVariable('XDG_DATA_HOME');
  if Root = '' then Root := SysUtils.GetEnvironmentVariable('HOME') + '/.local/share';
  {$ENDIF}
  {$ENDIF}
  // Keep the entire Windows path wide, including profiles outside the ANSI code page.
  Handle := SysUtils.FileOpen(Root + PathDelim + 'usdb_syncer' + PathDelim +
    'usdb_syncer.log', fmOpenRead or fmShareDenyNone);
  if Handle = THandle(-1) then Exit;
  try
    Size := SysUtils.FileSeek(Handle, Int64(0), fsFromEnd);
    if Size <= 0 then Exit;
    if Size > TailSize then Size := TailSize;
    if SysUtils.FileSeek(Handle, -Size, fsFromEnd) < 0 then Exit;
    SetLength(Tail, Size);
    Count := SysUtils.FileRead(Handle, Tail[1], Length(Tail));
    if Count <= 0 then Exit;
    SetLength(Tail, Count);
    Result := LoggedPort(Tail);
  finally
    SysUtils.FileClose(Handle);
  end;
end;

{$IFDEF LINUX}
function LinuxSyncerSetting(const Section, Key: string): UTF8String;
var
  Config: string;
  Settings: TMemIniFile;
begin
  Result := '';
  Config := GetEnvironmentVariable('XDG_CONFIG_HOME');
  if Config = '' then
  begin
    Config := GetEnvironmentVariable('HOME');
    if Config = '' then Exit;
    Config := IncludeTrailingPathDelimiter(Config) + '.config';
  end;
  Config := IncludeTrailingPathDelimiter(Config) + 'bohning/usdb_syncer.conf';
  if not FileExists(Config) then Exit;
  Settings := TMemIniFile.Create(Config, [ifoStripQuotes]);
  try
    Result := Settings.ReadString(Section, Key, '');
  finally
    Settings.Free;
  end;
end;
{$ENDIF}

{$IFDEF DARWIN}
// Qt stores native macOS settings in the reverse-domain application preferences.
function MacSyncerFolder(const Domain: UTF8String): UTF8String;
var
  App, Key: CFStringRef;
  Value: CFPropertyListRef;
  Buffer: array[0..4095] of AnsiChar;
begin
  Result := '';
  App := CFStringCreateWithCString(nil, PAnsiChar(Domain), kCFStringEncodingUTF8);
  Key := CFStringCreateWithCString(nil, 'song_dir', kCFStringEncodingUTF8);
  try
    if (App = nil) or (Key = nil) then Exit;
    CFPreferencesAppSynchronize(App); // Syncer can change its folder while USCE is running.
    Value := CFPreferencesCopyAppValue(Key, App);
    if Value = nil then Exit;
    try
      if (CFGetTypeID(Value) = CFStringGetTypeID) and
         CFStringGetCString(CFStringRef(Value), @Buffer[0], SizeOf(Buffer), kCFStringEncodingUTF8) then
        Result := PAnsiChar(@Buffer[0]);
    finally
      CFRelease(Value);
    end;
  finally
    if Key <> nil then CFRelease(Key);
    if App <> nil then CFRelease(App);
  end;
end;
{$ENDIF}

function ConfiguredSyncerPort: integer;
{$IFDEF WINDOWS}
var Settings: TRegistry;
{$ENDIF}
begin
  Result := 0;
  try
    {$IFDEF WINDOWS}
    Settings := TRegistry.Create(KEY_READ);
    try
      Settings.RootKey := HKEY_CURRENT_USER;
      if Settings.OpenKeyReadOnly('Software\bohning\usdb_syncer\webserver') and
         Settings.ValueExists('port') then
        case Settings.GetDataType('port') of
          rdInteger: Result := Settings.ReadInteger('port');
          rdString: Result := StrToIntDef(Settings.ReadString('port'), 0);
        end;
    finally
      Settings.Free;
    end;
    {$ENDIF}
    {$IFDEF LINUX}
    Result := StrToIntDef(LinuxSyncerSetting('webserver', 'port'), 0);
    {$ENDIF}
  except
    Result := 0;
  end;
  if (Result < 1) or (Result > 65535) then Result := 0;
end;

function TResponseBuffer.Write(const Buffer; Count: Longint): Longint;
begin
  if Position + Count > 1048576 then raise EStreamError.Create('Syncer response too large');
  Result := inherited Write(Buffer, Count);
end;

function LocalIPv4: string;
var
  Socket: TSocket;
  Address: TInetSockAddr;
  Size: TSockLen;
begin
  Result := '';
  Socket := fpSocket(AF_INET, SOCK_DGRAM, 0);
  if Socket = TSocket(-1) then Exit;
  try
    FillChar(Address, SizeOf(Address), 0);
    Address.sin_family := AF_INET;
    Address.sin_port := htons(1);
    Address.sin_addr := StrToNetAddr('10.255.255.255');
    // Use the OS route to find our own address, like Syncer does. UDP sends no data here.
    if fpConnect(Socket, @Address, SizeOf(Address)) <> 0 then Exit;
    Size := SizeOf(Address);
    if fpGetSockName(Socket, @Address, @Size) = 0 then
      Result := NetAddrToStr(Address.sin_addr);
  finally
    CloseSocket(Socket);
  end;
end;

class function TSyncerClient.Enabled: boolean;
begin
  Result := (Ini.ExternalSongSearch <> 0) and not LibraryLockdown.Active;
end;

function EncodeQuery(const Query: UTF8String): UTF8String;
var C: AnsiChar;
begin
  Result := '';
  for C in Query do
    if C in ['a'..'z', 'A'..'Z', '0'..'9', '-', '_', '.', '~'] then
      Result := Result + C
    else
      Result := Result + '%' + IntToHex(Ord(C), 2);
end;

constructor TSyncerClient.Create(Kind: TSyncerOperation; const Rows: TSongFilterRows;
  SongID: Int64; const Charts: TPathDynArray; const Local: TSyncerCharts);
begin
  inherited Create(true);
  FPort := Ini.SyncerPort;
  FRows := Copy(Rows);
  FCharts := Charts;
  FSongID := SongID;
  Operation := Kind;
  if Kind = soLikes then
  begin
    FLocal := Local;
    Likes := TStringList.Create;
    Likes.Sorted := true;
    Likes.CaseSensitive := true;
  end;
  Start;
end;

destructor TSyncerClient.Destroy;
begin
  Terminate;
  WaitFor;
  Likes.Free;
  inherited;
end;

procedure TSyncerClient.Execute;
const PageSize = 200; MaxResults = 100; MaxPages = 10;
var
  Client: TFPHTTPClient;
  Body: TResponseBuffer;
  Data: TJSONData;
  Item: TJSONObject;
  URL, Status: string;
  I, Count, Failures: integer;
  NextPoll: QWord;

  // Syncer ANDs its search words. Split one OR row into queries and
  // check other OR rows locally rather than multiplying requests.
  procedure SearchQueries(Queries: TStrings);
  var Row: TSongFilterRow; Common, Term, Choice: UTF8String; First, J: integer;
    function NextChoice(out Value: UTF8String): boolean;
    var Year: integer;
    begin
      while NextFilterTerm(Row.Query, Row.Kind = fltYear, First, Value) do
        if (Row.Kind <> fltYear) or ((Length(Value) = 4) and
           TryStrToInt(Value, Year) and (IntToStr(Year) = Value) and (Year >= 1000)) then Exit(true);
      Result := false;
    end;
  begin
    Common := '';
    for Row in FRows do
    begin
      Term := Trim(Row.Query);
      if Term = '' then Continue;
      if Row.Kind <> fltAll then
      begin
        First := 1;
        if not NextChoice(Term) then
        begin
          // A row of separators matches nothing. Avoid fetching the entire catalog.
          Queries.Clear;
          Exit;
        end;
        if NextChoice(Choice) then
        begin
          if Queries.Count = 0 then
          begin
            Queries.Add(Term);
            repeat
              if Queries.IndexOf(Choice) < 0 then Queries.Add(Choice);
            until not NextChoice(Choice);
          end;
          Continue;
        end;
      end;
      Common := Trim(Common + ' ' + Term);
    end;
    if Queries.Count = 0 then Queries.Add('');
    for J := 0 to Queries.Count - 1 do Queries[J] := Trim(Common + ' ' + Queries[J]);
  end;

  function MatchesFields: boolean;
  var Row: TSongFilterRow; Value: UTF8String;
  begin
    for Row in FRows do
    begin
      if Trim(Row.Query) = '' then Continue;
      case Row.Kind of
        fltAll: Continue;
        fltArtist: Value := Item.Get('artist', '');
        fltTitle: Value := Item.Get('title', '');
        fltLanguage: Value := Item.Get('language', '');
        fltEdition: Value := Item.Get('edition', '');
        fltGenre: Value := Item.Get('genre', '');
        fltCreator: Value := Item.Get('creator', '');
        fltYear: Value := IntToStr(Item.Get('year', 0));
        else Exit(false);
      end;
      if not MatchesFilterTerms(LowerCase(TransliterateToASCII(Value)),
        LowerCase(TransliterateToASCII(Row.Query)), Row.Kind = fltYear) then Exit(false);
    end;
    Result := true;
  end;

  procedure AddResult;
  var ID: Int64; J: integer;
  begin
    ID := Item.Get('song_id', Int64(0));
    if (ID <= 0) or not MatchesFields then Exit;
    for J := 0 to Count - 1 do
      if Songs[J].ID = ID then Exit;
    Songs[Count].ID := ID;
    Songs[Count].Title := Item.Get('title', '');
    Songs[Count].Artist := Item.Get('artist', '');
    Songs[Count].Language := Item.Get('language', '');
    Songs[Count].Creator := Item.Get('creator', '');
    Inc(Count);
  end;

  procedure Search;
  var
    Queries: TStringList;
    Query: string;
    J, Offset, Pages: integer;
    FirstID, PreviousFirst: Int64;
  begin
    Queries := TStringList.Create;
    try
      SearchQueries(Queries);
      Pages := 0;
      Count := 0;
      SetLength(Songs, MaxResults);
      for Query in Queries do
      begin
        Offset := 0;
        PreviousFirst := 0;
        repeat
          if Terminated then Exit;
          // Bound the entire search, including alternatives filtered locally.
          Inc(Pages);
          Body.Clear;
          Client.Get(URL + '?limit=' + IntToStr(PageSize) + '&offset=' + IntToStr(Offset) +
            '&search=' + EncodeQuery(Query), Body);
          Body.Position := 0;
          Data := GetJSON(Body);
          if not (Data is TJSONArray) then Exit;
          if Data.Count = 0 then Break;
          if not (Data.Items[0] is TJSONObject) then Exit;
          // Do not keep fetching the first page if a server ignores offset.
          FirstID := TJSONObject(Data.Items[0]).Get('song_id', Int64(0));
          if FirstID = PreviousFirst then Break;
          PreviousFirst := FirstID;
          for J := 0 to Data.Count - 1 do
          begin
            if not (Data.Items[J] is TJSONObject) then Continue;
            Item := TJSONObject(Data.Items[J]);
            AddResult;
            if Count = MaxResults then Break;
          end;
          if (Data.Count < PageSize) or (Count = MaxResults) or (Pages >= MaxPages) then Break;
          Inc(Offset, Data.Count);
          FreeAndNil(Data);
        until false;
        FreeAndNil(Data);
        if (Count = MaxResults) or (Pages >= MaxPages) then Break;
      end;
      SetLength(Songs, Count);
      Succeeded := true;
    finally
      Queries.Free;
    end;
  end;

  function FindSyncer(const Host: string; Port: integer): boolean;
  var Page: string;
  begin
    FAddress := Host + ':' + IntToStr(Port);
    Body.Clear;
    try
      Client.Get('http://' + FAddress + '/?limit=0', Body);
      SetString(Page, PChar(Body.Memory), Body.Size);
      Result := (Pos('id="songs-table"', Page) > 0) and
        (Pos('name="search"', Page) > 0) and (Pos('"/api/songs/"', Page) > 0);
    except
      Result := false;
    end;
    Body.Clear;
  end;

  function VerifyPort(Port: integer): boolean;
  var Host: string;
  begin
    if Terminated or (Port <= 0) or (Port > 65535) then Exit(false);
    if FindSyncer('127.0.0.1', Port) then Exit(true);
    Host := LocalIPv4;
    Result := not Terminated and (Host <> '') and (Host <> '127.0.0.1') and
      FindSyncer(Host, Port);
  end;

  function Connect: boolean;
  var Logged, Configured: integer;
  begin
    if FPort <> 0 then Exit(VerifyPort(FPort));
    Logged := RunningSyncerPort;
    if VerifyPort(Logged) then Exit(true);
    Configured := ConfiguredSyncerPort;
    PortRequired := (Logged = 0) and (Configured = 0);
    Result := (Configured <> Logged) and VerifyPort(Configured);
  end;

  function DownloadStatus(Post: boolean): string;
  begin
    Body.Clear;
    if Post then Client.Post(URL, Body) else Client.Get(URL, Body);
    Body.Position := 0;
    Data := GetJSON(Body);
    if not (Data is TJSONObject) or (TJSONObject(Data).Find('status', jtString) = nil) then
      raise EStreamError.Create('Missing Syncer status');
    Result := TJSONObject(Data).Get('status', '');
    FreeAndNil(Data);
  end;

begin
  if Operation = soLocate then
  begin
    for I := 0 to High(FCharts) do
    begin
      if Terminated then Exit;
      if ChartID(FCharts[I].GetPath, FCharts[I].GetName) = FSongID then
      begin
        Chart := FCharts[I];
        Succeeded := true;
        Exit;
      end;
    end;
    Exit;
  end;
  Client := TFPHTTPClient.Create(nil);
  Body := TResponseBuffer.Create;
  Data := nil;
  try
    Client.ConnectTimeout := 700;
    Client.IOTimeout := 1500;
    Client.AllowRedirect := false;
    if not Connect or Terminated then Exit;
    URL := 'http://' + FAddress + '/api/songs';
    try
      if Operation = soLikes then
      begin
        ReadLikes(Client, Body);
        Exit;
      end;
      if Operation = soDownload then
      begin
        URL := URL + '/' + IntToStr(FSongID) + '/download';
        Status := DownloadStatus(false);
        if not Terminated and ((Status = '') or (Status = 'Failed') or (Status = 'Outdated')) then
          Status := DownloadStatus(true);
        Failures := 0;
        // Follow a responsive job until completion or the user leaves the search.
        while not Terminated and ((Status = 'Pending') or (Status = 'Downloading')) do
        begin
          NextPoll := GetTickCount64 + 3000;
          while not Terminated and (GetTickCount64 < NextPoll) do Sleep(100);
          if Terminated then Exit;
          try
            Status := DownloadStatus(false);
            Failures := 0;
          except
            // Retry status reads only. A second POST could start another job.
            FreeAndNil(Data);
            Inc(Failures);
            if Failures >= 3 then Break;
          end;
        end;
        StatusUnknown := (Status = 'Pending') or (Status = 'Downloading');
        Succeeded := Status = 'Synchronized';
        Exit;
      end;
      Search;
    except
      ResponseCode := Client.ResponseStatusCode;
    end;
  finally
    Data.Free;
    Body.Free;
    Client.Free;
  end;
end;

class function TSyncerClient.SongFolder: IPath;
{$IFDEF WINDOWS}
var Settings: TRegistry;
{$ENDIF}
begin
  Result := PATH_NONE;
  try
    {$IFDEF WINDOWS}
    Settings := TRegistry.Create(KEY_READ);
    try
      Settings.RootKey := HKEY_CURRENT_USER;
      if Settings.OpenKeyReadOnly('Software\bohning\usdb_syncer') and Settings.ValueExists('song_dir') then
        Result := Path(UnicodeString(Settings.ReadString('song_dir')));
    finally
      Settings.Free;
    end;
    {$ENDIF}
    {$IFDEF LINUX}
    Result := Path(LinuxSyncerSetting('General', 'song_dir'));
    {$ENDIF}
    {$IFDEF DARWIN}
    Result := Path(MacSyncerFolder('com.bohning.usdb_syncer'));
    {$ENDIF}
    if not Result.IsSet or not Result.IsAbsolute or not Result.IsDirectory then
      Result := PATH_NONE;
  except
    // Syncer may be absent or have inaccessible settings.
    Result := PATH_NONE;
  end;
end;

class function TSyncerClient.ChartID(const Folder, Chart: IPath): Int64;
var
  Iter: IFileIterator;
  Entry: TFileInfo;
  Data, Txt: TJSONData;
  Stream: TBinaryFileStream;
begin
  Result := 0;
  Iter := FileSystem.FileFind(Folder.Append('*.usdb'), 0);
  while Iter.HasNext do
  begin
    Entry := Iter.Next;
    try
      Stream := TBinaryFileStream.Create(Folder.Append(Entry.Name), fmOpenRead or fmShareDenyNone);
      try
        if Stream.Size > 65536 then Continue;
        Data := GetJSON(Stream);
        try
          if not (Data is TJSONObject) then Continue;
          Txt := TJSONObject(Data).Find('txt');
          if (Txt is TJSONObject) and
             Chart.Equals(UTF8String(TJSONObject(Txt).Get('fname', '')), not FileSystem.IsCaseSensitive) then
            Exit(TJSONObject(Data).Get('song_id', Int64(0)));
        finally
          Data.Free;
        end;
      finally
        Stream.Free;
      end;
    except
      // Syncer may be rewriting the metadata.
    end;
  end;
end;

function ChartNameKey(const Artist, Title: UTF8String): UTF8String;
begin
  // Syncer replaces straight apostrophes with U+2019 when writing the chart.
  Result := UTF8LowerCase(Trim(Artist)) + #1 + UTF8LowerCase(Trim(Title));
  Result := StringReplace(Result, #$E2#$80#$99, #39, [rfReplaceAll]);
end;

class function TSyncerClient.BeginLikes: TSyncerClient;
var Charts: TSyncerCharts; I: integer; Song: TSong;
begin
  Result := nil;
  if not Enabled then Exit;
  SetLength(Charts, USongs.Songs.SongList.Count);
  for I := 0 to High(Charts) do
  begin
    Song := TSong(USongs.Songs.SongList[I]);
    Charts[I].Folder := Song.Path;
    Charts[I].Filename := Song.FileName;
    Charts[I].Artist := Song.Artist;
    Charts[I].Title := Song.Title;
  end;
  Result := TSyncerClient.Create(soLikes, nil, 0, nil, Charts);
end;

class function TSyncerClient.LikesForSong(Likes: TStringList; Song: TSong): integer;
var I: integer;
begin
  Result := 0;
  if Assigned(Likes) and not Song.Main and (Likes.Count > 0) and
    Likes.Find(Song.Path.Append(Song.FileName).ToUTF8, I) then
    Result := PtrInt(Likes.Objects[I]);
end;

function ReadLikeButtons(const HTML: string; Counts: TStringList; out HasZero: boolean): integer;
const
  Prefix = '="/fragments/songs/';
var
  Offset, StartID, EndID, StartLabel, EndLabel, Votes: integer;
  ID: Int64;
  LabelText: string;
begin
  Result := 0;
  HasZero := false;
  Offset := 1;
  repeat
    StartID := PosEx(Prefix, HTML, Offset);
    if StartID = 0 then Exit;
    Inc(StartID, Length(Prefix));
    EndID := PosEx('/', HTML, StartID);
    if EndID = 0 then raise EConvertError.Create('Invalid Syncer song button');
    Offset := EndID + 1;
    if Copy(HTML, Offset, 5) <> 'like"' then Continue;
    if not TryStrToInt64(Copy(HTML, StartID, EndID - StartID), ID) or (ID <= 0) then
      raise EConvertError.Create('Invalid Syncer song ID');
    StartLabel := PosEx('>', HTML, EndID);
    EndLabel := PosEx('</button>', HTML, StartLabel + 1);
    if (StartLabel = 0) or (EndLabel = 0) then raise EConvertError.Create('Invalid Syncer like button');
    LabelText := Trim(Copy(HTML, StartLabel + 1, EndLabel - StartLabel - 1));
    Votes := StrToIntDef(Copy(LabelText, LastDelimiter(' ', LabelText) + 1, MaxInt), -1);
    if Votes < 0 then raise EConvertError.Create('Invalid Syncer like count');
    Inc(Result);
    if Votes > 0 then Counts.AddObject(IntToStr(ID), TObject(PtrInt(Votes)))
    else HasZero := true;
    Offset := EndLabel + Length('</button>');
  until false;
end;

procedure TSyncerClient.ReadLikes(Client: TFPHTTPClient; Body: TMemoryStream);
const
  PageSize = 100;
  MaxPages = 20;
var
  Counts, Charts: TStringList;
  Data: TJSONData;
  Item: TJSONObject;
  URL, Query, HTML: string;
  Key: UTF8String;
  Deadline: QWord;
  ID: Int64;
  Page, Rows, I, ChartIndex, ChartPos, CountIndex, MatchedIDs: integer;
  HasZero: boolean;
begin
  Counts := TStringList.Create;
  Charts := TStringList.Create;
  try
    Client.ConnectTimeout := 500;
    Client.IOTimeout := 900;
    Charts.Duplicates := dupAccept;
    Counts.Sorted := true;
    Counts.Duplicates := dupIgnore;
    for I := 0 to High(FLocal) do
    begin
      if Terminated then Exit;
      Charts.AddObject(ChartNameKey(FLocal[I].Artist, FLocal[I].Title), TObject(PtrInt(I)));
    end;
    Charts.Sorted := true;
    URL := 'http://' + FAddress;
    Deadline := GetTickCount64 + 3000;
    try
      for Page := 0 to MaxPages - 1 do
      begin
        if Terminated or (GetTickCount64 >= Deadline) then Exit;
        Counts.Clear;
        Query := '?sort_by=likes&sort_order=desc&limit=' + IntToStr(PageSize) +
          '&offset=' + IntToStr(Page * PageSize);
        Body.Clear;
        Client.Get(URL + '/fragments/songs' + Query, Body);
        SetString(HTML, PChar(Body.Memory), Body.Size);
        Rows := ReadLikeButtons(HTML, Counts, HasZero);
        if (Rows = 0) and (Pos('<tr', HTML) > 0) then Exit;
        if Counts.Count > 0 then
        begin
          Body.Clear;
          Client.Get(URL + '/api/songs' + Query, Body);
          Body.Position := 0;
          Data := GetJSON(Body);
          try
            if not (Data is TJSONArray) then Exit;
            MatchedIDs := 0;
            for I := 0 to Data.Count - 1 do
            begin
              if Terminated or (GetTickCount64 >= Deadline) then Exit;
              if not (Data.Items[I] is TJSONObject) then Exit;
              Item := TJSONObject(Data.Items[I]);
              ID := Item.Get('song_id', Int64(0));
              if not Counts.Find(IntToStr(ID), CountIndex) then Continue;
              Inc(MatchedIDs);
              Key := ChartNameKey(Item.Get('artist', ''), Item.Get('title', ''));
              if not Charts.Find(Key, ChartPos) then Continue;
              while (ChartPos > 0) and (Charts[ChartPos - 1] = Key) do Dec(ChartPos);
              while (ChartPos < Charts.Count) and (Charts[ChartPos] = Key) do
              begin
                ChartIndex := PtrInt(Charts.Objects[ChartPos]);
                with FLocal[ChartIndex] do
                  if ChartID(Folder, Filename) = ID then
                    Likes.AddObject(Folder.Append(Filename).ToUTF8, Counts.Objects[CountIndex]);
                Inc(ChartPos);
              end;
            end;
            // The ranking may have changed between the HTML and JSON requests.
            if MatchedIDs <> Counts.Count then Exit;
          finally
            Data.Free;
          end;
        end;
        if HasZero or (Rows < PageSize) then
        begin
          Succeeded := true;
          Exit;
        end;
      end;
    except
      // Keep the last successful ranking when Syncer cannot be read.
    end;
  finally
    Charts.Free;
    Counts.Free;
  end;
end;

end.
