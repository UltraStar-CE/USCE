unit ULibraryLockdown;

{$mode delphi}

interface

uses Classes, SysUtils;

type
  TLibrarySelection = class
  private
    FFullLibrary: TList;
    FActive: boolean;
  public
    constructor Create;
    destructor Destroy; override;
    function Apply(LibrarySongs, SelectedSongs: TList): boolean;
    procedure Restore(LibrarySongs: TList);
    property Active: boolean read FActive;
  end;

  TLibraryLockdown = class
  private
    FSelection: TLibrarySelection;
    FPassword: UTF8String;
    function IsActive: boolean;
  public
    constructor Create;
    destructor Destroy; override;
    function Activate(LibrarySongs, SelectedSongs: TList; const Password: UTF8String): boolean;
    function CheckPassword(const Password: UTF8String): boolean;
    function Unlock(LibrarySongs: TList; const Password: UTF8String): boolean;
    property Active: boolean read IsActive;
  end;

function LibraryRestricted: boolean;

var
  LibraryLockdown: TLibraryLockdown;
  PartySelection: TLibrarySelection;

implementation

uses fgl;

function LibraryRestricted: boolean;
begin
  Result := LibraryLockdown.Active or PartySelection.Active;
end;

constructor TLibrarySelection.Create;
begin
  inherited;
  FFullLibrary := TList.Create;
end;

destructor TLibrarySelection.Destroy;
begin
  FFullLibrary.Free;
  inherited;
end;

function TLibrarySelection.Apply(LibrarySongs, SelectedSongs: TList): boolean;
var
  Members: TFPGMap<PtrUInt, boolean>;
  I, N: integer;
begin
  Result := false;
  if FActive or (SelectedSongs.Count = 0) then Exit;
  // Intersect in library order. Never admit a song outside an existing lock.
  Members := TFPGMap<PtrUInt, boolean>.Create;
  try
    for I := 0 to SelectedSongs.Count - 1 do Members.Add(PtrUInt(SelectedSongs[I]), true);
    Members.Sorted := true;
    FFullLibrary.Assign(LibrarySongs);
    N := 0;
    for I := 0 to FFullLibrary.Count - 1 do
      if Members.IndexOf(PtrUInt(FFullLibrary[I])) >= 0 then
      begin
        LibrarySongs[N] := FFullLibrary[I];
        Inc(N);
      end;
    if N = 0 then
    begin
      FFullLibrary.Clear;
      Exit;
    end;
    LibrarySongs.Count := N;
    FActive := true;
    Result := true;
  finally
    Members.Free;
  end;
end;

procedure TLibrarySelection.Restore(LibrarySongs: TList);
begin
  if not FActive then Exit;
  LibrarySongs.Assign(FFullLibrary);
  FFullLibrary.Clear;
  FActive := false;
end;

constructor TLibraryLockdown.Create;
begin
  inherited;
  FSelection := TLibrarySelection.Create;
end;

destructor TLibraryLockdown.Destroy;
begin
  FSelection.Free;
  inherited;
end;

function TLibraryLockdown.IsActive: boolean;
begin
  Result := FSelection.Active;
end;

function TLibraryLockdown.Activate(LibrarySongs, SelectedSongs: TList; const Password: UTF8String): boolean;
begin
  Result := (Password <> '') and FSelection.Apply(LibrarySongs, SelectedSongs);
  if Result then FPassword := Password;
end;

function TLibraryLockdown.CheckPassword(const Password: UTF8String): boolean;
begin
  Result := Active and (Password = FPassword);
end;

function TLibraryLockdown.Unlock(LibrarySongs: TList; const Password: UTF8String): boolean;
begin
  Result := CheckPassword(Password);
  if not Result then Exit;
  FSelection.Restore(LibrarySongs);
  FPassword := '';
end;

initialization
  LibraryLockdown := TLibraryLockdown.Create;
  PartySelection := TLibrarySelection.Create;
finalization
  PartySelection.Free;
  LibraryLockdown.Free;
end.
