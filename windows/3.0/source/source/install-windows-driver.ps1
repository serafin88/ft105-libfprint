# SPDX-License-Identifier: LGPL-2.1-or-later
# Copyright (C) 2026 Tomas Vafek

[CmdletBinding()]
param(
    [string]$PackageDirectory,
    [switch]$Install
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$DriverVersion = '16.4.29.7'

$ExpectedFiles = @(
    @{
        Name = 'MicroarrayFingerprintDevice.dll'
        Size = 242840
        Hash = 'f069ed0db9b365e281255d962103d793bc811619276e15873c1025a9a30650fa'
    },
    @{
        Name = 'MicroarrayFingerprintDevice.inf'
        Size = 10906
        Hash = 'd6a7f78a23cb0723a4de835cc845f9443e4622c33d8d084e866ec339f2d95655'
    },
    @{
        Name = 'biometrics.cat'
        Size = 13160
        Hash = 'c7147fa1631f8c8733e8d6c1fc06a56058a0987e64ca954908a221c79d5dd0cb'
    },
    @{
        Name = 'MicroarrayFingerprintAdapter.dll'
        Size = 236160
        Hash = '309447451e7f6a7a020f11af9c2fa5fd6f88f6b0015e370d09af5c10f0f8a9cb'
    }
)

function Assert-SafeDirectoryChain {
    param(
        [string]$Path,
        [switch]$AllowMissing
    )

    $FullPath = [System.IO.Path]::GetFullPath($Path)

    if (
        [Environment]::OSVersion.Platform -eq
        [PlatformID]::Win32NT -and
        $FullPath -notmatch '^[A-Za-z]:\\'
    ) {
        throw [System.Security.SecurityException]::new('Unsupported directory path.')
    }

    $Current = [System.IO.DirectoryInfo]::new($FullPath)
    $Chain = @()

    while ($null -ne $Current) {
        $Chain = @($Current.FullName) + $Chain
        $Current = $Current.Parent
    }

    foreach ($Directory in $Chain) {
        try {
            $Item = Get-Item -LiteralPath $Directory `
                -Force -ErrorAction Stop
        }
        catch [System.Management.Automation.ItemNotFoundException] {
            if ($AllowMissing) {
                continue
            }

            throw
        }

        if ($Item.Attributes -band
            [System.IO.FileAttributes]::ReparsePoint) {
            throw [System.Security.SecurityException]::new("Unexpected reparse point: $Directory")
        }

        if (-not $Item.PSIsContainer) {
            throw [System.Security.SecurityException]::new("Not a directory: $Directory")
        }
    }
}

function Assert-RegularItem {
    param([string]$Path)

    $Item = Get-Item -LiteralPath $Path -Force

    if ($Item.Attributes -band
        [System.IO.FileAttributes]::ReparsePoint) {
        throw [System.Security.SecurityException]::new("Unexpected reparse point: $Path")
    }
}

function Assert-FileIdentity {
    param(
        [string]$Path,
        [long]$Size,
        [string]$Hash
    )

    Assert-RegularItem $Path

    $Item = Get-Item -LiteralPath $Path -Force

    if ($Item.PSIsContainer -or $Item.Length -ne $Size) {
        throw [System.IO.InvalidDataException]::new("Invalid file size or type: $Path")
    }

    $ActualHash = (
        Get-FileHash -LiteralPath $Path -Algorithm SHA256
    ).Hash

    if ($ActualHash -ne $Hash) {
        throw [System.IO.InvalidDataException]::new("SHA256 mismatch: $Path")
    }

    Write-Host "VERIFIED: $($Item.Name)"
}

function Assert-Package {
    param([string]$Directory)

    Assert-SafeDirectoryChain $Directory
    Assert-RegularItem $Directory

    if (-not (Test-Path -LiteralPath $Directory -PathType Container)) {
        throw [System.IO.InvalidDataException]::new("Invalid package directory.")
    }

    $Items = @(Get-ChildItem -LiteralPath $Directory -Force)

    if ($Items.Count -ne $ExpectedFiles.Count) {
        throw [System.IO.InvalidDataException]::new("Unexpected package inventory.")
    }

    foreach ($Entry in $ExpectedFiles) {
        $Matches = @(
            $Items | Where-Object {
                $_.Name -ceq $Entry.Name
            }
        )

        if ($Matches.Count -ne 1) {
            throw [System.IO.InvalidDataException]::new("Missing or unexpected file: $($Entry.Name)")
        }

        Assert-FileIdentity `
            -Path (Join-Path $Directory $Entry.Name) `
            -Size $Entry.Size `
            -Hash $Entry.Hash
    }

    Write-Host 'PACKAGE INTEGRITY: PASS'
}

function Assert-WindowsPlatform {
    if ([Environment]::OSVersion.Platform -ne [PlatformID]::Win32NT) {
        throw 'This utility requires Windows.'
    }

    if (-not [Environment]::Is64BitProcess -or
        $env:PROCESSOR_ARCHITECTURE -ne 'AMD64') {
        throw 'A native x64 PowerShell process is required.'
    }
}

function Assert-Administrator {
    $Identity = [Security.Principal.WindowsIdentity]::GetCurrent()

    try {
        $Principal = [Security.Principal.WindowsPrincipal]::new(
            $Identity
        )

        if (-not $Principal.IsInRole(
            [Security.Principal.WindowsBuiltInRole]::Administrator
        )) {
            throw [System.UnauthorizedAccessException]::new('Installation requires an elevated PowerShell session.')
        }
    }
    finally {
        $Identity.Dispose()
    }

    Write-Host 'ADMINISTRATOR CHECK: PASS'
}

function Assert-CatalogTrust {
    param([string]$Directory)

    $Catalog = Join-Path $Directory 'biometrics.cat'

    $Signature = Get-AuthenticodeSignature -LiteralPath $Catalog

    Write-Host "CATALOG SIGNATURE STATUS: $($Signature.Status)"

    if ($Signature.Status -ne 'Valid' -or
        $null -eq $Signature.SignerCertificate) {
        throw [System.IO.InvalidDataException]::new("Catalog trust validation failed: $($Signature.Status)")
    }

    Write-Host "SIGNER: $($Signature.SignerCertificate.Subject)"
    Write-Host 'CATALOG TRUST: PASS'
}


function Test-UnsafeDirectoryGrant {
    param(
        [string]$Sid,
        [string[]]$TrustedSids,
        [System.Security.AccessControl.FileSystemRights]$Rights,
        [bool]$InheritOnly,
        [bool]$Allow,
        [bool]$VolumeRoot
    )

    if ($InheritOnly -or -not $Allow -or $Sid -in $TrustedSids) {
        return $false
    }

    $Mask = (
        [System.Security.AccessControl.FileSystemRights]::Delete -bor
        [System.Security.AccessControl.FileSystemRights]::DeleteSubdirectoriesAndFiles -bor
        [System.Security.AccessControl.FileSystemRights]::ChangePermissions -bor
        [System.Security.AccessControl.FileSystemRights]::TakeOwnership -bor
        [System.Security.AccessControl.FileSystemRights]::WriteAttributes -bor
        [System.Security.AccessControl.FileSystemRights]::WriteExtendedAttributes
    )

    if (-not $VolumeRoot) {
        $Mask = $Mask -bor
            [System.Security.AccessControl.FileSystemRights]::Write
    }

    return (($Rights -band $Mask) -ne 0)
}

function Assert-TrustedDirectory {
    param([string]$Path)

    Assert-SafeDirectoryChain $Path

    $Current = Get-Item -LiteralPath $Path -Force

    $TrustedSids = @(
        'S-1-5-18',
        'S-1-5-32-544',
        'S-1-5-80-956008885-3418522649-1831038044-1853292631-2271478464'
    )

    while ($null -ne $Current) {
        Assert-RegularItem $Current.FullName

        $Acl = Get-Acl -LiteralPath $Current.FullName

        $Raw = [System.Security.AccessControl.RawSecurityDescriptor]::new(
            $Acl.GetSecurityDescriptorBinaryForm(), 0
        )

        if ($null -eq $Raw.DiscretionaryAcl) {
            throw [System.Security.SecurityException]::new(
                "Missing discretionary ACL: $($Current.FullName)"
            )
        }

        $Owner = $Acl.GetOwner(
            [Security.Principal.SecurityIdentifier]
        ).Value

        if ($Owner -notin $TrustedSids) {
            throw [System.Security.SecurityException]::new(
                "Untrusted directory owner: $Owner at $($Current.FullName)"
            )
        }

        $VolumeRoot = (
            $Current.FullName -eq
            [System.IO.Path]::GetPathRoot($Current.FullName)
        )

        $Rules = $Acl.GetAccessRules(
            $true,
            $true,
            [Security.Principal.SecurityIdentifier]
        )

        foreach ($Rule in $Rules) {
            $Unsafe = Test-UnsafeDirectoryGrant `
                -Sid $Rule.IdentityReference.Value `
                -TrustedSids $TrustedSids `
                -Rights $Rule.FileSystemRights `
                -InheritOnly ([bool](
                    $Rule.PropagationFlags -band
                    [Security.AccessControl.PropagationFlags]::InheritOnly
                )) `
                -Allow (
                    $Rule.AccessControlType -eq
                    [Security.AccessControl.AccessControlType]::Allow
                ) `
                -VolumeRoot $VolumeRoot

            if ($Unsafe) {
                throw [System.Security.SecurityException]::new(
                    "Untrusted directory write access: $($Rule.IdentityReference.Value) at $($Current.FullName)"
                )
            }
        }

        $Current = $Current.Parent
    }

    Write-Host "TRUSTED DIRECTORY: $Path"
}

function New-ProtectedStage {
    param([string]$Path)

    if (Test-Path -LiteralPath $Path) {
        throw [System.Security.SecurityException]::new('Installation staging path already exists.')
    }

    $Acl = [Security.AccessControl.DirectorySecurity]::new()

    $Acl.SetAccessRuleProtection($true, $false)

    $Administrators = [Security.Principal.SecurityIdentifier]::new(
        'S-1-5-32-544'
    )

    $Acl.SetOwner($Administrators)

    foreach ($Sid in @('S-1-5-18', 'S-1-5-32-544')) {
        $Identity = [Security.Principal.SecurityIdentifier]::new(
            $Sid
        )

        $Rule = [Security.AccessControl.FileSystemAccessRule]::new(
            $Identity,
            [Security.AccessControl.FileSystemRights]::FullControl,
            (
                [Security.AccessControl.InheritanceFlags]::ContainerInherit -bor
                [Security.AccessControl.InheritanceFlags]::ObjectInherit
            ),
            [Security.AccessControl.PropagationFlags]::None,
            [Security.AccessControl.AccessControlType]::Allow
        )

        $Acl.AddAccessRule($Rule)
    }

    if ($PSVersionTable.PSEdition -eq 'Desktop') {
        [System.IO.Directory]::CreateDirectory(
            $Path, $Acl
        ) | Out-Null
    }
    else {
        $Directory = [System.IO.DirectoryInfo]::new($Path)

        [System.IO.FileSystemAclExtensions]::Create(
            $Directory, $Acl
        )
    }

    Assert-TrustedDirectory $Path

    $ActualAcl = Get-Acl -LiteralPath $Path

    if (-not $ActualAcl.AreAccessRulesProtected) {
        throw [System.Security.SecurityException]::new('Installation staging ACL is not protected.')
    }

    if (@(Get-ChildItem -LiteralPath $Path -Force).Count -ne 0) {
        throw [System.Security.SecurityException]::new('Installation staging directory is not empty.')
    }

    Write-Host 'PROTECTED INSTALLATION STAGE: READY'
}

function Copy-VerifiedPackage {
    param(
        [string]$Source,
        [string]$Destination
    )

    Assert-Package $Source
    Assert-RegularItem $Destination

    foreach ($Entry in $ExpectedFiles) {
        $SourcePath = Join-Path $Source $Entry.Name
        $TargetPath = Join-Path $Destination $Entry.Name

        Assert-RegularItem $SourcePath

        $InputStream = $null
        $OutputStream = $null

        try {
            $InputStream = [System.IO.File]::Open(
                $SourcePath,
                [System.IO.FileMode]::Open,
                [System.IO.FileAccess]::Read,
                [System.IO.FileShare]::Read
            )

            if ($InputStream.Length -ne $Entry.Size) {
                throw [System.IO.InvalidDataException]::new("Source size changed: $($Entry.Name)")
            }

            $OutputStream = [System.IO.File]::Open(
                $TargetPath,
                [System.IO.FileMode]::CreateNew,
                [System.IO.FileAccess]::Write,
                [System.IO.FileShare]::None
            )

            $Buffer = New-Object byte[] 8192
            $Total = 0

            while (($Count = $InputStream.Read(
                $Buffer, 0, $Buffer.Length
            )) -gt 0) {
                $Total += $Count

                if ($Total -gt $Entry.Size) {
                    throw [System.IO.InvalidDataException]::new("Copy size limit exceeded: $($Entry.Name)")
                }

                $OutputStream.Write($Buffer, 0, $Count)
            }

            if ($Total -ne $Entry.Size) {
                throw [System.IO.InvalidDataException]::new("Incomplete file copy: $($Entry.Name)")
            }
        }
        finally {
            if ($null -ne $OutputStream) {
                $OutputStream.Dispose()
            }

            if ($null -ne $InputStream) {
                $InputStream.Dispose()
            }
        }
    }

    Assert-Package $Destination

    Write-Host 'STAGED PACKAGE INTEGRITY: PASS'
}

function Get-InstallOutcome {
    param([int]$Code)

    switch ($Code) {
        0 {
            return 'OPERATION_COMPLETED'
        }
        259 {
            return 'NO_MATCH_OR_BETTER_DRIVER'
        }
        3010 {
            return 'REBOOT_REQUIRED'
        }
        1641 {
            return 'UNEXPECTED_REBOOT_INITIATED'
        }
        default {
            return 'FAILED'
        }
    }
}


function Resolve-VerifiedInstallOutcome {
    param(
        [int]$Code,

        [ValidateSet(
            'EXPECTED_DRIVER',
            'OTHER_OR_UNVERIFIED',
            'NO_DRIVER',
            'INCONSISTENT',
            'UNKNOWN',
            'NO_CONNECTED_DEVICE',
            'MULTIPLE_DEVICES'
        )]
        [string]$BeforeBinding = 'UNKNOWN',

        [ValidateSet(
            'EXPECTED_DRIVER',
            'OTHER_OR_UNVERIFIED',
            'NO_DRIVER',
            'INCONSISTENT',
            'UNKNOWN',
            'NO_CONNECTED_DEVICE',
            'MULTIPLE_DEVICES'
        )]
        [string]$AfterBinding = 'UNKNOWN',

        [bool]$SameTarget = $false
    )

    $Outcome = 'FAILED'
    $ResultCode = 1

    switch ($Code) {
        0 {
            $Outcome = 'INSTALLATION_NOT_VERIFIED'
            $ResultCode = 4

            if (
                $SameTarget -and
                $AfterBinding -eq 'EXPECTED_DRIVER'
            ) {
                if ($BeforeBinding -eq 'EXPECTED_DRIVER') {
                    $Outcome = 'ALREADY_INSTALLED'
                    $ResultCode = 0
                }
                elseif ($BeforeBinding -in @('OTHER_OR_UNVERIFIED', 'NO_DRIVER')) {
                    $Outcome = 'INSTALLATION_COMPLETED'
                    $ResultCode = 0
                }
            }
        }

        259 {
            $Outcome = 'INSTALLATION_NOT_VERIFIED'
            $ResultCode = 4

            if ($AfterBinding -eq 'NO_CONNECTED_DEVICE') {
                $Outcome = 'DEVICE_NOT_MATCHED'
                $ResultCode = 3
            }
            elseif (
                $SameTarget -and
                $BeforeBinding -eq 'EXPECTED_DRIVER' -and
                $AfterBinding -eq 'EXPECTED_DRIVER'
            ) {
                $Outcome = 'ALREADY_INSTALLED'
                $ResultCode = 0
            }
        }

        3010 {
            $Outcome = 'REBOOT_REQUIRED'
            $ResultCode = 9
        }

        1641 {
            $Outcome = 'UNEXPECTED_REBOOT_INITIATED'
            $ResultCode = 1
        }
    }

    return [PSCustomObject]@{
        Outcome = $Outcome
        ExitCode = $ResultCode
        NativeExitCode = $Code
        BeforeBinding = $BeforeBinding
        AfterBinding = $AfterBinding
        SameTarget = $SameTarget
    }
}


# Embedded diagnostic implementation.
# Source SHA256:
# 00aed221a35f939ca1014defbd99ae3406a6677873c120897cbcfd68abe5a602

function Get-InstallerDiagnosticReport {
    $Output = @(& {
<#
.SYNOPSIS
    Inspect FT105 device and driver information.

.DESCRIPTION
    Read-only device diagnostics for Windows.
    No driver installation or removal is performed.
#>

[CmdletBinding()]
param(
    [switch]$Status
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$TargetPattern = '^USB\\VID_3274&PID_8002&MI_02\\'
$ExpectedVersion = '16.4.29.7'

function Get-ReportedProperty {
    param(
        [hashtable]$Properties,
        [string]$Key
    )

    if ($Properties.ContainsKey($Key)) {
        return $Properties[$Key]
    }

    return $null
}

function Get-TargetDeviceInventory {
    $AllDevices = @(Get-PnpDevice -ErrorAction Stop)

    $PresentDevices = @(
        Get-PnpDevice -PresentOnly -ErrorAction Stop
    )

    $Targets = @(
        $AllDevices |
        Where-Object {
            $_.InstanceId -match $TargetPattern
        }
    )

    $PresentIds = @(
        $PresentDevices |
        Where-Object {
            $_.InstanceId -match $TargetPattern
        } |
        ForEach-Object {
            $_.InstanceId
        }
    )

    foreach ($Id in $PresentIds) {
        if ($Id -notin @($Targets | ForEach-Object {
            $_.InstanceId
        })) {
            throw 'Device inventory changed during enumeration.'
        }
    }

    foreach ($Device in $Targets) {
        $Properties = @{}
        $QueryError = $null

        try {
            $Items = @(
                Get-PnpDeviceProperty `
                    -InstanceId $Device.InstanceId `
                    -ErrorAction Stop
            )

            foreach ($Item in $Items) {
                $Properties[$Item.KeyName] = $Item.Data
            }
        }
        catch {
            $QueryError = $_.Exception.Message
        }

        $Inf = Get-ReportedProperty `
            $Properties 'DEVPKEY_Device_DriverInfPath'

        $Version = Get-ReportedProperty `
            $Properties 'DEVPKEY_Device_DriverVersion'

        $Date = Get-ReportedProperty `
            $Properties 'DEVPKEY_Device_DriverDate'

        $Provider = Get-ReportedProperty `
            $Properties 'DEVPKEY_Device_DriverProvider'

        $ProblemCode = Get-ReportedProperty `
            $Properties 'DEVPKEY_Device_ProblemCode'

        $HardwareIds = @(
            Get-ReportedProperty `
                $Properties 'DEVPKEY_Device_HardwareIds'
        )

        $PropertyState = 'REPORTED'

        if ($null -ne $QueryError) {
            $PropertyState = 'UNKNOWN'
        }

        $VersionState = 'UNKNOWN'

        if (
            $null -eq $QueryError -and
            -not [string]::IsNullOrWhiteSpace($Version)
        ) {
            if ($Version -eq $ExpectedVersion) {
                $VersionState = 'MATCH'
            }
            else {
                $VersionState = 'DIFFERENT'
            }
        }

        [PSCustomObject][ordered]@{
            InstanceId = $Device.InstanceId
            FriendlyName = $Device.FriendlyName
            Present = ($Device.InstanceId -in $PresentIds)
            DeviceStatus = $Device.Status
            ProblemCode = $ProblemCode
            HardwareIds = $HardwareIds
            ReportedInf = $Inf
            ReportedVersion = $Version
            ReportedDate = $Date
            ReportedProvider = $Provider
            VersionComparison = $VersionState
            PropertyState = $PropertyState
            QueryError = $QueryError
            PackageIdentityVerified = $false
            BindingState = 'UNKNOWN' 
        }
    }
}


function Get-DriverStoreInfPath {
    param([string]$PublishedInf)

    if ($PublishedInf -notmatch '^oem[0-9]+\.inf$') {
        throw 'Invalid published INF name.'
    }

    if (-not ('FT105.SetupApi' -as [type])) {
        Add-Type -TypeDefinition @"
using System;
using System.Text;
using System.Runtime.InteropServices;

namespace FT105 {
    public static class SetupApi {
        [DllImport("setupapi.dll",
            CharSet = CharSet.Unicode,
            ExactSpelling = true,
            SetLastError = true)]
        [return: MarshalAs(UnmanagedType.Bool)]
        public static extern bool
            SetupGetInfDriverStoreLocationW(
                string FileName,
                IntPtr AlternatePlatformInfo,
                IntPtr LocaleName,
                StringBuilder ReturnBuffer,
                uint ReturnBufferSize,
                out uint RequiredSize
            );
    }
}
"@
    }

    $Buffer = [System.Text.StringBuilder]::new(32768)
    [uint32]$Required = 0

    $Success = [FT105.SetupApi]::SetupGetInfDriverStoreLocationW(
        $PublishedInf,
        [IntPtr]::Zero,
        [IntPtr]::Zero,
        $Buffer,
        [uint32]$Buffer.Capacity,
        [ref]$Required
    )

    if (-not $Success) {
        $Code = [Runtime.InteropServices.Marshal]::GetLastWin32Error()

        throw "SetupAPI lookup failed: $Code"
    }

    return $Buffer.ToString()
}

function Test-DriverStorePackage {
    param(
        [string]$InfPath,
        [string]$Root = (Join-Path (
            [Environment]::SystemDirectory
        ) 'DriverStore\FileRepository')
    )

    $Root = [System.IO.Path]::GetFullPath($Root)
    $FullPath = [System.IO.Path]::GetFullPath($InfPath)

    if (-not $FullPath.StartsWith(
        $Root + [System.IO.Path]::DirectorySeparatorChar,
        [StringComparison]::OrdinalIgnoreCase
    )) {
        throw 'Unexpected Driver Store path.'
    }

    if (
        [System.IO.Path]::GetFileName($FullPath) -ne
        'MicroarrayFingerprintDevice.inf'
    ) {
        throw 'Unexpected original INF name.'
    }

    $Directory = [System.IO.Path]::GetDirectoryName(
        $FullPath
    )

    $ExpectedHashes = @{
        'MicroarrayFingerprintDevice.inf' =
            'd6a7f78a23cb0723a4de835cc845f9443e4622c33d8d084e866ec339f2d95655'

        'MicroarrayFingerprintDevice.dll' =
            'f069ed0db9b365e281255d962103d793bc811619276e15873c1025a9a30650fa'

        'MicroarrayFingerprintAdapter.dll' =
            '309447451e7f6a7a020f11af9c2fa5fd6f88f6b0015e370d09af5c10f0f8a9cb'

        'biometrics.cat' =
            'c7147fa1631f8c8733e8d6c1fc06a56058a0987e64ca954908a221c79d5dd0cb'
    }

    foreach ($Name in $ExpectedHashes.Keys) {
        $File = Join-Path $Directory $Name
        $Item = Get-Item -LiteralPath $File -Force

        if (
            $Item.PSIsContainer -or
            ($Item.Attributes -band
                [System.IO.FileAttributes]::ReparsePoint)
        ) {
            throw "Unexpected Driver Store item: $File"
        }

        $Hash = (
            Get-FileHash -LiteralPath $File -Algorithm SHA256
        ).Hash

        if ($Hash -ne $ExpectedHashes[$Name]) {
            throw "Driver Store file identity mismatch: $Name"
        }
    }

    return $true
}

function Get-TargetDriverStoreInventory {
    param(
        [string]$InfDirectory = (Join-Path (
            [Environment]::GetFolderPath('Windows')
        ) 'INF'),
        [string]$StoreRoot = (Join-Path (
            [Environment]::SystemDirectory
        ) 'DriverStore\FileRepository')
    )

    $ExpectedInfHash =
        'd6a7f78a23cb0723a4de835cc845f9443e4622c33d8d084e866ec339f2d95655'

    $Packages = @(
        foreach ($File in Get-ChildItem `
            -LiteralPath $InfDirectory `
            -Filter 'oem*.inf' -File -Force) {

            if ($File.Name -notmatch '^oem[0-9]+\.inf$') {
                continue
            }

            if ($File.Attributes -band
                [System.IO.FileAttributes]::ReparsePoint) {
                throw 'Unexpected published INF reparse point.'
            }

            if ($File.Length -ne 10906) {
                continue
            }

            $Hash = (
                Get-FileHash `
                    -LiteralPath $File.FullName `
                    -Algorithm SHA256
            ).Hash

            if ($Hash -ne $ExpectedInfHash) {
                continue
            }

            $StoreInf = $null
            $Verified = $false
            $QueryError = $null

            try {
                $StoreInf = Get-DriverStoreInfPath $File.Name
                $Verified = Test-DriverStorePackage $StoreInf -Root $StoreRoot
            }
            catch {
                $QueryError = $_.Exception.Message
            }

            [PSCustomObject][ordered]@{
                PublishedInf = $File.Name
                StoreInfPath = $StoreInf
                PackageIdentityVerified = $Verified
                QueryError = $QueryError
            }
        }
    )

    return $Packages
}



function Get-TargetBindingState {
    param(
        [PSCustomObject]$Device,
        [string]$StoreState
    )

    if (
        $Device.Present -eq $true -and
        $Device.PropertyState -eq 'REPORTED' -and
        $null -eq $Device.QueryError -and
        $StoreState -in @('NO_EXACT_MATCH', 'EXPECTED_PACKAGE', 'MULTIPLE_PACKAGES') -and
        $Device.PackageIdentityVerified -is [bool] -and
        -not $Device.PackageIdentityVerified -and
        [string]::IsNullOrWhiteSpace($Device.ReportedInf) -and
        [string]::IsNullOrWhiteSpace($Device.ReportedVersion) -and
        [string]::IsNullOrWhiteSpace($Device.ReportedProvider) -and
        $null -eq $Device.ReportedDate -and
        $Device.VersionComparison -eq 'UNKNOWN'
    ) {
        return 'NO_DRIVER'
    }

    if (-not $Device.Present) {
        return 'NOT_APPLICABLE'
    }

    if (
        $Device.PropertyState -ne 'REPORTED' -or
        $StoreState -eq 'UNKNOWN' -or
        [string]::IsNullOrWhiteSpace($Device.ReportedInf)
    ) {
        return 'UNKNOWN'
    }

    if (-not $Device.PackageIdentityVerified) {
        return 'OTHER_OR_UNVERIFIED'
    }

    if ($Device.VersionComparison -eq 'DIFFERENT') {
        return 'INCONSISTENT'
    }

    if (
        $Device.VersionComparison -ne 'MATCH' -or
        $Device.ReportedDate -isnot [datetime]
    ) {
        return 'UNKNOWN'
    }

    if ($Device.ReportedDate.Date -ne [datetime]'2021-11-05') {
        return 'INCONSISTENT'
    }

    return 'EXPECTED_DRIVER'
}


if (
    [Environment]::OSVersion.Platform -ne
    [PlatformID]::Win32NT
) {
    Write-Host 'ERROR: Windows platform required.'
    return
}

try {
    $Devices = @(Get-TargetDeviceInventory)

    $Connected = @(
        $Devices | Where-Object { $_.Present }
    )

    $Presence = 'NOT_FOUND'

    if ($Connected.Count -gt 1) {
        $Presence = 'MULTIPLE_DEVICES'
    }
    elseif ($Connected.Count -eq 1) {
        $Presence = 'CONNECTED'
    }
    elseif ($Devices.Count -gt 0) {
        $Presence = 'DISCONNECTED'
    }

    $FailedQueries = @(
        $Devices |
        Where-Object {
            $_.PropertyState -eq 'UNKNOWN'
        }
    )

    $StorePackages = @()
    $StoreError = $null
    $StoreState = 'UNKNOWN'

    try {
        $StorePackages = @(Get-TargetDriverStoreInventory)

        $Verified = @(
            $StorePackages |
            Where-Object PackageIdentityVerified
        )

        $Unverified = @(
            $StorePackages |
            Where-Object {
                -not $_.PackageIdentityVerified
            }
        )

        if ($Unverified.Count -gt 0) {
            $StoreState = 'UNKNOWN'
        }
        elseif ($Verified.Count -gt 1) {
            $StoreState = 'MULTIPLE_PACKAGES'
        }
        elseif ($Verified.Count -eq 1) {
            $StoreState = 'EXPECTED_PACKAGE'
        }
        else {
            $StoreState = 'NO_EXACT_MATCH'
        }

        foreach ($Device in $Devices) {
            if ($Device.PropertyState -ne 'REPORTED') {
                continue
            }

            $Matches = @(
                $Verified |
                Where-Object {
                    $_.PublishedInf -eq $Device.ReportedInf
                }
            )

            $Device.PackageIdentityVerified = (
                $Matches.Count -eq 1
            )
        }
    }
    catch {
        $StoreError = $_.Exception.Message
        $StoreState = 'UNKNOWN'

        foreach ($Device in $Devices) {
            $Device.PackageIdentityVerified = $false
        }
    }

    foreach ($Device in $Devices) {
        $Device.BindingState = Get-TargetBindingState `
            -Device $Device `
            -StoreState $StoreState
    }

    $ExitCode = 0

    if ($StoreState -eq 'UNKNOWN') {
        $ExitCode = 4
    }

    if ($FailedQueries.Count -gt 0) {
        $ExitCode = 4
    }

    $Result = [PSCustomObject][ordered]@{
        Operation = 'DIAGNOSTICS'
        ExitCode = $ExitCode
        DevicePresence = $Presence
        KnownDeviceCount = $Devices.Count
        ConnectedDeviceCount = $Connected.Count
        ExpectedDriverVersion = $ExpectedVersion
        DriverStoreState = $StoreState
        DriverStorePackages = $StorePackages
        DriverStoreError = $StoreError
        Devices = $Devices
        SystemModified = $false
    }

    $Result | ConvertTo-Json -Depth 6

    return
}
catch {
    Write-Host "ERROR: $($_.Exception.Message)"
    return
}
    })

    if ($Output.Count -eq 0) {
        throw 'Diagnostic report unavailable.'
    }

    return (
        ($Output -join "`n") |
        ConvertFrom-Json -ErrorAction Stop
    )
}

function ConvertTo-InstallerBindingSnapshot {
    param([object]$Report)

    $Snapshot = [PSCustomObject]@{
        BindingState = 'UNKNOWN'
        InstanceId = $null
    }

    try {
        if (
            $null -eq $Report -or
            $Report.Operation -ne 'DIAGNOSTICS' -or
            $Report.ExitCode -ne 0 -or
            $Report.DriverStoreState -eq 'UNKNOWN'
        ) {
            return $Snapshot
        }

        $Devices = @($Report.Devices)

        if ($Devices.Count -ne $Report.KnownDeviceCount) {
            return $Snapshot
        }

        foreach ($Device in $Devices) {
            if (
                $Device.Present -isnot [bool] -or
                $Device.InstanceId -notmatch
                    '^USB\\VID_3274&PID_8002&MI_02\\'
            ) {
                return $Snapshot
            }
        }

        $Connected = @(
            $Devices | Where-Object { $_.Present }
        )

        if ($Connected.Count -ne $Report.ConnectedDeviceCount) {
            return $Snapshot
        }

        if ($Connected.Count -eq 0) {
            if ($Report.DevicePresence -in @(
                'NOT_FOUND', 'DISCONNECTED'
            )) {
                $Snapshot.BindingState = 'NO_CONNECTED_DEVICE'
            }

            return $Snapshot
        }

        if ($Connected.Count -gt 1) {
            if ($Report.DevicePresence -eq 'MULTIPLE_DEVICES') {
                $Snapshot.BindingState = 'MULTIPLE_DEVICES'
            }

            return $Snapshot
        }

        if ($Report.DevicePresence -ne 'CONNECTED') {
            return $Snapshot
        }

        $Device = $Connected[0]
        $Snapshot.InstanceId = $Device.InstanceId

        if ($Device.BindingState -notin @(
            'EXPECTED_DRIVER',
            'OTHER_OR_UNVERIFIED',
            'NO_DRIVER',
            'INCONSISTENT',
            'UNKNOWN'
        )) {
            return $Snapshot
        }

        if ($Device.BindingState -eq 'EXPECTED_DRIVER') {
            if (
                $Device.PackageIdentityVerified -isnot [bool] -or
                -not $Device.PackageIdentityVerified -or
                $Report.DriverStoreState -notin @(
                    'EXPECTED_PACKAGE', 'MULTIPLE_PACKAGES'
                )
            ) {
                return $Snapshot
            }
        }

        $Snapshot.BindingState = $Device.BindingState
    }
    catch {
        Write-Warning 'Diagnostic report could not be interpreted.'
    }

    return $Snapshot
}

function Get-InstallerBindingSnapshot {
    try {
        return (
            ConvertTo-InstallerBindingSnapshot `
                -Report (Get-InstallerDiagnosticReport)
        )
    }
    catch {
        Write-Warning "Diagnostic query failed: $($_.Exception.Message)"

        return [PSCustomObject]@{
            BindingState = 'UNKNOWN'
            InstanceId = $null
        }
    }
}

function Invoke-PnpInstall {
    param([string]$Directory)

    $PnpUtil = Join-Path (
        [Environment]::SystemDirectory
    ) 'pnputil.exe'

    Assert-RegularItem $PnpUtil

    $Inf = Join-Path $Directory 'MicroarrayFingerprintDevice.inf'

    Write-Host 'INSTALLATION BACKEND: Windows PnPUtil'
    Write-Host "INSTALLATION INF: $Inf"

    Assert-TrustedDirectory $Directory
    Assert-CatalogTrust $Directory
    Assert-Package $Directory

    $Info = [Diagnostics.ProcessStartInfo]::new()
    $Info.FileName = $PnpUtil
    $Info.Arguments = '/add-driver "{0}" /install' -f $Inf
    $Info.UseShellExecute = $false
    $Info.CreateNoWindow = $true
    $Info.RedirectStandardOutput = $true
    $Info.RedirectStandardError = $true

    $Process = [Diagnostics.Process]::Start($Info)

    try {
        $OutputTask = $Process.StandardOutput.ReadToEndAsync()
        $ErrorTask = $Process.StandardError.ReadToEndAsync()
        $Process.WaitForExit()

        $Output = $OutputTask.GetAwaiter().GetResult()
        $Errors = $ErrorTask.GetAwaiter().GetResult()

        if (-not [string]::IsNullOrWhiteSpace($Output)) {
            Write-Host ("PNPUTIL STDOUT:" + [Environment]::NewLine + $Output)
        }

        if (-not [string]::IsNullOrWhiteSpace($Errors)) {
            Write-Host ("PNPUTIL STDERR:" + [Environment]::NewLine + $Errors)
        }

        Write-Host "PNPUTIL EXIT CODE: $($Process.ExitCode)"
        return [int]$Process.ExitCode
    }
    finally {
        $Process.Dispose()
    }
}

function Remove-ProtectedStage {
    param([string]$Path)

    Assert-TrustedDirectory $Path

    foreach ($Entry in $ExpectedFiles) {
        $File = Join-Path $Path $Entry.Name

        if (Test-Path -LiteralPath $File) {
            Assert-RegularItem $File
            [System.IO.File]::Delete($File)
        }
    }

    [System.IO.Directory]::Delete($Path, $false)

    Write-Host 'INSTALLATION STAGING CLEANUP: PASS'
}

function Get-InstallerExitCode {
    param(
        [System.Management.Automation.ErrorRecord]$Failure,
        [string]$Phase
    )

    $Exception = $Failure.Exception

    while ($null -ne $Exception) {
        if ($Exception -is [System.UnauthorizedAccessException]) {
            return 5
        }

        if ($Exception -is [System.Security.SecurityException]) {
            return 7
        }

        if ($Exception -is [System.IO.InvalidDataException]) {
            return 4
        }

        if ($Phase -eq 'PATH' -and (
            $Exception -is [System.ArgumentException] -or
            $Exception -is [System.NotSupportedException] -or
            $Exception -is [System.IO.PathTooLongException]
        )) {
            return 2
        }

        if ($Exception -is [System.IO.FileNotFoundException] -or
            $Exception -is [System.IO.DirectoryNotFoundException] -or
            $Exception -is [System.Management.Automation.ItemNotFoundException]) {
            if ($Phase -eq 'SOURCE') {
                return 3
            }

            if ($Phase -eq 'VERIFY') {
                return 4
            }
        }

        $Exception = $Exception.InnerException
    }

    return 1
}


# SPDX-License-Identifier: LGPL-2.1-or-later
# Copyright (C) 2026 Tomas Vafek

function New-FT105OperationMutex {
    if (
        [Environment]::OSVersion.Platform -ne
            [PlatformID]::Win32NT
    ) {
        throw 'Windows operation mutex requires Windows.'
    }

    $Name = 'Global\FT105.WindowsDriver.V3'

    $Rights = (
        [Security.AccessControl.MutexRights]::Synchronize -bor
        [Security.AccessControl.MutexRights]::Modify
    )

    if ($PSVersionTable.PSEdition -eq 'Desktop') {
        try {
            return [Threading.Mutex]::OpenExisting(
                $Name, $Rights
            )
        }
        catch [Threading.WaitHandleCannotBeOpenedException] {
            # No existing mutex was available.
        }
    }
    else {
        Add-Type -AssemblyName System.Threading.AccessControl

        try {
            return [Threading.MutexAcl]::OpenExisting(
                $Name, $Rights
            )
        }
        catch [Threading.WaitHandleCannotBeOpenedException] {
            # No existing mutex was available.
        }
    }

    $Security = [Security.AccessControl.MutexSecurity]::new()

    $Security.SetAccessRuleProtection($true, $false)

    $Identity = [Security.Principal.WindowsIdentity]::GetCurrent()

    try {
        $OwnerSid = $Identity.User.Value
    }
    finally {
        $Identity.Dispose()
    }

    foreach ($Sid in @(
        'S-1-5-18',
        'S-1-5-32-544',
        $OwnerSid
    ) | Select-Object -Unique) {
        $Rule = [Security.AccessControl.MutexAccessRule]::new(
            [Security.Principal.SecurityIdentifier]::new($Sid),
            [Security.AccessControl.MutexRights]::FullControl,
            [Security.AccessControl.AccessControlType]::Allow
        )

        $Security.AddAccessRule($Rule)
    }

    $UserRule = [Security.AccessControl.MutexAccessRule]::new(
        [Security.Principal.SecurityIdentifier]::new('S-1-5-11'),
        $Rights,
        [Security.AccessControl.AccessControlType]::Allow
    )

    $Security.AddAccessRule($UserRule)

    $Created = $false

    if ($PSVersionTable.PSEdition -eq 'Desktop') {
        return [Threading.Mutex]::new(
            $false, $Name, [ref]$Created, $Security
        )
    }

    return [Threading.MutexAcl]::Create(
        $false, $Name, [ref]$Created, $Security
    )
}

function Enter-FT105OperationMutex {
    param(
        [Parameter(Mandatory)]
        [Threading.Mutex]$Mutex
    )

    $Acquired = $false

    try {
        try {
            $Acquired = $Mutex.WaitOne(0)
        }
        catch {
            if (
                $_.Exception.GetBaseException() -is
                    [Threading.AbandonedMutexException]
            ) {
                $Acquired = $true

                throw [InvalidOperationException]::new(
                    'FT105_OPERATION_ABANDONED'
                )
            }

            throw
        }

        if (-not $Acquired) {
            throw [InvalidOperationException]::new(
                'FT105_OPERATION_BUSY'
            )
        }

        return $Mutex
    }
    catch {
        try {
            if ($Acquired) {
                $Mutex.ReleaseMutex()
            }
        }
        finally {
            $Mutex.Dispose()
        }

        throw
    }
}

function Exit-FT105OperationMutex {
    param(
        [Parameter(Mandatory)]
        [Threading.Mutex]$Mutex
    )

    try {
        $Mutex.ReleaseMutex()
    }
    finally {
        $Mutex.Dispose()
    }
}

$FT105OperationMutex = $null

try {

$ExitCode = 1
$Phase = 'INITIALIZE'
$Source = $null
$NativeExitCode = $null
$BeforeSnapshot = $null
$AfterSnapshot = $null
$SameTarget = $false
$InstallOutcome = 'NOT_ATTEMPTED'
$InstallationAttempted = $false
$PrimaryError = $null
$CleanupError = $null
$CleanupState = 'NOT_REQUIRED'
$Stage = $null
$CleanupAllowed = $false

try {
    Write-Host '===== FT105 WINDOWS DRIVER INSTALLER ====='
    Write-Host "DRIVER VERSION: $DriverVersion"

    Assert-WindowsPlatform

    if ($Install) {
        $Phase = 'AUTHORIZATION'
        Assert-Administrator

        if (
            [Environment]::OSVersion.Platform -eq
                [PlatformID]::Win32NT
        ) {
            $Phase = 'LOCK'

            $FT105OperationMutex = Enter-FT105OperationMutex `
                -Mutex (New-FT105OperationMutex)

            $Phase = 'AUTHORIZATION'
        }

        Write-Host 'MODE: INSTALL'
    }
    else {
        Write-Host 'MODE: CHECK ONLY'
    }

    if ([string]::IsNullOrWhiteSpace($PackageDirectory)) {
        $LocalAppData = [Environment]::GetFolderPath(
            'LocalApplicationData'
        )

        if ([string]::IsNullOrWhiteSpace($LocalAppData)) {
            throw 'Local application data directory unavailable.'
        }

        $PackageDirectory = Join-Path $LocalAppData `
            "FT105\WindowsDriver\$DriverVersion"
    }

    $Phase = 'PATH'

    $Source = [System.IO.Path]::GetFullPath(
        $PackageDirectory
    )

    Write-Host "PACKAGE SOURCE: $Source"

    $Phase = 'SOURCE'

    if ($Source -eq [System.IO.Path]::GetPathRoot($Source)) {
        throw [System.Security.SecurityException]::new(
            'Root directory cannot be a package source.'
        )
    }

    Assert-SafeDirectoryChain $Source

    if (-not $Install) {
        $Phase = 'VERIFY'

        Assert-Package $Source
        Assert-CatalogTrust $Source

        Write-Host 'PACKAGE CHECK: PASS'
        Write-Host 'No changes were made to installed drivers.'

        $InstallOutcome = 'PACKAGE_CHECK_COMPLETED'
        $Phase = 'COMPLETE'
        $ExitCode = 0
    }
    else {
        Write-Information -Tags FT105Stage -MessageData 'PREPARE_PACKAGE' -InformationAction SilentlyContinue; $Phase = 'STAGING'

        $Parent = [Environment]::GetFolderPath('ProgramFiles')

        if ([string]::IsNullOrWhiteSpace($Parent)) {
            throw 'Protected installation parent unavailable.'
        }

        Assert-TrustedDirectory $Parent

        $Stage = Join-Path $Parent (
            '.ft105-install-' +
            [Guid]::NewGuid().ToString('N')
        )

        New-ProtectedStage $Stage

        $CleanupAllowed = $true

        $Phase = 'VERIFY'

        Copy-VerifiedPackage `
            -Source $Source `
            -Destination $Stage

        Assert-CatalogTrust $Stage
        Assert-Package $Stage

        $Phase = 'PRE_INSTALL_DIAGNOSTICS'

        $BeforeSnapshot = Get-InstallerBindingSnapshot

        Write-Host "BEFORE BINDING: $($BeforeSnapshot.BindingState)"

        $Phase = 'INSTALL'
        $InstallationAttempted = $true
        $InstallOutcome = 'INSTALLATION_NOT_VERIFIED'

        Write-Information -Tags FT105Stage -MessageData 'INSTALL' -InformationAction SilentlyContinue; $NativeExitCode = Invoke-PnpInstall $Stage

        Write-Host "PNPUTIL EXIT CODE: $NativeExitCode"

        Write-Information -Tags FT105Stage -MessageData 'VERIFY_INSTALL' -InformationAction SilentlyContinue; $Phase = 'POST_INSTALL_DIAGNOSTICS'

        $AfterSnapshot = Get-InstallerBindingSnapshot

        Write-Host "AFTER BINDING: $($AfterSnapshot.BindingState)"

        $SameTarget = (
            -not [string]::IsNullOrWhiteSpace(
                $BeforeSnapshot.InstanceId
            ) -and
            -not [string]::IsNullOrWhiteSpace(
                $AfterSnapshot.InstanceId
            ) -and
            [string]::Equals(
                $BeforeSnapshot.InstanceId,
                $AfterSnapshot.InstanceId,
                [StringComparison]::OrdinalIgnoreCase
            )
        )

        $VerifiedOutcome = Resolve-VerifiedInstallOutcome `
            -Code $NativeExitCode `
            -BeforeBinding $BeforeSnapshot.BindingState `
            -AfterBinding $AfterSnapshot.BindingState `
            -SameTarget $SameTarget

        $ExitCode = $VerifiedOutcome.ExitCode
        $InstallOutcome = $VerifiedOutcome.Outcome
        $Phase = 'COMPLETE'

        Write-Host "SAME TARGET: $SameTarget"
        Write-Host "VERIFIED INSTALL OUTCOME: $($VerifiedOutcome.Outcome)"

        if ($ExitCode -eq 0) {
            Write-Host 'Expected driver binding verified.'
            Write-Host 'Biometric operation requires a separate functional test.'
        }
        elseif ($ExitCode -eq 9) {
            Write-Warning 'Windows requires a manual restart.'
        }
        else {
            Write-Warning "Installation outcome: $($VerifiedOutcome.Outcome)"
        }
    }
}
catch {
    [Console]::Error.WriteLine(
        "ERROR: $($_.Exception.Message)"
    )

    $PrimaryError = $_.Exception.Message

    if ($Phase -eq 'LOCK') {
        $ExitCode = 7
    }
    else {
        $ExitCode = Get-InstallerExitCode `
            -Failure $_ -Phase $Phase
    }
}
finally {
    $PrimaryExitCode = $ExitCode

    if ($CleanupAllowed) {
        try {
            Remove-ProtectedStage $Stage

            $CleanupState = 'COMPLETE'
        }
        catch {
            $CleanupState = 'FAILED'
            $CleanupError = $_.Exception.Message
            [Console]::Error.WriteLine(
                "STAGING CLEANUP ERROR: $($_.Exception.Message)"
            )

            Write-Warning "Retained installation stage: $Stage"

            if ($PrimaryExitCode -eq 0) {
                $ExitCode = 8
            }
        }
    }
    elseif ($null -ne $Stage) {
        $CleanupState = 'REVIEW_REQUIRED'

        Write-Warning "Unverified staging path retained for review: $Stage"
    }
}


$OutcomeNames = @(
    'SUCCESS',
    'FAILED',
    'INVALID_ARGUMENT',
    'NOT_FOUND',
    'VALIDATION_FAILED',
    'ACCESS_DENIED',
    'CANCELLED',
    'UNSAFE_OPERATION',
    'PARTIAL_COMPLETION',
    'REBOOT_REQUIRED'
)

$Operation = if ($Install) {
    'INSTALL'
}
else {
    'CHECK'
}

$Result = [ordered]@{
    Operation = $Operation
    Outcome = $OutcomeNames[$ExitCode]
    ExitCode = $ExitCode
    PrimaryOutcome = $OutcomeNames[$PrimaryExitCode]
    PrimaryExitCode = $PrimaryExitCode
    InstallOutcome = $InstallOutcome
    NativeExitCode = $NativeExitCode
    Phase = $Phase
    DriverVersion = $DriverVersion
    PackageDirectory = $Source
    InstallationAttempted = $InstallationAttempted
    BeforeSnapshot = $BeforeSnapshot
    AfterSnapshot = $AfterSnapshot
    SameTarget = $SameTarget
    PrimaryError = $PrimaryError
    CleanupState = $CleanupState
    CleanupError = $CleanupError
    CleanupWorkspace = $null
}

if ($CleanupState -in "FAILED","REVIEW_REQUIRED") { $Result.CleanupWorkspace = $Stage }
Write-Output ($Result | ConvertTo-Json -Depth 6 -Compress)

exit $ExitCode
}
finally {
    if ($null -ne $FT105OperationMutex) {
        Exit-FT105OperationMutex -Mutex $FT105OperationMutex
    }
}
