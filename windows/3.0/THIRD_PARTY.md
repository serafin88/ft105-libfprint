# Windows 3.0 - Component provenance and licensing

## FT105 Fingerprint Driver Manager

Copyright (C) 2026 Tomas Vafek.

License: LGPL-2.1-or-later.

The license covers the original project contributions,
including:

- PowerShell runtime scripts.
- C# launcher template.
- Build and testing tools.
- Bootstrap and deployment scripts.
- Project documentation.
- Application icon.

Existing copyright and license notices are retained.
The license declaration also covers original project
files without individual SPDX headers.

The validated runtime sources and launcher template
are preserved byte-for-byte to maintain release
integrity and correspondence with the published EXE.

See [LICENSE](source/LICENSE) and
[NOTICE.txt](source/NOTICE.txt).

## Application icon

File: source/Resources/FT105.ico

The icon was created with ChatGPT assistance
specifically for the FT105 project, as confirmed
by the project maintainer.

It is distributed under LGPL-2.1-or-later to the
extent that applicable rights permit.

## Microsoft Windows components

The manager uses Windows PowerShell 5.1,
.NET Framework and native Windows system APIs.

The build uses the Windows .NET Framework
C# compiler.

These Microsoft components are not relicensed
or separately redistributed by this project.

## Microarray fingerprint driver

Vendor: Microarray.
Validated driver version: 16.4.29.7.
Target USB ID: 3274:8002.

The original driver package and its contents
are proprietary third-party material.

Redistribution rights have not been established.
The package must not be included in the public
source repository or application distribution.

The manager obtains the package separately and
performs its existing integrity and validation checks.

The FT105 project license does not apply to
the proprietary driver or its contents.

## Review scope

This document records the maintainer's licensing
decision and the inspected release structure.
It does not constitute an independent legal audit.

Original third-party rights and notices remain
unaffected.
