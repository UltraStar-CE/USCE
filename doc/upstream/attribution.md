# Source credit clarifications

The following notes distinguish contributions to UltraStar Deluxe from
changes made in USCE. Credit for upstream work does not imply participation
in USCE, review or endorsement. The original commits remain in the release
history.

- [macOS shortcuts](https://github.com/UltraStar-CE/USCE/pull/593).
  The author field on `638d3188` overstates the scope of complexlogic's
  contribution. They authored the [USDX shortcut change](https://redirect.github.com/UltraStar-Deluxe/USDX/pull/1536).
  USCE implemented its own modifier mapping, localized help lookup and
  integration with Party, search and the editor.
- [Linux ARM64 AppImage](https://github.com/UltraStar-CE/USCE/pull/564).
  The credit to basisbit on `5f5fa861` and `4f55bba9` covers the
  [upstream ARM64 and GLES work](https://redirect.github.com/UltraStar-Deluxe/USDX/pull/1526).
  USCE integrated it with the Debian Bookworm packaging and the existing
  experimental ARM workflow.
- [Microphone backends](https://github.com/UltraStar-CE/USCE/pull/624).
  The co-author trailer on `faf6d68a` credits basisbit's upstream
  [input backends](https://redirect.github.com/UltraStar-Deluxe/USDX/pull/1512),
  [ASIO channel labels](https://redirect.github.com/UltraStar-Deluxe/USDX/pull/1531)
  and [driver exclusion](https://redirect.github.com/UltraStar-Deluxe/USDX/pull/1540).
  USCE integrated them with phone routing, existing input assignments and
  per-slot timing.
