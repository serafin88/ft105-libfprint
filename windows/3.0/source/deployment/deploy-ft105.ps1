# SPDX-License-Identifier: LGPL-2.1-or-later
# Copyright (C) 2026 Tomas Vafek

[CmdletBinding(SupportsShouldProcess = $true, ConfirmImpact = 'High')]
param(
    [Parameter(Mandatory)]
    [string]$SourceDirectory
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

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

function Assert-FT105TrustedFile {
    param([string]$Path)

    Assert-TrustedDirectory (
        [IO.Path]::GetDirectoryName($Path)
    )

    Assert-RegularItem $Path

    $Item = Get-Item -LiteralPath $Path -Force

    if ($Item.PSIsContainer) {
        throw 'Expected a regular file.'
    }

    $TrustedSids = @(
        'S-1-5-18',
        'S-1-5-32-544',
        'S-1-5-80-956008885-3418522649-1831038044-1853292631-2271478464'
    )

    $Acl = Get-Acl -LiteralPath $Path

    $Raw = [Security.AccessControl.RawSecurityDescriptor]::new(
        $Acl.GetSecurityDescriptorBinaryForm(), 0
    )

    if ($null -eq $Raw.DiscretionaryAcl) {
        throw 'Missing file DACL.'
    }

    $Owner = $Acl.GetOwner(
        [Security.Principal.SecurityIdentifier]
    ).Value

    if ($Owner -notin $TrustedSids) {
        throw "Untrusted file owner: $Owner"
    }

    foreach ($Rule in $Acl.GetAccessRules(
        $true,
        $true,
        [Security.Principal.SecurityIdentifier]
    )) {
        $Unsafe = Test-UnsafeDirectoryGrant `
            -Sid $Rule.IdentityReference.Value `
            -TrustedSids $TrustedSids `
            -Rights $Rule.FileSystemRights `
            -InheritOnly $false `
            -Allow (
                $Rule.AccessControlType -eq
                [Security.AccessControl.AccessControlType]::Allow
            ) `
            -VolumeRoot $false

        if ($Unsafe) {
            throw "Untrusted file write access: $Path"
        }
    }
}

function Assert-FT105PinnedFile {
    param(
        [string]$Path,
        [string]$ExpectedHash
    )

    Assert-FT105TrustedFile $Path

    if ($ExpectedHash -notmatch '^[a-fA-F0-9]{64}$') {
        throw 'Invalid expected SHA256.'
    }

    $Actual = (
        Get-FileHash -LiteralPath $Path -Algorithm SHA256
    ).Hash

    if ($Actual -ne $ExpectedHash) {
        throw "File identity mismatch: $Path"
    }
}

function Test-FT105WindowsAdministrator {
    $Identity = [Security.Principal.WindowsIdentity]::GetCurrent()

    try {
        $Principal = [Security.Principal.WindowsPrincipal]::new(
            $Identity
        )

        return $Principal.IsInRole(
            [Security.Principal.WindowsBuiltInRole]::Administrator
        )
    }
    finally {
        $Identity.Dispose()
    }
}

function ConvertTo-FT105LocalPath {
    param(
        [Parameter(Mandatory)]
        [string]$Path
    )

    if (
        $Path -notmatch '^[A-Za-z]:\\' -or
        $Path -match '[\x00-\x1f"<>|?*/]' -or
        $Path.Substring(2).Contains(':')
    ) {
        throw [ArgumentException]::new(
            'An absolute local Windows path is required.'
        )
    }

    $Path = $Path.TrimEnd('\')

    if ($Path.Length -le 3) {
        throw [ArgumentException]::new(
            'Volume root paths are prohibited.'
        )
    }

    foreach ($Part in $Path.Substring(3).Split('\')) {
        if (
            [string]::IsNullOrWhiteSpace($Part) -or
            $Part.EndsWith('.') -or
            $Part.EndsWith(' ')
        ) {
            throw [ArgumentException]::new(
                'Ambiguous directory path.'
            )
        }
    }

    return $Path
}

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

function Get-FT105DeploymentManifest {
    return [ordered]@{
        'fetch-windows-driver.ps1' = @{
            Size = 26364
            Hash = '9f70262cc11939a10d885e3ea10e074a3a8b450f767a64704f6905e9bde0d084'
        }
        'fingerprint-driver-manager.ps1' = @{
            Size = 57604
            Hash = '91881fd179cc4de1106bf9c03081168e7063644f24f3984bf9a4925fbaf2de54'
        }
        'install-windows-driver.ps1' = @{
            Size = 45649
            Hash = '1d8cf1bc2134c0fecf2434e5505d3558d2cf0ca2f3db72a9fde951b4c40f4c56'
        }
        'invoke-ft105-elevated.ps1' = @{
            Size = 28111
            Hash = '0f4f076854690e0b6a83fd13ac3092ee38dcc2f1bb4da83d083239ee27131346'
        }
        'manage-windows-driver.ps1' = @{
            Size = 82256
            Hash = '78bc857f1d169568b3c438031ef399c925c209459b3a4feaf9b8b8382f660fc9'
        }
        'uac-launcher.ps1' = @{
            Size = 51855
            Hash = '2332e44bf95e105bb32eaa3239875ede15b84cb9c2f1b43247821710b5c8955d'
        }
    }
}

function Get-FT105DeploymentBytes {
    param(
        [string]$Directory,
        [string]$Name
    )

    $Manifest = Get-FT105DeploymentManifest

    if (-not $Manifest.Contains($Name)) {
        throw 'Unknown deployment component.'
    }

    Assert-SafeDirectoryChain $Directory

    $Path = Join-Path $Directory $Name

    Assert-RegularItem $Path

    $Entry = $Manifest[$Name]

    $Stream = [IO.File]::Open(
        $Path,
        [IO.FileMode]::Open,
        [IO.FileAccess]::Read,
        [IO.FileShare]::Read
    )

    try {
        if ($Stream.Length -ne $Entry.Size) {
            throw "Component size mismatch: $Name"
        }

        $Bytes = [byte[]]::new([int]$Entry.Size)
        $Offset = 0

        while ($Offset -lt $Bytes.Length) {
            $Count = $Stream.Read(
                $Bytes,
                $Offset,
                $Bytes.Length - $Offset
            )

            if ($Count -le 0) {
                throw "Incomplete component read: $Name"
            }

            $Offset += $Count
        }

        if ($Stream.ReadByte() -ne -1) {
            throw "Unexpected component length: $Name"
        }
    }
    finally {
        $Stream.Dispose()
    }

    $Sha = [Security.Cryptography.SHA256]::Create()

    try {
        $Actual = [BitConverter]::ToString(
            $Sha.ComputeHash($Bytes)
        ).Replace('-', '')
    }
    finally {
        $Sha.Dispose()
    }

    if ($Actual -ne $Entry.Hash) {
        throw "Component identity mismatch: $Name"
    }

    return ,$Bytes
}

function New-FT105DeploymentDirectory {
    param([string]$Path)

    Assert-TrustedDirectory (
        [IO.Path]::GetDirectoryName($Path)
    )

    if (Test-Path -LiteralPath $Path) {
        throw 'Deployment directory already exists.'
    }

    $Acl = [Security.AccessControl.DirectorySecurity]::new()

    $Acl.SetAccessRuleProtection($true, $false)

    $Admin = [Security.Principal.SecurityIdentifier]::new(
        'S-1-5-32-544'
    )

    $Acl.SetOwner($Admin)

    $Inheritance = (
        [Security.AccessControl.InheritanceFlags]::ContainerInherit -bor
        [Security.AccessControl.InheritanceFlags]::ObjectInherit
    )

    foreach ($Sid in @(
        'S-1-5-18',
        'S-1-5-32-544',
        'S-1-5-11'
    )) {
        $Identity = [Security.Principal.SecurityIdentifier]::new(
            $Sid
        )

        $Rights = if ($Sid -eq 'S-1-5-11') {
            [Security.AccessControl.FileSystemRights]::ReadAndExecute
        }
        else {
            [Security.AccessControl.FileSystemRights]::FullControl
        }

        $Rule = [Security.AccessControl.FileSystemAccessRule]::new(
            $Identity,
            $Rights,
            $Inheritance,
            [Security.AccessControl.PropagationFlags]::None,
            [Security.AccessControl.AccessControlType]::Allow
        )

        $Acl.AddAccessRule($Rule)
    }

    [IO.Directory]::CreateDirectory($Path, $Acl) |
        Out-Null

    Assert-TrustedDirectory $Path

    $Actual = Get-Acl -LiteralPath $Path

    if (-not $Actual.AreAccessRulesProtected) {
        throw 'Deployment ACL is not protected.'
    }

    if (@(Get-ChildItem -LiteralPath $Path -Force).Count -ne 0) {
        throw 'New deployment directory is not empty.'
    }
}

function Write-FT105DeploymentFile {
    param(
        [string]$Directory,
        [string]$Name,
        [byte[]]$Bytes
    )

    Assert-TrustedDirectory $Directory

    $Manifest = Get-FT105DeploymentManifest
    $Path = Join-Path $Directory $Name

    $Stream = [IO.File]::Open(
        $Path,
        [IO.FileMode]::CreateNew,
        [IO.FileAccess]::Write,
        [IO.FileShare]::None
    )

    try {
        $Stream.Write($Bytes, 0, $Bytes.Length)
        $Stream.Flush()
    }
    finally {
        $Stream.Dispose()
    }

    $Acl = Get-Acl -LiteralPath $Path

    $Acl.SetOwner(
        [Security.Principal.SecurityIdentifier]::new(
            'S-1-5-32-544'
        )
    )

    Set-Acl -LiteralPath $Path -AclObject $Acl

    Assert-FT105PinnedFile `
        -Path $Path `
        -ExpectedHash $Manifest[$Name].Hash
}

function Assert-FT105DeploymentSet {
    param([string]$Directory)

    Assert-TrustedDirectory $Directory

    $Manifest = Get-FT105DeploymentManifest

    $Items = @(
        Get-ChildItem -LiteralPath $Directory -Force
    )

    if ($Items.Count -ne $Manifest.Count) {
        throw 'Unexpected deployed component inventory.'
    }

    foreach ($Item in $Items) {
        if (
            $Item.PSIsContainer -or
            -not $Manifest.Contains($Item.Name)
        ) {
            throw "Unexpected deployed item: $($Item.Name)"
        }

        Assert-FT105PinnedFile `
            -Path $Item.FullName `
            -ExpectedHash $Manifest[$Item.Name].Hash
    }
}

if (
    [Environment]::OSVersion.Platform -ne
        [PlatformID]::Win32NT -or
    -not [Environment]::Is64BitProcess -or
    $PSVersionTable.PSEdition -ne 'Desktop'
) {
    Write-Host 'ERROR: Native x64 Windows PowerShell required.'
    exit 1
}

$env:PSModulePath = [IO.Path]::Combine($PSHOME, 'Modules')
$env:PATH = [Environment]::SystemDirectory

$Stage = $null
$Mutex = $null
$ExitCode = 1

try {
    if (-not (Test-FT105WindowsAdministrator)) {
        throw 'Administrative authorization required.'
    }

    $Source = ConvertTo-FT105LocalPath $SourceDirectory

    $ProgramFiles = [Environment]::GetFolderPath('ProgramFiles')

    Assert-TrustedDirectory $ProgramFiles

    $Parent = Join-Path $ProgramFiles 'FT105'
    $Destination = Join-Path $Parent 'WindowsDriverManager'

    if (Test-Path -LiteralPath $Destination) {
        Assert-FT105DeploymentSet $Destination

        Write-Host 'DEPLOYMENT: ALREADY_PRESENT'
        exit 0
    }

    $Manifest = Get-FT105DeploymentManifest
    $Verified = @{}

    foreach ($Name in $Manifest.Keys) {
        $Verified[$Name] = Get-FT105DeploymentBytes `
            -Directory $Source -Name $Name

        Write-Host "VERIFIED SOURCE: $Name"
    }

    if (-not $PSCmdlet.ShouldProcess(
        $Destination,
        'Deploy six verified FT105 manager components'
    )) {
        if ($WhatIfPreference) {
            exit 0
        }

        exit 6
    }

    $ConfirmPreference = 'None'

    $Mutex = Enter-FT105OperationMutex `
        -Mutex (New-FT105OperationMutex)

    if (Test-Path -LiteralPath $Destination) {
        Assert-FT105DeploymentSet $Destination
        Write-Host 'DEPLOYMENT: ALREADY_PRESENT'
        exit 0
    }

    if (Test-Path -LiteralPath $Parent) {
        Assert-TrustedDirectory $Parent
    }
    else {
        New-FT105DeploymentDirectory $Parent
    }

    $Stage = Join-Path $Parent (
        '.ft105-deployment-' +
        [Guid]::NewGuid().ToString('N')
    )

    New-FT105DeploymentDirectory $Stage

    foreach ($Name in $Manifest.Keys) {
        Write-FT105DeploymentFile `
            -Directory $Stage `
            -Name $Name `
            -Bytes $Verified[$Name]
    }

    Assert-FT105DeploymentSet $Stage

    Assert-TrustedDirectory $Parent

    [IO.Directory]::Move($Stage, $Destination)

    $Stage = $null

    Assert-FT105DeploymentSet $Destination

    Write-Host "DEPLOYMENT DIRECTORY: $Destination"
    Write-Host 'DEPLOYMENT: COMPLETE'
    Write-Host 'No driver installed or removed.'

    $ExitCode = 0
}
catch {
    Write-Host "ERROR: $($_.Exception.Message)"
    Write-Host 'DEPLOYMENT: INCOMPLETE_OR_REJECTED'
    Write-Host 'Review the destination before retrying.'

    if ($null -ne $Stage) {
        Write-Host "RETAINED STAGING PATH: $Stage"
    }

    $ExitCode = 7
}
finally {
    if ($null -ne $Mutex) {
        Exit-FT105OperationMutex -Mutex $Mutex
    }
}

exit $ExitCode
