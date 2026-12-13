# SPDX-License-Identifier: LGPL-2.1-or-later
# Copyright (C) 2026 Tomas Vafek

[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [ValidateSet('Install', 'Uninstall', 'Reinstall')]
    [string]$Operation,

    [Parameter(Mandatory)]
    [string]$PackageDirectory,

    [Parameter(Mandatory)]
    [ValidatePattern('^[a-fA-F0-9]{64}$')]
    [string]$ApprovalFingerprint,

    [ValidatePattern('^FT105\.Worker\.[a-f0-9]{32}$')]
    [string]$PipeName,

    [ValidateRange(0,2147483647)]
    [int]$ParentProcessId = 0
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

if (
    [Environment]::OSVersion.Platform -ne
        [PlatformID]::Win32NT -or
    -not [Environment]::Is64BitProcess -or
    $PSVersionTable.PSEdition -ne 'Desktop'
) {
    [Console]::Error.WriteLine(
        'Native x64 Windows PowerShell required.'
    )

    exit 1
}

$env:PSModulePath = [IO.Path]::Combine($PSHOME, 'Modules')
$env:PATH = [Environment]::SystemDirectory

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


function Resolve-FTWorkerRoot([string]$File,[string]$Channel,[string]$Program,[string]$Win){if($Program -notmatch '^[A-Za-z]:\\' -or $Channel -cnotmatch '\AFT105\.Worker\.([a-f0-9]{32})\z'){throw 'Invalid worker context.'}; $leaf='FT105-Worker-'+$Matches[1]; $roots=@("$Program\FT105\WindowsDriverManager","$Program\$leaf"); if($Win -match '^[A-Za-z]:\\'){$roots+="$Win\SystemTemp\$leaf"}; foreach($root in $roots){if([string]::Equals($File,"$root\invoke-ft105-elevated.ps1",[StringComparison]::OrdinalIgnoreCase)){return $root}}; throw 'Worker path rejected.'}
function Get-FT105OperationState {
    param(
        [ValidateSet('Install', 'Uninstall', 'Reinstall')]
        [string]$Operation
    )

    $Deployment = $script:FTWorkerRoot




    $Manager = Join-Path $Deployment `
        'manage-windows-driver.ps1'

    Assert-FT105PinnedFile `
        -Path $Manager `
        -ExpectedHash '78bc857f1d169568b3c438031ef399c925c209459b3a4feaf9b8b8382f660fc9'

    if ($Operation -eq 'Uninstall') {
        $Records = @(& $Manager -RemovalPlan)
    }
    else {
        $Records = @(& $Manager -Status)
    }

    $Code = $LASTEXITCODE

    if (
        $Records.Count -ne 1 -or
        $Records[0] -isnot [string]
    ) {
        throw 'Unexpected diagnostic result inventory.'
    }

    $Report = $Records[0] | ConvertFrom-Json

    if ($Report.ExitCode -ne $Code) {
        throw 'Diagnostic exit code mismatch.'
    }

    $Result = [PSCustomObject]@{
        State = 'UNKNOWN'
        InstanceId = $null
        PublishedInf = $null
        Report = $Report
    }

    if ($Operation -eq 'Uninstall') {
        if (
            $Report.Operation -ne 'REMOVAL_PLAN' -or
            $Report.InventoryAgreement -ne $true -or
            $Report.InventoryState -ne 'COMPLETE'
        ) {
            return $Result
        }

        if (
            $Code -eq 3 -and
            $Report.Plan.Decision -eq 'NO_EXACT_MATCH' -and
            $Report.DriverStoreState -eq 'NO_EXACT_MATCH'
        ) {
            $Result.State = 'REMOVAL_VERIFIED'
        }
        elseif (
            $Code -eq 0 -and
            $Report.Plan.CanRemove -eq $true -and
            $Report.Plan.PublishedInf -match '^oem[0-9]+\.inf$'
        ) {
            $Result.State = 'REMOVAL_ELIGIBLE'
            $Result.PublishedInf = $Report.Plan.PublishedInf
        }

        return $Result
    }

    if (
        $Code -ne 0 -or
        $Report.Operation -ne 'DIAGNOSTICS'
    ) {
        return $Result
    }

    $Connected = @(
        $Report.Devices | Where-Object Present
    )

    if (
        $Connected.Count -ne 1 -or
        $Report.ConnectedDeviceCount -ne 1 -or
        $Connected[0].InstanceId -notmatch
            '^USB\\VID_3274&PID_8002&MI_02\\'
    ) {
        return $Result
    }

    $Device = $Connected[0]

    $Result.InstanceId = $Device.InstanceId
    $Result.State = 'TARGET_PRESENT'

    if (
        $Device.BindingState -eq 'EXPECTED_DRIVER' -and
        $Device.PackageIdentityVerified -eq $true
    ) {
        $Result.State = 'EXPECTED_DRIVER'
    }

    return $Result
}

function New-FT105Approval {
    param(
        [ValidateSet('Install', 'Uninstall', 'Reinstall')]
        [string]$Operation,

        [string]$PackageDirectory,
        [object]$State
    )

    $Source = ConvertTo-FT105LocalPath $PackageDirectory

    $Parts = [Collections.Generic.List[string]]::new()

    $Parts.Add('FT105-APPROVAL-V1')
    $Parts.Add($Operation.ToUpperInvariant())
    $Parts.Add($Source)
    $Parts.Add($State.State)

    $Description = "$Operation FT105 driver; package: $Source"

    if ($Operation -ne 'Uninstall') {
        if (
            $State.State -notin @(
                'TARGET_PRESENT', 'EXPECTED_DRIVER'
            ) -or
            $State.InstanceId -notmatch
                '^USB\\VID_3274&PID_8002&MI_02\\'
        ) {
            throw 'Target device is not eligible.'
        }

        $Devices = @(
            $State.Report.Devices |
            Where-Object Present
        )

        if (
            $Devices.Count -ne 1 -or
            $Devices[0].InstanceId -ne $State.InstanceId
        ) {
            throw 'Target identity is inconsistent.'
        }

        $Parts.Add($State.InstanceId)
        $Parts.Add([string]$Devices[0].ReportedInf)
        $Parts.Add([string]$Devices[0].BindingState)
        $Parts.Add([string]$State.Report.DriverStoreState)

        $Description += "; target: $($State.InstanceId)"
    }

    if ($Operation -in @('Uninstall', 'Reinstall')) {
        $Removal = if ($Operation -eq 'Reinstall') {
            Get-FT105OperationState 'Uninstall'
        }
        else {
            $State
        }

        if (
            $Removal.State -ne 'REMOVAL_ELIGIBLE' -or
            $Removal.PublishedInf -notmatch '^oem[0-9]+\.inf$'
        ) {
            throw 'Removal approval requires an eligible package.'
        }

        $Packages = @(
            $Removal.Report.DriverStorePackages |
            Where-Object {
                $_.PublishedInf -eq $Removal.PublishedInf -and
                $_.PackageIdentityVerified -eq $true
            }
        )

        if (
            $Packages.Count -ne 1 -or
            [string]::IsNullOrWhiteSpace(
                $Packages[0].StoreInfPath
            )
        ) {
            throw 'Removal package identity is inconsistent.'
        }

        $Parts.Add($Removal.PublishedInf)
        $Parts.Add($Packages[0].StoreInfPath)

        $Dependents = @($Removal.Report.Plan.Dependents)

        $Seen = [Collections.Generic.HashSet[string]]::new(
            [StringComparer]::OrdinalIgnoreCase
        )

        [string[]]$Rows = @(
            foreach ($Device in $Dependents) {
                if (
                    $Device.IsTarget -ne $true -or
                    $Device.Present -isnot [bool] -or
                    $Device.InstanceId -notmatch
                        '^USB\\VID_3274&PID_8002&MI_02\\' -or
                    $Device.ReportedInf -ne
                        $Removal.PublishedInf -or
                    -not $Seen.Add($Device.InstanceId)
                ) {
                    throw 'Invalid removal dependency.'
                }

                '{0}|{1}|{2}' -f `
                    $Device.InstanceId,
                    ([int]$Device.Present),
                    $Device.ReportedInf
            }
        )

        [Array]::Sort($Rows, [StringComparer]::Ordinal)

        $Parts.Add(
            $Rows.Count.ToString(
                [Globalization.CultureInfo]::InvariantCulture
            )
        )

        foreach ($Row in $Rows) {
            $Parts.Add($Row)
        }

        if ($Operation -eq 'Reinstall') {
            $Matching = @(
                $Dependents | Where-Object {
                    $_.Present -and
                    $_.InstanceId -eq $State.InstanceId
                }
            )

            if (
                $Matching.Count -ne 1 -or
                $Devices[0].ReportedInf -ne
                    $Removal.PublishedInf
            ) {
                throw 'Original reinstall target is not bound to the approved package.'
            }
        }

        $Description += "; INF: $($Removal.PublishedInf)"
        $Description += "; dependents: $($Rows -join ', ')"
    }

    # Length-prefixed fields provide deterministic encoding
    # without relying on PowerShell JSON serialization.

    $Canonical = [Text.StringBuilder]::new()

    foreach ($Part in $Parts) {
        $null = $Canonical.Append(
            $Part.Length.ToString(
                [Globalization.CultureInfo]::InvariantCulture
            )
        )

        $null = $Canonical.Append(':')
        $null = $Canonical.Append($Part)
    }

    $Bytes = [Text.Encoding]::UTF8.GetBytes(
        $Canonical.ToString()
    )

    $Sha = [Security.Cryptography.SHA256]::Create()

    try {
        $Fingerprint = [BitConverter]::ToString(
            $Sha.ComputeHash($Bytes)
        ).Replace('-', '').ToLowerInvariant()
    }
    finally {
        $Sha.Dispose()
    }

    return [PSCustomObject]@{
        Fingerprint = $Fingerprint
        Description = $Description
    }
}

function Assert-FT105CurrentApproval {
    param(
        [string]$Operation,
        [string]$PackageDirectory,
        [string]$ApprovalFingerprint
    )

    if ($ApprovalFingerprint -notmatch '^[a-fA-F0-9]{64}$') {
        throw 'Invalid approval fingerprint.'
    }

    $Current = Get-FT105OperationState $Operation

    $Approval = New-FT105Approval `
        -Operation $Operation `
        -PackageDirectory $PackageDirectory `
        -State $Current

    if ($Approval.Fingerprint -ne $ApprovalFingerprint) {
        throw 'FT105_APPROVED_STATE_CHANGED'
    }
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


function Open-FT105WorkerPipe {
    Add-Type -TypeDefinition 'using System; using System.Runtime.InteropServices; using Microsoft.Win32.SafeHandles; public static class FT105WorkerPipeNative { [DllImport("kernel32.dll", SetLastError=true)] public static extern bool GetNamedPipeServerProcessId(SafePipeHandle pipe, out uint pid); }'
    $script:FT105Pipe = [IO.Pipes.NamedPipeClientStream]::new('.',$PipeName,[IO.Pipes.PipeDirection]::Out,[IO.Pipes.PipeOptions]::Asynchronous,[Security.Principal.TokenImpersonationLevel]::Identification)
    $script:FT105Pipe.Connect(5000)
    [uint32]$ServerPid = 0;
    if (-not [FT105WorkerPipeNative]::GetNamedPipeServerProcessId($script:FT105Pipe.SafePipeHandle,[ref]$ServerPid) -or $ServerPid -ne $ParentProcessId) {
        throw 'Worker pipe server identity mismatch.'
    }
    $script:FT105PipeHealthy = $true
}

function Send-FT105WorkerEvent {
    param(
        [ValidateSet('STAGE','LOG','REPORT','RESULT')]
        [string]$Kind,
        [AllowEmptyString()]
        [string]$Data
    )
    if (-not $script:FT105PipeHealthy) { return }
    try {
        $Message = [ordered]@{ Type = $Kind; Data = $Data } | ConvertTo-Json -Compress
        $Bytes = [Text.Encoding]::UTF8.GetBytes($Message + "`n")
        if ($Bytes.Length -gt 1048576 -or ($script:FT105PipeBytes + $Bytes.Length) -gt 8388608) {
            throw 'Worker transport size limit exceeded.'
        }
        $Task = $script:FT105Pipe.WriteAsync($Bytes,0,$Bytes.Length)
        if (-not $Task.Wait(2000)) { throw 'Worker transport write timeout.' }
        $null=$Task.GetAwaiter().GetResult()
        $script:FT105PipeBytes += $Bytes.Length
    }
    catch {
        $script:FT105PipeHealthy = $false
        try { $script:FT105Pipe.Dispose() } catch {}
    }
}

function Invoke-FT105WorkerCore {
try {
    if (-not (Test-FT105WindowsAdministrator)) {
        [Console]::Error.WriteLine(
            'Administrative authorization required.'
        )

        return [int]5
    }

    $Source = ConvertTo-FT105LocalPath $PackageDirectory

    $Deployment = $script:FTWorkerRoot




    $ExpectedWorker = Join-Path $Deployment `
        'invoke-ft105-elevated.ps1'

    if ($PSCommandPath -ne $ExpectedWorker) {
        throw 'Worker must run from its protected deployment.'
    }

    Assert-FT105TrustedFile $ExpectedWorker

    $Installer = Join-Path $Deployment `
        'install-windows-driver.ps1'

    $Manager = Join-Path $Deployment `
        'manage-windows-driver.ps1'

    $InstallerHash = '1d8cf1bc2134c0fecf2434e5505d3558d2cf0ca2f3db72a9fde951b4c40f4c56'
    $ManagerHash = '78bc857f1d169568b3c438031ef399c925c209459b3a4feaf9b8b8382f660fc9'

    switch ($Operation) {
        'Install' {
            Assert-FT105PinnedFile $Installer $InstallerHash
        }

        'Uninstall' {
            Assert-FT105PinnedFile $Manager $ManagerHash
        }

        'Reinstall' {
            Assert-FT105PinnedFile $Manager $ManagerHash
            Assert-FT105PinnedFile $Installer $InstallerHash
        }
    }

    Set-Location -LiteralPath $Deployment
}
catch {
    [Console]::Error.WriteLine($_.Exception.Message)
    return [int]7
}

$FT105OperationMutex = $null

try {
    try {
        $FT105OperationMutex = Enter-FT105OperationMutex `
            -Mutex (New-FT105OperationMutex)

        Write-Information -Tags FT105Stage -MessageData 'CHECK_APPROVAL' -InformationAction SilentlyContinue; Assert-FT105CurrentApproval `
            -Operation $Operation `
            -PackageDirectory $Source `
            -ApprovalFingerprint $ApprovalFingerprint
    }
    catch {
        [Console]::Error.WriteLine($_.Exception.Message)
        return [int]7
    }

    $global:LASTEXITCODE = -1

    switch ($Operation) {
        'Install' {
            & $Installer -Install -PackageDirectory $Source
        }

        'Uninstall' {
            & $Manager -Uninstall -Confirm:$false
        }

        'Reinstall' {
            & $Manager -Reinstall `
                -PackageDirectory $Source -Confirm:$false
        }
    }

    $Code = $global:LASTEXITCODE

    if ($Code -notin (0..9)) {
        throw "Unexpected backend exit code: $Code"
    }

    return [int]$Code
}
catch {
    [Console]::Error.WriteLine($_.Exception.Message)
    return [int]1
}
finally {
    if ($null -ne $FT105OperationMutex) {
        Exit-FT105OperationMutex -Mutex $FT105OperationMutex
    }
}

}

if ([string]::IsNullOrWhiteSpace($PipeName) -and $ParentProcessId -eq 0) {
    $script:FT105CoreCode = 1
    Invoke-FT105WorkerCore | ForEach-Object {
        if ($_ -is [int]) { $script:FT105CoreCode = $_ }
        else { Write-Output $_ }
    }
    exit $script:FT105CoreCode
}

$script:FT105Pipe = $null
$script:FT105PipeHealthy = $false
$script:FT105PipeBytes = 0
$script:FT105CoreCode = 1
$ErrorBuffer = $null
$OriginalError = [Console]::Error
try {
    if (-not (Test-FT105WindowsAdministrator)) { exit 5 }
    if ([string]::IsNullOrWhiteSpace($PipeName) -or $ParentProcessId -le 0) { exit 2 }
    $script:FTWorkerRoot = Resolve-FTWorkerRoot $PSCommandPath $PipeName ([Environment]::GetFolderPath("ProgramFiles")) ([Environment]::GetFolderPath("Windows")); $ExpectedWorker = Join-Path $script:FTWorkerRoot "invoke-ft105-elevated.ps1"
    if ($PSCommandPath -ne $ExpectedWorker) { throw 'Worker must run from its protected deployment.' }
    Assert-FT105TrustedFile $ExpectedWorker
    Open-FT105WorkerPipe
    Send-FT105WorkerEvent -Kind STAGE -Data 'WORKER_STARTED'
    if (-not $script:FT105PipeHealthy) { exit 7 }
    $ErrorBuffer = [IO.StringWriter]::new()
    [Console]::SetError($ErrorBuffer)
    Invoke-FT105WorkerCore 6>&1 5>&1 4>&1 3>&1 2>&1 | ForEach-Object {
        if ($_ -is [int]) {
            $script:FT105CoreCode = $_
        }
        elseif($_ -is [Management.Automation.InformationRecord] -and $_.Tags.Count -eq 1 -and $_.Tags[0] -ceq "FT105Stage" -and $_.MessageData -is [string] -and $_.MessageData -cin @("CHECK_APPROVAL","PREPARE_PACKAGE","REMOVE","VERIFY_REMOVAL","INSTALL","VERIFY_INSTALL")){Send-FT105WorkerEvent STAGE $_.MessageData} elseif ($_ -is [string]) {
            Send-FT105WorkerEvent -Kind REPORT -Data $_
        }
        else {
            Send-FT105WorkerEvent -Kind LOG -Data $_.ToString()
        }
    }
    if ($ErrorBuffer.GetStringBuilder().Length -gt 0) {
        Send-FT105WorkerEvent -Kind LOG -Data $ErrorBuffer.ToString()
    }
    Send-FT105WorkerEvent -Kind STAGE -Data 'WORKER_COMPLETED'
    Send-FT105WorkerEvent -Kind RESULT -Data ([string]$script:FT105CoreCode)
    exit $script:FT105CoreCode
}

catch {
    if ($script:FT105PipeHealthy) {
        Send-FT105WorkerEvent -Kind LOG -Data $_.Exception.Message
        Send-FT105WorkerEvent -Kind RESULT -Data '7'
    }
    exit 7
}

finally {
    [Console]::SetError($OriginalError)
    if ($null -ne $ErrorBuffer) { $ErrorBuffer.Dispose() }
    if ($null -ne $script:FT105Pipe) { try { $script:FT105Pipe.Dispose() } catch {} }
}
