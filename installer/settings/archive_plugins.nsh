; Older releases installed Lua plugins here. Keep any local edits and additions.
${If} ${FileExists} "$INSTDIR\plugins\*.*"
  Push $0
  Push $1
  SetShellVarContext current
  CreateDirectory "$APPDATA\usce"
  StrCpy $0 "$APPDATA\usce\legacy-plugins"
  StrCpy $1 1
  ${While} ${FileExists} "$0\*.*"
    IntOp $1 $1 + 1
    StrCpy $0 "$APPDATA\usce\legacy-plugins-$1"
  ${EndWhile}
  ClearErrors
  Rename "$INSTDIR\plugins" "$0"
  ${If} ${Errors}
    DetailPrint "Left legacy plugins in $INSTDIR\plugins"
    ClearErrors
  ${Else}
    DetailPrint "Archived legacy plugins in $0"
  ${EndIf}
  SetShellVarContext all
  Pop $1
  Pop $0
${EndIf}
