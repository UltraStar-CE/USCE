unit UWordSyncText;

{$mode delphi}{$H+}

interface

function ModelFragment(const Text: UTF8String): UTF8String;

implementation

uses UUnicodeUtils;

function ModelFragment(const Text: UTF8String): UTF8String;
var C: UCS4Char; P: PAnsiChar;
begin
  // Only the inference copy changes. Preserve fragment ownership even when
  // one codepoint becomes several letters or a word spans multiple notes.
  Result := '';
  if Text = '' then Exit;
  P := PAnsiChar(Text);
  while NextCharUTF8(P, C) do
    case C of
      0: Break;
      9, 10, 13: Result := Result + ' ';
      $00DF, $1E9E: Result := Result + 'ss';
      $0160, $0161: Result := Result + 'sh';
      $010C, $010D: Result := Result + 'ch';
      $017D, $017E: Result := Result + 'zh';
      else
        if (C >= $370) and (C <> $2019) then
          Result := Result + TransliterateToASCII(UCS4ToUTF8String(C))
        else
          Result := Result + UCS4ToUTF8String(C);
    end;
end;

end.
