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
 * $URL: https://ultrastardx.svn.sourceforge.net/svnroot/ultrastardx/trunk/src/base/UParty.pas $
 * $Id: UParty.pas 2581 2010-07-18 10:33:05Z whiteshark0 $
 *}

unit UPartyRoster;

{$IFDEF FPC}{$MODE Delphi}{$ENDIF}

interface

uses UPartyPhoneIdentity;

type
  { used by TPartyGame to store player specific data }
  TParty_PlayerInfo = record
    Name: String;         //< Playername
    ParticipantId: UTF8String;
    PhoneMic: boolean;
    TimesPlayed: Integer; //< How often this Player has Sung
  end;

  { used by TPartyGame to store team specific data }
  TParty_TeamInfo = record
    FormationId: UTF8String;
    Name:  String;        //< name of the Team
    ColorIndex: integer;
    Score: Word;          //< current score
    JokersLeft: Integer;  //< jokers this team has left

    NextPlayer: Integer;  //Id of the player that plays the next (the current) song

    Players: array of TParty_PlayerInfo;
  end;

  TPartyTeams = array of TParty_TeamInfo;

function RosterTeamIndex(const Teams: TPartyTeams; const Id: UTF8String): integer;
function RosterPhones(const Teams: TPartyTeams; const Retired: TPartyMicOwners): TPartyMicOwners;
function TryUpdateRoundMics(const Teams, NewTeams: TPartyTeams; out Updated: TPartyTeams): boolean;
function UpdatedRoster(const Previous, Proposed: TPartyTeams; ColorCount: integer;
  var RetiredPhones: TPartyMicOwners): TPartyTeams;

implementation

function RosterTeamIndex(const Teams: TPartyTeams; const Id: UTF8String): integer;
var I: integer;
begin
  for I := 0 to High(Teams) do
    if Teams[I].FormationId = Id then Exit(I);
  Result := -1;
end;

// Only enrolled phones may be moved. Keep former singers until their slots
// have been released, and never treat an unrelated guest as a team member.
function RosterPhones(const Teams: TPartyTeams; const Retired: TPartyMicOwners): TPartyMicOwners;
var
  Team: TParty_TeamInfo;
  Singer: TParty_PlayerInfo;
begin
  Result := Copy(Retired);
  for Team in Teams do
    for Singer in Team.Players do
      if Singer.PhoneMic then IncludePartyMicOwner(Result, Singer.ParticipantId);
end;

// A mic edit can only change the source of an existing participant.
function TryUpdateRoundMics(const Teams, NewTeams: TPartyTeams; out Updated: TPartyTeams): boolean;
var
  Team, Member, ProposedTeam: integer;
  Proposed: TParty_PlayerInfo;
  Found: boolean;
begin
  Result := false;
  if Length(NewTeams) <> Length(Teams) then Exit;
  Updated := Copy(Teams);
  for Team := 0 to High(Updated) do
  begin
    ProposedTeam := RosterTeamIndex(NewTeams, Updated[Team].FormationId);
    if ProposedTeam < 0 then Exit;
    if (Updated[Team].Name <> NewTeams[ProposedTeam].Name) or
       (Length(Updated[Team].Players) <> Length(NewTeams[ProposedTeam].Players)) then Exit;
    Updated[Team].Players := Copy(Updated[Team].Players);
    for Member := 0 to High(Updated[Team].Players) do
    begin
      if Updated[Team].Players[Member].ParticipantId = '' then Continue;
      Found := false;
      for Proposed in NewTeams[ProposedTeam].Players do
        if Proposed.ParticipantId = Updated[Team].Players[Member].ParticipantId then
        begin
          Updated[Team].Players[Member].PhoneMic := Proposed.PhoneMic;
          Found := true;
          Break;
        end;
      if not Found then Exit;
    end;
  end;
  Result := true;
end;

// Team progress follows formation IDs. Phone players can move between teams.
// Local players without an ID retain their order within the same team.
function UpdatedRoster(const Previous, Proposed: TPartyTeams; ColorCount: integer;
  var RetiredPhones: TPartyMicOwners): TPartyTeams;
var
  OldTeam: TParty_TeamInfo;
  OldMember: TParty_PlayerInfo;
  NewPhones: TPartyMicOwners;
  I, Member, OldIndex, LocalIndex, Tint: integer;
  UsedColors: array of boolean;
begin
  Result := Copy(Proposed);
  NewPhones := RosterPhones(Proposed, nil);
  for OldTeam in Previous do
    for OldMember in OldTeam.Players do
      if OldMember.PhoneMic and not HasPartyMicOwner(NewPhones, OldMember.ParticipantId) then
        IncludePartyMicOwner(RetiredPhones, OldMember.ParticipantId);

  // Reserve existing colors before assigning new teams, even after reordering.
  SetLength(UsedColors, ColorCount + 1);
  for OldTeam in Previous do
    if (OldTeam.ColorIndex >= 0) and (OldTeam.ColorIndex <= High(UsedColors)) and
       (RosterTeamIndex(Result, OldTeam.FormationId) >= 0) then UsedColors[OldTeam.ColorIndex] := true;
  for I := 0 to High(Result) do
  begin
    OldIndex := RosterTeamIndex(Previous, Result[I].FormationId);
    if OldIndex >= 0 then
    begin
      Result[I].ColorIndex := Previous[OldIndex].ColorIndex;
      Result[I].Score := Previous[OldIndex].Score;
      Result[I].JokersLeft := Previous[OldIndex].JokersLeft;
    end
    else
    begin
      Tint := Result[I].ColorIndex;
      if (Tint < 0) or (Tint > High(UsedColors)) or UsedColors[Tint] then
      begin
        Tint := 1;
        while (Tint <= High(UsedColors)) and UsedColors[Tint] do Inc(Tint);
      end;
      if Tint <= High(UsedColors) then
      begin
        Result[I].ColorIndex := Tint;
        UsedColors[Tint] := true;
      end;
    end;
    Result[I].Players := Copy(Result[I].Players);
    LocalIndex := 0;
    for Member := 0 to High(Result[I].Players) do
      if Result[I].Players[Member].ParticipantId = '' then
      begin
        if OldIndex < 0 then Continue;
        while (LocalIndex < Length(Previous[OldIndex].Players)) and
              (Previous[OldIndex].Players[LocalIndex].ParticipantId <> '') do Inc(LocalIndex);
        if LocalIndex < Length(Previous[OldIndex].Players) then
        begin
          Result[I].Players[Member].TimesPlayed := Previous[OldIndex].Players[LocalIndex].TimesPlayed;
          Inc(LocalIndex);
        end;
      end
      else
        for OldTeam in Previous do
          for OldMember in OldTeam.Players do
            if OldMember.ParticipantId = Result[I].Players[Member].ParticipantId then
              Result[I].Players[Member].TimesPlayed := OldMember.TimesPlayed;
  end;
end;

end.
