unit UShortcutKeys;

{$mode delphi}

interface

uses SDL2;

function ShortcutModState: Word;
function IsVisualizationShortcut(Mods: Word): Boolean;

implementation

function ShortcutModState: Word;
begin
  Result := SDL_GetModState;
  {$IFDEF DARWIN}
  // Existing key handlers often compare against the left Ctrl bit exactly.
  // Map either Command key locally, leaving SDL and physical Ctrl untouched.
  if (Result and KMOD_GUI) <> 0 then
    Result := (Result and not KMOD_GUI) or KMOD_LCTRL;
  {$ENDIF}
end;

function IsVisualizationShortcut(Mods: Word): Boolean;
begin
  {$IFDEF DARWIN}
  // macOS reserves Command+Tab for switching applications.
  Result := (Mods = KMOD_LCTRL) or (Mods = KMOD_RCTRL) or (Mods = KMOD_LSHIFT) or (Mods = KMOD_RSHIFT);
  {$ELSE}
  Result := Mods = KMOD_LCTRL;
  {$ENDIF}
end;

end.
