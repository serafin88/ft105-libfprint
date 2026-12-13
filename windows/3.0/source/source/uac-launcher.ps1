# SPDX-License-Identifier: LGPL-2.1-or-later
# Copyright (C) 2026 Tomas Vafek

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

function New-FT105ElevationRequest {
    param(
        [Parameter(Mandatory)]
        [ValidateSet('Install', 'Uninstall', 'Reinstall')]
        [string]$Operation,

        [Parameter(Mandatory)]
        [ValidatePattern('^[a-fA-F0-9]{64}$')]
        [string]$ApprovalFingerprint,

        [Parameter(Mandatory)]
        [string]$PackageDirectory,

        [Parameter(Mandatory)]
        [string]$SystemDirectory,

        [Parameter(Mandatory)]
        [string]$ProgramFiles
    )

    $Source = ConvertTo-FT105LocalPath $PackageDirectory
    $System = ConvertTo-FT105LocalPath $SystemDirectory
    $Program = ConvertTo-FT105LocalPath $ProgramFiles

    $Deployment = $Program + '\FT105\WindowsDriverManager'
    $Worker = $Deployment + '\invoke-ft105-elevated.ps1'

    $Executable = $System +
        '\WindowsPowerShell\v1.0\powershell.exe'

    $Arguments = (
        '-NoLogo -NoProfile -NonInteractive -ExecutionPolicy RemoteSigned ' +
        '-File "{0}" -Operation {1} -PackageDirectory "{2}" ' +
        '-ApprovalFingerprint {3}'
    ) -f $Worker, $Operation, $Source, $ApprovalFingerprint

    return [PSCustomObject][ordered]@{
        Operation = $Operation
        PackageDirectory = $Source
        FilePath = $Executable
        ArgumentList = $Arguments
        WorkingDirectory = $Deployment
        WorkerPath = $Worker
        Verb = 'RunAs'
    }
}

function ConvertTo-FT105ElevationResult {
    param(
        [Parameter(Mandatory)]
        [ValidateSet('Install', 'Uninstall', 'Reinstall')]
        [string]$Operation,

        [Nullable[int]]$ChildExitCode,
        [Exception]$LaunchError
    )

    $Result = [PSCustomObject][ordered]@{
        Operation = $Operation.ToUpperInvariant()
        ElevationOutcome = 'UNKNOWN'
        ExitCode = 1
        ChildExitCode = $ChildExitCode
        NativeLaunchError = $null
        PrimaryError = $null
        SystemModified = $null
        PostVerificationRequired = $true
    }

    if ($null -ne $LaunchError) {
        if ($null -ne $ChildExitCode) {
            throw 'Conflicting process results.'
        }

        $Result.PrimaryError = $LaunchError.Message
        $Result.ElevationOutcome = 'LAUNCH_FAILED'

        $Current = $LaunchError

        while ($null -ne $Current) {
            if ($Current -is [ComponentModel.Win32Exception]) {
                $Result.NativeLaunchError =
                    $Current.NativeErrorCode

                break
            }

            $Current = $Current.InnerException
        }

        switch ($Result.NativeLaunchError) {
            1223 {
                $Result.ExitCode = 6
                $Result.ElevationOutcome = 'UAC_CANCELLED'
                $Result.SystemModified = $false
                $Result.PostVerificationRequired = $false
            }

            5 {
                $Result.ExitCode = 5
                $Result.ElevationOutcome = 'ACCESS_DENIED'
            }
        }

        return $Result
    }

    if ($null -eq $ChildExitCode) {
        $Result.ElevationOutcome = 'RESULT_UNAVAILABLE'
        return $Result
    }

    if ($ChildExitCode -notin (0..9)) {
        $Result.ElevationOutcome = 'UNEXPECTED_CHILD_EXIT'
        return $Result
    }

    $Result.ExitCode = [int]$ChildExitCode
    $Result.ElevationOutcome = 'CHILD_COMPLETED'

    return $Result
}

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
    try { Write-Information -MessageData "PIN VERIFIED: $Path SHA256=$Actual" -InformationAction SilentlyContinue } catch {}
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

function Get-FT105SystemElevationRequest {
    param(
        [string]$Operation,

        [Parameter(Mandatory)]
        [ValidatePattern('^[a-fA-F0-9]{64}$')]
        [string]$ApprovalFingerprint,
        [string]$PackageDirectory
    )

    if (
        [Environment]::OSVersion.Platform -ne
            [PlatformID]::Win32NT -or
        -not [Environment]::Is64BitProcess
    ) {
        throw 'Native x64 Windows required.'
    }

    return New-FT105ElevationRequest `
        -ApprovalFingerprint $ApprovalFingerprint `
        -Operation $Operation `
        -PackageDirectory $PackageDirectory `
        -SystemDirectory ([Environment]::SystemDirectory) `
        -ProgramFiles (
            [Environment]::GetFolderPath('ProgramFiles')
        )
}

function Receive-FT105WorkerEvents { param($Server,$Process,$State); $idx=0; $seq=@{Install="CHECK_APPROVAL PREPARE_PACKAGE INSTALL VERIFY_INSTALL";Uninstall="CHECK_APPROVAL REMOVE VERIFY_REMOVAL";Reinstall="CHECK_APPROVAL PREPARE_PACKAGE REMOVE VERIFY_REMOVAL INSTALL VERIFY_INSTALL"}[$State.Operation].Split(" "); $Buffer = New-Object byte[] 4096; $Line = [IO.MemoryStream]::new(); $Encoding = [Text.UTF8Encoding]::new($false,$true); $Total = 0; $ExitTimer = $null; try { while ($true) { $Task = $Server.ReadAsync($Buffer,0,$Buffer.Length); while (-not $Task.Wait(250)) { if ($Process.HasExited) { if ($null -eq $ExitTimer) { $ExitTimer = [Diagnostics.Stopwatch]::StartNew() }; if ($ExitTimer.ElapsedMilliseconds -gt 5000) { throw 'Worker transport did not close.' } } }; $Count = $Task.GetAwaiter().GetResult(); if ($Count -eq 0) { break }; $Total += $Count; if ($Total -gt 8388608) { throw 'Worker transport size limit exceeded.' }; $Offset = 0; while ($Offset -lt $Count) { $End = [Array]::IndexOf($Buffer,[byte]10,$Offset,($Count-$Offset)); $Length = if ($End -lt 0) { $Count-$Offset } else { $End-$Offset }; if (($Line.Length + $Length) -gt 1048575) { throw 'Worker message size limit exceeded.' }; $Line.Write($Buffer,$Offset,$Length); if ($End -lt 0) { break }; $Offset = $End + 1; $Message = $Encoding.GetString($Line.ToArray()); $Line.SetLength(0); $Line.Position = 0; if ($null -ne $State.ResultCode) { throw 'Unexpected message after terminal result.' }; $Event = $Message | ConvertFrom-Json; if ($Event -isnot [PSCustomObject] -or $Event.Type -isnot [string] -or $Event.Data -isnot [string] -or $Event.Type -cnotin @('STAGE','LOG','REPORT','RESULT')) { throw 'Invalid worker event.' }; if ($State.Completed -and $Event.Type -cne 'RESULT') { throw 'Unexpected event after worker completion.' }; if ($State.Events.Count -gt 0 -and $Event.Type -ceq 'STAGE' -and $Event.Data -cne 'WORKER_COMPLETED') { if($null -ne $State.Report -or $idx -ge $seq.Count -or $Event.Data -cne $seq[$idx]){throw "Stage rejected"}; $idx++ }; if ($State.Events.Count -ge 4096) { throw 'Worker event limit exceeded.' }; if ($State.Events.Count -eq 0 -and ($Event.Type -cne 'STAGE' -or $Event.Data -cne 'WORKER_STARTED')) { throw 'Missing worker start event.' }; $State.Events.Add($Event);
try { Write-Information -Tags FT105Worker -MessageData $Event -InformationAction SilentlyContinue } catch {}
 switch -CaseSensitive ($Event.Type) { 'STAGE' { $msg=@{CHECK_APPROVAL="Checking operation approval...";PREPARE_PACKAGE="Preparing driver package...";REMOVE="Removing current driver...";VERIFY_REMOVAL="Verifying driver removal...";INSTALL="Installing driver...";VERIFY_INSTALL="Verifying installation..."}[$Event.Data]; if($msg){Write-Host $msg -ForegroundColor Cyan}; if ($Event.Data -ceq 'WORKER_COMPLETED') { $State.Completed = $true } }; 'REPORT' { if ($null -ne $State.Report) { throw 'Duplicate worker report.' }; $State.Report = $Event.Data | ConvertFrom-Json; if ($State.Report -isnot [PSCustomObject] -or $State.Report.Operation -isnot [string] -or $State.Report.Operation -cne $State.Operation.ToUpperInvariant() -or $null -eq $State.Report.PSObject.Properties['ExitCode'] -or ($State.Report.ExitCode -isnot [int] -and $State.Report.ExitCode -isnot [long]) -or $State.Report.ExitCode -notin (0..9)) { throw 'Invalid worker report.' } }; 'RESULT' { if ($Event.Data -cnotmatch '^[0-9]$') { throw 'Invalid worker result code.' }; if($Event.Data -ceq "0" -and ($idx -ne $seq.Count -or !$State.Completed -or $null -eq $State.Report)){throw "Incomplete success"}; $State.ResultCode = [int]$Event.Data } } } }; if ($Line.Length -ne 0) { throw 'Incomplete worker message.' }; if ($null -eq $State.ResultCode) { throw 'Missing terminal worker result.' } } finally { $Line.Dispose() } }; function Start-FT105ElevatedProcess { param([object]$Request); if (-not ('FT105LauncherPipeNative' -as [type])) { Add-Type -TypeDefinition 'using System; using System.Runtime.InteropServices; using Microsoft.Win32.SafeHandles; public static class FT105LauncherPipeNative { [DllImport("kernel32.dll", SetLastError=true)] public static extern bool GetNamedPipeClientProcessId(SafePipeHandle pipe, out uint pid); }' }; $Name = 'FT105.Worker.' + [Guid]::NewGuid().ToString('N'); $Identity = [Security.Principal.WindowsIdentity]::GetCurrent(); try { $Security = [IO.Pipes.PipeSecurity]::new(); $Security.SetAccessRuleProtection($true,$false); foreach ($Sid in @($Identity.User.Value,'S-1-5-18','S-1-5-32-544') | Select-Object -Unique) { $Security.AddAccessRule([IO.Pipes.PipeAccessRule]::new([Security.Principal.SecurityIdentifier]::new($Sid),[IO.Pipes.PipeAccessRights]::FullControl,[Security.AccessControl.AccessControlType]::Allow)) } } finally { $Identity.Dispose() }; $Server = [IO.Pipes.NamedPipeServerStream]::new($Name,[IO.Pipes.PipeDirection]::In,1,[IO.Pipes.PipeTransmissionMode]::Byte,[IO.Pipes.PipeOptions]::Asynchronous,4096,4096,$Security); $Process = $null; $State = [PSCustomObject]@{ Operation=$Request.Operation; Events = [Collections.Generic.List[object]]::new(); Report = $null; ResultCode = $null; Completed = $false; ChildExitCode = $null; TransportError = $null }; try { $Connection = $Server.BeginWaitForConnection($null,$null); $Info = [Diagnostics.ProcessStartInfo]::new(); $Info.FileName = $Request.FilePath; $Info.Arguments = Get-FTLaunchArguments $Request $Name; $Info.WorkingDirectory = $Request.WorkingDirectory; $Info.UseShellExecute = $true; $Info.Verb = 'runas'; $Info.WindowStyle = [Diagnostics.ProcessWindowStyle]::Hidden; Write-Host 'Requesting administrator privileges...' -ForegroundColor Cyan; $Process = [Diagnostics.Process]::Start($Info); try { if (-not $Connection.AsyncWaitHandle.WaitOne(15000)) { throw 'Worker connection timeout.' }; $Server.EndWaitForConnection($Connection); [uint32]$ClientPid = 0; if (-not [FT105LauncherPipeNative]::GetNamedPipeClientProcessId($Server.SafePipeHandle,[ref]$ClientPid) -or $ClientPid -ne $Process.Id) { throw 'Worker process identity mismatch.' }; Receive-FT105WorkerEvents -Server $Server -Process $Process -State $State } catch { $State.TransportError = $_.Exception.Message } finally { try { $Server.Dispose() } catch {} }; try { $Process.WaitForExit(); $State.ChildExitCode = [int]$Process.ExitCode } catch { $State.TransportError = $_.Exception.Message }; if ($null -eq $State.TransportError) { if ($null -eq $State.ChildExitCode -or $State.ResultCode -ne $State.ChildExitCode) { $State.TransportError = 'Worker result and process exit code differ.' } elseif ($null -ne $State.Report -and $State.Report.ExitCode -ne $State.ChildExitCode) { $State.TransportError = 'Backend report and worker exit code differ.' } elseif ($State.ChildExitCode -eq 0 -and ($null -eq $State.Report -or -not $State.Completed)) { $State.TransportError = 'Successful worker operation lacks a complete report.' } }; return $State } finally { try { $Server.Dispose() } catch {}; if ($null -ne $Process) { $Process.Dispose() } } }

function Invoke-FT105Elevation {
    param(
        [ValidateSet('Install', 'Uninstall', 'Reinstall')]
        [string]$Operation,

        [Parameter(Mandatory)]
        [ValidatePattern('^[a-fA-F0-9]{64}$')]
        [string]$ApprovalFingerprint,

        [Parameter(Mandatory)]
        [string]$PackageDirectory
    )

    try {
        $Request = Get-FT105SystemElevationRequest `
            -ApprovalFingerprint $ApprovalFingerprint `
            -Operation $Operation `
            -PackageDirectory $PackageDirectory

        Assert-FT105TrustedFile $Request.FilePath

        if((Get-Variable -Name FT105Portable -Scope Script -ValueOnly -ErrorAction SilentlyContinue) -eq $true){$Request=[pscustomobject]@{Operation=$Operation;PackageDirectory=$Request.PackageDirectory;ApprovalFingerprint=$ApprovalFingerprint;Source=$script:FT105Root;FilePath=$Request.FilePath;WorkingDirectory=[Environment]::SystemDirectory}}else{
        Assert-FT105PinnedFile `
            -Path $Request.WorkerPath `
            -ExpectedHash '0f4f076854690e0b6a83fd13ac3092ee38dcc2f1bb4da83d083239ee27131346'
        }
    }
    catch {
        return [PSCustomObject]@{
            Operation = $Operation.ToUpperInvariant()
            ElevationOutcome = 'TRUST_VALIDATION_FAILED'
            ExitCode = 7
            ChildExitCode = $null
            NativeLaunchError = $null
            PrimaryError = $_.Exception.Message
            SystemModified = $false
            PostVerificationRequired = $false
        }
    }

 try { $Transport = Start-FT105ElevatedProcess $Request } catch { return ConvertTo-FT105ElevationResult -Operation $Operation -LaunchError $_.Exception }; $Result = ConvertTo-FT105ElevationResult -Operation $Operation -ChildExitCode $Transport.ChildExitCode; if($Transport.ChildExitCode -eq 86 -and $Request.PSObject.Properties["Source"]){$Transport.TransportError=("Portable workspace cleanup failed. "+$Transport.TransportError).Trim(); $Result.ElevationOutcome="WORKSPACE_CLEANUP_FAILED"; if($null -ne $Transport.ResultCode -and $Transport.ResultCode -in (1..9)){$Result.ExitCode=[int]$Transport.ResultCode}else{$Result.ExitCode=8}}; $Result | Add-Member -NotePropertyName WorkerReport -NotePropertyValue $Transport.Report; $Result | Add-Member -NotePropertyName WorkerEvents -NotePropertyValue @($Transport.Events.ToArray()); $Result | Add-Member -NotePropertyName TransportError -NotePropertyValue $Transport.TransportError; $Result | Add-Member -NotePropertyName TransportState -NotePropertyValue $(if ($null -eq $Transport.TransportError) { 'COMPLETE' } else { 'INCOMPLETE' }); if ($null -ne $Transport.TransportError) { $Result.PrimaryError = $Transport.TransportError; $Result.PostVerificationRequired = $true; if ($Result.ExitCode -eq 0) { $Result.ExitCode = 4; $Result.ElevationOutcome = 'WORKER_REPORT_INCOMPLETE' } }; return $Result 
}

function Get-FT105OperationState {
    param(
        [ValidateSet('Install', 'Uninstall', 'Reinstall')]
        [string]$Operation
    )

    if((Get-Variable FT105Portable -Scope Script -ValueOnly -ErrorAction SilentlyContinue) -eq $true){$query=if($Operation -eq "Uninstall"){@{RemovalPlan=$true}}else{@{Status=$true}}; $Report=Invoke-FT105MenuBackend -Name "manage-windows-driver.ps1" -Arguments $query; $Code=$Report.ExitCode}else{
    $Deployment = [IO.Path]::Combine(
        [Environment]::GetFolderPath('ProgramFiles'),
        'FT105\WindowsDriverManager'
    )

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

function Invoke-FT105ConfirmedOperation {
    param(
        [ValidateSet('Install', 'Uninstall', 'Reinstall')]
        [string]$Operation,

        [string]$PackageDirectory,

        [Parameter(Mandatory)]
        [scriptblock]$ConfirmAction,

        [switch]$Preview,
        [switch]$NoElevation
    )

    $Result = [PSCustomObject][ordered]@{
        Operation = $Operation.ToUpperInvariant()
        OperationOutcome = 'NOT_ATTEMPTED'
        ExitCode = 1
        Before = $null
        After = $null
        Elevation = $null
        DesiredStateVerified = $false
        SystemModified = $false
        PrimaryError = $null
    }

    try {
        $Source = ConvertTo-FT105LocalPath $PackageDirectory

        $Result.Before = Get-FT105OperationState $Operation

        if (
            $Operation -eq 'Uninstall' -and
            $Result.Before.State -eq 'REMOVAL_VERIFIED'
        ) {
            $Result.ExitCode = 0
            $Result.OperationOutcome = 'ALREADY_REMOVED'
            $Result.DesiredStateVerified = $true

            return $Result
        }

        $Eligible = if ($Operation -eq 'Uninstall') {
            $Result.Before.State -eq 'REMOVAL_ELIGIBLE'
        }
        else {
            $Result.Before.State -in @(
                'TARGET_PRESENT', 'EXPECTED_DRIVER'
            )
        }

        if (-not $Eligible) {
            $Result.ExitCode = 7
            $Result.OperationOutcome = 'PREFLIGHT_BLOCKED'

            return $Result
        }

        if ($Preview) {
            $Result.ExitCode = 0
            $Result.OperationOutcome = 'WHAT_IF'

            return $Result
        }

        if ($NoElevation) {
            $Result.ExitCode = 5
            $Result.OperationOutcome = 'ELEVATION_DISABLED'

            return $Result
        }

        $Approval = New-FT105Approval `
            -Operation $Operation `
            -PackageDirectory $Source `
            -State $Result.Before

        $Description = $Approval.Description

        if ((& $ConfirmAction $Description $false $false $Approval) -ne $true) {
            $Result.ExitCode = 6
            $Result.OperationOutcome = 'CANCELLED'

            return $Result
        }

        $Result.SystemModified = $null

        $Result.Elevation = Invoke-FT105Elevation `
            -ApprovalFingerprint $Approval.Fingerprint `
            -Operation $Operation `
            -PackageDirectory $Source

        $Result.ExitCode = $Result.Elevation.ExitCode
        $Result.SystemModified = $Result.Elevation.SystemModified

        $Result.OperationOutcome =
            $Result.Elevation.ElevationOutcome

        if (-not $Result.Elevation.PostVerificationRequired) {
            return $Result
        }

        Write-Information -Tags FT105Local -MessageData "Checking final driver state..." -InformationAction SilentlyContinue; $Result.After = Get-FT105OperationState $Operation

        $Result.DesiredStateVerified = if (
            $Operation -eq 'Uninstall'
        ) {
            $Result.After.State -eq 'REMOVAL_VERIFIED'
        }
        else {
            $Result.After.State -eq 'EXPECTED_DRIVER' -and
            $Result.After.InstanceId -eq $Result.Before.InstanceId
        }

        if ($Result.ExitCode -eq 0) {
            if ($Result.DesiredStateVerified) {
                $Result.OperationOutcome = 'OPERATION_VERIFIED'
            }
            else {
                $Result.ExitCode = 4
                $Result.OperationOutcome =
                    'POST_VERIFICATION_FAILED'
            }
        }
    }
    catch {
        $Result.PrimaryError = $_.Exception.Message

        if (
            $null -ne $Result.Elevation -and
            $Result.Elevation.ExitCode -ne 0
        ) {
            $Result.ExitCode = $Result.Elevation.ExitCode
            $Result.OperationOutcome =
                $Result.Elevation.ElevationOutcome
        }
        else {
            $Result.ExitCode = 4
            $Result.OperationOutcome = 'VERIFICATION_FAILED'
        }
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
        Fingerprint = $Fingerprint; TargetId = $(if($Operation -ne "Uninstall"){$State.InstanceId}); Inf = $(if($Operation -ne "Install"){$Removal.PublishedInf}); Affected = @(if($Operation -ne "Install"){$Dependents})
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


function Get-FT105CleanupReport {
    param(
        [string]$Directory,
        [switch]$Preview
    )

    if((Get-Variable FT105Portable -Scope Script -ValueOnly -ErrorAction SilentlyContinue) -eq $true){if(Test-FT105WindowsAdministrator){throw "Elevated cleanup blocked."}; $Report=Invoke-FT105MenuBackend -Name "manage-windows-driver.ps1" -Arguments @{Clean=$true;WhatIf=[bool]$Preview;PackageDirectory=$Directory;Confirm=$false}; $Code=$Report.ExitCode}else{
    $Manager = [IO.Path]::Combine(
        [Environment]::GetFolderPath('ProgramFiles'),
        'FT105\WindowsDriverManager\manage-windows-driver.ps1'
    )

    Assert-FT105PinnedFile `
        -Path $Manager `
        -ExpectedHash '78bc857f1d169568b3c438031ef399c925c209459b3a4feaf9b8b8382f660fc9'

    if (-not $Preview -and (Test-FT105WindowsAdministrator)) {
        throw 'Elevated local cleanup is prohibited.'
    }

    $Records = @(
        & $Manager -Clean -QuietPlan:$Preview `
            -PackageDirectory $Directory `
            -WhatIf:$Preview `
            -Confirm:$false
    )

    $Code = $LASTEXITCODE

    if (
        $Records.Count -ne 1 -or
        $Records[0] -isnot [string]
    ) {
        throw 'Unexpected cleanup result inventory.'
    }

    $Report = $Records[0] | ConvertFrom-Json

    }
    if (
        $Report.Operation -ne 'CLEAN' -or
        $Report.ExitCode -ne $Code -or
        $Report.ExitCode -notin (0..9) -or
        $Report.SystemModified -ne $false
    ) {
        throw 'Invalid cleanup report.'
    }

    return $Report
}

function Get-FT105LocalCleanupPlan {
    param([string]$Directory)

    $Report = Get-FT105CleanupReport `
        -Directory $Directory -Preview

    if (
        $Report.ExitCode -ne 0 -or
        $Report.CleanupOutcome -notin @(
            'WHAT_IF', 'ALREADY_CLEAN'
        ) -or
        $Report.LocalFilesModified -ne $false -or
        $Report.Before.PackageState -notin @(
            'VERIFIED', 'NOT_FOUND'
        ) -or
        $Report.Before.Directory -ne $Directory
    ) {
        throw 'Local package cleanup preflight failed.'
    }

    return $Report.Before
}

function Invoke-FT105Purge {
    param(
        [string]$PackageDirectory,

        [Parameter(Mandatory)]
        [scriptblock]$ConfirmAction,

        [switch]$Preview,
        [switch]$NoElevation
    )

    $Result = [PSCustomObject][ordered]@{
        Operation = 'PURGE'
        PurgeOutcome = 'NOT_ATTEMPTED'
        ExitCode = 1
        PackageDirectory = $null
        PackageBefore = $null
        RemovalBefore = $null
        RemovalAfter = $null
        PostVerificationError = $null
        Elevation = $null
        Cleanup = $null
        DesiredStateVerified = $false
        SystemModified = $false
        LocalFilesModified = $false
        PrimaryError = $null
    }

    $Mutex = $null
    $RemovalCompleted = $false

    try {
        $Source = ConvertTo-FT105LocalPath $PackageDirectory
        $Result.PackageDirectory = $Source

        $Result.PackageBefore =
            Get-FT105LocalCleanupPlan $Source

        $Result.RemovalBefore =
            Get-FT105OperationState 'Uninstall'

        $NeedsRemoval = (
            $Result.RemovalBefore.State -eq 'REMOVAL_ELIGIBLE'
        )

        $NeedsCleanup = (
            $Result.PackageBefore.PackageState -eq 'VERIFIED'
        )

        if (
            -not $NeedsRemoval -and
            $Result.RemovalBefore.State -ne 'REMOVAL_VERIFIED'
        ) {
            $Result.ExitCode = 7
            $Result.PurgeOutcome = 'REMOVAL_PREFLIGHT_BLOCKED'

            return $Result
        }

        if (-not $NeedsRemoval -and -not $NeedsCleanup) {
            $Result.ExitCode = 0
            $Result.PurgeOutcome = 'ALREADY_PURGED'
            $Result.DesiredStateVerified = $true

            return $Result
        }

        if ($Preview) {
            $Result.ExitCode = 0
            $Result.PurgeOutcome = 'WHAT_IF'

            return $Result
        }

        if (Test-FT105WindowsAdministrator) {
            $Result.ExitCode = 7
            $Result.PurgeOutcome = 'ELEVATED_PURGE_BLOCKED'

            return $Result
        }

        if ($NeedsRemoval -and $NoElevation) {
            $Result.ExitCode = 5
            $Result.PurgeOutcome = 'ELEVATION_DISABLED'

            return $Result
        }

        $Approval = $null
        $Description = "Purge FT105; package: $Source"

        if ($NeedsRemoval) {
            $Approval = New-FT105Approval `
                -Operation Uninstall `
                -PackageDirectory $Source `
                -State $Result.RemovalBefore

            $Description += "; $($Approval.Description)"
        }

        if ((& $ConfirmAction $Description $NeedsRemoval $NeedsCleanup $Approval) -ne $true) {
            $Result.ExitCode = 6
            $Result.PurgeOutcome = 'CANCELLED'

            return $Result
        }

        if ($NeedsRemoval) {
            # Never hold the parent mutex across UAC.
            $Result.SystemModified = $null

            $Result.Elevation = Invoke-FT105Elevation `
                -Operation Uninstall `
                -PackageDirectory $Source `
                -ApprovalFingerprint $Approval.Fingerprint

            $Result.SystemModified =
                $Result.Elevation.SystemModified

            if ($Result.Elevation.ExitCode -ne 0) {
                $Result.ExitCode = $Result.Elevation.ExitCode
                $Result.PurgeOutcome =
                    $Result.Elevation.ElevationOutcome

                # Observe independently. Never clean up or promote a failed result.
                if ($Result.Elevation.PostVerificationRequired) {
                    $Result.SystemModified = $null
                    try {
                        $Mutex = Enter-FT105OperationMutex -Mutex (New-FT105OperationMutex)
                        $Result.RemovalAfter = Get-FT105OperationState 'Uninstall'
                        if ($Result.RemovalAfter.State -eq 'REMOVAL_VERIFIED') {
                            $Result.PurgeOutcome = 'REMOVAL_VERIFIED_PURGE_INCOMPLETE'
                        }
                    } catch { $Result.PostVerificationError = $_.Exception.Message }
                    finally {
                        if ($null -ne $Mutex) {
                            try { Exit-FT105OperationMutex -Mutex $Mutex }
                            catch { $Result.PostVerificationError = $_.Exception.Message }
                            $Mutex = $null
                        }
                    }
                }
                return $Result
            }

            $RemovalCompleted = $true
        }

        Write-Information -Tags FT105Local -MessageData "Checking removal and local package..." -InformationAction SilentlyContinue
        $Mutex = Enter-FT105OperationMutex `
            -Mutex (New-FT105OperationMutex)

        $Result.RemovalAfter =
            Get-FT105OperationState 'Uninstall'

        if (
            $Result.RemovalAfter.State -ne 'REMOVAL_VERIFIED'
        ) {
            $Result.ExitCode = 4
            $Result.PurgeOutcome = 'REMOVAL_NOT_VERIFIED'

            return $Result
        }

        $Current = Get-FT105LocalCleanupPlan $Source

        if (
            $Current.PackageState -ne
                $Result.PackageBefore.PackageState
        ) {
            $Result.ExitCode = if ($RemovalCompleted) { 8 } else { 7 }

            $Result.PurgeOutcome = 'CLEANUP_PREFLIGHT_CHANGED'

            return $Result
        }

        if ($Current.PackageState -eq 'VERIFIED') {
            $Result.LocalFilesModified = $null

            $Result.Cleanup = Get-FT105CleanupReport `
                -Directory $Source

            $Result.LocalFilesModified =
                $Result.Cleanup.LocalFilesModified

            if (
                $Result.Cleanup.ExitCode -ne 0 -or
                $Result.Cleanup.CleanupOutcome -notin @(
                    'CLEANUP_COMPLETED', 'ALREADY_CLEAN'
                )
            ) {
                $Result.ExitCode = if ($RemovalCompleted) {
                    8
                }
                elseif ($Result.Cleanup.ExitCode -ne 0) {
                    $Result.Cleanup.ExitCode
                }
                else {
                    4
                }

                $Result.PurgeOutcome = 'CLEANUP_INCOMPLETE'

                return $Result
            }

            $Final = Get-FT105LocalCleanupPlan $Source

            if ($Final.PackageState -ne 'NOT_FOUND') {
                throw 'Local cleanup could not be verified.'
            }
        }

        $Result.ExitCode = 0
        $Result.PurgeOutcome = 'PURGE_COMPLETED'
        $Result.DesiredStateVerified = $true
    }
    catch {
        $Result.PrimaryError = $_.Exception.Message

        $Result.ExitCode = if (
            $RemovalCompleted -or
            $Result.LocalFilesModified -ne $false
        ) {
            8
        }
        else {
            7
        }

        $Result.PurgeOutcome = 'PURGE_INCOMPLETE'
    }
    finally {
        if ($null -ne $Mutex) {
            Exit-FT105OperationMutex -Mutex $Mutex
        }
    }

    return $Result
}

function New-FTPortableArgs($Request,$Channel){if($Channel -cnotmatch '\AFT105\.Worker\.[a-f0-9]{32}\z' -or $Request.Operation -notin 'Install','Uninstall','Reinstall' -or $Request.ApprovalFingerprint -notmatch '\A[a-f0-9]{64}\z'){throw 'Invalid portable request.'}; $data=@{Op=[string]$Request.Operation;Approval=[string]$Request.ApprovalFingerprint;Package=(ConvertTo-FT105LocalPath $Request.PackageDirectory);Source=(ConvertTo-FT105LocalPath $Request.Source);Channel=$Channel;Parent=$PID}|ConvertTo-Json -Compress; $payload=[Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($data)); $run={$ErrorActionPreference='Stop'; $env:PSModulePath=[IO.Path]::Combine($PSHOME,'Modules'); $env:PATH=[Environment]::SystemDirectory; $rc=81; $made=$false; $owned=@(); try{if(!([Security.Principal.WindowsPrincipal]::new([Security.Principal.WindowsIdentity]::GetCurrent())).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)){throw 'Administrator required'}; $q=[Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($payload))|ConvertFrom-Json; if($q.Channel -cnotmatch '\AFT105\.Worker\.([a-f0-9]{32})\z'){throw 'Invalid channel'}; $leaf='FT105-Worker-'+$Matches[1]; $pins=@{'invoke-ft105-elevated.ps1'=@(28111,'0f4f076854690e0b6a83fd13ac3092ee38dcc2f1bb4da83d083239ee27131346');'manage-windows-driver.ps1'=@(82256,'78bc857f1d169568b3c438031ef399c925c209459b3a4feaf9b8b8382f660fc9');'install-windows-driver.ps1'=@(45649,'1d8cf1bc2134c0fecf2434e5505d3558d2cf0ca2f3db72a9fde951b4c40f4c56')}; $snap=@{}; foreach($n in $pins.Keys){$f=[IO.File]::OpenRead([IO.Path]::Combine($q.Source,$n)); try{if($f.Length -ne $pins[$n][0]){throw 'Size mismatch'}; $bytes=[IO.BinaryReader]::new($f).ReadBytes($pins[$n][0])}finally{$f.Dispose()}; $sha=[Security.Cryptography.SHA256]::Create(); try{$h=[BitConverter]::ToString($sha.ComputeHash($bytes)).Replace('-','')}finally{$sha.Dispose()}; if($h -ne $pins[$n][1]){throw 'Hash mismatch'}; $snap[$n]=$bytes}; $rc=82; $worker='invoke-ft105-elevated.ps1'; $ast=[Management.Automation.Language.Parser]::ParseInput([Text.Encoding]::UTF8.GetString($snap[$worker]),[ref]$null,[ref]$null); foreach($n in 'Assert-SafeDirectoryChain','Assert-RegularItem','Test-UnsafeDirectoryGrant','Assert-TrustedDirectory','Assert-FT105TrustedFile','Assert-FT105PinnedFile'){$fn=@($ast.EndBlock.Statements|Where-Object {$_ -is [Management.Automation.Language.FunctionDefinitionAst] -and $_.Name -ceq $n}); if($fn.Count -ne 1){throw 'Function missing'}; . ([scriptblock]::Create($fn[0].Extent.Text))}; $parent=[IO.Path]::Combine([Environment]::GetFolderPath('Windows'),'SystemTemp'); if(![IO.Directory]::Exists($parent)){$parent=[Environment]::GetFolderPath('ProgramFiles')}; Assert-TrustedDirectory $parent; $stage=Join-Path $parent $leaf; if(Test-Path -LiteralPath $stage){throw 'Collision'}; $acl=[Security.AccessControl.DirectorySecurity]::new(); $acl.SetSecurityDescriptorSddlForm('O:BAG:BAD:P(A;OICI;FA;;;SY)(A;OICI;FA;;;BA)'); $rc=83; $null=[IO.Directory]::CreateDirectory($stage,$acl); $made=$true; Assert-TrustedDirectory $stage; foreach($n in $pins.Keys){$p=Join-Path $stage $n; $fs=[IO.File]::Open($p,'CreateNew','Write','None'); $owned+=$p; try{$fs.Write($snap[$n],0,$snap[$n].Length)}finally{$fs.Dispose()}; Assert-FT105PinnedFile $p $pins[$n][1]}; $rc=84; $LASTEXITCODE=85; & (Join-Path $stage $worker) -Operation $q.Op -PackageDirectory $q.Package -ApprovalFingerprint $q.Approval -PipeName $q.Channel -ParentProcessId $q.Parent; $rc=$LASTEXITCODE}catch{Write-Host $_ -ForegroundColor Red}finally{if($made){try{Set-Location -LiteralPath ([Environment]::SystemDirectory); Assert-TrustedDirectory $stage; foreach($p in $owned){Assert-RegularItem $p; [IO.File]::Delete($p)}; [IO.Directory]::Delete($stage,$false)}catch{$rc=86}}}; exit $rc}; $code='$payload='''+$payload+'''; '+$run.ToString(); $argsText='-NoLogo -NoProfile -NonInteractive -ExecutionPolicy RemoteSigned -EncodedCommand '+[Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($code)); if($argsText.Length -gt 30000){throw 'Portable request too long'}; return $argsText}

function Get-FTLaunchArguments($Request,$Name){if($Request.PSObject.Properties['Source']){return New-FTPortableArgs $Request $Name}; return '-WindowStyle Hidden ' + $Request.ArgumentList + (' -PipeName {0} -ParentProcessId {1}' -f $Name,$PID)}
