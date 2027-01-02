"""Check Syncer port and folder discovery and search without accessing a user's Syncer."""
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest


class SyncerTests(unittest.TestCase):
    def test_full_likes_page_requires_another_request(self):
        fpc = os.environ.get('USCE_FPC') or shutil.which('fpc')
        if not fpc:
            self.skipTest('Free Pascal is not installed')
        source = (Path(__file__).resolve().parents[1] / 'src/base/USyncerWeb.pas').read_text(encoding='utf-8')
        start = source.index('function ReadLikeButtons(')
        end = source.index('\nend;', source.index('procedure TSyncerClient.ReadLikes(', start))
        probe = r'''program Probe; {$mode Delphi}{$H+}{$C+}
uses SysUtils, StrUtils, Classes, fpjson, jsonparser;
type
  TFPHTTPClient = class
    ConnectTimeout, IOTimeout, Total, Pages: integer;
    procedure Get(const URL: string; Body: TMemoryStream);
  end;
  TPath = class
    function Append(Name: string): TPath;
    function ToUTF8: UTF8String;
  end;
  TSyncerClient = class
    FAddress: string;
    FLocal: array[0..0] of record Folder: TPath; Filename, Artist, Title: string; end;
    Terminated, Succeeded: boolean;
    Likes: TStringList;
    procedure ReadLikes(Client: TFPHTTPClient; Body: TMemoryStream);
  end;
var HTTP: TFPHTTPClient; Syncer: TSyncerClient; Stream: TMemoryStream; N: integer;
function TPath.Append(Name: string): TPath;
begin Result := Self; end;
function TPath.ToUTF8: UTF8String;
begin Result := 'last.txt'; end;
function ChartID(Folder: TPath; Filename: string): Int64;
begin Result := HTTP.Total; end;
function SyncerChartNameKey(const Artist, Title: UTF8String): UTF8String;
begin Result := Artist + Title; end;
procedure TFPHTTPClient.Get(const URL: string; Body: TMemoryStream);
var First, ID: integer; HTML: boolean; S: string;
begin
  HTML := Pos('/fragments/songs?', URL) > 0;
  First := StrToInt(Copy(URL, Pos('&offset=', URL) + 8, MaxInt)) + 1;
  if HTML then Inc(Pages) else S := '[';
  for ID := First to First + 99 do
  begin
    if ID > Total then Break;
    if HTML then S := S + '<button data="/fragments/songs/' + IntToStr(ID) + '/like">Like 2</button>'
    else
    begin
      if ID > First then S := S + ',';
      S := S + '{"song_id":' + IntToStr(ID) + ',"title":"' + IntToStr(ID) + '"}';
    end;
  end;
  if not HTML then S := S + ']';
  if S <> '' then Body.WriteBuffer(S[1], Length(S));
end;
''' + source[start:end + 5] + r'''
begin
  HTTP := TFPHTTPClient.Create;
  Stream := TMemoryStream.Create;
  Syncer := TSyncerClient.Create;
  Syncer.FLocal[0].Folder := TPath.Create;
  Syncer.Likes := TStringList.Create;
  for N := 1999 to 2001 do
  begin
    HTTP.Total := N;
    HTTP.Pages := 0;
    Syncer.FLocal[0].Title := IntToStr(N);
    Syncer.Likes.Clear;
    Syncer.Succeeded := false;
    Syncer.ReadLikes(HTTP, Stream);
    Assert(Syncer.Succeeded, 'Could not load ' + IntToStr(N) + ' liked songs');
    Assert(HTTP.Pages = N div 100 + 1);
    Assert((Syncer.Likes.Count = 1) and (PtrInt(Syncer.Likes.Objects[0]) = 2));
  end;
  Syncer.Likes.Free;
  Syncer.FLocal[0].Folder.Free;
  Syncer.Free;
  Stream.Free;
  HTTP.Free;
end.
'''
        with tempfile.TemporaryDirectory() as temp:
            path = Path(temp)
            (path / 'probe.pas').write_text(probe, encoding='utf-8')
            subprocess.run([fpc, '-Ciro', 'probe.pas'], cwd=path, check=True)
            exe = path / ('probe.exe' if os.name == 'nt' else 'probe')
            subprocess.run([str(exe)], cwd=path, check=True, timeout=10)

    def test_auto_port_and_query(self):
        fpc = os.environ.get('USCE_FPC') or shutil.which('fpc')
        if not fpc:
            self.skipTest('Free Pascal is not installed')
        base = Path(__file__).resolve().parents[1] / 'src/base'
        source = (base / 'USyncerWeb.pas').read_text(encoding='utf-8')
        dialog = (base.parent / 'screens/UScreenSongJumpto.pas').read_text(encoding='utf-8')
        songs = (base / 'USongs.pas').read_text(encoding='utf-8')
        probe = '''program Probe; {$mode Delphi}{$H+}
{$IFDEF DARWIN}{$linkframework CoreFoundation}{$ENDIF}
uses {$IFDEF UNIX}cwstring, {$ENDIF}SysUtils, StrUtils, Classes, UFilterTerms, UUnicodeUtils{$IFDEF LINUX}, IniFiles{$ENDIF}
  {$IFDEF DARWIN}, MacTypes, CFBase, CFString, CFPreferences{$ENDIF};
type
''' + songs[songs.index('  TSongFilter ='):songs.index('  TSongFilterMask =')] + '''
const Prefix = '2026-12-01 [INFO] [webserver.py:381, MainThread] ';
      Start = Prefix + 'Webserver is now running on http://127.0.0.1:';
var FRows: TSongFilterRows; Queries: TStringList; Kind: TSongFilter;
{$IFDEF DARWIN}
    Domain: UTF8String;
    App, Key, Folder: CFStringRef;
{$ENDIF}
''' + dialog[dialog.index('procedure RemoveSyncerLikes('):dialog.index('procedure TScreenSongJumpto.ChoosePreset(')] + \
            source[source.index('function LoggedPort'):source.index('function ConfiguredSyncerPort')] + \
            (source[source.index('function ConfiguredSyncerPort'):source.index('function TResponseBuffer.Write')]
             if sys.platform.startswith('linux') else '') + \
            source[source.index('  procedure SearchQueries('):source.index('  function MatchesFields:')] + '''
begin
  if LoggedPort(Start + '40000' + #10 + Start + '56443' + #13#10) <> 56443 then Halt(1);
  if LoggedPort(Start + '56443' + #10 + Prefix + 'Webserver was stopped.') <> 0 then Halt(2);
  if LoggedPort(Start + '65536') <> 0 then Halt(3);
  if LoggedPort('[INFO] [song.py:12] Webserver is now running on http://127.0.0.1:1234') <> 0 then Halt(4);
  SetLength(FRows, 3);
  if SyncerSupportsFilters(FRows) then Halt(18);
  FRows[0].Query := 'Band';
  FRows[1].Query := 'test';
  for Kind := Low(TSongFilter) to High(TSongFilter) do
  begin
    FRows[1].Kind := Kind;
    if SyncerSupportsFilters(FRows) <> (Kind in [fltAll, fltTitle, fltArtist,
      fltLanguage, fltEdition, fltGenre, fltYear, fltCreator]) then Halt(19);
  end;
  FRows[1].Query := '  ';
  if not SyncerSupportsFilters(FRows) then Halt(20);
  FRows[0].Kind := fltArtist; FRows[0].Query := 'Band, ';
  FRows[1].Kind := fltLanguage; FRows[1].Query := 'English, German';
  FRows[2].Kind := fltTitle; FRows[2].Query := 'Moon';
  Queries := TStringList.Create;
  SearchQueries(Queries);
  if (Queries.Count <> 2) or (Queries[0] <> 'Band Moon English') or
     (Queries[1] <> 'Band Moon German') then Halt(5);
  Queries.Clear;
  FRows[0].Query := 'Quee, Bowie; Quee, ';
  FRows[2].Query := '';
  SearchQueries(Queries);
  if (Queries.Count <> 2) or (Queries[0] <> 'Quee') or (Queries[1] <> 'Bowie') then Halt(10);
  Queries.Clear;
  SetLength(FRows, 1);
  FRows[0].Kind := fltYear; FRows[0].Query := '1990 2000, ';
  SearchQueries(Queries);
  if (Queries.Count <> 2) or (Queries[0] <> '1990') or (Queries[1] <> '2000') then Halt(11);
  Queries.Clear;
  FRows[0].Query := ', ; ';
  SearchQueries(Queries);
  if Queries.Count <> 0 then Halt(12);
  FRows[0].Query := '20';
  SearchQueries(Queries);
  if Queries.Count <> 0 then Halt(13);
  FRows[0].Query := '20 1999';
  SearchQueries(Queries);
  if (Queries.Count <> 1) or (Queries[0] <> '1999') then Halt(14);
  Queries.Free;
  SetLength(FRows, 4);
  FRows[0].Kind := fltSyncerLikes;
  FRows[1].Kind := fltTitle; FRows[1].Query := 'Moon';
  FRows[2].Kind := fltSyncerLikes;
  FRows[3].Kind := fltYear; FRows[3].Query := '2000';
  RemoveSyncerLikes(FRows);
  if (Length(FRows) <> 2) or (FRows[0].Kind <> fltTitle) or (FRows[0].Query <> 'Moon') or
     (FRows[1].Kind <> fltYear) or (FRows[1].Query <> '2000') then Halt(18);
  SetLength(FRows, 1);
  FRows[0].Kind := fltSyncerLikes;
  RemoveSyncerLikes(FRows);
  if (Length(FRows) <> 1) or (FRows[0].Kind <> fltAll) or (FRows[0].Query <> '') then Halt(19);
  if SyncerChartNameKey('  GuNs N' + #39 + ' Roses', 'Test [DUET]') <>
    SyncerChartNameKey(UTF8Encode('Guns N' + #$2019 + ' Roses'), 'test') then Halt(15);
  if SyncerChartNameKey('A', UTF8Encode(#96#$00B4#$2032#$2018)) <>
    SyncerChartNameKey('A', #34#34) then Halt(16);
  if SyncerChartNameKey('A', 'Test [duet] live') = SyncerChartNameKey('A', 'Test') then Halt(17);
  if RunningSyncerPort <> StrToInt(ParamStr(1)) then Halt(6);
  {$IFDEF LINUX}
  if ConfiguredSyncerPort <> 50123 then Halt(7);
  if LinuxSyncerSetting('General', 'song_dir') <> ParamStr(2) then Halt(8);
  {$ENDIF}
  {$IFDEF DARWIN}
  Domain := 'org.ultrastar-ce.test.' + ExtractFileName(ParamStr(2));
  App := CFStringCreateWithCString(nil, PAnsiChar(Domain), kCFStringEncodingUTF8);
  Key := CFStringCreateWithCString(nil, 'song_dir', kCFStringEncodingUTF8);
  Folder := CFStringCreateWithCString(nil, PAnsiChar(ParamStr(2)), kCFStringEncodingUTF8);
  CFPreferencesSetAppValue(Key, Folder, App);
  if MacSyncerFolder(Domain) <> ParamStr(2) then Halt(8);
  CFPreferencesSetAppValue(Key, nil, App);
  if MacSyncerFolder(Domain) <> '' then Halt(9);
  CFRelease(Folder);
  CFRelease(Key);
  CFRelease(App);
  {$ENDIF}
end.
'''
        with tempfile.TemporaryDirectory() as temp:
            path = Path(temp)
            (path / 'probe.pas').write_text(probe, encoding='utf-8')
            subprocess.run([fpc, '-Ciro', '-Fu' + str(base), '-Fu' + str(base.parent / 'lib/anyascii'), '-FU' + temp, 'probe.pas'], cwd=path, check=True)
            exe = path / ('probe.exe' if os.name == 'nt' else 'probe')
            env = dict(os.environ, HOME=temp, LOCALAPPDATA=temp)
            env.pop('XDG_DATA_HOME', None)
            folder = path / 'Songs, Café' / path.name
            folder.mkdir(parents=True)
            if os.name == 'nt':
                env['LOCALAPPDATA'] = str(path / 'Café-音楽')
                root = Path(env['LOCALAPPDATA']) / 'bohning'
            elif sys.platform == 'darwin':
                root = path / 'Library/Application Support'
            else:
                root = path / '.local/share'
                env['XDG_CONFIG_HOME'] = str(path / 'config')
                config = path / 'config/bohning/usdb_syncer.conf'
                config.parent.mkdir(parents=True)
                config.write_text(f'[General]\nsong_dir="{folder}"\n[webserver]\nport=50123\n', encoding='utf-8')

            def check(data_dir):
                log = data_dir / 'usdb_syncer/usdb_syncer.log'
                log.parent.mkdir(parents=True)
                prefix = '[INFO] [webserver.py:381, MainThread] Webserver '
                log.write_text('x' * 2100000 + '\n' + prefix +
                               'is now running on http://192.168.0.50:56443\n', encoding='utf-8')
                subprocess.run([str(exe), '56443', str(folder)], env=env, cwd=path, check=True, timeout=10)
                with log.open('a', encoding='utf-8') as stream:
                    stream.write(prefix + 'was stopped.\n')
                subprocess.run([str(exe), '0', str(folder)], env=env, cwd=path, check=True, timeout=10)

            check(root)
            if sys.platform.startswith('linux'):
                env['XDG_DATA_HOME'] = str(path / 'xdg')
                del env['XDG_CONFIG_HOME']
                (path / 'config').rename(path / '.config')
                check(path / 'xdg')
