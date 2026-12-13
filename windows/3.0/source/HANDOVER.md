# FT105 Fingerprint Driver Manager | WIN-V3-10-J6P.10k RC1
Windows PowerShell 5.1 x64, Windows 10/11. Development candidate only.
Use Development/Build.ps1 from an extracted source or built checkpoint in ordinary PowerShell.
Only a checkpoint containing BUILD.txt records a completed native RC1 build.
The standalone archive contains FT105.exe alone. Extract to a writable local folder.
Default host selection uses wt.exe if available. Use --conhost for the classic host.
The unchanged Help text identifies a development build. No driver files included.

## Windows evidence reported by the tester
J6P.9a-j passed. Initial missing Diagnostics journal in 9b did not repeat.
J6P.10a-d cancellation, UAC, IPC and malformed message tests passed.
10e-g protected staging, hashes, both process IDs, communication and cleanup passed.
10h rejected an invalid relative path. 10i initially expected five events instead of eight.
10i.2 replay and live confirmed three trusted-directory messages, approval rejection and exit 7.
10j replay passed full and interrupted journals with simulated postchecks.
10k uses the same six runtime scripts, v5 launcher and a single executable for both tests.
Build checks Diagnostics and Help only. Auto may use conhost when Terminal is absent.
No actual driver operation has been authorized. No publishing or push.

## Remaining
Check cross-drive relocation. With separate explicit approval only, test real driver operations,
recovery, final Windows Hello and FT9201 state. Follow README-TESTING.md.
Validate on native Windows 10 after Windows 11. Finish release docs and decide on signing.
No automatic reboot, no protected deployment changes. Preserve all integrity checks.
Use Czech communication, English UI, grouped tests and short clipboard output.

## J6P.11b RC2 progress candidate
RC1 passed Auto/Conhost, relocation C to H and 11a acquisition, check and diagnostics.
Windows build 26300, FT105 16.4.29.7 oem93.inf, two biometric drivers.
RC2 adds transfer progress in the portable menu and first menu timing. Build tests 1/2/8/0.
RC2 protected deployment and bootstrap hashes changed. Reverify independently before any use.
No deployment or driver changes authorized. Preserve RC1 and the 11a baseline.

## J6P.11c1 RC3 candidate
11c authorized one Install on RC2. Native 259 mapped to ALREADY_INSTALLED, backend 0.
Inventory unchanged. Worker logged -1 and returned 1, so transport correctly reported a mismatch.
RC3 explicitly sets and reads global LASTEXITCODE around backend dispatch. No validation removed.
Build.ps1 uses only ExitStub.ps1 for exit tests and RC3 Auto menu 8,9,0 for read-only checks.
The stub never goes into the portable ZIP. RC3 native driver operation has NOT been authorized.
Confirm Windows Hello on both readers. Any further Install requires separate permission.
All changed deployment and bootstrap pins require independent review before protected deployment.

## J6P.11d1 RC4 candidate
11c2 RC3 Install passed, ALREADY_INSTALLED native 259, backend and worker 0. Both readers worked.
11d Uninstall completed for oem93.inf. FT9201 still worked. RC3 exited 1 during menu refresh.
RC4 guards missing Data on PnP properties and clarifies already-installed message.
Build reads the previous RC3 Uninstall journal from the original Windows test folder.
Test only 8, 9 and 0, no UAC. Do not repeat removal. Restore requires explicit consent.

## J6P.11d2 RC5
RC4 verified prior removal, NO_DRIVER and menu stability, but menu displayed Unknown for problem code 0.
RC5 checks diagnostics only on ambiguous single-target menu state. Build expects FT105 connected
without a driver and checks actual menu values twice. Run only Diagnostics, Help, Exit.
No previous local logs required for RC5 build. No driver change authorized.

## J6P.12c RC6
Windows 10 console sizing and timing test. Supersedes RC5 build prerequisites. Installed FT105 (oem2.inf), Diagnostics, Help, Exit only. No driver changes. Windows 11 RC5 tests through 11i passed; Windows 10 RC5 showed oversized conhost width and insufficient rows.

## J6P.12e RC7
Transient non-activating startup window, then console status. No minimum display time. Interactive check on Windows 10 with oem2.inf: Diagnostics, Help and Exit only. All embedded resources unchanged from RC6.

## RC8 J6P.12g4
RC7 Windows 10 reinstall stopped after successful removal, two disconnected stale references, recovery copy retained. No automatic retry or cleanup. RC8 replays local RC7 report offline; build expects connected FT105 without driver. Diagnostics and Help only. Clear console after interactive confirmation. Live reinstall remains untested.

## 3.0
Release from RC8 with version text updated, same driver backend. Build smoke test expects the installed FT105. Previous removal replay passed on RC8 (2/2, 16/16).
