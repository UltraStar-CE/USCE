# USCE Flatpak bundles

Starting with USCE 2026.12.1, these links follow the latest stable GitHub release.

- [Flatpak for x86-64](https://github.com/UltraStar-CE/USCE/releases/latest/download/USCE-linux-flatpak-x86_64.flatpak)
- [Flatpak for ARM64](https://github.com/UltraStar-CE/USCE/releases/latest/download/USCE-linux-flatpak-aarch64.flatpak)
- [SHA256SUMS](https://github.com/UltraStar-CE/USCE/releases/latest/download/SHA256SUMS)

Verify the download and install it. For example, on x86-64:

```sh
sha256sum --ignore-missing -c SHA256SUMS
flatpak install --user ./USCE-linux-flatpak-x86_64.flatpak
flatpak run io.github.ultrastar_ce.USCE
```

Add the Flathub runtime remote if `org.freedesktop.Platform` is missing.

## Test bundles

The [Flatpak bundle workflow](https://github.com/UltraStar-CE/USCE/actions/workflows/flatpak.yml) builds the checked-out USCE commit for x86-64 and ARM64. Download the artifact for your architecture and extract it.

```sh
sha256sum -c USCE-x86_64.flatpak.sha256
flatpak install --user ./USCE-x86_64.flatpak
flatpak run io.github.ultrastar_ce.USCE
```

## Songs and settings

Copy songs to `~/.usce/songs`. The Flatpak has read and write access to
`~/.usce` so it can share settings, scores and playlists with a native install.
Close one copy of USCE before starting the other.

Upgrading from a release that used `~/.var/app/io.github.ultrastar_ce.USCE/.usce`?
If only that private folder has a config or score database, it remains your active
profile. If both have profiles, the host profile wins. USCE reads songs in both
locations and does not copy, merge or delete profiles.

To use only specific folders for this run, pass `-songpath` once per folder.
Flatpak has read-only access to the desktop's Music directory.

```sh
flatpak run io.github.ultrastar_ce.USCE -songpath "$(xdg-user-dir MUSIC)/Karaoke"
```

The package uses SDL audio through PulseAudio or PipeWire's PulseAudio service.
It requests network access for optional phone microphones, companion views and
online features. Only the x86_64 build includes projectM visualizations and presets.

Select a webcam and enable its preview in USCE to request access through the
desktop's Camera portal. The desktop may remember your choice. This requires a
working Camera portal and PipeWire on the host.
To ask again after denying access, reset the camera permission in your desktop's
privacy settings. You can also reset this app's saved portal permissions with
`flatpak permission-reset io.github.ultrastar_ce.USCE`.

Gamepad users can grant access to Linux input devices for one launch using
Flatpak 1.15.6 or newer:

```sh
flatpak run --device=input io.github.ultrastar_ce.USCE
```

To build locally with Flatpak Builder:

```sh
flatpak remote-add --if-not-exists --user flathub https://dl.flathub.org/repo/flathub.flatpakrepo
python3 tools/bundle-themes.py flatpak-source > dists/flatpak/themes.generated.json
flatpak-builder --user --install-deps-from=flathub --repo=flatpak-repo build-flatpak dists/flatpak/io.github.ultrastar_ce.USCE.yml
flatpak build-bundle --runtime-repo=https://dl.flathub.org/repo/flathub.flatpakrepo flatpak-repo USCE.flatpak io.github.ultrastar_ce.USCE
```

The generated source uses the reviewed Themes commit in `themes.json`. For publication,
replace the local Git source with the matching USCE release tag and commit SHA.
