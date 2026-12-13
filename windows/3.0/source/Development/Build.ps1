# FT105 3.0 - build once, verify Auto and archive only after both passes.
$ErrorActionPreference='Stop'
$Stage='WIN 3.0'
$stageId='WIN30'
if([IntPtr]::Size -ne 8 -or $PSVersionTable.PSEdition -ne 'Desktop'){throw 'Use Windows PowerShell 5.1 x64'}
$dl=Join-Path $env:USERPROFILE 'Downloads';
$id=[guid]::NewGuid().ToString('N');
$log=Join-Path $dl "FT105-$stageId-$id.log";
Start-Transcript -LiteralPath $log -NoClobber|Out-Null;
try {if(([Security.Principal.WindowsPrincipal]::new([Security.Principal.WindowsIdentity]::GetCurrent())).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)){throw 'Use ordinary PowerShell'};
$src=Split-Path -Parent $PSScriptRoot
$tpl=Join-Path $PSScriptRoot 'FT105-Launcher-v5.template.cs'
$ico=Join-Path $src 'Resources\FT105.ico'
$mf=Join-Path $src 'SHA256SUMS';
if((Get-FileHash -LiteralPath $tpl).Hash -ne '714735fe2ae88ce1b87893652d87bfc60928e089fd1f4c52139c866a1f187a92'){throw 'Template mismatch'};
if((Get-FileHash -LiteralPath $ico).Hash -ne '6b1412a47740f019e8ce22cd8dbb5af6eb6c500ecdeab53582e5bdd6fd4cf043'){throw 'Icon mismatch'};
if((Get-FileHash -LiteralPath $mf).Hash -ne '5e4908ed56213f21f2e7eed6d6f30af4c6cdebe403470af7984dcb2e709d1f34'){throw 'Manifest mismatch'};
$expected=@();
$resources=@();
$n=0;
foreach($line in [IO.File]::ReadAllLines($mf)){$hash,$name=$line -split '  ',2;
$p=Join-Path $src $name;
if((Get-FileHash -LiteralPath $p).Hash -ne $hash){throw "Mismatch $name"};
$n++;
if($name -like 'source/*.ps1'){$expected+='"'+[IO.Path]::GetFileName($name)+'","'+$hash.ToLowerInvariant()+'"';
$resources+=$p}};
if($n -ne 9 -or $resources.Count -ne 6){throw 'Inventory mismatch'};


$mode='Menu simulation'
& {
 Set-StrictMode -Version Latest
 $tokens=$null
 $errors=$null
 $ast=[System.Management.Automation.Language.Parser]::ParseFile((Join-Path $src 'source\fingerprint-driver-manager.ps1'),[ref]$tokens,[ref]$errors)
 if($errors.Count){throw $errors[0].Message}
 $fn=@($ast.FindAll({param($node) $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq 'Get-FT105MenuStatus'},$true))
 if($fn.Count -ne 1){throw 'Missing status function'}
 . ([scriptblock]::Create($fn[0].Extent.Text))
 $menuTimer=[Diagnostics.Stopwatch]::StartNew()
 $fakeId='USB\VID_3274&PID_8002&MI_02\OFFLINE'
 function Get-PnpDevice { ,@([pscustomobject]@{InstanceId=$fakeId}) }
 function Get-PnpDeviceProperty {
  foreach($key in 'DriverInfPath','DriverProvider','DriverVersion','ProblemCode'){
   $item=[ordered]@{InstanceId=$fakeId;KeyName="DEVPKEY_Device_$key"}
   if($values.ContainsKey($key)){$item.Data=$values[$key]}
   [pscustomobject]$item
  }
 }
 function Invoke-FT105MenuBackend {
  param($Name,$Arguments)
  if($Name -eq 'manage-windows-driver.ps1'){
   if(!$Arguments.Status){throw 'Expected status'}
   return [pscustomobject]@{Operation='DIAGNOSTICS';ExitCode=$diagExit;SystemModified=$false;ConnectedDeviceCount=1;Devices=@([pscustomobject]@{InstanceId=$diagId;Present=$true;BindingState='NO_DRIVER'})}
  }
  [pscustomobject]@{ExitCode=3;PackageState='NOT_FOUND'}
 }
 $diagExit=4
 $diagId=$fakeId
 foreach($case in 'Not installed','Unknown','Installed'){
  $values=@{}
  if($case -eq 'Not installed'){$values.ProblemCode=28}
  if($case -eq 'Installed'){$values=@{ProblemCode=0;DriverInfPath='oem93.inf';DriverProvider='Microarray';DriverVersion='16.4.29.7'}}
  $state=Get-FT105MenuStatus 'SIM'
  if($state.Rows[0].Cells[3] -ne $case){throw "Menu expected $case, got $($state.Rows[0].Cells[3])"}
 }
 $values=@{ProblemCode=0}
 $diagExit=0
 if((Get-FT105MenuStatus 'SIM').Rows[0].Cells[3] -ne 'Not installed'){throw 'Code zero without driver'}
 $diagId='OTHER'
 if((Get-FT105MenuStatus 'SIM').Rows[0].Cells[3] -ne 'Unknown'){throw 'Different device'}
 $diagId=$fakeId
 $diagExit=4
 if((Get-FT105MenuStatus 'SIM').Rows[0].Cells[3] -ne 'Unknown'){throw 'Failed query'}
}
Write-Host 'Menu checks 6/6.'

# Reproduce the original local shadow, then exercise the pinned dispatch only.
$mode='Offline exit regression'
$stub=Join-Path $PSScriptRoot 'ExitStub.ps1'
if((Get-FileHash -LiteralPath $stub).Hash -ne '0fc1cc3d8141fcbf184b81dfc75b73c305c9b562230e630daf0a30c796eef4dc'){throw 'Stub mismatch'}
$bytes=[IO.File]::ReadAllBytes((Join-Path $src 'source\invoke-ft105-elevated.ps1'))
$hasher=[Security.Cryptography.SHA256]::Create()
try{$h=[BitConverter]::ToString($hasher.ComputeHash($bytes)).Replace('-','')}finally{$hasher.Dispose()}
if($h -ne '0f4f076854690e0b6a83fd13ac3092ee38dcc2f1bb4da83d083239ee27131346'){throw 'Worker mismatch'}
$text=[Text.Encoding]::UTF8.GetString($bytes)
$first=$text.IndexOf('$global:LASTEXITCODE = -1')
$last=$text.IndexOf('return [int]$Code',$first)
if($first -lt 0 -or $last -lt $first){throw 'Dispatch bounds'}
$block=$text.Substring($first,$last-$first)+'return [int]$Code'
$dispatch=[scriptblock]::Create($block)
$old=Get-Variable LASTEXITCODE -Scope Global -ErrorAction Ignore
$saved=if($null -ne $old){$old.Value}
$lock=[IO.File]::OpenRead($stub)
try{
 if((Get-FileHash -InputStream $lock).Hash -ne '0fc1cc3d8141fcbf184b81dfc75b73c305c9b562230e630daf0a30c796eef4dc'){throw 'Stub changed'}
 $Installer=$stub
 $Manager=$stub
 $Source='OFFLINE'
 $Operation='Install'
 $FTTestBranch=$Operation
 $FTTestExit=0
 $legacy=[scriptblock]::Create($block.Replace('$global:LASTEXITCODE','$LASTEXITCODE'))
 try{$null=& $legacy;throw 'Original failure not reproduced'}catch{if($_.Exception.Message -ne 'Unexpected backend exit code: -1'){throw}}
 $cases=0
 foreach($Operation in 'Install','Uninstall','Reinstall'){
  $FTTestBranch=$Operation
  foreach($FTTestExit in (0..9)+@(-1,10,259)){
   try{$got=& $dispatch}catch{
    if($FTTestExit -in (0..9) -or $_.Exception.Message -ne "Unexpected backend exit code: $FTTestExit"){throw}
    $cases++
    continue
   }
   if($FTTestExit -notin (0..9) -or $got -isnot [int] -or $got -ne $FTTestExit){throw "Dispatch $Operation $FTTestExit returned $got"}
   $cases++
  }
 }
 if($cases -ne 39){throw 'Case count'}
 Write-Host 'RC2 -1 reproduced | 3.0 dispatch 39/39 | No driver backend executed' -ForegroundColor Green
}finally{
 $lock.Dispose()
 if($null -ne $old){$global:LASTEXITCODE=$saved}else{Remove-Variable LASTEXITCODE -Scope Global -ErrorAction Ignore}
}
$mode='Build'
$code=[IO.File]::ReadAllText($tpl).Replace('__FT105_FILES__',($expected -join ','));

$work=Join-Path $dl "FT105-$stageId-$id"
$null=New-Item -ItemType Directory -Path $work
$bin=Join-Path $work '3.0'
$null=New-Item -ItemType Directory -Path $bin
$out=$bin
$exe=Join-Path $out 'FT105.exe';
$provider=New-Object Microsoft.CSharp.CSharpCodeProvider;
$cp=New-Object System.CodeDom.Compiler.CompilerParameters;
$cp.GenerateExecutable=$true;
$cp.OutputAssembly=$exe;
$cp.CompilerOptions='/target:winexe /platform:x64 /optimize+ /win32icon:"'+$ico+'"';
$null=$cp.ReferencedAssemblies.Add('System.dll');
$null=$cp.ReferencedAssemblies.Add('System.Core.dll');
$null=$cp.ReferencedAssemblies.Add('System.Drawing.dll');
$null=$cp.ReferencedAssemblies.Add('System.Windows.Forms.dll');
foreach($p in $resources){$null=$cp.EmbeddedResources.Add($p)};
try{$r=$provider.CompileAssemblyFromSource($cp,[string[]]@($code));
if($r.Errors.HasErrors -or $r.NativeCompilerReturnValue -ne 0){throw (($r.Errors|ForEach-Object {$_.ToString()}) -join ' | ')}}finally{$provider.Dispose()};
$sha=(Get-FileHash -LiteralPath $exe).Hash;
Write-Host "Compilation PASS | $exe" -ForegroundColor Green;

foreach($mode in 'Auto'){
 $out=Join-Path $work $mode
 $null=New-Item -ItemType Directory -Path $out
 $test=Join-Path $out 'FT105.exe'
 Copy-Item -LiteralPath $exe -Destination $test
 if((Get-FileHash -LiteralPath $test).Hash -ne $sha){throw 'Copy mismatch'}
 $size=$Host.UI.RawUI.WindowSize
 Write-Host "$mode - Diagnostics 8, Enter, Help 9, Enter, Exit 0. Reject unexpected UAC." -ForegroundColor Yellow
 $launch=@{FilePath=$test;WorkingDirectory=$env:SystemRoot;PassThru=$true}
 if($mode -eq 'Conhost'){$launch.ArgumentList='--conhost'}
 $start=[DateTime]::UtcNow.Ticks
 $proc=Start-Process @launch
if(!$proc.WaitForExit(600000)){throw 'Timeout'}
if($proc.ExitCode -ne 0){throw "EXE exit $($proc.ExitCode)"};
$after=$Host.UI.RawUI.WindowSize;
if($size.Width -ne $after.Width -or $size.Height -ne $after.Height){throw 'Parent window changed'};
$extra=@(Get-ChildItem -LiteralPath $out -Force|Where-Object {$_.Name -notin @('FT105.exe','Logs')});
if($extra.Count){throw "Unexpected files $($extra.Name)"};
$js=@(Get-ChildItem -LiteralPath (Join-Path $out 'Logs') -File -Filter '*.jsonl');
if($js.Count -ne 2){throw "$mode journals $($js.Count)/2"};
$ops=@();
foreach($j in $js){$rows=@([IO.File]::ReadAllLines($j.FullName)|Select-Object -Skip 1|ForEach-Object {ConvertFrom-Json -InputObject $_});
$req=@($rows|Where-Object {$_.Kind -eq 'REQUEST'});
$rep=@($rows|Where-Object {$_.Kind -eq 'REPORT'});
if($req.Count -ne 1 -or $rep.Count -ne 1 -or $req[0].Data.PackageDirectory -ne (Join-Path $out 'Packages\16.4.29.7') -or $rep[0].Data.ExitCode -ne 0 -or $rows[-1].Data.Coverage -ne 'COMPLETE'){throw 'Journal mismatch'};
if($req[0].Data.NoElevation -ne $false -or $req[0].Data.Portable -ne $true -or $req[0].Data.WhatIf -ne $false -or $req[0].Data.LauncherSHA256 -ne '2332e44bf95e105bb32eaa3239875ede15b84cb9c2f1b43247821710b5c8955d' -or $rows[-1].Kind -ne 'END' -or $rows[-1].Data.Transport -ne 'NOT_USED' -or ($rows.Kind -match '^(CONFIRMATION|WORKER|ERROR)$')){throw "$mode unsafe or incomplete journal"}
$r=$rep[0].Data
$timings=@($rows|Where-Object {$_.Kind -eq 'TIMING'})
if($timings.Count -ne 1 -or $timings[0].Data.MenuDriver -cne 'Installed'){throw "Menu shows $($timings[0].Data.MenuDriver)"}
$tm=$timings[0].Data
$elapsed=[math]::Round(([long]$tm.FirstMenuTicks-$start)/10000)
$metrics="WINDOW $($tm.Cols)x$($tm.Rows) | START ${elapsed}ms | PNP $($tm.DeviceMs)ms | MENU $($tm.MenuMs)ms"
if($tm.Cols -lt 47 -or $tm.Cols -gt 55 -or $tm.Rows -lt 35){throw $metrics}
$ops+=$r.Operation
if($r.Operation -eq 'DIAGNOSTICS'){
 $dev=@($r.Devices|Where-Object {$_.Present -eq $true})
 if($dev.Count -ne 1 -or $dev[0].BindingState -ne 'EXPECTED_DRIVER' -or $r.DriverStoreState -ne 'EXPECTED_PACKAGE' -or $dev[0].ReportedInf -notmatch '^oem[0-9]+[.]inf$' -or $r.SystemModified -ne $false){throw "Review binding $($dev.BindingState), store $($r.DriverStoreState)"}
 $deviceId=$dev[0].InstanceId

}
}
if('DIAGNOSTICS' -notin $ops -or 'HELP' -notin $ops){throw 'Operation mismatch'}
 if((Get-FileHash -LiteralPath $test).Hash -ne $sha){throw 'Test binary changed'}
 Write-Host "$mode PASS"
}
$mode='Archive'
Add-Type -AssemblyName System.IO.Compression.FileSystem
function Save-VerifiedArchive($dir,$zip,$files){
 [IO.Compression.ZipFile]::CreateFromDirectory($dir,$zip)
 $reader=[IO.Compression.ZipFile]::OpenRead($zip)
 try{
  if($reader.Entries.Count -ne $files.Count){throw 'Archive count mismatch'}
  $seen=@{}
  foreach($entry in $reader.Entries){
   $key=$entry.FullName.Replace('\','/')
   if($seen.ContainsKey($key) -or !$files.ContainsKey($key)){throw "Unexpected entry $key"}
   $seen[$key]=$true
   $stream=$entry.Open()
   $hasher=[Security.Cryptography.SHA256]::Create()
   try{$digest=[BitConverter]::ToString($hasher.ComputeHash($stream)).Replace('-','')}finally{$hasher.Dispose();$stream.Dispose()}
   if($digest -ne $files[$key]){throw "Archive mismatch $key"}
  }
 }finally{$reader.Dispose()}
}
$portable=Join-Path $work 'FT105-3.0-x64.zip'
$release=Join-Path $work 'Release'
$null=New-Item -ItemType Directory -Path $release
[IO.File]::Copy($exe,(Join-Path $release 'FT105.exe'),$false)
$portableFiles=@{'FT105.exe'=$sha}
foreach($name in 'README-CZ.txt','README-EN.txt','LICENSE','NOTICE.txt'){
 [IO.File]::Copy((Join-Path $src $name),(Join-Path $release $name),$false)
 $portableFiles[$name]=(Get-FileHash -LiteralPath (Join-Path $release $name)).Hash
}
Save-VerifiedArchive $release $portable $portableFiles
@("$sha  FT105.exe","$((Get-FileHash -LiteralPath $portable).Hash)  $([IO.Path]::GetFileName($portable))") | Set-Content -LiteralPath (Join-Path $work 'SHA256SUMS') -Encoding Ascii
$bundle=Join-Path $work 'Checkpoint'
$null=New-Item -ItemType Directory -Path $bundle
$files=@{}
foreach($line in [IO.File]::ReadAllLines((Join-Path $src 'CHECKPOINT-SHA256SUMS'))){
 if($line -cmatch '^[a-f0-9]{64}  (3[.]0/FT105\.exe|BUILD\.txt)$'){continue}
 if($line -cnotmatch '^([a-f0-9]{64})  ((?:source/|Development/|Resources/|deployment/|bootstrap/)?[A-Za-z0-9_-][A-Za-z0-9_.-]*)$'){throw 'Invalid checkpoint entry'}
 $key=$Matches[2]
 $digest=$Matches[1]
 $dest=Join-Path $bundle $key
 $null=[IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($dest))
 [IO.File]::Copy((Join-Path $src $key),$dest,$false)
 if((Get-FileHash -LiteralPath $dest).Hash -ne $digest){throw "Source changed $key"}
 $files[$key]=$digest
}
if($files.Count -ne 19){throw 'Checkpoint inventory mismatch'}
$null=[IO.Directory]::CreateDirectory((Join-Path $bundle '3.0'))
[IO.File]::Copy($exe,(Join-Path $bundle '3.0\FT105.exe'),$false)
$files['3.0/FT105.exe']=$sha
$proof=Join-Path $bundle 'BUILD.txt'
[IO.File]::WriteAllLines($proof,[string[]]@('WIN 3.0 3.0 | Auto | Exit stub 39/39, Diagnostics and Help 2/2 | no UAC', "EXE SHA256 $sha", "Portable ZIP SHA256 $((Get-FileHash -LiteralPath $portable).Hash)", "UTC $([DateTime]::UtcNow.ToString('o'))"))
$files['BUILD.txt']=(Get-FileHash -LiteralPath $proof).Hash
$manifest=Join-Path $bundle 'CHECKPOINT-SHA256SUMS'
$lines=@($files.Keys|Sort-Object|ForEach-Object {$files[$_].ToLowerInvariant()+'  '+$_})
[IO.File]::WriteAllLines($manifest,[string[]]$lines)
$files['CHECKPOINT-SHA256SUMS']=(Get-FileHash -LiteralPath $manifest).Hash
$archive=Join-Path $work 'FT105-WIN30-CHECKPOINT.zip'
Save-VerifiedArchive $bundle $archive $files
$msg="$Stage PASS | 3.0 | $metrics | MENU 6/6 | STUB 39/39 | LOGS 2/2 | ZIP 2/2 | $deviceId`r`n$work`r`nEXE $sha`r`nCHECKPOINT ZIP $((Get-FileHash -LiteralPath $archive).Hash)"
Write-Host $msg -ForegroundColor Green
}catch{$msg="$Stage FAILED | $mode | $_ | line $($_.InvocationInfo.ScriptLineNumber)";Write-Host $msg -ForegroundColor Red}
finally{Stop-Transcript|Out-Null;Set-Clipboard -Value $msg}
