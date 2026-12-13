# FT105 Fingerprint Driver Manager 3.0 for Windows

Portable Windows 10 and 11 x64 manager for the Microarray FT105 (USB 3274:8002).

- [Download portable ZIP](downloads/FT105-3.0-x64.zip)
- [Download standalone EXE](downloads/FT105.exe)
- [SHA256 checksums](downloads/SHA256SUMS)
- [English user guide](source/README-EN.txt)
- [Český návod](source/README-CZ.txt)
- [Build and maintenance guide](DEVELOPMENT.md)

Extract the portable ZIP to a writable folder and run FT105.exe from a
non-elevated session. Select Diagnostics (8) to inspect the installed
driver. Changing drivers requires explicit confirmation and Windows UAC.
The Microarray driver package is obtained separately by the Download option.

## License and source code

Copyright (C) 2026 Tomas Vafek.

The original FT105 manager code, tools, documentation
and icon are licensed under LGPL-2.1-or-later.

- [Complete license text](source/LICENSE)
- [Copyright and licensing notice](source/NOTICE.txt)
- [Third-party components and provenance](THIRD_PARTY.md)
- [Source code](source/)
- [Original validated release source](https://github.com/serafin88/ft105-libfprint/tree/d89ed836ede0f65da5a0e4311c3dca409b2b12ef/windows/3.0/source)

The proprietary Microarray driver is excluded from
the project license and must be obtained separately.
