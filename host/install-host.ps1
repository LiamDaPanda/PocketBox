# PocketBox PC host setup: installs Sunshine + ViGEmBus and configures AMD low latency.
# Run from an elevated PowerShell. Pass the paths of the two official installers.
param(
    [Parameter(Mandatory)][string]$SunshineMsi,
    [Parameter(Mandatory)][string]$ViGEmExe,
    # JSON file {"user":"...","password":"..."} for the Sunshine web UI
    [Parameter(Mandatory)][string]$CredentialFile,
    [string]$LogFile = "$env:TEMP\pocketbox-host.log"
)
$ErrorActionPreference = 'Stop'
Start-Transcript $LogFile -Force
try {
    foreach ($f in $SunshineMsi, $ViGEmExe) {
        $sig = Get-AuthenticodeSignature $f
        if ($sig.Status -ne 'Valid') { throw "Bad signature on ${f}: $($sig.Status)" }
    }

    if (-not (Get-Service ViGEmBus -ErrorAction SilentlyContinue)) {
        $p = Start-Process $ViGEmExe -ArgumentList '/exenoui /qn /norestart' -Wait -PassThru
        "ViGEmBus installer exit code $($p.ExitCode)"
        if ($p.ExitCode -notin 0, 3010) { throw 'ViGEmBus install failed' }
    }

    $p = Start-Process msiexec.exe -ArgumentList "/i `"$SunshineMsi`" /qn /norestart /l*v `"$env:TEMP\sunshine-msi.log`"" -Wait -PassThru
    "Sunshine installer exit code $($p.ExitCode)"
    if ($p.ExitCode -notin 0, 3010) { throw 'Sunshine install failed' }

    $root = "$env:ProgramFiles\Sunshine"
    if (-not (Get-NetFirewallRule -DisplayName 'Sunshine' -ErrorAction SilentlyContinue)) {
        & "$root\scripts\add-firewall-rule.bat"
    }

    Stop-Service SunshineService -Force -ErrorAction SilentlyContinue
    New-Item -ItemType Directory -Force "$root\config" | Out-Null
    $conf = "$root\config\sunshine.conf"
    $set = [ordered]@{
        encoder = 'amdvce'; amd_usage = 'ultralowlatency'; amd_rc = 'vbr_latency'
        amd_quality = 'speed'; amd_preanalysis = 'disabled'
        gamepad_driver = 'vigembus'; gamepad = 'x360'
        origin_web_ui_allowed = 'pc'
    }
    $keep = if (Test-Path $conf) { Get-Content $conf | Where-Object { ($_ -split '=')[0].Trim() -notin $set.Keys } }
    $lines = @($keep) + ($set.GetEnumerator() | ForEach-Object { "$($_.Key) = $($_.Value)" })
    [IO.File]::WriteAllLines($conf, [string[]]($lines | Where-Object { $_ }))

    $c = Get-Content $CredentialFile -Raw | ConvertFrom-Json
    Push-Location $root
    $ErrorActionPreference = 'Continue'   # sunshine logs to stderr
    & "$root\sunshine.exe" --creds $c.user $c.password | Out-Null
    Pop-Location
    Set-Service SunshineService -StartupType Automatic
    Start-Service SunshineService
    Get-Service SunshineService, ViGEmBus | Format-Table Name, Status, StartType
    'DONE'
} catch { "FAILED: $_" } finally { Stop-Transcript }
