# SPDX-License-Identifier: LGPL-2.1-or-later
# Copyright (C) 2026 Tomas Vafek

[CmdletBinding()]
param(
    [string]$Operation = 'Menu',

    [string]$PackageDirectory,

    [switch]$WhatIf,
    [switch]$NoElevation,
    [switch]$NonInteractive,
    [switch]$Approve,
    [switch]$Portable, [switch]$Json, [string]$DataRoot
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function Invoke-FT105MenuBackend {
    param(
        [ValidateSet(
            'fetch-windows-driver.ps1',
            'install-windows-driver.ps1',
            'manage-windows-driver.ps1'
        )]
        [string]$Name,

        [hashtable]$Arguments
    )

    $Path = Join-Path $script:FT105Root $Name

    if($script:FT105Portable){$fetch=$Name -ceq 'fetch-windows-driver.ps1'; if($fetch){$size=26364; $pin='9f70262cc11939a10d885e3ea10e074a3a8b450f767a64704f6905e9bde0d084'; $check=$Arguments.ContainsKey('Check'); if(!$Arguments.OutputDirectory -or ($check -and ($Arguments.Check -ne $true -or $Arguments.Count -ne 2)) -or (!$check -and $Arguments.Count -ne 1)){throw 'Invalid download request.'}}elseif($Name -ceq 'install-windows-driver.ps1' -and $Arguments.Count -eq 1 -and $Arguments.PackageDirectory){$size=45649; $pin='1d8cf1bc2134c0fecf2434e5505d3558d2cf0ca2f3db72a9fde951b4c40f4c56'}elseif($Name -ceq 'manage-windows-driver.ps1' -and (($Arguments.Count -eq 1 -and (($Arguments.ContainsKey("Status") -and $Arguments.Status -eq $true) -or ($Arguments.ContainsKey("RemovalPlan") -and $Arguments.RemovalPlan -eq $true))) -or ($Arguments.Count -eq 4 -and $Arguments.Clean -eq $true -and $Arguments.WhatIf -is [bool] -and $Arguments.Confirm -eq $false -and $Arguments.PackageDirectory -ceq $script:Directory))){$size=82256; $pin='78bc857f1d169568b3c438031ef399c925c209459b3a4feaf9b8b8382f660fc9'}else{throw 'Portable backend blocked.'}; if([IO.File]::GetAttributes($Path) -band [IO.FileAttributes]::ReparsePoint){throw 'Unsafe backend.'}; $lock=[IO.File]::OpenRead($Path); try{if($lock.Length -ne $size -or (Get-FileHash -InputStream $lock -Algorithm SHA256).Hash -ne $pin){throw 'Backend mismatch.'}; $errOut=[Console]::Error; try{[Console]::SetError([IO.TextWriter]::Null); $Records=@(if($fetch){$show=(!$check -and $script:Operation -eq 'Menu' -and !$script:FT105Quiet); & $Path -OutputDirectory $Arguments.OutputDirectory -Check:$check -ShowTransfer:$show}elseif($Name -ceq 'manage-windows-driver.ps1'){if($Arguments.Count -eq 4){$dry=[bool]$Arguments.WhatIf; & $Path -Clean -PackageDirectory $script:Directory -WhatIf:$dry -QuietPlan:$dry -Confirm:$false}elseif($Arguments.ContainsKey("RemovalPlan")){& $Path -RemovalPlan}else{& $Path -Status}}else{& $Path -PackageDirectory $Arguments.PackageDirectory -Install:$false})}finally{[Console]::SetError($errOut)}}finally{$lock.Dispose()}}else{
    Assert-FT105PinnedFile `
        -Path $Path `
        -ExpectedHash $script:FT105Hashes[$Name]

    $Records = @(& $Path @Arguments)
    }
    $Code = $LASTEXITCODE

    if (
        $Records.Count -ne 1 -or
        $Records[0] -isnot [string]
    ) {
        throw 'Unexpected backend result inventory.'
    }

    $Report = $Records[0] | ConvertFrom-Json

    if (
        $Report.ExitCode -ne $Code -or
        $Code -notin (0..9)
    ) {
        throw 'Invalid backend exit code.'
    }

    return $Report
}

function Get-FT105MenuStatus($Directory){$rows=@(); $keys=@('DriverInfPath','DriverProvider','DriverVersion','ProblemCode'); $known=$true; $props=@(); try{$dev=@((Get-PnpDevice -PresentOnly -ErrorAction Stop).Where({$_.InstanceId -match '^USB\\(VID_3274&PID_8002&MI_02)\\'}))}catch{$known=$false; $dev=@()}; if($dev.Count){try{$props=@(); $propertyKeys=[string[]]@($keys | ForEach-Object {"DEVPKEY_Device_$_"}); foreach($device in $dev){$deviceId=[string]$device.InstanceId;  try{$items=@(Get-PnpDeviceProperty -InstanceId $deviceId -KeyName $propertyKeys -ErrorAction Stop); $valid=@($items | Where-Object {$_.InstanceId -eq $deviceId});  if($items.Count -eq 4 -and $valid.Count -eq 4){$props+=$valid}else{}}catch{}}}catch{  $props=@()}};   foreach($model in 'FT105'){$ft=$model -eq 'FT105'; $usb='3274:8002'; $prefix='USB\VID_3274&PID_8002&MI_02\*'; $hits=@($dev | Where-Object {$_.InstanceId -like $prefix}); $status=if(!$known){'Unknown'}elseif(!$hits.Count){'Not connected'}elseif($hits.Count -gt 1){'Multiple'}else{'Connected'}; $driver='Unknown'; if($hits.Count -eq 1){$map=@{}; foreach($k in $keys){$v=@($props | Where-Object {$_.InstanceId -eq $hits[0].InstanceId -and $_.KeyName -eq "DEVPKEY_Device_$k"}); if($v.Count -eq 1){
 $field=$v[0].PSObject.Properties['Data']
 if($null -ne $field -and $null -ne $field.Value){$map[$k]=$field.Value}
}};  if($map.ContainsKey('ProblemCode') -and $map.ProblemCode -eq 28 -and !$map.ContainsKey('DriverInfPath') -and !$map.ContainsKey('DriverProvider') -and !$map.ContainsKey('DriverVersion')){$driver='Not installed'}elseif($map.Count -eq 4 -and $map.ProblemCode -eq 0 -and $map.DriverInfPath -match '\.inf$' -and $map.DriverVersion -and $map.DriverProvider){$driver=if($ft -and ($map.DriverProvider -ne 'Microarray' -or $map.DriverVersion -ne '16.4.29.7')){'Other driver'}else{'Installed'}}
 if($driver -eq 'Unknown'){
  try{
   $diag=Invoke-FT105MenuBackend -Name 'manage-windows-driver.ps1' -Arguments @{Status=$true} 6>$null
   $live=@($diag.Devices | Where-Object {$_.Present -eq $true})
   if($diag.Operation -ceq 'DIAGNOSTICS' -and $diag.ExitCode -eq 0 -and $diag.SystemModified -eq $false -and
      $diag.ConnectedDeviceCount -eq 1 -and $live.Count -eq 1 -and $live[0].InstanceId -eq $hits[0].InstanceId -and
      $live[0].BindingState -ceq 'NO_DRIVER'){
     $driver='Not installed'
     $null=$map.Remove('DriverVersion')
   }
  }catch{$driver='Unknown'}
 }
}; $rows+=[pscustomobject]@{Cells=@($model,$usb,$status,$driver)}}; $script:deviceMs=$menuTimer.ElapsedMilliseconds; $pkg='Unknown'; try{$r=Invoke-FT105MenuBackend -Name 'fetch-windows-driver.ps1' -Arguments @{Check=$true;OutputDirectory=$Directory} 6>$null; if($r.ExitCode -eq 0 -and $r.PackageState -eq 'VERIFIED'){$pkg='Verified'}elseif($r.PackageState -eq 'NOT_FOUND'){$pkg='Not found'}elseif($r.PackageState -eq 'UNVERIFIED'){$pkg='Unverified'}}catch{$pkg='Unknown'}; [pscustomobject]@{Rows=$rows;Package=$pkg;DriverVersion=$(if($hits.Count -eq 1 -and $map.ContainsKey("DriverVersion") -and $map.DriverVersion){$map.DriverVersion}else{"Unknown"});PackageVersion=$(if($pkg -eq "Verified"){$r.DriverVersion}else{"Unknown"})}}; function Show-FT105Menu($State,$Directory,$LastOperation){ $c=$State.Rows[0].Cells; $width=[Math]::Max(1,[Math]::Min(39,($Host.UI.RawUI.WindowSize.Width-1))); $bar='='*$width; $line='-'*$width; Clear-Host; Write-Host $bar -ForegroundColor Cyan; Write-Host 'FT105 Fingerprint Driver Manager' -ForegroundColor Cyan; Write-Host 'Version 3.0'; Write-Host $bar -ForegroundColor Cyan; Write-Host ''; $labels=@('Device model','USB ID','Device status','Driver','Local package'); $values=@($c[0],$c[1],$c[2],$c[3],$State.Package); foreach($i in 0..4){Write-Host ($labels[$i].PadRight(13)+' : ') -NoNewline; $v=$values[$i]; if($v -in 'Connected','Installed','Verified'){Write-Host $v -ForegroundColor Green -NoNewline}elseif($v -in 'Unknown','Not connected','Not installed','Other driver','Multiple','Not found','Unverified'){Write-Host $v -ForegroundColor Yellow -NoNewline}else{Write-Host $v -NoNewline}; if($i -eq 3 -and $State.DriverVersion -ne 'Unknown'){Write-Host " ($($State.DriverVersion))" -NoNewline}; if($i -eq 4 -and $State.PackageVersion -ne 'Unknown'){Write-Host " ($($State.PackageVersion))" -NoNewline}; Write-Host ''}; Write-Host ''; Write-Host $line; foreach($item in '1. Download driver package','2. Verify driver package','','3. Install driver','4. Uninstall driver','5. Reinstall driver','','6. Clean local package','7. Purge driver and package','','8. Device and driver diagnostics','9. Help / About'){Write-Host $item}; Write-Host $line; Write-Host '0. Exit'; Write-Host $bar -ForegroundColor Cyan; Write-Host ''}

function Get-FT105MenuChoice {
    param([string]$Operation)

    $Choices = @{
        Download = '1'
        Verify = '2'
        Install = '3'
        Uninstall = '4'
        Reinstall = '5'
        Clean = '6'
        Purge = '7'
        Status = '8'
        Help = '9'
    }

    if (-not $Choices.ContainsKey($Operation)) {
        throw 'Unsupported operation.'
    }

    return $Choices[$Operation]
}

function Confirm-FT105Screen($Choice,$State,$Directory,$Description,$Remove,$Clean,$Plan){Write-FT105LogEvent $script:FT105LastJournal "CONFIRMATION" $Description; $title=@{'3'='Install driver';'4'='Uninstall driver';'5'='Reinstall driver';'6'='Clean local package';'7'='Purge driver and package'}[$Choice]; if(!$title){throw 'Invalid choice'}; if($Choice -eq '7' -and ($Remove -isnot [bool] -or $Clean -isnot [bool] -or !($Remove -or $Clean))){throw 'Invalid purge plan'}; $c=$State.Rows[0].Cells; $width=[Math]::Max(1,[Math]::Min(46,($Host.UI.RawUI.WindowSize.Width-1))); $bar='='*$width; $line='-'*$width; Clear-Host; Write-Host $bar -ForegroundColor Cyan; Write-Host 'FT105 Fingerprint Driver Manager' -ForegroundColor Cyan; Write-Host $title -ForegroundColor Cyan; Write-Host $bar -ForegroundColor Cyan; Write-Host ''; $labels=@('Device model','USB ID','Device status','Driver','Local package'); $values=@($c[0],$c[1],$c[2],$c[3],$State.Package); foreach($i in 0..4){Write-Host ($labels[$i].PadRight(13)+' : ') -NoNewline; $v=$values[$i]; if($v -in 'Connected','Installed','Verified'){Write-Host $v -ForegroundColor Green -NoNewline}elseif($v -in 'Unknown','Not connected','Not installed','Other driver','Multiple','Not found','Unverified'){Write-Host $v -ForegroundColor Yellow -NoNewline}else{Write-Host $v -NoNewline}; if($i -eq 3 -and $State.DriverVersion -ne 'Unknown'){Write-Host " ($($State.DriverVersion))" -NoNewline}; if($i -eq 4 -and $State.PackageVersion -ne 'Unknown'){Write-Host " ($($State.PackageVersion))" -NoNewline}; Write-Host ''}; Write-Host ''; Write-Host $line;  Write-Host ''; if($Choice -in '3','4'){Write-Host $(if($Choice -eq '3'){'The following driver will be installed:'}else{'The following driver will be removed:'}); Write-Host 'Provider      : Microarray'; Write-Host 'Version       : 16.4.29.7'; Write-Host 'Architecture  : x64'; if($Choice -eq '4'){Write-Host 'The local package will be preserved.'}}; if($Choice -eq '5'){Write-Host '1. Verify the installation package.'; Write-Host '2. Prepare a recovery copy.'; Write-Host '3. Remove the current driver.'; Write-Host '4. Install the verified driver.'; Write-Host '5. Verify the installation.'}; if($Choice -eq '6'){Write-Host 'The local driver package will be deleted:'}; if($Choice -eq '7'){Write-Host 'The following items will be removed:'; if($Remove){Write-Host 'Installed FT105 driver' -ForegroundColor Yellow}; if($Clean){Write-Host 'Local driver package' -ForegroundColor Yellow}}; if($Choice -eq '6' -or $Clean){$path=$Directory; while($path.Length -gt $width){$cut=$path.Substring(0,$width).LastIndexOf('\')+1; if(!$cut){$cut=$width}; Write-Host $path.Substring(0,$cut); $path=$path.Substring($cut)}; Write-Host $path}; if($Choice -eq '6'){Write-Host ''; Write-Host 'The installed driver will be preserved.' -ForegroundColor Green; Write-Host 'The package can be downloaded again.'}; if($Choice -in '3','4','5' -or $Remove){if(!$Plan){throw 'Missing approval details'}; Write-Host ''; function Show-FTIdentity($label,$value){$pad=if($width -gt 24){16}else{0}; if(!$pad){Write-Host $label}; $lead=$label.PadRight(14)+': '; $span=$width-$pad; while($value.Length -gt 0){$n=[Math]::Min($span,$value.Length); if($value.Length -gt $n){$at=$value.Substring(0,$n).LastIndexOf('\'); if($at -gt 0){$n=$at+1}}; Write-Host ($lead.Substring(0,$pad)+$value.Substring(0,$n)); $lead=' '*16; $value=$value.Substring($n)}}; if($Plan.TargetId){Show-FTIdentity 'Target' $Plan.TargetId}; if($Plan.Inf){Write-Host "Driver INF    : $($Plan.Inf)"; $deps=@($Plan.Affected); if($deps.Count -eq 1 -and $deps[0].InstanceId -eq $Plan.TargetId){Write-Host 'Dependents    : 1 (target device)'}else{Write-Host "Dependents    : $($deps.Count)"; foreach($d in $deps){$label=if($d.Present){'Connected'}else{'Not connected'}; Show-FTIdentity $label $d.InstanceId}}}; Write-Host ''; Write-Host 'Administrator privileges are required.' -ForegroundColor Yellow; Write-Host 'Windows will display a UAC prompt.' -ForegroundColor Yellow}; Write-Host $line; Confirm-FT105MenuOperation ''}
function Confirm-FT105MenuOperation {
    param(
        [string]$Description,
        [switch]$Approved,
        [switch]$NonInteractive
    )

    if ($Approved) {
        return $true
    }

    if ($NonInteractive) {
        return $false
    }

    Write-Host $Description
    Write-Host "Type YES (uppercase) to confirm" -ForegroundColor Yellow
    Write-Host "or press Enter to cancel: " -ForegroundColor Yellow -NoNewline
    $answer = Read-Host
    $confirmed = ($answer -ceq "YES" -and [string]::Equals($answer,"YES",[StringComparison]::Ordinal))
    if ($confirmed -and $script:Operation -eq 'Menu') {
        Clear-Host
        Write-Host 'FT105 Fingerprint Driver Manager' -ForegroundColor Cyan
        Write-Host ''
    }
    return $confirmed
}

function Write-FT105StatusValue {
    param(
        [string]$Label,
        [string]$Value
    )

    $Color = switch ($Value) {
        { $_ -in @(
            'VERIFIED', 'CONNECTED',
            'EXPECTED_PACKAGE', 'EXPECTED_DRIVER'
        ) } { 'Green'; break }

        { $_ -in @(
            'UNKNOWN', 'UNVERIFIED',
            'INCONSISTENT', 'OTHER_OR_UNVERIFIED',
            'MULTIPLE_PACKAGES', 'MULTIPLE_DEVICES'
        ) } { 'Yellow'; break }

        default { 'Gray' }
    }

    Write-Host ($Label.PadRight(16) + ': ') -NoNewline
    Write-Host $Value -ForegroundColor $Color
}

function Show-FT105OperationResult {
    param([object]$Report)

    $Outcome = 'RESULT_AVAILABLE'

    foreach ($Name in @(
        'PurgeOutcome',
        'OperationOutcome',
        'CleanupOutcome',
        'RemovalOutcome',
        'InstallOutcome',
        'Outcome'
    )) {
        $Property = $Report.PSObject.Properties[$Name]

        if (
            $null -ne $Property -and
            -not [string]::IsNullOrWhiteSpace(
                [string]$Property.Value
            )
        ) {
            $Outcome = [string]$Property.Value
            break
        }
    }

    $Color = switch ([int]$Report.ExitCode) {
        0 { 'Green' }
        6 { 'Yellow' }
        8 { 'Yellow' }
        9 { 'Yellow' }
        default { 'Red' }
    }

    if ($Outcome -eq 'WHAT_IF') {
        $Color = 'Cyan'
    }

    Write-Host ''
    Write-Host ('-' * 58)
    Write-Host "Operation : $($Report.Operation)"
    Write-Host "Result    : $Outcome" -ForegroundColor $Color
    Write-Host "Exit code : $($Report.ExitCode)"

    foreach ($Name in @(
        'PrimaryError', 'CleanupError',
        'PostVerificationError'
    )) {
        $Property = $Report.PSObject.Properties[$Name]

        if (
            $null -ne $Property -and
            -not [string]::IsNullOrWhiteSpace(
                [string]$Property.Value
            )
        ) {
            Write-Host "$Name`: $($Property.Value)" `
                -ForegroundColor Yellow
        }
    }

    if ($Report.ExitCode -eq 9) {
        Write-Host 'Manual Windows restart required.' `
            -ForegroundColor Yellow
    }

    if ($Report.ExitCode -eq 8) {
        Write-Host 'Operation incomplete. Review diagnostics.' `
            -ForegroundColor Yellow
    }

    Write-Host ('-' * 58)
}

function Show-FT105Help {
    Write-Host 'FT105 Fingerprint Driver Manager V3'
    Write-Host 'Supported device: USB VID 3274 / PID 8002 / MI_02'
    Write-Host 'Expected driver version: 16.4.29.7'
    Write-Host ''
    Write-Host 'Install, Uninstall and Reinstall require UAC.'
    Write-Host 'Clean removes only the verified local package.'
    Write-Host 'Purge removes the driver and then the local package.'
    Write-Host 'Reinstall retains recovery staging on incomplete operations.'
    Write-Host 'The manager never automatically restarts Windows.'
    Write-Host 'Windows Hello operation requires functional verification.'
    Write-Host 'This development version is not approved for production.'
}

function Invoke-FT105MenuChoice {
    param(
        [ValidateSet('1','2','3','4','5','6','7','8','9')]
        [string]$Choice,

        [string]$Directory,

        [scriptblock]$ConfirmAction,

        [switch]$Preview,
        [switch]$NoElevation
    )

    switch ($Choice) {
        '1' {
            if ($Preview) {
                return [PSCustomObject]@{
                    Operation = 'DOWNLOAD'
                    Outcome = 'WHAT_IF'
                    ExitCode = 0
                }
            }

            return Invoke-FT105MenuBackend `
                -Name 'fetch-windows-driver.ps1' `
                -Arguments @{ OutputDirectory = $Directory }
        }

        '2' {
            return Invoke-FT105MenuBackend `
                -Name 'install-windows-driver.ps1' `
                -Arguments @{ PackageDirectory = $Directory }
        }

        { $_ -in @('3','4','5') } {
            $Operation = @{
                '3' = 'Install'
                '4' = 'Uninstall'
                '5' = 'Reinstall'
            }[$Choice]

            return Invoke-FT105ConfirmedOperation `
                -Operation $Operation `
                -PackageDirectory $Directory `
                -ConfirmAction $ConfirmAction `
                -Preview:$Preview `
                -NoElevation:$NoElevation
        }

        '6' {
            if (
                -not $Preview -and
                (& $ConfirmAction "Clean local package: $Directory") -ne $true
            ) {
                return [PSCustomObject]@{
                    Operation = 'CLEAN'
                    ExitCode = 6
                    CleanupOutcome = 'CANCELLED'
                    LocalFilesModified = $false
                }
            }

            return Invoke-FT105MenuBackend `
                -Name 'manage-windows-driver.ps1' `
                -Arguments @{
                    Clean = $true
                    WhatIf = [bool]$Preview
                    PackageDirectory = $Directory
                    Confirm = $false
                }
        }

        '7' {
            return Invoke-FT105Purge `
                -PackageDirectory $Directory `
                -ConfirmAction $ConfirmAction `
                -Preview:$Preview `
                -NoElevation:$NoElevation
        }

        '8' {
            return Invoke-FT105MenuBackend `
                -Name 'manage-windows-driver.ps1' `
                -Arguments @{ Status = $true }
        }

        '9' {
            if($script:Operation -ne "Menu"){Show-FT105Help}

            return [PSCustomObject]@{
                Operation = 'HELP'
                ExitCode = 0
            }
        }
    }
}

function Assert-FT105LogFolder([string]$Folder) {
    $node = [IO.DirectoryInfo]::new($Folder)
    while ($null -ne $node) {
        $node.Refresh()
        if (!$node.Exists -or ($node.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
            throw 'Unsafe or unavailable log directory.'
        }
        $node = $node.Parent
    }
}

function Write-FT105LogEvent($Journal, [string]$Kind, $Data, [string]$At = [DateTimeOffset]::Now.ToString('o')) {
    if ($null -eq $Journal.Writer -or $Journal.Failure) { return }
    try {
        $entry = [ordered]@{
            Time = $At
            Kind = $Kind
            Data = $Data
        }
        $line = ConvertTo-Json -InputObject $entry -Depth 48 -Compress -ErrorAction Stop -WarningAction Stop
        $Journal.Writer.WriteLine($line)
        $Journal.Writer.Flush()
    } catch { $Journal.Failure = $_.Exception.Message }
}

function New-FT105Journal([string]$Root, [string]$Operation) {
    $j = [pscustomobject]@{
        Path = $null
        Writer = $null
        Failure = $null
        RotationError = $null
        Complete = $false
    }
    try {
        if ($Operation -cnotin @('Download','Verify','Install','Uninstall','Reinstall','Clean','Purge','Status','Help','Startup')) {
            throw 'Unknown log operation.'
        }
        Assert-FT105LogFolder $Root
        $folder = $Root
        $parts=if($script:FT105Portable){'Logs'}else{'FT105','Logs'}; foreach ($part in $parts) {
            $folder = [IO.Path]::Combine($folder,$part)
            $null = [IO.Directory]::CreateDirectory($folder)
            Assert-FT105LogFolder $folder
        }
        $stamp = [DateTime]::UtcNow.ToString('yyyyMMddTHHmmssfffffffZ',[Globalization.CultureInfo]::InvariantCulture)
        $name = 'FT105-' + $stamp + '-' + $Operation + '-' + [guid]::NewGuid().ToString('N') + '.jsonl'
        $path = [IO.Path]::Combine($folder,$name)
        $stream = [IO.File]::Open($path,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::Read)
        try {
            $j.Writer = [IO.StreamWriter]::new($stream,[Text.UTF8Encoding]::new($false,$true))
            $j.Path = $path
        } catch { $stream.Dispose(); throw }
        $j.Writer.WriteLine('{"FT105Log":1,"File":"' + $name + '"}')
        Write-FT105LogEvent $j 'START' $Operation
    } catch { $j.Failure = $_.Exception.Message }
    return $j
}

function Remove-FT105ManagedJournal([string]$Folder,[string]$Name) {
    if ($Name -cnotmatch '\AFT105-[0-9]{8}T[0-9]{13}Z-(Download|Verify|Install|Uninstall|Reinstall|Clean|Purge|Status|Help|Startup)-[a-f0-9]{32}\.jsonl\z') {
        throw 'Invalid managed log name.'
    }
    Assert-FT105LogFolder $Folder
    $path = [IO.Path]::Combine($Folder,$Name)
    if ([IO.File]::GetAttributes($path) -band [IO.FileAttributes]::ReparsePoint) { return }
    $expected = [Text.Encoding]::ASCII.GetBytes('{"FT105Log":1,"File":"' + $Name + '"}' + [Environment]::NewLine)
    $buffer = [byte[]]::new($expected.Length)
    # Revalidate under exclusive access. Delete only through this same handle.
    if ([Environment]::OSVersion.Platform -ne [PlatformID]::Win32NT) {
        throw 'Retention requires Windows.'
    }
    if (!('FT105LogDispositionV1' -as [type])) {
        Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
using Microsoft.Win32.SafeHandles;
public static class FT105LogDispositionV1 {
    [DllImport("kernel32.dll", SetLastError=true)]
    [return: MarshalAs(UnmanagedType.Bool)]
    public static extern bool SetFileInformationByHandle(
        SafeFileHandle handle, int kind, ref byte data, uint length);
}
'@
    }
    $rights = [Security.AccessControl.FileSystemRights]::Read -bor [Security.AccessControl.FileSystemRights]::Delete
    $file = [IO.FileStream]::new($path,[IO.FileMode]::Open,$rights,[IO.FileShare]::None,4096,[IO.FileOptions]::None)
    try {
        Assert-FT105LogFolder $Folder
        if ([IO.File]::GetAttributes($path) -band [IO.FileAttributes]::ReparsePoint) { return }
        if ($file.Read($buffer,0,$buffer.Length) -ne $buffer.Length) { return }
        if ([Convert]::ToBase64String($buffer) -cne [Convert]::ToBase64String($expected)) { return }
        [byte]$remove = 1
        if (![FT105LogDispositionV1]::SetFileInformationByHandle($file.SafeFileHandle,4,[ref]$remove,1)) {
            throw 'Windows rejected managed log removal.'
        }
    } finally { $file.Dispose() }
}

function Limit-FT105Journals([string]$Folder) {
    Assert-FT105LogFolder $Folder
    $pattern = '\AFT105-[0-9]{8}T[0-9]{13}Z-(Download|Verify|Install|Uninstall|Reinstall|Clean|Purge|Status|Help|Startup)-[a-f0-9]{32}\.jsonl\z'
    $managed = [Collections.Generic.List[string]]::new()
    foreach ($path in [IO.Directory]::GetFiles($Folder,'FT105-*.jsonl')) {
        $name = [IO.Path]::GetFileName($path)
        if ($name -cnotmatch $pattern) { continue }
        try {
            if ([IO.File]::GetAttributes($path) -band [IO.FileAttributes]::ReparsePoint) { continue }
            $expected = [Text.Encoding]::ASCII.GetBytes('{"FT105Log":1,"File":"' + $name + '"}' + [Environment]::NewLine)
            $buffer = [byte[]]::new($expected.Length)
            $file = [IO.File]::Open($path,'Open','Read','None')
            try {
                if ($file.Read($buffer,0,$buffer.Length) -ne $buffer.Length) { continue }
                if ([Convert]::ToBase64String($buffer) -ceq [Convert]::ToBase64String($expected)) {
                    $managed.Add($name)
                }
            } finally { $file.Dispose() }
        } catch [IO.IOException] { continue }
    }
    $managed.Sort([StringComparer]::Ordinal)
    for ($i=0; $i -lt ($managed.Count - 50); $i++) {
        Remove-FT105ManagedJournal $Folder $managed[$i]
    }
}

function Close-FT105Journal($Journal,$Report,[string]$Transport='NOT_USED') {
    try {
        if ($null -eq $Journal.Writer) { return }
        if ($null -eq $Report -and $Transport -eq 'NOT_USED') { $Transport = 'UNKNOWN' }
        Write-FT105LogEvent $Journal 'REPORT' $Report
        $state = if ($Transport -cin @('COMPLETE','NOT_USED')) { 'COMPLETE' } else { 'INCOMPLETE' }
        Write-FT105LogEvent $Journal 'END' ([ordered]@{Coverage=$state; Transport=$Transport})
        $Journal.Writer.Dispose()
        $Journal.Writer = $null
        $Journal.Complete = (!$Journal.Failure -and $state -ceq 'COMPLETE')
        if (!$Journal.Failure) {
            try { Limit-FT105Journals ([IO.Path]::GetDirectoryName($Journal.Path)) }
            catch { $Journal.RotationError = $_.Exception.Message }
        }
    } catch { $Journal.Failure = $_.Exception.Message }
    finally {
        if ($null -ne $Journal.Writer) {
            try { $Journal.Writer.Dispose() } catch { $Journal.Failure = $_.Exception.Message }
            $Journal.Writer = $null
        }
    }
}

function Invoke-FT105LoggedChoice {
    param([string]$Choice,[string]$Directory,[scriptblock]$ConfirmAction,
          [switch]$Preview,[switch]$NoElevation)
    $argumentsForChoice = @{} + $PSBoundParameters; $screen=[bool](Get-Variable FT105MenuActive -Scope Script -ValueOnly -ErrorAction Ignore); $script:FT105Prompt=$false
    $label = @('Menu','Download','Verify','Install','Uninstall','Reinstall','Clean','Purge','Status','Help')[[int]$Choice]
    $journal = New-FT105Journal $script:FT105LogRoot $label
    $script:FT105LastJournal = $journal
    $pending = [Collections.Generic.List[object]]::new()
    $response = $null
    $coverage = 'UNKNOWN'
    try {
        if($screen){Write-FT105LogEvent $journal 'TIMING' ([ordered]@{FirstMenuTicks=[string]$script:FTFirstMenu;DeviceMs=$script:FTFirstDeviceMs;MenuMs=$script:FTFirstMenuMs;MenuDriver=$script:FTMenuDriver;Cols=$Host.UI.RawUI.WindowSize.Width;Rows=$Host.UI.RawUI.WindowSize.Height})}
        Write-FT105LogEvent $journal 'REQUEST' ([ordered]@{
            PackageDirectory=$Directory; WhatIf=[bool]$Preview; NoElevation=[bool]$NoElevation
            LauncherSHA256=$script:FT105LauncherDigest; ProtectedStartupChecks=$(if($script:FT105Portable){'NOT_APPLICABLE'}else{'PASS'}); Portable=$script:FT105Portable
        })
        if($script:FT105Portable -and ($journal.Failure -or $null -eq $journal.Writer)){throw 'Cannot write to Logs. Use a writable folder.'}
        $items = @(Invoke-FT105MenuChoice @argumentsForChoice 6>&1 3>&1 | ForEach-Object {
            if ($_ -is [Management.Automation.InformationRecord]) {
                if ($_.Tags -contains 'FT105Worker') {
                    # Keep disk I/O off the receiver path. IPC already bounds event count and bytes.
                    $pending.Add(@('WORKER',$_.MessageData,[DateTimeOffset]::Now.ToString('o')))
                } else {
                    $message = $_.ToString()
                    if ($pending.Count) { $pending.Add(@('INFO',$message,[DateTimeOffset]::Now.ToString('o'))) } else { Write-FT105LogEvent $journal 'INFO' $message }
if ($screen -and !$script:FT105Quiet -and $_.Tags -contains "FT105Local"){Write-Host $message -ForegroundColor Cyan} elseif (!$script:FT105Quiet -and (!$screen -or $script:FT105Prompt -or $Choice -eq "9" -or ($_.Tags -contains "PSHOST" -and $_.MessageData.ForegroundColor -in @([ConsoleColor]::Cyan,[ConsoleColor]::Yellow,[ConsoleColor]::Red)))) {
                        $joinLine = $_.Tags -contains 'PSHOST' -and [bool]$_.MessageData.NoNewLine; if ($_.Tags -contains 'PSHOST' -and [int]$_.MessageData.ForegroundColor -ge 0 -and $null -ne $_.MessageData.ForegroundColor) {
                            Write-Host $message -ForegroundColor $_.MessageData.ForegroundColor -NoNewline:$joinLine
                        } else { Write-Host $message -NoNewline:$joinLine }
                    }
                }
            } elseif ($_ -is [Management.Automation.WarningRecord]) {
                if ($pending.Count) { $pending.Add(@('WARNING',$_.Message,[DateTimeOffset]::Now.ToString('o'))) } else { Write-FT105LogEvent $journal 'WARNING' $_.Message }
                if (!$script:FT105Quiet) { Write-Warning $_.Message }
            } else { $_ }
        })
        if ($items.Count -ne 1 -or $null -eq $items[0] -or
            $null -eq $items[0].PSObject.Properties['ExitCode']) {
            throw 'Unexpected operation result inventory.'
        }
        $response = $items[0]
        try {
            $e = $response.PSObject.Properties['Elevation']
            if ($null -eq $e -or $null -eq $e.Value) { $coverage = 'NOT_USED' }
            elseif ($null -ne $e.Value.PSObject.Properties['TransportState']) {
                $coverage = if ($e.Value.TransportState -ceq 'COMPLETE' -and
                    $null -eq $e.Value.TransportError) { 'COMPLETE' } else { 'INCOMPLETE' }
            } elseif ($e.Value.ElevationOutcome -in @('UAC_CANCELLED','TRUST_VALIDATION_FAILED','ACCESS_DENIED')) {
                $coverage = 'NOT_USED'
            }
        } catch { $coverage = 'UNKNOWN' }
        return $response
    } catch {
        $pending.Add(@('ERROR',$_.Exception.Message,[DateTimeOffset]::Now.ToString('o')))
        throw
    } finally {
        foreach ($record in $pending) {
            Write-FT105LogEvent $journal $record[0] $record[1] $record[2]
        }
        Close-FT105Journal $journal $response $coverage
        if (!$script:FT105Quiet -and ($journal.Failure -or $journal.RotationError -or !$journal.Complete)) {
            try { Write-Host "Log incomplete or retention failed. $($journal.Failure) $($journal.RotationError)" -ForegroundColor Yellow } catch {}
        }
    }
}

function Show-FTChange($choice,$r){function Get-FTValue($obj,$key){if($null -ne $obj -and $obj.PSObject.Properties[$key]){return $obj.$key}}; $i=[int]$choice-3; $op=@('INSTALL','UNINSTALL','REINSTALL','CLEAN','PURGE')[$i]; $title=@('Install driver','Uninstall driver','Reinstall driver','Clean local package','Purge driver and package')[$i]; $w=[Math]::Max(1,[Math]::Min(46,($Host.UI.RawUI.WindowSize.Width-1))); $line='-'*$w; Clear-Host; Write-Host ('='*$w) -ForegroundColor Cyan; Write-Host 'FT105 Fingerprint Driver Manager' -ForegroundColor Cyan; Write-Host $title -ForegroundColor Cyan; Write-Host ('='*$w) -ForegroundColor Cyan; Write-Host ''; Write-Host 'Device model  : FT105'; Write-Host 'USB ID        : 3274:8002'; Write-Host ''; Write-Host $line; Write-Host ''; $code=$r.ExitCode; $kind=Get-FTValue $r (@('OperationOutcome','OperationOutcome','OperationOutcome','CleanupOutcome','PurgeOutcome')[$i]); $e=Get-FTValue $r Elevation; $worker=Get-FTValue $e WorkerReport; $lost=(Get-FTValue $e TransportState) -eq 'INCOMPLETE' -or $null -ne (Get-FTValue $e TransportError); $verified=(Get-FTValue $r DesiredStateVerified) -is [bool] -and $r.DesiredStateVerified; $color='Red'; $msg='Operation incomplete. See details.'; $ok=$false; if($r.Operation -cne $op){$msg='Unexpected result. See details.'}elseif($lost){$msg='Worker communication incomplete.'}elseif($code -eq 0 -and ($code -is [int] -or $code -is [long])){if($i -eq 3){$ok=$kind -cin 'CLEANUP_COMPLETED','ALREADY_CLEAN'}elseif($verified){$ok=if($i -eq 4){$kind -cin 'PURGE_COMPLETED','ALREADY_PURGED'}else{$kind -ceq 'OPERATION_VERIFIED' -or ($i -eq 1 -and $kind -ceq 'ALREADY_REMOVED')}}; if($ok -and ($kind -eq 'OPERATION_VERIFIED' -or $null -ne $e)){$ok=(Get-FTValue $e TransportState) -ceq 'COMPLETE' -and (Get-FTValue $e ExitCode) -eq 0 -and (Get-FTValue $worker ExitCode) -eq 0 -and (Get-FTValue $worker Operation) -ceq $(if($i -eq 4){'UNINSTALL'}else{$op})}; if($ok){$color='Green'; $msg=@('Driver installed and verified.','Driver removal verified.','Driver reinstalled and verified.','Local package removed.','Driver and local package removal verified.')[$i]; if($i -eq 0 -and (Get-FTValue $worker InstallOutcome) -ceq 'ALREADY_INSTALLED'){$msg='Driver already installed and verified.'}elseif($kind -like 'ALREADY_*'){$msg='No changes were needed.'}}}elseif($code -eq 6){$color='Yellow'; $msg=if($kind -eq 'UAC_CANCELLED'){'Administrator request cancelled.'}else{'Operation cancelled.'}}elseif($code -eq 9){$color='Yellow'; $msg='Manual Windows restart required.'}elseif($kind -eq 'REMOVAL_VERIFIED_PURGE_INCOMPLETE'){$msg='Driver removed. Purge incomplete.'}elseif($code -eq 8){$msg='Operation partially completed.'}elseif($code -eq 7){$msg='Safety check failed. See details.'}elseif($code -eq 5){$msg='Administrator access unavailable.'}; Write-Host $msg -ForegroundColor $color; Write-Host ''; if($ok -and $i -in 0,2){Write-Host 'Provider      : Microarray'; Write-Host 'Version       : 16.4.29.7'}; if($i -eq 3){Write-Host 'No changes were made to installed drivers.'}; if($lost -and $code -eq 9){Write-Host 'Manual Windows restart required.' -ForegroundColor Yellow}; if($lost -or $code -in 4,8){Write-Host 'Check diagnostics before retrying.' -ForegroundColor Yellow}; if(Get-FTValue (Get-FTValue $worker Transaction) RecoveryWorkspace){Write-Host 'Recovery copy retained. See details.' -ForegroundColor Yellow}; Write-Host ''; Write-Host $line}
function Show-FTDiagnostics($r){$w=[Math]::Max(1,[Math]::Min(46,($Host.UI.RawUI.WindowSize.Width-1))); $line='-'*$w; $bar='='*$w; function Field($label,$v,$good=$null){if([string]::IsNullOrWhiteSpace([string]$v)){$v='Unknown'; $good=$false}; $v=([string]$v -replace '[\x00-\x1f\x7f]',' '); $pad=if($w -gt 20){16}else{0}; if($pad){Write-Host ($label.PadRight(14)+': ') -NoNewline}else{Write-Host $label}; while($v.Length){$n=[Math]::Min($w-$pad,$v.Length); if($v.Length -gt $n){$cut=$v.Substring(0,$n).LastIndexOf('\'); if($cut -gt 0){$n=$cut+1}}; $part=$v.Substring(0,$n); if($null -eq $good){Write-Host $part}elseif($good){Write-Host $part -ForegroundColor Green}else{Write-Host $part -ForegroundColor Yellow}; $v=$v.Substring($n); if($v.Length -and $pad){Write-Host (' '*16) -NoNewline}}}; Clear-Host; Write-Host $bar -ForegroundColor Cyan; Write-Host 'FT105 Fingerprint Driver Manager' -ForegroundColor Cyan; Write-Host 'Device and driver diagnostics' -ForegroundColor Cyan; Write-Host $bar -ForegroundColor Cyan; Write-Host ''; if($r.Operation -cne 'DIAGNOSTICS'){throw 'Invalid diagnostics report'}; $list=@($r.Devices | Where-Object {$null -ne $_ -and $_.Present -eq $true}); $conn='Unknown'; $d=$null; if($list.Count -eq $r.ConnectedDeviceCount){if($list.Count -eq 1 -and $r.DevicePresence -eq 'CONNECTED' -and $list[0].InstanceId -match '^USB\\VID_3274&PID_8002&MI_02\\.+'){$d=$list[0]; $conn='Connected'}elseif(!$list.Count -and $r.DevicePresence -in 'NOT_FOUND','DISCONNECTED'){$conn='Not connected'}elseif($list.Count -gt 1){$conn="Multiple ($($list.Count))"}}; Write-Host 'Device' -ForegroundColor Cyan; Write-Host $line; Field 'Model' FT105; if($d){Field 'Name' $d.FriendlyName}; Field 'USB ID' '3274:8002'; Field 'Interface' MI_02; Field 'Connection' $conn ($null -ne $d); if($d){Field 'Status' $d.DeviceStatus ($d.DeviceStatus -eq 'OK'); Field 'Problem code' $d.ProblemCode; Field 'Instance ID' $d.InstanceId}; Write-Host ''; Write-Host 'Driver' -ForegroundColor Cyan; Write-Host $line; $store=@{EXPECTED_PACKAGE='Verified';MULTIPLE_PACKAGES='Multiple packages';NO_EXACT_MATCH='No exact match'}[[string]$r.DriverStoreState]; $binding='Unknown'; if($d -and $d.PropertyState -eq 'REPORTED'){$date=$d.ReportedDate; try{if($date -is [datetime]){$date=$date.ToString('yyyy-MM-dd')}elseif($date -match '^/Date\((-?\d+)(?:[+-]\d{4})?\)/$'){$date=[DateTimeOffset]::FromUnixTimeMilliseconds([long]$Matches[1]).LocalDateTime.ToString('yyyy-MM-dd')}elseif($date -match '^(\d{4}-\d\d-\d\d)'){$date=$Matches[1]}else{$date=$null}}catch{$date=$null}; Field 'Provider' $d.ReportedProvider; Field 'Version' $d.ReportedVersion; Field 'Date' $date; Field 'INF' $d.ReportedInf; if($store){$binding=@{NO_DRIVER='Not installed';OTHER_OR_UNVERIFIED='Other or unverified';INCONSISTENT='Inconsistent'}[[string]$d.BindingState]; if($d.BindingState -eq 'EXPECTED_DRIVER' -and $d.PackageIdentityVerified -eq $true){$binding='Verified'}}}elseif($conn -eq 'Not connected'){$binding='Not applicable'}; Field 'Driver Store' $store ($store -eq 'Verified'); Field 'Binding' $binding ($binding -eq 'Verified'); if($r.ExitCode -ne 0){Write-Host 'Diagnostics incomplete. See details.' -ForegroundColor Yellow}; Write-Host ''; Write-Host $line}
function Show-FTPage($choice,$State,$r){if($choice -eq '9'){$title='Help / About'; $c=$State.Rows[0].Cells; $width=[Math]::Max(1,[Math]::Min(46,($Host.UI.RawUI.WindowSize.Width-1))); $bar='='*$width; $line='-'*$width; Clear-Host; Write-Host $bar -ForegroundColor Cyan; Write-Host 'FT105 Fingerprint Driver Manager' -ForegroundColor Cyan; Write-Host $title -ForegroundColor Cyan; Write-Host $bar -ForegroundColor Cyan; Write-Host '';  Write-Host 'About' -ForegroundColor Cyan; Write-Host $line; Write-Host 'Application   : Version 3.0'; Write-Host 'Device        : FT105 (3274:8002)'; Write-Host 'Driver        : Microarray 16.4.29.7'; Write-Host 'Platform      : Windows 10 / 11 x64'; Write-Host ''; Write-Host 'Operations' -ForegroundColor Cyan; Write-Host $line; Write-Host 'Download      : Download the driver package'; Write-Host 'Verify        : Check integrity and signature'; Write-Host 'Install       : Install the driver'; Write-Host 'Uninstall     : Remove the driver'; Write-Host 'Reinstall     : Remove and install again'; Write-Host 'Clean         : Delete the local package'; Write-Host 'Purge         : Remove driver and package'; Write-Host 'Diagnostics   : Check device and driver'; Write-Host ''; Write-Host 'Additional information' -ForegroundColor Cyan; Write-Host $line; Write-Host 'Driver changes require administrator rights.'; Write-Host 'Windows is never restarted automatically.'; Write-Host ''; if($script:FT105Portable){Write-Host 'Logs: .\Logs'}else{Write-Host 'Logs: %LOCALAPPDATA%\FT105\Logs'}; Write-Host ''; Write-Host $line; return}; $check=$choice -eq '2'; $title=if($check){'Verify driver package'}else{'Download driver package'}; $path=if($check){[string]$r.PackageDirectory}else{[string]$r.Destination}; $ok=$r.ExitCode -eq 0 -and $r.PrimaryExitCode -eq 0 -and $r.DriverVersion -ceq '16.4.29.7' -and $path -and $(if($check){$r.Operation -ceq 'CHECK' -and $r.InstallOutcome -ceq 'PACKAGE_CHECK_COMPLETED'}else{$r.Operation -ceq 'DOWNLOAD' -and $r.PackageState -ceq 'VERIFIED' -and $r.PackageAction -cin 'PRESERVED','DOWNLOADED'}); $State=$State.PSObject.Copy(); $State.Package=if($ok){'Verified'}else{'Unknown'}; $State.PackageVersion=if($ok){$r.DriverVersion}else{'Unknown'}; $c=$State.Rows[0].Cells; $width=[Math]::Max(1,[Math]::Min(46,($Host.UI.RawUI.WindowSize.Width-1))); $bar='='*$width; $line='-'*$width; Clear-Host; Write-Host $bar -ForegroundColor Cyan; Write-Host 'FT105 Fingerprint Driver Manager' -ForegroundColor Cyan; Write-Host $title -ForegroundColor Cyan; Write-Host $bar -ForegroundColor Cyan; Write-Host ''; $labels=@('Device model','USB ID','Device status','Driver','Local package'); $values=@($c[0],$c[1],$c[2],$c[3],$State.Package); foreach($i in 0..4){Write-Host ($labels[$i].PadRight(13)+' : ') -NoNewline; $v=$values[$i]; if($v -in 'Connected','Installed','Verified'){Write-Host $v -ForegroundColor Green -NoNewline}elseif($v -in 'Unknown','Not connected','Not installed','Other driver','Multiple','Not found','Unverified'){Write-Host $v -ForegroundColor Yellow -NoNewline}else{Write-Host $v -NoNewline}; if($i -eq 3 -and $State.DriverVersion -ne 'Unknown'){Write-Host " ($($State.DriverVersion))" -NoNewline}; if($i -eq 4 -and $State.PackageVersion -ne 'Unknown'){Write-Host " ($($State.PackageVersion))" -NoNewline}; Write-Host ''}; Write-Host ''; Write-Host $line;  Write-Host ''; if($ok){$text=if($check){'Package verified successfully.'}elseif($r.PackageAction -eq 'PRESERVED'){'Existing verified package preserved.'}else{'Package downloaded successfully.'}; Write-Host $text -ForegroundColor Green; Write-Host ''; Write-Host "Version       : $($r.DriverVersion)"; Write-Host 'Architecture  : x64'; Write-Host 'Integrity     : ' -NoNewline; Write-Host 'Verified' -ForegroundColor Green; if($check){Write-Host 'Signature     : ' -NoNewline; Write-Host 'Valid' -ForegroundColor Green}}else{Write-Host 'Package operation incomplete. See details.' -ForegroundColor Red}; Write-Host ''; Write-Host 'Package location:'; while($path.Length -gt $width){$n=$path.Substring(0,$width).LastIndexOf('\')+1; if(!$n){$n=$width}; Write-Host $path.Substring(0,$n); $path=$path.Substring($n)}; Write-Host $path; Write-Host ''; Write-Host 'No changes were made to installed drivers.'; Write-Host ''; Write-Host $line}
function Show-FTDetails($r,$journal,$page){$w=[Math]::Max(1,[Math]::Min(46,($Host.UI.RawUI.WindowSize.Width-1))); $rows=[Collections.Generic.List[string]]::new(); function Add-Row($text){$v=[string]$text -replace '[\x00-\x1f\x7f]',' '; while($v.Length -gt $w){$n=$v.Substring(0,$w).LastIndexOf('\')+1; if($n -lt 3){$n=$w}; $rows.Add($v.Substring(0,$n)); $v=$v.Substring($n)}; $rows.Add($v)}; function Add-Section($name,$obj){if($null -eq $obj){return}; $start=$rows.Count; foreach($key in ('Operation ExitCode Outcome OperationOutcome PurgeOutcome CleanupOutcome PrimaryOutcome PrimaryExitCode Phase InstallOutcome RemovalOutcome ReinstallOutcome NativeExitCode ElevationOutcome NativeLaunchError ChildExitCode TransportState TransportError PrimaryError PostVerificationError CleanupError QueryError DriverStoreError DesiredStateVerified SystemModified LocalFilesModified PackageAction PackageState DriverVersion DriverStoreState DevicePresence ConnectedDeviceCount InstanceId DeviceStatus ProblemCode PropertyState BindingState ReportedInf ReportedVersion CleanupState RecoveryWorkspace CleanupWorkspace PackageDirectory Destination').Split(' ')){if(!$obj.PSObject.Properties[$key]){continue}; $v=$obj.$key; if($null -eq $v -or ($v -isnot [string] -and $v -isnot [ValueType]) -or [string]::IsNullOrWhiteSpace([string]$v)){continue}; if($rows.Count -eq $start){Add-Row "[$name]"}; $label=$key -creplace '([a-z])([A-Z])','$1 $2'; $prefix=$label.PadRight(16)+' : '; if(($prefix+[string]$v).Length -le $w){Add-Row ($prefix+[string]$v)}else{Add-Row ($label+':'); Add-Row $v}}; foreach($child in 'Elevation','WorkerReport','Transaction','Removal','Installation','Cleanup','Devices'){if($obj.PSObject.Properties[$child]){foreach($item in $obj.$child){Add-Section $child $item}}}}; Add-Section 'Result' $r; Add-Row '[Log]'; if($journal){Add-Row "Complete         : $($journal.Complete)"; foreach($k in 'Failure','RotationError','Path'){if($journal.$k){Add-Row $journal.$k}}; if(!$journal.Path){Add-Row 'Log unavailable.'}}else{Add-Row 'Log unavailable.'}; $height=$Host.UI.RawUI.WindowSize.Height; if($height -lt 1){$height=34}; $size=[Math]::Max(1,$height-11); $count=[int][Math]::Ceiling($rows.Count/$size); $page=$page%$count; Clear-Host; Write-Host ('='*$w) -ForegroundColor Cyan; Write-Host 'FT105 Fingerprint Driver Manager' -ForegroundColor Cyan; Write-Host "Technical details  ($($page+1)/$count)" -ForegroundColor Cyan; Write-Host ('='*$w) -ForegroundColor Cyan; for($j=$page*$size;$j -lt [Math]::Min($rows.Count,($page+1)*$size);$j++){if($rows[$j] -match '^\[\w+\]$'){Write-Host $rows[$j] -ForegroundColor Cyan}else{Write-Host $rows[$j]}}; if($count -gt 1){Write-Host 'Press D to cycle through pages.' -ForegroundColor Cyan}; Write-Host ('-'*$w); return (($page+1)%$count)}
function Read-FT105ResultAction($Report) {
    $page=0; $log = $script:FT105LastJournal
    while ($true) {
        Write-Host ''; if($Host.UI.RawUI.WindowSize.Width -gt 46){Write-Host 'D - Details    L - Open log    C - Copy report'}else{Write-Host 'D - Details'; Write-Host 'L - Open log'; Write-Host 'C - Copy report'}; Write-Host ''; Write-Host 'Press Enter to return to the menu. ' -NoNewline; $key=Read-Host
        if ([string]::IsNullOrEmpty($key)) { return }
        try {
            switch ($key) {
                'D' {
                    $page=Show-FTDetails $Report $log $page } 'L' {
                    if (!$log.Path -or ![IO.File]::Exists($log.Path)) { throw 'Log unavailable.' }
                    Assert-FT105LogFolder ([IO.Path]::GetDirectoryName($log.Path))
                    if ([IO.File]::GetAttributes($log.Path) -band [IO.FileAttributes]::ReparsePoint) { throw 'Unsafe log file.' }
                    Start-Process -FilePath ([IO.Path]::Combine([Environment]::SystemDirectory,'notepad.exe')) -ArgumentList ('"' + $log.Path + '"')
                }
                'C' {
                    Set-Clipboard -Value (ConvertTo-Json -InputObject $Report -Depth 48) -ErrorAction Stop
                    Write-Host 'CLIPBOARD: OK' -ForegroundColor Green
                }
                default { Write-Host 'Invalid option.' -ForegroundColor Yellow }
            }
        } catch { Write-Host $_.Exception.Message -ForegroundColor Yellow }
    }
}

function ConvertTo-FTJson($value){$text=ConvertTo-Json -InputObject $value -Depth 48 -Compress -WarningAction Stop -ErrorAction Stop; [regex]::Replace($text,'[^\x00-\x7f]',[Text.RegularExpressions.MatchEvaluator]{param($m) '\u'+([int][char]$m.Value).ToString('x4')})}; function Write-FTFailure($code,$message){if($Json){ConvertTo-FTJson ([pscustomobject][ordered]@{Operation=$Operation;ExitCode=$code;Outcome=@{1='FAILED';2='INVALID_ARGUMENT';5='ACCESS_DENIED';7='UNSAFE_OPERATION'}[$code];PrimaryError=$message})}else{Write-Host "ERROR: $message" -ForegroundColor Red}}
function Get-FT105Paths([string]$AppRoot,[string]$Override){$portable=$AppRoot.Length -gt 0; if($portable){$base=ConvertTo-FT105LocalPath $AppRoot; $sub='Packages'}else{$base=[Environment]::GetFolderPath('LocalApplicationData'); if([string]::IsNullOrWhiteSpace($base)){throw 'Local application data directory unavailable.'}; $sub='FT105\WindowsDriver'}; $pkg=if([string]::IsNullOrWhiteSpace($Override)){[IO.Path]::Combine($base,$sub,'16.4.29.7')}else{$Override}; [pscustomobject]@{Root=$base;Portable=$portable;Package=(ConvertTo-FT105LocalPath $pkg)}}
# Command-line validation.
$needsApproval=$Operation -in 'Install','Uninstall','Reinstall','Clean','Purge'; $reason=if($PSBoundParameters.ContainsKey("DataRoot") -and (!$Portable -or [string]::IsNullOrWhiteSpace($DataRoot))){"DataRoot requires portable mode and a directory."}elseif($Operation -notin @(
        'Menu', 'Download', 'Verify', 'Install',
        'Uninstall', 'Reinstall', 'Clean', 'Purge',
        'Status', 'Help'
    )){'Unsupported operation.'}elseif($Operation -eq 'Menu' -and ($Json -or $WhatIf -or $NonInteractive -or $Approve)){'Select an explicit operation for these options.'}elseif($Approve -and $WhatIf){'Approve and WhatIf cannot be combined.'}elseif($Approve -and !$needsApproval){'This operation does not accept Approve.'}elseif($PSBoundParameters.ContainsKey('PackageDirectory') -and [string]::IsNullOrWhiteSpace($PackageDirectory)){'PackageDirectory cannot be empty.'}; if($reason){Write-FTFailure 2 $reason; exit 2}; if($Json){$NonInteractive=$true}

# Interactive and command-line entry point.

if (
    [Environment]::OSVersion.Platform -ne
        [PlatformID]::Win32NT -or
    -not [Environment]::Is64BitProcess
) {
    Write-FTFailure 1 'Native x64 Windows required.'
    exit 1
}

try {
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

if($Portable){if(Test-FT105WindowsAdministrator){throw 'Use ordinary PowerShell.'}; $script:FT105Root=$PSScriptRoot;; if([IO.Path]::GetFileName($PSScriptRoot) -ne 'source'){throw 'Invalid portable layout.'}; Assert-FT105LogFolder $PSScriptRoot; $baseDir=[IO.Path]::GetDirectoryName($PSScriptRoot); if($DataRoot){$baseDir=ConvertTo-FT105LocalPath $DataRoot}; $layout=Get-FT105Paths -AppRoot $baseDir -Override $PackageDirectory; $LauncherHash=$null; if($Operation -in "Menu","Install","Uninstall","Reinstall","Purge"){$lf=Join-Path $script:FT105Root 'uac-launcher.ps1'; Assert-FT105LogFolder $script:FT105Root; if([IO.File]::GetAttributes($lf) -band [IO.FileAttributes]::ReparsePoint){throw 'Unsafe launcher'}; $lb=[IO.File]::ReadAllBytes($lf); $sha=[Security.Cryptography.SHA256]::Create(); try{$LauncherHash=[BitConverter]::ToString($sha.ComputeHash($lb)).Replace('-','')}finally{$sha.Dispose()}; if($LauncherHash -ne '2332e44bf95e105bb32eaa3239875ede15b84cb9c2f1b43247821710b5c8955d'){throw 'Launcher mismatch'}; . ([scriptblock]::Create([Text.Encoding]::UTF8.GetString($lb)))}}else{
    $script:FT105Root = [IO.Path]::Combine(
        [Environment]::GetFolderPath('ProgramFiles'),
        'FT105\WindowsDriverManager'
    )

    if ($PSScriptRoot -ne $script:FT105Root) {
        throw 'Run the manager from its protected deployment.'
    }

    $script:FT105Hashes = @{
        'fetch-windows-driver.ps1' = '9f70262cc11939a10d885e3ea10e074a3a8b450f767a64704f6905e9bde0d084'
        'install-windows-driver.ps1' = '1d8cf1bc2134c0fecf2434e5505d3558d2cf0ca2f3db72a9fde951b4c40f4c56'
        'manage-windows-driver.ps1' = '78bc857f1d169568b3c438031ef399c925c209459b3a4feaf9b8b8382f660fc9'
    }

    $Launcher = Join-Path $script:FT105Root 'uac-launcher.ps1'

    $LauncherHash = (
        Get-FileHash -LiteralPath $Launcher -Algorithm SHA256
    ).Hash

    if ($LauncherHash -ne
        '2332e44bf95e105bb32eaa3239875ede15b84cb9c2f1b43247821710b5c8955d'
    ) {
        throw 'UAC launcher identity mismatch.'
    }

    . $Launcher

    Assert-FT105TrustedFile $PSCommandPath 6>$null
    Assert-FT105TrustedFile $Launcher 6>$null

    if (Test-FT105WindowsAdministrator) {
        throw 'Run the interactive manager without elevation.'
    }

    $layout=Get-FT105Paths -AppRoot "" -Override $PackageDirectory; }
    $script:FT105LogRoot=$layout.Root; $script:FT105Portable=$layout.Portable; $script:FT105LauncherDigest = $LauncherHash
    $script:FT105Quiet = [bool]$Json
    $script:FT105LastJournal = $null
    $Directory = $layout.Package
}
catch {
    Write-FTFailure 7 $_.Exception.Message; exit 7
}

function Test-FTStartup($root){$msg='The application requires a writable folder.'; $p=$root; try{foreach($p in $root,([IO.Path]::Combine($root,'Logs'))){if($p -ne $root -and !(Test-Path -LiteralPath $p -ErrorAction Stop)){continue}; Assert-FT105LogFolder $p; $path=[IO.Path]::Combine($p,'.ft105-'+[guid]::NewGuid().ToString('N')+'.tmp'); $fs=[IO.FileStream]::new($path,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::None,4096,[IO.FileOptions]::DeleteOnClose); try{$fs.WriteByte(1); $fs.Flush($true)}finally{$fs.Dispose()}}}catch{$cause=$_.Exception.GetBaseException(); $code=if($cause -is [UnauthorizedAccessException]){5}else{1}; $folder=if($p){$p}else{$root}; if($Operation -ne 'Menu' -or $Json -or $NonInteractive){Write-FTFailure $code "$msg $folder - $($cause.Message)"}else{$w=[Math]::Max(1,[Math]::Min(46,($Host.UI.RawUI.WindowSize.Width-1))); Clear-Host; Write-Host ('='*$w) -ForegroundColor Cyan; Write-Host 'FT105 Fingerprint Driver Manager' -ForegroundColor Cyan; Write-Host 'Startup error' -ForegroundColor Red; Write-Host ('='*$w) -ForegroundColor Cyan; Write-Host ''; Write-Host $msg -ForegroundColor Yellow; Write-Host ''; Write-Host 'Please extract or move the application'; Write-Host 'to a folder where you have write access.'; Write-Host ''; Write-Host 'Current location:'; Write-Host ''; while($folder.Length -gt $w){$cut=$folder.Substring(0,$w).LastIndexOf('\')+1; if(!$cut){$cut=$w}; Write-Host $folder.Substring(0,$cut); $folder=$folder.Substring($cut)}; Write-Host $folder; Write-Host ''; Write-Host ('-'*$w); Write-Host ''; Write-Host 'No changes were made to installed drivers.'; Write-Host ''; Write-Host 'Press Enter to exit.' -NoNewline; $null=Read-Host}; exit $code}}; if($layout.Portable){Test-FTStartup $layout.Root}
if ($Operation -ne 'Menu') {
    try {
        $Choice = Get-FT105MenuChoice $Operation

        if($script:Operation -eq "Menu" -and $Choice -ne "9"){Clear-Host; Write-Host (@("","Checking local package...","Verifying package and signature...","Checking installation requirements...","Checking driver removal requirements...","Checking reinstallation requirements...","Checking cleanup request...","Checking driver and package...","Reading device and driver information...")[[int]$Choice]) -ForegroundColor Cyan}; $Report = Invoke-FT105LoggedChoice `
            -Choice $Choice `
            -Directory $Directory `
            -Preview:$WhatIf `
            -NoElevation:$NoElevation `
            -ConfirmAction {
                param($Description)

                Confirm-FT105MenuOperation `
                    -Description $Description `
                    -Approved:$Approve `
                    -NonInteractive:$NonInteractive
            }

        if ($Json) {
            ConvertTo-FTJson $Report
        }
        else {
            Show-FT105OperationResult $Report

            if ($Choice -eq '8') {
                $Report | ConvertTo-Json -Depth 16
            }
        }

        exit $Report.ExitCode
    }
    catch {
        Write-FTFailure 1 $_.Exception.Message; exit 1
    }
}

$script:FT105MenuActive=$true; $LastOperation = 'NONE'

while ($true) {
    Clear-Host

    Write-Host "Checking FT105 and local package..." -ForegroundColor Cyan
    $menuTimer=[Diagnostics.Stopwatch]::StartNew()
    $State = Get-FT105MenuStatus $Directory
    $script:FTMenuDriver=$State.Rows[0].Cells[3]
    if(!(Get-Variable -Name FTFirstMenu -Scope Script -ErrorAction Ignore)){
        $script:FTFirstMenu=[DateTime]::UtcNow.Ticks
        $script:FTFirstDeviceMs=$script:deviceMs
        $script:FTFirstMenuMs=$menuTimer.ElapsedMilliseconds
    }

    Show-FT105Menu `
        -State $State `
        -Directory $Directory `
        -LastOperation $LastOperation

    $Choice = Read-Host 'Select an option'

    if ($null -eq $Choice -or $Choice -eq '0') {
        break
    }

    if ($Choice -notmatch '^[1-9]$') {
        Write-Host 'Invalid option.' -ForegroundColor Yellow
        $null = Read-Host 'Press Enter to continue'
        continue
    }

    try {
        if($script:Operation -eq "Menu" -and $Choice -ne "9"){Clear-Host; Write-Host (@("","Checking local package...","Verifying package and signature...","Checking installation requirements...","Checking driver removal requirements...","Checking reinstallation requirements...","Checking cleanup request...","Checking driver and package...","Reading device and driver information...")[[int]$Choice]) -ForegroundColor Cyan}; $Report = Invoke-FT105LoggedChoice `
            -Choice $Choice `
            -Directory $Directory `
            -NoElevation:$NoElevation `
            -ConfirmAction {
                param($Description,$Remove,$Clean,$Plan)

                try{$script:FT105Prompt=$true; Confirm-FT105Screen $script:Choice $script:State $script:Directory $Description $Remove $Clean $Plan}finally{$script:FT105Prompt=$false}
            }

        $LastOperation = (
            "$($Report.Operation) / exit $($Report.ExitCode)"
        )

        if($Choice -eq "8"){Show-FTDiagnostics $Report}elseif($Choice -in "1","2","9"){Show-FTPage $Choice $State $Report; if($Choice -eq "9"){Write-Host ""; Write-Host "Press Enter to return to the menu. " -NoNewline; $null=Read-Host; continue}}else{Show-FTChange $Choice $Report}

        if ($Json) {
            $Report | ConvertTo-Json -Depth 16
        }
    }
    catch {
        $Report = [pscustomobject]@{Operation=$Choice; ExitCode=1; PrimaryError=$_.Exception.Message}
        $LastOperation = 'ERROR'
        Write-Host "ERROR: $($_.Exception.Message)" `
            -ForegroundColor Red
    }

    Read-FT105ResultAction $Report
}

Write-Host 'Fingerprint Driver Manager closed.'
exit 0
