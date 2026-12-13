{ Private media lookup from game-owned song metadata. Never serialized to clients. }
unit URemoteMediaSources;
{$mode Delphi}{$H+}
interface
uses Generics.Collections, fpjson;
type
 TRemoteMediaSources = class
 private
  type
   TMediaPaths = record
    Audio, Cover: string;
   end;
  var
   FEntries: TDictionary<integer, TMediaPaths>;
 public
  constructor Create;
  destructor Destroy; override;
  procedure Replace(Songs: TJSONArray);
  function Resolve(SongId: integer; const Purpose: string): string;
 end;
implementation
constructor TRemoteMediaSources.Create;
begin inherited; FEntries := TDictionary<integer, TMediaPaths>.Create; end;
destructor TRemoteMediaSources.Destroy;
begin FEntries.Free; inherited; end;
procedure TRemoteMediaSources.Replace(Songs: TJSONArray);
var Next: TDictionary<integer, TMediaPaths>;
    Song: TJSONObject; Entry: TMediaPaths; I, Id: integer;
begin
 Next := TDictionary<integer, TMediaPaths>.Create;
 try
  for I := 0 to Songs.Count - 1 do
  begin
   if Songs.Items[I].JSONType <> jtObject then Continue;
   Song := TJSONObject(Songs.Items[I]);
   Id := Song.Get('songId', -1);
   if Id < 0 then Continue;
   Entry.Audio := Song.Get('audioPath', '');
   Entry.Cover := Song.Get('coverPath', '');
   Next.AddOrSetValue(Id, Entry);
  end;
 except Next.Free; raise; end;
 FEntries.Free; FEntries := Next;
end;
function TRemoteMediaSources.Resolve(SongId: integer; const Purpose: string): string;
var Entry: TMediaPaths;
begin
 Result := '';
 if (SongId < 0) or not FEntries.TryGetValue(SongId, Entry) then Exit;
 if (Purpose = 'cover') or (Purpose = 'song-cover') then Result := Entry.Cover
 else if (Purpose = 'preview') or (Purpose = 'device-music') or
   (Purpose = 'song-preview') or (Purpose = 'game-audio') then Result := Entry.Audio;
end;
end.
