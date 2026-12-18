# PocketBox: detaches the virtual screen from the desktop, so that the mouse cannot wander onto it.
# Sunshine switches it back on for the length of a stream. No admin rights needed.
# PowerShell turns $null into an empty string for string parameters, hence [NullString]::Value below.
Add-Type @'
using System; using System.Runtime.InteropServices;
public static class PocketBoxDisplay {
    [StructLayout(LayoutKind.Sequential, CharSet=CharSet.Unicode)]
    public struct DEVMODE {
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst=32)] public string dmDeviceName;
        public ushort dmSpecVersion, dmDriverVersion, dmSize, dmDriverExtra; public uint dmFields;
        public int dmPositionX, dmPositionY; public uint dmDisplayOrientation, dmDisplayFixedOutput;
        public short dmColor, dmDuplex, dmYResolution, dmTTOption, dmCollate;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst=32)] public string dmFormName;
        public ushort dmLogPixels; public uint dmBitsPerPel, dmPelsWidth, dmPelsHeight, dmDisplayFlags, dmDisplayFrequency;
        public uint dmICMMethod, dmICMIntent, dmMediaType, dmDitherType, dmReserved1, dmReserved2, dmPanningWidth, dmPanningHeight;
    }
    [StructLayout(LayoutKind.Sequential, CharSet=CharSet.Unicode)]
    public struct DISPLAY_DEVICE {
        public uint cb;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst=32)] public string DeviceName;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst=128)] public string DeviceString;
        public uint StateFlags;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst=128)] public string DeviceID;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst=128)] public string DeviceKey;
    }
    [DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern bool EnumDisplayDevices(string device, uint index, ref DISPLAY_DEVICE info, uint flags);
    [DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern int ChangeDisplaySettingsEx(string device, ref DEVMODE mode, IntPtr hwnd, uint flags, IntPtr param);
    [DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern int ChangeDisplaySettingsEx(string device, IntPtr mode, IntPtr hwnd, uint flags, IntPtr param);
}
'@
$found = $false
for ($i = 0; ; $i++) {
    $adapter = New-Object PocketBoxDisplay+DISPLAY_DEVICE
    $adapter.cb = [Runtime.InteropServices.Marshal]::SizeOf($adapter)
    if (-not [PocketBoxDisplay]::EnumDisplayDevices([NullString]::Value, $i, [ref]$adapter, 0)) { break }
    $attached = ($adapter.StateFlags -band 1) -ne 0
    $primary = ($adapter.StateFlags -band 4) -ne 0
    if ($env:POCKETBOX_LIST) { "$($adapter.DeviceName) [$($adapter.DeviceString)] flags=$($adapter.StateFlags) id=$($adapter.DeviceID)" }
    if ($adapter.DeviceString -notmatch "Virtual Display Driver|MttVDD") { continue }
    $found = $true
    if (-not $attached) { "$($adapter.DeviceName) is already off"; continue }
    if ($primary) { "$($adapter.DeviceName) is the main screen right now (a stream is running?), left alone"; continue }
    $mode = New-Object PocketBoxDisplay+DEVMODE
    $mode.dmSize = [Runtime.InteropServices.Marshal]::SizeOf($mode)
    $mode.dmFields = 0x20 -bor 0x80000 -bor 0x100000   # position, width, height: all zero means "detach"
    $r1 = [PocketBoxDisplay]::ChangeDisplaySettingsEx($adapter.DeviceName, [ref]$mode, [IntPtr]::Zero, 0x1 -bor 0x10000000, [IntPtr]::Zero)  # update registry, no reset
    $r2 = [PocketBoxDisplay]::ChangeDisplaySettingsEx([NullString]::Value, [IntPtr]::Zero, [IntPtr]::Zero, 0, [IntPtr]::Zero)                              # apply
    "$($adapter.DeviceName) switched off (result $r1/$r2)"
}
if (-not $found) { 'No virtual display found' }
