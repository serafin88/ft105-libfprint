<#
.SYNOPSIS
    Inspect FT105 device and driver information.

.DESCRIPTION
    Read-only device diagnostics for Windows.
    Diagnostics are read-only.
    Uninstall requires explicit operation selection,
    administrative authorization and confirmation.
#>

[CmdletBinding(SupportsShouldProcess=$true, ConfirmImpact='High')]
param(
    [switch]$Status,
    [switch]$RemovalPlan,
    [switch]$Uninstall,
    [switch]$Clean, [switch]$QuietPlan,
    [switch]$Purge,
    [switch]$Reinstall,
    [string]$PackageDirectory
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



function Initialize-DependencyInventoryApi {
    if ('FT105.DependencyInventory' -as [type]) {
        return
    }

    Add-Type -TypeDefinition @'
using System;
using System.Text;
using System.Collections.Generic;
using System.ComponentModel;
using System.Runtime.InteropServices;

namespace FT105 {
    public static class DependencyInventory {
        private const uint DIGCF_ALLCLASSES = 4;
        private const int ERROR_NO_MORE_ITEMS = 259;
        private const int ERROR_NOT_FOUND = 1168;
        private const uint DEVPROP_TYPE_STRING = 0x12;

        [StructLayout(LayoutKind.Sequential)]
        private struct DeviceInfoData {
            public uint Size;
            public Guid ClassGuid;
            public uint DevInst;
            public IntPtr Reserved;
        }

        [StructLayout(LayoutKind.Sequential)]
        private struct DevicePropertyKey {
            public Guid FormatId;
            public uint PropertyId;
        }

        public sealed class DeviceRecord {
            public string InstanceId { get; set; }
            public string InfState { get; set; }
            public string ReportedInf { get; set; }
        }

        [DllImport("setupapi.dll",
            ExactSpelling = true,
            SetLastError = true)]
        private static extern IntPtr SetupDiGetClassDevsW(
            IntPtr classGuid,
            IntPtr enumerator,
            IntPtr parent,
            uint flags
        );

        [DllImport("setupapi.dll",
            ExactSpelling = true,
            SetLastError = true)]
        [return: MarshalAs(UnmanagedType.Bool)]
        private static extern bool SetupDiEnumDeviceInfo(
            IntPtr set,
            uint index,
            ref DeviceInfoData data
        );

        [DllImport("setupapi.dll",
            CharSet = CharSet.Unicode,
            ExactSpelling = true,
            SetLastError = true)]
        [return: MarshalAs(UnmanagedType.Bool)]
        private static extern bool SetupDiGetDeviceInstanceIdW(
            IntPtr set,
            ref DeviceInfoData data,
            StringBuilder buffer,
            uint size,
            out uint required
        );

        [DllImport("setupapi.dll",
            ExactSpelling = true,
            SetLastError = true)]
        [return: MarshalAs(UnmanagedType.Bool)]
        private static extern bool SetupDiGetDevicePropertyW(
            IntPtr set,
            ref DeviceInfoData data,
            ref DevicePropertyKey key,
            out uint propertyType,
            [Out] byte[] buffer,
            uint size,
            out uint required,
            uint flags
        );

        [DllImport("setupapi.dll",
            ExactSpelling = true,
            SetLastError = true)]
        [return: MarshalAs(UnmanagedType.Bool)]
        private static extern bool SetupDiDestroyDeviceInfoList(
            IntPtr set
        );

        public static DeviceRecord[] ReadAll() {
            IntPtr set = SetupDiGetClassDevsW(
                IntPtr.Zero,
                IntPtr.Zero,
                IntPtr.Zero,
                DIGCF_ALLCLASSES
            );

            if (set == new IntPtr(-1)) {
                throw new Win32Exception(
                    Marshal.GetLastWin32Error()
                );
            }

            var records = new List<DeviceRecord>();

            try {
                for (uint index = 0; ; index++) {
                    var data = new DeviceInfoData();

                    data.Size = (uint)Marshal.SizeOf(
                        typeof(DeviceInfoData)
                    );

                    if (!SetupDiEnumDeviceInfo(
                        set, index, ref data
                    )) {
                        int error = Marshal.GetLastWin32Error();

                        if (error == ERROR_NO_MORE_ITEMS) {
                            break;
                        }

                        throw new Win32Exception(error);
                    }

                    var id = new StringBuilder(4096);
                    uint required;

                    if (!SetupDiGetDeviceInstanceIdW(
                        set, ref data, id,
                        (uint)id.Capacity, out required
                    )) {
                        throw new Win32Exception(
                            Marshal.GetLastWin32Error()
                        );
                    }

                    // DEVPKEY_Device_DriverInfPath
                    var key = new DevicePropertyKey();

                    key.FormatId = new Guid(
                        "a8b865dd-2e3d-4094-ad97-e593a70c75d6"
                    );

                    key.PropertyId = 5;

                    var buffer = new byte[65536];
                    uint propertyType;

                    var record = new DeviceRecord();

                    record.InstanceId = id.ToString();

                    if (!SetupDiGetDevicePropertyW(
                        set, ref data, ref key,
                        out propertyType,
                        buffer, (uint)buffer.Length,
                        out required, 0
                    )) {
                        int error = Marshal.GetLastWin32Error();

                        if (error != ERROR_NOT_FOUND) {
                            throw new Win32Exception(error);
                        }

                        record.InfState = "NOT_SET";
                        record.ReportedInf = null;
                    }
                    else {
                        if (
                            propertyType != DEVPROP_TYPE_STRING ||
                            required < 2 ||
                            required > (uint)buffer.Length ||
                            required % 2 != 0
                        ) {
                            throw new InvalidOperationException(
                                "Unexpected INF property format."
                            );
                        }

                        string value = Encoding.Unicode.GetString(
                            buffer, 0, (int)required
                        );

                        if (!value.EndsWith("\0",
                            StringComparison.Ordinal)) {
                            throw new InvalidOperationException(
                                "INF property is not terminated."
                            );
                        }

                        value = value.Substring(
                            0, value.Length - 1
                        );

                        if (
                            String.IsNullOrWhiteSpace(value) ||
                            value.IndexOf('\0') >= 0
                        ) {
                            throw new InvalidOperationException(
                                "Invalid INF property value."
                            );
                        }

                        record.InfState = "REPORTED";
                        record.ReportedInf = value;
                    }

                    records.Add(record);
                }
            }
            finally {
                if (!SetupDiDestroyDeviceInfoList(set)) {
                    throw new Win32Exception(
                        Marshal.GetLastWin32Error()
                    );
                }
            }

            return records.ToArray();
        }
    }
}
'@
}

function Get-AllDeviceInfRecords {
    Initialize-DependencyInventoryApi

    return [FT105.DependencyInventory]::ReadAll()
}

function Get-DeviceDependencyInventory {
    try {
        $Records = @(Get-AllDeviceInfRecords)

        $PresentDevices = @(
            Get-PnpDevice -PresentOnly -ErrorAction Stop
        )

        if ($Records.Count -eq 0) {
            throw 'Unexpected empty device inventory.'
        }

        $Known = @{}
        $Present = @{}

        foreach ($Record in $Records) {
            $Id = $Record.InstanceId

            if (
                [string]::IsNullOrWhiteSpace($Id) -or
                $Known.ContainsKey($Id)
            ) {
                throw 'Invalid or duplicate device instance ID.'
            }

            switch ($Record.InfState) {
                'REPORTED' {
                    if (
                        $Record.ReportedInf -isnot [string] -or
                        $Record.ReportedInf -notmatch
                            '^[^\\/:*?"<>|\x00-\x1f]+\.inf$'
                    ) {
                        throw 'Unexpected device INF name.'
                    }
                }

                'NOT_SET' {
                    if ($null -ne $Record.ReportedInf) {
                        throw 'Inconsistent missing INF property.'
                    }
                }

                default {
                    throw 'Unknown device INF property state.'
                }
            }

            $Known[$Id] = $Record
        }

        foreach ($Device in $PresentDevices) {
            $Id = $Device.InstanceId

            if (
                [string]::IsNullOrWhiteSpace($Id) -or
                -not $Known.ContainsKey($Id) -or
                $Present.ContainsKey($Id)
            ) {
                throw 'Device inventory changed during enumeration.'
            }

            $Present[$Id] = $true
        }

        $Inventory = @(
            foreach ($Record in $Records) {
                [PSCustomObject][ordered]@{
                    InstanceId = $Record.InstanceId
                    Present = $Present.ContainsKey(
                        $Record.InstanceId
                    )
                    IsTarget = (
                        $Record.InstanceId -match $TargetPattern
                    )
                    InfState = $Record.InfState
                    ReportedInf = $Record.ReportedInf
                }
            }
        )

        return [PSCustomObject]@{
            InventoryState = 'COMPLETE'
            DeviceCount = $Inventory.Count
            Devices = $Inventory
            QueryError = $null
        }
    }
    catch {
        return [PSCustomObject]@{
            InventoryState = 'UNKNOWN'
            DeviceCount = $null
            Devices = @()
            QueryError = $_.Exception.Message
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




function Get-DriverRemovalPlan {
    param(
        [string]$StoreState,
        [object[]]$StorePackages = @(),
        [object]$Inventory
    )

    $Result = [PSCustomObject][ordered]@{
        Decision = 'INVENTORY_UNKNOWN'
        CanRemove = $false
        PublishedInf = $null
        Dependents = @()
        UnrelatedDependents = @()
        RequiresDeviceUninstall = $false
        QueryError = $null
    }

    try {
        if (
            $null -eq $Inventory -or
            $Inventory.InventoryState -ne 'COMPLETE' -or
            $null -ne $Inventory.QueryError
        ) {
            return $Result
        }

        $Devices = @($Inventory.Devices)

        if (
            $Devices.Count -eq 0 -or
            $Inventory.DeviceCount -ne $Devices.Count
        ) {
            return $Result
        }

        $KnownIds = @{}

        foreach ($Device in $Devices) {
            if (
                [string]::IsNullOrWhiteSpace($Device.InstanceId) -or
                $KnownIds.ContainsKey($Device.InstanceId) -or
                $Device.Present -isnot [bool] -or
                $Device.IsTarget -isnot [bool] -or
                $Device.IsTarget -ne (
                    $Device.InstanceId -match $TargetPattern
                )
            ) {
                return $Result
            }

            switch ($Device.InfState) {
                'REPORTED' {
                    if (
                        $Device.ReportedInf -isnot [string] -or
                        $Device.ReportedInf -notmatch
                            '^[^\\/:*?"<>|\x00-\x1f]+\.inf$'
                    ) {
                        return $Result
                    }
                }

                'NOT_SET' {
                    if ($null -ne $Device.ReportedInf) {
                        return $Result
                    }
                }

                default {
                    return $Result
                }
            }

            $KnownIds[$Device.InstanceId] = $true
        }

        $Result.Decision = 'PACKAGE_UNVERIFIED'

        if (
            $StoreState -eq 'NO_EXACT_MATCH' -and
            $StorePackages.Count -eq 0
        ) {
            $Result.Decision = 'NO_EXACT_MATCH'
            return $Result
        }

        if (
            $StoreState -eq 'MULTIPLE_PACKAGES' -or
            $StorePackages.Count -gt 1
        ) {
            $Result.Decision = 'AMBIGUOUS_PACKAGE'
            return $Result
        }

        if (
            $StoreState -ne 'EXPECTED_PACKAGE' -or
            $StorePackages.Count -ne 1
        ) {
            return $Result
        }

        $Package = $StorePackages[0]

        if (
            $Package.PackageIdentityVerified -isnot [bool] -or
            -not $Package.PackageIdentityVerified -or
            $null -ne $Package.QueryError -or
            $Package.PublishedInf -notmatch '^oem[0-9]+\.inf$'
        ) {
            return $Result
        }

        $Result.PublishedInf = $Package.PublishedInf

        $Result.Dependents = @(
            $Devices | Where-Object {
                $_.InfState -eq 'REPORTED' -and
                $_.ReportedInf -eq $Package.PublishedInf
            }
        )

        $Result.UnrelatedDependents = @(
            $Result.Dependents | Where-Object {
                -not $_.IsTarget
            }
        )

        if ($Result.UnrelatedDependents.Count -gt 0) {
            $Result.Decision = 'UNRELATED_DEPENDENCIES'
            return $Result
        }

        $Result.RequiresDeviceUninstall = (
            $Result.Dependents.Count -gt 0
        )

        $Result.Decision = 'ELIGIBLE'
        $Result.CanRemove = $true
    }
    catch {
        $Result.Decision = 'INVENTORY_UNKNOWN'
        $Result.CanRemove = $false
        $Result.RequiresDeviceUninstall = $false
        $Result.QueryError = $_.Exception.Message
    }

    return $Result
}


function Get-CurrentRemovalPreflight {
    param([string]$ObserveInf = '')
    $Inventory = $null
    $Packages = @()
    $StoreState = 'UNKNOWN'
    $InventoryAgreement = $false
    $QueryError = $null

    try {
        $Packages = @(Get-TargetDriverStoreInventory)

        $Unverified = @(
            $Packages | Where-Object {
                -not $_.PackageIdentityVerified
            }
        )

        if ($Unverified.Count -gt 0) {
            $StoreState = 'UNKNOWN'
        }
        elseif ($Packages.Count -gt 1) {
            $StoreState = 'MULTIPLE_PACKAGES'
        }
        elseif ($Packages.Count -eq 1) {
            $StoreState = 'EXPECTED_PACKAGE'
        }
        else {
            $StoreState = 'NO_EXACT_MATCH'
        }

        $Inventory = Get-DeviceDependencyInventory

        if ($Inventory.InventoryState -ne 'COMPLETE') {
            throw "Dependency inventory unavailable: $($Inventory.QueryError)"
        }

        $PnpDevices = @(Get-PnpDevice -ErrorAction Stop)

        $Ids = @{}

        foreach ($Device in $PnpDevices) {
            $Id = $Device.InstanceId

            if (
                [string]::IsNullOrWhiteSpace($Id) -or
                $Ids.ContainsKey($Id)
            ) {
                throw 'Invalid independent device inventory.'
            }

            $Ids[$Id] = $true
        }

        if ($Ids.Count -ne $Inventory.DeviceCount) {
            throw 'Independent inventory count mismatch.'
        }

        foreach ($Device in $Inventory.Devices) {
            if (-not $Ids.ContainsKey($Device.InstanceId)) {
                throw 'Independent inventory identity mismatch.'
            }
        }

        $InventoryAgreement = $true
    }
    catch {
        $QueryError = $_.Exception.Message
        $InventoryAgreement = $false
    }

    $EffectiveInventory = $null

    if ($InventoryAgreement) {
        $EffectiveInventory = $Inventory
    }

    $Plan = Get-DriverRemovalPlan `
        -StoreState $StoreState `
        -StorePackages $Packages `
        -Inventory $EffectiveInventory

    $ExitCode = 7

    if ($Plan.CanRemove) {
        $ExitCode = 0
    }
    elseif ($Plan.Decision -eq 'NO_EXACT_MATCH') {
        $ExitCode = 3
    }
    elseif ($Plan.Decision -in @(
        'INVENTORY_UNKNOWN', 'PACKAGE_UNVERIFIED'
    )) {
        $ExitCode = 4
    }

    return [PSCustomObject][ordered]@{
        Operation = 'REMOVAL_PLAN'
        ExitCode = $ExitCode
        DriverStoreState = $StoreState
        DriverStorePackages = $Packages
        InventoryAgreement = $InventoryAgreement
        InventoryState = $(if ($InventoryAgreement) {
            'COMPLETE'
        } else {
            'UNKNOWN'
        })
        DeviceCount = $(if ($InventoryAgreement) {
            $Inventory.DeviceCount
        })
        TargetDevices = @(if ($InventoryAgreement) {
            $Inventory.Devices | Where-Object IsTarget
        })
        QueryError = $QueryError
        ObservedDependents = @(if (
            $InventoryAgreement -and
            -not [string]::IsNullOrWhiteSpace($ObserveInf)
        ) {
            $Inventory.Devices | Where-Object {
                $_.InfState -eq 'REPORTED' -and
                $_.ReportedInf -eq $ObserveInf
            }
        })
        Plan = $Plan
        RemovalAttempted = $false
        SystemModified = $false
    }
}

function Test-RemovalAdministrator {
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

function Test-SameRemovalPreflight {
    param($Before, $Current)

    if (
        -not $Before.Plan.CanRemove -or
        -not $Current.Plan.CanRemove -or
        -not $Before.InventoryAgreement -or
        -not $Current.InventoryAgreement -or
        $Before.Plan.PublishedInf -ne $Current.Plan.PublishedInf -or
        $Before.DriverStorePackages.Count -ne 1 -or
        $Current.DriverStorePackages.Count -ne 1 -or
        $Before.DriverStorePackages[0].StoreInfPath -ne
            $Current.DriverStorePackages[0].StoreInfPath -or
        $Before.Plan.Dependents.Count -ne
            $Current.Plan.Dependents.Count -or
        $Before.Plan.RequiresDeviceUninstall -ne
            $Current.Plan.RequiresDeviceUninstall
    ) {
        return $false
    }

    foreach ($Device in $Before.Plan.Dependents) {
        $Matching = @(
            $Current.Plan.Dependents | Where-Object {
                $_.InstanceId -eq $Device.InstanceId -and
                $_.Present -eq $Device.Present -and
                $_.IsTarget -and
                $_.ReportedInf -eq $Device.ReportedInf
            }
        )

        if ($Matching.Count -ne 1) {
            return $false
        }
    }

    return $true
}

function Invoke-PnpRemoval {
    param(
        [string]$PublishedInf,
        [bool]$UninstallDevices
    )

    if ($PublishedInf -notmatch '^oem[0-9]+\.inf$') {
        throw 'Invalid published INF name.'
    }

    if (
        [Environment]::OSVersion.Platform -ne
            [PlatformID]::Win32NT -or
        -not [Environment]::Is64BitOperatingSystem -or
        -not [Environment]::Is64BitProcess
    ) {
        throw 'Native x64 Windows PowerShell process required.'
    }

    if (-not (Test-RemovalAdministrator)) {
        throw [System.UnauthorizedAccessException]::new(
            'Administrative authorization required.'
        )
    }

    $Exe = Join-Path (
        [Environment]::SystemDirectory
    ) 'pnputil.exe'

    $Item = Get-Item -LiteralPath $Exe -Force

    if (
        $Item.PSIsContainer -or
        ($Item.Attributes -band
            [System.IO.FileAttributes]::ReparsePoint)
    ) {
        throw 'Unexpected PnPUtil executable.'
    }

    $Arguments = @('/delete-driver', $PublishedInf)

    if ($UninstallDevices) {
        $Arguments += '/uninstall'
    }

    $Info = [Diagnostics.ProcessStartInfo]::new()
    $Info.FileName = $Exe
    $Info.Arguments = $Arguments -join ' '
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

function Test-PublishedInfAbsent {
    param([string]$PublishedInf)

    if ($PublishedInf -notmatch '^oem[0-9]+\.inf$') {
        throw 'Invalid published INF name.'
    }

    $Directory = Join-Path (
        [Environment]::GetFolderPath('Windows')
    ) 'INF'

    $Root = Get-Item -LiteralPath $Directory -Force

    if (
        -not $Root.PSIsContainer -or
        ($Root.Attributes -band
            [System.IO.FileAttributes]::ReparsePoint)
    ) {
        throw 'Unexpected Windows INF directory.'
    }

    $Matching = @(
        Get-ChildItem -LiteralPath $Directory -Force |
        Where-Object { $_.Name -eq $PublishedInf }
    )

    return ($Matching.Count -eq 0)
}

# A disconnected devnode can retain its former INF name after package removal.
# Never delete devnodes. Keep the complete inventory in the report.
function Test-FT105RemovalEvidence($Record) {
    $after = $Record.After
    if ($Record.NativeExitCode -ne 0 -or $null -ne $Record.PostVerificationError -or
        $null -eq $after -or $after.InventoryAgreement -ne $true -or
        $after.InventoryState -ne 'COMPLETE' -or
        $after.DriverStoreState -ne 'NO_EXACT_MATCH' -or
        $after.Plan.Decision -ne 'NO_EXACT_MATCH' -or
        $Record.PublishedInfAbsent -ne $true -or $null -eq $after.ObservedDependents) {
        return $false
    }
    if ($after.ObservedDependents.Count -eq 0) { return $true }
    $inf = $Record.PublishedInf
    $plan = $Record.Recheck.Plan
    if ($inf -notmatch '^oem[0-9]+\.inf$' -or $plan.PublishedInf -ne $inf -or
        $plan.Decision -ne 'ELIGIBLE' -or $Record.Recheck.InventoryAgreement -ne $true -or
        $plan.CanRemove -ne $true -or $plan.UnrelatedDependents.Count -ne 0) { return $false }
    $seen = @{}
    foreach ($row in $after.ObservedDependents) {
        $id = $row.InstanceId
        if ($id -notmatch '^USB\\VID_3274&PID_8002&MI_02\\[^\\]+$' -or $seen.ContainsKey($id)) { return $false }
        $seen[$id] = $true
        $prior = @($plan.Dependents | Where-Object { $_.InstanceId -eq $id })
        $now = @($after.TargetDevices | Where-Object { $_.InstanceId -eq $id })
        if ($prior.Count -ne 1 -or $now.Count -ne 1) { return $false }
        foreach ($item in @($row,$prior[0],$now[0])) {
            if ($item.IsTarget -isnot [bool] -or !$item.IsTarget -or
                $item.Present -isnot [bool] -or $item.Present -or
                $item.InfState -ne 'REPORTED' -or $item.ReportedInf -ne $inf) { return $false }
        }
    }
    foreach ($device in $after.TargetDevices) {
        if ($device.Present -and ($device.InfState -ne 'NOT_SET' -or $null -ne $device.ReportedInf)) { return $false }
    }
    return $true
}

function Invoke-VerifiedRemoval {
    param(
        [object]$ExpectedPreflight = $null,
        [scriptblock]$ConfirmAction,
        [bool]$Preview = $false
    )

    $Result = [PSCustomObject][ordered]@{
        Operation = 'UNINSTALL'
        Outcome = 'FAILED'
        ExitCode = 1
        RemovalOutcome = 'NOT_ATTEMPTED'
        NativeExitCode = $null
        PublishedInf = $null
        Before = $null
        Recheck = $null
        After = $null
        PublishedInfAbsent = $null
        RemovalAttempted = $false
        SystemModified = $false
        PrimaryError = $null
        PostVerificationError = $null
    }

    try {
        $Result.Before = Get-CurrentRemovalPreflight

        if (
            $null -ne $ExpectedPreflight -and
            -not (Test-SameRemovalPreflight `
                $ExpectedPreflight $Result.Before)
        ) {
            $Result.ExitCode = 7
            $Result.RemovalOutcome = 'PREFLIGHT_CHANGED'

            return $Result
        }

        if (-not $Result.Before.Plan.CanRemove) {
            $Result.ExitCode = $Result.Before.ExitCode
            $Result.RemovalOutcome = $Result.Before.Plan.Decision
            return $Result
        }

        $Inf = $Result.Before.Plan.PublishedInf
        $Result.PublishedInf = $Inf

        if ($Preview) {
            $null = & $ConfirmAction $Inf

            $Result.ExitCode = 0
            $Result.RemovalOutcome = 'WHAT_IF'

            return $Result
        }

        if (-not (Test-RemovalAdministrator)) {
            $Result.ExitCode = 5
            $Result.RemovalOutcome = 'AUTHORIZATION_REQUIRED'

            return $Result
        }

        if ((& $ConfirmAction $Inf) -ne $true) {
            $Result.ExitCode = 6
            $Result.RemovalOutcome = 'CANCELLED'

            return $Result
        }

        $Result.Recheck = Get-CurrentRemovalPreflight

        if (-not (Test-SameRemovalPreflight `
            $Result.Before $Result.Recheck)) {

            $Result.ExitCode = 7
            $Result.RemovalOutcome = 'PREFLIGHT_CHANGED'

            return $Result
        }

        $Result.RemovalAttempted = $true
        $Result.SystemModified = $null
        $Result.RemovalOutcome = 'REMOVAL_NOT_VERIFIED'

        Write-Information -Tags FT105Stage -MessageData 'REMOVE' -InformationAction SilentlyContinue; $Result.NativeExitCode = Invoke-PnpRemoval `
            -PublishedInf $Inf `
            -UninstallDevices (
                $Result.Recheck.Plan.RequiresDeviceUninstall
            )

        try {
            Write-Information -Tags FT105Stage -MessageData 'VERIFY_REMOVAL' -InformationAction SilentlyContinue; $Result.After = Get-CurrentRemovalPreflight `
                -ObserveInf $Inf

            $Result.PublishedInfAbsent =
                Test-PublishedInfAbsent $Inf
        }
        catch {
            $Result.PostVerificationError =
                $_.Exception.Message
        }

        switch ($Result.NativeExitCode) {
            0 {
                if (Test-FT105RemovalEvidence $Result) {
                    $Result.ExitCode = 0
                    $Result.RemovalOutcome = 'REMOVAL_COMPLETED'
                    $Result.SystemModified = $true
                }
                else {
                    $Result.ExitCode = 4
                }
            }

            3010 {
                $Result.ExitCode = 9
                $Result.RemovalOutcome = 'REBOOT_REQUIRED'
            }

            1641 {
                $Result.ExitCode = 1
                $Result.RemovalOutcome =
                    'UNEXPECTED_REBOOT_INITIATED'
            }

            default {
                $Result.ExitCode = 1
                $Result.RemovalOutcome = 'REMOVAL_FAILED'
            }
        }
    }
    catch {
        $Result.PrimaryError = $_.Exception.Message

        if (
            $_.Exception -is
                [System.UnauthorizedAccessException]
        ) {
            $Result.ExitCode = 5
        }
        else {
            $Result.ExitCode = 1
        }
    }
    finally {
        $Names = @(
            'SUCCESS', 'FAILED', 'INVALID_ARGUMENT',
            'NOT_FOUND', 'VALIDATION_FAILED',
            'ACCESS_DENIED', 'CANCELLED',
            'UNSAFE_OPERATION', 'PARTIAL_COMPLETION',
            'REBOOT_REQUIRED'
        )

        $Result.Outcome = $Names[$Result.ExitCode]
    }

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

function Get-CleanExpectedHashes {
    return @{
        'MicroarrayFingerprintDevice.inf' =
            'd6a7f78a23cb0723a4de835cc845f9443e4622c33d8d084e866ec339f2d95655'

        'MicroarrayFingerprintDevice.dll' =
            'f069ed0db9b365e281255d962103d793bc811619276e15873c1025a9a30650fa'

        'MicroarrayFingerprintAdapter.dll' =
            '309447451e7f6a7a020f11af9c2fa5fd6f88f6b0015e370d09af5c10f0f8a9cb'

        'biometrics.cat' =
            'c7147fa1631f8c8733e8d6c1fc06a56058a0987e64ca954908a221c79d5dd0cb'
    }
}

function Assert-CleanFileIdentity {
    param(
        [string]$Path,
        [string]$ExpectedHash
    )

    $Item = Get-Item -LiteralPath $Path -Force

    if (
        $Item.PSIsContainer -or
        ($Item.Attributes -band
            [System.IO.FileAttributes]::ReparsePoint)
    ) {
        throw [System.Security.SecurityException]::new(
            "Unsafe package item: $Path"
        )
    }

    $Hash = (
        Get-FileHash -LiteralPath $Path -Algorithm SHA256
    ).Hash

    if ($Hash -ne $ExpectedHash) {
        throw [System.IO.InvalidDataException]::new(
            "Package identity mismatch: $Path"
        )
    }
}

function Get-CleanPackagePlan {
    param([string]$Directory)

    $Result = [PSCustomObject][ordered]@{
        Directory = $null
        PackageState = 'UNKNOWN'
        ExitCode = 4
        Files = @()
        QueryError = $null
    }

    try {
        $Result.ExitCode = 2

        if ([string]::IsNullOrWhiteSpace($Directory)) {
            throw 'Package directory is required.'
        }

        if (
            [Environment]::OSVersion.Platform -eq
                [PlatformID]::Win32NT -and
            $Directory -notmatch '^[A-Za-z]:\\'
        ) {
            throw 'An absolute local Windows path is required.'
        }

        $FullPath = [System.IO.Path]::GetFullPath($Directory)

        $Result.ExitCode = 7

        if (
            $FullPath -eq
            [System.IO.Path]::GetPathRoot($FullPath)
        ) {
            throw 'Volume root cleanup is prohibited.'
        }

        $FullPath = $FullPath.TrimEnd(
            [char[]]@('\', '/')
        )

        $Result.Directory = $FullPath

        if (
            [Environment]::OSVersion.Platform -eq
                [PlatformID]::Win32NT
        ) {
            foreach ($Folder in @(
                'Windows', 'ProgramFiles', 'ProgramFilesX86'
            )) {
                $Protected = [Environment]::GetFolderPath($Folder)

                if ([string]::IsNullOrWhiteSpace($Protected)) {
                    continue
                }

                $Protected = $Protected.TrimEnd('\')

                if (
                    $FullPath -eq $Protected -or
                    $FullPath.StartsWith(
                        $Protected + '\',
                        [StringComparison]::OrdinalIgnoreCase
                    )
                ) {
                    throw 'System directory cleanup is prohibited.'
                }
            }
        }

        Assert-SafeDirectoryChain $FullPath -AllowMissing

        try {
            $Item = Get-Item -LiteralPath $FullPath -Force
        }
        catch [System.Management.Automation.ItemNotFoundException] {
            $Result.PackageState = 'NOT_FOUND'
            $Result.ExitCode = 0

            return $Result
        }

        if (-not $Item.PSIsContainer) {
            throw 'Package path is not a directory.'
        }

        $Hashes = Get-CleanExpectedHashes

        $Entries = @(
            Get-ChildItem -LiteralPath $FullPath -Force
        )

        if ($Entries.Count -ne $Hashes.Count) {
            throw [System.IO.InvalidDataException]::new(
                'Unexpected package inventory.'
            )
        }

        foreach ($Entry in $Entries) {
            if (-not $Hashes.ContainsKey($Entry.Name)) {
                throw [System.IO.InvalidDataException]::new(
                    "Unexpected package item: $($Entry.Name)"
                )
            }

            Assert-CleanFileIdentity `
                -Path $Entry.FullName `
                -ExpectedHash $Hashes[$Entry.Name]
        }

        $Result.Files = @(
            $Entries | ForEach-Object { $_.FullName }
        )

        $Result.PackageState = 'VERIFIED'
        $Result.ExitCode = 0
    }
    catch {
        $Result.QueryError = $_.Exception.Message

        if (
            $_.Exception -is
                [System.IO.InvalidDataException]
        ) {
            $Result.ExitCode = 4
        }
        elseif (
            $_.Exception -is
                [System.UnauthorizedAccessException]
        ) {
            $Result.ExitCode = 5
        }
        elseif (
            $_.Exception -is
                [System.Security.SecurityException]
        ) {
            $Result.ExitCode = 7
        }
    }

    return $Result
}

function Invoke-VerifiedClean {
    param(
        [string]$Directory,
        [string]$ExpectedPackageState = '',
        [scriptblock]$ConfirmAction,
        [bool]$Preview = $false
    )

    $Result = [PSCustomObject][ordered]@{
        Operation = 'CLEAN'
        Outcome = 'FAILED'
        ExitCode = 1
        CleanupOutcome = 'NOT_ATTEMPTED'
        PackageDirectory = $Directory
        Before = $null
        Recheck = $null
        After = $null
        CleanupAttempted = $false
        RemovedFiles = @()
        LocalFilesModified = $false
        SystemModified = $false
        CleanupError = $null
    }

    try {
        $Result.Before = Get-CleanPackagePlan $Directory

        $Result.PackageDirectory = $Result.Before.Directory

        if ($Result.Before.ExitCode -ne 0) {
            $Result.ExitCode = $Result.Before.ExitCode
            $Result.CleanupOutcome = 'CLEANUP_BLOCKED'
            $Result.CleanupError = $Result.Before.QueryError

            return $Result
        }

        if (
            $ExpectedPackageState -and
            $Result.Before.PackageState -ne $ExpectedPackageState
        ) {
            $Result.ExitCode = 7
            $Result.CleanupOutcome = 'PREFLIGHT_CHANGED'

            return $Result
        }

        if ($Result.Before.PackageState -eq 'NOT_FOUND') {
            $Result.ExitCode = 0
            $Result.CleanupOutcome = 'ALREADY_CLEAN'

            return $Result
        }

        $Path = $Result.Before.Directory

        if ($Preview) {
            $null = & $ConfirmAction $Path

            $Result.ExitCode = 0
            $Result.CleanupOutcome = 'WHAT_IF'

            return $Result
        }

        # Never delete user-controlled package files
        # using an administrative access token.
        if (
            [Environment]::OSVersion.Platform -eq
                [PlatformID]::Win32NT -and
            (Test-RemovalAdministrator)
        ) {
            $Result.ExitCode = 7
            $Result.CleanupOutcome = 'ELEVATED_CLEANUP_BLOCKED'
            $Result.CleanupError =
                'Run local cleanup without administrative privileges.'

            return $Result
        }

        if ((& $ConfirmAction $Path) -ne $true) {
            $Result.ExitCode = 6
            $Result.CleanupOutcome = 'CANCELLED'

            return $Result
        }

        $Result.Recheck = Get-CleanPackagePlan $Path

        if (
            $Result.Recheck.ExitCode -ne 0 -or
            $Result.Recheck.PackageState -ne 'VERIFIED'
        ) {
            $Result.ExitCode = 7
            $Result.CleanupOutcome = 'PREFLIGHT_CHANGED'
            $Result.CleanupError = $Result.Recheck.QueryError

            return $Result
        }

        $Hashes = Get-CleanExpectedHashes

        Write-Information -Tags FT105Local -MessageData "Removing local package..." -InformationAction SilentlyContinue; $Result.CleanupAttempted = $true

        foreach ($File in $Result.Recheck.Files) {
            Assert-SafeDirectoryChain $Path

            $Name = [System.IO.Path]::GetFileName($File)

            Assert-CleanFileIdentity `
                -Path $File `
                -ExpectedHash $Hashes[$Name]

            $Result.LocalFilesModified = $null

            [System.IO.File]::Delete($File)

            $Result.RemovedFiles += $Name
            $Result.LocalFilesModified = $true
        }

        Assert-SafeDirectoryChain $Path

        # Never recursively delete a directory.
        [System.IO.Directory]::Delete($Path, $false)

        $Result.After = Get-CleanPackagePlan $Path

        if (
            $Result.After.ExitCode -ne 0 -or
            $Result.After.PackageState -ne 'NOT_FOUND'
        ) {
            throw 'Cleanup result could not be verified.'
        }

        $Result.ExitCode = 0
        $Result.CleanupOutcome = 'CLEANUP_COMPLETED'
    }
    catch {
        $Result.CleanupError = $_.Exception.Message
        $Result.CleanupOutcome = 'CLEANUP_FAILED'

        if (
            $Result.RemovedFiles.Count -gt 0 -or
            $null -eq $Result.LocalFilesModified
        ) {
            $Result.ExitCode = 8
            $Result.CleanupOutcome = 'PARTIAL_CLEANUP'
        }
        else {
            $Result.ExitCode = 1
        }
    }
    finally {
        $Names = @(
            'SUCCESS', 'FAILED', 'INVALID_ARGUMENT',
            'NOT_FOUND', 'VALIDATION_FAILED',
            'ACCESS_DENIED', 'CANCELLED',
            'UNSAFE_OPERATION', 'PARTIAL_COMPLETION',
            'REBOOT_REQUIRED'
        )

        $Result.Outcome = $Names[$Result.ExitCode]
    }

    return $Result
}

function Invoke-VerifiedPurge {
    param(
        [string]$Directory,
        [scriptblock]$ConfirmAction,
        [bool]$Preview = $false
    )

    $Result = [PSCustomObject][ordered]@{
        Operation = 'PURGE'
        Outcome = 'FAILED'
        ExitCode = 1
        PurgeOutcome = 'NOT_ATTEMPTED'
        PackageDirectory = $Directory
        RemovalPlan = $null
        CleanupPlan = $null
        Removal = $null
        Cleanup = $null
        SystemModified = $false
        LocalFilesModified = $false
        PrimaryError = $null
    }

    try {
        $Result.CleanupPlan = Get-CleanPackagePlan $Directory

        if ($Result.CleanupPlan.ExitCode -ne 0) {
            $Result.ExitCode = $Result.CleanupPlan.ExitCode
            $Result.PurgeOutcome = 'CLEANUP_PREFLIGHT_BLOCKED'

            return $Result
        }

        $Path = $Result.CleanupPlan.Directory
        $Result.PackageDirectory = $Path

        # Block elevated local cleanup before driver removal.
        # A future unelevated coordinator will perform cleanup
        # separately from the authorized removal process.
        if (
            -not $Preview -and
            $Result.CleanupPlan.PackageState -eq 'VERIFIED' -and
            [Environment]::OSVersion.Platform -eq
                [PlatformID]::Win32NT -and
            (Test-RemovalAdministrator)
        ) {
            $Result.ExitCode = 7
            $Result.PurgeOutcome = 'ELEVATED_CLEANUP_BLOCKED'
            $Result.PrimaryError =
                'Separate administrative removal from local cleanup.'

            return $Result
        }

        $Result.RemovalPlan = Get-CurrentRemovalPreflight

        if (-not $Result.RemovalPlan.Plan.CanRemove) {
            $Result.ExitCode = $Result.RemovalPlan.ExitCode
            $Result.PurgeOutcome = 'REMOVAL_PREFLIGHT_BLOCKED'

            return $Result
        }

        $Description = (
            "$($Result.RemovalPlan.Plan.PublishedInf); $Path"
        )

        if ($Preview) {
            $null = & $ConfirmAction $Description

            $Result.ExitCode = 0
            $Result.PurgeOutcome = 'WHAT_IF'

            return $Result
        }

        if (-not (Test-RemovalAdministrator)) {
            $Result.ExitCode = 5
            $Result.PurgeOutcome = 'AUTHORIZATION_REQUIRED'

            return $Result
        }

        if ((& $ConfirmAction $Description) -ne $true) {
            $Result.ExitCode = 6
            $Result.PurgeOutcome = 'CANCELLED'

            return $Result
        }

        $Current = Get-CleanPackagePlan $Path

        if (
            $Current.ExitCode -ne 0 -or
            $Current.PackageState -ne
                $Result.CleanupPlan.PackageState
        ) {
            $Result.ExitCode = 7
            $Result.PurgeOutcome = 'CLEANUP_PREFLIGHT_CHANGED'

            return $Result
        }

        $Result.SystemModified = $null

        $Result.Removal = Invoke-VerifiedRemoval `
            -ExpectedPreflight $Result.RemovalPlan `
            -ConfirmAction { return $true }

        $Result.SystemModified = $Result.Removal.SystemModified

        if ($Result.Removal.ExitCode -ne 0) {
            $Result.ExitCode = $Result.Removal.ExitCode
            $Result.PurgeOutcome = 'REMOVAL_INCOMPLETE'

            return $Result
        }

        if (
            $Result.Removal.RemovalOutcome -ne
                'REMOVAL_COMPLETED'
        ) {
            $Result.ExitCode = 4
            $Result.PurgeOutcome = 'REMOVAL_NOT_VERIFIED'

            return $Result
        }

        $Result.LocalFilesModified = $null

        $Result.Cleanup = Invoke-VerifiedClean `
            -Directory $Path `
            -ExpectedPackageState (
                $Result.CleanupPlan.PackageState
            ) `
            -ConfirmAction { return $true }

        $Result.LocalFilesModified =
            $Result.Cleanup.LocalFilesModified

        if (
            $Result.Cleanup.ExitCode -ne 0 -or
            $Result.Cleanup.CleanupOutcome -notin @(
                'CLEANUP_COMPLETED', 'ALREADY_CLEAN'
            )
        ) {
            $Result.ExitCode = 8
            $Result.PurgeOutcome = 'PARTIAL_PURGE'

            return $Result
        }

        $Result.ExitCode = 0
        $Result.PurgeOutcome = 'PURGE_COMPLETED'
    }
    catch {
        $Result.PrimaryError = $_.Exception.Message

        if (
            $null -ne $Result.Removal -and
            $Result.Removal.RemovalOutcome -eq
                'REMOVAL_COMPLETED'
        ) {
            $Result.ExitCode = 8
            $Result.PurgeOutcome = 'PARTIAL_PURGE'
        }
        else {
            $Result.ExitCode = 1
            $Result.PurgeOutcome = 'PURGE_FAILED'
        }
    }
    finally {
        $Names = @(
            'SUCCESS', 'FAILED', 'INVALID_ARGUMENT',
            'NOT_FOUND', 'VALIDATION_FAILED',
            'ACCESS_DENIED', 'CANCELLED',
            'UNSAFE_OPERATION', 'PARTIAL_COMPLETION',
            'REBOOT_REQUIRED'
        )

        $Result.Outcome = $Names[$Result.ExitCode]
    }

    return $Result
}

function Get-ReinstallInstallerText {
    param(
        [string]$Path = (
            Join-Path $PSScriptRoot 'install-windows-driver.ps1'
        )
    )

    Assert-SafeDirectoryChain (
        [System.IO.Path]::GetDirectoryName(
            [System.IO.Path]::GetFullPath($Path)
        )
    )

    $Item = Get-Item -LiteralPath $Path -Force

    if (
        $Item.PSIsContainer -or
        ($Item.Attributes -band
            [System.IO.FileAttributes]::ReparsePoint)
    ) {
        throw [System.Security.SecurityException]::new(
            'Unsafe installer source.'
        )
    }

    $Bytes = [System.IO.File]::ReadAllBytes($Item.FullName)

    $Sha = [System.Security.Cryptography.SHA256]::Create()

    try {
        $Hash = [BitConverter]::ToString(
            $Sha.ComputeHash($Bytes)
        ).Replace('-', '')
    }
    finally {
        $Sha.Dispose()
    }

    if ($Hash -ne
        '1d8cf1bc2134c0fecf2434e5505d3558d2cf0ca2f3db72a9fde951b4c40f4c56'
    ) {
        throw [System.Security.SecurityException]::new(
            'Installer source identity mismatch.'
        )
    }

    $Encoding = [System.Text.UTF8Encoding]::new(
        $false, $true
    )

    # Execute only the verified in-memory bytes.
    return $Encoding.GetString($Bytes)
}

function New-ReinstallInstallerBlock {
    param([string]$Text)

    $Header = "[switch]`$Install`n)"

    $NewHeader = @'
[switch]$Install,
    [scriptblock]$FT105BeforeInstall,
    [object]$FT105Context
)
'@

    if ([regex]::Matches(
        $Text, [regex]::Escape($Header)
    ).Count -ne 1) {
        throw 'Unexpected installer parameter inventory.'
    }

    $Text = $Text.Replace($Header, $NewHeader)

    $MainAnchor = "`n`$ExitCode = 1`n`$Phase = 'INITIALIZE'"

    if ([regex]::Matches(
        $Text, [regex]::Escape($MainAnchor)
    ).Count -ne 1) {
        throw 'Unexpected installer entry point.'
    }

    $Index = $Text.IndexOf($MainAnchor)
    $Prefix = $Text.Substring(0, $Index)
    $Main = $Text.Substring($Index)

    $Anchor = "        `$Phase = 'PRE_INSTALL_DIAGNOSTICS'"

    $Hook = @'
        if ($null -ne $FT105BeforeInstall) {
            Assert-TrustedDirectory $Stage
            Assert-Package $Stage
            Assert-CatalogTrust $Stage

            $null = & $FT105BeforeInstall $Stage $FT105Context
        }

        $Phase = 'PRE_INSTALL_DIAGNOSTICS'
'@

    if ([regex]::Matches(
        $Main, [regex]::Escape($Anchor)
    ).Count -ne 1) {
        throw 'Unexpected installer staging boundary.'
    }

    $Main = $Main.Replace($Anchor, $Hook)

    $CleanupAnchor = '    if ($CleanupAllowed) {'

    $Cleanup = @'
    $RetainRecoveryStage = $false

    if (
        $CleanupAllowed -and
        $null -ne $FT105Context -and
        $FT105Context.State.RemovalStarted
    ) {
        $VerifiedRecovery = (
            $null -eq $PrimaryError -and
            $InstallationAttempted -and
            $null -ne $AfterSnapshot -and
            $AfterSnapshot.BindingState -eq 'EXPECTED_DRIVER' -and
            $AfterSnapshot.InstanceId -eq $FT105Context.TargetInstanceId -and
            (
                (
                    $NativeExitCode -eq 0 -and
                    $ExitCode -in @(0, 4)
                ) -or
                (
                    $NativeExitCode -eq 259 -and
                    $ExitCode -eq 0 -and
                    $SameTarget
                )
            )
        )

        $RetainRecoveryStage = -not $VerifiedRecovery
    }

    if ($RetainRecoveryStage) {
        $CleanupState = 'REVIEW_REQUIRED'
        Write-Warning "Retained recovery stage: $Stage"

        if ($ExitCode -eq 0) {
            $ExitCode = 8
        }
    }
    elseif ($CleanupAllowed) {
'@

    if ([regex]::Matches(
        $Main, [regex]::Escape($CleanupAnchor)
    ).Count -ne 1) {
        throw 'Unexpected installer cleanup boundary.'
    }

    $Main = $Main.Replace($CleanupAnchor, $Cleanup)

    $ExitPattern = '(?m)^exit \$ExitCode[ \t]*\r?$'

    if ([regex]::Matches($Main, $ExitPattern).Count -ne 1) {
        throw 'Unexpected installer exit statement.'
    }

    $Main = [regex]::Replace(
        $Main, $ExitPattern, 'return'
    )

    return [scriptblock]::Create($Prefix + $Main)
}

function Invoke-ReinstallInstaller {
    param(
        [string]$Text,
        [string]$Directory,
        [bool]$Prepared = $false,
        [scriptblock]$BeforeInstallAction,
        [object]$Context
    )

    $Block = New-ReinstallInstallerBlock $Text

    $Records = @(
        & $Block `
            -PackageDirectory $Directory `
            -Install:$Prepared `
            -FT105BeforeInstall $BeforeInstallAction `
            -FT105Context $Context
    )

    if (
        $Records.Count -ne 1 -or
        $Records[0] -isnot [string]
    ) {
        throw 'Unexpected installer result inventory.'
    }

    $Report = $Records[0] | ConvertFrom-Json

    $ExpectedOperation = 'CHECK'

    if ($Prepared) {
        $ExpectedOperation = 'INSTALL'
    }

    if (
        $Report.Operation -ne $ExpectedOperation -or
        $Report.ExitCode -notin (0..9) -or
        $Report.DriverVersion -ne $ExpectedVersion
    ) {
        throw 'Invalid installer result.'
    }

    return $Report
}

function Get-ReinstallSourceCheck {
    param(
        [string]$Directory,
        [string]$InstallerPath = (
            Join-Path $PSScriptRoot 'install-windows-driver.ps1'
        )
    )

    $Text = Get-ReinstallInstallerText -Path $InstallerPath

    return Invoke-ReinstallInstaller `
        -Text $Text `
        -Directory $Directory
}

function Invoke-ReinstallRemovalHook {
    param(
        [string]$Stage,
        [object]$Context
    )

    $State = $Context.State
    $State.Prepared = $true
    $State.RecoveryWorkspace = $Stage

    $State.RemovalStarted = $true

    $State.Removal = Invoke-VerifiedRemoval `
        -ExpectedPreflight $Context.ExpectedPreflight `
        -ConfirmAction { return $true }

    if ($State.Removal.RemovalAttempted -eq $false) {
        $State.RemovalStarted = $false
    }

    if (
        $State.Removal.ExitCode -ne 0 -or
        $State.Removal.RemovalOutcome -ne 'REMOVAL_COMPLETED' -or
        $State.Removal.SystemModified -ne $true
    ) {
        throw 'Verified removal did not complete.'
    }

    $Current = Get-CurrentRemovalPreflight -ObserveInf $State.Removal.PublishedInf
    if ($State.Removal.After.ObservedDependents.Count -gt 0 -or $Current.ObservedDependents.Count -gt 0) {
        $fresh = $State.Removal.PSObject.Copy()
        $fresh.After = $Current
        $fresh.PublishedInfAbsent = Test-PublishedInfAbsent $State.Removal.PublishedInf
        if (!(Test-FT105RemovalEvidence $fresh)) {
            throw 'Post-removal references changed or package is present.'
        }
    }

    if (
        -not $Current.InventoryAgreement -or
        $Current.Plan.Decision -notin @(
            'NO_EXACT_MATCH', 'ELIGIBLE'
        )
    ) {
        throw 'Post-removal device inventory is unsafe.'
    }

    $Connected = @(
        $Current.TargetDevices | Where-Object Present
    )

    if (
        $Connected.Count -ne 1 -or
        $Connected[0].InstanceId -ne $Context.TargetInstanceId
    ) {
        throw 'Original connected target is unavailable.'
    }
}

function Invoke-PreparedReinstall {
    param(
        [string]$Directory,
        [object]$ExpectedPreflight,
        [string]$TargetInstanceId,
        [object]$State
    )

    if (-not (Test-RemovalAdministrator)) {
        throw [System.UnauthorizedAccessException]::new(
            'Administrative authorization required.'
        )
    }

    $Text = Get-ReinstallInstallerText

    $Context = [PSCustomObject]@{
        State = $State
        ExpectedPreflight = $ExpectedPreflight
        TargetInstanceId = $TargetInstanceId
    }

    $State.Installation = Invoke-ReinstallInstaller `
        -Text $Text `
        -Directory $Directory `
        -Prepared $true `
        -Context $Context `
        -BeforeInstallAction {
            param($Stage, $Context)

            Invoke-ReinstallRemovalHook `
                -Stage $Stage `
                -Context $Context
        }

    if ($State.Installation.CleanupState -eq 'COMPLETE') {
        $State.RecoveryWorkspace = $null
    }
    elseif ($State.Installation.CleanupWorkspace) {
        $State.RecoveryWorkspace =
            $State.Installation.CleanupWorkspace
    }
}

function Invoke-VerifiedReinstall {
    param(
        [string]$Directory,
        [scriptblock]$ConfirmAction,
        [bool]$Preview = $false
    )

    $Result = [PSCustomObject][ordered]@{
        Operation = 'REINSTALL'
        Outcome = 'FAILED'
        ExitCode = 1
        ReinstallOutcome = 'NOT_ATTEMPTED'
        PackageDirectory = $Directory
        SourceCheck = $null
        RemovalPlan = $null
        TargetInstanceId = $null
        Transaction = [PSCustomObject]@{
            Prepared = $false
            RecoveryWorkspace = $null
            RemovalStarted = $false
            Removal = $null
            Installation = $null
        }
        SystemModified = $false
        PrimaryError = $null
    }

    try {
        $Result.SourceCheck = Get-ReinstallSourceCheck $Directory

        $Check = $Result.SourceCheck

        if (
            $Check.ExitCode -ne 0 -or
            $Check.Operation -ne 'CHECK' -or
            $Check.InstallOutcome -ne 'PACKAGE_CHECK_COMPLETED' -or
            $Check.InstallationAttempted -ne $false -or
            [string]::IsNullOrWhiteSpace($Check.PackageDirectory)
        ) {
            $Result.ExitCode = 4

            if ($Check.ExitCode -in (1..9)) {
                $Result.ExitCode = $Check.ExitCode
            }

            $Result.ReinstallOutcome = 'SOURCE_CHECK_FAILED'
            return $Result
        }

        $Path = $Check.PackageDirectory
        $Result.PackageDirectory = $Path

        $Result.RemovalPlan = Get-CurrentRemovalPreflight

        $Plan = $Result.RemovalPlan

        if (
            -not $Plan.Plan.CanRemove -or
            -not $Plan.InventoryAgreement
        ) {
            $Result.ExitCode = $Plan.ExitCode

            if ($Result.ExitCode -eq 0) {
                $Result.ExitCode = 4
            }

            $Result.ReinstallOutcome = 'REMOVAL_PREFLIGHT_BLOCKED'
            return $Result
        }

        $Connected = @(
            $Plan.TargetDevices | Where-Object Present
        )

        if ($Connected.Count -eq 0) {
            $Result.ExitCode = 3
            $Result.ReinstallOutcome = 'TARGET_NOT_CONNECTED'
            return $Result
        }

        if ($Connected.Count -ne 1) {
            $Result.ExitCode = 7
            $Result.ReinstallOutcome = 'AMBIGUOUS_TARGET'
            return $Result
        }

        $Id = $Connected[0].InstanceId

        $Matching = @(
            $Plan.Plan.Dependents | Where-Object {
                $_.InstanceId -eq $Id -and
                $_.Present -and
                $_.IsTarget -and
                $_.ReportedInf -eq $Plan.Plan.PublishedInf
            }
        )

        if (
            $Id -notmatch $TargetPattern -or
            $Matching.Count -ne 1
        ) {
            $Result.ExitCode = 4
            $Result.ReinstallOutcome = 'TARGET_BINDING_UNVERIFIED'
            return $Result
        }

        $Result.TargetInstanceId = $Id

        $Description = (
            "$($Plan.Plan.PublishedInf); $Id; $Path"
        )

        if ($Preview) {
            $null = & $ConfirmAction $Description

            $Result.ExitCode = 0
            $Result.ReinstallOutcome = 'WHAT_IF'
            return $Result
        }

        if (-not (Test-RemovalAdministrator)) {
            $Result.ExitCode = 5
            $Result.ReinstallOutcome = 'AUTHORIZATION_REQUIRED'
            return $Result
        }

        if ((& $ConfirmAction $Description) -ne $true) {
            $Result.ExitCode = 6
            $Result.ReinstallOutcome = 'CANCELLED'
            return $Result
        }

        $State = $Result.Transaction

        $null = Invoke-PreparedReinstall `
            -Directory $Path `
            -ExpectedPreflight $Plan `
            -TargetInstanceId $Id `
            -State $State

        if ($State.RemovalStarted) {
            $Result.SystemModified = $null
        }

        if ($null -ne $State.Removal) {
            $Result.SystemModified =
                $State.Removal.SystemModified
        }

        if (-not $State.Prepared) {
            $Result.ExitCode = 4

            if (
                $null -ne $State.Installation -and
                $State.Installation.ExitCode -in (1..9)
            ) {
                $Result.ExitCode =
                    $State.Installation.ExitCode
            }

            $Result.ReinstallOutcome = 'PREPARATION_FAILED'

            if ($State.RemovalStarted) {
                $Result.ExitCode = 8
                $Result.ReinstallOutcome = 'UNSAFE_TRANSACTION_STATE'
            }

            return $Result
        }

        if ($null -eq $State.Removal) {
            $Result.ExitCode = 1

            if ($State.RemovalStarted) {
                $Result.ExitCode = 8
            }

            $Result.ReinstallOutcome = 'REMOVAL_RESULT_UNAVAILABLE'
            return $Result
        }

        if ($State.Removal.ExitCode -ne 0) {
            $Result.ExitCode = $State.Removal.ExitCode
            $Result.ReinstallOutcome = 'REMOVAL_INCOMPLETE'
            return $Result
        }

        if (
            $State.Removal.RemovalOutcome -ne
                'REMOVAL_COMPLETED' -or
            $State.Removal.SystemModified -ne $true
        ) {
            $Result.ExitCode = 4
            $Result.ReinstallOutcome = 'REMOVAL_NOT_VERIFIED'
            return $Result
        }

        $Result.SystemModified = $true
        $Result.ExitCode = 8
        $Result.ReinstallOutcome = 'PARTIAL_REINSTALL'

        $Installation = $State.Installation

        if ($null -eq $Installation) {
            return $Result
        }

        if ($Installation.PrimaryExitCode -eq 9) {
            $Result.ExitCode = 9
            $Result.ReinstallOutcome = 'REBOOT_REQUIRED'
            return $Result
        }

        if ($Installation.NativeExitCode -eq 1641) {
            $Result.ExitCode = 1
            $Result.ReinstallOutcome =
                'UNEXPECTED_REBOOT_INITIATED'
            return $Result
        }

        if (
            $Installation.InstallationAttempted -ne $true -or
            $null -ne $Installation.PrimaryError -or
            $null -eq $Installation.AfterSnapshot -or
            $Installation.AfterSnapshot.BindingState -ne
                'EXPECTED_DRIVER' -or
            $Installation.AfterSnapshot.InstanceId -ne $Id
        ) {
            return $Result
        }

        $Verified = $false

        if ($Installation.NativeExitCode -eq 0) {
            if (
                (
                    $Installation.PrimaryExitCode -eq 0 -and
                    $Installation.InstallOutcome -in @(
                        'INSTALLATION_COMPLETED',
                        'ALREADY_INSTALLED'
                    )
                ) -or
                (
                    $Installation.PrimaryExitCode -eq 4 -and
                    $Installation.InstallOutcome -eq
                        'INSTALLATION_NOT_VERIFIED'
                )
            ) {
                $Verified = $true
            }
        }

        if ($Installation.NativeExitCode -eq 259) {
            if (
                $Installation.PrimaryExitCode -eq 0 -and
                $Installation.InstallOutcome -eq
                    'ALREADY_INSTALLED' -and
                $Installation.SameTarget -eq $true -and
                $null -ne $Installation.BeforeSnapshot -and
                $Installation.BeforeSnapshot.BindingState -eq
                    'EXPECTED_DRIVER' -and
                $Installation.BeforeSnapshot.InstanceId -eq $Id
            ) {
                $Verified = $true
            }
        }

        if (-not $Verified) {
            return $Result
        }

        if ($Installation.CleanupState -ne 'COMPLETE') {
            $Result.ReinstallOutcome =
                'REINSTALLED_WITH_CLEANUP_FAILURE'
            return $Result
        }

        $Result.ExitCode = 0
        $Result.ReinstallOutcome = 'REINSTALL_COMPLETED'
    }
    catch {
        $Result.PrimaryError = $_.Exception.Message

        if ($Result.Transaction.RemovalStarted) {
            $Result.ExitCode = 8
            $Result.SystemModified = $null
            $Result.ReinstallOutcome = 'PARTIAL_REINSTALL'

            if (
                $null -ne $Result.Transaction.Removal -and
                $Result.Transaction.Removal.SystemModified -eq $true
            ) {
                $Result.SystemModified = $true
            }
        }
        else {
            $Result.ExitCode = 1
            $Result.ReinstallOutcome = 'REINSTALL_FAILED'
        }
    }
    finally {
        $Names = @(
            'SUCCESS', 'FAILED', 'INVALID_ARGUMENT',
            'NOT_FOUND', 'VALIDATION_FAILED',
            'ACCESS_DENIED', 'CANCELLED',
            'UNSAFE_OPERATION', 'PARTIAL_COMPLETION',
            'REBOOT_REQUIRED'
        )

        $Result.Outcome = $Names[$Result.ExitCode]
    }

    return $Result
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

if (
    [Environment]::OSVersion.Platform -ne
    [PlatformID]::Win32NT
) {
    Write-Host 'ERROR: Windows platform required.'
    exit 1
}

try {
    if (
        ($Uninstall -or $Clean -or $Purge -or $Reinstall) -and
        -not $WhatIfPreference
    ) {
        try {
            $FT105OperationMutex = Enter-FT105OperationMutex `
                -Mutex (New-FT105OperationMutex)
        }
        catch {
            $Result = [ordered]@{
                Operation = 'LOCK'
                Outcome = 'UNSAFE_OPERATION'
                ExitCode = 7
                PrimaryError = $_.Exception.Message
                SystemModified = $false
                LocalFilesModified = $false
            }

            $Result | ConvertTo-Json -Depth 4

            exit 7
        }
    }

    if ($Clean -or $Purge -or $Reinstall) {
        if (
            $Status -or $RemovalPlan -or $Uninstall -or
            ($Clean -and $Purge) -or
            ($Reinstall -and ($Clean -or $Purge))
        ) {
            Write-Host 'ERROR: Conflicting operation switches.'
            exit 2
        }

        if ([string]::IsNullOrWhiteSpace($PackageDirectory)) {
            $Local = [Environment]::GetFolderPath(
                'LocalApplicationData'
            )

            if ([string]::IsNullOrWhiteSpace($Local)) {
                throw 'Local application data path unavailable.'
            }

            $PackageDirectory = Join-Path `
                $Local 'FT105\WindowsDriver\16.4.29.7'
        }

        if ($Reinstall) {
            $Report = Invoke-VerifiedReinstall `
                -Directory $PackageDirectory `
                -Preview ([bool]$WhatIfPreference) `
                -ConfirmAction {
                    param($Description)

                    $PSCmdlet.ShouldProcess(
                        $Description,
                        'Reinstall verified FT105 driver'
                    )
                }

            $Report | ConvertTo-Json -Depth 14

            exit $Report.ExitCode
        }

        if ($Purge) {
            $Report = Invoke-VerifiedPurge `
                -Directory $PackageDirectory `
                -Preview ([bool]$WhatIfPreference) `
                -ConfirmAction {
                    param($Description)

                    $PSCmdlet.ShouldProcess(
                        $Description,
                        'Uninstall FT105 driver and clean local package'
                    )
                }

            $Report | ConvertTo-Json -Depth 14

            exit $Report.ExitCode
        }

        if($QuietPlan -and !$WhatIfPreference){throw "Preview required"}; $Report = Invoke-VerifiedClean `
            -Directory $PackageDirectory `
            -Preview ([bool]$WhatIfPreference) `
            -ConfirmAction {
                param($Path); if($QuietPlan){return $false}

                $PSCmdlet.ShouldProcess(
                    $Path,
                    'Remove verified local FT105 package'
                )
            }

        $Report | ConvertTo-Json -Depth 8

        exit $Report.ExitCode
    }

    if ($Uninstall) {
        if ($Status -or $RemovalPlan) {
            Write-Host 'ERROR: Conflicting operation switches.'
            exit 2
        }

        $Report = Invoke-VerifiedRemoval `
            -Preview ([bool]$WhatIfPreference) `
            -ConfirmAction {
                param($Inf)

                $PSCmdlet.ShouldProcess(
                    $Inf,
                    'Uninstall verified FT105 driver package'
                )
            }

        $Report | ConvertTo-Json -Depth 10

        exit $Report.ExitCode
    }

    if ($RemovalPlan) {
        if ($Status) {
            Write-Host 'ERROR: Conflicting operation switches.'
            exit 2
        }

        $Report = Get-CurrentRemovalPreflight

        $Report | ConvertTo-Json -Depth 8

        exit $Report.ExitCode
    }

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

    exit $ExitCode
}
catch {
    Write-Host "ERROR: $($_.Exception.Message)"
    exit 1
}
}
finally {
    if ($null -ne $FT105OperationMutex) {
        Exit-FT105OperationMutex -Mutex $FT105OperationMutex
    }
}
