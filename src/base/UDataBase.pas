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
 * $URL: https://ultrastardx.svn.sourceforge.net/svnroot/ultrastardx/trunk/src/base/UDataBase.pas $
 * $Id: UDataBase.pas 2574 2010-07-07 19:52:32Z brunzelchen $
 *}

unit UDataBase;

interface

{$IFDEF FPC}
  {$MODE Delphi}
{$ENDIF}

{$I switches.inc}

uses
  Classes,
  SQLiteTable3,
  UDllManager,
  UIni,
  UPath,
  USong,
  USongs,
  UTextEncoding;

//--------------------
//DataBaseSystem - Class including all DB methods
//--------------------
type
  TSongRanking = array of TScore;

  TStatType = (
    stBestScores,   // Best scores
    stBestSingers,  // Best singers
    stMostSungSong, // Most sung songs
    stMostPopBand   // Most popular band
  );

  TStatFilter = (
    sfMinMedianScoreCount
  );
  TStatFilters = set of TStatFilter;

  TIndividualScoreBaseline = record
    Singer: UTF8String;
    Total, Count: int64;
  end;
  TIndividualScoreBaselines = array of TIndividualScoreBaseline;

  TScoreStatMetric = (
    ssmAverageScore,
    ssmScoreCount,
    ssmScoredSongCount,
    ssmSingerCount
  );

  TStatFunFactType = (
    sffArtistRegular,
    sffSongRegular,
    sffOnlySinger,
    sffTiedRivals,
    sffHiddenGem,
    sffUnderdogFavorite,
    sffNarrowLead,
    sffCloseChase,
    sffComeback,
    sffSharedFavorite
  );

  // abstract super-class for statistic results
  TStatResult = class
    public
      Typ: TStatType;
  end;

  TStatResultBestScores = class(TStatResult)
    public
      Singer:       UTF8String;
      Score:        word;
      Difficulty:   byte;
      SongArtist:   UTF8String;
      SongTitle:    UTF8String;
      Date:         UTF8String;
  end;

  TStatResultBestSingers = class(TStatResult)
    public
      Player:       UTF8String;
      AverageScore: word;
      Count:        integer;
  end;

  TStatResultMostSungSong = class(TStatResult)
    public
      Artist:       UTF8String;
      Title:        UTF8String;
      TimesSung:    integer;
      AverageScore: word;
  end;

  TStatResultMostPopBand = class(TStatResult)
    public
      ArtistName:   UTF8String;
      TimesSungTot: integer;
      AverageScore: word;
  end;

  TStatFunFact = class
    public
      FunFactType: TStatFunFactType;
      Player:      UTF8String;
      OtherPlayer: UTF8String;
      Artist:      UTF8String;
      Title:       UTF8String;
      Count:       integer;
      Score:       integer;
      Delta:       integer;
  end;

  PUserInfo = ^TUserInfo;
  TUserInfo = record
    Username:     UTF8String;
    Password:     UTF8String;
    SendSavePlayer:   integer;
    AutoMode:      integer;
    AutoPlayer:      integer;
    AutoScoreEasy:   integer;
    AutoScoreMedium: integer;
    AutoScoreHard:   integer;
    Save:                boolean;
  end;

  PNetworkUser = ^TNetworkUser;
  TNetworkUser = record
    Website:  UTF8String;
    UserList: array of TUserInfo;
  end;

  TPlayerNameList = array of UTF8String;

  TDataBaseSystem = class
    private
      ScoreDB:      TSQLiteDatabase;
      fFilename: IPath;

      function GetVersion(): integer;
      procedure SetVersion(Version: integer);
      function StatScoreSource(SinceDate: TDateTime): string;
      function StatQuery(Typ: TStatType; Filters: TStatFilters; SinceDate: TDateTime): string;
      function GetBestSingerMedianScoreCount(SinceDate: TDateTime): integer;
      function GetScoreStatValue(Metric: TScoreStatMetric; SinceDate: TDateTime = 0): int64;
      procedure TrimTrailingNullByte(const TableName, ColumnName: string);
      procedure MigrateTextColumns;
      function GetScoreTrackCount(Song: TSong): integer;
    public
      // Network
      NetworkUser: array of TNetworkUser;

      property Filename: IPath read fFilename;

      destructor Destroy; override;

      procedure Init(const Filename: IPath);
      procedure ConvertFrom101To110();
      procedure ReadScore(Song: TSong; Count: integer = 5);
      function ReadSongRanking(Song: TSong; Level, Count: integer): TSongRanking;
      procedure AddScore(Song: TSong; Level, TrackCount, TrackMask: integer; const Name: UTF8String; Score: integer);
      procedure WriteScore(Song: TSong);
      function ReadProfile(const Name: UTF8String; var Avatar: UTF8String;
        var Color, Level: integer): boolean;
      procedure WriteProfile(const Name, Avatar: UTF8String; Color, Level: integer;
        SaveAvatar, SaveColor, SaveLevel: boolean);
      function GetPlayerNames: TPlayerNameList;
      function HasNoSoloScore(Song: TSong; const Singers: array of UTF8String): boolean;

      procedure ReadUsers;
      procedure UpdateUsers;
      procedure DeleteUser(Website: UTF8String; Username: UTF8String);
      procedure NewUser(Website: UTF8String; Username, Password: UTF8String);

      procedure AddWebsite;

      procedure AddSong(Song: TSong);

      procedure AddMax_Score (Song: TSong; WebID: integer; Receive_Max_Score: integer; Level: integer);
      procedure AddMedia_Score (Song: TSong; WebID: integer; Receive_Media_Score: integer; Level: integer);
      procedure AddUser_Score (Song: TSong; WebID: integer; Receive_User_Score: string; Level: integer);

      function ReadMax_Score(Artist, Title: UTF8String; WebID, Level: integer): integer;
      function ReadMedia_Score(Artist, Title: UTF8String; WebID, Level: integer): integer;
      function ReadUser_Score(Artist, Title: UTF8String; WebID, Level: integer): string;

      function ReadMax_ScoreLocal(Song: TSong; Level: integer): integer;
      function ReadMedia_ScoreLocal(Song: TSong; Level: integer): integer;
      function ReadUser_ScoreLocal(Song: TSong; Level: integer): string;

      function Delete_Score(Song: TSong; WebID: integer): integer;

      function GetStats(Typ: TStatType; Count: integer; Page: cardinal;
          Filters: TStatFilters = []; SinceDate: TDateTime = 0): TList;
      procedure FreeStats(StatList: TList);
      function GetTotalEntrys(Typ: TStatType; Filters: TStatFilters = []; SinceDate: TDateTime = 0): cardinal;
      function GetAverageScore(SinceDate: TDateTime = 0): integer;
      function GetIndividualScoreBaselines(out LibraryAverage: double): TIndividualScoreBaselines;
      function GetScoreCount(SinceDate: TDateTime = 0): cardinal;
      function GetScoredSongCount(SinceDate: TDateTime = 0): cardinal;
      function GetLibraryScoredSongCount(SinceDate: TDateTime = 0): cardinal;
      function GetSingerCount(SinceDate: TDateTime = 0): cardinal;
      function GetFunFacts(Count: integer; SinceDate: TDateTime = 0): TList;
      procedure FreeFunFacts(FunFacts: TList);
      function GetStatReset: TDateTime;
      function FormatDate(time_stamp: integer): UTF8String;

      procedure SaveSongOptions(Song: TSong; Options: TSongOptions);
      function GetSongOptions(Song: TSong): TSongOptions;
  end;

var
  DataBase: TDataBaseSystem;

implementation

uses
  DateUtils, SQLite3, UCommon,
  ULanguage,
  UUnicodeUtils,
  StrUtils,
  SysUtils,
  ULog;

{
 cDBVersion - history
 0 = USDX 1.01 or no Database
 01 = USDX 1.1
  2 = Trim trailing NUL bytes written into TEXT columns
}
const
  cDBVersion = 2;
  cUS_Scores = 'us_scores';
  cUS_Songs  = 'us_songs';
  cUS_Statistics_Info = 'us_statistics_info';
  cUS_Users_Info = 'us_users_info';
  cUS_Webs = 'us_webs';
  cUS_Webs_Stats = 'us_webs_stats';

(**
 * Open database and create tables if they do not exist
 *)
procedure TDataBaseSystem.Init(const Filename: IPath);
var
  Backup: IPath;
  Suffix, MessageText: UTF8String;
  Attempt: integer;

  procedure OpenScores;
  var
    Version: integer;
    finalizeConversion: boolean;
  begin
    // open database
    ScoreDB   := TSQLiteDatabase.Create(Filename.ToUTF8);
    fFilename := Filename;

    Version := GetVersion();

    // add Table cUS_Statistics_Info
    // needed in the conversion from 1.01 to 1.1
    if not ScoreDB.TableExists(cUS_Statistics_Info) then
    begin
      Log.LogInfo('Outdated song database found - missing table"' + cUS_Statistics_Info + '"', 'TDataBaseSystem.Init');
      ScoreDB.ExecSQL('CREATE TABLE IF NOT EXISTS [' + cUS_Statistics_Info + '] (' +
                      '[ResetTime] INTEGER' +
                      ');');
      // insert creation timestamp
      ScoreDB.ExecSQL(Format('INSERT INTO [' + cUS_Statistics_Info + '] ' +
                             '([ResetTime]) VALUES(%d);',
                             [DateTimeToUnix(Now())]));
    end;

    // convert data from 1.01 to 1.1
    // part #1 - prearrangement
    finalizeConversion := false;
    if (Version = 0) AND ScoreDB.TableExists('US_Scores') then
    begin
      // rename old tables - to be able to insert new table structures
      ScoreDB.ExecSQL('ALTER TABLE US_Scores RENAME TO us_scores_101;');
      ScoreDB.ExecSQL('ALTER TABLE US_Songs RENAME TO us_songs_101;');
      finalizeConversion := true; // means: conversion has to be done!
    end;

    // SQLite does not handle VARCHAR(n) or INT(n) as expected.
    // Texts do not have a restricted length, no matter which type is used,
    // so use the native TEXT type. INT(n) is always INTEGER.
    // In addition, SQLiteTable3 will fail if other types than the native SQLite
    // types are used (especially FieldAsInteger). Also take care to write the
    // types in upper-case letters although SQLite does not care about this -
    // SQLiteTable3 is very sensitive in this regard.
    ScoreDB.ExecSQL('CREATE TABLE IF NOT EXISTS [' + cUS_Scores + '] (' +
                      '[SongID] INTEGER NOT NULL, ' +
                      '[Difficulty] INTEGER NOT NULL, ' +
                      '[TrackCount] INTEGER NOT NULL DEFAULT 1, ' +
                      '[TrackMask] INTEGER NOT NULL DEFAULT 1, ' +
                      '[Player] TEXT NOT NULL, ' +
                      '[Score] INTEGER NOT NULL, ' +
                      '[Date] INTEGER NULL' +
                    ');');

    ScoreDB.ExecSQL('CREATE TABLE IF NOT EXISTS [' + cUS_Songs + '] (' +
                      '[ID] INTEGER PRIMARY KEY, ' +
                      '[Artist] TEXT NOT NULL, ' +
                      '[Title] TEXT NOT NULL, ' +
                      '[TimesPlayed] INTEGER NOT NULL, ' +
                      '[Rating] INTEGER NULL, ' +
                      '[VideoRatioAspect] INTEGER NULL, ' +
                      '[VideoWidth] INTEGER NULL, ' +
                      '[VideoHeight] INTEGER NULL, ' +
                      '[LyricPosition] INTEGER NULL, ' +
                      '[LyricAlpha] INTEGER NULL, ' +
                      '[LyricSingFillColor] TEXT NULL, ' +
                      '[LyricActualFillColor] TEXT NULL, ' +
                      '[LyricNextFillColor] TEXT NULL, ' +
                      '[LyricSingOutlineColor] TEXT NULL, ' +
                      '[LyricActualOutlineColor] TEXT NULL, ' +
                      '[LyricNextOutlineColor] TEXT NULL' +
                    ');');

    ScoreDB.ExecSQL('CREATE TABLE IF NOT EXISTS [' + cUS_Webs + '] (' +
                      '[ID] INTEGER PRIMARY KEY, ' +
                      '[Name] TEXT NOT NULL ' +
                     ');');

    ScoreDB.ExecSQL('CREATE TABLE IF NOT EXISTS [' + cUS_Webs_Stats + '] (' +
                      '[WebID] INTEGER NOT NULL, ' +
                      '[SongID] INTEGER NOT NULL, ' +
                      '[Max_Score_0] INTEGER NULL,' +
                      '[Media_Score_0] INTEGER NULL,' +
                      '[User_Score_0] TEXT NULL,' +
                      '[Max_Score_1] INTEGER NULL,' +
                      '[Media_Score_1] INTEGER NULL,' +
                      '[User_Score_1] TEXT NULL,' +
                      '[Max_Score_2] INTEGER NULL,' +
                      '[Media_Score_2] INTEGER NULL,' +
                      '[User_Score_2] TEXT NULL ' +
                    ');');

    ScoreDB.ExecSQL('CREATE TABLE IF NOT EXISTS [' + cUS_Users_Info + '] (' +
                      '[WebID] INTEGER NOT NULL, ' +
                      '[Username] TEXT NOT NULL, ' +
                      '[Password] TEXT NOT NULL, ' +
                      '[SendSavePlayer] INTEGER NOT NULL,' +
                      '[AutoMode] INTEGER NOT NULL,' +
                      '[AutoPlayer] INTEGER NOT NULL,' +
                      '[AutoScoreEasy] INTEGER NOT NULL,' +
                      '[AutoScoreMedium] INTEGER NOT NULL,' +
                      '[AutoScoreHard] INTEGER NOT NULL' +
                    ');');

    // add column for legacy per-song display options
    if not ScoreDB.ContainsColumn(cUS_Songs, 'VideoRatioAspect') then
    begin
      Log.LogInfo('adding columns to "' + cUS_Songs + ' for legacy song display options"', 'TDataBaseSystem.Init');

      ScoreDB.ExecSQL('ALTER TABLE ' + cUS_Songs + ' ADD COLUMN [VideoRatioAspect] INTEGER NULL');
      ScoreDB.ExecSQL('ALTER TABLE ' + cUS_Songs + ' ADD COLUMN [VideoWidth] INTEGER NULL');
      ScoreDB.ExecSQL('ALTER TABLE ' + cUS_Songs + ' ADD COLUMN [VideoHeight] INTEGER NULL');
      ScoreDB.ExecSQL('ALTER TABLE ' + cUS_Songs + ' ADD COLUMN [LyricPosition] INTEGER NULL');
      ScoreDB.ExecSQL('ALTER TABLE ' + cUS_Songs + ' ADD COLUMN [LyricAlpha] INTEGER NULL');
      ScoreDB.ExecSQL('ALTER TABLE ' + cUS_Songs + ' ADD COLUMN [LyricSingFillColor] TEXT NULL');
      ScoreDB.ExecSQL('ALTER TABLE ' + cUS_Songs + ' ADD COLUMN [LyricActualFillColor] TEXT NULL');
      ScoreDB.ExecSQL('ALTER TABLE ' + cUS_Songs + ' ADD COLUMN [LyricNextFillColor] TEXT NULL');
      ScoreDB.ExecSQL('ALTER TABLE ' + cUS_Songs + ' ADD COLUMN [LyricSingOutlineColor] TEXT NULL');
      ScoreDB.ExecSQL('ALTER TABLE ' + cUS_Songs + ' ADD COLUMN [LyricActualOutlineColor] TEXT NULL');
      ScoreDB.ExecSQL('ALTER TABLE ' + cUS_Songs + ' ADD COLUMN [LyricNextOutlineColor] TEXT NULL');
    end;
    
    //add column date to cUS-Scores
    if not ScoreDB.ContainsColumn(cUS_Scores, 'Date') then
    begin
      Log.LogInfo('adding column date to "' + cUS_Scores + '"', 'TDataBaseSystem.Init');
      ScoreDB.ExecSQL('ALTER TABLE ' + cUS_Scores + ' ADD COLUMN [Date] INTEGER NULL');
    end;

    // add column rating to cUS_Songs
    // just for users of nightly builds and developers!
    if not ScoreDB.ContainsColumn(cUS_Songs, 'Rating') then
    begin
      Log.LogInfo('Outdated song database found - adding column rating to "' + cUS_Songs + '"', 'TDataBaseSystem.Init');
      ScoreDB.ExecSQL('ALTER TABLE ' + cUS_Songs + ' ADD COLUMN [Rating] INTEGER NULL');
    end;

    // Store the total track count and the tracks contributing to each score.
    if not ScoreDB.ContainsColumn(cUS_Scores, 'TrackCount') then
    begin
      Log.LogInfo('adding column track count to "' + cUS_Scores + '"', 'TDataBaseSystem.Init');
      ScoreDB.ExecSQL('ALTER TABLE ' + cUS_Scores + ' ADD COLUMN [TrackCount] INTEGER NOT NULL DEFAULT 1');
    end
    else
      ScoreDB.ExecSQL('UPDATE ' + cUS_Scores + ' SET [TrackCount] = 1 WHERE [TrackCount] IS NULL');

    if not ScoreDB.ContainsColumn(cUS_Scores, 'TrackMask') then
    begin
      Log.LogInfo('adding track mask to "' + cUS_Scores + '"', 'TDataBaseSystem.Init');
      ScoreDB.ExecSQL('ALTER TABLE ' + cUS_Scores + ' ADD COLUMN [TrackMask] INTEGER NOT NULL DEFAULT 1');
    end
    else
      ScoreDB.ExecSQL('UPDATE ' + cUS_Scores + ' SET [TrackMask] = 1 WHERE [TrackMask] IS NULL');

    // convert data from previous versions
    // part #2 - accomplishment
    if finalizeConversion then
    begin
      //convert data from 1.01 to 1.1
      if ScoreDB.TableExists('us_scores_101') then
        ConvertFrom101To110();
    end;

    if (Version < 2) then
      MigrateTextColumns;

    if (Version < cDBVersion) then
      SetVersion(cDBVersion);
  end;

begin
  if Assigned(ScoreDB) then Exit;
  Backup := nil;
  Log.LogStatus('Initializing database: "' + Filename.ToNative + '"', 'TDataBaseSystem.Init');
  try
    try
      OpenScores;
    except
      on E: ESQLiteException do
      begin
        // Never rotate a healthy database because of a lock, permissions or a failed migration.
        if not Assigned(ScoreDB) or
           not ((SQLite3_ErrCode(ScoreDB.DB) and $ff) in [SQLITE_CORRUPT, SQLITE_NOTADB]) then
          raise;
        FreeAndNil(ScoreDB);
        if not Filename.IsFile or Path(Filename.ToUTF8 + '-wal').Exists or
           Path(Filename.ToUTF8 + '-shm').Exists or Path(Filename.ToUTF8 + '-journal').Exists then
          raise;
        Attempt := 0;
        repeat
          Inc(Attempt);
          Suffix := '.could-not-load.' + FormatDateTime('yyyy-mm-dd', Date);
          if Attempt > 1 then Suffix := Suffix + '.' + IntToStr(Attempt);
          Backup := Filename.SetExtension(Suffix + Filename.GetExtension.ToUTF8);
        until not Backup.Exists;
        if not Filename.Rename(Backup) then
        begin
          Backup := nil;
          raise;
        end;
        Log.LogWarn(E.Message + ' Backup: ' + Backup.ToNative, 'TDataBaseSystem.Init');
        OpenScores;
      end;
    end;
  except
    on E: Exception do
    begin
      FreeAndNil(ScoreDB);
      MessageText := Format(Language.Translate('ERROR_SCORE_DB_OPEN'), [Filename.ToUTF8]);
      if Assigned(Backup) then
        MessageText := MessageText + LineEnding + Format(Language.Translate('ERROR_SCORE_DB_BACKUP'), [Backup.ToUTF8]);
      Log.LogCritical(MessageText + LineEnding + E.Message, 'TDataBaseSystem.Init');
    end;
  end;
  if Assigned(Backup) then
    ShowMessage(Format(Language.Translate('ERROR_SCORE_DB_RECOVERED'), [Filename.ToUTF8]) +
      LineEnding + Format(Language.Translate('ERROR_SCORE_DB_BACKUP'), [Backup.ToUTF8]), mtInfo);
end;

procedure TDataBaseSystem.TrimTrailingNullByte(const TableName, ColumnName: string);
begin
  ScoreDB.ExecSQL(
    'UPDATE [' + TableName + '] ' +
    'SET [' + ColumnName + '] = ' +
      'CAST(substr(CAST([' + ColumnName + '] AS BLOB), 1, ' +
        'length(CAST([' + ColumnName + '] AS BLOB)) - 1) AS TEXT) ' +
    'WHERE [' + ColumnName + '] IS NOT NULL ' +
      'AND length(CAST([' + ColumnName + '] AS BLOB)) > 0 ' +
      'AND substr(CAST([' + ColumnName + '] AS BLOB), ' +
        'length(CAST([' + ColumnName + '] AS BLOB)), 1) = x''00'';');
end;

procedure TDataBaseSystem.MigrateTextColumns;
begin
  Log.LogInfo('Removing trailing NUL bytes from text columns', 'TDataBaseSystem.MigrateTextColumns');

  TrimTrailingNullByte(cUS_Scores, 'Player');

  TrimTrailingNullByte(cUS_Songs, 'Artist');
  TrimTrailingNullByte(cUS_Songs, 'Title');
  TrimTrailingNullByte(cUS_Songs, 'LyricSingFillColor');
  TrimTrailingNullByte(cUS_Songs, 'LyricActualFillColor');
  TrimTrailingNullByte(cUS_Songs, 'LyricNextFillColor');
  TrimTrailingNullByte(cUS_Songs, 'LyricSingOutlineColor');
  TrimTrailingNullByte(cUS_Songs, 'LyricActualOutlineColor');
  TrimTrailingNullByte(cUS_Songs, 'LyricNextOutlineColor');

  TrimTrailingNullByte(cUS_Webs, 'Name');

  TrimTrailingNullByte(cUS_Webs_Stats, 'User_Score_0');
  TrimTrailingNullByte(cUS_Webs_Stats, 'User_Score_1');
  TrimTrailingNullByte(cUS_Webs_Stats, 'User_Score_2');

  TrimTrailingNullByte(cUS_Users_Info, 'Username');
  TrimTrailingNullByte(cUS_Users_Info, 'Password');
end;

(**
 * Convert Database from 1.01 to 1.1
 *)
procedure TDataBaseSystem.ConvertFrom101To110();
var
  TableData:      TSQLiteUniTable;
  tempUTF8String: UTF8String;
begin
  if not ScoreDB.ContainsColumn('us_scores_101', 'Date') then
  begin
    Log.LogInfo(
      'Outdated song database found - ' +
      'begin conversion from V1.01 to V1.1', 'TDataBaseSystem.Convert101To110');

    // insert old values into new db-schemes (/tables)
    ScoreDB.ExecSQL(
      'INSERT INTO ' + cUS_Scores +
      ' ([SongID], [Difficulty], [TrackCount], [TrackMask], [Player], [Score], [Date])' +
      ' SELECT SongID, Difficulty, 1, 1, Player, Score, NULL FROM us_scores_101;');
  end else
  begin
    Log.LogInfo(
      'Outdated song database  found - ' +
      'begin conversion from V1.01 Challenge Mod to V1.1', 'TDataBaseSystem.Convert101To110');

    // insert old values into new db-schemes (/tables)
    ScoreDB.ExecSQL(
      'INSERT INTO ' + cUS_Scores +
      ' ([SongID], [Difficulty], [TrackCount], [TrackMask], [Player], [Score], [Date])' +
      ' SELECT SongID, Difficulty, 1, 1, Player, Score, Date FROM us_scores_101;');
  end;

    ScoreDB.ExecSQL(
      'INSERT INTO ' + cUS_Songs +
      ' SELECT  ID, Artist, Title, TimesPlayed, ''NULL'' FROM us_songs_101;');

    // now we have to convert all the texts for unicode support:

    // player names
    TableData := nil;
    try
      TableData := ScoreDB.GetUniTable(
        'SELECT [rowid], [Player] ' +
        'FROM [' + cUS_Scores + '];');

      // Go through all Entrys
      while (not TableData.EOF) do
      begin
        // Convert name into UTF8 and alter all entrys
        DecodeStringUTF8(TableData.FieldByName['Player'], tempUTF8String, encCP1252);
        ScoreDB.ExecSQL(
          'UPDATE [' + cUS_Scores + '] ' +
          'SET [Player] = ? ' +
          'WHERE [rowid] = ? ',
          [tempUTF8String,
          TableData.FieldAsInteger(TableData.FieldIndex['rowid'])]);

        TableData.Next;
      end; // while

    except
      on E: Exception do
        Log.LogError(E.Message, 'TDataBaseSystem.Convert101To110');
    end;

    TableData.Free;

    // song artist and song title
    TableData := nil;
    try
      TableData := ScoreDB.GetUniTable(
        'SELECT [ID], [Artist], [Title] ' +
        'FROM [' + cUS_Songs + '];');

      // Go through all Entrys
      while (not TableData.EOF) do
      begin
        // Convert Artist into UTF8 and alter all entrys
        DecodeStringUTF8(TableData.FieldByName['Artist'], tempUTF8String, encCP1252);
        //Log.LogError(TableData.FieldByName['Artist']+' -> '+tempUTF8String+' (encCP1252)');
        ScoreDB.ExecSQL(
          'UPDATE [' + cUS_Songs + '] ' +
          'SET [Artist] = ? ' +
          'WHERE [ID] = ?',
          [tempUTF8String,
          TableData.FieldAsInteger(TableData.FieldIndex['ID'])]);

        // Convert Title into UTF8 and alter all entrys
        DecodeStringUTF8(TableData.FieldByName['Title'], tempUTF8String, encCP1252);
        ScoreDB.ExecSQL(
          'UPDATE [' + cUS_Songs + '] ' +
          'SET [Title] = ? ' +
          'WHERE [ID] = ? ',
          [tempUTF8String,
          TableData.FieldAsInteger(TableData.FieldIndex['ID'])]);

        TableData.Next;
      end; // while

    except
      on E: Exception do
        Log.LogError(E.Message, 'TDataBaseSystem.Convert101To110');
    end;

    TableData.Free;

    //now drop old tables
    ScoreDB.ExecSQL('DROP TABLE us_scores_101;');
    ScoreDB.ExecSQL('DROP TABLE us_songs_101;');
end;

(**
 * Frees Database
 *)
destructor TDataBaseSystem.Destroy;
begin
  Log.LogInfo('TDataBaseSystem.Free', 'TDataBaseSystem.Destroy');
  ScoreDB.Free;
  inherited;
end;

(**
 * Format a UNIX-Timestamp into DATE (If 0 then '')
 *)
function TDataBaseSystem.FormatDate(time_stamp: integer): UTF8String;
var
  Year, Month, Day: word;
begin
  Result:='';
  try
    if time_stamp<>0 then
    begin
      DecodeDate(UnixToDateTime(time_stamp), Year, Month, Day);
      Result := Format(Language.Translate('STAT_FORMAT_DATE'), [Day, Month, Year]);
    end;
  except
    on E: EConvertError do
    Log.LogError('Error Parsing FormatString "STAT_FORMAT_DATE": ' + E.Message);
  end;
end;


function TDataBaseSystem.GetScoreTrackCount(Song: TSong): integer;
begin
  Result := Length(Song.Tracks);
  // Song selection normally loads only headers, without the note tracks.
  if Result = 0 then
    if Song.isDuet then
      Result := Song.VoiceCount
    else
      Result := 1;
end;

(**
 * Read Scores into SongArray
 *)
// Song selection only needs the first few rows for the current difficulty.
// Keep the full highscore screen's per-player and voice grouping.
function TDataBaseSystem.ReadSongRanking(Song: TSong; Level, Count: integer): TSongRanking;
var
  Rows: TSQLiteUniTable;
  Grouping, Points: string;
  I: integer;
begin
  Result := nil;
  if not Assigned(ScoreDB) or (Count <= 0) then Exit;
  Points := '[Score]';
  Grouping := '';
  if Ini.TopScores = 1 then
  begin
    Points := 'MAX([Score])';
    Grouping := ' GROUP BY [Player], [TrackMask]';
  end;
  try
    Rows := ScoreDB.GetUniTable(
      'SELECT [Player], ' + Points + ' AS [Points] FROM [' + cUS_Scores + '] ' +
      'WHERE [SongID] = (SELECT [ID] FROM [' + cUS_Songs + '] ' +
      'WHERE [Artist] = ? AND [Title] = ? LIMIT 1) ' +
      'AND [Difficulty] = ? AND [TrackCount] = ?' + Grouping +
      ' ORDER BY [Points] DESC, [TrackMask] ASC, rowid ASC LIMIT ?',
      [Song.Artist, Song.Title, Level, GetScoreTrackCount(Song), Count]);
    try
      while not Rows.EOF do
      begin
        I := Length(Result);
        SetLength(Result, I+1);
        Result[I].Name := Rows.FieldByName['Player'];
        Result[I].Score := Rows.FieldAsInteger(Rows.FieldIndex['Points']);
        Rows.Next;
      end;
    finally
      Rows.Free;
    end;
  except
    on E: Exception do
    begin
      Result := nil;
      Log.LogError(E.Message, 'TDataBaseSystem.ReadSongRanking');
    end;
  end;
end;

procedure TDataBaseSystem.ReadScore(Song: TSong; Count: integer);
var
  TableData:  TSQLiteUniTable;
  Difficulty: integer;
  TrackCount, TrackMask: integer;
  I: integer;
  PlayerListed: boolean;
begin
  if not Assigned(ScoreDB) then
    Exit;

  TableData := nil;
  try
    // Search Song in DB
    TableData := ScoreDB.GetUniTable(
      'SELECT [Difficulty], [TrackCount], [TrackMask], [Player], [Score], [Date] FROM [' + cUS_Scores + '] ' +
      'WHERE [SongID] = (' +
        'SELECT [ID] FROM [' + cUS_Songs + '] ' +
        'WHERE [Artist] = ? AND [Title] = ? ' +
        'LIMIT 1) ' +
      'ORDER BY [Score] DESC, [TrackMask] ASC;', //no LIMIT! see filter below!
      [Song.Artist, Song.Title]);

    // Empty Old Scores
    SetLength(Song.Score[0], 0); //easy
    SetLength(Song.Score[1], 0); //medium
    SetLength(Song.Score[2], 0); //hard

    // Go through all Entrys
    while (not TableData.EOF) do
    begin
      // Add one Entry to Array
      Difficulty := TableData.FieldAsInteger(TableData.FieldIndex['Difficulty']);
      TrackCount := TableData.FieldAsInteger(TableData.FieldIndex['TrackCount']);
      TrackMask := TableData.FieldAsInteger(TableData.FieldIndex['TrackMask']);
      if ((Difficulty >= 0) and (Difficulty <= 2)) and
         (TrackCount = GetScoreTrackCount(Song)) and
         (Length(Song.Score[Difficulty]) < Count) then
      begin
        //filter player
        PlayerListed:=false;
        if (Ini.TopScores = 1) then
        begin
          if (Length(Song.Score[Difficulty])>0) then
          begin
            for I := 0 to High(Song.Score[Difficulty]) do
            begin
              if (Song.Score[Difficulty, I].Name = TableData.FieldByName['Player']) and
                  (Song.Score[Difficulty, I].TrackMask = TrackMask) then
              begin
                PlayerListed:=true;
                break;
              end;
            end;
          end;
        end;

        if not PlayerListed then
        begin
          SetLength(Song.Score[Difficulty], Length(Song.Score[Difficulty]) + 1);

          Song.Score[Difficulty, High(Song.Score[Difficulty])].Name  :=
            TableData.FieldByName['Player'];
          Song.Score[Difficulty, High(Song.Score[Difficulty])].TrackCount := TrackCount;
          Song.Score[Difficulty, High(Song.Score[Difficulty])].TrackMask := TrackMask;
          Song.Score[Difficulty, High(Song.Score[Difficulty])].Score :=
            TableData.FieldAsInteger(TableData.FieldIndex['Score']);
          Song.Score[Difficulty, High(Song.Score[Difficulty])].Date :=
            FormatDate(TableData.FieldAsInteger(TableData.FieldIndex['Date']));
        end;
      end;

      TableData.Next;
    end; // while

  except
    for Difficulty := 0 to 2 do
    begin
      SetLength(Song.Score[Difficulty], 1);
      Song.Score[Difficulty, 1].Name := 'Error Reading ScoreDB';
    end;
  end;

  TableData.Free;
end;

(**
 * Adds one new score to DB
 *)
// Allow a free skip only when the lookup succeeded for known singers.
function TDataBaseSystem.HasNoSoloScore(Song: TSong; const Singers: array of UTF8String): boolean;
var
  Rows: TSQLiteUniTable;
  Player: UnicodeString;
  Singer: UTF8String;
begin
  Result := false;
  if not Assigned(ScoreDB) or not Assigned(Song) or (Length(Singers) = 0) then Exit;
  for Singer in Singers do
    if Trim(Singer) = '' then Exit;
  try
    Rows := ScoreDB.GetUniTable(
      'SELECT DISTINCT sc.[Player] FROM [' + cUS_Scores + '] sc ' +
      'JOIN [' + cUS_Songs + '] s ON s.[ID] = sc.[SongID] ' +
      'WHERE s.[Artist] = ? AND s.[Title] = ? AND sc.[TrackMask] > 0 ' +
      'AND (sc.[TrackMask] & (sc.[TrackMask] - 1)) = 0',
      [Song.Artist, Song.Title]);
    try
      while not Rows.EOF do
      begin
        Player := UTF8Decode(Trim(Rows.FieldByName['Player']));
        for Singer in Singers do
          if WideCompareText(Player, UTF8Decode(Trim(Singer))) = 0 then Exit;
        Rows.Next;
      end;
      Result := true;
    finally
      Rows.Free;
    end;
  except on E: Exception do
    Log.LogError(E.Message, 'TDataBaseSystem.HasNoSoloScore');
  end;
end;

(**
 * Names that have scores, the most frequent singers first.
 *)
function TDataBaseSystem.ReadProfile(const Name: UTF8String; var Avatar: UTF8String;
  var Color, Level: integer): boolean;
var Rows: TSQLiteUniTable;
begin
  Result := false;
  if (Trim(Name) = '') or not Assigned(ScoreDB) then Exit;
  try
    if not ScoreDB.TableExists('us_player_profiles') then Exit;
    Rows := ScoreDB.GetUniTable('SELECT Attribute, Value FROM us_player_profiles WHERE Name = ?',
      [UTF8LowerCase(Trim(Name))]);
    try
      while not Rows.EOF do
      begin
        if Rows.Fields[0] = 'avatar' then Avatar := Rows.Fields[1]
        else if Rows.Fields[0] = 'color' then Color := StrToIntDef(Rows.Fields[1], 0)
        else if Rows.Fields[0] = 'level' then Level := StrToIntDef(Rows.Fields[1], -1);
        Result := true;
        Rows.Next;
      end;
    finally
      Rows.Free;
    end;
  except on E: Exception do
    Log.LogError(E.Message, 'ReadProfile');
  end;
end;

procedure TDataBaseSystem.WriteProfile(const Name, Avatar: UTF8String; Color, Level: integer;
  SaveAvatar, SaveColor, SaveLevel: boolean);
  procedure Store(const Attribute, Value: UTF8String);
  begin
    ScoreDB.ExecSQL('INSERT OR REPLACE INTO us_player_profiles (Name, Attribute, Value) VALUES (?, ?, ?)',
      [UTF8LowerCase(Trim(Name)), Attribute, Value]);
  end;
begin
  if not (SaveAvatar or SaveColor or SaveLevel) or not Assigned(ScoreDB) or
    (Trim(Name) = '') then Exit;
  try
    ScoreDB.ExecSQL('CREATE TABLE IF NOT EXISTS us_player_profiles (' +
      'Name TEXT NOT NULL, Attribute TEXT NOT NULL, Value TEXT NOT NULL, PRIMARY KEY(Name, Attribute))');
    if SaveAvatar then Store('avatar', Avatar);
    if SaveColor then Store('color', IntToStr(Color));
    if SaveLevel then Store('level', IntToStr(Level));
  except on E: Exception do
    Log.LogError(E.Message, 'WriteProfile');
  end;
end;

function TDataBaseSystem.GetPlayerNames: TPlayerNameList;
var
  TableData: TSQLiteUniTable;
begin
  SetLength(Result, 0);
  if not Assigned(ScoreDB) then
    Exit;

  TableData := nil;
  try
    TableData := ScoreDB.GetUniTable(
      'SELECT [Player] FROM [' + cUS_Scores + '] ' +
      // A single set bit represents one singer, including a solo part of a duet.
      'WHERE [TrackMask] > 0 AND ([TrackMask] & ([TrackMask] - 1)) = 0 ' +
      'GROUP BY [Player] ORDER BY COUNT(*) DESC, [Player] LIMIT 256;');
    while not TableData.EOF do
    begin
      SetLength(Result, Length(Result) + 1);
      Result[High(Result)] := TableData.FieldByName['Player'];
      TableData.Next;
    end;
  except on E: Exception do
    Log.LogError(E.Message, 'TDataBaseSystem.GetPlayerNames');
  end;
  TableData.Free;
end;

procedure TDataBaseSystem.AddScore(Song: TSong; Level, TrackCount, TrackMask: integer; const Name: UTF8String; Score: integer);
var
  ID:        integer;
  TableData: TSQLiteTable;
begin
  if not Assigned(ScoreDB) then
    Exit;

  // Prevent 0 scores from being added. Callers are expected to filter these.
  //if (Score <= 0) then
  //  Exit;

  TableData := nil;

  try

    ID := ScoreDB.GetTableValue(
        'SELECT [ID] FROM [' + cUS_Songs + '] ' +
        'WHERE [Artist] = ? AND [Title] = ?',
        [Song.Artist, Song.Title]);
    if (ID = 0) then
    begin
      // Create song if it does not exist
      ScoreDB.ExecSQL(
          'INSERT INTO [' + cUS_Songs + '] ' +
          '([ID], [Artist], [Title], [TimesPlayed]) VALUES ' +
          '(NULL, ?, ?, 0);',
          [Song.Artist, Song.Title]);
      // Get song-ID
      ID := ScoreDB.GetLastInsertRowID();
    end;
    // Create new entry
    ScoreDB.ExecSQL(
      'INSERT INTO [' + cUS_Scores + '] ' +
      '([SongID], [Difficulty], [TrackCount], [TrackMask], [Player], [Score], [Date]) VALUES ' +
      '(?, ?, ?, ?, ?, ?, ?);',
      [ID, Level, TrackCount, TrackMask, Name, Score, DateTimeToUnix(Now())]);

  except on E: Exception do
    Log.LogError(E.Message, 'TDataBaseSystem.AddScore');
  end;

  TableData.Free;
end;

(** Increments the played count for an existing song. *)
procedure TDataBaseSystem.WriteScore(Song: TSong);
begin
  if not Assigned(ScoreDB) then
    Exit;

  try
    // Increase TimesPlayed
    ScoreDB.ExecSQL(
        'UPDATE [' + cUS_Songs + '] ' +
        'SET [TimesPlayed] = [TimesPlayed] + 1 ' +
        'WHERE [Title] = ? AND [Artist] = ?;',
        [Song.Title, Song.Artist]);
  except on E: Exception do
    Log.LogError(E.Message, 'TDataBaseSystem.WriteScore');
  end;
end;


(*
 * Add Website
 *)
procedure TDataBaseSystem.AddWebsite;
var
  I, WebID: Integer;
begin

  if not Assigned(ScoreDB) then
    Exit;

  try

    for I := 0 to High(DLLMan.Websites) do
    begin

      // load functions
      DLLMan.LoadWebsite(I);

      WebID := ScoreDB.GetTableValue(
               'SELECT [ID] FROM [' + cUS_Webs + '] ' +
               'WHERE [Name] = ? ',
               [UTF8Encode(DLLMan.Websites[I].Name)]);

      if (WebID = 0) then
      begin
        // Create website if it does not exist
        ScoreDB.ExecSQL(
          'INSERT INTO [' + cUS_Webs + '] ' +
          '([ID], [Name]) VALUES ' +
          '(NULL, ?);',
          [UTF8Encode(DLLMan.Websites[I].Name)]);
          DLLMan.Websites[I].ID := ScoreDB.GetLastInsertRowID();
      end
      else
        DLLMan.Websites[I].ID := WebID;
    end;

  except on E: Exception do
    Log.LogError(E.Message, 'TDataBaseSystem.AddWebsite');
  end;

end;

(**
 * Read Users Info to Array
 *)
procedure TDataBaseSystem.ReadUsers;
var
  TableData_Web, TableData_User: TSQLiteUniTable;
  I, WebID: Integer;
  Website: UTF8String;
begin

  if not Assigned(ScoreDB) then
    Exit;

  NetworkUser := nil;

  SetLength(NetworkUser, Length(DLLMan.Websites));
  for I := 0 to High(DLLMan.Websites) do
  begin
    Website := DLLMan.Websites[I].Name;
    NetworkUser[I].Website := UTF8Encode(Website);
  end;

  TableData_Web := nil;
  TableData_User := nil;

  try

    // Search User's in DB
    TableData_User := ScoreDB.GetUniTable('SELECT * FROM ['+cUS_Users_Info+'] ORDER BY [Username]');

    // Go through all Entrys
    while (not TableData_User.EOF) do
    begin

      // Add one Entry to Array of WebSite->UserList
      for I:=0 to High(NetworkUser) do
      begin
        WebID := ScoreDB.GetTableValue(
                 'SELECT [ID] FROM [' + cUS_Webs + '] ' +
                 'WHERE [Name] = ? ',
                 [NetworkUser[I].Website]);

        if (WebID = StrToInt(TableData_User.Fields[0])) then
        begin
          SetLength(NetworkUser[I].UserList, Length(NetworkUser[I].UserList) + 1);
          NetworkUser[I].UserList[High(NetworkUser[I].UserList)].Username := TableData_User.Fields[1];
          NetworkUser[I].UserList[High(NetworkUser[I].UserList)].Password := TableData_User.Fields[2];
          NetworkUser[I].UserList[High(NetworkUser[I].UserList)].SendSavePlayer := StrToInt(TableData_User.Fields[3]);
          NetworkUser[I].UserList[High(NetworkUser[I].UserList)].AutoMode := StrToInt(TableData_User.Fields[4]);
          NetworkUser[I].UserList[High(NetworkUser[I].UserList)].AutoPlayer := StrToInt(TableData_User.Fields[5]);
          NetworkUser[I].UserList[High(NetworkUser[I].UserList)].AutoScoreEasy := StrToInt(TableData_User.Fields[6]);
          NetworkUser[I].UserList[High(NetworkUser[I].UserList)].AutoScoreMedium := StrToInt(TableData_User.Fields[7]);
          NetworkUser[I].UserList[High(NetworkUser[I].UserList)].AutoScoreHard := StrToInt(TableData_User.Fields[8]);
        end;
      end;
      TableData_User.Next;
    end; // while

  except on E: Exception do
    Log.LogError(E.Message, 'TDataBaseSystem.ReadUser');
  end;

  TableData_User.Free;
  TableData_Web.Free;

end;

(**
 * Save User to DB
 *)
procedure TDataBaseSystem.NewUser(Website: UTF8String; Username, Password: UTF8String);
var
  WebID: integer;
begin

  if not Assigned(ScoreDB) then
    Exit;


  try
    WebID := ScoreDB.GetTableValue(
        'SELECT [ID] FROM [' + cUS_Webs + '] ' +
        'WHERE [Name] = ? ',
        [Website]);

    // Insert New entry's
    ScoreDB.ExecSQL('INSERT INTO [' + cUS_Users_Info + ']('+
    '[WebID],[Username],[Password],[SendSavePlayer],[AutoMode],[AutoPlayer],[AutoScoreEasy],[AutoScoreMedium],[AutoScoreHard])' +
    'VALUES (?,?,?,?,?,?,?,?,?)',
    [WebID, Username, Password, 0, 0, 0, 0, 0, 0]);

  except on E: Exception do
    Log.LogError(E.Message, 'TDataBaseSystem.NewUser');
  end;

end;

(**
 * Save Users Info to DB
 *)
procedure TDataBaseSystem.UpdateUsers;
var
  I, J, WebID: Integer;
begin

  if not Assigned(ScoreDB) then
    Exit;

  try
  begin
    for I:=0 to High(NetworkUser) do
    begin
      for J:=0 to High(NetworkUser[I].UserList) do
      begin
        if (NetworkUser[I].UserList[J].Save = true) then
        begin
          WebID := ScoreDB.GetTableValue(
          'SELECT [ID] FROM [' + cUS_Webs + '] ' +
          'WHERE [Name] = ? ',
          [NetworkUser[I].Website]);

          // Update entry's
          ScoreDB.ExecSQL(
          'UPDATE [' + cUS_Users_Info + '] ' +
          'SET [SendSavePlayer]=' + IntToStr(NetworkUser[I].UserList[J].SendSavePlayer) +
          ', [AutoMode]=' + IntToStr(NetworkUser[I].UserList[J].AutoMode) +
          ', [AutoPlayer]=' + IntToStr(NetworkUser[I].UserList[J].AutoPlayer) +
          ', [AutoScoreEasy]=' + IntToStr(NetworkUser[I].UserList[J].AutoScoreEasy) +
          ', [AutoScoreMedium]=' + IntToStr(NetworkUser[I].UserList[J].AutoScoreMedium) +
          ', [AutoScoreHard]=' +  IntToStr(NetworkUser[I].UserList[J].AutoScoreHard) +
          ' WHERE [WebID] = ? AND [Username] = ? ; ',
          [WebID, NetworkUser[I].UserList[J].Username]);
        end;
      end;
    end;
  end;
  except on E: Exception do
    Log.LogError(E.Message, 'TDataBaseSystem.UpdateUser');
  end;

end;

(**
 * Delete User Info on DB
 *)
procedure TDataBaseSystem.DeleteUser(Website: UTF8String; Username: UTF8String);
var
  WebID: integer;
begin
  if not Assigned(ScoreDB) then
    Exit;

  try
    WebID := ScoreDB.GetTableValue(
             'SELECT [ID] FROM [' + cUS_Webs + '] ' +
             'WHERE [Name] = ? ',
             [Website]);

    ScoreDB.ExecSQL('DELETE FROM [' + cUS_Users_Info + '] ' +
        'WHERE [WebID] = ? AND [Username] = ?;',
        [WebID, Username]);

  except on E: Exception do
    Log.LogError(E.Message, 'TDataBaseSystem.DeleteUser');
  end;

end;

(**
 * Adds songs to DB
 *)
procedure TDataBaseSystem.AddSong(Song: TSong);
var
  ID:        integer;
  TableData: TSQLiteTable;
begin

  if not Assigned(ScoreDB) then
    Exit;

  TableData := nil;

  if (Song.Artist <> '') and (Song.Title <> '') then
  begin
  try
    ID := ScoreDB.GetTableValue(
        'SELECT [ID] FROM ['+cUS_Songs+'] ' +
        'WHERE [Artist] = ? AND [Title] = ?',
        [Song.Artist, Song.Title]);

    if (ID = 0) then
    begin
      // Create song if it does not exist
      ScoreDB.ExecSQL(
          'INSERT INTO ['+cUS_Songs+'] ' +
          '([Artist], [Title], [TimesPlayed]) VALUES ' +
          '(?, ?, 0);',
          [Song.Artist, Song.Title]);
    end;

  except on E: Exception do
    Log.LogError(E.Message, 'TDataBaseSystem.AddSong');
  end;
  end;

  TableData.Free;
end;

(**
 * Add Max_Score to Song
 *)
procedure TDataBaseSystem.AddMax_Score (Song: TSong; WebID: integer; Receive_Max_Score: integer; Level: integer);
var
  Max_Score, ID, Count: integer;
  TableData: TSQLiteTable;
begin

  if not Assigned(ScoreDB) then
    Exit;

  TableData := nil;

  try

    ID := ScoreDB.GetTableValue(
        'SELECT [ID] FROM ['+cUS_Songs+'] ' +
        'WHERE [Artist] = ? AND [Title] = ?',
        [Song.Artist, Song.Title]);

    Count := ScoreDB.GetTableValue(
        'SELECT COUNT(*) FROM [' + cUS_Webs_Stats + '] ' +
        'WHERE [WebID] = ? AND [SongID] = ?',
        [WebID, ID]);

    if (Count = 0) then
    begin
      // Insert Max Score
      ScoreDB.ExecSQL(
         'INSERT INTO ['+cUS_Webs_Stats+'] ' +
         '([WebID], [SongID], [Max_Score_' + IntToStr(Level) + ']) VALUES(?,?,?);',
         [WebID, ID, Receive_Max_Score]);
    end
    else
    begin

      Max_Score := ScoreDB.GetTableValue(
        'SELECT [Max_Score_' + IntToStr(Level) + '] FROM [' + cUS_Webs_Stats + '] ' +
        'WHERE [WebID] = ? AND [SongID] = ?',
        [WebID, ID]);

      if (Max_Score <> Receive_Max_Score) then
      begin
        // Update Max Score
        ScoreDB.ExecSQL(
            'UPDATE ['+cUS_Webs_Stats+'] ' +
            'SET [Max_Score_' + IntToStr(Level) + '] = ' + IntToStr(Receive_Max_Score) +
            ' WHERE [WebID] = ? AND [SongID] = ?;',
            [WebID, ID]);
      end;
    end;

  except on E: Exception do
    Log.LogError(E.Message, 'TDataBaseSystem.AddMax_Score');
  end;

  TableData.Free;

end;

(**
 * Add Media_Score to Song
 *)
procedure TDataBaseSystem.AddMedia_Score (Song: TSong; WebID: integer; Receive_Media_Score: integer; Level: integer);
var
  Media_Score, ID: integer;
  TableData: TSQLiteTable;
begin

  if not Assigned(ScoreDB) then
    Exit;

  TableData := nil;

  try

    ID := ScoreDB.GetTableValue(
        'SELECT [ID] FROM ['+cUS_Songs+'] ' +
        'WHERE [Artist] = ? AND [Title] = ?',
        [Song.Artist, Song.Title]);

    Media_Score := ScoreDB.GetTableValue(
        'SELECT [Media_Score_' + IntToStr(Level) + '] FROM [' + cUS_Webs_Stats + '] ' +
        'WHERE [WebID] = ? AND [SongID] = ?',
        [WebID, ID]);

    if (Media_Score <> Receive_Media_Score) then
    begin
      // Update Max Score
      ScoreDB.ExecSQL(
          'UPDATE ['+cUS_Webs_Stats+'] ' +
          'SET [Media_Score_' + IntToStr(Level) + '] = ' + IntToStr(Receive_Media_Score) +
          ' WHERE [WebID] = ? AND [SongID] = ?;',
          [WebID, ID]);
    end;

  except on E: Exception do
    Log.LogError(E.Message, 'TDataBaseSystem.AddMedia_Score');
  end;

  TableData.Free;

end;


(**
 * Add User to Song
 *)
procedure TDataBaseSystem.AddUser_Score (Song: TSong; WebID: integer; Receive_User_Score: string; Level: integer);
var
  User_Score: string;
  ID: integer;
  TableData: TSQLiteTable;
begin

  if not Assigned(ScoreDB) then
    Exit;

  TableData := nil;

  try

    ID := ScoreDB.GetTableValue(
        'SELECT [ID] FROM ['+cUS_Songs+'] ' +
        'WHERE [Artist] = ? AND [Title] = ?',
        [Song.Artist, Song.Title]);

    User_Score := ScoreDB.GetTableString(
        'SELECT [User_Score_' + IntToStr(Level) + '] FROM [' + cUS_Webs_Stats + '] ' +
        'WHERE [WebID] = ? AND [SongID] = ?',
        [WebID, ID]);

    if (User_Score <> Receive_User_Score) then
    begin
      // Update User Score
      ScoreDB.ExecSQL(
          'UPDATE ['+cUS_Webs_Stats+'] ' +
          'SET [User_Score_' + IntToStr(Level) + '] = ? ' +
          ' WHERE [WebID] = ? AND [SongID] = ?;',
          [UTF8Encode(Receive_User_Score), WebID, ID]);
    end;

  except on E: Exception do
    Log.LogError(E.Message, 'TDataBaseSystem.AddUser_Score');
  end;

  TableData.Free;

end;

(**
 * Read Max_Score
 *)
function TDataBaseSystem.ReadMax_Score(Artist, Title: UTF8String; WebID, Level: integer): integer;
var
  Max_Score, SongID: integer;
  TableData: TSQLiteTable;
begin

  Max_Score := 0;

  if not Assigned(ScoreDB) then
    Exit;

  TableData := nil;

  try
    SongID := ScoreDB.GetTableValue(
        'SELECT [ID] FROM ['+cUS_Songs+'] ' +
        'WHERE [Artist] = ? AND [Title] = ?',
        [Artist, Title]);

    Max_Score := ScoreDB.GetTableValue(
        'SELECT [Max_Score_' + IntToStr(Level) + '] FROM ['+cUS_Webs_Stats+'] ' +
        'WHERE [WebID] = ? AND [SongID] = ?',
        [WebID, SongID]);

  except on E: Exception do
    Log.LogError(E.Message, 'TDataBaseSystem.ReadMax_Score');
  end;

  TableData.Free;

  result := Max_Score;

end;

(**
 * Read Media_Score
 *)
function TDataBaseSystem.ReadMedia_Score(Artist, Title: UTF8String; WebID, Level: integer): integer;
var
  Media_Score, SongID: integer;
  TableData: TSQLiteTable;
begin
  Media_Score := 0;

  if not Assigned(ScoreDB) then
    Exit;

  TableData := nil;

  try
    SongID := ScoreDB.GetTableValue(
        'SELECT [ID] FROM ['+cUS_Songs+'] ' +
        'WHERE [Artist] = ? AND [Title] = ?',
        [Artist, Title]);

    Media_Score := ScoreDB.GetTableValue(
        'SELECT [Media_Score_' + IntToStr(Level) + '] FROM ['+cUS_Webs_Stats+'] ' +
        'WHERE [WebID] = ? AND [SongID] = ?',
        [WebID, SongID]);

  except on E: Exception do
    Log.LogError(E.Message, 'TDataBaseSystem.ReadMedia_Score');
  end;

  TableData.Free;

  Result := Media_Score;

end;

(**
 * Read User_Score
 *)
function TDataBaseSystem.ReadUser_Score(Artist, Title: UTF8String; WebID, Level: integer): string;
var
  User_Score: string;
  SongID: integer;
  TableData: TSQLiteTable;
begin

  if not Assigned(ScoreDB) then
    Exit;

  TableData := nil;

  try
    SongID := ScoreDB.GetTableValue(
        'SELECT [ID] FROM ['+cUS_Songs+'] ' +
        'WHERE [Artist] = ? AND [Title] = ?',
        [Artist, Title]);

    User_Score := ScoreDB.GetTableString(
        'SELECT [User_Score_' + IntToStr(Level) + '] FROM ['+cUS_Webs_Stats+'] ' +
        'WHERE [WebID] = ? AND [SongID] = ?',
        [WebID, SongID]);

  except on E: Exception do
    Log.LogError(E.Message, 'TDataBaseSystem.ReadUser_Score');
  end;

  TableData.Free;

  Result := UTF8Decode(User_Score);

end;


(**
 * Read Max_Score Local
 *)
function TDataBaseSystem.ReadMax_ScoreLocal(Song: TSong; Level: integer): integer;
var
  Max_Score, ID: integer;
  TableData: TSQLiteTable;
begin

  Max_Score := 0;

  if not Assigned(ScoreDB) then
    Exit;

  TableData := nil;

  try

    ID := ScoreDB.GetTableValue(
          'SELECT [ID] FROM ['+cUS_Songs+'] ' +
          'WHERE [Artist] = ? AND [Title] = ?',
          [Song.Artist, Song.Title]);

    Max_Score := ScoreDB.GetTableValue(
        'SELECT MAX([Score]) FROM ['+cUS_Scores+'] ' +
        'WHERE [SongID] = ? AND [Difficulty] = ? AND [TrackCount] = ?',
        [ID, Level, GetScoreTrackCount(Song)]);

  except on E: Exception do
    Log.LogError(E.Message, 'TDataBaseSystem.ReadMax_ScoreLocal');
 end;

  TableData.Free;

  Result := Max_Score;

end;

(**
 * Read Media_Score
 *)
function TDataBaseSystem.ReadMedia_ScoreLocal(Song: TSong; Level: integer): integer;
var
  Media_Score, ID: integer;
  TableData: TSQLiteTable;
begin

  Media_Score := 0;

  if not Assigned(ScoreDB) then
    Exit;

  TableData := nil;

  try
    ID := ScoreDB.GetTableValue(
          'SELECT [ID] FROM ['+cUS_Songs+'] ' +
          'WHERE [Artist] = ? AND [Title] = ?',
          [Song.Artist, Song.Title]);

    Media_Score := ScoreDB.GetTableValue(
        'SELECT AVG([Score]) FROM ['+cUS_Scores+'] ' +
        'WHERE [SongID] = ? AND [Difficulty] = ? AND [TrackCount] = ?',
        [ID, Level, GetScoreTrackCount(Song)]);

  except on E: Exception do
    Log.LogError(E.Message, 'TDataBaseSystem.ReadMedia_ScoreLocal');
  end;

  TableData.Free;

  result := Media_Score;

end;

(**
 * Read User_Score
 *)
function TDataBaseSystem.ReadUser_ScoreLocal(Song: TSong; Level: integer): string;
var
  User_Score: string;
  ID: integer;
  TableData: TSQLiteTable;
begin

  if not Assigned(ScoreDB) then
    Exit;

  TableData := nil;

  try
    ID := ScoreDB.GetTableValue(
          'SELECT [ID] FROM ['+cUS_Songs+'] ' +
          'WHERE [Artist] = ? AND [Title] = ?',
          [Song.Artist, Song.Title]);

    User_Score := ScoreDB.GetTableString(
                 'SELECT [Player] FROM ['+cUS_Scores+'] ' +
                 'WHERE [SongID] = ? AND [Difficulty] = ? AND [TrackCount] = ? ' +
                 'ORDER BY [Score] DESC LIMIT 1',
                 [ID, Level, GetScoreTrackCount(Song)]);

  except on E: Exception do
    Log.LogError(E.Message, 'TDataBaseSystem.ReadUser_Score');
  end;

  TableData.Free;

  Result := User_Score;

end;

(**
 * Delete Score (Maybe song not exist anymore (or update))
 *)
function TDataBaseSystem.Delete_Score(Song: TSong; WebID: integer): integer;
var
  Score: byte;
  ID: integer;
  TableData: TSQLiteTable;
begin

  Score := 0;

  if not Assigned(ScoreDB) then
    Exit;

  TableData := nil;

  try

    ID := ScoreDB.GetTableValue(
        'SELECT [ID] FROM ['+cUS_Songs+'] ' +
        'WHERE [Artist] = ? AND [Title] = ?',
        [Song.Artist, Song.Title]);

    Score := ScoreDB.GetTableValue(
        'SELECT COUNT(*) FROM [' + cUS_Webs_Stats + '] ' +
        'WHERE [WebID] = ? AND [SongID] = ?',
        [WebID, ID]);

    if (Score <> 0) then
    begin
      // Delete Score
      ScoreDB.ExecSQL(
          'DELETE FROM ['+cUS_Webs_Stats+'] ' +
          ' WHERE [WebID] = ? AND [SongID] = ?;',
          [WebID, ID]);
    end;

  except on E: Exception do
    Log.LogError(E.Message, 'TDataBaseSystem.Delete_Score');
  end;

  TableData.Free;

  Result := Score;
end;

(**
 * Gets the median number of scores per singer.
 *)
function TDataBaseSystem.GetBestSingerMedianScoreCount(SinceDate: TDateTime): integer;
var
  Counts: array of integer;
  Query: string;
  TableData: TSQLiteUniTable;
begin
  Result := 0;
  SetLength(Counts, 0);

  if not Assigned(ScoreDB) then
    Exit;

  Query := 'SELECT COUNT(*) AS [Count] FROM ' + StatScoreSource(SinceDate) + ' ' +
           'GROUP BY [Player] ORDER BY [Count];';

  try
    TableData := ScoreDB.GetUniTable(Query);
  except
    on E: Exception do
    begin
      Log.LogError(E.Message, 'TDataBaseSystem.GetBestSingerMedianScoreCount');
      Exit;
    end;
  end;

  while not TableData.EOF do
  begin
    SetLength(Counts, Length(Counts) + 1);
    Counts[High(Counts)] := TableData.FieldAsInteger(0);
    TableData.Next;
  end;

  TableData.Free;

  if Length(Counts) > 0 then
    Result := (Counts[(Length(Counts) - 1) div 2] +
        Counts[Length(Counts) div 2] + 1) div 2;
end;

function TDataBaseSystem.StatScoreSource(SinceDate: TDateTime): string;
begin
  Result := '[' + cUS_Scores + ']';
  if SinceDate > 0 then
    Result := '(SELECT * FROM ' + Result + ' WHERE [Date] >= ' +
        IntToStr(DateTimeToUnix(SinceDate)) + ')';
end;

function TDataBaseSystem.StatQuery(Typ: TStatType; Filters: TStatFilters;
    SinceDate: TDateTime): string;
var
  ScoreSource, SongJoin, SongCount, ArtistCount: string;
  MedianScoreCount: integer;
begin
  ScoreSource := StatScoreSource(SinceDate);
  SongJoin := 'LEFT JOIN ';
  SongCount := 's.[TimesPlayed]';
  ArtistCount := 'SUM(s.[TimesPlayed])';
  if SinceDate > 0 then
  begin
    SongJoin := 'INNER JOIN ';
    SongCount := 'COUNT(sc.[Score])';
    ArtistCount := 'SUM(sub.[ScoreCount])';
  end;

  case Typ of
    stBestScores:
      Result := 'SELECT [Player], [Difficulty], [Score], [Artist], [Title], [Date] FROM ' +
          ScoreSource + ' INNER JOIN [' + cUS_Songs + '] ON ([SongID] = [ID])';
    stBestSingers:
      begin
        Result := 'SELECT [Player], ROUND(AVG([Score])), COUNT(*) FROM ' +
            ScoreSource + ' GROUP BY [Player]';
        if sfMinMedianScoreCount in Filters then
        begin
          MedianScoreCount := GetBestSingerMedianScoreCount(SinceDate);
          if MedianScoreCount > 0 then
            Result := Result + ' HAVING COUNT(*) >= ' + IntToStr(MedianScoreCount);
        end;
      end;
    stMostSungSong:
      Result := 'SELECT s.[Artist], s.[Title], ' + SongCount + ', ROUND(AVG(sc.[Score])) ' +
          'FROM [' + cUS_Songs + '] s ' + SongJoin + ScoreSource +
          ' sc ON sc.[SongID] = s.[ID] GROUP BY s.[ID], s.[Artist], s.[Title], s.[TimesPlayed]';
    stMostPopBand:
      Result := 'SELECT s.[Artist], ' + ArtistCount + ', ' +
          'ROUND(SUM(sub.[ScoreTotal]) * 1.0 / NULLIF(SUM(sub.[ScoreCount]), 0)) ' +
          'FROM [' + cUS_Songs + '] s ' + SongJoin +
          '(SELECT [SongID], SUM([Score]) AS [ScoreTotal], COUNT(*) AS [ScoreCount] FROM ' +
          ScoreSource + ' GROUP BY [SongID]) sub ON sub.[SongID] = s.[ID] GROUP BY s.[Artist]';
  end;
end;

{ Free the returned result list with FreeStats after use. }
function TDataBaseSystem.GetStats(Typ: TStatType; Count: integer; Page: cardinal;
    Filters: TStatFilters; SinceDate: TDateTime): TList;
const
  SortColumn: array[TStatType] of integer = (3, 2, 3, 2);
var
  Query: string;
  TableData: TSQLiteUniTable;
  Stat: TStatResult;
begin
  Result := nil;
  if not Assigned(ScoreDB) then
    Exit;

  Query := StatQuery(Typ, Filters, SinceDate) + ' ORDER BY ';
  if Typ = stBestSingers then
    Query := Query + 'AVG([Score])'
  else
    Query := Query + IntToStr(SortColumn[Typ]);
  Query := Query + ' DESC, 1 COLLATE BINARY ASC';
  Query := Query + ' LIMIT ' + IntToStr(Count) + ' OFFSET ' + IntToStr(Int64(Count) * Page);

  // Execute query
  try
    TableData := ScoreDB.GetUniTable(Query);
  except
    on E: Exception do
    begin
      Log.LogError(E.Message, 'TDataBaseSystem.GetStats');
      Exit;
    end;
  end;

  Result := TList.Create;
  Stat := nil;

  // Copy result to stats array
  while not TableData.EOF do
  begin
    case Typ of
      stBestScores: begin
        Stat := TStatResultBestScores.Create;
        with TStatResultBestScores(Stat) do
        begin
          Singer := TableData.Fields[0];
          Difficulty := TableData.FieldAsInteger(1);
          Score := TableData.FieldAsInteger(2);
          SongArtist := TableData.Fields[3];
          SongTitle := TableData.Fields[4];
          Date := FormatDate(TableData.FieldAsInteger(5));
        end;
      end;
      stBestSingers: begin
        Stat := TStatResultBestSingers.Create;
        with TStatResultBestSingers(Stat) do
        begin
          Player := TableData.Fields[0];
          AverageScore := TableData.FieldAsInteger(1);
          Count := TableData.FieldAsInteger(2);
        end;
      end;
      stMostSungSong: begin
        Stat := TStatResultMostSungSong.Create;
        with TStatResultMostSungSong(Stat) do
        begin
          Artist := TableData.Fields[0];
          Title  := TableData.Fields[1];
          TimesSung  := TableData.FieldAsInteger(2);
          AverageScore := TableData.FieldAsInteger(3);
        end;
      end;
      stMostPopBand: begin
        Stat := TStatResultMostPopBand.Create;
        with TStatResultMostPopBand(Stat) do
        begin
          ArtistName := TableData.Fields[0];
          TimesSungTot := TableData.FieldAsInteger(1);
          AverageScore := TableData.FieldAsInteger(2);
        end;
      end
      else
        Log.LogCritical('Unknown stat-type', 'TDataBaseSystem.GetStats');
    end;

    Stat.Typ := Typ;
    Result.Add(Stat);

    TableData.Next;
  end;

  TableData.Free;
end;

procedure TDataBaseSystem.FreeStats(StatList: TList);
var
  Index: integer;
begin
  if (StatList = nil) then
    Exit;
  for Index := 0 to StatList.Count-1 do
    TStatResult(StatList[Index]).Free;
  StatList.Free;
end;

function TDataBaseSystem.GetScoreStatValue(Metric: TScoreStatMetric; SinceDate: TDateTime): int64;
var
  Query: string;
  SelectExpr: string;
begin
  Result := 0;

  if not Assigned(ScoreDB) then
    Exit;

  case Metric of
    ssmAverageScore:
      SelectExpr := 'ROUND(AVG([Score]))';
    ssmScoreCount:
      SelectExpr := 'COUNT(*)';
    ssmScoredSongCount:
      SelectExpr := 'COUNT(DISTINCT [SongID])';
    ssmSingerCount:
      SelectExpr := 'COUNT(DISTINCT [Player])';
  else
    Exit;
  end;

  Query := 'SELECT ' + SelectExpr + ' FROM [' + cUS_Scores + ']';
  try
    if (SinceDate > 0) then
      Result := ScoreDB.GetTableValue(Query + ' WHERE [Date] >= ?;',
          [DateTimeToUnix(SinceDate)])
    else
      Result := ScoreDB.GetTableValue(Query + ';');
  except on E: Exception do
    Log.LogError(E.Message, 'TDataBaseSystem.GetScoreStatValue');
  end;
end;

function TDataBaseSystem.GetAverageScore(SinceDate: TDateTime): integer;
begin
  Result := GetScoreStatValue(ssmAverageScore, SinceDate);
end;

function TDataBaseSystem.GetIndividualScoreBaselines(out LibraryAverage: double): TIndividualScoreBaselines;
var
  Scores: TSQLiteTable;
  Index: integer;
  SingerTotal, LibraryTotal, ScoreCount: int64;
begin
  Result := nil;
  LibraryAverage := 5000;
  if not Assigned(ScoreDB) then Exit;

  try
    // Joint duet scores set more than one voice bit. Older individual scores use mask 1.
    Scores := ScoreDB.GetTable('SELECT [Player], CAST(SUM([Score]) AS INTEGER), COUNT(*) FROM [' + cUS_Scores + '] ' +
      'WHERE TRIM([Player]) <> '''' AND [Score] BETWEEN 1 AND 10000 AND [TrackMask] > 0 ' +
      'AND ([TrackMask] & ([TrackMask] - 1)) = 0 GROUP BY [Player];');
    try
      SetLength(Result, Scores.RowCount);
      Index := 0;
      LibraryTotal := 0;
      ScoreCount := 0;
      while not Scores.EOF do
      begin
        SingerTotal := Scores.FieldAsInteger(1);
        Result[Index].Singer := Scores.Fields[0];
        Result[Index].Total := SingerTotal;
        Result[Index].Count := Scores.FieldAsInteger(2);
        Inc(LibraryTotal, SingerTotal);
        Inc(ScoreCount, Result[Index].Count);
        Inc(Index);
        Scores.Next;
      end;
      if ScoreCount > 0 then LibraryAverage := LibraryTotal / ScoreCount;
    finally
      Scores.Free;
    end;
  except on E: Exception do
    begin
      Result := nil;
      Log.LogError(E.Message, 'TDataBaseSystem.GetIndividualScoreBaselines');
    end;
  end;
end;

function TDataBaseSystem.GetScoreCount(SinceDate: TDateTime): cardinal;
begin
  Result := GetScoreStatValue(ssmScoreCount, SinceDate);
end;

function TDataBaseSystem.GetLibraryScoredSongCount(SinceDate: TDateTime): cardinal;
var
  TableData: TSQLiteUniTable;
  ScoredSongs: TStringList;
  SongIndex: integer;
  Song: TSong;
  Key: UTF8String;
begin
  Result := 0;
  if not Assigned(ScoreDB) then
    Exit;
  ScoredSongs := TStringList.Create;
  try
    ScoredSongs.Sorted := true;
    ScoredSongs.CaseSensitive := true;
    ScoredSongs.Duplicates := dupIgnore;
    TableData := ScoreDB.GetUniTable('SELECT DISTINCT s.[Artist], s.[Title] FROM [' +
        cUS_Songs + '] s INNER JOIN ' + StatScoreSource(SinceDate) +
        ' sc ON sc.[SongID] = s.[ID]');
    try
      while not TableData.EOF do
      begin
        ScoredSongs.Add(IntToStr(Length(TableData.Fields[0])) + ':' +
            TableData.Fields[0] + TableData.Fields[1]);
        TableData.Next;
      end;
    finally
      TableData.Free;
    end;
    for SongIndex := 0 to Songs.SongList.Count - 1 do
    begin
      Song := TSong(Songs.SongList[SongIndex]);
      Key := IntToStr(Length(Song.Artist)) + ':' + Song.Artist + Song.Title;
      if ScoredSongs.IndexOf(Key) >= 0 then
        Inc(Result);
    end;
  except
    on E: Exception do
      Log.LogError(E.Message, 'TDataBaseSystem.GetLibraryScoredSongCount');
  end;
  ScoredSongs.Free;
end;

function TDataBaseSystem.GetScoredSongCount(SinceDate: TDateTime): cardinal;
begin
  Result := GetScoreStatValue(ssmScoredSongCount, SinceDate);
end;

function TDataBaseSystem.GetSingerCount(SinceDate: TDateTime): cardinal;
begin
  Result := GetScoreStatValue(ssmSingerCount, SinceDate);
end;

function TDataBaseSystem.GetFunFacts(Count: integer; SinceDate: TDateTime): TList;
const
  CANDIDATES_PER_TYPE = 20;
var
  Candidates: TList;
  UsedPlayers: TStringList;

  procedure AddFact(FunFactType: TStatFunFactType; const Player, OtherPlayer,
      Artist, Title: UTF8String; FactCount, Score, Delta: integer);
  var
    Fact: TStatFunFact;
  begin
    Fact := TStatFunFact.Create;
    Fact.FunFactType := FunFactType;
    Fact.Player := Player;
    Fact.OtherPlayer := OtherPlayer;
    Fact.Artist := Artist;
    Fact.Title := Title;
    Fact.Count := FactCount;
    Fact.Score := Score;
    Fact.Delta := Delta;
    Candidates.Add(Fact);
  end;

  function OpenQuery(const Query, Context: string): TSQLiteUniTable;
  begin
    Result := nil;
    try
      Result := ScoreDB.GetUniTable(Query);
    except
      on E: Exception do
        Log.LogError(E.Message, Context);
    end;
  end;

  procedure AddArtistRegularFacts;
  var
    TableData: TSQLiteUniTable;
  begin
    TableData := OpenQuery(
        'SELECT a.[Artist], a.[Player], a.[ScoreCount] FROM (' +
        '  SELECT s.[Artist] AS [Artist], sc.[Player] AS [Player], COUNT(*) AS [ScoreCount] ' +
        '  FROM ' + StatScoreSource(SinceDate) + ' sc INNER JOIN [' + cUS_Songs + '] s ON sc.[SongID] = s.[ID] ' +
        '  WHERE s.[Artist] <> '''' AND sc.[Player] <> '''' ' +
        '  GROUP BY s.[Artist], sc.[Player]' +
        ') a ' +
        'WHERE a.[ScoreCount] >= 2 AND NOT EXISTS (' +
        '  SELECT 1 FROM (' +
        '    SELECT s2.[Artist] AS [Artist], sc2.[Player] AS [Player], COUNT(*) AS [ScoreCount] ' +
        '    FROM ' + StatScoreSource(SinceDate) + ' sc2 INNER JOIN [' + cUS_Songs + '] s2 ON sc2.[SongID] = s2.[ID] ' +
        '    WHERE s2.[Artist] <> '''' AND sc2.[Player] <> '''' ' +
        '    GROUP BY s2.[Artist], sc2.[Player]' +
        '  ) b WHERE b.[Artist] = a.[Artist] AND b.[Player] <> a.[Player] ' +
        '    AND b.[ScoreCount] >= a.[ScoreCount]' +
        ') ORDER BY RANDOM() LIMIT ' + IntToStr(CANDIDATES_PER_TYPE) + ';',
        'TDataBaseSystem.GetFunFacts.ArtistRegular');
    if (TableData = nil) then
      Exit;
    try
      while not TableData.EOF do
      begin
        AddFact(sffArtistRegular, TableData.Fields[1], '', TableData.Fields[0], '',
            TableData.FieldAsInteger(2), 0, 0);
        TableData.Next;
      end;
    finally
      TableData.Free;
    end;
  end;

  procedure AddSongRegularFacts;
  var
    TableData: TSQLiteUniTable;
  begin
    TableData := OpenQuery(
        'SELECT a.[Artist], a.[Title], a.[Player], a.[ScoreCount] FROM (' +
        '  SELECT s.[ID] AS [SongID], s.[Artist] AS [Artist], s.[Title] AS [Title], ' +
        '      sc.[Player] AS [Player], COUNT(*) AS [ScoreCount] ' +
        '  FROM ' + StatScoreSource(SinceDate) + ' sc INNER JOIN [' + cUS_Songs + '] s ON sc.[SongID] = s.[ID] ' +
        '  WHERE sc.[Player] <> '''' GROUP BY s.[ID], s.[Artist], s.[Title], sc.[Player]' +
        ') a ' +
        'WHERE a.[ScoreCount] >= 2 AND NOT EXISTS (' +
        '  SELECT 1 FROM (' +
        '    SELECT sc2.[SongID] AS [SongID], sc2.[Player] AS [Player], COUNT(*) AS [ScoreCount] ' +
        '    FROM ' + StatScoreSource(SinceDate) + ' sc2 WHERE sc2.[Player] <> '''' ' +
        '    GROUP BY sc2.[SongID], sc2.[Player]' +
        '  ) b WHERE b.[SongID] = a.[SongID] AND b.[Player] <> a.[Player] ' +
        '    AND b.[ScoreCount] >= a.[ScoreCount]' +
        ') ORDER BY RANDOM() LIMIT ' + IntToStr(CANDIDATES_PER_TYPE) + ';',
        'TDataBaseSystem.GetFunFacts.SongRegular');
    if (TableData = nil) then
      Exit;
    try
      while not TableData.EOF do
      begin
        AddFact(sffSongRegular, TableData.Fields[2], '', TableData.Fields[0],
            TableData.Fields[1], TableData.FieldAsInteger(3), 0, 0);
        TableData.Next;
      end;
    finally
      TableData.Free;
    end;
  end;

  procedure AddOnlySingerFacts;
  var
    TableData: TSQLiteUniTable;
  begin
    TableData := OpenQuery(
        'SELECT sc.[Player], s.[Artist], s.[Title] ' +
        'FROM ' + StatScoreSource(SinceDate) + ' sc INNER JOIN [' + cUS_Songs + '] s ON sc.[SongID] = s.[ID] ' +
        'WHERE sc.[Player] <> '''' AND sc.[SongID] IN (' +
        '  SELECT [SongID] FROM ' + StatScoreSource(SinceDate) + ' GROUP BY [SongID] HAVING COUNT(*) = 1' +
        ') ORDER BY RANDOM() LIMIT ' + IntToStr(CANDIDATES_PER_TYPE) + ';',
        'TDataBaseSystem.GetFunFacts.OnlySinger');
    if (TableData = nil) then
      Exit;
    try
      while not TableData.EOF do
      begin
        AddFact(sffOnlySinger, TableData.Fields[0], '', TableData.Fields[1],
            TableData.Fields[2], 1, 0, 0);
        TableData.Next;
      end;
    finally
      TableData.Free;
    end;
  end;

  procedure AddTiedRivalFacts;
  var
    TableData: TSQLiteUniTable;
  begin
    TableData := OpenQuery(
        'WITH Best AS (' +
        '  SELECT [SongID], [Player], MAX([Score]) AS [BestScore] ' +
        '  FROM ' + StatScoreSource(SinceDate) + ' WHERE [Player] <> '''' GROUP BY [SongID], [Player]' +
        ') ' +
        'SELECT b1.[Player], b2.[Player], s.[Artist], s.[Title], b1.[BestScore] ' +
        'FROM Best b1 INNER JOIN Best b2 ON b1.[SongID] = b2.[SongID] ' +
        '  AND b1.[BestScore] = b2.[BestScore] AND b1.[Player] < b2.[Player] ' +
        'INNER JOIN [' + cUS_Songs + '] s ON b1.[SongID] = s.[ID] ' +
        'ORDER BY RANDOM() LIMIT ' + IntToStr(CANDIDATES_PER_TYPE) + ';',
        'TDataBaseSystem.GetFunFacts.TiedRivals');
    if (TableData = nil) then
      Exit;
    try
      while not TableData.EOF do
      begin
        AddFact(sffTiedRivals, TableData.Fields[0], TableData.Fields[1],
            TableData.Fields[2], TableData.Fields[3], 0, TableData.FieldAsInteger(4), 0);
        TableData.Next;
      end;
    finally
      TableData.Free;
    end;
  end;

  procedure AddHiddenGemFacts;
  var
    TableData: TSQLiteUniTable;
  begin
    TableData := OpenQuery(
        'SELECT s.[Artist], s.[Title], COUNT(*) AS [ScoreCount], ROUND(AVG(sc.[Score])) AS [AverageScore] ' +
        'FROM ' + StatScoreSource(SinceDate) + ' sc INNER JOIN [' + cUS_Songs + '] s ON sc.[SongID] = s.[ID] ' +
        'GROUP BY s.[ID], s.[Artist], s.[Title] ' +
        'HAVING COUNT(*) BETWEEN 2 AND 3 AND ROUND(AVG(sc.[Score])) >= 7500 ' +
        'ORDER BY [AverageScore] DESC, RANDOM() LIMIT ' + IntToStr(CANDIDATES_PER_TYPE) + ';',
        'TDataBaseSystem.GetFunFacts.HiddenGem');
    if (TableData = nil) then
      Exit;
    try
      while not TableData.EOF do
      begin
        AddFact(sffHiddenGem, '', '', TableData.Fields[0], TableData.Fields[1],
            TableData.FieldAsInteger(2), TableData.FieldAsInteger(3), 0);
        TableData.Next;
      end;
    finally
      TableData.Free;
    end;
  end;

  procedure AddUnderdogFavoriteFacts;
  var
    TableData: TSQLiteUniTable;
  begin
    TableData := OpenQuery(
        'WITH SongStats AS (' +
        '  SELECT [SongID], COUNT(*) AS [ScoreCount], COUNT(DISTINCT [Player]) AS [SingerCount], ' +
        '      MAX([Score]) AS [BestScore] FROM ' + StatScoreSource(SinceDate) + ' GROUP BY [SongID]' +
        '), Best AS (' +
        '  SELECT [SongID], [Player], MAX([Score]) AS [BestScore] FROM ' + StatScoreSource(SinceDate) + ' ' +
        '  WHERE [Player] <> '''' GROUP BY [SongID], [Player]' +
        '), PlayerAverage AS (' +
        '  SELECT [Player], ROUND(AVG([Score])) AS [AverageScore] FROM ' + StatScoreSource(SinceDate) + ' ' +
        '  WHERE [Player] <> '''' GROUP BY [Player]' +
        ') ' +
        'SELECT b.[Player], s.[Artist], s.[Title], b.[BestScore], ' +
        '    b.[BestScore] - pa.[AverageScore] AS [Delta] ' +
        'FROM Best b INNER JOIN SongStats ss ON b.[SongID] = ss.[SongID] AND b.[BestScore] = ss.[BestScore] ' +
        'INNER JOIN PlayerAverage pa ON b.[Player] = pa.[Player] ' +
        'INNER JOIN [' + cUS_Songs + '] s ON b.[SongID] = s.[ID] ' +
        'WHERE ss.[ScoreCount] BETWEEN 2 AND 4 AND ss.[SingerCount] >= 2 ' +
        '  AND b.[BestScore] - pa.[AverageScore] >= 500 ' +
        'ORDER BY [Delta] DESC, RANDOM() LIMIT ' + IntToStr(CANDIDATES_PER_TYPE) + ';',
        'TDataBaseSystem.GetFunFacts.UnderdogFavorite');
    if (TableData = nil) then
      Exit;
    try
      while not TableData.EOF do
      begin
        AddFact(sffUnderdogFavorite, TableData.Fields[0], '', TableData.Fields[1],
            TableData.Fields[2], 0, TableData.FieldAsInteger(3),
            TableData.FieldAsInteger(4));
        TableData.Next;
      end;
    finally
      TableData.Free;
    end;
  end;

  procedure AddCloseScoreFacts;
  var
    TableData: TSQLiteUniTable;
    Delta: integer;
  begin
    TableData := OpenQuery(
        'WITH Best AS (' +
        '  SELECT [SongID], [Player], MAX([Score]) AS [BestScore] ' +
        '  FROM ' + StatScoreSource(SinceDate) + ' WHERE [Player] <> '''' GROUP BY [SongID], [Player]' +
        ') ' +
        'SELECT lead.[Player], chase.[Player], s.[Artist], s.[Title], ' +
        '    lead.[BestScore] - chase.[BestScore] AS [Delta] ' +
        'FROM Best lead INNER JOIN Best chase ON lead.[SongID] = chase.[SongID] ' +
        '  AND lead.[BestScore] > chase.[BestScore] ' +
        'INNER JOIN [' + cUS_Songs + '] s ON lead.[SongID] = s.[ID] ' +
        'WHERE (lead.[BestScore] - chase.[BestScore]) BETWEEN 1 AND 500 ' +
        '  AND NOT EXISTS (SELECT 1 FROM Best better WHERE better.[SongID] = lead.[SongID] ' +
        '      AND better.[BestScore] > lead.[BestScore]) ' +
        '  AND NOT EXISTS (SELECT 1 FROM Best middle WHERE middle.[SongID] = lead.[SongID] ' +
        '      AND middle.[BestScore] < lead.[BestScore] AND middle.[BestScore] > chase.[BestScore]) ' +
        'ORDER BY [Delta] ASC, RANDOM() LIMIT ' + IntToStr(CANDIDATES_PER_TYPE) + ';',
        'TDataBaseSystem.GetFunFacts.CloseScores');
    if (TableData = nil) then
      Exit;
    try
      while not TableData.EOF do
      begin
        Delta := TableData.FieldAsInteger(4);
        AddFact(sffNarrowLead, TableData.Fields[0], TableData.Fields[1],
            TableData.Fields[2], TableData.Fields[3], 0, 0, Delta);
        AddFact(sffCloseChase, TableData.Fields[1], TableData.Fields[0],
            TableData.Fields[2], TableData.Fields[3], 0, 0, Delta);
        TableData.Next;
      end;
    finally
      TableData.Free;
    end;
  end;

  procedure AddComebackFacts;
  var
    TableData: TSQLiteUniTable;
  begin
    TableData := OpenQuery(
        'SELECT later.[Player], s.[Artist], s.[Title], MAX(later.[Score] - earlier.[Score]) AS [Delta] ' +
        'FROM ' + StatScoreSource(SinceDate) + ' later INNER JOIN ' + StatScoreSource(SinceDate) +
        ' earlier ON later.[SongID] = earlier.[SongID] AND later.[Player] = earlier.[Player] ' +
        'AND later.[Difficulty] = earlier.[Difficulty] AND later.[Date] > earlier.[Date] ' +
        'AND later.[TrackCount] = earlier.[TrackCount] AND later.[TrackMask] = earlier.[TrackMask] ' +
        'INNER JOIN [' + cUS_Songs + '] s ON later.[SongID] = s.[ID] ' +
        'WHERE later.[Player] <> '''' AND earlier.[Date] > 0 ' +
        'GROUP BY later.[SongID], later.[Player], s.[Artist], s.[Title] ' +
        'HAVING MAX(later.[Score] - earlier.[Score]) >= 1000 ' +
        'ORDER BY [Delta] DESC, RANDOM() LIMIT ' + IntToStr(CANDIDATES_PER_TYPE) + ';',
        'TDataBaseSystem.GetFunFacts.Comeback');
    if (TableData = nil) then
      Exit;
    try
      while not TableData.EOF do
      begin
        AddFact(sffComeback, TableData.Fields[0], '', TableData.Fields[1],
            TableData.Fields[2], 0, 0, TableData.FieldAsInteger(3));
        TableData.Next;
      end;
    finally
      TableData.Free;
    end;
  end;

  procedure AddSharedFavoriteFacts;
  var
    TableData: TSQLiteUniTable;
  begin
    TableData := OpenQuery(
        'SELECT s.[Artist], s.[Title], COUNT(DISTINCT sc.[Player]) AS [SingerCount] ' +
        'FROM ' + StatScoreSource(SinceDate) + ' sc INNER JOIN [' + cUS_Songs + '] s ON sc.[SongID] = s.[ID] ' +
        'WHERE sc.[Player] <> '''' GROUP BY s.[ID], s.[Artist], s.[Title] ' +
        'HAVING COUNT(DISTINCT sc.[Player]) >= 3 ORDER BY [SingerCount] DESC, RANDOM() ' +
        'LIMIT ' + IntToStr(CANDIDATES_PER_TYPE) + ';',
        'TDataBaseSystem.GetFunFacts.SharedFavorite');
    if (TableData = nil) then
      Exit;
    try
      while not TableData.EOF do
      begin
        AddFact(sffSharedFavorite, '', '', TableData.Fields[0], TableData.Fields[1],
            TableData.FieldAsInteger(2), 0, 0);
        TableData.Next;
      end;
    finally
      TableData.Free;
    end;
  end;

  function CandidateMatches(Fact: TStatFunFact; RequireNewPlayer: boolean): boolean;
  begin
    Result := true;
    if RequireNewPlayer then
      Result := (Fact.Player <> '') and (UsedPlayers.IndexOf(Fact.Player) < 0);
  end;

  function PickCandidate(RequireNewPlayer: boolean): integer;
  var
    CandidateIndex: integer;
    EligibleCount: integer;
    Pick: integer;
  begin
    Result := -1;
    EligibleCount := 0;
    for CandidateIndex := 0 to Candidates.Count - 1 do
      if CandidateMatches(TStatFunFact(Candidates[CandidateIndex]), RequireNewPlayer) then
        Inc(EligibleCount);

    if (EligibleCount = 0) then
      Exit;

    Pick := Random(EligibleCount);
    for CandidateIndex := 0 to Candidates.Count - 1 do
      if CandidateMatches(TStatFunFact(Candidates[CandidateIndex]), RequireNewPlayer) then
      begin
        if (Pick = 0) then
        begin
          Result := CandidateIndex;
          Exit;
        end;
        Dec(Pick);
      end;
  end;

  procedure AddSelectedFact(CandidateIndex: integer);
  var
    Fact: TStatFunFact;
  begin
    Fact := TStatFunFact(Candidates[CandidateIndex]);
    Candidates.Delete(CandidateIndex);
    Result.Add(Fact);
    if (Fact.Player <> '') and (UsedPlayers.IndexOf(Fact.Player) < 0) then
      UsedPlayers.Add(Fact.Player);
  end;

var
  CandidateIndex: integer;
begin
  Result := TList.Create;
  if (Count <= 0) or not Assigned(ScoreDB) then
    Exit;

  Randomize;
  Candidates := TList.Create;
  UsedPlayers := TStringList.Create;
  try
    UsedPlayers.Sorted := true;
    UsedPlayers.Duplicates := dupIgnore;

    AddArtistRegularFacts;
    AddSongRegularFacts;
    AddOnlySingerFacts;
    AddTiedRivalFacts;
    AddHiddenGemFacts;
    AddUnderdogFavoriteFacts;
    AddCloseScoreFacts;
    AddComebackFacts;
    AddSharedFavoriteFacts;

    while (Result.Count < Count) and (Candidates.Count > 0) do
    begin
      CandidateIndex := PickCandidate(true);
      if (CandidateIndex < 0) then
        CandidateIndex := PickCandidate(false);
      if (CandidateIndex < 0) then
        Break;
      AddSelectedFact(CandidateIndex);
    end;
  finally
    UsedPlayers.Free;
    FreeFunFacts(Candidates);
  end;
end;

procedure TDataBaseSystem.FreeFunFacts(FunFacts: TList);
var
  Index: integer;
begin
  if (FunFacts = nil) then
    Exit;
  for Index := 0 to FunFacts.Count - 1 do
    TStatFunFact(FunFacts[Index]).Free;
  FunFacts.Free;
end;

(**
 * Gets total number of entrys for a stats query
 *)
function TDataBaseSystem.GetTotalEntrys(Typ: TStatType; Filters: TStatFilters;
    SinceDate: TDateTime): cardinal;
begin
  Result := 0;
  if not Assigned(ScoreDB) then
    Exit;
  try
    Result := ScoreDB.GetTableValue('SELECT COUNT(*) FROM (' +
        StatQuery(Typ, Filters, SinceDate) + ') AS [StatEntries]');
  except on E: Exception do
    Log.LogError(E.Message, 'TDataBaseSystem.GetTotalEntrys');
  end;
end;

(**
 * Gets reset date of statistic data
 *)
function TDataBaseSystem.GetStatReset: TDateTime;
var
  Query: string;
begin
  Result := 0;

  if not Assigned(ScoreDB) then
    Exit;

  try
    Query := 'SELECT [ResetTime] FROM [' + cUS_Statistics_Info + '];';
    Result := UnixToDateTime(ScoreDB.GetTableValue(Query));
  except on E: Exception do
    Log.LogError(E.Message, 'TDataBaseSystem.GetStatReset');
  end;
end;

function TDataBaseSystem.GetVersion(): integer;
begin
  Result := ScoreDB.GetTableValue('PRAGMA user_version');
end;

procedure TDataBaseSystem.SetVersion(Version: integer);
begin
  ScoreDB.ExecSQL(Format('PRAGMA user_version = %d', [Version]));
end;

(**
 * SaveSongOptions to DB
 *)
procedure TDataBaseSystem.SaveSongOptions(Song: TSong; Options: TSongOptions);
begin

  AddSong(Song);

  ScoreDB.ExecSQL(
          'UPDATE [' + cUS_Songs + '] ' +
          'SET [VideoRatioAspect] = ?, ' +
          '[VideoWidth] = ?, ' +
          '[VideoHeight] = ?, ' +
          '[LyricPosition] = ?, ' +
          '[LyricAlpha] = ?, ' +
          '[LyricSingFillColor] = ?, ' +
          '[LyricActualFillColor] = ?, ' +
          '[LyricNextFillColor] = ?, ' +
          '[LyricSingOutlineColor] = ?, ' +
          '[LyricActualOutlineColor] = ?, ' +
          '[LyricNextOutlineColor] = ? ' +
          'WHERE [Artist] = ? AND [Title] = ?;',
          [Options.VideoRatioAspect, Options.VideoWidth, Options.VideoHeight,
          Options.LyricPosition, Options.LyricAlpha,
          Options.LyricSingFillColor, Options.LyricActualFillColor, Options.LyricNextFillColor,
          Options.LyricSingOutlineColor, Options.LyricActualOutlineColor, Options.LyricNextOutlineColor,
          Song.Artist, Song.Title]);

  end;

function TDataBaseSystem.GetSongOptions(Song: TSong): TSongOptions;
var
  TableData: TSQLiteUniTable;
  SongOptions: TSongOptions;
begin
  Result := nil;

  if not Assigned(ScoreDB) then
    Exit;

  // Execute query
  try
    TableData := ScoreDB.GetUniTable('SELECT VideoRatioAspect, VideoWidth, VideoHeight, LyricPosition, LyricAlpha, ' +
                                            'LyricSingFillColor, LyricActualFillColor, LyricNextFillColor,' +
                                            'LyricSingOutlineColor, LyricActualOutlineColor, LyricNextOutlineColor ' +
                                     'FROM [' + cUS_Songs + '] ' +
                                     'WHERE [Artist] = ? AND [Title] = ?',
                                     [Song.Artist, Song.Title]);
  except
    on E: Exception do
    begin
      Log.LogError(E.Message, 'TDataBaseSystem.GetSongOptions');
      Exit;
    end;
  end;

  if (TableData.EOF = false) then
  begin
    SongOptions := TSongOptions.Create(TableData.FieldAsInteger(0), TableData.FieldAsInteger(1), TableData.FieldAsInteger(2), TableData.FieldAsInteger(3), TableData.FieldAsInteger(4),
      TableData.FieldAsString(5), TableData.FieldAsString(6), TableData.FieldAsString(7), TableData.FieldAsString(8), TableData.FieldAsString(9), TableData.FieldAsString(10));

    Result := SongOptions;
  end
  else
    Result := nil;

  TableData.Free;
end;

end.
