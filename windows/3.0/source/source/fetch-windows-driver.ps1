# SPDX-License-Identifier: LGPL-2.1-or-later
# Copyright (C) 2026 Tomas Vafek

[CmdletBinding()]
param(
    [string]$OutputDirectory,
    [switch]$Check, [switch]$ShowTransfer
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$DriverVersion = '16.4.29.7'
$DownloadUrl = 'http://www.redma.com.cn/drivers/a05driver.zip'
$ArchiveSize = 259892
$ArchiveHash = '4a519cf9102fec4582ee1bb5e827e2cddb5990bfd2d07a9afab068c155429721'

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
            $attrs = [IO.File]::GetAttributes($Directory)
        }
        catch [IO.FileNotFoundException], [IO.DirectoryNotFoundException] {
            if ($AllowMissing) {
                continue
            }

            throw
        }

        if ($attrs -band
            [System.IO.FileAttributes]::ReparsePoint) {
            throw [System.Security.SecurityException]::new("Unexpected reparse point: $Directory")
        }

        if (-not ($attrs -band [IO.FileAttributes]::Directory)) {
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

function Receive-FTPackage($path,$info){$clock=[Diagnostics.Stopwatch]::StartNew(); $info.Source=$DownloadUrl; $attempt=@{}; try{Receive-Archive $path 45000 $attempt}catch{$ex=$_.Exception; $retry=$ex.Message -eq 'Download time limit exceeded.'; while($ex){if($ex -is [IO.InvalidDataException] -or $ex -is [Security.SecurityException] -or $ex -is [UnauthorizedAccessException]){throw}; if($ex -is [Net.WebException]){$retry=$ex.Status -in 'Timeout','ConnectFailure','NameResolutionFailure','ReceiveFailure','ConnectionClosed'; if($ex.Response){$status=[int]$ex.Response.StatusCode; $retry=$status -in 404,408,410,429,500,502,503,504; $ex.Response.Dispose()}; break}; $ex=$ex.InnerException}; if(!$retry){throw}; $info.Reason=$_.Exception.Message; $dir=[IO.Path]::GetDirectoryName($path); Assert-SafeDirectoryChain $dir; if($attempt["Created"]){Assert-RegularItem $path; [IO.File]::Delete($path)}; $DownloadUrl='https://files.catbox.moe/kbqlqm.zip'; $left=60000-$clock.ElapsedMilliseconds; if($left -lt 1){throw}; $info.Source=$DownloadUrl; Write-Information -Tags FT105Local -MessageData 'Primary source unavailable. Trying backup...' -InformationAction SilentlyContinue; Receive-Archive $path $left @{}}}
function Show-FTTransfer([long]$Received,[long]$Elapsed,[bool]$Connecting) {
    if(!$ShowTransfer){return}
    try {
        $sec=[int][Math]::Floor($Elapsed/1000)
        if($Connecting){
            $text='Connecting '+('.'*(1+($sec%3)))+'  '+$sec+' s'
        }else{
            $pct=[int][Math]::Floor(100.0*$Received/$ArchiveSize)
            $blocks=[int][Math]::Floor($pct/10)
            $text='[{0}{1}] {2,3}% {3,5:N1}/{4:N1} KiB {5}s' -f ('#'*$blocks),('-'*(10-$blocks)),$pct,($Received/1024),($ArchiveSize/1024),$sec
        }
        $width=[Math]::Min(47,[Console]::WindowWidth-1)
        if($width -ge 18){[Console]::Write("`r"+$text.PadRight($width).Substring(0,$width))}
    }catch{}
}

function Receive-Archive {
    param(
        [string]$Destination,
        [ValidateRange(1, 60000)]
        [int]$DeadlineMilliseconds = 60000, [hashtable]$Attempt=@{}
    )

    Write-Host "DOWNLOAD SOURCE: $DownloadUrl"

    $Timer = [System.Diagnostics.Stopwatch]::StartNew()

    $Request = [System.Net.WebRequest]::Create($DownloadUrl)
    $Request.AllowAutoRedirect = $false; $Request.UserAgent="FT105-DriverManager/3.0"
    $Request.Timeout = 15000
    $Request.ReadWriteTimeout = 15000

    $Response = $null
    $InputStream = $null
    $OutputStream = $null

    try {
        $Remaining = $DeadlineMilliseconds -
            $Timer.ElapsedMilliseconds

        if ($Remaining -le 0) {
            throw 'Download time limit exceeded.'
        }

        if($ShowTransfer){Show-FTTransfer 0 0 $true}
        $ResponseTask = $Request.GetResponseAsync()

        $waitUntil=[Math]::Min([long]$DeadlineMilliseconds, [long]($Timer.ElapsedMilliseconds+15000))
        while(!$ResponseTask.IsCompleted){
            $budget=$waitUntil-$Timer.ElapsedMilliseconds
            if($budget -le 0){throw 'Download time limit exceeded.'}
            if($ResponseTask.Wait([int][Math]::Min([long]250,[long]$budget))){break}
            if($ShowTransfer){Show-FTTransfer 0 $Timer.ElapsedMilliseconds $true}
        }

        $Response = $ResponseTask.GetAwaiter().GetResult()

        if ($Timer.ElapsedMilliseconds -ge
            $DeadlineMilliseconds) {
            throw 'Download time limit exceeded.'
        }

        if ($Response.StatusCode -ne
            [System.Net.HttpStatusCode]::OK) {
            throw 'Unexpected HTTP response.'
        }

        if ($Response.ContentLength -ge 0 -and
            $Response.ContentLength -ne $ArchiveSize) {
            throw [System.IO.InvalidDataException]::new('Unexpected HTTP content length.')
        }

        $InputStream = $Response.GetResponseStream()

        $OutputStream = [System.IO.File]::Open(
            $Destination,
            [System.IO.FileMode]::CreateNew,
            [System.IO.FileAccess]::Write,
            [System.IO.FileShare]::None
        )

        $Buffer = New-Object byte[] 8192
        $Attempt.Created=$true; $Total = 0; $lastPaint=-200

        while ($true) {
            $Remaining = $DeadlineMilliseconds -
                $Timer.ElapsedMilliseconds

            if ($Remaining -le 0) {
                throw 'Download time limit exceeded.'
            }

            $ReadTask = $InputStream.ReadAsync(
                $Buffer, 0, $Buffer.Length
            )

            $waitUntil=[Math]::Min([long]$DeadlineMilliseconds, [long]($Timer.ElapsedMilliseconds+15000))
            while(!$ReadTask.IsCompleted){
                $budget=$waitUntil-$Timer.ElapsedMilliseconds
                if($budget -le 0){throw 'Download time limit exceeded.'}
                if($ReadTask.Wait([int][Math]::Min([long]250,[long]$budget))){break}
                if($ShowTransfer){Show-FTTransfer $Total $Timer.ElapsedMilliseconds $false}
            }

            $Count = $ReadTask.GetAwaiter().GetResult()

            if ($Timer.ElapsedMilliseconds -ge
                $DeadlineMilliseconds) {
                throw 'Download time limit exceeded.'
            }

            if ($Count -eq 0) {
                break
            }

            $Total += $Count

            if ($Total -gt $ArchiveSize) {
                throw [System.IO.InvalidDataException]::new('Download size limit exceeded.')
            }

            $OutputStream.Write($Buffer, 0, $Count)
            if($ShowTransfer -and ($Timer.ElapsedMilliseconds-$lastPaint -ge 100)){Show-FTTransfer $Total $Timer.ElapsedMilliseconds $false; $lastPaint=$Timer.ElapsedMilliseconds}
        }

        if ($Total -ne $ArchiveSize) {
            throw [System.IO.InvalidDataException]::new('Downloaded archive size mismatch.')
        }

        if($ShowTransfer){Show-FTTransfer $Total $Timer.ElapsedMilliseconds $false}
        Write-Host "DOWNLOADED: $Total bytes"
    }
    catch {
        try {
            $Request.Abort()
        }
        catch {
            Write-Warning 'Request abort reported an error.'
        }

        throw
    }
    finally {
        if($ShowTransfer){try{[Console]::WriteLine()}catch{}}
        if ($null -ne $OutputStream) {
            $OutputStream.Dispose()
        }

        if ($null -ne $InputStream) {
            $InputStream.Dispose()
        }

        if ($null -ne $Response) {
            $Response.Dispose()
        }
    }

    Assert-FileIdentity `
        -Path $Destination `
        -Size $ArchiveSize `
        -Hash $ArchiveHash

    Write-Host 'DOWNLOAD VALIDATION: PASS'
}

function Expand-VerifiedArchive {
    param(
        [string]$Archive,
        [string]$Destination
    )

    Add-Type -AssemblyName System.IO.Compression
    Add-Type -AssemblyName System.IO.Compression.FileSystem

    $Zip = [System.IO.Compression.ZipFile]::OpenRead(
        $Archive
    )

    try {
        if ($Zip.Entries.Count -ne $ExpectedFiles.Count) {
            throw [System.IO.InvalidDataException]::new('Unexpected archive inventory.')
        }

        foreach ($Expected in $ExpectedFiles) {
            $Entries = @(
                $Zip.Entries | Where-Object {
                    $_.FullName -ceq $Expected.Name
                }
            )

            if ($Entries.Count -ne 1) {
                throw [System.IO.InvalidDataException]::new("Unexpected archive member: $($Expected.Name)")
            }

            $Entry = $Entries[0]

            if ($Entry.Length -ne $Expected.Size) {
                throw [System.IO.InvalidDataException]::new("Invalid archive member size: $($Expected.Name)")
            }

            $Path = Join-Path $Destination $Expected.Name

            $Source = $Entry.Open()
            $Output = $null

            try {
                $Output = [System.IO.File]::Open(
                    $Path,
                    [System.IO.FileMode]::CreateNew,
                    [System.IO.FileAccess]::Write,
                    [System.IO.FileShare]::None
                )

                $Buffer = New-Object byte[] 8192
                $Total = 0

                while (($Count = $Source.Read(
                    $Buffer, 0, $Buffer.Length
                )) -gt 0) {
                    $Total += $Count

                    if ($Total -gt $Expected.Size) {
                        throw [System.IO.InvalidDataException]::new('Archive expansion limit exceeded.')
                    }

                    $Output.Write($Buffer, 0, $Count)
                }

                if ($Total -ne $Expected.Size) {
                    throw [System.IO.InvalidDataException]::new('Extracted file size mismatch.')
                }
            }
            finally {
                if ($null -ne $Output) {
                    $Output.Dispose()
                }

                $Source.Dispose()
            }

            Write-Host "EXTRACTED: $($Expected.Name)"
        }
    }
    finally {
        $Zip.Dispose()
    }

    Assert-Package $Destination
}

function Remove-AcquisitionWorkspace {
    param(
        [string]$Directory,
        [bool]$StagingCreated
    )

    Assert-SafeDirectoryChain $Directory
    Assert-RegularItem $Directory

    $Package = Join-Path $Directory 'package'
    $Archive = Join-Path $Directory 'a05driver.zip'

    if ($StagingCreated -and
        (Test-Path -LiteralPath $Package)) {

        Assert-RegularItem $Package

        foreach ($Entry in $ExpectedFiles) {
            $File = Join-Path $Package $Entry.Name

            if (Test-Path -LiteralPath $File) {
                Assert-RegularItem $File
                [System.IO.File]::Delete($File)
            }
        }

        [System.IO.Directory]::Delete($Package, $false)
    }

    if (Test-Path -LiteralPath $Archive) {
        Assert-RegularItem $Archive
        [System.IO.File]::Delete($Archive)
    }

    [System.IO.Directory]::Delete($Directory, $false)

    Write-Host 'ACQUISITION WORKSPACE CLEANUP: PASS'
}


function Get-AcquisitionExitCode {
    param(
        [System.Management.Automation.ErrorRecord]$Failure,
        [string]$Phase
    )

    if ($Phase -eq 'CHECK_MISSING') {
        return 3
    }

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

        if ($Phase -eq 'VERIFY' -and (
            $Exception -is [System.IO.FileNotFoundException] -or
            $Exception -is [System.IO.DirectoryNotFoundException] -or
            $Exception -is [System.Management.Automation.ItemNotFoundException]
        )) {
            return 4
        }

        $Exception = $Exception.InnerException
    }

    return 1
}

# SPDX-License-Identifier: LGPL-2.1-or-later
# Copyright (C) 2026 Tomas Vafek

function Test-FT105AcquisitionAdministrator {
    if (
        [Environment]::OSVersion.Platform -ne
            [PlatformID]::Win32NT
    ) {
        return $false
    }

    $Identity = [Security.Principal.WindowsIdentity]::GetCurrent()

    try {
        $Principal = [Security.Principal.WindowsPrincipal]::new(
            $Identity
        )

        return (
            $Identity.IsSystem -or
            $Principal.IsInRole(
                [Security.Principal.WindowsBuiltInRole]::Administrator
            )
        )
    }
    finally {
        $Identity.Dispose()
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

$FT105OperationMutex = $null

try {

$Destination = $null
$Phase = 'INITIALIZE'
$PackageState = 'NOT_CHECKED'
$PackageAction = 'NONE'
$PrimaryError = $null
$CleanupError = $null
$CleanupState = 'NOT_REQUIRED'
$Workspace = $null
$WorkspaceCreated = $false; $transfer=@{Source=$null;Reason=$null}
$StagingCreated = $false
$ExitCode = 1

try {
    Write-Host '===== FT105 WINDOWS DRIVER ACQUISITION ====='
    Write-Host "DRIVER VERSION: $DriverVersion"

    if ([Environment]::OSVersion.Platform -ne [PlatformID]::Win32NT) {
        throw 'This utility requires Windows.'
    }

    if (-not $Check) {
        $Phase = 'AUTHORIZATION'

        if (Test-FT105AcquisitionAdministrator) {
            throw 'ELEVATED_DOWNLOAD_BLOCKED'
        }

        $Phase = 'INITIALIZE'
    }

    if (
        -not $Check -and
        [Environment]::OSVersion.Platform -eq
            [PlatformID]::Win32NT
    ) {
        $Phase = 'LOCK'

        $FT105OperationMutex = Enter-FT105OperationMutex `
            -Mutex (New-FT105OperationMutex)

        $Phase = 'INITIALIZE'
    }

    if ([string]::IsNullOrWhiteSpace($OutputDirectory)) {
        $LocalAppData = [Environment]::GetFolderPath(
            'LocalApplicationData'
        )

        if ([string]::IsNullOrWhiteSpace($LocalAppData)) {
            throw 'Local application data directory unavailable.'
        }

        $OutputDirectory = Join-Path $LocalAppData `
            "FT105\WindowsDriver\$DriverVersion"
    }

    $Phase = 'PATH'

    $Destination = [System.IO.Path]::GetFullPath(
        $OutputDirectory
    )

    if ($Destination -eq
        [System.IO.Path]::GetPathRoot($Destination)) {
        throw [System.Security.SecurityException]::new('Root directory cannot be a package destination.')
    }

    $Destination = $Destination.TrimEnd(
        [char[]]@(
            [System.IO.Path]::DirectorySeparatorChar,
            [System.IO.Path]::AltDirectorySeparatorChar
        )
    )

    Assert-SafeDirectoryChain $Destination -AllowMissing

    Write-Host "DESTINATION: $Destination"

    if (Test-Path -LiteralPath $Destination) {
        $Phase = 'VERIFY'
        $PackageState = 'UNVERIFIED'

        Write-Information -Tags FT105Local -MessageData "Checking package integrity..." -InformationAction SilentlyContinue; Assert-Package $Destination

        $PackageState = 'VERIFIED'
        $PackageAction = 'PRESERVED'

        Write-Host 'Existing verified package preserved.'
    }
    elseif ($Check) {
        $Phase = 'CHECK_MISSING'
        $PackageState = 'NOT_FOUND'

        throw 'Driver package not found.'
    }
    else {
        $Phase = 'PREPARE'
        $PackageState = 'NOT_FOUND'

        $Parent = [System.IO.Path]::GetDirectoryName(
            $Destination
        )

        Assert-SafeDirectoryChain $Parent -AllowMissing

        [System.IO.Directory]::CreateDirectory($Parent) |
            Out-Null

        Assert-SafeDirectoryChain $Parent

        $Workspace = Join-Path $Parent (
            '.ft105-download-' +
            [Guid]::NewGuid().ToString('N')
        )

        New-Item -ItemType Directory -Path $Workspace |
            Out-Null

        $WorkspaceCreated = $true

        $Archive = Join-Path $Workspace 'a05driver.zip'
        $Staging = Join-Path $Workspace 'package'

        New-Item -ItemType Directory -Path $Staging |
            Out-Null

        $StagingCreated = $true

        Assert-SafeDirectoryChain $Workspace
        Assert-SafeDirectoryChain $Staging

        $Phase = 'DOWNLOAD'

        Write-Information -Tags FT105Local -MessageData "Downloading driver package..." -InformationAction SilentlyContinue; Receive-FTPackage $Archive $transfer

        Assert-SafeDirectoryChain $Staging

        $Phase = 'VERIFY'

        Write-Information -Tags FT105Local -MessageData "Verifying and extracting package..." -InformationAction SilentlyContinue; Expand-VerifiedArchive `
            -Archive $Archive `
            -Destination $Staging

        Assert-SafeDirectoryChain $Staging
        Assert-SafeDirectoryChain $Parent

        $Phase = 'PUBLISH'
        $PackageState = 'UNKNOWN'

        [System.IO.Directory]::Move(
            $Staging, $Destination
        )

        $Phase = 'VERIFY'
        $PackageState = 'UNVERIFIED'
        $PackageAction = 'DOWNLOADED'

        Write-Information -Tags FT105Local -MessageData "Checking package integrity..." -InformationAction SilentlyContinue; Assert-Package $Destination

        $PackageState = 'VERIFIED'
    }

    $Phase = 'COMPLETE'
    $ExitCode = 0
}
catch {
    [Console]::Error.WriteLine(
        "ERROR: $($_.Exception.Message)"
    )

    $PrimaryError = $_.Exception.Message

    if ($Phase -in @('LOCK', 'AUTHORIZATION')) {
        $ExitCode = 7
    }
    else {
        $ExitCode = Get-AcquisitionExitCode `
            -Failure $_ -Phase $Phase
    }
}
finally {
    $PrimaryExitCode = $ExitCode

    if ($WorkspaceCreated) {
        try {
            Remove-AcquisitionWorkspace `
                -Directory $Workspace `
                -StagingCreated $StagingCreated

            $CleanupState = 'COMPLETE'
        }
        catch {
            $CleanupState = 'FAILED'
            $CleanupError = $_.Exception.Message
            [Console]::Error.WriteLine(
                "WORKSPACE CLEANUP ERROR: $($_.Exception.Message)"
            )

            Write-Warning "Retained acquisition workspace: $Workspace"

            if ($PrimaryExitCode -eq 0) {
                $ExitCode = 8
            }
        }
    }
}

if ($ExitCode -eq 0) {
    Write-Host 'WINDOWS DRIVER ACQUISITION: SUCCESS'
    Write-Host 'No changes were made to installed drivers.'
    Write-Host 'Windows signature trust validation is separate.'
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

$Operation = if ($Check) {
    'CHECK'
}
else {
    'DOWNLOAD'
}

$Result = [ordered]@{
    Operation = $Operation
    Outcome = $OutcomeNames[$ExitCode]
    ExitCode = $ExitCode
    PrimaryOutcome = $OutcomeNames[$PrimaryExitCode]
    PrimaryExitCode = $PrimaryExitCode
    Phase = $Phase
    DriverVersion = $DriverVersion
    Destination = $Destination
    PackageState = $PackageState
    PackageAction = $PackageAction
    PrimaryError = $PrimaryError
    CleanupState = $CleanupState
    CleanupError = $CleanupError
    CleanupWorkspace = $null
    DriverInstallationPerformed = $false; DownloadSource=$transfer.Source; PrimaryDownloadError=$transfer.Reason
}

if ($CleanupState -eq "FAILED") { $Result.CleanupWorkspace = $Workspace }
Write-Output ($Result | ConvertTo-Json -Depth 4 -Compress)

exit $ExitCode
}
finally {
    if ($null -ne $FT105OperationMutex) {
        Exit-FT105OperationMutex -Mutex $FT105OperationMutex
    }
}
