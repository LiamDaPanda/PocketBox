# PocketBox: installs the Virtual Display Driver, an invisible screen for Sunshine to stream,
# so that games do not take over the real monitor. Run from an elevated PowerShell.
# Driver: https://github.com/VirtualDrivers/Virtual-Display-Driver (extract the "Driver Only" zip first)
param(
    [Parameter(Mandatory)][string]$DriverFolder,   # holds MttVDD.inf, MttVDD.cat, MttVDD.dll, vdd_settings.xml
    [string]$LogFile = "$env:TEMP\pocketbox-vdd.log"
)
$ErrorActionPreference = 'Stop'
Start-Transcript $LogFile -Force
try {
    foreach ($f in 'MttVDD.cat', 'MttVDD.dll') {
        $sig = Get-AuthenticodeSignature (Join-Path $DriverFolder $f)
        if ($sig.Status -ne 'Valid') { throw "Bad signature on ${f}: $($sig.Status)" }
    }

    # The driver reads its modes from this fixed path. Offer 720p first, which is what the games render.
    $settings = 'C:\VirtualDisplayDriver\vdd_settings.xml'
    $folder = Split-Path $settings
    # Folders made in C:\ let every signed-in user write, and the driver trusts this file. So the
    # folder must be a real folder owned by administrators or the system, and only they may write.
    $trusted = 'S-1-5-32-544', 'S-1-5-18'   # Administrators, SYSTEM
    function Test-Trusted($path) {
        $item = Get-Item -LiteralPath $path -Force
        if ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) { return $false }   # a link could point anywhere
        (Get-Acl -LiteralPath $path).GetOwner([Security.Principal.SecurityIdentifier]).Value -in $trusted
    }
    if ((Test-Path -LiteralPath $folder) -and -not (Test-Trusted $folder)) {
        # Made by someone else, or a link: do not keep anything from it. cmd's rd removes a link, not its target.
        & cmd.exe /c rd /s /q "$folder"
        if (Test-Path -LiteralPath $folder) { throw "Could not replace untrusted folder $folder" }
    }
    if (-not (Test-Path -LiteralPath $folder)) {
        # Protected from inheritance, owner Administrators: admins and system full, users and LocalService read.
        $sd = New-Object Security.AccessControl.DirectorySecurity
        $sd.SetSecurityDescriptorSddlForm('O:BAG:BAD:PAI(A;OICI;FA;;;BA)(A;OICI;FA;;;SY)(A;OICI;0x1200a9;;;BU)(A;OICI;0x1200a9;;;LS)')
        [void][IO.Directory]::CreateDirectory($folder, $sd)
    } else {
        & icacls.exe $folder /setowner '*S-1-5-32-544' /T /C /L | Out-Null
        & icacls.exe $folder /inheritance:r /grant:r '*S-1-5-32-544:(OI)(CI)F' '*S-1-5-18:(OI)(CI)F' '*S-1-5-32-545:(OI)(CI)RX' '*S-1-5-19:(OI)(CI)RX' /T /C /L | Out-Null
    }
    if ((Test-Path -LiteralPath $settings) -and -not (Test-Trusted $settings)) {
        & cmd.exe /c del /f /q "$settings"
    }
    if (-not (Test-Path $settings)) {
        $xml = [xml](Get-Content (Join-Path $DriverFolder 'vdd_settings.xml') -Raw)
        $mode = $xml.vdd_settings.resolutions.resolution[0].Clone()
        $mode.width = '1280'; $mode.height = '720'; $mode.refresh_rate = '60'
        [void]$xml.vdd_settings.resolutions.PrependChild($mode)
        $xml.Save($settings)
    }

    if (-not (Get-PnpDevice -Class Display -ErrorAction SilentlyContinue | Where-Object HardwareID -Contains 'Root\MttVDD')) {
        # Create the root device node the driver attaches to (what "Add legacy hardware" does).
        Add-Type @'
using System; using System.Runtime.InteropServices;
public static class PocketBoxDev {
    [StructLayout(LayoutKind.Sequential)] public struct SP_DEVINFO_DATA { public uint cbSize; public Guid ClassGuid; public uint DevInst; public IntPtr Reserved; }
    [DllImport("setupapi.dll", SetLastError=true)] public static extern IntPtr SetupDiCreateDeviceInfoList(ref Guid classGuid, IntPtr hwnd);
    [DllImport("setupapi.dll", SetLastError=true, CharSet=CharSet.Unicode)] public static extern bool SetupDiCreateDeviceInfoW(IntPtr set, string name, ref Guid classGuid, string desc, IntPtr hwnd, uint flags, ref SP_DEVINFO_DATA data);
    [DllImport("setupapi.dll", SetLastError=true)] public static extern bool SetupDiSetDeviceRegistryPropertyW(IntPtr set, ref SP_DEVINFO_DATA data, uint prop, byte[] buffer, uint size);
    [DllImport("setupapi.dll", SetLastError=true)] public static extern bool SetupDiCallClassInstaller(uint func, IntPtr set, ref SP_DEVINFO_DATA data);
    [DllImport("setupapi.dll")] public static extern bool SetupDiDestroyDeviceInfoList(IntPtr set);
}
'@
        $class = [Guid]'4D36E968-E325-11CE-BFC1-08002BE10318'   # Display
        $set = [PocketBoxDev]::SetupDiCreateDeviceInfoList([ref]$class, [IntPtr]::Zero)
        if ($set -eq [IntPtr]-1) { throw "SetupDiCreateDeviceInfoList failed" }
        try {
            $data = New-Object PocketBoxDev+SP_DEVINFO_DATA
            $data.cbSize = [Runtime.InteropServices.Marshal]::SizeOf($data)
            if (-not [PocketBoxDev]::SetupDiCreateDeviceInfoW($set, 'Display', [ref]$class, 'Virtual Display Driver', [IntPtr]::Zero, 1, [ref]$data)) {
                throw "SetupDiCreateDeviceInfo failed: $([Runtime.InteropServices.Marshal]::GetLastWin32Error())" }
            $id = [Text.Encoding]::Unicode.GetBytes("Root\MttVDD`0`0")
            if (-not [PocketBoxDev]::SetupDiSetDeviceRegistryPropertyW($set, [ref]$data, 1, $id, $id.Length)) {
                throw "Setting the hardware id failed: $([Runtime.InteropServices.Marshal]::GetLastWin32Error())" }
            if (-not [PocketBoxDev]::SetupDiCallClassInstaller(0x19, $set, [ref]$data)) {
                throw "Registering the device failed: $([Runtime.InteropServices.Marshal]::GetLastWin32Error())" }
        } finally { [void][PocketBoxDev]::SetupDiDestroyDeviceInfoList($set) }
    }

    $ErrorActionPreference = 'Continue'
    & pnputil.exe /add-driver (Join-Path $DriverFolder 'MttVDD.inf') /install
    "pnputil exit code $LASTEXITCODE"
    Start-Sleep 5
    Get-PnpDevice -Class Display | Format-Table FriendlyName, Status, InstanceId -AutoSize
    'DONE'
} catch { "FAILED: $_" } finally { Stop-Transcript }
