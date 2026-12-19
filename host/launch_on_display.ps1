# PocketBox: starts Xenia with a game on the invisible virtual screen and leaves the real monitor alone.
# Sunshine runs this as the app command. When the stream's app is closed, Sunshine ends this script and Xenia with it.
param([Parameter(Mandatory)][string]$Exe, [Parameter(Mandatory)][string]$Iso)
Add-Type -AssemblyName System.Windows.Forms
Add-Type @'
using System; using System.Runtime.InteropServices;
public static class PocketBoxWin {
    [StructLayout(LayoutKind.Sequential, CharSet=CharSet.Unicode)]
    public struct DISPLAY_DEVICE { public uint cb;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst=32)] public string DeviceName;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst=128)] public string DeviceString;
        public uint StateFlags;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst=128)] public string DeviceID;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst=128)] public string DeviceKey; }
    [DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern bool EnumDisplayDevices(string device, uint index, ref DISPLAY_DEVICE info, uint flags);
    [DllImport("user32.dll")] public static extern bool SetWindowPos(IntPtr h, IntPtr after, int x, int y, int w, int hgt, uint flags);
    [DllImport("user32.dll")] public static extern bool PostMessage(IntPtr h, uint msg, IntPtr w, IntPtr l);
    [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
    [DllImport("user32.dll")] public static extern void keybd_event(byte key, byte scan, uint flags, UIntPtr extra);
    [DllImport("user32.dll")] public static extern bool SetProcessDPIAware();
}
'@
[void][PocketBoxWin]::SetProcessDPIAware()

function Get-VirtualScreen {
    for ($i = 0; ; $i++) {
        $d = New-Object PocketBoxWin+DISPLAY_DEVICE
        $d.cb = [Runtime.InteropServices.Marshal]::SizeOf($d)
        if (-not [PocketBoxWin]::EnumDisplayDevices([NullString]::Value, $i, [ref]$d, 0)) { return $null }
        if ($d.DeviceString -match 'Virtual Display Driver' -and ($d.StateFlags -band 1)) {
            return [Windows.Forms.Screen]::AllScreens | Where-Object DeviceName -eq $d.DeviceName
        }
    }
}

# Sunshine switches the virtual screen on just before it starts the app; give Windows a moment.
$screen = $null
foreach ($try in 1..20) { $screen = Get-VirtualScreen; if ($screen) { break }; Start-Sleep -Milliseconds 250 }

$fullscreen = if ($screen) { 'false' } else { 'true' }   # no virtual screen: behave as before, on the monitor
$game = Start-Process $Exe -ArgumentList "--fullscreen=$fullscreen `"$Iso`"" -WorkingDirectory (Split-Path $Exe) -PassThru
if ($screen) {
    foreach ($try in 1..80) { $game.Refresh(); if ($game.MainWindowHandle -ne [IntPtr]::Zero) { break }; Start-Sleep -Milliseconds 250 }
    $h = $game.MainWindowHandle
    $b = $screen.Bounds
    [void][PocketBoxWin]::SetWindowPos($h, [IntPtr]::Zero, $b.X + 20, $b.Y + 20, 800, 500, 0x0014)   # no z-order change, no activation
    Start-Sleep -Milliseconds 300
    [void][PocketBoxWin]::PostMessage($h, 0x0100, [IntPtr]0x7A, [IntPtr]::Zero)   # F11: Xenia goes fullscreen on the screen it is on
    [void][PocketBoxWin]::PostMessage($h, 0x0101, [IntPtr]0x7A, [IntPtr]::Zero)
    # Xenia only reads the controller while its window is the active one.
    [PocketBoxWin]::keybd_event(0x12, 0, 0, [UIntPtr]::Zero); [void][PocketBoxWin]::SetForegroundWindow($h); [PocketBoxWin]::keybd_event(0x12, 0, 2, [UIntPtr]::Zero)
}
$game.WaitForExit()
