<#
.SYNOPSIS
    DOBBEX HEX - Windows 10 Optimizer
.DESCRIPTION
    Fast, safe, hardware-aware Windows 10 system optimizer.
    Balances CPU, GPU, RAM, storage, background processes, and network without overclocking
    and without modifying any game files or game executables.
    Run directly via: irm https://dobbexhex.com/win10 | iex
.PARAMETER CLI
    Launch the interactive Console TUI instead of the WPF desktop interface.
.PARAMETER AutoAI
    Run 1-Click Smart Optimize automatically in console mode.
.PARAMETER NoElevation
    Skip automatic Administrator UAC elevation check.
.LINK
    https://dobbexhex.com
#>
[CmdletBinding()]
param(
    [switch]$CLI,
    [switch]$AutoAI,
    [switch]$NoElevation
)

Set-StrictMode -Off
$ErrorActionPreference = 'Continue'

# ==============================================================================
# SECTION 1: CONFIGURATION, BOOTSTRAPPER & CONSOLE WINDOW HELPER
# ==============================================================================

$Script:AppName                      = 'DOBBEX HEX'
$Script:AppTitle                     = 'Windows 10 Optimizer'
$Script:AppVersion                   = '4.0.0'
$Script:AppWebsite                   = 'https://dobbexhex.com'
$Script:RemoteUrl                    = 'https://dobbexhex.com/win10'
$Script:BaseDir                      = Join-Path $env:SystemDrive 'DobbexHex'
$Script:BackupDir                    = Join-Path $Script:BaseDir 'Backups'
$Script:LogDir                       = Join-Path $Script:BaseDir 'Logs'
$Script:SessionStamp                 = (Get-Date -Format 'yyyyMMdd_HHmmss')
$Script:LogFile                      = Join-Path $Script:LogDir ("dobbex_win10_{0}.log" -f $Script:SessionStamp)
$Script:ActiveBackup                 = $null
$Script:SystemProfile                = $null
$Script:AiPlan                       = $null
$Script:ToggleStates                 = $null
$Script:UiLogCallback                = $null
$Script:UiProgCallback               = $null
$Script:SessionRestorePointCreated   = $false
$Script:SessionRestorePointAttempted = $false
$Script:ProgressSuppressed           = $false
$Script:BaselineScore                = $null
$Script:BaselineProcesses            = $null
$Script:BaselineFreeRamMB            = $null

# Core Windows, Networking (Wi-Fi/Ethernet), Audio, Security & Anti-Cheat Protection List.
# These services are permanently protected and can NEVER be disabled by DOBBEX HEX.
$Script:ProtectedServices = @(
    'WlanSvc', 'NlaSvc', 'Netman', 'Dhcp', 'Dnscache', 'nsi', 'WinHttpAutoProxySvc',
    'NetProfm', 'BFE', 'MpsSvc', 'W32Time', 'AudioSrv', 'AudioEndpointBuilder',
    'RpcSs', 'RpcEptMapper', 'DcomLaunch', 'PlugPlay', 'Power', 'ProfSvc',
    'CryptSvc', 'EventLog', 'EventSystem', 'LSM', 'SamSs', 'Schedule',
    'SystemEventsBroker', 'UserManager', 'BrokerInfrastructure', 'CoreMessagingRegistrar',
    'WinDefend', 'WdNisSvc', 'SecurityHealthService', 'Sense',
    'vgc', 'vgk', 'EasyAntiCheat', 'EasyAntiCheat_EOS', 'BEService', 'FACEIT',
    'PnkBstrA', 'PnkBstrB', 'nvlddmkm', 'amdkmdag', 'igfxCUIService2.0.0.0'
)

try {
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
} catch { }

function Test-DobbexAdmin {
    try {
        $id = [Security.Principal.WindowsIdentity]::GetCurrent()
        $pr = New-Object Security.Principal.WindowsPrincipal($id)
        return $pr.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
    } catch {
        return $false
    }
}

function Invoke-DobbexSelfElevate {
    if ($NoElevation -or (Test-DobbexAdmin)) {
        return $true
    }

    Write-Host ''
    Write-Host '  [DOBBEX HEX] Administrator privileges are required to optimize Windows 10.' -ForegroundColor Cyan
    Write-Host '  [DOBBEX HEX] Opening elevated window...' -ForegroundColor Gray

    $psExe = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    if (-not (Test-Path -LiteralPath $psExe)) { $psExe = 'powershell.exe' }

    $flags = New-Object System.Collections.Generic.List[string]
    if ($CLI)    { $flags.Add('-CLI') }
    if ($AutoAI) { $flags.Add('-AutoAI') }
    $flagStr = ($flags -join ' ')

    try {
        if ($PSCommandPath -and (Test-Path -LiteralPath $PSCommandPath)) {
            $argLine = "-NoProfile -ExecutionPolicy Bypass -STA -File `"$PSCommandPath`""
            if ($flagStr) { $argLine = "$argLine $flagStr" }
            Start-Process -FilePath $psExe -Verb RunAs -ArgumentList $argLine | Out-Null
        } else {
            $inner = "[Net.ServicePointManager]::SecurityProtocol=[Net.SecurityProtocolType]::Tls12; & ([scriptblock]::Create((irm '$($Script:RemoteUrl)')))"
            if ($flagStr) { $inner = "$inner $flagStr" }
            $argLine = "-NoProfile -ExecutionPolicy Bypass -STA -Command `"$inner`""
            Start-Process -FilePath $psExe -Verb RunAs -ArgumentList $argLine | Out-Null
        }
        return $false
    } catch {
        Write-Host '  [ERROR] Elevation cancelled. Please run PowerShell as Administrator.' -ForegroundColor Red
        return $false
    }
}

function Set-DobbexConsoleWindowVisibility {
    param([bool]$Visible = $false)
    try {
        if (-not ('DobbexWin32Console' -as [type])) {
            $code = @'
using System;
using System.Runtime.InteropServices;
public static class DobbexWin32Console {
    [DllImport("kernel32.dll")]
    public static extern IntPtr GetConsoleWindow();
    [DllImport("user32.dll")]
    public static extern bool ShowWindow(IntPtr hWnd, int nCmdShow);
}
'@
            Add-Type -TypeDefinition $code -ErrorAction Stop
        }
        $hwnd = [DobbexWin32Console]::GetConsoleWindow()
        if ($hwnd -ne [IntPtr]::Zero) {
            # 0 = SW_HIDE, 5 = SW_SHOW
            [void][DobbexWin32Console]::ShowWindow($hwnd, $(if ($Visible) { 5 } else { 0 }))
        }
    } catch { }
}

function Initialize-DobbexFolders {
    foreach ($dir in @($Script:BaseDir, $Script:BackupDir, $Script:LogDir)) {
        if (-not (Test-Path -LiteralPath $dir)) {
            try { New-Item -Path $dir -ItemType Directory -Force | Out-Null } catch { }
        }
    }
}

function Write-DobbexLog {
    param(
        [Parameter(Mandatory = $true)][string]$Message,
        [ValidateSet('INFO', 'OK', 'WARN', 'ERROR', 'STEP', 'SAFE')][string]$Level = 'INFO'
    )
    $ts = Get-Date -Format 'HH:mm:ss'
    $formatted = "[{0}] [{1}] {2}" -f $ts, $Level, $Message

    try {
        Add-Content -LiteralPath $Script:LogFile -Value $formatted -Encoding ASCII -ErrorAction SilentlyContinue
    } catch { }

    if ($null -ne $Script:UiLogCallback) {
        try { & $Script:UiLogCallback $formatted $Level } catch { }
    } else {
        $color = switch ($Level) {
            'OK'    { 'Green' }
            'WARN'  { 'Yellow' }
            'ERROR' { 'Red' }
            'STEP'  { 'Cyan' }
            'SAFE'  { 'White' }
            default { 'Gray' }
        }
        Write-Host ("  {0}" -f $formatted) -ForegroundColor $color
    }
}

function Set-DobbexProgress {
    param(
        [int]$Percent = 0,
        [string]$Status = '',
        [switch]$Force
    )
    if ($Script:ProgressSuppressed -and -not $Force) { return }
    if ($Percent -lt 0)   { $Percent = 0 }
    if ($Percent -gt 100) { $Percent = 100 }
    if ($null -ne $Script:UiProgCallback) {
        try { & $Script:UiProgCallback $Percent $Status } catch { }
    }
}

function Invoke-DobbexProcess {
    param(
        [Parameter(Mandatory = $true)][string]$FilePath,
        [string]$Arguments = '',
        [int]$TimeoutSeconds = 90
    )
    $result = [PSCustomObject]@{ ExitCode = -1; StdOut = ''; StdErr = ''; TimedOut = $false }
    try {
        $psi = New-Object System.Diagnostics.ProcessStartInfo
        $psi.FileName               = $FilePath
        $psi.Arguments              = $Arguments
        $psi.UseShellExecute        = $false
        $psi.CreateNoWindow         = $true
        $psi.RedirectStandardOutput = $true
        $psi.RedirectStandardError  = $true

        $proc = New-Object System.Diagnostics.Process
        $proc.StartInfo = $psi
        [void]$proc.Start()

        $outTask  = $proc.StandardOutput.ReadToEndAsync()
        $errTask  = $proc.StandardError.ReadToEndAsync()
        if (-not $proc.WaitForExit($TimeoutSeconds * 1000)) {
            try { $proc.Kill() } catch { }
            $result.TimedOut = $true
        } else {
            $result.ExitCode = $proc.ExitCode
            try { $result.StdOut = $outTask.Result } catch { }
            try { $result.StdErr = $errTask.Result } catch { }
        }
        $proc.Dispose()
    } catch {
        $result.StdErr = $_.Exception.Message
    }
    return $result
}

# ==============================================================================
# SECTION 2: BACKUP, AUTOMATIC RESTORE POINT & SAFE SYSTEM PRIMITIVES
# ==============================================================================

function Get-DobbexRegValueSafe {
    param([string]$Path, [string]$Name, $Default = $null)
    try {
        if (Test-Path -LiteralPath $Path) {
            $item = Get-Item -LiteralPath $Path -ErrorAction Stop
            if (@($item.GetValueNames()) -contains $Name) {
                return $item.GetValue($Name)
            }
        }
    } catch { }
    return $Default
}

function Start-DobbexBackupSession {
    param([string]$Label = 'Snapshot')

    if ($null -ne $Script:ActiveBackup) { return $Script:ActiveBackup }

    $activeScheme = ''
    try {
        $g = Get-DobbexRegValueSafe -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\Power\User\PowerSchemes' -Name 'ActivePowerScheme' -Default ''
        if ($g) { $activeScheme = ([string]$g).Trim('{} ') }
    } catch { }

    $Script:ActiveBackup = [PSCustomObject]@{
        Version           = $Script:AppVersion
        CreatedAt         = (Get-Date -Format 'yyyy-MM-dd HH:mm:ss')
        Label             = $Label
        OriginalPowerPlan = $activeScheme
        Registry          = @{}
        Services          = @{}
        HostsModified     = $false
        FilePath          = (Join-Path $Script:BackupDir ("backup_{0}_{1}.json" -f $Script:SessionStamp, ($Label -replace '[^A-Za-z0-9_-]', '')))
    }
    return $Script:ActiveBackup
}

function Save-DobbexBackup {
    if ($null -eq $Script:ActiveBackup) { return }
    try {
        Initialize-DobbexFolders
        $json = $Script:ActiveBackup | ConvertTo-Json -Depth 6
        Set-Content -LiteralPath $Script:ActiveBackup.FilePath -Value $json -Encoding ASCII -Force
    } catch { }
}

function Record-DobbexRegistryBackup {
    param([string]$Path, [string]$Name)
    $bk = Start-DobbexBackupSession
    $id = "{0}||{1}" -f $Path, $Name
    if ($bk.Registry.ContainsKey($id)) { return }

    $exists = $false; $val = $null; $kind = 'None'
    try {
        if (Test-Path -LiteralPath $Path) {
            $item = Get-Item -LiteralPath $Path -ErrorAction Stop
            if (@($item.GetValueNames()) -contains $Name) {
                $exists = $true
                $rawVal = $item.GetValue($Name, $null, [Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames)
                $kind   = $item.GetValueKind($Name).ToString()
                if ($kind -eq 'Binary' -and $null -ne $rawVal) {
                    $val = [Convert]::ToBase64String([byte[]]$rawVal)
                } else {
                    $val = $rawVal
                }
            }
        }
    } catch { }

    $bk.Registry[$id] = [PSCustomObject]@{
        Path = $Path; Name = $Name; Exists = $exists; Kind = $kind; Value = $val
    }
}

function Set-DobbexRegistry {
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [Parameter(Mandatory = $true)][string]$Name,
        [Parameter(Mandatory = $true)]$Value,
        [ValidateSet('DWord', 'QWord', 'String', 'ExpandString', 'Binary')][string]$Type = 'DWord'
    )
    try {
        Record-DobbexRegistryBackup -Path $Path -Name $Name
        if (-not (Test-Path -LiteralPath $Path)) {
            New-Item -Path $Path -Force -ErrorAction Stop | Out-Null
        }
        $writeVal = $Value
        if ($Type -eq 'DWord') {
            $num = [int64]$Value
            if ($num -gt [int32]::MaxValue) {
                $writeVal = [BitConverter]::ToInt32([BitConverter]::GetBytes([uint32]$num), 0)
            } else {
                $writeVal = [int32]$num
            }
        } elseif ($Type -eq 'QWord') {
            $writeVal = [int64]$Value
        } elseif ($Type -eq 'Binary') {
            $writeVal = [byte[]]$Value
        }
        New-ItemProperty -LiteralPath $Path -Name $Name -Value $writeVal -PropertyType $Type -Force -ErrorAction Stop | Out-Null
        return $true
    } catch {
        Write-DobbexLog ("Registry write skipped [{0}\{1}]: {2}" -f $Path, $Name, $_.Exception.Message) 'WARN'
        return $false
    }
}

function Remove-DobbexRegistryValue {
    param([Parameter(Mandatory = $true)][string]$Path, [Parameter(Mandatory = $true)][string]$Name)
    try {
        Record-DobbexRegistryBackup -Path $Path -Name $Name
        if (Test-Path -LiteralPath $Path) {
            Remove-ItemProperty -LiteralPath $Path -Name $Name -Force -ErrorAction SilentlyContinue
        }
        return $true
    } catch { return $false }
}

function Test-DobbexServiceProtected {
    param([string]$ServiceName)
    foreach ($p in $Script:ProtectedServices) {
        if ($ServiceName -ieq $p) { return $true }
    }
    return $false
}

function Set-DobbexService {
    param(
        [Parameter(Mandatory = $true)][string]$Name,
        [Parameter(Mandatory = $true)][ValidateSet('Automatic', 'Manual', 'Disabled')][string]$StartupType,
        [switch]$StopNow,
        [switch]$StartNow
    )
    if ($StartupType -eq 'Disabled' -and (Test-DobbexServiceProtected -ServiceName $Name)) {
        return $false
    }

    $svc = Get-Service -Name $Name -ErrorAction SilentlyContinue
    if ($null -eq $svc) { return $false }

    try {
        $bk = Start-DobbexBackupSession
        if (-not $bk.Services.ContainsKey($Name)) {
            $origStart = Get-DobbexRegValueSafe -Path ("HKLM:\SYSTEM\CurrentControlSet\Services\{0}" -f $Name) -Name 'Start' -Default 3
            $origMode = switch ([int]$origStart) {
                2 { 'Automatic' }
                4 { 'Disabled' }
                default { 'Manual' }
            }
            $bk.Services[$Name] = [PSCustomObject]@{
                Name = $Name; StartMode = $origMode; WasRunning = ($svc.Status -eq 'Running')
            }
        }

        Set-Service -Name $Name -StartupType $StartupType -ErrorAction Stop
        if ($StopNow -and $svc.Status -ne 'Stopped')  { Stop-Service -Name $Name -Force -NoWait -ErrorAction SilentlyContinue }
        if ($StartNow -and $svc.Status -ne 'Running') { Start-Service -Name $Name -ErrorAction SilentlyContinue }
        return $true
    } catch {
        try {
            $svcKey = "HKLM:\SYSTEM\CurrentControlSet\Services\$Name"
            if (Test-Path -LiteralPath $svcKey) {
                $startVal = switch ($StartupType) { 'Automatic' { 2 } 'Manual' { 3 } 'Disabled' { 4 } }
                Set-DobbexRegistry -Path $svcKey -Name 'Start' -Value $startVal -Type DWord | Out-Null
                return $true
            }
        } catch { }
        return $false
    }
}

function Set-DobbexScheduledTaskState {
    param([string]$TaskPath, [string]$TaskName, [bool]$Disable = $true)
    try {
        $task = Get-ScheduledTask -TaskPath $TaskPath -TaskName $TaskName -ErrorAction SilentlyContinue
        if ($null -eq $task) { return $false }
        if ($Disable) {
            if ($task.State -ne 'Disabled') { Disable-ScheduledTask -TaskPath $TaskPath -TaskName $TaskName -ErrorAction SilentlyContinue | Out-Null }
        } else {
            Enable-ScheduledTask -TaskPath $TaskPath -TaskName $TaskName -ErrorAction SilentlyContinue | Out-Null
        }
        return $true
    } catch { return $false }
}

function New-DobbexRestorePoint {
    param([string]$Description = 'DOBBEX_HEX_RestorePoint')

    $safeDesc = ($Description -replace "[^A-Za-z0-9_\- ]", '').Trim()
    if (-not $safeDesc) { $safeDesc = 'DOBBEX_HEX_RestorePoint' }

    Write-DobbexLog ("Creating automatic Windows System Restore Point ({0})..." -f $safeDesc) 'STEP'
    $Script:SessionRestorePointAttempted = $true

    try {
        $srKey = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\SystemRestore'
        if (Test-Path -LiteralPath $srKey) {
            New-ItemProperty -LiteralPath $srKey -Name 'SystemRestorePointCreationFrequency' -Value 0 -PropertyType DWord -Force -ErrorAction SilentlyContinue | Out-Null
        }
        foreach ($vssName in @('VSS', 'swprv')) {
            $vs = Get-Service -Name $vssName -ErrorAction SilentlyContinue
            if ($null -ne $vs -and $vs.StartType -eq 'Disabled') {
                Set-Service -Name $vssName -StartupType Manual -ErrorAction SilentlyContinue
            }
        }
        Enable-ComputerRestore -Drive ($env:SystemDrive + '\') -ErrorAction SilentlyContinue

        $psExe = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
        if (-not (Test-Path -LiteralPath $psExe)) { $psExe = 'powershell.exe' }
        $cmd = "Checkpoint-Computer -Description '$safeDesc' -RestorePointType 'MODIFY_SETTINGS' -ErrorAction Stop"
        $res = Invoke-DobbexProcess -FilePath $psExe -Arguments ("-NoProfile -ExecutionPolicy Bypass -Command `"{0}`"" -f $cmd) -TimeoutSeconds 75

        if ($res.ExitCode -eq 0) {
            $Script:SessionRestorePointCreated = $true
            Write-DobbexLog ("System Restore Point '{0}' saved successfully." -f $safeDesc) 'OK'
            return $true
        } else {
            Write-DobbexLog ("Restore Point notice (continuing with JSON backup): {0}" -f ($res.StdErr.Trim())) 'WARN'
            return $false
        }
    } catch {
        Write-DobbexLog ("Restore Point notice: {0}" -f $_.Exception.Message) 'WARN'
        return $false
    }
}

function Invoke-DobbexEnsureRestorePoint {
    param([string]$Description = 'DOBBEX_HEX_AutoSafety', [switch]$Force)
    if ($Force -or (-not $Script:SessionRestorePointAttempted -and -not $Script:SessionRestorePointCreated)) {
        return (New-DobbexRestorePoint -Description $Description)
    }
    return $Script:SessionRestorePointCreated
}

function Get-DobbexBackupsList {
    if (-not (Test-Path -LiteralPath $Script:BackupDir)) { return @() }
    return @(Get-ChildItem -LiteralPath $Script:BackupDir -Filter 'backup_*.json' -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending)
}

function Restore-DobbexFromBackup {
    param([string]$BackupPath = '')
    if (-not $BackupPath) {
        $list = @(Get-DobbexBackupsList)
        if ($list.Count -eq 0) {
            Write-DobbexLog 'No DOBBEX HEX backup snapshot found yet.' 'WARN'
            return $false
        }
        $BackupPath = $list[0].FullName
    }

    Write-DobbexLog ("Restoring system settings from: {0}" -f (Split-Path $BackupPath -Leaf)) 'STEP'
    Set-DobbexProgress -Percent 15 -Status 'Loading backup snapshot...' -Force

    try {
        $data = (Get-Content -LiteralPath $BackupPath -Raw -Encoding ASCII -ErrorAction Stop) | ConvertFrom-Json -ErrorAction Stop

        if ($null -ne $data.Registry) {
            $props = @($data.Registry.PSObject.Properties)
            $tot = [Math]::Max(1, $props.Count)
            $i = 0
            foreach ($prop in $props) {
                $i++
                $e = $prop.Value
                try {
                    if ($e.Exists -eq $true) {
                        if (-not (Test-Path -LiteralPath $e.Path)) { New-Item -Path $e.Path -Force -ErrorAction SilentlyContinue | Out-Null }
                        $w = if ($e.Kind -eq 'Binary' -and $null -ne $e.Value) { [Convert]::FromBase64String([string]$e.Value) } else { $e.Value }
                        New-ItemProperty -LiteralPath $e.Path -Name $e.Name -Value $w -PropertyType $e.Kind -Force -ErrorAction SilentlyContinue | Out-Null
                    } else {
                        if (Test-Path -LiteralPath $e.Path) { Remove-ItemProperty -LiteralPath $e.Path -Name $e.Name -Force -ErrorAction SilentlyContinue }
                    }
                } catch { }
                if (($i % 12) -eq 0) { Set-DobbexProgress -Percent (15 + [int](($i / $tot) * 45)) -Status 'Restoring registry settings...' -Force }
            }
            Write-DobbexLog ("Restored {0} registry values." -f $props.Count) 'OK'
        }

        Set-DobbexProgress -Percent 70 -Status 'Restoring services & power plan...' -Force
        if ($null -ne $data.Services) {
            foreach ($prop in @($data.Services.PSObject.Properties)) {
                $s = $prop.Value
                try {
                    $mode = [string]$s.StartMode
                    if ($mode -notin @('Automatic', 'Manual', 'Disabled')) { $mode = 'Manual' }
                    Set-Service -Name $s.Name -StartupType $mode -ErrorAction SilentlyContinue
                    if ($s.WasRunning -eq $true) { Start-Service -Name $s.Name -ErrorAction SilentlyContinue }
                } catch { }
            }
        }

        if ($data.OriginalPowerPlan) {
            Invoke-DobbexProcess -FilePath 'powercfg.exe' -Arguments ("/setactive {0}" -f $data.OriginalPowerPlan) -TimeoutSeconds 10 | Out-Null
        }

        Remove-DobbexTelemetryHosts -Silent | Out-Null
        Invoke-DobbexProcess -FilePath 'bcdedit.exe' -Arguments '/deletevalue disabledynamictick' -TimeoutSeconds 10 | Out-Null
        $Script:ActiveBackup = $null

        Set-DobbexProgress -Percent 100 -Status 'Backup restored cleanly.' -Force
        Write-DobbexLog 'Backup restored cleanly. Restart your PC to finish applying.' 'OK'
        return $true
    } catch {
        Write-DobbexLog ("Restore failed: {0}" -f $_.Exception.Message) 'ERROR'
        return $false
    }
}

# ==============================================================================
# SECTION 3: INSTANT (<100ms) PURE REGISTRY + .NET HARDWARE SCANNER
# ==============================================================================

function Resolve-DobbexCpuDetails {
    param(
        [string]$RawName = 'Unknown Processor',
        [string]$Manufacturer = '',
        [int]$Threads = 4,
        [int]$MaxClockMhz = 0
    )

    $clean = ($RawName -replace '\(R\)|\(TM\)|CPU|Processor|with Radeon.*|w/ Radeon.*', '' -replace '\s+', ' ').Trim()
    $vendor = 'Other'
    if ($RawName -match 'Intel' -or $Manufacturer -match 'GenuineIntel') { $vendor = 'Intel' }
    elseif ($RawName -match 'AMD|Ryzen|Athlon|Threadripper|EPYC' -or $Manufacturer -match 'AuthenticAMD') { $vendor = 'AMD' }

    $family = 'Standard'; $generation = 0; $genLabel = 'Standard CPU'; $skuSuffix = ''
    $isHybrid = $false; $isX3D = $false; $isMobileSku = $false; $tier = 'Mid'

    if ($vendor -eq 'Intel') {
        if ($clean -match 'Core\s*Ultra\s*(\d)\s*(\d)(\d{2})([A-Za-z]*)') {
            $family = "Core Ultra $($Matches[1])"; $seriesNum = [int]$Matches[2]
            $generation = 14 + $seriesNum; $genLabel = "Core Ultra Series $seriesNum"
            $skuSuffix = $Matches[4].ToUpper(); $isHybrid = $true
        } elseif ($clean -match '(i[3579])[\s-]+(\d{4,5})([A-Za-z0-9]*)') {
            $family = "Core $($Matches[1].ToLower())"; $modelNum = $Matches[2]; $skuSuffix = $Matches[3].ToUpper()
            $generation = if ($modelNum.Length -eq 5) { [int]$modelNum.Substring(0, 2) } else { [int]$modelNum.Substring(0, 1) }
            $genLabel = "Gen $generation"
            if ($generation -ge 12) {
                $isNonHybrid = ($modelNum -match '^(121|123|131|141|124|125)\d{2}$') -or ($modelNum -eq '12600' -and $skuSuffix -notmatch 'K')
                if (-not $isNonHybrid) { $isHybrid = $true }
            }
        } elseif ($clean -match '(i[3579])[\s-]+(\d{3})([A-Za-z]*)') {
            $family = "Core $($Matches[1].ToLower())"; $generation = 1; $genLabel = '1st Gen'; $skuSuffix = $Matches[3].ToUpper()
        } elseif ($clean -match 'Xeon') {
            $family = 'Xeon'; $genLabel = 'Workstation'
        } elseif ($clean -match 'Pentium') {
            $family = 'Pentium'; $genLabel = 'Entry Intel'
        } elseif ($clean -match 'Celeron|Atom|N\d{2,3}') {
            $family = 'Celeron / N-Series'; $genLabel = 'Low Power'
        }
        if ($skuSuffix -match '(U|Y|P|H|HK|HX|G\d|M|MQ|HQ)') { $isMobileSku = $true }
    } elseif ($vendor -eq 'AMD') {
        if ($clean -match 'Ryzen\s+AI\s*(\d)\s*(?:HX|HS|H|U|MAX\+?)?\s*(\d{3})([A-Za-z]*)') {
            $family = "Ryzen AI $($Matches[1])"; $generation = 9; $genLabel = 'Zen 5 AI'
            $skuSuffix = $Matches[3].ToUpper(); $isMobileSku = $true
        } elseif ($clean -match 'Ryzen\s*(\d)\s*(\d)(\d{3})([A-Za-z0-9]*)') {
            $family = "Ryzen $($Matches[1])"; $seriesNum = [int]$Matches[2]; $skuSuffix = $Matches[4].ToUpper(); $generation = $seriesNum
            $genLabel = switch ($seriesNum) {
                1 { '1000 Series (Zen 1)' } 2 { '2000 Series (Zen+)' } 3 { '3000 Series (Zen 2)' }
                4 { '4000 Series (Zen 2)' } 5 { '5000 Series (Zen 3)' } 6 { '6000 Series (Zen 3+)' }
                7 { '7000 Series (Zen 4)' } 8 { '8000 Series (Zen 4)' } 9 { '9000 Series (Zen 5)' }
                default { "${seriesNum}000 Series" }
            }
            if ($skuSuffix -match 'X3D' -or $clean -match 'X3D') { $isX3D = $true }
            if ($skuSuffix -match '(U|H|HS|HX)') { $isMobileSku = $true }
        } elseif ($clean -match 'Threadripper') {
            $family = 'Threadripper'; $genLabel = 'Workstation'
        } elseif ($clean -match 'FX[\s-]*\d') {
            $family = 'AMD FX'; $genLabel = 'Legacy AMD'
        } elseif ($clean -match 'Athlon|A\d+-\d') {
            $family = 'Athlon / A-Series'; $genLabel = 'Entry AMD'
        }
    }

    if ($isX3D -or ($Threads -ge 16 -and ($generation -ge 10 -or ($vendor -eq 'AMD' -and $generation -ge 5)))) { $tier = 'Enthusiast' }
    elseif ($Threads -ge 12 -and ($generation -ge 8 -or ($vendor -eq 'AMD' -and $generation -ge 3))) { $tier = 'High' }
    elseif ($Threads -ge 4 -and $family -notmatch 'Celeron|Pentium|Athlon|FX') { $tier = 'Mid' }
    else { $tier = 'Low' }

    return [PSCustomObject]@{
        RawName = $RawName; DisplayName = $clean; Vendor = $vendor; Family = $family
        Generation = $generation; GenLabel = $genLabel; SkuSuffix = $skuSuffix
        Threads = $Threads; MaxClockMhz = $MaxClockMhz
        IsHybrid = $isHybrid; IsX3D = $isX3D; IsMobileSku = $isMobileSku; Tier = $tier
    }
}

function Get-DobbexGpuDetailsFast {
    # Pure Registry GPU scanner (<5ms, zero WMI stall!)
    $gpus = New-Object System.Collections.Generic.List[object]
    $classRoot = 'HKLM:\SYSTEM\CurrentControlSet\Control\Class\{4d36e968-e325-11ce-bfc1-08002be10318}'
    $seenNames = New-Object System.Collections.Generic.HashSet[string]

    try {
        if (Test-Path -LiteralPath $classRoot) {
            $classKeys = @(Get-ChildItem -LiteralPath $classRoot -ErrorAction SilentlyContinue | Where-Object { $_.PSChildName -match '^\d{4}$' })
            foreach ($ck in $classKeys) {
                $props = Get-ItemProperty -LiteralPath $ck.PSPath -ErrorAction SilentlyContinue
                if ($null -eq $props) { continue }
                $name = [string]$props.DriverDesc
                if ([string]::IsNullOrWhiteSpace($name)) { continue }
                if ($name -match 'Microsoft Basic Display|Parsec|Citrix|Virtual|RDPDD|Mirror|TeamViewer|AnyDesk|Indirect Display') { continue }
                if (-not $seenNames.Add($name.ToLower())) { continue }

                $vendor = 'Other'
                if ($name -match 'NVIDIA|GeForce|Quadro|RTX|GTX|GT\s?\d') { $vendor = 'NVIDIA' }
                elseif ($name -match 'AMD|Radeon|RX\s?\d|Vega|FirePro')  { $vendor = 'AMD' }
                elseif ($name -match 'Intel|UHD|Iris|HD Graphics|Arc')   { $vendor = 'Intel' }

                $isIntegrated = $false
                if ($vendor -eq 'Intel' -and $name -notmatch 'Arc\s*A\d|Arc\s*B\d') { $isIntegrated = $true }
                if ($vendor -eq 'AMD' -and $name -match 'Radeon\(TM\) Graphics|Radeon Graphics$|Vega\s*(3|6|7|8|10|11)|R[2-7]\s*Graphics') { $isIntegrated = $true }

                $vramBytes = [int64]0
                if ($null -ne $props.'HardwareInformation.qwMemorySize') {
                    $vramBytes = [int64]$props.'HardwareInformation.qwMemorySize'
                } elseif ($null -ne $props.'HardwareInformation.MemorySize') {
                    $rawM = $props.'HardwareInformation.MemorySize'
                    if ($rawM -is [byte[]] -and $rawM.Length -ge 4) { $vramBytes = [int64][BitConverter]::ToUInt32($rawM, 0) }
                    else { $vramBytes = [int64]$rawM }
                }
                $vramMB = [int][Math]::Round([double]$vramBytes / 1MB)
                $vramGB = [Math]::Round([double]$vramBytes / 1GB, 1)

                # Fast PCIe MSI lookup via MatchingDeviceId
                $matchId    = ([string]$props.MatchingDeviceId).ToUpper()
                $msiRegPath = ''
                $msiEnabled = $false
                $supportsMsi = $false
                if ($matchId -match '^PCI\\(VEN_[0-9A-F]+&DEV_[0-9A-F]+)') {
                    $pciPrefix = $Matches[1]
                    $pciRoot = 'HKLM:\SYSTEM\CurrentControlSet\Enum\PCI'
                    try {
                        $devKey = Get-ChildItem -LiteralPath $pciRoot -ErrorAction SilentlyContinue | Where-Object { $_.PSChildName.ToUpper().StartsWith($pciPrefix) } | Select-Object -First 1
                        if ($null -ne $devKey) {
                            $instKey = Get-ChildItem -LiteralPath $devKey.PSPath -ErrorAction SilentlyContinue | Select-Object -First 1
                            if ($null -ne $instKey) {
                                $msiRegPath = Join-Path $instKey.PSPath 'Device Parameters\Interrupt Management\MessageSignaledInterruptProperties'
                                $supportsMsi = $true
                                $msiVal = Get-DobbexRegValueSafe -Path $msiRegPath -Name 'MSISupported' -Default 0
                                if ($msiVal -eq 1) { $msiEnabled = $true }
                            }
                        }
                    } catch { }
                }

                $supportsHags = $false
                if ($vendor -eq 'NVIDIA' -and $name -match 'RTX|GTX\s*(10|16)\d{2}') { $supportsHags = $true }
                if ($vendor -eq 'AMD' -and $name -match 'RX\s*(5|6|7|9)\d{3}')       { $supportsHags = $true }
                if ($vendor -eq 'Intel' -and $name -match 'Arc')                     { $supportsHags = $true }

                $gpus.Add([PSCustomObject]@{
                    Name = $name; Vendor = $vendor; IsIntegrated = $isIntegrated
                    VramMB = $vramMB; VramGB = $vramGB; DriverVersion = [string]$props.DriverVersion
                    ClassRegPath = $ck.PSPath; MsiRegPath = $msiRegPath
                    SupportsMsi = $supportsMsi; MsiEnabled = $msiEnabled; SupportsHags = $supportsHags
                })
            }
        }
    } catch { }

    if ($gpus.Count -eq 0) {
        $gpus.Add([PSCustomObject]@{
            Name = 'Standard Graphics Adapter'; Vendor = 'Other'; IsIntegrated = $true
            VramMB = 0; VramGB = 0; DriverVersion = ''; ClassRegPath = ''; MsiRegPath = ''
            SupportsMsi = $false; MsiEnabled = $false; SupportsHags = $false
        })
    }
    return @($gpus)
}

function Get-DobbexSystemProfile {
    # 100% Pure Registry + .NET Instant Hardware Scanner (~35-80ms total, ZERO WMI hangs!)
    $sw = [System.Diagnostics.Stopwatch]::StartNew()

    # 1. Windows 10 Version & Build
    $osCaption = 'Windows 10'
    $osBuild   = [System.Environment]::OSVersion.Version.Build
    $osDisplay = ''
    try {
        $cv = Get-ItemProperty -LiteralPath 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion' -ErrorAction SilentlyContinue
        if ($null -ne $cv) {
            if ($cv.ProductName)        { $osCaption = [string]$cv.ProductName }
            if ($cv.DisplayVersion)     { $osDisplay = [string]$cv.DisplayVersion }
            elseif ($cv.ReleaseId)      { $osDisplay = [string]$cv.ReleaseId }
            if ($cv.CurrentBuildNumber) { $osBuild   = [int]$cv.CurrentBuildNumber }
        }
    } catch { }
    $isWin11 = ($osBuild -ge 22000)

    # 2. CPU Info (Instant Registry)
    $rawCpuName = 'Windows Processor'; $cpuManuf = ''; $cpuClock = 0
    $cpuThreads = [int][Environment]::ProcessorCount
    try {
        $cpuReg = Get-ItemProperty -LiteralPath 'HKLM:\HARDWARE\DESCRIPTION\System\CentralProcessor\0' -ErrorAction SilentlyContinue
        if ($null -ne $cpuReg) {
            if ($cpuReg.ProcessorNameString) { $rawCpuName = [string]$cpuReg.ProcessorNameString }
            if ($cpuReg.VendorIdentifier)    { $cpuManuf   = [string]$cpuReg.VendorIdentifier }
            if ($cpuReg.'~MHz')              { $cpuClock   = [int]$cpuReg.'~MHz' }
        }
    } catch { }
    $cpu = Resolve-DobbexCpuDetails -RawName $rawCpuName -Manufacturer $cpuManuf -Threads $cpuThreads -MaxClockMhz $cpuClock

    # 3. Desktop vs Laptop Detection (Instant .NET SystemInformation - <2ms, zero WMI!)
    $isLaptop = $cpu.IsMobileSku
    if (-not $isLaptop) {
        try {
            Add-Type -AssemblyName System.Windows.Forms -ErrorAction Stop
            $batStatus = [System.Windows.Forms.SystemInformation]::PowerStatus.BatteryChargeStatus
            if (($batStatus -band [System.Windows.Forms.BatteryChargeStatus]::NoSystemBattery) -eq 0) {
                $isLaptop = $true
            }
        } catch { }
    }

    # 4. GPU Info (Instant Registry)
    $allGpus = @(Get-DobbexGpuDetailsFast)
    $primaryGpu = $allGpus | Where-Object { -not $_.IsIntegrated } | Sort-Object VramMB -Descending | Select-Object -First 1
    if ($null -eq $primaryGpu) { $primaryGpu = $allGpus | Sort-Object VramMB -Descending | Select-Object -First 1 }
    $isHybridGpu = ($allGpus.Count -gt 1) -and (@($allGpus | Where-Object { -not $_.IsIntegrated }).Count -gt 0)

    # 5. RAM Info (Instant .NET ComputerInfo - <4ms!)
    $ramBytes = [int64]8GB; $ramFreeMB = 2048; $ramUsedPct = 50
    try {
        Add-Type -AssemblyName Microsoft.VisualBasic -ErrorAction Stop
        $ci = New-Object Microsoft.VisualBasic.Devices.ComputerInfo
        if ($ci.TotalPhysicalMemory -gt 0) {
            $ramBytes   = [int64]$ci.TotalPhysicalMemory
            $ramFreeMB  = [int][Math]::Round([double]$ci.AvailablePhysicalMemory / 1MB)
            $usedBytes  = [double]($ci.TotalPhysicalMemory - $ci.AvailablePhysicalMemory)
            $ramUsedPct = [int][Math]::Min([double]100, [Math]::Max([double]0, [Math]::Round(($usedBytes / [double]$ci.TotalPhysicalMemory) * 100.0)))
        }
    } catch { }

    $ramTotalGB = [Math]::Round([double]$ramBytes / 1GB, 1)
    $ramTotalMB = [int][Math]::Round([double]$ramBytes / 1MB)
    $ramTotalKB = [int][Math]::Min([double][int]::MaxValue, [Math]::Round([double]$ramBytes / 1KB))
    $ramTier = if ($ramTotalGB -le 5) { 'LowRAM' } elseif ($ramTotalGB -le 9) { 'Standard8GB' } elseif ($ramTotalGB -le 18) { 'Gaming16GB' } else { 'High32GBPlus' }

    $memCompression = $false
    try {
        if ($null -ne (Get-Process -Name 'MemCompression' -ErrorAction SilentlyContinue)) { $memCompression = $true }
    } catch { }

    # 6. Storage Info (Instant .NET DriveInfo + Registry NVMe/SSD detection - <3ms!)
    $diskType = 'SSD'; $diskFreeGB = 0; $diskTotalGB = 0; $diskUsedPct = 0; $diskModel = 'System Drive'
    try {
        $di = New-Object System.IO.DriveInfo($env:SystemDrive)
        if ($di.IsReady -and $di.TotalSize -gt 0) {
            $diskTotalGB = [Math]::Round([double]$di.TotalSize / 1GB, 0)
            $diskFreeGB  = [Math]::Round([double]$di.AvailableFreeSpace / 1GB, 1)
            $diskUsedPct = [int][Math]::Min([double]100, [Math]::Max([double]0, [Math]::Round((([double]($di.TotalSize - $di.AvailableFreeSpace)) / [double]$di.TotalSize) * 100.0)))
        }
    } catch { }
    try {
        $nvmeCount = Get-DobbexRegValueSafe -Path 'HKLM:\SYSTEM\CurrentControlSet\Services\stornvme\Enum' -Name 'Count' -Default 0
        $disk0 = [string](Get-DobbexRegValueSafe -Path 'HKLM:\SYSTEM\CurrentControlSet\Services\disk\Enum' -Name '0' -Default '')
        if ($disk0 -match 'NVME' -or [int]$nvmeCount -gt 0) {
            $diskType = 'NVMe SSD'
        } elseif ($disk0 -match 'SSD|SOLID|KINGSTON|SAMSUNG|CRUCIAL|WD_BLACK|SANDISK|EVO|PRO|MX500|BX500|A400') {
            $diskType = 'SATA SSD'
        } elseif ($disk0 -match 'ST\d{4}|WDC_WD\d+EZ|TOSHIBA_DT|TOSHIBA_MQ|HGST|HITACHI') {
            $diskType = 'HDD'
        }
        if ($disk0 -match 'PROD_([^&\\]+)') {
            $diskModel = ($Matches[1] -replace '_', ' ').Trim()
        }
    } catch { }
    $isSsd = ($diskType -ne 'HDD')

    # 7. Network Info (Instant .NET NetworkInterface - <3ms!)
    $netType = 'Offline'; $netName = 'None'; $netSpeed = ''
    try {
        $nics = @([System.Net.NetworkInformation.NetworkInterface]::GetAllNetworkInterfaces() | Where-Object {
            $_.OperationalStatus -eq [System.Net.NetworkInformation.OperationalStatus]::Up -and
            $_.NetworkInterfaceType -ne [System.Net.NetworkInformation.NetworkInterfaceType]::Loopback -and
            $_.NetworkInterfaceType -ne [System.Net.NetworkInformation.NetworkInterfaceType]::Tunnel -and
            $_.Description -notmatch 'Virtual|Hyper-V|VMware|VirtualBox|TAP-|Loopback|Pseudo'
        })
        if ($nics.Count -eq 0) {
            $nics = @([System.Net.NetworkInformation.NetworkInterface]::GetAllNetworkInterfaces() | Where-Object {
                $_.OperationalStatus -eq [System.Net.NetworkInformation.OperationalStatus]::Up -and
                $_.NetworkInterfaceType -ne [System.Net.NetworkInformation.NetworkInterfaceType]::Loopback
            })
        }
        if ($nics.Count -gt 0) {
            $ni = $nics[0]
            $netName = $ni.Name
            $isWifi = ($ni.NetworkInterfaceType -eq [System.Net.NetworkInformation.NetworkInterfaceType]::Wireless80211) -or ($ni.Name -match 'Wi-?Fi|Wireless|WLAN')
            $netType = if ($isWifi) { 'Wi-Fi' } else { 'Ethernet' }
            if ($ni.Speed -ge 1000000000) { $netSpeed = ("{0} Gbps" -f [Math]::Round([double]$ni.Speed / 1000000000.0, 1)) }
            elseif ($ni.Speed -gt 0)      { $netSpeed = ("{0} Mbps" -f [Math]::Round([double]$ni.Speed / 1000000.0, 0)) }
        }
    } catch { }

    # 8. Live Bottleneck & System State Checks (Pure Registry + Process/Service - <15ms!)
    $activePlanName = 'Balanced'; $activePlanGuid = ''
    $actGuid = Get-DobbexRegValueSafe -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\Power\User\PowerSchemes' -Name 'ActivePowerScheme' -Default ''
    if ($actGuid) {
        $activePlanGuid = ([string]$actGuid).Trim('{} ')
        $activePlanName = switch ($activePlanGuid.ToLower()) {
            '381b4222-f694-41f0-9685-ff5bb260df2e' { 'Balanced' }
            '8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c' { 'High Performance' }
            'a1841308-3541-4fab-bc81-f71556f20b4a' { 'Power Saver' }
            'e9a42b02-d5df-448d-aa00-03f14749eb61' { 'Ultimate Performance' }
            default {
                $fn = Get-DobbexRegValueSafe -Path ("HKLM:\SYSTEM\CurrentControlSet\Control\Power\User\PowerSchemes\{0}" -f $activePlanGuid) -Name 'FriendlyName' -Default ''
                if ($fn -and $fn -notmatch '^@') { [string]$fn } else { 'Custom Performance' }
            }
        }
    }

    $gameDvrOn             = ((Get-DobbexRegValueSafe -Path 'HKCU:\System\GameConfigStore' -Name 'GameDVR_Enabled' -Default 1) -ne 0)
    $gameModeOn            = ((Get-DobbexRegValueSafe -Path 'HKCU:\Software\Microsoft\GameBar' -Name 'AutoGameModeEnabled' -Default 0) -eq 1)
    $hagsOn                = ((Get-DobbexRegValueSafe -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\GraphicsDrivers' -Name 'HwSchMode' -Default 1) -eq 2)
    $bgAppsEnabled         = ((Get-DobbexRegValueSafe -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\BackgroundAccessApplications' -Name 'GlobalUserDisabled' -Default 0) -ne 1)
    $ntVal                 = Get-DobbexRegValueSafe -Path 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile' -Name 'NetworkThrottlingIndex' -Default 10
    $netThrottlingDisabled = ($ntVal -eq -1 -or $ntVal -eq 4294967295)
    $prVal                 = Get-DobbexRegValueSafe -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\PriorityControl' -Name 'Win32PrioritySeparation' -Default 2
    $priorityOpt           = ($prVal -in @(38, 42, 26))

    $dtSvc            = Get-Service -Name 'DiagTrack' -ErrorAction SilentlyContinue
    $telemetryRunning = ($null -ne $dtSvc -and $dtSvc.Status -eq 'Running')
    $smSvc            = Get-Service -Name 'SysMain' -ErrorAction SilentlyContinue
    $sysMainRunning   = ($null -ne $smSvc -and $smSvc.Status -eq 'Running')

    $processCount = 0
    try { $processCount = @(Get-Process -ErrorAction SilentlyContinue).Count } catch { }

    $sw.Stop()
    $profile = [PSCustomObject]@{
        OsCaption = $osCaption; OsDisplayVersion = $osDisplay; OsBuild = $osBuild; IsWin11 = $isWin11
        Cpu = $cpu; IsLaptop = $isLaptop; FormFactor = if ($isLaptop) { 'Laptop' } else { 'Desktop' }
        Gpus = $allGpus; PrimaryGpu = $primaryGpu; IsHybridGpu = $isHybridGpu
        RamTotalGB = $ramTotalGB; RamTotalMB = $ramTotalMB; RamTotalKB = $ramTotalKB; RamFreeMB = $ramFreeMB; RamUsedPct = $ramUsedPct; RamTier = $ramTier; MemoryCompression = $memCompression
        DiskType = $diskType; DiskModel = $diskModel; DiskFreeGB = $diskFreeGB; DiskTotalGB = $diskTotalGB; DiskUsedPct = $diskUsedPct; IsSsd = $isSsd
        NetworkType = $netType; NetworkName = $netName; NetworkSpeed = $netSpeed
        ActivePowerPlanName = $activePlanName; ActivePowerPlanGuid = $activePlanGuid
        GameDvrEnabled = $gameDvrOn; GameModeEnabled = $gameModeOn; HagsEnabled = $hagsOn
        BgAppsEnabled = $bgAppsEnabled; TelemetryRunning = $telemetryRunning; SysMainRunning = $sysMainRunning
        NetThrottlingDisabled = $netThrottlingDisabled; CpuPriorityOptimized = $priorityOpt
        ProcessCount = $processCount; ScanMs = [int]$sw.ElapsedMilliseconds
    }

    $Script:SystemProfile = $profile
    return $profile
}

# ==============================================================================
# SECTION 4: SMART SYSTEM ANALYSIS & VISUAL CHECKUP ENGINE
# ==============================================================================

function Invoke-DobbexAiAnalysis {
    param([Parameter(Mandatory = $true)]$Profile)

    $score = 100
    $checks = New-Object System.Collections.Generic.List[object]

    $powerOk = ($Profile.ActivePowerPlanName -match 'DOBBEX|Ultimate|High Performance')
    if (-not $powerOk) { $score -= 15 }
    $checks.Add([PSCustomObject]@{
        Title  = 'Power Plan Speed'
        Ok     = $powerOk
        Status = if ($powerOk) { $Profile.ActivePowerPlanName } else { "$($Profile.ActivePowerPlanName) (Slow)" }
        Hint   = if ($powerOk) { 'CPU boosts cleanly without power-saving delay.' } else { 'Switch to DOBBEX Performance Plan for faster response.' }
    })

    $dvrOk = (-not $Profile.GameDvrEnabled) -and $Profile.GameModeEnabled
    if ($Profile.GameDvrEnabled) { $score -= 15 }
    if (-not $Profile.GameModeEnabled) { $score -= 6 }
    $checks.Add([PSCustomObject]@{
        Title  = 'Game Mode & Capture'
        Ok     = $dvrOk
        Status = if ($dvrOk) { 'Optimized' } elseif ($Profile.GameDvrEnabled) { 'Recording ON' } else { 'Game Mode OFF' }
        Hint   = if ($dvrOk) { 'Background capture is off and Game Mode is active.' } else { 'Background capture wastes FPS even when not recording.' }
    })

    $bgOk = (-not $Profile.BgAppsEnabled) -and ($Profile.ProcessCount -lt 135)
    if ($Profile.BgAppsEnabled) { $score -= 11 }
    if ($Profile.ProcessCount -ge 150) { $score -= 6 }
    $checks.Add([PSCustomObject]@{
        Title  = 'Background Apps'
        Ok     = $bgOk
        Status = if ($bgOk) { "$($Profile.ProcessCount) Procs (Clean)" } else { "$($Profile.ProcessCount) Procs (Heavy)" }
        Hint   = if ($bgOk) { 'Background Store apps are paused to save CPU & RAM.' } else { 'Idle background apps are using CPU and memory.' }
    })

    $telOk = (-not $Profile.TelemetryRunning) -and ((-not $Profile.IsSsd) -or (-not $Profile.SysMainRunning))
    if ($Profile.TelemetryRunning) { $score -= 10 }
    if ($Profile.IsSsd -and $Profile.SysMainRunning) { $score -= 8 }
    $checks.Add([PSCustomObject]@{
        Title  = 'Telemetry & Disk Load'
        Ok     = $telOk
        Status = if ($telOk) { 'Trimmed' } else { 'Active Overhead' }
        Hint   = if ($telOk) { 'Windows tracking and unnecessary SSD caching are off.' } else { 'Telemetry or SSD SysMain is creating background disk activity.' }
    })

    $netOk = $Profile.NetThrottlingDisabled
    if (-not $netOk) { $score -= 10 }
    $checks.Add([PSCustomObject]@{
        Title  = 'Network Latency'
        Ok     = $netOk
        Status = if ($netOk) { 'Low-Lag Ready' } else { 'Throttled' }
        Hint   = if ($netOk) { 'Multimedia packet throttling is disabled for steady ping.' } else { 'Windows default network throttling increases online ping spikes.' }
    })

    $gpuCpuOk = $Profile.CpuPriorityOptimized -and ((-not $Profile.PrimaryGpu.SupportsMsi) -or $Profile.PrimaryGpu.MsiEnabled)
    if (-not $Profile.CpuPriorityOptimized) { $score -= 10 }
    if ($Profile.PrimaryGpu.SupportsMsi -and -not $Profile.PrimaryGpu.MsiEnabled) { $score -= 9 }
    $checks.Add([PSCustomObject]@{
        Title  = 'CPU & GPU Response'
        Ok     = $gpuCpuOk
        Status = if ($gpuCpuOk) { 'Low Latency' } else { 'Default Delay' }
        Hint   = if ($gpuCpuOk) { 'Active window priority and GPU interrupts are tuned.' } else { 'Tuning active window priority & GPU MSI cuts frame stutters.' }
    })

    if ($score -lt 12) { $score = 12 }
    if ($score -gt 100) { $score = 100 }

    $grade = if ($score -ge 90) { 'OPTIMIZED' } elseif ($score -ge 75) { 'GOOD' } elseif ($score -ge 55) { 'NEEDS BOOST' } else { 'SLOW / CLUTTERED' }

    # Determine Hardware Profile
    $profileTitle = 'Balanced Desktop PC'; $profileBadge = 'DESKTOP'
    if ($Profile.IsLaptop) {
        if ($Profile.PrimaryGpu.IsIntegrated -or $Profile.Cpu.Tier -eq 'Low' -or $Profile.RamTotalGB -le 8.5) {
            $profileTitle = 'Laptop FPS Rescue Profile'; $profileBadge = 'LAPTOP LITE'
        } else {
            $profileTitle = 'Thermal-Smart Gaming Laptop'; $profileBadge = 'GAMING LAPTOP'
        }
    } elseif ($Profile.Cpu.IsHybrid -or $Profile.Cpu.IsX3D) {
        $profileTitle = 'Modern Hybrid / X3D Desktop'; $profileBadge = 'PRO DESKTOP'
    } elseif ($Profile.PrimaryGpu.IsIntegrated -or $Profile.Cpu.Tier -eq 'Low' -or $Profile.RamTotalGB -le 8.5 -or -not $Profile.IsSsd) {
        $profileTitle = 'Low-End / FPS Rescue Desktop'; $profileBadge = 'FPS RESCUE'
    } elseif ($Profile.Cpu.Threads -ge 12 -and $Profile.RamTotalGB -ge 15.5) {
        $profileTitle = 'High-Performance Desktop'; $profileBadge = 'PERFORMANCE'
    }

    $plan = [PSCustomObject]@{
        HealthScore        = $score
        ScoreGrade         = $grade
        Checks             = @($checks)
        BottleneckCount    = (@($checks | Where-Object { -not $_.Ok })).Count
        ProfileTitle       = $profileTitle
        ProfileBadge       = $profileBadge
        BoostModeAC        = if ($Profile.IsLaptop) { 4 } else { 2 }
        MinCpuStateAC      = if ($Profile.IsLaptop -or $Profile.Cpu.IsHybrid) { 5 } else { 100 }
        EnableHags         = ($Profile.PrimaryGpu.SupportsHags -and $Profile.OsBuild -ge 19041)
        EnableMsiMode      = $Profile.PrimaryGpu.SupportsMsi
        DisableMpo         = (-not $Profile.PrimaryGpu.IsIntegrated) -and ($Profile.PrimaryGpu.Vendor -in @('NVIDIA', 'AMD'))
        KeepMemCompression = ($Profile.RamTotalGB -lt 15.5)
        DisablePagingExec  = ($Profile.RamTotalGB -ge 15.5)
        DisableSysMain     = $Profile.IsSsd
        AggressiveVisuals  = ($Profile.PrimaryGpu.IsIntegrated) -or ($Profile.RamTotalGB -le 8.5) -or ($Profile.Cpu.Tier -eq 'Low')
        NetResponsiveness  = if ($Profile.Cpu.Threads -ge 12 -and -not $Profile.IsLaptop) { 0 } else { 10 }
    }

    $Script:AiPlan = $plan
    return $plan
}

# ==============================================================================
# SECTION 5: PURE WINDOWS 10 OPTIMIZATION MODULES (ZERO GAME MODIFICATIONS)
# ==============================================================================

function Invoke-DobbexPowerPlan {
    param($Profile = $Script:SystemProfile, $Ai = $Script:AiPlan)
    if ($null -eq $Profile) { $Profile = Get-DobbexSystemProfile }
    if ($null -eq $Ai)      { $Ai = Invoke-DobbexAiAnalysis -Profile $Profile }

    Invoke-DobbexEnsureRestorePoint -Description 'DOBBEX_HEX_PowerPlan' | Out-Null
    Start-DobbexBackupSession -Label 'PowerPlan' | Out-Null
    Write-DobbexLog 'Setting up DOBBEX Performance Power Plan...' 'STEP'

    $existing = (Invoke-DobbexProcess -FilePath 'powercfg.exe' -Arguments '/list' -TimeoutSeconds 10).StdOut
    $guid = ''
    foreach ($line in ($existing -split "`r?`n")) {
        if ($line -match '([0-9a-fA-F]{8}-(?:[0-9a-fA-F]{4}-){3}[0-9a-fA-F]{12}).*DOBBEX HEX') {
            $guid = $Matches[1]; break
        }
    }
    if (-not $guid) {
        foreach ($base in @('e9a42b02-d5df-448d-aa00-03f14749eb61', '8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c', '381b4222-f694-41f0-9685-ff5bb260df2e')) {
            $dup = Invoke-DobbexProcess -FilePath 'powercfg.exe' -Arguments ("/duplicatescheme {0}" -f $base) -TimeoutSeconds 10
            if ($dup.StdOut -match '([0-9a-fA-F]{8}-(?:[0-9a-fA-F]{4}-){3}[0-9a-fA-F]{12})') { $guid = $Matches[1]; break }
        }
    }
    if (-not $guid) { $guid = 'SCHEME_CURRENT' }
    else {
        $desc = if ($Profile.IsLaptop) { 'DOBBEX HEX Thermal-Smart Laptop Plan' } else { 'DOBBEX HEX Performance Desktop Plan' }
        Invoke-DobbexProcess -FilePath 'powercfg.exe' -Arguments ("/changename {0} `"DOBBEX HEX Performance`" `"{1}`"" -f $guid, $desc) -TimeoutSeconds 8 | Out-Null
    }

    $cmds = @(
        "/setacvalueindex $guid SUB_PROCESSOR PROCTHROTTLEMAX 100",
        "/setacvalueindex $guid SUB_PROCESSOR PROCTHROTTLEMIN $($Ai.MinCpuStateAC)",
        "/setacvalueindex $guid SUB_PROCESSOR 0cc5b647-c1df-4637-891a-dec35c318583 100",
        "/setacvalueindex $guid SUB_PROCESSOR be337238-0d82-4146-a960-4f3749d470c7 $($Ai.BoostModeAC)",
        "/setacvalueindex $guid SUB_PROCESSOR 94d3a615-a899-4ac5-ae2b-e4d8f634367f 1",
        "/setacvalueindex $guid SUB_PROCESSOR 5d76a2ca-e8c0-402f-a133-2158492d58ad 0",
        "/setacvalueindex $guid 501a4d13-42af-4429-9fd1-a8218c268e20 ee12f906-d277-404b-b6da-e5fa1a576df5 0",
        "/setacvalueindex $guid 2a737441-1930-4402-8d77-b2bebba308a3 48e6b7a6-50f5-4782-a5d4-53bb8f07e226 0",
        "/setacvalueindex $guid 0012ee47-9041-4b5d-9b77-535fba8b1442 6738e2c4-e8a5-4a42-b16a-e040e769756e 0",
        "/setacvalueindex $guid 19cbb8fa-5279-450e-9fac-8a3d5fedd0c1 12bbebe6-58d6-4636-95bb-3217ef867c1a 0"
    )
    if ($Profile.IsLaptop) {
        $cmds += "/setdcvalueindex $guid SUB_PROCESSOR PROCTHROTTLEMAX 85"
        $cmds += "/setdcvalueindex $guid SUB_PROCESSOR PROCTHROTTLEMIN 5"
        $cmds += "/setdcvalueindex $guid SUB_PROCESSOR 0cc5b647-c1df-4637-891a-dec35c318583 50"
        $cmds += "/setdcvalueindex $guid SUB_PROCESSOR be337238-0d82-4146-a960-4f3749d470c7 3"
    }
    foreach ($c in $cmds) { Invoke-DobbexProcess -FilePath 'powercfg.exe' -Arguments $c -TimeoutSeconds 6 | Out-Null }
    Invoke-DobbexProcess -FilePath 'powercfg.exe' -Arguments ("/setactive {0}" -f $guid) -TimeoutSeconds 8 | Out-Null
    Write-DobbexLog 'DOBBEX HEX Performance Power Plan activated.' 'OK'
    return $true
}

function Set-DobbexPowerPlanPreset {
    param([ValidateSet('DOBBEX', 'HighPerformance', 'Balanced', 'PowerSaver')][string]$Preset)
    Invoke-DobbexEnsureRestorePoint -Description ("DOBBEX_HEX_Plan_{0}" -f $Preset) | Out-Null
    if ($Preset -eq 'DOBBEX') { return (Invoke-DobbexPowerPlan) }
    $map = @{
        'HighPerformance' = '8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c'
        'Balanced'        = '381b4222-f694-41f0-9685-ff5bb260df2e'
        'PowerSaver'      = 'a1841308-3541-4fab-bc81-f71556f20b4a'
    }
    Invoke-DobbexProcess -FilePath 'powercfg.exe' -Arguments ("/setactive {0}" -f $map[$Preset]) -TimeoutSeconds 8 | Out-Null
    Write-DobbexLog ("Power Plan switched to {0}." -f $Preset) 'OK'
    return $true
}

function Set-DobbexWin32Priority {
    param([int]$Value = 38)
    Invoke-DobbexEnsureRestorePoint -Description 'DOBBEX_HEX_Scheduler' | Out-Null
    Set-DobbexRegistry -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\PriorityControl' -Name 'Win32PrioritySeparation' -Value $Value -Type DWord | Out-Null
    Write-DobbexLog ("Active window priority (Win32PrioritySeparation) set to {0}." -f $Value) 'OK'
}

function Invoke-DobbexCpuOptimize {
    param($Profile = $Script:SystemProfile, $Ai = $Script:AiPlan, [int]$PriorityValue = 38)
    if ($null -eq $Profile) { $Profile = Get-DobbexSystemProfile }
    if ($null -eq $Ai)      { $Ai = Invoke-DobbexAiAnalysis -Profile $Profile }

    Invoke-DobbexEnsureRestorePoint -Description 'DOBBEX_HEX_CpuOptimize' | Out-Null
    Start-DobbexBackupSession -Label 'CpuOptimize' | Out-Null
    Write-DobbexLog ("Balancing CPU & timers for {0} ({1})..." -f $Profile.Cpu.DisplayName, $Profile.Cpu.GenLabel) 'STEP'

    Invoke-DobbexPowerPlan -Profile $Profile -Ai $Ai | Out-Null
    Set-DobbexWin32Priority -Value $PriorityValue

    Set-DobbexRegistry -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Kernel' -Name 'GlobalTimerResolutionRequests' -Value 1 -Type DWord | Out-Null
    Set-DobbexRegistry -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Kernel' -Name 'CoalescingTimerDisabled' -Value 1 -Type DWord | Out-Null
    Set-DobbexRegistry -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Power' -Name 'CoalescingTimerInterval' -Value 0 -Type DWord | Out-Null

    if (-not $Profile.IsLaptop) {
        Set-DobbexRegistry -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\Power\PowerThrottling' -Name 'PowerThrottlingOff' -Value 1 -Type DWord | Out-Null
    }
    if ($Profile.Cpu.Vendor -eq 'Intel' -and (Test-Path -LiteralPath 'HKLM:\SYSTEM\CurrentControlSet\Services\intelppm')) {
        Set-DobbexRegistry -Path 'HKLM:\SYSTEM\CurrentControlSet\Services\intelppm' -Name 'Start' -Value 3 -Type DWord | Out-Null
    } elseif ($Profile.Cpu.Vendor -eq 'AMD' -and (Test-Path -LiteralPath 'HKLM:\SYSTEM\CurrentControlSet\Services\amdppm')) {
        Set-DobbexRegistry -Path 'HKLM:\SYSTEM\CurrentControlSet\Services\amdppm' -Name 'Start' -Value 3 -Type DWord | Out-Null
    }

    Invoke-DobbexProcess -FilePath 'bcdedit.exe' -Arguments '/deletevalue useplatformclock' -TimeoutSeconds 8 | Out-Null
    Invoke-DobbexProcess -FilePath 'bcdedit.exe' -Arguments '/deletevalue useplatformtick' -TimeoutSeconds 8 | Out-Null
    if (-not $Profile.IsLaptop) {
        Invoke-DobbexProcess -FilePath 'bcdedit.exe' -Arguments '/set disabledynamictick yes' -TimeoutSeconds 8 | Out-Null
    } else {
        Invoke-DobbexProcess -FilePath 'bcdedit.exe' -Arguments '/deletevalue disabledynamictick' -TimeoutSeconds 8 | Out-Null
    }

    Set-DobbexScheduledTaskState -TaskPath '\Microsoft\Windows\TaskScheduler\' -TaskName 'Idle Maintenance' -Disable $true | Out-Null
    Set-DobbexScheduledTaskState -TaskPath '\Microsoft\Windows\TaskScheduler\' -TaskName 'Maintenance Configurator' -Disable $true | Out-Null
    Save-DobbexBackup
    Write-DobbexLog 'CPU & timer balance complete.' 'OK'
}

function Set-DobbexGameDvrAndMode {
    param([bool]$Optimize = $true)
    if ($Optimize) { Invoke-DobbexEnsureRestorePoint -Description 'DOBBEX_HEX_GameMode' | Out-Null }
    Start-DobbexBackupSession -Label 'GameModeDvr' | Out-Null
    if ($Optimize) {
        Set-DobbexRegistry -Path 'HKCU:\Software\Microsoft\GameBar' -Name 'AllowAutoGameMode' -Value 1 -Type DWord | Out-Null
        Set-DobbexRegistry -Path 'HKCU:\Software\Microsoft\GameBar' -Name 'AutoGameModeEnabled' -Value 1 -Type DWord | Out-Null
        Set-DobbexRegistry -Path 'HKCU:\Software\Microsoft\GameBar' -Name 'UseNexusForGameBarEnabled' -Value 0 -Type DWord | Out-Null
        Set-DobbexRegistry -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\GameDVR' -Name 'AppCaptureEnabled' -Value 0 -Type DWord | Out-Null
        Set-DobbexRegistry -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\GameDVR' -Name 'HistoricalCaptureEnabled' -Value 0 -Type DWord | Out-Null
        Set-DobbexRegistry -Path 'HKCU:\System\GameConfigStore' -Name 'GameDVR_Enabled' -Value 0 -Type DWord | Out-Null
        Set-DobbexRegistry -Path 'HKCU:\System\GameConfigStore' -Name 'GameDVR_FSEBehaviorMode' -Value 2 -Type DWord | Out-Null
        Set-DobbexRegistry -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\GameDVR' -Name 'AllowGameDVR' -Value 0 -Type DWord | Out-Null
        Write-DobbexLog 'Windows Game Mode enabled and background Game DVR recording disabled.' 'OK'
    } else {
        Set-DobbexRegistry -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\GameDVR' -Name 'AppCaptureEnabled' -Value 1 -Type DWord | Out-Null
        Set-DobbexRegistry -Path 'HKCU:\System\GameConfigStore' -Name 'GameDVR_Enabled' -Value 1 -Type DWord | Out-Null
        Remove-DobbexRegistryValue -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\GameDVR' -Name 'AllowGameDVR' | Out-Null
        Write-DobbexLog 'Restored default Game DVR settings.' 'OK'
    }
    Save-DobbexBackup
}

function Set-DobbexHags {
    param([bool]$Enable = $true)
    Invoke-DobbexEnsureRestorePoint -Description 'DOBBEX_HEX_HAGS' | Out-Null
    Set-DobbexRegistry -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\GraphicsDrivers' -Name 'HwSchMode' -Value $(if ($Enable) { 2 } else { 1 }) -Type DWord | Out-Null
    Save-DobbexBackup
    Write-DobbexLog ("Hardware GPU Scheduling (HAGS) -> {0} (restart to apply)." -f $(if ($Enable) { 'ON' } else { 'OFF' })) 'OK'
}

function Set-DobbexMpo {
    param([bool]$DisableMpo = $true)
    if ($DisableMpo) {
        Invoke-DobbexEnsureRestorePoint -Description 'DOBBEX_HEX_MPO' | Out-Null
        Set-DobbexRegistry -Path 'HKLM:\SOFTWARE\Microsoft\Windows\DWM' -Name 'OverlayTestMode' -Value 5 -Type DWord | Out-Null
        Write-DobbexLog 'Multi-Plane Overlay (MPO) disabled to prevent DirectX stutters.' 'OK'
    } else {
        Remove-DobbexRegistryValue -Path 'HKLM:\SOFTWARE\Microsoft\Windows\DWM' -Name 'OverlayTestMode' | Out-Null
        Write-DobbexLog 'Multi-Plane Overlay (MPO) restored to Windows default.' 'OK'
    }
    Save-DobbexBackup
}

function Enable-DobbexGpuMsiMode {
    param($Profile = $Script:SystemProfile)
    if ($null -eq $Profile) { $Profile = Get-DobbexSystemProfile }
    Invoke-DobbexEnsureRestorePoint -Description 'DOBBEX_HEX_GpuMsi' | Out-Null
    $cnt = 0
    foreach ($gpu in @($Profile.Gpus)) {
        if ($gpu.SupportsMsi -and $gpu.MsiRegPath) {
            Set-DobbexRegistry -Path $gpu.MsiRegPath -Name 'MSISupported' -Value 1 -Type DWord | Out-Null
            $aff = $gpu.MsiRegPath -replace 'MessageSignaledInterruptProperties$', 'Affinity Policy'
            Set-DobbexRegistry -Path $aff -Name 'DevicePriority' -Value 3 -Type DWord | Out-Null
            Write-DobbexLog ("Enabled low-latency MSI interrupts for {0}." -f $gpu.Name) 'OK'
            $cnt++
        }
    }
    Save-DobbexBackup
    return $cnt
}

function Invoke-DobbexGpuOptimize {
    param($Profile = $Script:SystemProfile, $Ai = $Script:AiPlan)
    if ($null -eq $Profile) { $Profile = Get-DobbexSystemProfile }
    if ($null -eq $Ai)      { $Ai = Invoke-DobbexAiAnalysis -Profile $Profile }

    Invoke-DobbexEnsureRestorePoint -Description 'DOBBEX_HEX_GpuOptimize' | Out-Null
    Start-DobbexBackupSession -Label 'GpuOptimize' | Out-Null
    Write-DobbexLog ("Optimizing Windows graphics pipeline for {0}..." -f $Profile.PrimaryGpu.Name) 'STEP'

    Set-DobbexGameDvrAndMode -Optimize $true
    Set-DobbexRegistry -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\GraphicsDrivers' -Name 'TdrDelay' -Value 10 -Type DWord | Out-Null
    Set-DobbexRegistry -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\GraphicsDrivers' -Name 'TdrDdiDelay' -Value 10 -Type DWord | Out-Null
    Set-DobbexRegistry -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\GraphicsDrivers' -Name 'PlatformSupportMiracast' -Value 0 -Type DWord | Out-Null
    Remove-DobbexRegistryValue -Path 'HKLM:\SOFTWARE\Microsoft\Windows\DWM' -Name 'DisableIndependentFlip' | Out-Null

    if ($Ai.EnableHags)    { Set-DobbexHags -Enable $true }
    if ($Ai.EnableMsiMode) { Enable-DobbexGpuMsiMode -Profile $Profile | Out-Null }
    if ($Ai.DisableMpo)    { Set-DobbexMpo -DisableMpo $true }

    foreach ($gpu in @($Profile.Gpus)) {
        if ($gpu.Vendor -eq 'NVIDIA') {
            Set-DobbexRegistry -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\GraphicsDrivers' -Name 'RmGpsPsEnablePerCpuCoreDpc' -Value 1 -Type DWord | Out-Null
            Set-DobbexRegistry -Path 'HKLM:\SYSTEM\CurrentControlSet\Services\nvlddmkm\Global\NVTweak' -Name 'DisplayPowerSaving' -Value 0 -Type DWord | Out-Null
            Set-DobbexService -Name 'NvTelemetryContainer' -StartupType Disabled -StopNow | Out-Null
        } elseif ($gpu.Vendor -eq 'AMD' -and $gpu.ClassRegPath) {
            Set-DobbexRegistry -Path $gpu.ClassRegPath -Name 'EnableUlps' -Value 0 -Type DWord | Out-Null
            Set-DobbexRegistry -Path $gpu.ClassRegPath -Name 'EnableUlps_NA' -Value '0' -Type String | Out-Null
            $umd = Join-Path $gpu.ClassRegPath 'UMD'
            if (Test-Path -LiteralPath $umd) { Set-DobbexRegistry -Path $umd -Name 'StutterMode' -Value 0 -Type DWord | Out-Null }
        } elseif ($gpu.Vendor -eq 'Intel' -and $gpu.IsIntegrated -and $Profile.PrimaryGpu.Name -eq $gpu.Name) {
            $seg = if ($Profile.RamTotalGB -ge 15.5) { 1024 } elseif ($Profile.RamTotalGB -ge 7.5) { 512 } else { 256 }
            Set-DobbexRegistry -Path 'HKLM:\SOFTWARE\Intel\GMM' -Name 'DedicatedSegmentSize' -Value $seg -Type DWord | Out-Null
        }
    }

    Save-DobbexBackup
    Write-DobbexLog 'Graphics & DirectX optimization complete.' 'OK'
}

function Invoke-DobbexRamStorageOptimize {
    param($Profile = $Script:SystemProfile, $Ai = $Script:AiPlan)
    if ($null -eq $Profile) { $Profile = Get-DobbexSystemProfile }
    if ($null -eq $Ai)      { $Ai = Invoke-DobbexAiAnalysis -Profile $Profile }

    Invoke-DobbexEnsureRestorePoint -Description 'DOBBEX_HEX_RamStorage' | Out-Null
    Start-DobbexBackupSession -Label 'RamStorage' | Out-Null
    Write-DobbexLog ("Calibrating RAM ({0} GB) & Storage ({1})..." -f $Profile.RamTotalGB, $Profile.DiskType) 'STEP'

    Set-DobbexRegistry -Path 'HKLM:\SYSTEM\CurrentControlSet\Control' -Name 'SvcHostSplitThresholdInKB' -Value $Profile.RamTotalKB -Type DWord | Out-Null
    $mm = 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Memory Management'
    Set-DobbexRegistry -Path $mm -Name 'LargeSystemCache' -Value 0 -Type DWord | Out-Null
    Set-DobbexRegistry -Path $mm -Name 'ClearPageFileAtShutdown' -Value 0 -Type DWord | Out-Null
    Set-DobbexRegistry -Path $mm -Name 'DisablePagingExecutive' -Value $(if ($Ai.DisablePagingExec) { 1 } else { 0 }) -Type DWord | Out-Null

    try {
        if ($Ai.KeepMemCompression) { Enable-MMAgent -MemoryCompression -ErrorAction SilentlyContinue }
        else                        { Disable-MMAgent -MemoryCompression -ErrorAction SilentlyContinue }
    } catch { }

    Invoke-DobbexProcess -FilePath 'fsutil.exe' -Arguments 'behavior set disablelastaccess 1' -TimeoutSeconds 8 | Out-Null
    Invoke-DobbexProcess -FilePath 'fsutil.exe' -Arguments 'behavior set disable8dot3 1' -TimeoutSeconds 8 | Out-Null
    Set-DobbexRegistry -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\FileSystem' -Name 'NtfsMemoryUsage' -Value 2 -Type DWord | Out-Null
    Set-DobbexRegistry -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\FileSystem' -Name 'NtfsDisableLastAccessUpdate' -Value 1 -Type DWord | Out-Null

    if ($Profile.IsSsd) {
        Invoke-DobbexProcess -FilePath 'fsutil.exe' -Arguments 'behavior set DisableDeleteNotify 0' -TimeoutSeconds 8 | Out-Null
        Set-DobbexService -Name 'SysMain' -StartupType Disabled -StopNow | Out-Null
    } else {
        Set-DobbexService -Name 'SysMain' -StartupType Automatic -StartNow | Out-Null
    }

    Save-DobbexBackup
    Write-DobbexLog 'RAM & storage calibration complete.' 'OK'
}

function Invoke-DobbexLiveRamClean {
    Write-DobbexLog 'Freeing standby memory...' 'STEP'
    $beforeMB = 0
    try {
        Add-Type -AssemblyName Microsoft.VisualBasic -ErrorAction Stop
        $ci = New-Object Microsoft.VisualBasic.Devices.ComputerInfo
        $beforeMB = [int][Math]::Round([double]$ci.AvailablePhysicalMemory / 1MB)
    } catch { }

    try {
        if (-not ('DobbexRamCleaner' -as [type])) {
            $cs = @'
using System;
using System.Runtime.InteropServices;
public static class DobbexRamCleaner {
    [DllImport("psapi.dll", SetLastError = true)]
    public static extern bool EmptyWorkingSet(IntPtr hProcess);
}
'@
            Add-Type -TypeDefinition $cs -ErrorAction Stop
        }
        $cleaned = 0
        foreach ($p in @(Get-Process -ErrorAction SilentlyContinue)) {
            try {
                if ($p.Id -gt 4 -and $p.Handle -ne [IntPtr]::Zero) {
                    if ([DobbexRamCleaner]::EmptyWorkingSet($p.Handle)) { $cleaned++ }
                }
            } catch { }
        }
        [System.GC]::Collect()
        Start-Sleep -Milliseconds 250
        $afterMB = $beforeMB
        try {
            $ci2 = New-Object Microsoft.VisualBasic.Devices.ComputerInfo
            $afterMB = [int][Math]::Round([double]$ci2.AvailablePhysicalMemory / 1MB)
        } catch { }
        $freed = [Math]::Max(0, ($afterMB - $beforeMB))
        Write-DobbexLog ("Freed ~{0} MB of standby RAM ({1} processes trimmed | Free now: {2} MB)." -f $freed, $cleaned, $afterMB) 'OK'
        return $freed
    } catch {
        Write-DobbexLog 'Standby RAM trim completed with limited permissions.' 'WARN'
        return 0
    }
}

function Clear-DobbexShaderCache {
    $paths = @(
        (Join-Path $env:LOCALAPPDATA 'D3DSCache'),
        (Join-Path $env:LOCALAPPDATA 'NVIDIA\DXCache'),
        (Join-Path $env:LOCALAPPDATA 'NVIDIA\GLCache'),
        (Join-Path $env:LOCALAPPDATA 'NVIDIA Corporation\NV_Cache'),
        (Join-Path $env:LOCALAPPDATA 'AMD\DxCache'),
        (Join-Path $env:LOCALAPPDATA 'AMD\GLCache'),
        (Join-Path $env:LOCALAPPDATA 'AMD\DxcCache'),
        (Join-Path $env:LOCALAPPDATA 'Intel\ShaderCache')
    )
    $bytes = [int64]0
    foreach ($p in $paths) {
        if (Test-Path -LiteralPath $p) {
            foreach ($f in @(Get-ChildItem -LiteralPath $p -Recurse -File -Force -ErrorAction SilentlyContinue)) {
                $sz = $f.Length
                try { Remove-Item -LiteralPath $f.FullName -Force -ErrorAction Stop; $bytes += $sz } catch { }
            }
        }
    }
    return [Math]::Round([double]$bytes / 1MB, 1)
}

function Invoke-DobbexJunkCleaner {
    param([switch]$IncludeWindowsUpdateCache)
    Write-DobbexLog 'Cleaning temporary files, crash dumps & GPU shader caches...' 'STEP'
    $bytes = [int64]0
    $dirs = @(
        $env:TEMP,
        (Join-Path $env:SystemRoot 'Temp'),
        (Join-Path $env:LOCALAPPDATA 'CrashDumps'),
        (Join-Path $env:SystemRoot 'Minidump'),
        (Join-Path $env:SystemRoot 'SoftwareDistribution\DeliveryOptimization')
    )

    $wuRunning = $false
    if ($IncludeWindowsUpdateCache) {
        $wu = Get-Service -Name 'wuauserv' -ErrorAction SilentlyContinue
        if ($null -ne $wu -and $wu.Status -eq 'Running') {
            $wuRunning = $true
            Stop-Service -Name 'wuauserv' -Force -ErrorAction SilentlyContinue
        }
        $dirs += (Join-Path $env:SystemRoot 'SoftwareDistribution\Download')
    }

    foreach ($d in $dirs) {
        if (-not $d -or -not (Test-Path -LiteralPath $d)) { continue }
        foreach ($f in @(Get-ChildItem -LiteralPath $d -Recurse -File -Force -ErrorAction SilentlyContinue)) {
            $sz = $f.Length
            try { Remove-Item -LiteralPath $f.FullName -Force -ErrorAction Stop; $bytes += $sz } catch { }
        }
    }
    if ($wuRunning) { Start-Service -Name 'wuauserv' -ErrorAction SilentlyContinue }

    $shaderMB = Clear-DobbexShaderCache
    $totalMB  = [Math]::Round(([double]$bytes / 1MB) + $shaderMB, 1)
    Write-DobbexLog ("Cleanup complete: reclaimed {0} MB." -f $totalMB) 'OK'
    return $totalMB
}

function Invoke-DobbexNetworkOptimize {
    param($Profile = $Script:SystemProfile, $Ai = $Script:AiPlan)
    if ($null -eq $Profile) { $Profile = Get-DobbexSystemProfile }
    if ($null -eq $Ai)      { $Ai = Invoke-DobbexAiAnalysis -Profile $Profile }

    Invoke-DobbexEnsureRestorePoint -Description 'DOBBEX_HEX_Network' | Out-Null
    Start-DobbexBackupSession -Label 'NetworkOptimize' | Out-Null
    Write-DobbexLog 'Optimizing Windows 10 TCP/IP & reducing network lag...' 'STEP'

    $mm = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile'
    Set-DobbexRegistry -Path $mm -Name 'NetworkThrottlingIndex' -Value 4294967295 -Type DWord | Out-Null
    Set-DobbexRegistry -Path $mm -Name 'SystemResponsiveness' -Value $Ai.NetResponsiveness -Type DWord | Out-Null

    foreach ($nc in @(
        'int tcp set global rss=enabled',
        'int tcp set global autotuninglevel=normal',
        'int tcp set global ecncapability=disabled',
        'int tcp set global timestamps=disabled',
        'int tcp set global rsc=disabled',
        'int tcp set global initialRto=2000',
        'int tcp set global nonsackrttresiliency=disabled',
        'int tcp set global maxsynretransmissions=2',
        'int tcp set heuristics disabled',
        'winsock set autotuning on'
    )) {
        Invoke-DobbexProcess -FilePath 'netsh.exe' -Arguments $nc -TimeoutSeconds 8 | Out-Null
    }

    Set-DobbexRegistry -Path 'HKLM:\SYSTEM\CurrentControlSet\Services\Dnscache\Parameters' -Name 'MaxCacheTtl' -Value 86400 -Type DWord | Out-Null
    Set-DobbexRegistry -Path 'HKLM:\SYSTEM\CurrentControlSet\Services\Dnscache\Parameters' -Name 'MaxNegativeCacheTtl' -Value 0 -Type DWord | Out-Null

    # Apply Nagle disabler on active network interface GUIDs using instant .NET NetworkInterface
    $ifRoot = 'HKLM:\SYSTEM\CurrentControlSet\Services\Tcpip\Parameters\Interfaces'
    $nagleCnt = 0
    try {
        foreach ($ni in @([System.Net.NetworkInformation.NetworkInterface]::GetAllNetworkInterfaces() | Where-Object { $_.OperationalStatus -eq [System.Net.NetworkInformation.OperationalStatus]::Up })) {
            if ($ni.Id) {
                $ifKey = Join-Path $ifRoot $ni.Id
                if (Test-Path -LiteralPath $ifKey) {
                    Set-DobbexRegistry -Path $ifKey -Name 'TcpAckFrequency' -Value 1 -Type DWord | Out-Null
                    Set-DobbexRegistry -Path $ifKey -Name 'TCPNoDelay' -Value 1 -Type DWord | Out-Null
                    Set-DobbexRegistry -Path $ifKey -Name 'TcpDelAckTicks' -Value 0 -Type DWord | Out-Null
                    $nagleCnt++
                }
            }
        }
    } catch { }

    Invoke-DobbexProcess -FilePath 'ipconfig.exe' -Arguments '/flushdns' -TimeoutSeconds 8 | Out-Null
    Save-DobbexBackup
    Write-DobbexLog ("Network optimized cleanly ({0} active interface(s) tuned)." -f $nagleCnt) 'OK'
}

function Test-DobbexDnsLatency {
    Write-DobbexLog 'Testing ping to gaming DNS servers...' 'STEP'
    $providers = @(
        [PSCustomObject]@{ Name = 'Cloudflare'; Primary = '1.1.1.1';        Secondary = '1.0.0.1' },
        [PSCustomObject]@{ Name = 'Google';     Primary = '8.8.8.8';        Secondary = '8.8.4.4' },
        [PSCustomObject]@{ Name = 'Quad9';      Primary = '9.9.9.9';        Secondary = '149.112.112.112' },
        [PSCustomObject]@{ Name = 'OpenDNS';    Primary = '208.67.222.222'; Secondary = '208.67.220.220' },
        [PSCustomObject]@{ Name = 'AdGuard';    Primary = '94.140.14.14';   Secondary = '94.140.15.15' }
    )
    $results = New-Object System.Collections.Generic.List[object]
    $ping = New-Object System.Net.NetworkInformation.Ping
    foreach ($p in $providers) {
        $samples = New-Object System.Collections.Generic.List[int]
        for ($i = 0; $i -lt 3; $i++) {
            try {
                $r = $ping.Send($p.Primary, 700)
                if ($r.Status -eq [System.Net.NetworkInformation.IPStatus]::Success) { $samples.Add([int]$r.RoundtripTime) }
            } catch { }
        }
        $avg = if ($samples.Count -gt 0) { [int][Math]::Round(($samples | Measure-Object -Average).Average) } else { 999 }
        $results.Add([PSCustomObject]@{
            Name = $p.Name; Primary = $p.Primary; Secondary = $p.Secondary
            AvgMs = $avg; Status = if ($avg -lt 999) { "{0} ms" -f $avg } else { 'Timeout' }
        })
    }
    $ping.Dispose()
    $sorted = @($results | Sort-Object AvgMs)
    foreach ($r in $sorted) { Write-DobbexLog ("  DNS {0,-10} ({1,-15}) -> {2}" -f $r.Name, $r.Primary, $r.Status) 'INFO' }
    return $sorted
}

function Set-DobbexDnsProvider {
    param([Parameter(Mandatory = $true)][ValidateSet('Cloudflare', 'Google', 'Quad9', 'OpenDNS', 'AdGuard', 'AutoDHCP')][string]$Provider)
    Invoke-DobbexEnsureRestorePoint -Description 'DOBBEX_HEX_DNS' | Out-Null
    $dnsMap = @{
        'Cloudflare' = @('1.1.1.1', '1.0.0.1')
        'Google'     = @('8.8.8.8', '8.8.4.4')
        'Quad9'      = @('9.9.9.9', '149.112.112.112')
        'OpenDNS'    = @('208.67.222.222', '208.67.220.220')
        'AdGuard'    = @('94.140.14.14', '94.140.15.15')
    }
    $changed = 0
    try {
        $nics = @([System.Net.NetworkInformation.NetworkInterface]::GetAllNetworkInterfaces() | Where-Object {
            $_.OperationalStatus -eq [System.Net.NetworkInformation.OperationalStatus]::Up -and
            $_.NetworkInterfaceType -ne [System.Net.NetworkInformation.NetworkInterfaceType]::Loopback
        })
        foreach ($ni in $nics) {
            $n = $ni.Name
            if ($Provider -eq 'AutoDHCP') {
                Invoke-DobbexProcess -FilePath 'netsh.exe' -Arguments ("interface ipv4 set dnsservers name=`"{0}`" source=dhcp" -f $n) -TimeoutSeconds 8 | Out-Null
            } else {
                $p1 = $dnsMap[$Provider][0]; $p2 = $dnsMap[$Provider][1]
                Invoke-DobbexProcess -FilePath 'netsh.exe' -Arguments ("interface ipv4 set dnsservers name=`"{0}`" static {1} primary" -f $n, $p1) -TimeoutSeconds 8 | Out-Null
                Invoke-DobbexProcess -FilePath 'netsh.exe' -Arguments ("interface ipv4 add dnsservers name=`"{0}`" {1} index=2" -f $n, $p2) -TimeoutSeconds 8 | Out-Null
            }
            $changed++
        }
    } catch { }
    Invoke-DobbexProcess -FilePath 'ipconfig.exe' -Arguments '/flushdns' -TimeoutSeconds 8 | Out-Null
    Write-DobbexLog ("DNS set to {0} on {1} active adapter(s)." -f $Provider, $changed) 'OK'
}

function Repair-DobbexNetworkStack {
    Write-DobbexLog 'Flushing DNS, resetting Winsock & checking network services...' 'STEP'
    foreach ($s in @('WlanSvc', 'Dhcp', 'Dnscache', 'NlaSvc', 'Netman', 'WinHttpAutoProxySvc')) {
        $svc = Get-Service -Name $s -ErrorAction SilentlyContinue
        if ($null -ne $svc) {
            if ($svc.StartType -eq 'Disabled') { Set-Service -Name $s -StartupType Automatic -ErrorAction SilentlyContinue }
            if ($svc.Status -ne 'Running' -and $s -ne 'WinHttpAutoProxySvc') { Start-Service -Name $s -ErrorAction SilentlyContinue }
        }
    }
    Invoke-DobbexProcess -FilePath 'ipconfig.exe' -Arguments '/flushdns' -TimeoutSeconds 8 | Out-Null
    Invoke-DobbexProcess -FilePath 'netsh.exe' -Arguments 'winsock reset' -TimeoutSeconds 15 | Out-Null
    Write-DobbexLog 'Network stack & DNS cache repaired.' 'OK'
}

function Test-DobbexGamingPing {
    param([string]$Target = '1.1.1.1', [int]$Count = 8)
    Write-DobbexLog ("Testing live ping & jitter ({0} packets to {1})..." -f $Count, $Target) 'STEP'
    $ping = New-Object System.Net.NetworkInformation.Ping
    $times = New-Object System.Collections.Generic.List[int]; $lost = 0
    for ($i = 1; $i -le $Count; $i++) {
        try {
            $r = $ping.Send($Target, 1000)
            if ($r.Status -eq [System.Net.NetworkInformation.IPStatus]::Success) { $times.Add([int]$r.RoundtripTime) } else { $lost++ }
        } catch { $lost++ }
        Start-Sleep -Milliseconds 100
    }
    $ping.Dispose()
    if ($times.Count -gt 0) {
        $min = ($times | Measure-Object -Minimum).Minimum
        $max = ($times | Measure-Object -Maximum).Maximum
        $avg = [int][Math]::Round(($times | Measure-Object -Average).Average)
        Write-DobbexLog ("Ping: Avg {0}ms | Min {1}ms | Max {2}ms | Jitter {3}ms | Loss {4}%" -f $avg, $min, $max, ($max - $min), [int](($lost / $Count) * 100)) 'OK'
    } else {
        Write-DobbexLog 'Ping timed out - check your internet connection.' 'WARN'
    }
}

function Invoke-DobbexSafeDebloat {
    Invoke-DobbexEnsureRestorePoint -Description 'DOBBEX_HEX_Debloat' | Out-Null
    Write-DobbexLog 'Removing preinstalled Windows bloatware (keeping Store, Xbox, Photos & Calculator)...' 'STEP'
    $bloat = @(
        'king.com.CandyCrush*', 'Microsoft.BingNews', 'Microsoft.BingWeather', 'Microsoft.BingFinance',
        'Microsoft.BingSports', 'Microsoft.MicrosoftSolitaireCollection', 'Microsoft.SkypeApp',
        'Microsoft.MixedReality.Portal', 'Microsoft.Microsoft3DViewer', 'Microsoft.WindowsFeedbackHub',
        'Microsoft.GetHelp', 'Microsoft.Getstarted', 'Microsoft.MicrosoftOfficeHub', 'Microsoft.YourPhone',
        'Microsoft.People', 'Microsoft.WindowsMaps', 'Microsoft.Office.OneNote', 'Microsoft.MSPaint',
        'Microsoft.549981C3F5F10', 'Clipchamp.Clipchamp', 'Microsoft.ZuneVideo', 'Microsoft.ZuneMusic',
        'Microsoft.Todos', 'Microsoft.PowerAutomateDesktop', 'Disney.37853FC22B2CE', 'BytedancePte.Ltd.TikTok'
    )
    $removed = 0
    foreach ($pat in $bloat) {
        foreach ($pkg in @(Get-AppxPackage -Name $pat -ErrorAction SilentlyContinue)) {
            try { Remove-AppxPackage -Package $pkg.PackageFullName -ErrorAction Stop; $removed++ } catch { }
        }
    }
    Write-DobbexLog ("Removed {0} bloatware app(s)." -f $removed) 'OK'
    return $removed
}

function Invoke-DobbexTelemetryPrivacy {
    Invoke-DobbexEnsureRestorePoint -Description 'DOBBEX_HEX_Privacy' | Out-Null
    Start-DobbexBackupSession -Label 'Privacy' | Out-Null
    Write-DobbexLog 'Disabling Windows telemetry, ads & Edge background startup...' 'STEP'

    Set-DobbexRegistry -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\DataCollection' -Name 'AllowTelemetry' -Value 0 -Type DWord | Out-Null
    Set-DobbexRegistry -Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\DataCollection' -Name 'AllowTelemetry' -Value 0 -Type DWord | Out-Null
    Set-DobbexRegistry -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\BackgroundAccessApplications' -Name 'GlobalUserDisabled' -Value 1 -Type DWord | Out-Null
    Set-DobbexRegistry -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\AdvertisingInfo' -Name 'Enabled' -Value 0 -Type DWord | Out-Null
    Set-DobbexRegistry -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Privacy' -Name 'TailoredExperiencesWithDiagnosticDataEnabled' -Value 0 -Type DWord | Out-Null
    Set-DobbexRegistry -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\System' -Name 'EnableActivityFeed' -Value 0 -Type DWord | Out-Null
    Set-DobbexRegistry -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Edge' -Name 'StartupBoostEnabled' -Value 0 -Type DWord | Out-Null
    Set-DobbexRegistry -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Edge' -Name 'BackgroundModeEnabled' -Value 0 -Type DWord | Out-Null
    Set-DobbexRegistry -Path 'HKLM:\SOFTWARE\Policies\Google\Chrome' -Name 'BackgroundModeEnabled' -Value 0 -Type DWord | Out-Null
    Set-DobbexRegistry -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\Windows Search' -Name 'AllowCortana' -Value 0 -Type DWord | Out-Null

    $cdm = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager'
    foreach ($v in @('SubscribedContent-338388Enabled', 'SubscribedContent-338389Enabled', 'SubscribedContent-353694Enabled', 'SystemPaneSuggestionsEnabled', 'SilentInstalledAppsEnabled', 'SoftLandingEnabled')) {
        Set-DobbexRegistry -Path $cdm -Name $v -Value 0 -Type DWord | Out-Null
    }

    foreach ($t in @(
        @{ P = '\Microsoft\Windows\Application Experience\'; N = 'Microsoft Compatibility Appraiser' },
        @{ P = '\Microsoft\Windows\Application Experience\'; N = 'ProgramDataUpdater' },
        @{ P = '\Microsoft\Windows\Customer Experience Improvement Program\'; N = 'Consolidator' },
        @{ P = '\Microsoft\Windows\Customer Experience Improvement Program\'; N = 'UsbCeip' },
        @{ P = '\Microsoft\Windows\Windows Error Reporting\'; N = 'QueueReporting' }
    )) { Set-DobbexScheduledTaskState -TaskPath $t.P -TaskName $t.N -Disable $true | Out-Null }

    Save-DobbexBackup
    Write-DobbexLog 'Telemetry, ads & browser background processes disabled.' 'OK'
}

function Add-DobbexTelemetryHosts {
    Invoke-DobbexEnsureRestorePoint -Description 'DOBBEX_HEX_Hosts' | Out-Null
    $hostsPath = Join-Path $env:SystemRoot 'System32\drivers\etc\hosts'
    $domains = @(
        'vortex.data.microsoft.com', 'vortex-win.data.microsoft.com', 'telecommand.telemetry.microsoft.com',
        'oca.telemetry.microsoft.com', 'sqm.telemetry.microsoft.com', 'watson.telemetry.microsoft.com',
        'telemetry.microsoft.com', 'v10.vortex-win.data.microsoft.com', 'v10.events.data.microsoft.com',
        'v10c.events.data.microsoft.com', 'self.events.data.microsoft.com', 'functional.events.data.microsoft.com',
        'browser.events.data.msn.com', 'arc.msn.com', 'ris.api.iris.microsoft.com', 'ads.msn.com'
    )
    try {
        Remove-DobbexTelemetryHosts -Silent | Out-Null
        $existing = if (Test-Path -LiteralPath $hostsPath) { Get-Content -LiteralPath $hostsPath -Raw -ErrorAction SilentlyContinue } else { '' }
        $sb = New-Object System.Text.StringBuilder
        if ($existing) { [void]$sb.Append($existing.TrimEnd()); [void]$sb.Append("`r`n`r`n") }
        [void]$sb.Append("# DOBBEX-HEX-START`r`n")
        foreach ($d in $domains) { [void]$sb.Append("0.0.0.0`t$d`r`n") }
        [void]$sb.Append("# DOBBEX-HEX-END`r`n")
        Set-Content -LiteralPath $hostsPath -Value $sb.ToString() -Encoding ASCII -Force -ErrorAction Stop
        Invoke-DobbexProcess -FilePath 'ipconfig.exe' -Arguments '/flushdns' -TimeoutSeconds 6 | Out-Null
        Write-DobbexLog ("Blocked {0} telemetry domains in hosts file (reversible)." -f $domains.Count) 'OK'
        return $true
    } catch {
        Write-DobbexLog 'Could not write hosts file (may be locked by antivirus).' 'WARN'
        return $false
    }
}

function Remove-DobbexTelemetryHosts {
    param([switch]$Silent)
    $hostsPath = Join-Path $env:SystemRoot 'System32\drivers\etc\hosts'
    if (-not (Test-Path -LiteralPath $hostsPath)) { return $true }
    try {
        $content = Get-Content -LiteralPath $hostsPath -Raw -ErrorAction Stop
        if ($content -match '# DOBBEX-HEX-START') {
            $cleaned = [Regex]::Replace($content, '(?s)\r?\n*# DOBBEX-HEX-START.*?# DOBBEX-HEX-END\r?\n*', "`r`n")
            Set-Content -LiteralPath $hostsPath -Value ($cleaned.TrimEnd() + "`r`n") -Encoding ASCII -Force -ErrorAction Stop
            if (-not $Silent) { Write-DobbexLog 'Removed DOBBEX HEX telemetry hosts block.' 'OK' }
        }
        return $true
    } catch { return $false }
}

function Invoke-DobbexInputLatency {
    param([switch]$IncludeVisuals)
    Invoke-DobbexEnsureRestorePoint -Description 'DOBBEX_HEX_Input' | Out-Null
    Start-DobbexBackupSession -Label 'InputLatency' | Out-Null
    Write-DobbexLog 'Optimizing mouse 1:1 input, keyboard delay, USB power & MMCSS...' 'STEP'

    Set-DobbexRegistry -Path 'HKCU:\Control Panel\Mouse' -Name 'MouseSpeed' -Value '0' -Type String | Out-Null
    Set-DobbexRegistry -Path 'HKCU:\Control Panel\Mouse' -Name 'MouseThreshold1' -Value '0' -Type String | Out-Null
    Set-DobbexRegistry -Path 'HKCU:\Control Panel\Mouse' -Name 'MouseThreshold2' -Value '0' -Type String | Out-Null
    Set-DobbexRegistry -Path 'HKCU:\Control Panel\Keyboard' -Name 'KeyboardDelay' -Value '0' -Type String | Out-Null
    Set-DobbexRegistry -Path 'HKCU:\Control Panel\Keyboard' -Name 'KeyboardSpeed' -Value '31' -Type String | Out-Null
    Set-DobbexRegistry -Path 'HKLM:\SYSTEM\CurrentControlSet\Services\USB' -Name 'DisableSelectiveSuspend' -Value 1 -Type DWord | Out-Null

    $mmG = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile\Tasks\Games'
    Set-DobbexRegistry -Path $mmG -Name 'GPU Priority' -Value 8 -Type DWord | Out-Null
    Set-DobbexRegistry -Path $mmG -Name 'Priority' -Value 6 -Type DWord | Out-Null
    Set-DobbexRegistry -Path $mmG -Name 'Scheduling Category' -Value 'High' -Type String | Out-Null
    Set-DobbexRegistry -Path $mmG -Name 'SFIO Priority' -Value 'High' -Type String | Out-Null
    Set-DobbexRegistry -Path 'HKCU:\Control Panel\Desktop' -Name 'MenuShowDelay' -Value '0' -Type String | Out-Null
    Set-DobbexRegistry -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Serialize' -Name 'StartupDelayInMSec' -Value 0 -Type DWord | Out-Null

    if ($IncludeVisuals) {
        Set-DobbexRegistry -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize' -Name 'EnableTransparency' -Value 0 -Type DWord | Out-Null
        Set-DobbexRegistry -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\VisualEffects' -Name 'VisualFXSetting' -Value 3 -Type DWord | Out-Null
        Set-DobbexRegistry -Path 'HKCU:\Control Panel\Desktop\WindowMetrics' -Name 'MinAnimate' -Value '0' -Type String | Out-Null
        Set-DobbexRegistry -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' -Name 'TaskbarAnimations' -Value 0 -Type DWord | Out-Null
        Set-DobbexRegistry -Path 'HKCU:\Control Panel\Desktop' -Name 'FontSmoothing' -Value '2' -Type String | Out-Null
    }

    Save-DobbexBackup
    Write-DobbexLog 'Input response & visual tuning complete.' 'OK'
}

function Invoke-DobbexServicesSafePreset {
    param($Profile = $Script:SystemProfile)
    if ($null -eq $Profile) { $Profile = Get-DobbexSystemProfile }
    Invoke-DobbexEnsureRestorePoint -Description 'DOBBEX_HEX_ServicesSafe' | Out-Null
    $list = @('DiagTrack', 'dmwappushservice', 'RetailDemo', 'Fax', 'MapsBroker', 'WerSvc', 'RemoteRegistry', 'WMPNetworkSvc', 'diagnosticshub.standardcollector.service', 'wisvc')
    if ($Profile.IsSsd) { $list += 'SysMain' }
    $cnt = 0
    foreach ($s in $list) { if (Set-DobbexService -Name $s -StartupType Disabled -StopNow) { $cnt++ } }
    Save-DobbexBackup
    Write-DobbexLog ("Disabled {0} non-essential telemetry/junk service(s)." -f $cnt) 'OK'
}

function Invoke-DobbexServicesCompetitivePreset {
    param($Profile = $Script:SystemProfile)
    Invoke-DobbexServicesSafePreset -Profile $Profile
    $extra = @('WSearch', 'TabletInputService', 'lfsvc', 'WalletService', 'PhoneSvc', 'SensorService', 'SensorDataService', 'SensrSvc', 'SharedAccess', 'WpcMonSvc', 'TapiSrv', 'TrkWks', 'CscService')
    $cnt = 0
    foreach ($s in $extra) { if (Set-DobbexService -Name $s -StartupType Disabled -StopNow) { $cnt++ } }
    Save-DobbexBackup
    Write-DobbexLog ("Maximum services trim disabled {0} additional background service(s)." -f $cnt) 'OK'
}

function Set-DobbexFeatureToggle {
    param(
        [ValidateSet('WindowsUpdate', 'Xbox', 'Print', 'Bluetooth', 'RemoteAccess', 'WindowsSearch')][string]$Feature,
        [bool]$Enable
    )
    if (-not $Enable) { Invoke-DobbexEnsureRestorePoint -Description ("DOBBEX_HEX_{0}" -f $Feature) | Out-Null }
    $map = @{
        'WindowsUpdate' = @{ S = @('wuauserv', 'UsoSvc', 'BITS', 'DoSvc'); M = 'Manual' }
        'Xbox'          = @{ S = @('XblAuthManager', 'XblGameSave', 'XboxGipSvc', 'XboxNetApiSvc'); M = 'Manual' }
        'Print'         = @{ S = @('Spooler', 'PrintNotify'); M = 'Automatic' }
        'Bluetooth'     = @{ S = @('bthserv', 'BTAGService', 'BthAvctpSvc'); M = 'Manual' }
        'RemoteAccess'  = @{ S = @('TermService', 'SessionEnv', 'UmRdpService', 'RasMan'); M = 'Manual' }
        'WindowsSearch' = @{ S = @('WSearch'); M = 'Automatic' }
    }
    $cfg = $map[$Feature]
    foreach ($sn in $cfg.S) {
        if ($Enable) { Set-DobbexService -Name $sn -StartupType $cfg.M -StartNow | Out-Null }
        else         { Set-DobbexService -Name $sn -StartupType Disabled -StopNow | Out-Null }
    }
    Save-DobbexBackup
    Write-DobbexLog ("{0} -> {1}." -f $Feature, $(if ($Enable) { 'Enabled' } else { 'Disabled' })) 'OK'
}

function Restore-DobbexDefaultServices {
    Write-DobbexLog 'Restoring Windows 10 services to default startup modes...' 'STEP'
    foreach ($s in @('WlanSvc', 'Dhcp', 'Dnscache', 'NlaSvc', 'Netman', 'AudioSrv', 'AudioEndpointBuilder', 'Spooler', 'WSearch', 'SysMain', 'W32Time', 'WinDefend')) {
        if ($null -ne (Get-Service -Name $s -ErrorAction SilentlyContinue)) { Set-Service -Name $s -StartupType Automatic -ErrorAction SilentlyContinue }
    }
    foreach ($s in @('wuauserv', 'BITS', 'UsoSvc', 'XblAuthManager', 'XblGameSave', 'XboxGipSvc', 'XboxNetApiSvc', 'bthserv', 'TermService', 'TabletInputService', 'lfsvc', 'PhoneSvc', 'SensorService', 'WerSvc', 'DiagTrack', 'MapsBroker', 'WinHttpAutoProxySvc')) {
        if ($null -ne (Get-Service -Name $s -ErrorAction SilentlyContinue)) { Set-Service -Name $s -StartupType Manual -ErrorAction SilentlyContinue }
    }
    Write-DobbexLog 'Default Windows 10 services restored.' 'OK'
}

function Invoke-DobbexBackgroundReduce {
    param($Profile = $Script:SystemProfile)
    if ($null -eq $Profile) { $Profile = Get-DobbexSystemProfile }
    Invoke-DobbexEnsureRestorePoint -Description 'DOBBEX_HEX_BackgroundReduce' | Out-Null
    Start-DobbexBackupSession -Label 'BackgroundReduce' | Out-Null

    $before = @(Get-Process -ErrorAction SilentlyContinue).Count
    Write-DobbexLog ("Trimming background load (currently {0} active processes)..." -f $before) 'STEP'

    Set-DobbexRegistry -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\BackgroundAccessApplications' -Name 'GlobalUserDisabled' -Value 1 -Type DWord | Out-Null
    Set-DobbexRegistry -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Edge' -Name 'StartupBoostEnabled' -Value 0 -Type DWord | Out-Null
    Set-DobbexRegistry -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Edge' -Name 'BackgroundModeEnabled' -Value 0 -Type DWord | Out-Null
    Set-DobbexRegistry -Path 'HKLM:\SOFTWARE\Policies\Google\Chrome' -Name 'BackgroundModeEnabled' -Value 0 -Type DWord | Out-Null
    Invoke-DobbexServicesSafePreset -Profile $Profile

    foreach ($pn in @('YourPhone', 'PhoneExperienceHost', 'GameBar', 'GameBarFTServer', 'MicrosoftEdgeUpdate', 'SkypeBackgroundHost', 'Cortana', 'CompatTelRunner', 'wermgr', 'WerFault')) {
        foreach ($fp in @(Get-Process -Name $pn -ErrorAction SilentlyContinue)) {
            try { Stop-Process -Id $fp.Id -Force -ErrorAction Stop } catch { }
        }
    }
    $freedMB = Invoke-DobbexLiveRamClean
    $after   = @(Get-Process -ErrorAction SilentlyContinue).Count
    Save-DobbexBackup
    Write-DobbexLog ("Background load trimmed: {0} -> {1} processes | Freed ~{2} MB RAM." -f $before, $after, $freedMB) 'OK'
    return [PSCustomObject]@{ ProcsBefore = $before; ProcsAfter = $after; FreedMB = $freedMB }
}

function Get-DobbexLiveToggleStates {
    $states = [PSCustomObject]@{
        GameMode             = ((Get-DobbexRegValueSafe -Path 'HKCU:\Software\Microsoft\GameBar' -Name 'AutoGameModeEnabled' -Default 0) -eq 1)
        DisableGameDvr       = ((Get-DobbexRegValueSafe -Path 'HKCU:\System\GameConfigStore' -Name 'GameDVR_Enabled' -Default 1) -eq 0)
        Hags                 = ((Get-DobbexRegValueSafe -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\GraphicsDrivers' -Name 'HwSchMode' -Default 1) -eq 2)
        DisableMpo           = ((Get-DobbexRegValueSafe -Path 'HKLM:\SOFTWARE\Microsoft\Windows\DWM' -Name 'OverlayTestMode' -Default 0) -eq 5)
        DarkTheme            = ((Get-DobbexRegValueSafe -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize' -Name 'AppsUseLightTheme' -Default 1) -eq 0)
        ShowFileExt          = ((Get-DobbexRegValueSafe -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' -Name 'HideFileExt' -Default 1) -eq 0)
        DisableTransparency  = ((Get-DobbexRegValueSafe -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize' -Name 'EnableTransparency' -Default 1) -eq 0)
        DisableBgApps        = ((Get-DobbexRegValueSafe -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\BackgroundAccessApplications' -Name 'GlobalUserDisabled' -Default 0) -eq 1)
        DisablePowerThrottle = ((Get-DobbexRegValueSafe -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\Power\PowerThrottling' -Name 'PowerThrottlingOff' -Default 0) -eq 1)
        DisableWinUpdate     = ((Get-Service -Name 'wuauserv' -ErrorAction SilentlyContinue).StartType -eq 'Disabled')
        DisableXboxSvc       = ((Get-Service -Name 'XblAuthManager' -ErrorAction SilentlyContinue).StartType -eq 'Disabled')
        DisablePrint         = ((Get-Service -Name 'Spooler' -ErrorAction SilentlyContinue).StartType -eq 'Disabled')
        DisableBluetooth     = ((Get-Service -Name 'bthserv' -ErrorAction SilentlyContinue).StartType -eq 'Disabled')
        DisableRdp           = ((Get-Service -Name 'TermService' -ErrorAction SilentlyContinue).StartType -eq 'Disabled')
        DisableSearch        = ((Get-Service -Name 'WSearch' -ErrorAction SilentlyContinue).StartType -eq 'Disabled')
    }
    $Script:ToggleStates = $states
    return $states
}

function Set-DobbexLiveToggle {
    param([string]$ToggleKey, [bool]$Enabled)
    Invoke-DobbexEnsureRestorePoint -Description ("DOBBEX_HEX_{0}" -f $ToggleKey) | Out-Null
    switch ($ToggleKey) {
        'GameMode'             { $v = if ($Enabled) { 1 } else { 0 }; Set-DobbexRegistry -Path 'HKCU:\Software\Microsoft\GameBar' -Name 'AllowAutoGameMode' -Value $v -Type DWord | Out-Null; Set-DobbexRegistry -Path 'HKCU:\Software\Microsoft\GameBar' -Name 'AutoGameModeEnabled' -Value $v -Type DWord | Out-Null }
        'DisableGameDvr'       { Set-DobbexGameDvrAndMode -Optimize $Enabled }
        'Hags'                 { Set-DobbexHags -Enable $Enabled }
        'DisableMpo'           { Set-DobbexMpo -DisableMpo $Enabled }
        'DarkTheme'            { $lv = if ($Enabled) { 0 } else { 1 }; Set-DobbexRegistry -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize' -Name 'AppsUseLightTheme' -Value $lv -Type DWord | Out-Null; Set-DobbexRegistry -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize' -Name 'SystemUsesLightTheme' -Value $lv -Type DWord | Out-Null }
        'ShowFileExt'          { Set-DobbexRegistry -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' -Name 'HideFileExt' -Value $(if ($Enabled) { 0 } else { 1 }) -Type DWord | Out-Null }
        'DisableTransparency'  { Set-DobbexRegistry -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize' -Name 'EnableTransparency' -Value $(if ($Enabled) { 0 } else { 1 }) -Type DWord | Out-Null }
        'DisableBgApps'        { Set-DobbexRegistry -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\BackgroundAccessApplications' -Name 'GlobalUserDisabled' -Value $(if ($Enabled) { 1 } else { 0 }) -Type DWord | Out-Null }
        'DisablePowerThrottle' { Set-DobbexRegistry -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\Power\PowerThrottling' -Name 'PowerThrottlingOff' -Value $(if ($Enabled) { 1 } else { 0 }) -Type DWord | Out-Null }
        'DisableWinUpdate'     { Set-DobbexFeatureToggle -Feature WindowsUpdate -Enable (-not $Enabled) }
        'DisableXboxSvc'       { Set-DobbexFeatureToggle -Feature Xbox          -Enable (-not $Enabled) }
        'DisablePrint'         { Set-DobbexFeatureToggle -Feature Print         -Enable (-not $Enabled) }
        'DisableBluetooth'     { Set-DobbexFeatureToggle -Feature Bluetooth     -Enable (-not $Enabled) }
        'DisableRdp'           { Set-DobbexFeatureToggle -Feature RemoteAccess  -Enable (-not $Enabled) }
        'DisableSearch'        { Set-DobbexFeatureToggle -Feature WindowsSearch -Enable (-not $Enabled) }
    }
    Save-DobbexBackup
    Write-DobbexLog ("Switch '{0}' -> {1}." -f $ToggleKey, $(if ($Enabled) { 'ON' } else { 'OFF' })) 'OK'
}

function Invoke-DobbexSelectedTweaks {
    param([string[]]$SelectedKeys)
    if ($null -eq $Script:SystemProfile) { $Script:SystemProfile = Get-DobbexSystemProfile }
    if ($null -eq $Script:AiPlan)        { $Script:AiPlan = Invoke-DobbexAiAnalysis -Profile $Script:SystemProfile }

    Start-DobbexBackupSession -Label 'SelectedTweaks' | Out-Null
    $prevSup = $Script:ProgressSuppressed
    $Script:ProgressSuppressed = $true
    try {
        Set-DobbexProgress -Percent 8 -Status 'Step 1: Creating automatic System Restore Point...' -Force
        Invoke-DobbexEnsureRestorePoint -Description 'DOBBEX_HEX_CustomOptimize' | Out-Null

        # Deduplicate overlapping parent/child tweaks
        $keys = New-Object System.Collections.Generic.List[string]
        foreach ($k in $SelectedKeys) {
            if ($k -eq 'PowerPlan' -and ($SelectedKeys -contains 'CpuOptimize')) { continue }
            if ($k -eq 'CpuPriority38' -and ($SelectedKeys -contains 'CpuOptimize')) { continue }
            if ($k -eq 'GpuMsiMode' -and ($SelectedKeys -contains 'GpuOptimize')) { continue }
            if ($k -eq 'GameModeDvr' -and ($SelectedKeys -contains 'GpuOptimize')) { continue }
            if ($k -eq 'ServicesSafe' -and (($SelectedKeys -contains 'ServicesComp') -or ($SelectedKeys -contains 'BackgroundReduce'))) { continue }
            $keys.Add($k)
        }

        $tot = [Math]::Max(1, $keys.Count)
        $i = 0
        foreach ($k in $keys) {
            $i++
            $pct = [int](14 + (($i / $tot) * 78))
            Set-DobbexProgress -Percent $pct -Status ("Applying ({0}/{1}): {2}..." -f $i, $tot, $k) -Force
            switch ($k) {
                'PowerPlan'        { Invoke-DobbexPowerPlan -Profile $Script:SystemProfile -Ai $Script:AiPlan | Out-Null }
                'CpuPriority38'    { Set-DobbexWin32Priority -Value 38 }
                'CpuOptimize'      { Invoke-DobbexCpuOptimize -Profile $Script:SystemProfile -Ai $Script:AiPlan }
                'GpuOptimize'      { Invoke-DobbexGpuOptimize -Profile $Script:SystemProfile -Ai $Script:AiPlan }
                'GpuMsiMode'       { Enable-DobbexGpuMsiMode -Profile $Script:SystemProfile | Out-Null }
                'GameModeDvr'      { Set-DobbexGameDvrAndMode -Optimize $true }
                'RamStorage'       { Invoke-DobbexRamStorageOptimize -Profile $Script:SystemProfile -Ai $Script:AiPlan }
                'BackgroundReduce' { Invoke-DobbexBackgroundReduce -Profile $Script:SystemProfile | Out-Null }
                'NetworkOptimize'  { Invoke-DobbexNetworkOptimize -Profile $Script:SystemProfile -Ai $Script:AiPlan }
                'SafeDebloat'      { Invoke-DobbexSafeDebloat | Out-Null }
                'TelemetryPrivacy' { Invoke-DobbexTelemetryPrivacy }
                'CleanShadersTemp' { Invoke-DobbexJunkCleaner | Out-Null }
                'CleanWuCache'     { Invoke-DobbexJunkCleaner -IncludeWindowsUpdateCache | Out-Null }
                'InputMouseKbUsb'  { Invoke-DobbexInputLatency }
                'VisualFpsTrim'    { Invoke-DobbexInputLatency -IncludeVisuals }
                'ServicesSafe'     { Invoke-DobbexServicesSafePreset -Profile $Script:SystemProfile }
                'ServicesComp'     { Invoke-DobbexServicesCompetitivePreset -Profile $Script:SystemProfile }
                'HostsShield'      { Add-DobbexTelemetryHosts | Out-Null }
            }
        }
        Save-DobbexBackup
    } finally {
        $Script:ProgressSuppressed = $prevSup
    }

    $p = Get-DobbexSystemProfile
    $a = Invoke-DobbexAiAnalysis -Profile $p
    $t = Get-DobbexLiveToggleStates
    Set-DobbexProgress -Percent 100 -Status ("Done! PC Score: {0}/100 ({1})" -f $a.HealthScore, $a.ScoreGrade) -Force
    return [PSCustomObject]@{ Profile = $p; AiPlan = $a; ToggleStates = $t }
}

function Invoke-DobbexAiAutoOptimize {
    $pBefore = Get-DobbexSystemProfile
    $aBefore = Invoke-DobbexAiAnalysis -Profile $pBefore
    $scoreBefore   = $aBefore.HealthScore
    $procsBefore   = $pBefore.ProcessCount
    $ramFreeBefore = $pBefore.RamFreeMB

    Write-DobbexLog ("Smart Optimize started for {0} ({1})..." -f $pBefore.Cpu.DisplayName, $aBefore.ProfileTitle) 'STEP'
    Start-DobbexBackupSession -Label 'SmartOptimize' | Out-Null

    $prevSup = $Script:ProgressSuppressed
    $Script:ProgressSuppressed = $true
    try {
        Set-DobbexProgress -Percent 10 -Status 'Step 1/7: Creating automatic Windows System Restore Point...' -Force
        Invoke-DobbexEnsureRestorePoint -Description 'DOBBEX_HEX_SmartOptimize' -Force | Out-Null

        Set-DobbexProgress -Percent 25 -Status 'Step 2/7: Balancing CPU, timers & DOBBEX Performance Power Plan...' -Force
        Invoke-DobbexCpuOptimize -Profile $pBefore -Ai $aBefore -PriorityValue 38

        Set-DobbexProgress -Percent 40 -Status 'Step 3/7: Optimizing Windows graphics, Game Mode & GPU interrupts...' -Force
        Invoke-DobbexGpuOptimize -Profile $pBefore -Ai $aBefore

        Set-DobbexProgress -Percent 55 -Status 'Step 4/7: Calibrating RAM & storage speed...' -Force
        Invoke-DobbexRamStorageOptimize -Profile $pBefore -Ai $aBefore

        Set-DobbexProgress -Percent 68 -Status 'Step 5/7: Optimizing network latency & DNS cache...' -Force
        Invoke-DobbexNetworkOptimize -Profile $pBefore -Ai $aBefore

        Set-DobbexProgress -Percent 80 -Status 'Step 6/7: Trimming telemetry, bloatware & background processes...' -Force
        Invoke-DobbexTelemetryPrivacy
        Invoke-DobbexSafeDebloat | Out-Null
        Invoke-DobbexInputLatency -IncludeVisuals:$aBefore.AggressiveVisuals
        Invoke-DobbexBackgroundReduce -Profile $pBefore | Out-Null

        Set-DobbexProgress -Percent 92 -Status 'Step 7/7: Cleaning temp clutter, shader caches & measuring new score...' -Force
        Invoke-DobbexJunkCleaner | Out-Null
        Save-DobbexBackup
    } finally {
        $Script:ProgressSuppressed = $prevSup
    }

    $pAfter = Get-DobbexSystemProfile
    $aAfter = Invoke-DobbexAiAnalysis -Profile $pAfter
    $tAfter = Get-DobbexLiveToggleStates
    Set-DobbexProgress -Percent 100 -Status ("Smart Optimize Complete! Score: {0} -> {1}/100" -f $scoreBefore, $aAfter.HealthScore) -Force
    Write-DobbexLog ("SMART OPTIMIZE DONE! Score: {0} -> {1}/100 | Processes: {2} -> {3} | Free RAM: {4} -> {5} MB" -f $scoreBefore, $aAfter.HealthScore, $procsBefore, $pAfter.ProcessCount, $ramFreeBefore, $pAfter.RamFreeMB) 'OK'

    return [PSCustomObject]@{
        ScoreBefore = $scoreBefore; ScoreAfter = $aAfter.HealthScore
        ProcsBefore = $procsBefore; ProcsAfter = $pAfter.ProcessCount
        RamFreeBefore = $ramFreeBefore; RamFreeAfter = $pAfter.RamFreeMB
        Profile = $pAfter; AiPlan = $aAfter; ToggleStates = $tAfter
    }
}

function Invoke-DobbexSystemRepair {
    Write-DobbexLog 'Running Windows 10 integrity repair (DISM + SFC)...' 'STEP'
    Set-DobbexProgress -Percent 20 -Status 'Running DISM /RestoreHealth (may take a few minutes)...' -Force
    Invoke-DobbexProcess -FilePath 'dism.exe' -Arguments '/Online /Cleanup-Image /RestoreHealth' -TimeoutSeconds 600 | Out-Null
    Set-DobbexProgress -Percent 65 -Status 'Running sfc /scannow...' -Force
    Invoke-DobbexProcess -FilePath 'sfc.exe' -Arguments '/scannow' -TimeoutSeconds 600 | Out-Null
    Set-DobbexProgress -Percent 100 -Status 'Windows integrity check finished.' -Force
    Write-DobbexLog 'DISM & SFC repair finished.' 'OK'
}

function Get-DobbexStartupAudit {
    Write-DobbexLog 'Checking Windows startup programs...' 'STEP'
    $cnt = 0
    foreach ($rk in @('HKCU:\Software\Microsoft\Windows\CurrentVersion\Run', 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Run', 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Run')) {
        if (Test-Path -LiteralPath $rk) {
            try {
                $item = Get-Item -LiteralPath $rk -ErrorAction Stop
                foreach ($vn in @($item.GetValueNames())) {
                    if ($vn) { Write-DobbexLog ("  [Startup] {0} -> {1}" -f $vn, $item.GetValue($vn)) 'INFO'; $cnt++ }
                }
            } catch { }
        }
    }
    Write-DobbexLog ("Found {0} startup item(s)." -f $cnt) 'OK'
    return $cnt
}

function Reset-DobbexWindowsDefaults {
    Write-DobbexLog 'Resetting all DOBBEX HEX tweaks back to Windows 10 defaults...' 'STEP'
    $prevSup = $Script:ProgressSuppressed
    $Script:ProgressSuppressed = $true
    try {
        Set-DobbexProgress -Percent 20 -Status 'Restoring Balanced power plan & scheduler...' -Force
        Invoke-DobbexProcess -FilePath 'powercfg.exe' -Arguments '/setactive 381b4222-f694-41f0-9685-ff5bb260df2e' -TimeoutSeconds 8 | Out-Null
        Invoke-DobbexProcess -FilePath 'bcdedit.exe' -Arguments '/deletevalue disabledynamictick' -TimeoutSeconds 8 | Out-Null
        Set-DobbexRegistry -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\PriorityControl' -Name 'Win32PrioritySeparation' -Value 2 -Type DWord | Out-Null
        Remove-DobbexRegistryValue -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\Power\PowerThrottling' -Name 'PowerThrottlingOff' | Out-Null
        Remove-DobbexRegistryValue -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Kernel' -Name 'GlobalTimerResolutionRequests' | Out-Null
        Remove-DobbexRegistryValue -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Kernel' -Name 'CoalescingTimerDisabled' | Out-Null

        Set-DobbexProgress -Percent 50 -Status 'Restoring graphics, RAM & privacy defaults...' -Force
        Set-DobbexGameDvrAndMode -Optimize $false
        Set-DobbexMpo -DisableMpo $false
        Set-DobbexRegistry -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Memory Management' -Name 'DisablePagingExecutive' -Value 0 -Type DWord | Out-Null
        Set-DobbexRegistry -Path 'HKLM:\SYSTEM\CurrentControlSet\Control' -Name 'SvcHostSplitThresholdInKB' -Value 3670016 -Type DWord | Out-Null
        try { Enable-MMAgent -MemoryCompression -ErrorAction SilentlyContinue } catch { }
        Set-DobbexRegistry -Path 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile' -Name 'NetworkThrottlingIndex' -Value 10 -Type DWord | Out-Null
        Set-DobbexRegistry -Path 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile' -Name 'SystemResponsiveness' -Value 20 -Type DWord | Out-Null
        Set-DobbexRegistry -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize' -Name 'EnableTransparency' -Value 1 -Type DWord | Out-Null
        Set-DobbexRegistry -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\VisualEffects' -Name 'VisualFXSetting' -Value 0 -Type DWord | Out-Null
        Set-DobbexRegistry -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\BackgroundAccessApplications' -Name 'GlobalUserDisabled' -Value 0 -Type DWord | Out-Null
        Set-DobbexRegistry -Path 'HKCU:\Control Panel\Mouse' -Name 'MouseSpeed' -Value '1' -Type String | Out-Null
        Remove-DobbexRegistryValue -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Edge' -Name 'StartupBoostEnabled' | Out-Null
        Remove-DobbexRegistryValue -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Edge' -Name 'BackgroundModeEnabled' | Out-Null
        Remove-DobbexRegistryValue -Path 'HKLM:\SOFTWARE\Policies\Google\Chrome' -Name 'BackgroundModeEnabled' | Out-Null
        Remove-DobbexRegistryValue -Path 'HKLM:\SYSTEM\CurrentControlSet\Services\USB' -Name 'DisableSelectiveSuspend' | Out-Null
        Remove-DobbexTelemetryHosts -Silent | Out-Null

        Set-DobbexProgress -Percent 80 -Status 'Restoring Windows 10 services & DNS...' -Force
        Set-DobbexDnsProvider -Provider AutoDHCP
        Restore-DobbexDefaultServices
        Repair-DobbexNetworkStack
        $Script:ActiveBackup = $null
    } finally {
        $Script:ProgressSuppressed = $prevSup
    }

    $p = Get-DobbexSystemProfile
    $a = Invoke-DobbexAiAnalysis -Profile $p
    $t = Get-DobbexLiveToggleStates
    Set-DobbexProgress -Percent 100 -Status 'Windows 10 defaults restored.' -Force
    Write-DobbexLog 'All settings reset to Windows 10 defaults. Please restart your PC.' 'OK'
    return [PSCustomObject]@{ Profile = $p; AiPlan = $a; ToggleStates = $t }
}

# ==============================================================================
# SECTION 6: GRAPHICAL MATTE-GRAY WPF UI (DARK/LIGHT THEME + VISUAL METERS)
# ==============================================================================

function Start-DobbexWpfGui {
    if ([System.Threading.Thread]::CurrentThread.ApartmentState -ne [System.Threading.ApartmentState]::STA) {
        return $false
    }

    try {
        Add-Type -AssemblyName PresentationFramework -ErrorAction Stop
        Add-Type -AssemblyName PresentationCore -ErrorAction Stop
        Add-Type -AssemblyName WindowsBase -ErrorAction Stop
    } catch {
        return $false
    }

    # Instant pre-launch scan (~40ms, zero WMI stalls!) so UI opens ALREADY POPULATED - never stuck on Scanning!
    $initProfile = Get-DobbexSystemProfile
    $initAi      = Invoke-DobbexAiAnalysis -Profile $initProfile
    $initToggles = Get-DobbexLiveToggleStates

    [string]$xaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="DOBBEX HEX - Windows 10 Optimizer"
        Width="1160" Height="740"
        MinWidth="880" MinHeight="560"
        WindowStartupLocation="CenterScreen"
        WindowStyle="None"
        Background="{DynamicResource BgChrome}"
        FontFamily="Segoe UI"
        UseLayoutRounding="True"
        SnapsToDevicePixels="True"
        TextOptions.TextFormattingMode="Display">

    <WindowChrome.WindowChrome>
        <WindowChrome CaptionHeight="42" ResizeBorderThickness="6" GlassFrameThickness="0" CornerRadius="0" UseAeroCaptionButtons="False"/>
    </WindowChrome.WindowChrome>

    <Window.Resources>
        <!-- Dynamic Matte Graphite Theme Tokens (Supports Instant Dark / Soft Light Gray Toggle) -->
        <SolidColorBrush x:Key="BgChrome" Color="#121417"/>
        <SolidColorBrush x:Key="BgCanvas" Color="#181B20"/>
        <SolidColorBrush x:Key="BgSurface" Color="#20242B"/>
        <SolidColorBrush x:Key="BgSubtle" Color="#15181D"/>
        <SolidColorBrush x:Key="BgHover" Color="#292F38"/>
        <SolidColorBrush x:Key="BorderHairline" Color="#2D333E"/>
        <SolidColorBrush x:Key="BorderStrong" Color="#3E4756"/>
        <SolidColorBrush x:Key="TxtPrimary" Color="#F3F4F6"/>
        <SolidColorBrush x:Key="TxtSecondary" Color="#9CA3AF"/>
        <SolidColorBrush x:Key="TxtMuted" Color="#6B7280"/>
        <SolidColorBrush x:Key="AccentBlue" Color="#3B82F6"/>
        <SolidColorBrush x:Key="AccentBlueHover" Color="#5090F8"/>
        <SolidColorBrush x:Key="ToggleOnBrush" Color="#38BDF8"/>
        <SolidColorBrush x:Key="OkGreen" Color="#22C55E"/>
        <SolidColorBrush x:Key="WarnAmber" Color="#F59E0B"/>
        <SolidColorBrush x:Key="ErrRed" Color="#EF4444"/>

        <!-- Minimal Custom ScrollBar -->
        <Style TargetType="{x:Type ScrollBar}">
            <Setter Property="Width" Value="8"/>
            <Setter Property="MinWidth" Value="8"/>
            <Setter Property="Background" Value="Transparent"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="{x:Type ScrollBar}">
                        <Grid Background="Transparent" Margin="1,2">
                            <Track x:Name="PART_Track" IsDirectionReversed="True">
                                <Track.Thumb>
                                    <Thumb>
                                        <Thumb.Template>
                                            <ControlTemplate TargetType="{x:Type Thumb}">
                                                <Border x:Name="ThumbBd" Background="#3B4250" CornerRadius="4"/>
                                                <ControlTemplate.Triggers>
                                                    <Trigger Property="IsMouseOver" Value="True">
                                                        <Setter TargetName="ThumbBd" Property="Background" Value="#525C6E"/>
                                                    </Trigger>
                                                </ControlTemplate.Triggers>
                                            </ControlTemplate>
                                        </Thumb.Template>
                                    </Thumb>
                                </Track.Thumb>
                            </Track>
                        </Grid>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
            <Style.Triggers>
                <Trigger Property="Orientation" Value="Horizontal">
                    <Setter Property="Height" Value="8"/>
                    <Setter Property="MinHeight" Value="8"/>
                    <Setter Property="Width" Value="Auto"/>
                    <Setter Property="MinWidth" Value="0"/>
                </Trigger>
            </Style.Triggers>
        </Style>

        <!-- Window Chrome Buttons -->
        <Style x:Key="ChromeBtn" TargetType="Button">
            <Setter Property="Background" Value="Transparent"/>
            <Setter Property="Foreground" Value="{DynamicResource TxtSecondary}"/>
            <Setter Property="Width" Value="42"/>
            <Setter Property="Height" Value="42"/>
            <Setter Property="BorderThickness" Value="0"/>
            <Setter Property="Cursor" Value="Hand"/>
            <Setter Property="WindowChrome.IsHitTestVisibleInChrome" Value="True"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="Button">
                        <Border x:Name="Bd" Background="{TemplateBinding Background}">
                            <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
                        </Border>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsMouseOver" Value="True">
                                <Setter TargetName="Bd" Property="Background" Value="{DynamicResource BgHover}"/>
                                <Setter Property="Foreground" Value="{DynamicResource TxtPrimary}"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>

        <Style x:Key="ChromeCloseBtn" TargetType="Button" BasedOn="{StaticResource ChromeBtn}">
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="Button">
                        <Border x:Name="Bd" Background="{TemplateBinding Background}">
                            <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
                        </Border>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsMouseOver" Value="True">
                                <Setter TargetName="Bd" Property="Background" Value="#DC2626"/>
                                <Setter Property="Foreground" Value="#FFFFFF"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>

        <!-- Left Navigation Sidebar Button -->
        <Style x:Key="NavBtn" TargetType="Button">
            <Setter Property="Background" Value="Transparent"/>
            <Setter Property="Foreground" Value="{DynamicResource TxtSecondary}"/>
            <Setter Property="BorderBrush" Value="Transparent"/>
            <Setter Property="BorderThickness" Value="3,0,0,0"/>
            <Setter Property="Height" Value="42"/>
            <Setter Property="HorizontalContentAlignment" Value="Left"/>
            <Setter Property="Cursor" Value="Hand"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="Button">
                        <Border x:Name="Bd" Background="{TemplateBinding Background}"
                                BorderBrush="{TemplateBinding BorderBrush}"
                                BorderThickness="{TemplateBinding BorderThickness}"
                                CornerRadius="7" Margin="8,2" Padding="12,0,10,0">
                            <ContentPresenter VerticalAlignment="Center" HorizontalAlignment="Left"/>
                        </Border>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsMouseOver" Value="True">
                                <Setter TargetName="Bd" Property="Background" Value="{DynamicResource BgHover}"/>
                                <Setter Property="Foreground" Value="{DynamicResource TxtPrimary}"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>

        <!-- Primary Action Button -->
        <Style x:Key="PrimaryBtn" TargetType="Button">
            <Setter Property="Background" Value="{DynamicResource AccentBlue}"/>
            <Setter Property="Foreground" Value="#FFFFFF"/>
            <Setter Property="FontSize" Value="13"/>
            <Setter Property="FontWeight" Value="SemiBold"/>
            <Setter Property="Padding" Value="16,9"/>
            <Setter Property="Cursor" Value="Hand"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="Button">
                        <Border x:Name="Bd" Background="{TemplateBinding Background}" CornerRadius="7" Padding="{TemplateBinding Padding}">
                            <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
                        </Border>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsMouseOver" Value="True">
                                <Setter TargetName="Bd" Property="Background" Value="{DynamicResource AccentBlueHover}"/>
                            </Trigger>
                            <Trigger Property="IsPressed" Value="True">
                                <Setter TargetName="Bd" Property="Background" Value="#2563EB"/>
                            </Trigger>
                            <Trigger Property="IsEnabled" Value="False">
                                <Setter TargetName="Bd" Property="Opacity" Value="0.45"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>

        <!-- Secondary Matte Gray Button -->
        <Style x:Key="GrayBtn" TargetType="Button">
            <Setter Property="Background" Value="{DynamicResource BgSurface}"/>
            <Setter Property="Foreground" Value="{DynamicResource TxtPrimary}"/>
            <Setter Property="BorderBrush" Value="{DynamicResource BorderStrong}"/>
            <Setter Property="BorderThickness" Value="1"/>
            <Setter Property="FontSize" Value="12.5"/>
            <Setter Property="FontWeight" Value="Medium"/>
            <Setter Property="Padding" Value="13,8"/>
            <Setter Property="Cursor" Value="Hand"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="Button">
                        <Border x:Name="Bd" Background="{TemplateBinding Background}"
                                BorderBrush="{TemplateBinding BorderBrush}"
                                BorderThickness="{TemplateBinding BorderThickness}"
                                CornerRadius="7" Padding="{TemplateBinding Padding}">
                            <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
                        </Border>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsMouseOver" Value="True">
                                <Setter TargetName="Bd" Property="Background" Value="{DynamicResource BgHover}"/>
                                <Setter TargetName="Bd" Property="BorderBrush" Value="{DynamicResource AccentBlue}"/>
                            </Trigger>
                            <Trigger Property="IsEnabled" Value="False">
                                <Setter TargetName="Bd" Property="Opacity" Value="0.45"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>

        <!-- Subtle Danger Button -->
        <Style x:Key="DangerBtn" TargetType="Button" BasedOn="{StaticResource GrayBtn}">
            <Setter Property="Background" Value="#2A1A1D"/>
            <Setter Property="BorderBrush" Value="#632B33"/>
            <Setter Property="Foreground" Value="#FCA5A5"/>
        </Style>

        <!-- Interactive Visual Card Button -->
        <Style x:Key="CardBtn" TargetType="Button">
            <Setter Property="Background" Value="{DynamicResource BgSurface}"/>
            <Setter Property="BorderBrush" Value="{DynamicResource BorderHairline}"/>
            <Setter Property="BorderThickness" Value="1"/>
            <Setter Property="HorizontalContentAlignment" Value="Stretch"/>
            <Setter Property="Cursor" Value="Hand"/>
            <Setter Property="Margin" Value="5"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="Button">
                        <Border x:Name="Bd" Background="{TemplateBinding Background}"
                                BorderBrush="{TemplateBinding BorderBrush}"
                                BorderThickness="{TemplateBinding BorderThickness}"
                                CornerRadius="8" Padding="13,11">
                            <ContentPresenter/>
                        </Border>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsMouseOver" Value="True">
                                <Setter TargetName="Bd" Property="Background" Value="{DynamicResource BgHover}"/>
                                <Setter TargetName="Bd" Property="BorderBrush" Value="{DynamicResource AccentBlue}"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>

        <!-- Surface Card Container -->
        <Style x:Key="Card" TargetType="Border">
            <Setter Property="Background" Value="{DynamicResource BgSurface}"/>
            <Setter Property="BorderBrush" Value="{DynamicResource BorderHairline}"/>
            <Setter Property="BorderThickness" Value="1"/>
            <Setter Property="CornerRadius" Value="9"/>
            <Setter Property="Padding" Value="14"/>
        </Style>

        <!-- Visual Rounded CheckBox with Friendly Title + Subtitle Support -->
        <Style x:Key="VisualCheck" TargetType="CheckBox">
            <Setter Property="Foreground" Value="{DynamicResource TxtPrimary}"/>
            <Setter Property="Cursor" Value="Hand"/>
            <Setter Property="Margin" Value="0,2"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="CheckBox">
                        <Border x:Name="RowBd" Background="Transparent" CornerRadius="6" Padding="7,6">
                            <Grid>
                                <Grid.ColumnDefinitions>
                                    <ColumnDefinition Width="Auto"/>
                                    <ColumnDefinition Width="*"/>
                                </Grid.ColumnDefinitions>
                                <Border x:Name="Box" Grid.Column="0" Width="18" Height="18" CornerRadius="4"
                                        Background="{DynamicResource BgSubtle}" BorderBrush="{DynamicResource BorderStrong}" BorderThickness="1.4"
                                        VerticalAlignment="Top" Margin="0,2,10,0">
                                    <Path x:Name="Mark" Data="M 3.2,8.8 L 6.8,12.4 L 13.5,4.8"
                                          Stroke="#FFFFFF" StrokeThickness="2" StrokeStartLineCap="Round" StrokeEndLineCap="Round"
                                          Visibility="Collapsed"/>
                                </Border>
                                <ContentPresenter Grid.Column="1" VerticalAlignment="Center"/>
                            </Grid>
                        </Border>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsMouseOver" Value="True">
                                <Setter TargetName="RowBd" Property="Background" Value="{DynamicResource BgHover}"/>
                                <Setter TargetName="Box" Property="BorderBrush" Value="{DynamicResource AccentBlue}"/>
                            </Trigger>
                            <Trigger Property="IsChecked" Value="True">
                                <Setter TargetName="Box" Property="Background" Value="{DynamicResource AccentBlue}"/>
                                <Setter TargetName="Box" Property="BorderBrush" Value="{DynamicResource AccentBlue}"/>
                                <Setter TargetName="Mark" Property="Visibility" Value="Visible"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>

        <!-- Modern Pill Toggle Switch -->
        <Style x:Key="PillSwitch" TargetType="CheckBox">
            <Setter Property="Foreground" Value="{DynamicResource TxtPrimary}"/>
            <Setter Property="FontSize" Value="12.5"/>
            <Setter Property="Cursor" Value="Hand"/>
            <Setter Property="Margin" Value="0,1.5"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="CheckBox">
                        <Border x:Name="RowBd" Background="Transparent" CornerRadius="6" Padding="6,6">
                            <Grid>
                                <Grid.ColumnDefinitions>
                                    <ColumnDefinition Width="Auto"/>
                                    <ColumnDefinition Width="*"/>
                                </Grid.ColumnDefinitions>
                                <Border x:Name="Track" Grid.Column="0" Width="38" Height="20" CornerRadius="10"
                                        Background="{DynamicResource BgSubtle}" BorderBrush="{DynamicResource BorderStrong}" BorderThickness="1.2"
                                        VerticalAlignment="Center" Margin="0,0,10,0">
                                    <Ellipse x:Name="Knob" Width="12" Height="12" Fill="{DynamicResource TxtSecondary}"
                                             HorizontalAlignment="Left" Margin="3,0"/>
                                </Border>
                                <ContentPresenter Grid.Column="1" VerticalAlignment="Center"/>
                            </Grid>
                        </Border>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsMouseOver" Value="True">
                                <Setter TargetName="RowBd" Property="Background" Value="{DynamicResource BgHover}"/>
                            </Trigger>
                            <Trigger Property="IsChecked" Value="True">
                                <Setter TargetName="Track" Property="Background" Value="{DynamicResource ToggleOnBrush}"/>
                                <Setter TargetName="Track" Property="BorderBrush" Value="{DynamicResource ToggleOnBrush}"/>
                                <Setter TargetName="Knob" Property="HorizontalAlignment" Value="Right"/>
                                <Setter TargetName="Knob" Property="Fill" Value="#0F172A"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>

        <!-- Clean Search Input -->
        <Style x:Key="SearchInput" TargetType="TextBox">
            <Setter Property="Background" Value="{DynamicResource BgSubtle}"/>
            <Setter Property="Foreground" Value="{DynamicResource TxtPrimary}"/>
            <Setter Property="CaretBrush" Value="{DynamicResource AccentBlue}"/>
            <Setter Property="BorderBrush" Value="{DynamicResource BorderHairline}"/>
            <Setter Property="BorderThickness" Value="1"/>
            <Setter Property="FontSize" Value="12.5"/>
            <Setter Property="Padding" Value="10,7"/>
            <Setter Property="VerticalContentAlignment" Value="Center"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="TextBox">
                        <Border x:Name="Bd" Background="{TemplateBinding Background}"
                                BorderBrush="{TemplateBinding BorderBrush}"
                                BorderThickness="{TemplateBinding BorderThickness}" CornerRadius="7">
                            <ScrollViewer x:Name="PART_ContentHost" Margin="2,0"/>
                        </Border>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsFocused" Value="True">
                                <Setter TargetName="Bd" Property="BorderBrush" Value="{DynamicResource AccentBlue}"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>

        <!-- Smooth Rounded Horizontal Meter Bar -->
        <Style x:Key="VisualMeter" TargetType="ProgressBar">
            <Setter Property="Height" Value="7"/>
            <Setter Property="Background" Value="{DynamicResource BgSubtle}"/>
            <Setter Property="Foreground" Value="{DynamicResource AccentBlue}"/>
            <Setter Property="BorderThickness" Value="0"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="ProgressBar">
                        <Border Background="{TemplateBinding Background}" CornerRadius="3.5" ClipToBounds="True">
                            <Grid x:Name="PART_Track">
                                <Border x:Name="PART_Indicator" HorizontalAlignment="Left" Background="{TemplateBinding Foreground}" CornerRadius="3.5"/>
                            </Grid>
                        </Border>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>
    </Window.Resources>

    <Border x:Name="RootBorder" Background="{DynamicResource BgChrome}" BorderBrush="{DynamicResource BorderHairline}" BorderThickness="1">
        <Grid>
            <Grid.RowDefinitions>
                <RowDefinition Height="42"/>
                <RowDefinition Height="*"/>
                <RowDefinition Height="Auto"/>
                <RowDefinition Height="32"/>
            </Grid.RowDefinitions>

            <!-- TOP NATIVE TITLE BAR -->
            <Grid Grid.Row="0" Background="{DynamicResource BgChrome}">
                <Grid.ColumnDefinitions>
                    <ColumnDefinition Width="Auto"/>
                    <ColumnDefinition Width="*"/>
                    <ColumnDefinition Width="Auto"/>
                </Grid.ColumnDefinitions>

                <!-- Brand Emblem + Clear Title -->
                <StackPanel Grid.Column="0" Orientation="Horizontal" VerticalAlignment="Center" Margin="14,0,0,0">
                    <Grid Width="22" Height="22" Margin="0,0,10,0">
                        <Polygon Points="11,1 20,6 20,16 11,21 2,16 2,6" Stroke="{DynamicResource TxtSecondary}" StrokeThickness="1.5" Fill="{DynamicResource BgSurface}"/>
                        <Polygon Points="11,6 15,8.5 15,13.5 11,16 7,13.5 7,8.5" Fill="{DynamicResource AccentBlue}"/>
                    </Grid>
                    <TextBlock Text="DOBBEX HEX" Foreground="{DynamicResource TxtPrimary}" FontSize="13.5" FontWeight="Bold" VerticalAlignment="Center"/>
                    <TextBlock Text="Windows 10 Optimizer" Foreground="{DynamicResource TxtSecondary}" FontSize="12" VerticalAlignment="Center" Margin="8,0,0,0"/>
                </StackPanel>

                <!-- Right Header Pills: Auto Restore Status + OS Build + Dark/Light Toggle -->
                <StackPanel Grid.Column="1" Orientation="Horizontal" HorizontalAlignment="Right" VerticalAlignment="Center" Margin="0,0,10,0">
                    <Border Background="{DynamicResource BgSurface}" BorderBrush="{DynamicResource BorderHairline}" BorderThickness="1" CornerRadius="11" Padding="9,3" Margin="0,0,8,0">
                        <StackPanel Orientation="Horizontal">
                            <Ellipse x:Name="Hdr_RestoreDot" Width="6" Height="6" Fill="#3B82F6" Margin="0,0,6,0" VerticalAlignment="Center"/>
                            <TextBlock x:Name="Hdr_RestoreText" Text="Auto Restore Ready" Foreground="{DynamicResource TxtSecondary}" FontSize="11"/>
                        </StackPanel>
                    </Border>
                    <Border Background="{DynamicResource BgSurface}" BorderBrush="{DynamicResource BorderHairline}" BorderThickness="1" CornerRadius="11" Padding="9,3" Margin="0,0,8,0">
                        <TextBlock x:Name="Hdr_OsText" Text="Windows 10" Foreground="{DynamicResource TxtSecondary}" FontSize="11"/>
                    </Border>
                    <Button x:Name="Btn_ThemeToggle" Content="Light Gray" Style="{StaticResource GrayBtn}" WindowChrome.IsHitTestVisibleInChrome="True" Padding="9,3" FontSize="11" ToolTip="Switch between Dark Graphite and Soft Light Gray theme"/>
                </StackPanel>

                <!-- Window Chrome Controls -->
                <StackPanel Grid.Column="2" Orientation="Horizontal">
                    <Button x:Name="Btn_Minimize" Style="{StaticResource ChromeBtn}" WindowChrome.IsHitTestVisibleInChrome="True" ToolTip="Minimize">
                        <Path Data="M 0,5 L 10,5" Stroke="{Binding Foreground, RelativeSource={RelativeSource AncestorType=Button}}" StrokeThickness="1.2"/>
                    </Button>
                    <Button x:Name="Btn_MaxRestore" Style="{StaticResource ChromeBtn}" WindowChrome.IsHitTestVisibleInChrome="True" ToolTip="Maximize / Restore">
                        <Rectangle Width="9" Height="9" Stroke="{Binding Foreground, RelativeSource={RelativeSource AncestorType=Button}}" StrokeThickness="1.2"/>
                    </Button>
                    <Button x:Name="Btn_Close" Style="{StaticResource ChromeCloseBtn}" WindowChrome.IsHitTestVisibleInChrome="True" ToolTip="Close">
                        <Path Data="M 0,0 L 9,9 M 9,0 L 0,9" Stroke="{Binding Foreground, RelativeSource={RelativeSource AncestorType=Button}}" StrokeThickness="1.2"/>
                    </Button>
                </StackPanel>
            </Grid>

            <!-- MAIN BODY: CLEAR LABELED LEFT SIDEBAR + WORKSPACE -->
            <Grid Grid.Row="1" Background="{DynamicResource BgCanvas}">
                <Grid.ColumnDefinitions>
                    <ColumnDefinition x:Name="RailCol" Width="188"/>
                    <ColumnDefinition Width="*"/>
                </Grid.ColumnDefinitions>

                <!-- Left Navigation Sidebar (Starts Open with Clear Labels so Users Understand Every Section!) -->
                <Border Grid.Column="0" Background="{DynamicResource BgChrome}" BorderBrush="{DynamicResource BorderHairline}" BorderThickness="0,1,1,0">
                    <Grid>
                        <Grid.RowDefinitions>
                            <RowDefinition Height="Auto"/>
                            <RowDefinition Height="*"/>
                            <RowDefinition Height="Auto"/>
                        </Grid.RowDefinitions>

                        <Button x:Name="Btn_ToggleRail" Grid.Row="0" Style="{StaticResource NavBtn}" Margin="0,6,0,4" ToolTip="Collapse / Expand Sidebar">
                            <StackPanel Orientation="Horizontal">
                                <Path Data="M 1,3 L 15,3 M 1,8 L 15,8 M 1,13 L 15,13" Stroke="{Binding Foreground, RelativeSource={RelativeSource AncestorType=Button}}" StrokeThickness="1.5" Width="16" Height="16" VerticalAlignment="Center"/>
                                <TextBlock x:Name="Lbl_Collapse" Text="Collapse Menu" FontSize="12" Margin="12,0,0,0" VerticalAlignment="Center"/>
                            </StackPanel>
                        </Button>

                        <StackPanel Grid.Row="1">
                            <Button x:Name="Nav_Home" Style="{StaticResource NavBtn}" ToolTip="PC Score, Live Meters &amp; Smart Optimize">
                                <StackPanel Orientation="Horizontal">
                                    <Path Data="M 8,1 L 15,7 L 15,15 L 10,15 L 10,10 L 6,10 L 6,15 L 1,15 L 1,7 Z" Stroke="{Binding Foreground, RelativeSource={RelativeSource AncestorType=Button}}" StrokeThickness="1.4" Fill="Transparent" Width="16" Height="16" VerticalAlignment="Center"/>
                                    <TextBlock x:Name="Lbl_Home" Text="Home &amp; Score" FontSize="12.5" FontWeight="SemiBold" Margin="12,0,0,0" VerticalAlignment="Center"/>
                                </StackPanel>
                            </Button>

                            <Button x:Name="Nav_Optimize" Style="{StaticResource NavBtn}" ToolTip="Easy Checkboxes &amp; Instant Switches">
                                <StackPanel Orientation="Horizontal">
                                    <Path Data="M 2,4 L 14,4 M 2,8 L 14,8 M 2,12 L 14,12 M 6,2 L 6,6 M 11,6 L 11,10 M 5,10 L 5,14" Stroke="{Binding Foreground, RelativeSource={RelativeSource AncestorType=Button}}" StrokeThickness="1.5" Width="16" Height="16" VerticalAlignment="Center"/>
                                    <TextBlock x:Name="Lbl_Optimize" Text="Optimize PC" FontSize="12.5" FontWeight="SemiBold" Margin="12,0,0,0" VerticalAlignment="Center"/>
                                </StackPanel>
                            </Button>

                            <Button x:Name="Nav_Network" Style="{StaticResource NavBtn}" ToolTip="Lower Ping &amp; Fastest Gaming DNS">
                                <StackPanel Orientation="Horizontal">
                                    <Path Data="M 8,1 A 7,7 0 1 1 7.99,1 Z M 1,8 L 15,8 M 8,1 C 5,4 5,12 8,15 M 8,1 C 11,4 11,12 8,15" Stroke="{Binding Foreground, RelativeSource={RelativeSource AncestorType=Button}}" StrokeThickness="1.3" Fill="Transparent" Width="16" Height="16" VerticalAlignment="Center"/>
                                    <TextBlock x:Name="Lbl_Network" Text="Network &amp; DNS" FontSize="12.5" FontWeight="SemiBold" Margin="12,0,0,0" VerticalAlignment="Center"/>
                                </StackPanel>
                            </Button>

                            <Button x:Name="Nav_Tools" Style="{StaticResource NavBtn}" ToolTip="Power Plans, Cleaner &amp; Repair">
                                <StackPanel Orientation="Horizontal">
                                    <Path Data="M 9,1 L 3,9 L 8,9 L 7,15 L 13,7 L 8,7 Z" Stroke="{Binding Foreground, RelativeSource={RelativeSource AncestorType=Button}}" StrokeThickness="1.4" Fill="Transparent" Width="16" Height="16" VerticalAlignment="Center"/>
                                    <TextBlock x:Name="Lbl_Tools" Text="Cleaner &amp; Plans" FontSize="12.5" FontWeight="SemiBold" Margin="12,0,0,0" VerticalAlignment="Center"/>
                                </StackPanel>
                            </Button>

                            <Button x:Name="Nav_Backup" Style="{StaticResource NavBtn}" ToolTip="Restore Points &amp; Undo Changes">
                                <StackPanel Orientation="Horizontal">
                                    <Path Data="M 8,1 L 14,4 L 14,9 C 14,12.5 11,14.5 8,15.5 C 5,14.5 2,12.5 2,9 L 2,4 Z" Stroke="{Binding Foreground, RelativeSource={RelativeSource AncestorType=Button}}" StrokeThickness="1.4" Fill="Transparent" Width="16" Height="16" VerticalAlignment="Center"/>
                                    <TextBlock x:Name="Lbl_Backup" Text="Backup &amp; Undo" FontSize="12.5" FontWeight="SemiBold" Margin="12,0,0,0" VerticalAlignment="Center"/>
                                </StackPanel>
                            </Button>

                            <Button x:Name="Nav_Terms" Style="{StaticResource NavBtn}" ToolTip="Terms of Use &amp; Risk Notice">
                                <StackPanel Orientation="Horizontal">
                                    <Path Data="M 3,2 L 13,2 L 13,14 L 3,14 Z M 6,5 L 10,5 M 6,8 L 10,8 M 6,11 L 9,11" Stroke="{Binding Foreground, RelativeSource={RelativeSource AncestorType=Button}}" StrokeThickness="1.4" Fill="Transparent" Width="16" Height="16" VerticalAlignment="Center"/>
                                    <TextBlock x:Name="Lbl_Terms" Text="Terms &amp; Risk" FontSize="12.5" FontWeight="SemiBold" Margin="12,0,0,0" VerticalAlignment="Center"/>
                                </StackPanel>
                            </Button>
                        </StackPanel>

                        <Button x:Name="Btn_RailRefresh" Grid.Row="2" Style="{StaticResource NavBtn}" Margin="0,0,0,8" ToolTip="Refresh PC Stats Now">
                            <StackPanel Orientation="Horizontal">
                                <Path Data="M 13,8 A 5,5 0 1 1 11.5,4.5 M 12,1.5 L 12,5 L 8.5,5" Stroke="{Binding Foreground, RelativeSource={RelativeSource AncestorType=Button}}" StrokeThickness="1.4" Fill="Transparent" Width="16" Height="16" VerticalAlignment="Center"/>
                                <TextBlock x:Name="Lbl_Refresh" Text="Refresh Stats" FontSize="12" Margin="12,0,0,0" VerticalAlignment="Center"/>
                            </StackPanel>
                        </Button>
                    </Grid>
                </Border>

                <!-- MAIN PAGES CONTAINER -->
                <Border Grid.Column="1" Background="{DynamicResource BgCanvas}" BorderBrush="{DynamicResource BorderHairline}" BorderThickness="0,1,0,0" Padding="18,14,18,10">
                    <Grid>

                        <!-- ===================================================== -->
                        <!-- PAGE 1: HOME - VISUAL SCORE RING, METERS & CHECKUP    -->
                        <!-- ===================================================== -->
                        <Grid x:Name="Page_Home" Visibility="Visible">
                            <ScrollViewer VerticalScrollBarVisibility="Auto">
                                <StackPanel Margin="0,0,6,6">

                                    <!-- HERO: VISUAL SCORE RING + PC IDENTITY + SMART OPTIMIZE -->
                                    <Border Style="{StaticResource Card}" Padding="18,15" Margin="0,0,0,12">
                                        <Grid>
                                            <Grid.ColumnDefinitions>
                                                <ColumnDefinition Width="Auto"/>
                                                <ColumnDefinition Width="*"/>
                                                <ColumnDefinition Width="Auto"/>
                                            </Grid.ColumnDefinitions>

                                            <!-- Circular Visual Performance Score Ring -->
                                            <Grid Grid.Column="0" Width="112" Height="112" Margin="0,0,18,0" VerticalAlignment="Center">
                                                <Ellipse Width="104" Height="104" Stroke="{DynamicResource BorderHairline}" StrokeThickness="8" Fill="{DynamicResource BgSubtle}"/>
                                                <Path x:Name="Home_ScoreArc" Stroke="#3B82F6" StrokeThickness="8" StrokeStartLineCap="Round" StrokeEndLineCap="Round" Width="112" Height="112"/>
                                                <StackPanel VerticalAlignment="Center" HorizontalAlignment="Center">
                                                    <TextBlock x:Name="Home_ScoreNum" Text="--" Foreground="{DynamicResource TxtPrimary}" FontSize="28" FontWeight="Bold" HorizontalAlignment="Center"/>
                                                    <TextBlock Text="OF 100" Foreground="{DynamicResource TxtMuted}" FontSize="9.5" FontWeight="SemiBold" HorizontalAlignment="Center" Margin="0,-3,0,0"/>
                                                    <TextBlock x:Name="Home_ScoreGrade" Text="READY" Foreground="#38BDF8" FontSize="9.5" FontWeight="Bold" HorizontalAlignment="Center" Margin="0,2,0,0"/>
                                                </StackPanel>
                                            </Grid>

                                            <!-- Plain-English Hardware Profile & Before/After Diff -->
                                            <StackPanel Grid.Column="1" VerticalAlignment="Center" Margin="0,0,16,0">
                                                <StackPanel Orientation="Horizontal" Margin="0,0,0,4">
                                                    <TextBlock x:Name="Home_ProfileTitle" Text="Windows 10 PC" Foreground="{DynamicResource TxtPrimary}" FontSize="18" FontWeight="SemiBold" VerticalAlignment="Center"/>
                                                    <Border Background="{DynamicResource BgSubtle}" BorderBrush="{DynamicResource BorderStrong}" BorderThickness="1" CornerRadius="5" Padding="8,2" Margin="10,0,0,0" VerticalAlignment="Center">
                                                        <TextBlock x:Name="Home_ProfileBadge" Text="DESKTOP" Foreground="{DynamicResource ToggleOnBrush}" FontSize="10.5" FontWeight="SemiBold"/>
                                                    </Border>
                                                </StackPanel>
                                                <TextBlock x:Name="Home_HardwareLine" Text="..." Foreground="{DynamicResource TxtSecondary}" FontSize="12.5" TextWrapping="Wrap"/>
                                                <TextBlock Text="Safe Windows 10 Optimizer  -  Balances your system without overclocking or modifying any game" Foreground="{DynamicResource TxtMuted}" FontSize="11" Margin="0,5,0,0" TextWrapping="Wrap"/>

                                                <!-- Live Before -> After Improvement Banner -->
                                                <Border x:Name="Home_DiffBanner" Background="#13261E" BorderBrush="#1F593F" BorderThickness="1" CornerRadius="6" Padding="10,6" Margin="0,8,0,0" Visibility="Collapsed">
                                                    <TextBlock x:Name="Home_DiffText" Text="" Foreground="#4ADE80" FontSize="12" FontWeight="SemiBold"/>
                                                </Border>
                                            </StackPanel>

                                            <!-- 1-Click Smart Optimize CTA -->
                                            <StackPanel Grid.Column="2" VerticalAlignment="Center" MinWidth="205">
                                                <Button x:Name="Btn_SmartOptimize" Content="Smart Optimize" Style="{StaticResource PrimaryBtn}" FontSize="14" Padding="20,12" ToolTip="Automatically creates a Restore Point, detects your PC hardware, and applies the best balanced Windows 10 optimizations."/>
                                                <TextBlock Text="1-Click  |  Auto Restore Point" Foreground="{DynamicResource TxtMuted}" FontSize="10.5" HorizontalAlignment="Center" Margin="0,5,0,8"/>
                                                <UniformGrid Columns="2" Margin="-3,0,-3,0">
                                                    <Button x:Name="Btn_HomeRefresh" Content="Refresh" Style="{StaticResource GrayBtn}" Padding="8,6" FontSize="11.5" Margin="3,0"/>
                                                    <Button x:Name="Btn_HomeCustomize" Content="Custom..." Style="{StaticResource GrayBtn}" Padding="8,6" FontSize="11.5" Margin="3,0"/>
                                                </UniformGrid>
                                            </StackPanel>
                                        </Grid>
                                    </Border>

                                    <!-- 4 GRAPHICAL LIVE RESOURCE METER CARDS -->
                                    <UniformGrid Columns="4" Margin="-5,0,-5,12">
                                        <!-- Memory Gauge -->
                                        <Border Style="{StaticResource Card}" Margin="5" Padding="13,11">
                                            <StackPanel>
                                                <Grid Margin="0,0,0,6">
                                                    <TextBlock Text="MEMORY (RAM)" Foreground="{DynamicResource TxtMuted}" FontSize="10" FontWeight="Bold"/>
                                                    <TextBlock x:Name="Meter_RamPct" Text="0%" Foreground="{DynamicResource TxtPrimary}" FontSize="11.5" FontWeight="Bold" HorizontalAlignment="Right"/>
                                                </Grid>
                                                <ProgressBar x:Name="Meter_RamBar" Style="{StaticResource VisualMeter}" Maximum="100" Value="0" Margin="0,0,0,7"/>
                                                <TextBlock x:Name="Meter_RamSub" Text="..." Foreground="{DynamicResource TxtSecondary}" FontSize="11" TextTrimming="CharacterEllipsis"/>
                                            </StackPanel>
                                        </Border>

                                        <!-- Storage Gauge -->
                                        <Border Style="{StaticResource Card}" Margin="5" Padding="13,11">
                                            <StackPanel>
                                                <Grid Margin="0,0,0,6">
                                                    <TextBlock Text="SYSTEM DRIVE (C:)" Foreground="{DynamicResource TxtMuted}" FontSize="10" FontWeight="Bold"/>
                                                    <TextBlock x:Name="Meter_DiskPct" Text="0%" Foreground="{DynamicResource TxtPrimary}" FontSize="11.5" FontWeight="Bold" HorizontalAlignment="Right"/>
                                                </Grid>
                                                <ProgressBar x:Name="Meter_DiskBar" Style="{StaticResource VisualMeter}" Maximum="100" Value="0" Margin="0,0,0,7"/>
                                                <TextBlock x:Name="Meter_DiskSub" Text="..." Foreground="{DynamicResource TxtSecondary}" FontSize="11" TextTrimming="CharacterEllipsis"/>
                                            </StackPanel>
                                        </Border>

                                        <!-- Background Process Load Gauge -->
                                        <Border Style="{StaticResource Card}" Margin="5" Padding="13,11">
                                            <StackPanel>
                                                <Grid Margin="0,0,0,6">
                                                    <TextBlock Text="BACKGROUND LOAD" Foreground="{DynamicResource TxtMuted}" FontSize="10" FontWeight="Bold"/>
                                                    <TextBlock x:Name="Meter_ProcVal" Text="0" Foreground="{DynamicResource TxtPrimary}" FontSize="11.5" FontWeight="Bold" HorizontalAlignment="Right"/>
                                                </Grid>
                                                <ProgressBar x:Name="Meter_ProcBar" Style="{StaticResource VisualMeter}" Maximum="220" Value="0" Margin="0,0,0,7"/>
                                                <TextBlock x:Name="Meter_ProcSub" Text="..." Foreground="{DynamicResource TxtSecondary}" FontSize="11" TextTrimming="CharacterEllipsis"/>
                                            </StackPanel>
                                        </Border>

                                        <!-- Graphics & Power Card -->
                                        <Border Style="{StaticResource Card}" Margin="5" Padding="13,11">
                                            <StackPanel>
                                                <Grid Margin="0,0,0,4">
                                                    <TextBlock Text="GRAPHICS &amp; POWER" Foreground="{DynamicResource TxtMuted}" FontSize="10" FontWeight="Bold"/>
                                                    <TextBlock x:Name="Meter_ScanMs" Text="0 ms" Foreground="{DynamicResource ToggleOnBrush}" FontSize="10.5" FontWeight="SemiBold" HorizontalAlignment="Right"/>
                                                </Grid>
                                                <TextBlock x:Name="Meter_GpuName" Text="..." Foreground="{DynamicResource TxtPrimary}" FontSize="12" FontWeight="SemiBold" TextTrimming="CharacterEllipsis" Margin="0,1,0,3"/>
                                                <TextBlock x:Name="Meter_PowerSub" Text="..." Foreground="{DynamicResource TxtSecondary}" FontSize="11" TextTrimming="CharacterEllipsis"/>
                                            </StackPanel>
                                        </Border>
                                    </UniformGrid>

                                    <!-- 6 GRAPHICAL SYSTEM CHECKUP CARDS (INSTANT VISUAL BOTTLENECK MAP) -->
                                    <Grid Margin="0,0,0,7">
                                        <TextBlock Text="PC Bottleneck Checkup" Foreground="{DynamicResource TxtPrimary}" FontSize="13.5" FontWeight="SemiBold" VerticalAlignment="Center"/>
                                        <TextBlock x:Name="Home_CheckSummary" Text="" Foreground="{DynamicResource WarnAmber}" FontSize="11.5" FontWeight="SemiBold" HorizontalAlignment="Right" VerticalAlignment="Center"/>
                                    </Grid>
                                    <UniformGrid Columns="3" Margin="-5,0,-5,12">
                                        <Border Style="{StaticResource Card}" Margin="5" Padding="12,10">
                                            <StackPanel>
                                                <Grid Margin="0,0,0,4">
                                                    <StackPanel Orientation="Horizontal">
                                                        <Ellipse x:Name="ChkDot_0" Width="8" Height="8" Fill="#F59E0B" Margin="0,0,7,0" VerticalAlignment="Center"/>
                                                        <TextBlock x:Name="ChkTitle_0" Text="Power Plan Speed" Foreground="{DynamicResource TxtPrimary}" FontSize="12.5" FontWeight="SemiBold"/>
                                                    </StackPanel>
                                                    <TextBlock x:Name="ChkStat_0" Text="..." Foreground="{DynamicResource TxtSecondary}" FontSize="11" HorizontalAlignment="Right" VerticalAlignment="Center"/>
                                                </Grid>
                                                <TextBlock x:Name="ChkHint_0" Text="..." Foreground="{DynamicResource TxtMuted}" FontSize="11" TextWrapping="Wrap"/>
                                            </StackPanel>
                                        </Border>
                                        <Border Style="{StaticResource Card}" Margin="5" Padding="12,10">
                                            <StackPanel>
                                                <Grid Margin="0,0,0,4">
                                                    <StackPanel Orientation="Horizontal">
                                                        <Ellipse x:Name="ChkDot_1" Width="8" Height="8" Fill="#F59E0B" Margin="0,0,7,0" VerticalAlignment="Center"/>
                                                        <TextBlock x:Name="ChkTitle_1" Text="Game Mode &amp; Capture" Foreground="{DynamicResource TxtPrimary}" FontSize="12.5" FontWeight="SemiBold"/>
                                                    </StackPanel>
                                                    <TextBlock x:Name="ChkStat_1" Text="..." Foreground="{DynamicResource TxtSecondary}" FontSize="11" HorizontalAlignment="Right" VerticalAlignment="Center"/>
                                                </Grid>
                                                <TextBlock x:Name="ChkHint_1" Text="..." Foreground="{DynamicResource TxtMuted}" FontSize="11" TextWrapping="Wrap"/>
                                            </StackPanel>
                                        </Border>
                                        <Border Style="{StaticResource Card}" Margin="5" Padding="12,10">
                                            <StackPanel>
                                                <Grid Margin="0,0,0,4">
                                                    <StackPanel Orientation="Horizontal">
                                                        <Ellipse x:Name="ChkDot_2" Width="8" Height="8" Fill="#F59E0B" Margin="0,0,7,0" VerticalAlignment="Center"/>
                                                        <TextBlock x:Name="ChkTitle_2" Text="Background Apps" Foreground="{DynamicResource TxtPrimary}" FontSize="12.5" FontWeight="SemiBold"/>
                                                    </StackPanel>
                                                    <TextBlock x:Name="ChkStat_2" Text="..." Foreground="{DynamicResource TxtSecondary}" FontSize="11" HorizontalAlignment="Right" VerticalAlignment="Center"/>
                                                </Grid>
                                                <TextBlock x:Name="ChkHint_2" Text="..." Foreground="{DynamicResource TxtMuted}" FontSize="11" TextWrapping="Wrap"/>
                                            </StackPanel>
                                        </Border>
                                        <Border Style="{StaticResource Card}" Margin="5" Padding="12,10">
                                            <StackPanel>
                                                <Grid Margin="0,0,0,4">
                                                    <StackPanel Orientation="Horizontal">
                                                        <Ellipse x:Name="ChkDot_3" Width="8" Height="8" Fill="#F59E0B" Margin="0,0,7,0" VerticalAlignment="Center"/>
                                                        <TextBlock x:Name="ChkTitle_3" Text="Telemetry &amp; Disk Load" Foreground="{DynamicResource TxtPrimary}" FontSize="12.5" FontWeight="SemiBold"/>
                                                    </StackPanel>
                                                    <TextBlock x:Name="ChkStat_3" Text="..." Foreground="{DynamicResource TxtSecondary}" FontSize="11" HorizontalAlignment="Right" VerticalAlignment="Center"/>
                                                </Grid>
                                                <TextBlock x:Name="ChkHint_3" Text="..." Foreground="{DynamicResource TxtMuted}" FontSize="11" TextWrapping="Wrap"/>
                                            </StackPanel>
                                        </Border>
                                        <Border Style="{StaticResource Card}" Margin="5" Padding="12,10">
                                            <StackPanel>
                                                <Grid Margin="0,0,0,4">
                                                    <StackPanel Orientation="Horizontal">
                                                        <Ellipse x:Name="ChkDot_4" Width="8" Height="8" Fill="#F59E0B" Margin="0,0,7,0" VerticalAlignment="Center"/>
                                                        <TextBlock x:Name="ChkTitle_4" Text="Network Latency" Foreground="{DynamicResource TxtPrimary}" FontSize="12.5" FontWeight="SemiBold"/>
                                                    </StackPanel>
                                                    <TextBlock x:Name="ChkStat_4" Text="..." Foreground="{DynamicResource TxtSecondary}" FontSize="11" HorizontalAlignment="Right" VerticalAlignment="Center"/>
                                                </Grid>
                                                <TextBlock x:Name="ChkHint_4" Text="..." Foreground="{DynamicResource TxtMuted}" FontSize="11" TextWrapping="Wrap"/>
                                            </StackPanel>
                                        </Border>
                                        <Border Style="{StaticResource Card}" Margin="5" Padding="12,10">
                                            <StackPanel>
                                                <Grid Margin="0,0,0,4">
                                                    <StackPanel Orientation="Horizontal">
                                                        <Ellipse x:Name="ChkDot_5" Width="8" Height="8" Fill="#F59E0B" Margin="0,0,7,0" VerticalAlignment="Center"/>
                                                        <TextBlock x:Name="ChkTitle_5" Text="CPU &amp; GPU Response" Foreground="{DynamicResource TxtPrimary}" FontSize="12.5" FontWeight="SemiBold"/>
                                                    </StackPanel>
                                                    <TextBlock x:Name="ChkStat_5" Text="..." Foreground="{DynamicResource TxtSecondary}" FontSize="11" HorizontalAlignment="Right" VerticalAlignment="Center"/>
                                                </Grid>
                                                <TextBlock x:Name="ChkHint_5" Text="..." Foreground="{DynamicResource TxtMuted}" FontSize="11" TextWrapping="Wrap"/>
                                            </StackPanel>
                                        </Border>
                                    </UniformGrid>

                                    <!-- 4 QUICK 1-CLICK ACTIONS -->
                                    <TextBlock Text="Quick 1-Click Actions" Foreground="{DynamicResource TxtSecondary}" FontSize="12" FontWeight="SemiBold" Margin="0,0,0,6"/>
                                    <UniformGrid Columns="4" Margin="-5,0,-5,0">
                                        <Button x:Name="Btn_QuickBg" Style="{StaticResource CardBtn}">
                                            <StackPanel>
                                                <TextBlock Text="Trim Background Apps" Foreground="{DynamicResource TxtPrimary}" FontSize="12.5" FontWeight="SemiBold"/>
                                                <TextBlock Text="Stop idle tasks &amp; speed up CPU" Foreground="{DynamicResource TxtMuted}" FontSize="11" Margin="0,2,0,0"/>
                                            </StackPanel>
                                        </Button>
                                        <Button x:Name="Btn_QuickRam" Style="{StaticResource CardBtn}">
                                            <StackPanel>
                                                <TextBlock Text="Free Up RAM Now" Foreground="{DynamicResource TxtPrimary}" FontSize="12.5" FontWeight="SemiBold"/>
                                                <TextBlock Text="Clear unused standby memory" Foreground="{DynamicResource TxtMuted}" FontSize="11" Margin="0,2,0,0"/>
                                            </StackPanel>
                                        </Button>
                                        <Button x:Name="Btn_QuickClean" Style="{StaticResource CardBtn}">
                                            <StackPanel>
                                                <TextBlock Text="Clean Junk &amp; Shaders" Foreground="{DynamicResource TxtPrimary}" FontSize="12.5" FontWeight="SemiBold"/>
                                                <TextBlock Text="Remove Temp &amp; GPU cache files" Foreground="{DynamicResource TxtMuted}" FontSize="11" Margin="0,2,0,0"/>
                                            </StackPanel>
                                        </Button>
                                        <Button x:Name="Btn_QuickPlan" Style="{StaticResource CardBtn}">
                                            <StackPanel>
                                                <TextBlock Text="Fast Power Plan" Foreground="{DynamicResource TxtPrimary}" FontSize="12.5" FontWeight="SemiBold"/>
                                                <TextBlock Text="Activate DOBBEX Performance Plan" Foreground="{DynamicResource TxtMuted}" FontSize="11" Margin="0,2,0,0"/>
                                            </StackPanel>
                                        </Button>
                                    </UniformGrid>
                                </StackPanel>
                            </ScrollViewer>
                        </Grid>

                        <!-- ===================================================== -->
                        <!-- PAGE 2: OPTIMIZE PC (PLAIN ENGLISH + LIVE SWITCHES)   -->
                        <!-- ===================================================== -->
                        <Grid x:Name="Page_Optimize" Visibility="Collapsed">
                            <Grid.RowDefinitions>
                                <RowDefinition Height="Auto"/>
                                <RowDefinition Height="Auto"/>
                                <RowDefinition Height="*"/>
                            </Grid.RowDefinitions>

                            <Grid Grid.Row="0" Margin="0,0,0,10">
                                <Grid.ColumnDefinitions>
                                    <ColumnDefinition Width="*"/>
                                    <ColumnDefinition Width="260"/>
                                </Grid.ColumnDefinitions>
                                <StackPanel Grid.Column="0" VerticalAlignment="Center">
                                    <TextBlock Text="Optimize Windows 10" Foreground="{DynamicResource TxtPrimary}" FontSize="18" FontWeight="SemiBold"/>
                                    <TextBlock Text="A System Restore Point is saved automatically before any change. Pick what you want or click Auto-Pick Best." Foreground="{DynamicResource TxtSecondary}" FontSize="11.5"/>
                                </StackPanel>
                                <TextBox x:Name="Txt_SearchTweaks" Grid.Column="1" Style="{StaticResource SearchInput}" Text="Search options..."/>
                            </Grid>

                            <UniformGrid Grid.Row="1" Columns="3" Margin="-4,0,-4,10">
                                <Button x:Name="Btn_ApplySelected" Content="Apply Selected (0)" Style="{StaticResource PrimaryBtn}" Margin="4,0"/>
                                <Button x:Name="Btn_AutoPickBest" Content="Auto-Pick Best for My PC" Style="{StaticResource GrayBtn}" Margin="4,0"/>
                                <Grid Margin="4,0">
                                    <Grid.ColumnDefinitions>
                                        <ColumnDefinition Width="*"/>
                                        <ColumnDefinition Width="8"/>
                                        <ColumnDefinition Width="*"/>
                                    </Grid.ColumnDefinitions>
                                    <Button x:Name="Btn_ClearSelected" Grid.Column="0" Content="Clear All" Style="{StaticResource GrayBtn}"/>
                                    <Button x:Name="Btn_UndoSelected" Grid.Column="2" Content="Undo Backup" Style="{StaticResource DangerBtn}"/>
                                </Grid>
                            </UniformGrid>

                            <Border Grid.Row="2" Style="{StaticResource Card}" Padding="14,12">
                                <ScrollViewer VerticalScrollBarVisibility="Auto">
                                    <Grid Margin="0,0,6,4">
                                        <Grid.ColumnDefinitions>
                                            <ColumnDefinition Width="*"/>
                                            <ColumnDefinition Width="14"/>
                                            <ColumnDefinition Width="*"/>
                                            <ColumnDefinition Width="14"/>
                                            <ColumnDefinition Width="*"/>
                                        </Grid.ColumnDefinitions>

                                        <!-- COLUMN 1: SPEED & FPS -->
                                        <StackPanel Grid.Column="0">
                                            <TextBlock Text="Speed &amp; FPS Boost" Foreground="{DynamicResource TxtPrimary}" FontSize="13.5" FontWeight="SemiBold" Margin="6,0,0,8"/>
                                            <CheckBox x:Name="Opt_PowerPlan" Style="{StaticResource VisualCheck}" Tag="PowerPlan">
                                                <StackPanel><TextBlock Text="Fast Performance Power Plan" FontSize="12.5" FontWeight="SemiBold"/><TextBlock Text="Eliminates CPU sleep lag (laptop battery safe)" Foreground="{DynamicResource TxtMuted}" FontSize="10.5"/></StackPanel>
                                            </CheckBox>
                                            <CheckBox x:Name="Opt_CpuOptimize" Style="{StaticResource VisualCheck}" Tag="CpuOptimize">
                                                <StackPanel><TextBlock Text="Smart CPU &amp; Timer Balance" FontSize="12.5" FontWeight="SemiBold"/><TextBlock Text="Adapts to your Intel/AMD generation safely" Foreground="{DynamicResource TxtMuted}" FontSize="10.5"/></StackPanel>
                                            </CheckBox>
                                            <CheckBox x:Name="Opt_CpuPriority38" Style="{StaticResource VisualCheck}" Tag="CpuPriority38">
                                                <StackPanel><TextBlock Text="Faster Active Window Response" FontSize="12.5" FontWeight="SemiBold"/><TextBlock Text="Gives priority to the app or game on screen" Foreground="{DynamicResource TxtMuted}" FontSize="10.5"/></StackPanel>
                                            </CheckBox>
                                            <CheckBox x:Name="Opt_GpuOptimize" Style="{StaticResource VisualCheck}" Tag="GpuOptimize">
                                                <StackPanel><TextBlock Text="Graphics &amp; DirectX Tuning" FontSize="12.5" FontWeight="SemiBold"/><TextBlock Text="Auto-tunes NVIDIA, AMD, or Intel drivers" Foreground="{DynamicResource TxtMuted}" FontSize="10.5"/></StackPanel>
                                            </CheckBox>
                                            <CheckBox x:Name="Opt_GpuMsiMode" Style="{StaticResource VisualCheck}" Tag="GpuMsiMode">
                                                <StackPanel><TextBlock Text="Low-Latency GPU Interrupts" FontSize="12.5" FontWeight="SemiBold"/><TextBlock Text="Enables MSI mode to cut frame-time spikes" Foreground="{DynamicResource TxtMuted}" FontSize="10.5"/></StackPanel>
                                            </CheckBox>
                                            <CheckBox x:Name="Opt_GameModeDvr" Style="{StaticResource VisualCheck}" Tag="GameModeDvr">
                                                <StackPanel><TextBlock Text="Game Mode ON + Recording OFF" FontSize="12.5" FontWeight="SemiBold"/><TextBlock Text="Stops hidden Xbox DVR capture FPS drops" Foreground="{DynamicResource TxtMuted}" FontSize="10.5"/></StackPanel>
                                            </CheckBox>
                                            <CheckBox x:Name="Opt_RamStorage" Style="{StaticResource VisualCheck}" Tag="RamStorage">
                                                <StackPanel><TextBlock Text="Smart RAM &amp; Drive Calibration" FontSize="12.5" FontWeight="SemiBold"/><TextBlock Text="Tunes memory &amp; SSD/HDD speed by hardware" Foreground="{DynamicResource TxtMuted}" FontSize="10.5"/></StackPanel>
                                            </CheckBox>
                                            <CheckBox x:Name="Opt_BackgroundReduce" Style="{StaticResource VisualCheck}" Tag="BackgroundReduce">
                                                <StackPanel><TextBlock Text="Reduce Background Processes" FontSize="12.5" FontWeight="SemiBold"/><TextBlock Text="Pauses idle apps &amp; frees RAM right away" Foreground="{DynamicResource TxtMuted}" FontSize="10.5"/></StackPanel>
                                            </CheckBox>
                                        </StackPanel>

                                        <!-- COLUMN 2: CLEANUP, NETWORK & PRIVACY -->
                                        <StackPanel Grid.Column="2">
                                            <TextBlock Text="Cleanup, Network &amp; Privacy" Foreground="{DynamicResource TxtPrimary}" FontSize="13.5" FontWeight="SemiBold" Margin="6,0,0,8"/>
                                            <CheckBox x:Name="Opt_NetworkOptimize" Style="{StaticResource VisualCheck}" Tag="NetworkOptimize">
                                                <StackPanel><TextBlock Text="Lower Ping &amp; Network Tuning" FontSize="12.5" FontWeight="SemiBold"/><TextBlock Text="Removes Windows network throttling &amp; delay" Foreground="{DynamicResource TxtMuted}" FontSize="10.5"/></StackPanel>
                                            </CheckBox>
                                            <CheckBox x:Name="Opt_SafeDebloat" Style="{StaticResource VisualCheck}" Tag="SafeDebloat">
                                                <StackPanel><TextBlock Text="Remove Windows Bloatware Apps" FontSize="12.5" FontWeight="SemiBold"/><TextBlock Text="Removes junk apps (keeps Store &amp; Xbox)" Foreground="{DynamicResource TxtMuted}" FontSize="10.5"/></StackPanel>
                                            </CheckBox>
                                            <CheckBox x:Name="Opt_TelemetryPrivacy" Style="{StaticResource VisualCheck}" Tag="TelemetryPrivacy">
                                                <StackPanel><TextBlock Text="Stop Tracking, Ads &amp; Edge BG" FontSize="12.5" FontWeight="SemiBold"/><TextBlock Text="Disables telemetry &amp; silent browser launch" Foreground="{DynamicResource TxtMuted}" FontSize="10.5"/></StackPanel>
                                            </CheckBox>
                                            <CheckBox x:Name="Opt_CleanShadersTemp" Style="{StaticResource VisualCheck}" Tag="CleanShadersTemp">
                                                <StackPanel><TextBlock Text="Clean Temp &amp; GPU Shader Cache" FontSize="12.5" FontWeight="SemiBold"/><TextBlock Text="Deletes temp clutter &amp; stale shader caches" Foreground="{DynamicResource TxtMuted}" FontSize="10.5"/></StackPanel>
                                            </CheckBox>
                                            <CheckBox x:Name="Opt_CleanWuCache" Style="{StaticResource VisualCheck}" Tag="CleanWuCache">
                                                <StackPanel><TextBlock Text="Deep Clean (+ Update Cache)" FontSize="12.5" FontWeight="SemiBold"/><TextBlock Text="Also clears old Windows Update downloads" Foreground="{DynamicResource TxtMuted}" FontSize="10.5"/></StackPanel>
                                            </CheckBox>
                                            <CheckBox x:Name="Opt_InputMouseKbUsb" Style="{StaticResource VisualCheck}" Tag="InputMouseKbUsb">
                                                <StackPanel><TextBlock Text="Crisp 1:1 Mouse &amp; Fast Keyboard" FontSize="12.5" FontWeight="SemiBold"/><TextBlock Text="No mouse acceleration, no USB power sleep" Foreground="{DynamicResource TxtMuted}" FontSize="10.5"/></StackPanel>
                                            </CheckBox>
                                            <CheckBox x:Name="Opt_VisualFpsTrim" Style="{StaticResource VisualCheck}" Tag="VisualFpsTrim">
                                                <StackPanel><TextBlock Text="Trim Heavy Window Animations" FontSize="12.5" FontWeight="SemiBold"/><TextBlock Text="Faster desktop while keeping sharp fonts" Foreground="{DynamicResource TxtMuted}" FontSize="10.5"/></StackPanel>
                                            </CheckBox>
                                            <CheckBox x:Name="Opt_ServicesSafe" Style="{StaticResource VisualCheck}" Tag="ServicesSafe">
                                                <StackPanel><TextBlock Text="Safe Background Services Trim" FontSize="12.5" FontWeight="SemiBold"/><TextBlock Text="Turns off junk telemetry services safely" Foreground="{DynamicResource TxtMuted}" FontSize="10.5"/></StackPanel>
                                            </CheckBox>
                                            <CheckBox x:Name="Opt_ServicesComp" Style="{StaticResource VisualCheck}" Tag="ServicesComp">
                                                <StackPanel><TextBlock Text="Maximum Services Trim (Advanced)" FontSize="12.5" FontWeight="SemiBold"/><TextBlock Text="Also disables Search, Sensors &amp; Wallet" Foreground="{DynamicResource TxtMuted}" FontSize="10.5"/></StackPanel>
                                            </CheckBox>
                                            <CheckBox x:Name="Opt_HostsShield" Style="{StaticResource VisualCheck}" Tag="HostsShield">
                                                <StackPanel><TextBlock Text="Block Telemetry Domains (Hosts)" FontSize="12.5" FontWeight="SemiBold"/><TextBlock Text="Reversible privacy shield in hosts file" Foreground="{DynamicResource TxtMuted}" FontSize="10.5"/></StackPanel>
                                            </CheckBox>
                                        </StackPanel>

                                        <!-- COLUMN 3: INSTANT LIVE SWITCHES -->
                                        <StackPanel Grid.Column="4">
                                            <TextBlock Text="Instant Switches" Foreground="{DynamicResource TxtPrimary}" FontSize="13.5" FontWeight="SemiBold" Margin="6,0,0,8"/>
                                            <CheckBox x:Name="Tog_GameMode" Style="{StaticResource PillSwitch}" Tag="GameMode" Content="Windows Game Mode"/>
                                            <CheckBox x:Name="Tog_DisableGameDvr" Style="{StaticResource PillSwitch}" Tag="DisableGameDvr" Content="Block Background Recording"/>
                                            <CheckBox x:Name="Tog_Hags" Style="{StaticResource PillSwitch}" Tag="Hags" Content="Hardware GPU Scheduling"/>
                                            <CheckBox x:Name="Tog_DisableMpo" Style="{StaticResource PillSwitch}" Tag="DisableMpo" Content="Fix DirectX Stutter (No MPO)"/>
                                            <CheckBox x:Name="Tog_DarkTheme" Style="{StaticResource PillSwitch}" Tag="DarkTheme" Content="Windows Dark Mode"/>
                                            <CheckBox x:Name="Tog_ShowFileExt" Style="{StaticResource PillSwitch}" Tag="ShowFileExt" Content="Show File Extensions"/>
                                            <CheckBox x:Name="Tog_DisableTransparency" Style="{StaticResource PillSwitch}" Tag="DisableTransparency" Content="Disable Transparency"/>
                                            <CheckBox x:Name="Tog_DisableBgApps" Style="{StaticResource PillSwitch}" Tag="DisableBgApps" Content="Stop Background Store Apps"/>
                                            <CheckBox x:Name="Tog_DisablePowerThrottle" Style="{StaticResource PillSwitch}" Tag="DisablePowerThrottle" Content="Disable Power Throttling"/>
                                            <CheckBox x:Name="Tog_DisableWinUpdate" Style="{StaticResource PillSwitch}" Tag="DisableWinUpdate" Content="Pause Windows Update"/>
                                            <CheckBox x:Name="Tog_DisableXboxSvc" Style="{StaticResource PillSwitch}" Tag="DisableXboxSvc" Content="Disable Xbox Services"/>
                                            <CheckBox x:Name="Tog_DisablePrint" Style="{StaticResource PillSwitch}" Tag="DisablePrint" Content="Disable Print Spooler"/>
                                            <CheckBox x:Name="Tog_DisableBluetooth" Style="{StaticResource PillSwitch}" Tag="DisableBluetooth" Content="Disable Bluetooth"/>
                                            <CheckBox x:Name="Tog_DisableRdp" Style="{StaticResource PillSwitch}" Tag="DisableRdp" Content="Disable Remote Desktop"/>
                                            <CheckBox x:Name="Tog_DisableSearch" Style="{StaticResource PillSwitch}" Tag="DisableSearch" Content="Disable Windows Search"/>
                                        </StackPanel>
                                    </Grid>
                                </ScrollViewer>
                            </Border>
                        </Grid>

                        <!-- ===================================================== -->
                        <!-- PAGE 3: NETWORK & VISUAL DNS SPEED LAB                -->
                        <!-- ===================================================== -->
                        <Grid x:Name="Page_Network" Visibility="Collapsed">
                            <ScrollViewer VerticalScrollBarVisibility="Auto">
                                <StackPanel Margin="0,0,6,6">
                                    <Grid Margin="0,0,0,12">
                                        <Grid.ColumnDefinitions>
                                            <ColumnDefinition Width="*"/>
                                            <ColumnDefinition Width="Auto"/>
                                        </Grid.ColumnDefinitions>
                                        <StackPanel Grid.Column="0">
                                            <TextBlock Text="Network &amp; Low-Ping Optimizer" Foreground="{DynamicResource TxtPrimary}" FontSize="18" FontWeight="SemiBold"/>
                                            <TextBlock Text="Removes Windows network lag, tests your ping &amp; jitter, and finds the fastest DNS server." Foreground="{DynamicResource TxtSecondary}" FontSize="12" Margin="0,2,0,0"/>
                                        </StackPanel>
                                        <StackPanel Grid.Column="1" Orientation="Horizontal" VerticalAlignment="Center">
                                            <Button x:Name="Btn_NetOpt" Content="Optimize Network" Style="{StaticResource PrimaryBtn}" Margin="0,0,8,0"/>
                                            <Button x:Name="Btn_NetPing" Content="Live Ping Test" Style="{StaticResource GrayBtn}" Margin="0,0,8,0"/>
                                            <Button x:Name="Btn_NetRepair" Content="Repair Network" Style="{StaticResource GrayBtn}"/>
                                        </StackPanel>
                                    </Grid>

                                    <Border Style="{StaticResource Card}" Margin="0,0,0,12">
                                        <Grid>
                                            <Grid.ColumnDefinitions>
                                                <ColumnDefinition Width="*"/>
                                                <ColumnDefinition Width="Auto"/>
                                            </Grid.ColumnDefinitions>
                                            <StackPanel Grid.Column="0">
                                                <TextBlock Text="DNS Speed Test &amp; 1-Click Switcher" Foreground="{DynamicResource TxtPrimary}" FontSize="14" FontWeight="SemiBold"/>
                                                <TextBlock x:Name="Net_BenchSummary" Text="Click Test Fastest DNS to see visual ping bars for each server, then click any card to switch." Foreground="{DynamicResource TxtSecondary}" FontSize="12" Margin="0,3,0,0"/>
                                            </StackPanel>
                                            <Button x:Name="Btn_NetBench" Grid.Column="1" Content="Test Fastest DNS" Style="{StaticResource PrimaryBtn}" VerticalAlignment="Center"/>
                                        </Grid>
                                    </Border>

                                    <UniformGrid Columns="3" Margin="-5,0,-5,0">
                                        <Button x:Name="Btn_Dns_Cloudflare" Style="{StaticResource CardBtn}">
                                            <StackPanel>
                                                <Grid Margin="0,0,0,6"><TextBlock Text="Cloudflare" Foreground="{DynamicResource TxtPrimary}" FontSize="13.5" FontWeight="SemiBold"/><TextBlock x:Name="DnsMs_Cloudflare" Text="-- ms" Foreground="{DynamicResource ToggleOnBrush}" FontSize="12" FontWeight="Bold" HorizontalAlignment="Right"/></Grid>
                                                <ProgressBar x:Name="DnsBar_Cloudflare" Style="{StaticResource VisualMeter}" Maximum="150" Value="0" Margin="0,0,0,5"/>
                                                <TextBlock Text="1.1.1.1 / 1.0.0.1" Foreground="{DynamicResource TxtMuted}" FontSize="11" FontFamily="Consolas"/>
                                            </StackPanel>
                                        </Button>
                                        <Button x:Name="Btn_Dns_Google" Style="{StaticResource CardBtn}">
                                            <StackPanel>
                                                <Grid Margin="0,0,0,6"><TextBlock Text="Google DNS" Foreground="{DynamicResource TxtPrimary}" FontSize="13.5" FontWeight="SemiBold"/><TextBlock x:Name="DnsMs_Google" Text="-- ms" Foreground="{DynamicResource ToggleOnBrush}" FontSize="12" FontWeight="Bold" HorizontalAlignment="Right"/></Grid>
                                                <ProgressBar x:Name="DnsBar_Google" Style="{StaticResource VisualMeter}" Maximum="150" Value="0" Margin="0,0,0,5"/>
                                                <TextBlock Text="8.8.8.8 / 8.8.4.4" Foreground="{DynamicResource TxtMuted}" FontSize="11" FontFamily="Consolas"/>
                                            </StackPanel>
                                        </Button>
                                        <Button x:Name="Btn_Dns_Quad9" Style="{StaticResource CardBtn}">
                                            <StackPanel>
                                                <Grid Margin="0,0,0,6"><TextBlock Text="Quad9" Foreground="{DynamicResource TxtPrimary}" FontSize="13.5" FontWeight="SemiBold"/><TextBlock x:Name="DnsMs_Quad9" Text="-- ms" Foreground="{DynamicResource ToggleOnBrush}" FontSize="12" FontWeight="Bold" HorizontalAlignment="Right"/></Grid>
                                                <ProgressBar x:Name="DnsBar_Quad9" Style="{StaticResource VisualMeter}" Maximum="150" Value="0" Margin="0,0,0,5"/>
                                                <TextBlock Text="9.9.9.9 / 149.112.112.112" Foreground="{DynamicResource TxtMuted}" FontSize="11" FontFamily="Consolas"/>
                                            </StackPanel>
                                        </Button>
                                        <Button x:Name="Btn_Dns_OpenDNS" Style="{StaticResource CardBtn}">
                                            <StackPanel>
                                                <Grid Margin="0,0,0,6"><TextBlock Text="OpenDNS" Foreground="{DynamicResource TxtPrimary}" FontSize="13.5" FontWeight="SemiBold"/><TextBlock x:Name="DnsMs_OpenDNS" Text="-- ms" Foreground="{DynamicResource ToggleOnBrush}" FontSize="12" FontWeight="Bold" HorizontalAlignment="Right"/></Grid>
                                                <ProgressBar x:Name="DnsBar_OpenDNS" Style="{StaticResource VisualMeter}" Maximum="150" Value="0" Margin="0,0,0,5"/>
                                                <TextBlock Text="208.67.222.222" Foreground="{DynamicResource TxtMuted}" FontSize="11" FontFamily="Consolas"/>
                                            </StackPanel>
                                        </Button>
                                        <Button x:Name="Btn_Dns_AdGuard" Style="{StaticResource CardBtn}">
                                            <StackPanel>
                                                <Grid Margin="0,0,0,6"><TextBlock Text="AdGuard DNS" Foreground="{DynamicResource TxtPrimary}" FontSize="13.5" FontWeight="SemiBold"/><TextBlock x:Name="DnsMs_AdGuard" Text="-- ms" Foreground="{DynamicResource ToggleOnBrush}" FontSize="12" FontWeight="Bold" HorizontalAlignment="Right"/></Grid>
                                                <ProgressBar x:Name="DnsBar_AdGuard" Style="{StaticResource VisualMeter}" Maximum="150" Value="0" Margin="0,0,0,5"/>
                                                <TextBlock Text="94.140.14.14 / 94.140.15.15" Foreground="{DynamicResource TxtMuted}" FontSize="11" FontFamily="Consolas"/>
                                            </StackPanel>
                                        </Button>
                                        <Button x:Name="Btn_Dns_AutoDHCP" Style="{StaticResource CardBtn}">
                                            <StackPanel>
                                                <Grid Margin="0,0,0,6"><TextBlock Text="Automatic (ISP)" Foreground="{DynamicResource TxtPrimary}" FontSize="13.5" FontWeight="SemiBold"/><TextBlock Text="Default" Foreground="{DynamicResource TxtMuted}" FontSize="11.5" HorizontalAlignment="Right"/></Grid>
                                                <TextBlock Text="Reset back to your router's automatic DNS settings." Foreground="{DynamicResource TxtMuted}" FontSize="11" TextWrapping="Wrap"/>
                                            </StackPanel>
                                        </Button>
                                    </UniformGrid>
                                </StackPanel>
                            </ScrollViewer>
                        </Grid>

                        <!-- ===================================================== -->
                        <!-- PAGE 4: CLEANER, POWER PLANS & WINDOWS REPAIR         -->
                        <!-- ===================================================== -->
                        <Grid x:Name="Page_Tools" Visibility="Collapsed">
                            <ScrollViewer VerticalScrollBarVisibility="Auto">
                                <StackPanel Margin="0,0,6,6">
                                    <TextBlock Text="Cleaner, Power Plans &amp; Repair" Foreground="{DynamicResource TxtPrimary}" FontSize="18" FontWeight="SemiBold" Margin="0,0,0,10"/>

                                    <!-- Visual Power Plan Chooser -->
                                    <TextBlock Text="Windows 10 Power Plan Switcher" Foreground="{DynamicResource TxtSecondary}" FontSize="12" FontWeight="SemiBold" Margin="0,0,0,6"/>
                                    <UniformGrid Columns="4" Margin="-5,0,-5,12">
                                        <Button x:Name="Btn_PlanDobbex" Style="{StaticResource CardBtn}">
                                            <StackPanel><TextBlock Text="DOBBEX Performance" Foreground="{DynamicResource TxtPrimary}" FontSize="13" FontWeight="SemiBold"/><TextBlock Text="Best speed &amp; balanced thermals" Foreground="{DynamicResource TxtMuted}" FontSize="11" Margin="0,3,0,0"/></StackPanel>
                                        </Button>
                                        <Button x:Name="Btn_PlanHigh" Style="{StaticResource CardBtn}">
                                            <StackPanel><TextBlock Text="High Performance" Foreground="{DynamicResource TxtPrimary}" FontSize="13" FontWeight="SemiBold"/><TextBlock Text="Built-in Windows fast mode" Foreground="{DynamicResource TxtMuted}" FontSize="11" Margin="0,3,0,0"/></StackPanel>
                                        </Button>
                                        <Button x:Name="Btn_PlanBalanced" Style="{StaticResource CardBtn}">
                                            <StackPanel><TextBlock Text="Balanced" Foreground="{DynamicResource TxtPrimary}" FontSize="13" FontWeight="SemiBold"/><TextBlock Text="Standard Windows default" Foreground="{DynamicResource TxtMuted}" FontSize="11" Margin="0,3,0,0"/></StackPanel>
                                        </Button>
                                        <Button x:Name="Btn_PlanSaver" Style="{StaticResource CardBtn}">
                                            <StackPanel><TextBlock Text="Power Saver" Foreground="{DynamicResource TxtPrimary}" FontSize="13" FontWeight="SemiBold"/><TextBlock Text="Maximum laptop battery life" Foreground="{DynamicResource TxtMuted}" FontSize="11" Margin="0,3,0,0"/></StackPanel>
                                        </Button>
                                    </UniformGrid>

                                    <UniformGrid Columns="2" Margin="-5,0,-5,0">
                                        <Border Style="{StaticResource Card}" Margin="5">
                                            <StackPanel>
                                                <TextBlock Text="Memory &amp; Junk Cleaner" Foreground="{DynamicResource TxtPrimary}" FontSize="14" FontWeight="SemiBold" Margin="0,0,0,4"/>
                                                <TextBlock Text="Clear background RAM, temporary files, crash dumps, and stale GPU shader caches." Foreground="{DynamicResource TxtSecondary}" FontSize="12" TextWrapping="Wrap" Margin="0,0,0,12"/>
                                                <WrapPanel>
                                                    <Button x:Name="Btn_ToolRam" Content="Free Up RAM Now" Style="{StaticResource PrimaryBtn}" Margin="0,0,8,8"/>
                                                    <Button x:Name="Btn_ToolClean" Content="Clean Temp &amp; Shaders" Style="{StaticResource GrayBtn}" Margin="0,0,8,8"/>
                                                    <Button x:Name="Btn_ToolCleanAll" Content="Deep Clean (+ Update Cache)" Style="{StaticResource GrayBtn}" Margin="0,0,8,8"/>
                                                </WrapPanel>
                                            </StackPanel>
                                        </Border>

                                        <Border Style="{StaticResource Card}" Margin="5">
                                            <StackPanel>
                                                <TextBlock Text="Windows 10 Health &amp; Repair" Foreground="{DynamicResource TxtPrimary}" FontSize="14" FontWeight="SemiBold" Margin="0,0,0,4"/>
                                                <TextBlock Text="Fix corrupt Windows files causing random stutters, check startup apps, or restore services." Foreground="{DynamicResource TxtSecondary}" FontSize="12" TextWrapping="Wrap" Margin="0,0,0,12"/>
                                                <WrapPanel>
                                                    <Button x:Name="Btn_ToolRepair" Content="Repair Windows (DISM + SFC)" Style="{StaticResource PrimaryBtn}" Margin="0,0,8,8"/>
                                                    <Button x:Name="Btn_ToolStartup" Content="Check Startup Apps" Style="{StaticResource GrayBtn}" Margin="0,0,8,8"/>
                                                    <Button x:Name="Btn_ToolUnblockHosts" Content="Remove Hosts Block" Style="{StaticResource GrayBtn}" Margin="0,0,8,8"/>
                                                    <Button x:Name="Btn_ToolRestoreSvcs" Content="Restore Services" Style="{StaticResource GrayBtn}" Margin="0,0,8,8"/>
                                                </WrapPanel>
                                            </StackPanel>
                                        </Border>
                                    </UniformGrid>
                                </StackPanel>
                            </ScrollViewer>
                        </Grid>

                        <!-- ===================================================== -->
                        <!-- PAGE 5: BACKUP & UNDO CENTER                          -->
                        <!-- ===================================================== -->
                        <Grid x:Name="Page_Backup" Visibility="Collapsed">
                            <ScrollViewer VerticalScrollBarVisibility="Auto">
                                <StackPanel Margin="0,0,6,6">
                                    <TextBlock Text="Backup &amp; Undo Center" Foreground="{DynamicResource TxtPrimary}" FontSize="18" FontWeight="SemiBold" Margin="0,0,0,4"/>
                                    <TextBlock Text="A System Restore Point and full settings snapshot are created automatically before any optimization." Foreground="{DynamicResource TxtSecondary}" FontSize="12" Margin="0,0,0,12"/>

                                    <Border Style="{StaticResource Card}">
                                        <StackPanel>
                                            <TextBlock Text="Saved Snapshots (C:\DobbexHex\Backups)" Foreground="{DynamicResource TxtPrimary}" FontSize="13.5" FontWeight="SemiBold" Margin="0,0,0,8"/>
                                            <TextBox x:Name="Bk_ListBox" IsReadOnly="True" AcceptsReturn="True" TextWrapping="Wrap"
                                                     Background="{DynamicResource BgSubtle}" Foreground="{DynamicResource TxtSecondary}" BorderBrush="{DynamicResource BorderHairline}" BorderThickness="1"
                                                     FontFamily="Consolas" FontSize="11.5" Padding="10" Height="150"
                                                     VerticalScrollBarVisibility="Auto" Margin="0,0,0,12"/>
                                            <WrapPanel>
                                                <Button x:Name="Btn_BkCreateRp" Content="Create Restore Point Now" Style="{StaticResource PrimaryBtn}" Margin="0,0,8,8"/>
                                                <Button x:Name="Btn_BkRestore" Content="Undo Last Backup" Style="{StaticResource GrayBtn}" Margin="0,0,8,8"/>
                                                <Button x:Name="Btn_BkFolder" Content="Open Backups Folder" Style="{StaticResource GrayBtn}" Margin="0,0,8,8"/>
                                                <Button x:Name="Btn_BkReset" Content="Reset ALL to Windows 10 Defaults" Style="{StaticResource DangerBtn}" Margin="0,0,8,8"/>
                                            </WrapPanel>
                                        </StackPanel>
                                    </Border>
                                </StackPanel>
                            </ScrollViewer>
                        </Grid>

                        <!-- ===================================================== -->
                        <!-- PAGE 6: TERMS OF USE & RISK DISCLAIMER                -->
                        <!-- ===================================================== -->
                        <Grid x:Name="Page_Terms" Visibility="Collapsed">
                            <ScrollViewer VerticalScrollBarVisibility="Auto">
                                <StackPanel Margin="0,0,6,6">
                                    <TextBlock Text="Terms of Use &amp; Risk Disclaimer" Foreground="{DynamicResource TxtPrimary}" FontSize="18" FontWeight="SemiBold" Margin="0,0,0,4"/>
                                    <TextBlock Text="Read before applying maximum or advanced Windows 10 optimizations." Foreground="{DynamicResource TxtSecondary}" FontSize="12" Margin="0,0,0,12"/>

                                    <Border Background="#2A2013" BorderBrush="#854D0E" BorderThickness="1" CornerRadius="8" Padding="14,12" Margin="0,0,0,12">
                                        <StackPanel>
                                            <TextBlock Text="USE AT YOUR OWN RISK - MAXIMUM OPTIMIZATION NOTICE" Foreground="#FBBF24" FontSize="13" FontWeight="Bold" Margin="0,0,0,4"/>
                                            <TextBlock Text="DOBBEX HEX Windows 10 Optimizer adjusts Windows registry settings, services, scheduled tasks, power plans, and network parameters to improve system speed and FPS. While designed to be safe and reversible, applying maximum or advanced optimizations (such as Maximum Services Trim, pausing Windows Update, or aggressive debloating) is done strictly at your own risk." Foreground="#F3F4F6" FontSize="12" TextWrapping="Wrap"/>
                                        </StackPanel>
                                    </Border>

                                    <UniformGrid Columns="2" Margin="-5,0,-5,12">
                                        <Border Style="{StaticResource Card}" Margin="5">
                                            <StackPanel>
                                                <TextBlock Text="1. System Optimizer Only (Not Overclocking)" Foreground="{DynamicResource TxtPrimary}" FontSize="13.5" FontWeight="SemiBold" Margin="0,0,0,6"/>
                                                <TextBlock Text="- Optimizes Windows 10 settings, power balance, and background load only.&#x0a;- Never overclocks CPU, GPU, or RAM and never changes voltages or BIOS.&#x0a;- Never modifies any game files or game executables." Foreground="{DynamicResource TxtSecondary}" FontSize="12" TextWrapping="Wrap"/>
                                            </StackPanel>
                                        </Border>
                                        <Border Style="{StaticResource Card}" Margin="5">
                                            <StackPanel>
                                                <TextBlock Text="2. Automatic Restore Point &amp; Rollback" Foreground="{DynamicResource TxtPrimary}" FontSize="13.5" FontWeight="SemiBold" Margin="0,0,0,6"/>
                                                <TextBlock Text="- Automatically creates a Windows System Restore Point before optimizing.&#x0a;- Saves a backup snapshot of every modified setting in C:\DobbexHex\Backups.&#x0a;- Core networking, audio, security, Store, and anti-cheat services stay protected." Foreground="{DynamicResource TxtSecondary}" FontSize="12" TextWrapping="Wrap"/>
                                            </StackPanel>
                                        </Border>
                                    </UniformGrid>

                                    <Border Style="{StaticResource Card}">
                                        <StackPanel>
                                            <TextBlock Text="3. Responsibility &amp; No Warranty" Foreground="{DynamicResource TxtPrimary}" FontSize="13.5" FontWeight="SemiBold" Margin="0,0,0,6"/>
                                            <TextBlock Text="Every Windows 10 PC, driver version, and software setup is unique. By clicking Smart Optimize or applying any tweak, you accept full responsibility for changes made to your system. DOBBEX HEX is provided 'AS IS' without warranty of any kind. Always save your work and keep backups of personal files before optimizing." Foreground="{DynamicResource TxtSecondary}" FontSize="11.5" TextWrapping="Wrap" Margin="0,0,0,12"/>
                                            <WrapPanel>
                                                <Button x:Name="Btn_TermsRp" Content="Create Restore Point Now" Style="{StaticResource PrimaryBtn}" Margin="0,0,8,0"/>
                                                <Button x:Name="Btn_TermsBackup" Content="Open Backup &amp; Undo" Style="{StaticResource GrayBtn}" Margin="0,0,8,0"/>
                                                <Button x:Name="Btn_TermsReset" Content="Reset to Windows Defaults" Style="{StaticResource DangerBtn}"/>
                                            </WrapPanel>
                                        </StackPanel>
                                    </Border>
                                </StackPanel>
                            </ScrollViewer>
                        </Grid>

                    </Grid>
                </Border>
            </Grid>

            <!-- LIVE OPTIMIZING CONSOLE (VISIBLE AT BOTTOM TO SHOW LIVE PROCESS & STATE) -->
            <Border x:Name="LogDrawer" Grid.Row="2" Background="{DynamicResource BgChrome}" BorderBrush="{DynamicResource BorderHairline}" BorderThickness="0,1,0,0" Padding="14,6,14,8" Visibility="Visible">
                <Grid x:Name="LogDrawerGrid" Height="108">
                    <Grid.RowDefinitions>
                        <RowDefinition Height="Auto"/>
                        <RowDefinition Height="*"/>
                    </Grid.RowDefinitions>
                    <Grid Grid.Row="0" Margin="0,0,0,5">
                        <Grid.ColumnDefinitions>
                            <ColumnDefinition Width="*"/>
                            <ColumnDefinition Width="Auto"/>
                        </Grid.ColumnDefinitions>
                        <StackPanel Grid.Column="0" Orientation="Horizontal" VerticalAlignment="Center">
                            <TextBlock Text="LIVE OPTIMIZING CONSOLE" Foreground="{DynamicResource TxtMuted}" FontSize="10.5" FontWeight="Bold" VerticalAlignment="Center" Margin="0,0,10,0"/>
                            <Border x:Name="Console_Pill" Background="#162336" BorderBrush="#264066" BorderThickness="1" CornerRadius="4" Padding="7,1.5" Margin="0,0,10,0">
                                <TextBlock x:Name="Console_State" Text="READY" Foreground="#38BDF8" FontSize="10" FontWeight="Bold"/>
                            </Border>
                            <TextBlock x:Name="Console_Step" Text="System loaded and ready." Foreground="{DynamicResource TxtSecondary}" FontSize="11" VerticalAlignment="Center" TextTrimming="CharacterEllipsis"/>
                        </StackPanel>
                        <StackPanel Grid.Column="1" Orientation="Horizontal" VerticalAlignment="Center">
                            <TextBlock x:Name="Console_Pct" Text="100%" Foreground="{DynamicResource ToggleOnBrush}" FontSize="11" FontWeight="Bold" VerticalAlignment="Center" Margin="0,0,10,0"/>
                            <Button x:Name="Btn_ClearLog" Content="Clear" Style="{StaticResource GrayBtn}" Padding="9,2" FontSize="10.5"/>
                        </StackPanel>
                    </Grid>
                    <TextBox x:Name="Log_Box" Grid.Row="1" IsReadOnly="True" AcceptsReturn="True" TextWrapping="Wrap"
                             Background="{DynamicResource BgSubtle}" Foreground="{DynamicResource TxtSecondary}" BorderBrush="{DynamicResource BorderHairline}" BorderThickness="1"
                             FontFamily="Consolas" FontSize="11" Padding="8,4" VerticalScrollBarVisibility="Auto"/>
                </Grid>
            </Border>

            <!-- FOOTER STATUS STRIP -->
            <Grid Grid.Row="3" Background="{DynamicResource BgChrome}">
                <Grid.RowDefinitions>
                    <RowDefinition Height="2.5"/>
                    <RowDefinition Height="*"/>
                </Grid.RowDefinitions>
                <ProgressBar x:Name="Prog_Bar" Grid.Row="0" Minimum="0" Maximum="100" Value="100"
                             Background="{DynamicResource BgSurface}" Foreground="{DynamicResource AccentBlue}" BorderThickness="0"/>
                <Grid Grid.Row="1" Margin="14,0,10,0">
                    <Grid.ColumnDefinitions>
                        <ColumnDefinition Width="*"/>
                        <ColumnDefinition Width="Auto"/>
                    </Grid.ColumnDefinitions>
                    <StackPanel Grid.Column="0" Orientation="Horizontal" VerticalAlignment="Center">
                        <Ellipse x:Name="Footer_Dot" Width="7" Height="7" Fill="#22C55E" Margin="0,0,8,0"/>
                        <TextBlock x:Name="Footer_Text" Text="Ready" Foreground="{DynamicResource TxtSecondary}" FontSize="11.5"/>
                    </StackPanel>
                    <StackPanel Grid.Column="1" Orientation="Horizontal" VerticalAlignment="Center">
                        <TextBlock Text="dobbexhex.com" Foreground="{DynamicResource TxtMuted}" FontSize="11" VerticalAlignment="Center" Margin="0,0,12,0"/>
                        <Button x:Name="Btn_ToggleLog" Content="Hide Console" Style="{StaticResource GrayBtn}" Padding="9,2.5" FontSize="11" Margin="0,0,6,0"/>
                        <Button x:Name="Btn_RestartPc" Content="Restart PC" Style="{StaticResource GrayBtn}" Padding="9,2.5" FontSize="11"/>
                    </StackPanel>
                </Grid>
            </Grid>
        </Grid>
    </Border>
</Window>
'@

    try {
        [xml]$xmlDoc = $xaml
        $reader = New-Object System.Xml.XmlNodeReader($xmlDoc)
        $window = [Windows.Markup.XamlReader]::Load($reader)
    } catch {
        Write-DobbexLog ("WPF UI load failed ({0}); switching to Console mode." -f $_.Exception.Message) 'WARN'
        return $false
    }

    # Responsive window sizing for 1366x768 @ 125% DPI through 4K screens
    try {
        $wa = [System.Windows.SystemParameters]::WorkArea
        if ($wa.Width -gt 0 -and $wa.Height -gt 0) {
            $window.Width  = [Math]::Max([double]880, [Math]::Min([double]1180, [Math]::Floor($wa.Width * 0.93)))
            $window.Height = [Math]::Max([double]560, [Math]::Min([double]750,  [Math]::Floor($wa.Height * 0.93)))
            if ($wa.Height -lt 680) {
                $ldg = $window.FindName('LogDrawerGrid')
                if ($null -ne $ldg) { $ldg.Height = 86 }
            }
        }
    } catch { }

    $ctrl = @{}
    $names = @(
        'RootBorder', 'Hdr_RestoreDot', 'Hdr_RestoreText', 'Hdr_OsText', 'Btn_ThemeToggle',
        'Btn_Minimize', 'Btn_MaxRestore', 'Btn_Close',
        'RailCol', 'Btn_ToggleRail', 'Btn_RailRefresh',
        'Lbl_Collapse', 'Lbl_Home', 'Lbl_Optimize', 'Lbl_Network', 'Lbl_Tools', 'Lbl_Backup', 'Lbl_Terms', 'Lbl_Refresh',
        'Nav_Home', 'Nav_Optimize', 'Nav_Network', 'Nav_Tools', 'Nav_Backup', 'Nav_Terms',
        'Page_Home', 'Page_Optimize', 'Page_Network', 'Page_Tools', 'Page_Backup', 'Page_Terms',
        'Home_ScoreArc', 'Home_ScoreNum', 'Home_ScoreGrade', 'Home_ProfileTitle', 'Home_ProfileBadge',
        'Home_HardwareLine', 'Home_DiffBanner', 'Home_DiffText',
        'Btn_SmartOptimize', 'Btn_HomeRefresh', 'Btn_HomeCustomize',
        'Meter_RamPct', 'Meter_RamBar', 'Meter_RamSub',
        'Meter_DiskPct', 'Meter_DiskBar', 'Meter_DiskSub',
        'Meter_ProcVal', 'Meter_ProcBar', 'Meter_ProcSub',
        'Meter_ScanMs', 'Meter_GpuName', 'Meter_PowerSub',
        'Home_CheckSummary',
        'ChkDot_0', 'ChkTitle_0', 'ChkStat_0', 'ChkHint_0',
        'ChkDot_1', 'ChkTitle_1', 'ChkStat_1', 'ChkHint_1',
        'ChkDot_2', 'ChkTitle_2', 'ChkStat_2', 'ChkHint_2',
        'ChkDot_3', 'ChkTitle_3', 'ChkStat_3', 'ChkHint_3',
        'ChkDot_4', 'ChkTitle_4', 'ChkStat_4', 'ChkHint_4',
        'ChkDot_5', 'ChkTitle_5', 'ChkStat_5', 'ChkHint_5',
        'Btn_QuickBg', 'Btn_QuickRam', 'Btn_QuickClean', 'Btn_QuickPlan',
        'Txt_SearchTweaks', 'Btn_ApplySelected', 'Btn_AutoPickBest', 'Btn_ClearSelected', 'Btn_UndoSelected',
        'Opt_PowerPlan', 'Opt_CpuOptimize', 'Opt_CpuPriority38', 'Opt_GpuOptimize', 'Opt_GpuMsiMode', 'Opt_GameModeDvr',
        'Opt_RamStorage', 'Opt_BackgroundReduce', 'Opt_NetworkOptimize', 'Opt_SafeDebloat', 'Opt_TelemetryPrivacy',
        'Opt_CleanShadersTemp', 'Opt_CleanWuCache', 'Opt_InputMouseKbUsb', 'Opt_VisualFpsTrim', 'Opt_ServicesSafe',
        'Opt_ServicesComp', 'Opt_HostsShield',
        'Tog_GameMode', 'Tog_DisableGameDvr', 'Tog_Hags', 'Tog_DisableMpo', 'Tog_DarkTheme', 'Tog_ShowFileExt',
        'Tog_DisableTransparency', 'Tog_DisableBgApps', 'Tog_DisablePowerThrottle', 'Tog_DisableWinUpdate',
        'Tog_DisableXboxSvc', 'Tog_DisablePrint', 'Tog_DisableBluetooth', 'Tog_DisableRdp', 'Tog_DisableSearch',
        'Btn_NetOpt', 'Btn_NetPing', 'Btn_NetRepair', 'Net_BenchSummary', 'Btn_NetBench',
        'Btn_Dns_Cloudflare', 'Btn_Dns_Google', 'Btn_Dns_Quad9', 'Btn_Dns_OpenDNS', 'Btn_Dns_AdGuard', 'Btn_Dns_AutoDHCP',
        'DnsMs_Cloudflare', 'DnsMs_Google', 'DnsMs_Quad9', 'DnsMs_OpenDNS', 'DnsMs_AdGuard',
        'DnsBar_Cloudflare', 'DnsBar_Google', 'DnsBar_Quad9', 'DnsBar_OpenDNS', 'DnsBar_AdGuard',
        'Btn_PlanDobbex', 'Btn_PlanHigh', 'Btn_PlanBalanced', 'Btn_PlanSaver',
        'Btn_ToolRam', 'Btn_ToolClean', 'Btn_ToolCleanAll',
        'Btn_ToolRepair', 'Btn_ToolStartup', 'Btn_ToolUnblockHosts', 'Btn_ToolRestoreSvcs',
        'Bk_ListBox', 'Btn_BkCreateRp', 'Btn_BkRestore', 'Btn_BkFolder', 'Btn_BkReset',
        'Btn_TermsRp', 'Btn_TermsBackup', 'Btn_TermsReset',
        'LogDrawer', 'LogDrawerGrid', 'Console_Pill', 'Console_State', 'Console_Step', 'Console_Pct',
        'Btn_ClearLog', 'Log_Box', 'Prog_Bar', 'Footer_Dot', 'Footer_Text', 'Btn_ToggleLog', 'Btn_RestartPc'
    )
    foreach ($n in $names) { $ctrl[$n] = $window.FindName($n) }

    $Script:WpfWindow            = $window
    $Script:WpfCtrl              = $ctrl
    $Script:SuppressToggleEvents = $false
    $Script:RailExpanded         = $true
    $Script:IsLightTheme         = $false

    $bc = New-Object System.Windows.Media.BrushConverter
    $brBlue   = $bc.ConvertFrom('#3B82F6')
    $brSky    = $bc.ConvertFrom('#38BDF8')
    $brGreen  = $bc.ConvertFrom('#22C55E')
    $brAmber  = $bc.ConvertFrom('#F59E0B')
    $brRed    = $bc.ConvertFrom('#EF4444')

    # Dark Graphite <-> Soft Slate Light Gray Theme Switcher (WCAG AA contrast in both themes)
    $applyTheme = {
        param([bool]$Light)
        $Script:IsLightTheme = $Light
        if ($Light) {
            $window.Resources['BgChrome']       = $bc.ConvertFrom('#E5E7EB')
            $window.Resources['BgCanvas']       = $bc.ConvertFrom('#F3F4F6')
            $window.Resources['BgSurface']      = $bc.ConvertFrom('#FFFFFF')
            $window.Resources['BgSubtle']       = $bc.ConvertFrom('#ECEEF2')
            $window.Resources['BgHover']        = $bc.ConvertFrom('#E2E6ED')
            $window.Resources['BorderHairline'] = $bc.ConvertFrom('#D1D5DB')
            $window.Resources['BorderStrong']   = $bc.ConvertFrom('#9CA3AF')
            $window.Resources['TxtPrimary']     = $bc.ConvertFrom('#111827')
            $window.Resources['TxtSecondary']   = $bc.ConvertFrom('#4B5563')
            $window.Resources['TxtMuted']       = $bc.ConvertFrom('#6B7280')
            $ctrl['Btn_ThemeToggle'].Content    = 'Dark Gray'
        } else {
            $window.Resources['BgChrome']       = $bc.ConvertFrom('#121417')
            $window.Resources['BgCanvas']       = $bc.ConvertFrom('#181B20')
            $window.Resources['BgSurface']      = $bc.ConvertFrom('#20242B')
            $window.Resources['BgSubtle']       = $bc.ConvertFrom('#15181D')
            $window.Resources['BgHover']        = $bc.ConvertFrom('#292F38')
            $window.Resources['BorderHairline'] = $bc.ConvertFrom('#2D333E')
            $window.Resources['BorderStrong']   = $bc.ConvertFrom('#3E4756')
            $window.Resources['TxtPrimary']     = $bc.ConvertFrom('#F3F4F6')
            $window.Resources['TxtSecondary']   = $bc.ConvertFrom('#9CA3AF')
            $window.Resources['TxtMuted']       = $bc.ConvertFrom('#6B7280')
            $ctrl['Btn_ThemeToggle'].Content    = 'Light Gray'
        }
    }
    $ctrl['Btn_ThemeToggle'].Add_Click({ & $applyTheme (-not $Script:IsLightTheme) })

    # Live Console State Badge Helper
    $setConsoleState = {
        param([string]$State, [string]$Step, [int]$Pct)
        try {
            $ctrl['Console_State'].Text = $State
            if ($Step) { $ctrl['Console_Step'].Text = $Step }
            $ctrl['Console_Pct'].Text   = ("{0}%" -f $Pct)
            switch ($State) {
                'OPTIMIZING' {
                    $ctrl['Console_Pill'].Background = $bc.ConvertFrom('#1E293B')
                    $ctrl['Console_State'].Foreground = $brSky
                }
                'DONE' {
                    $ctrl['Console_Pill'].Background = $bc.ConvertFrom('#132A1F')
                    $ctrl['Console_State'].Foreground = $brGreen
                }
                'ERROR' {
                    $ctrl['Console_Pill'].Background = $bc.ConvertFrom('#2E1A1D')
                    $ctrl['Console_State'].Foreground = $brRed
                }
                default {
                    $ctrl['Console_Pill'].Background = $bc.ConvertFrom('#162336')
                    $ctrl['Console_State'].Foreground = $brSky
                }
            }
        } catch { }
    }

    $appendLog = {
        param([string]$Line)
        try {
            $ctrl['Log_Box'].AppendText($Line + "`r`n")
            $ctrl['Log_Box'].ScrollToEnd()
        } catch { }
    }

    # ------------------------------------------------------------------
    # CIRCULAR SCORE RING + GRAPHICAL METERS + VISUAL CHECKUP RENDERER
    # ------------------------------------------------------------------
    $updateScoreRing = {
        param([int]$Score)
        try {
            $c = [Math]::Max(1, [Math]::Min(100, $Score))
            $deg = if ($c -ge 100) { 359.5 } else { ($c / 100.0) * 360.0 }
            $rad = ($deg - 90.0) * [Math]::PI / 180.0
            $cx = 56.0; $cy = 56.0; $r = 48.0
            $ex = $cx + ($r * [Math]::Cos($rad))
            $ey = $cy + ($r * [Math]::Sin($rad))

            $fig = New-Object System.Windows.Media.PathFigure
            $fig.StartPoint = New-Object System.Windows.Point($cx, ($cy - $r))
            $seg = New-Object System.Windows.Media.ArcSegment
            $seg.Point = New-Object System.Windows.Point($ex, $ey)
            $seg.Size  = New-Object System.Windows.Size($r, $r)
            $seg.IsLargeArc = ($deg -gt 180.0)
            $seg.SweepDirection = [System.Windows.Media.SweepDirection]::Clockwise
            $fig.Segments.Add($seg)
            $geom = New-Object System.Windows.Media.PathGeometry
            $geom.Figures.Add($fig)
            $ctrl['Home_ScoreArc'].Data = $geom

            $col = if ($Score -ge 90) { $brGreen } elseif ($Score -ge 75) { $brBlue } elseif ($Score -ge 55) { $brAmber } else { $brRed }
            $ctrl['Home_ScoreArc'].Stroke       = $col
            $ctrl['Home_ScoreGrade'].Foreground = $col
        } catch { }
    }

    $renderAll = {
        $p = $Script:SystemProfile
        $a = $Script:AiPlan
        if ($null -eq $p -or $null -eq $a) { return }

        if ($null -eq $Script:BaselineScore) {
            $Script:BaselineScore     = $a.HealthScore
            $Script:BaselineProcesses = $p.ProcessCount
            $Script:BaselineFreeRamMB = $p.RamFreeMB
        }

        $osTxt = if ($p.IsWin11) { "Win11 Build $($p.OsBuild)" } else { "Win10 $($p.OsDisplayVersion) (Build $($p.OsBuild))" }
        $ctrl['Hdr_OsText'].Text = $osTxt

        # Hero Card
        $ctrl['Home_ScoreNum'].Text      = [string]$a.HealthScore
        $ctrl['Home_ScoreGrade'].Text    = $a.ScoreGrade
        & $updateScoreRing $a.HealthScore
        $ctrl['Home_ProfileTitle'].Text  = $a.ProfileTitle
        $ctrl['Home_ProfileBadge'].Text  = $a.ProfileBadge
        $ctrl['Home_HardwareLine'].Text  = ("{0} ({1}, {2} Threads)  |  {3} ({4} GB)  |  {5} GB RAM  |  {6}" -f $p.Cpu.DisplayName, $p.Cpu.GenLabel, $p.Cpu.Threads, $p.PrimaryGpu.Name, $p.PrimaryGpu.VramGB, $p.RamTotalGB, $p.DiskType)

        # Before -> After Visual Boost Banner
        $sGain = $a.HealthScore - $Script:BaselineScore
        $pDrop = $Script:BaselineProcesses - $p.ProcessCount
        $rGain = $p.RamFreeMB - $Script:BaselineFreeRamMB
        if ($sGain -gt 0 -or $pDrop -gt 2 -or $rGain -ge 150) {
            $parts = New-Object System.Collections.Generic.List[string]
            if ($sGain -gt 0)   { $parts.Add(("Score: {0} -> {1} (+{2})" -f $Script:BaselineScore, $a.HealthScore, $sGain)) }
            if ($pDrop -gt 0)   { $parts.Add(("Background Processes: {0} -> {1} (-{2})" -f $Script:BaselineProcesses, $p.ProcessCount, $pDrop)) }
            if ($rGain -ge 100) { $parts.Add(("Free RAM: +{0} MB" -f $rGain)) }
            $ctrl['Home_DiffText'].Text       = ("BOOST ACTIVE  |  " + ($parts -join '   |   '))
            $ctrl['Home_DiffBanner'].Visibility = [System.Windows.Visibility]::Visible
        } else {
            $ctrl['Home_DiffBanner'].Visibility = [System.Windows.Visibility]::Collapsed
        }

        # 4 Graphical Resource Meters
        $ctrl['Meter_RamPct'].Text = ("{0}%" -f $p.RamUsedPct)
        $ctrl['Meter_RamBar'].Value = $p.RamUsedPct
        $ctrl['Meter_RamBar'].Foreground = if ($p.RamUsedPct -ge 80) { $brRed } elseif ($p.RamUsedPct -ge 65) { $brAmber } else { $brGreen }
        $ctrl['Meter_RamSub'].Text = ("{0} MB free of {1} GB" -f $p.RamFreeMB, $p.RamTotalGB)

        $ctrl['Meter_DiskPct'].Text = ("{0}%" -f $p.DiskUsedPct)
        $ctrl['Meter_DiskBar'].Value = $p.DiskUsedPct
        $ctrl['Meter_DiskBar'].Foreground = if ($p.DiskUsedPct -ge 88) { $brRed } elseif ($p.DiskUsedPct -ge 75) { $brAmber } else { $brBlue }
        $ctrl['Meter_DiskSub'].Text = ("{0} GB free  ({1})" -f $p.DiskFreeGB, $p.DiskType)

        $ctrl['Meter_ProcVal'].Text = ("{0} Active" -f $p.ProcessCount)
        $ctrl['Meter_ProcBar'].Value = [Math]::Min(220, $p.ProcessCount)
        $ctrl['Meter_ProcBar'].Foreground = if ($p.ProcessCount -ge 150) { $brAmber } else { $brGreen }
        $ctrl['Meter_ProcSub'].Text = if ($p.ProcessCount -ge 150) { 'Heavy background load' } elseif ($p.ProcessCount -ge 110) { 'Moderate background load' } else { 'Light & responsive' }

        $ctrl['Meter_ScanMs'].Text   = ("{0} ms" -f $p.ScanMs)
        $ctrl['Meter_GpuName'].Text  = $p.PrimaryGpu.Name
        $ctrl['Meter_PowerSub'].Text = ("{0}  |  {1}" -f $p.ActivePowerPlanName, $p.NetworkType)

        # 6 Visual Bottleneck Checkup Cards
        $bCnt = $a.BottleneckCount
        $ctrl['Home_CheckSummary'].Text = if ($bCnt -eq 0) { 'All 6 checks optimal' } else { ("{0} area(s) can be optimized" -f $bCnt) }
        $ctrl['Home_CheckSummary'].Foreground = if ($bCnt -eq 0) { $brGreen } else { $brAmber }

        for ($i = 0; $i -lt 6 -and $i -lt $a.Checks.Count; $i++) {
            $ck = $a.Checks[$i]
            $ctrl["ChkDot_$i"].Fill   = if ($ck.Ok) { $brGreen } else { $brAmber }
            $ctrl["ChkTitle_$i"].Text = $ck.Title
            $ctrl["ChkStat_$i"].Text  = $ck.Status
            $ctrl["ChkStat_$i"].Foreground = if ($ck.Ok) { $brGreen } else { $brAmber }
            $ctrl["ChkHint_$i"].Text  = $ck.Hint
        }

        # Sync 15 Instant Switches
        if ($null -ne $Script:ToggleStates) {
            $Script:SuppressToggleEvents = $true
            try {
                $ts = $Script:ToggleStates
                $ctrl['Tog_GameMode'].IsChecked             = [bool]$ts.GameMode
                $ctrl['Tog_DisableGameDvr'].IsChecked       = [bool]$ts.DisableGameDvr
                $ctrl['Tog_Hags'].IsChecked                 = [bool]$ts.Hags
                $ctrl['Tog_DisableMpo'].IsChecked           = [bool]$ts.DisableMpo
                $ctrl['Tog_DarkTheme'].IsChecked            = [bool]$ts.DarkTheme
                $ctrl['Tog_ShowFileExt'].IsChecked          = [bool]$ts.ShowFileExt
                $ctrl['Tog_DisableTransparency'].IsChecked  = [bool]$ts.DisableTransparency
                $ctrl['Tog_DisableBgApps'].IsChecked        = [bool]$ts.DisableBgApps
                $ctrl['Tog_DisablePowerThrottle'].IsChecked = [bool]$ts.DisablePowerThrottle
                $ctrl['Tog_DisableWinUpdate'].IsChecked     = [bool]$ts.DisableWinUpdate
                $ctrl['Tog_DisableXboxSvc'].IsChecked       = [bool]$ts.DisableXboxSvc
                $ctrl['Tog_DisablePrint'].IsChecked         = [bool]$ts.DisablePrint
                $ctrl['Tog_DisableBluetooth'].IsChecked     = [bool]$ts.DisableBluetooth
                $ctrl['Tog_DisableRdp'].IsChecked           = [bool]$ts.DisableRdp
                $ctrl['Tog_DisableSearch'].IsChecked        = [bool]$ts.DisableSearch
            } finally { $Script:SuppressToggleEvents = $false }
        }

        # Backup Snapshots List
        $bks = @(Get-DobbexBackupsList)
        if ($bks.Count -gt 0) {
            $ctrl['Bk_ListBox'].Text = (($bks | ForEach-Object { "{0}   ({1} KB)   {2}" -f $_.LastWriteTime.ToString('yyyy-MM-dd HH:mm'), [Math]::Round($_.Length / 1KB, 1), $_.Name }) -join "`r`n")
        } else {
            $ctrl['Bk_ListBox'].Text = 'No backup snapshots saved yet. DOBBEX HEX creates a Restore Point and backup automatically before optimizing.'
        }

        if ($Script:SessionRestorePointCreated) {
            $ctrl['Hdr_RestoreDot'].Fill  = $brGreen
            $ctrl['Hdr_RestoreText'].Text = 'Restore Point Saved'
        }
    }

    # ------------------------------------------------------------------
    # EXPLICIT-RETURN BACKGROUND RUNSPACE ENGINE (NON-BLOCKING & SAFE)
    # ------------------------------------------------------------------
    $Script:BgSync = [hashtable]::Synchronized(@{
        LogQueue     = (New-Object 'System.Collections.Concurrent.ConcurrentQueue[object]')
        Progress     = 100
        Status       = 'Ready'
        StateLabel   = 'READY'
        IsRunning    = $false
        Error        = $null
        Result       = $null
        Profile      = $Script:SystemProfile
        AiPlan       = $Script:AiPlan
        ActiveBackup = $Script:ActiveBackup
        ToggleStates = $Script:ToggleStates
        RpCreated    = $Script:SessionRestorePointCreated
        RpAttempted  = $Script:SessionRestorePointAttempted
        ActionCode   = ''
        ActionArg    = $null
        Config       = $null
    })
    $Script:BgRunspace = $null; $Script:BgPs = $null; $Script:BgHandle = $null; $Script:BgOnComplete = $null

    $Script:BgIss = [System.Management.Automation.Runspaces.InitialSessionState]::CreateDefault()
    foreach ($fn in @(Get-ChildItem -Path 'Function:\*-Dobbex*' -ErrorAction SilentlyContinue)) {
        try { $Script:BgIss.Commands.Add((New-Object System.Management.Automation.Runspaces.SessionStateFunctionEntry($fn.Name, $fn.Definition))) } catch { }
    }

    $Script:BgTimer = New-Object System.Windows.Threading.DispatcherTimer
    $Script:BgTimer.Interval = [TimeSpan]::FromMilliseconds(60)
    $Script:BgTimer.Add_Tick({
        $s = $Script:BgSync
        $n = 0; $ln = $null
        while ($n -lt 40 -and $s.LogQueue.TryDequeue([ref]$ln)) { & $appendLog ([string]$ln); $n++ }
        $ctrl['Prog_Bar'].Value   = $s.Progress
        $ctrl['Footer_Text'].Text = [string]$s.Status
        & $setConsoleState ([string]$s.StateLabel) ([string]$s.Status) ([int]$s.Progress)

        if ($null -ne $Script:BgHandle -and $Script:BgHandle.IsCompleted) {
            $Script:BgTimer.Stop()
            try { [void]$Script:BgPs.EndInvoke($Script:BgHandle) } catch { $s.Error = $_.Exception.Message; & $appendLog ("[ERROR] {0}" -f $_.Exception.Message) }
            try {
                foreach ($errRec in @($Script:BgPs.Streams.Error)) {
                    & $appendLog ("[WARN] {0}" -f $errRec.Exception.Message)
                }
            } catch { }
            try { $Script:BgPs.Dispose() } catch { }
            try { $Script:BgRunspace.Close(); $Script:BgRunspace.Dispose() } catch { }
            $Script:BgPs = $null; $Script:BgRunspace = $null; $Script:BgHandle = $null

            while ($s.LogQueue.TryDequeue([ref]$ln)) { & $appendLog ([string]$ln) }

            # Sync explicit state back to UI thread
            if ($null -ne $s.Profile)      { $Script:SystemProfile = $s.Profile }
            if ($null -ne $s.AiPlan)       { $Script:AiPlan        = $s.AiPlan }
            if ($null -ne $s.ToggleStates) { $Script:ToggleStates  = $s.ToggleStates }
            $Script:ActiveBackup = $s.ActiveBackup
            if ($s.RpAttempted)            { $Script:SessionRestorePointAttempted = $true }
            if ($s.RpCreated)              { $Script:SessionRestorePointCreated   = $true }

            $s.IsRunning = $false
            $ctrl['Prog_Bar'].Value = 100
            if ($s.Error) {
                $ctrl['Footer_Dot'].Fill  = $brAmber
                $ctrl['Footer_Text'].Text = ("Notice: {0}" -f $s.Error)
                & $setConsoleState 'ERROR' ([string]$s.Error) 100
            } else {
                $ctrl['Footer_Dot'].Fill  = $brGreen
                & $setConsoleState 'DONE' ([string]$s.Status) 100
            }

            $cb = $Script:BgOnComplete; $Script:BgOnComplete = $null
            if ($null -ne $cb) {
                try { & $cb $s.Result $s.Error $s.ActionArg } catch { & $appendLog ("[ERROR] UI update: {0}" -f $_.Exception.Message) }
            }
        }
    })

    $startBgJob = {
        param([string]$StatusText, [scriptblock]$Worker, $Arg = $null, [scriptblock]$OnComplete = $null)
        if ($Script:BgSync.IsRunning) {
            & $appendLog '[INFO] Another optimization is currently running. Please wait...'
            return
        }
        $s = $Script:BgSync
        $s.IsRunning = $true; $s.Error = $null; $s.Result = $null
        $s.Progress = 8; $s.Status = $StatusText; $s.StateLabel = 'OPTIMIZING'
        $s.Profile = $Script:SystemProfile; $s.AiPlan = $Script:AiPlan
        $s.ActiveBackup = $Script:ActiveBackup; $s.ToggleStates = $Script:ToggleStates
        $s.RpCreated = $Script:SessionRestorePointCreated; $s.RpAttempted = $Script:SessionRestorePointAttempted
        $s.ActionCode = $Worker.ToString(); $s.ActionArg = $Arg
        $s.Config = @{
            AppName = $Script:AppName; AppVersion = $Script:AppVersion; BaseDir = $Script:BaseDir
            BackupDir = $Script:BackupDir; LogDir = $Script:LogDir; SessionStamp = $Script:SessionStamp
            LogFile = $Script:LogFile; ProtectedServices = $Script:ProtectedServices
        }

        $Script:BgOnComplete = $OnComplete
        $ctrl['Footer_Dot'].Fill  = $brBlue
        $ctrl['Footer_Text'].Text = $StatusText
        $ctrl['Prog_Bar'].Value   = 8
        $ctrl['LogDrawer'].Visibility = [System.Windows.Visibility]::Visible
        $ctrl['Btn_ToggleLog'].Content = 'Hide Console'
        & $setConsoleState 'OPTIMIZING' $StatusText 8

        $rs = [System.Management.Automation.Runspaces.RunspaceFactory]::CreateRunspace($Script:BgIss)
        $rs.Open()
        $rs.SessionStateProxy.SetVariable('Sync', $s)
        $ps = [System.Management.Automation.PowerShell]::Create()
        $ps.Runspace = $rs

        $wrapper = @'
Set-StrictMode -Off
$ErrorActionPreference = 'Continue'
$c = $Sync.Config
$Script:AppName = $c.AppName; $Script:AppVersion = $c.AppVersion
$Script:BaseDir = $c.BaseDir; $Script:BackupDir = $c.BackupDir
$Script:LogDir  = $c.LogDir;  $Script:SessionStamp = $c.SessionStamp
$Script:LogFile = $c.LogFile; $Script:ProtectedServices = $c.ProtectedServices
$Script:SystemProfile = $Sync.Profile; $Script:AiPlan = $Sync.AiPlan
$Script:ActiveBackup  = $Sync.ActiveBackup; $Script:ToggleStates = $Sync.ToggleStates
$Script:SessionRestorePointCreated   = [bool]$Sync.RpCreated
$Script:SessionRestorePointAttempted = [bool]$Sync.RpAttempted
$Script:ProgressSuppressed = $false
$Script:UiLogCallback  = { param([string]$L, [string]$Lv) $Sync.LogQueue.Enqueue($L) }
$Script:UiProgCallback = { param([int]$P, [string]$St) $Sync.Progress = $P; if ($St) { $Sync.Status = $St } }
try {
    $sb = [scriptblock]::Create($Sync.ActionCode)
    $res = (& $sb $Sync.ActionArg)
    $Sync.Result = $res
    # Explicit state extraction (never relies on implicit SessionStateFunctionEntry scope!)
    if ($null -ne $res -and $null -ne $res.PSObject.Properties['Profile'] -and $null -ne $res.Profile) {
        $Sync.Profile = $res.Profile
    } else {
        $Sync.Profile = Get-DobbexSystemProfile
    }
    if ($null -ne $res -and $null -ne $res.PSObject.Properties['AiPlan'] -and $null -ne $res.AiPlan) {
        $Sync.AiPlan = $res.AiPlan
    } elseif ($null -ne $Sync.Profile) {
        $Sync.AiPlan = Invoke-DobbexAiAnalysis -Profile $Sync.Profile
    }
    if ($null -ne $res -and $null -ne $res.PSObject.Properties['ToggleStates'] -and $null -ne $res.ToggleStates) {
        $Sync.ToggleStates = $res.ToggleStates
    } else {
        $Sync.ToggleStates = Get-DobbexLiveToggleStates
    }
} catch {
    $Sync.Error = $_.Exception.Message
    $Sync.LogQueue.Enqueue(("[ERROR] {0}" -f $_.Exception.Message))
} finally {
    $Sync.ActiveBackup = $Script:ActiveBackup
    $Sync.RpCreated    = $Script:SessionRestorePointCreated
    $Sync.RpAttempted  = $Script:SessionRestorePointAttempted
}
'@
        [void]$ps.AddScript($wrapper)
        $Script:BgRunspace = $rs; $Script:BgPs = $ps
        $Script:BgHandle   = $ps.BeginInvoke()
        $Script:BgTimer.Start()
    }

    # ------------------------------------------------------------------
    # NAVIGATION, CHROME & INTERACTIONS
    # ------------------------------------------------------------------
    $navItems = @(
        @{ Btn = 'Nav_Home';     Page = 'Page_Home' },
        @{ Btn = 'Nav_Optimize'; Page = 'Page_Optimize' },
        @{ Btn = 'Nav_Network';  Page = 'Page_Network' },
        @{ Btn = 'Nav_Tools';    Page = 'Page_Tools' },
        @{ Btn = 'Nav_Backup';   Page = 'Page_Backup' },
        @{ Btn = 'Nav_Terms';    Page = 'Page_Terms' }
    )
    $switchPage = {
        param([string]$Target)
        foreach ($it in $navItems) {
            $on = ($it.Page -eq $Target)
            $ctrl[$it.Page].Visibility = if ($on) { [System.Windows.Visibility]::Visible } else { [System.Windows.Visibility]::Collapsed }
            $ctrl[$it.Btn].Background  = if ($on) { $window.Resources['BgHover'] } else { [System.Windows.Media.Brushes]::Transparent }
            $ctrl[$it.Btn].BorderBrush = if ($on) { $brBlue } else { [System.Windows.Media.Brushes]::Transparent }
            $ctrl[$it.Btn].Foreground  = if ($on) { $window.Resources['TxtPrimary'] } else { $window.Resources['TxtSecondary'] }
        }
    }
    foreach ($it in $navItems) {
        $b = $ctrl[$it.Btn]; $b.Tag = $it.Page
        $b.Add_Click({ param($s, $e) & $switchPage ([string]$s.Tag) })
    }

    $railLabels = @('Lbl_Collapse', 'Lbl_Home', 'Lbl_Optimize', 'Lbl_Network', 'Lbl_Tools', 'Lbl_Backup', 'Lbl_Terms', 'Lbl_Refresh')
    $ctrl['Btn_ToggleRail'].Add_Click({
        $Script:RailExpanded = -not $Script:RailExpanded
        $ctrl['RailCol'].Width = if ($Script:RailExpanded) { New-Object System.Windows.GridLength(188) } else { New-Object System.Windows.GridLength(56) }
        $vis = if ($Script:RailExpanded) { [System.Windows.Visibility]::Visible } else { [System.Windows.Visibility]::Collapsed }
        foreach ($rl in $railLabels) { $ctrl[$rl].Visibility = $vis }
    })

    $ctrl['Btn_Minimize'].Add_Click({ $window.WindowState = [System.Windows.WindowState]::Minimized })
    $ctrl['Btn_MaxRestore'].Add_Click({
        $window.WindowState = if ($window.WindowState -eq [System.Windows.WindowState]::Maximized) { [System.Windows.WindowState]::Normal } else { [System.Windows.WindowState]::Maximized }
    })
    $ctrl['Btn_Close'].Add_Click({ $window.Close() })
    $window.Add_StateChanged({
        $ctrl['RootBorder'].Margin = if ($window.WindowState -eq [System.Windows.WindowState]::Maximized) { New-Object System.Windows.Thickness(7) } else { New-Object System.Windows.Thickness(0) }
    })
    $window.Add_Closing({
        try { $Script:BgTimer.Stop() } catch { }
        try { if ($null -ne $Script:BgPs)       { $Script:BgPs.Stop(); $Script:BgPs.Dispose() } } catch { }
        try { if ($null -ne $Script:BgRunspace) { $Script:BgRunspace.Close(); $Script:BgRunspace.Dispose() } } catch { }
    })
    $window.Add_Closed({
        # Restore parent PowerShell console cleanly on exit
        Set-DobbexConsoleWindowVisibility -Visible $true
    })

    $ctrl['Btn_ToggleLog'].Add_Click({
        if ($ctrl['LogDrawer'].Visibility -eq [System.Windows.Visibility]::Visible) {
            $ctrl['LogDrawer'].Visibility = [System.Windows.Visibility]::Collapsed
            $ctrl['Btn_ToggleLog'].Content = 'Show Console'
        } else {
            $ctrl['LogDrawer'].Visibility = [System.Windows.Visibility]::Visible
            $ctrl['Btn_ToggleLog'].Content = 'Hide Console'
        }
    })
    $ctrl['Btn_ClearLog'].Add_Click({ $ctrl['Log_Box'].Clear() })
    $ctrl['Btn_RestartPc'].Add_Click({
        $ans = [System.Windows.MessageBox]::Show('Restart Windows 10 now to finish applying all optimizations?', 'DOBBEX HEX - Windows 10 Optimizer', 'YesNo', 'Question')
        if ($ans -eq 'Yes') { Start-Process -FilePath 'shutdown.exe' -ArgumentList '/r /t 3' }
    })

    # Instant Local Refresh (~40ms - zero lag!)
    $doInstantRefresh = {
        $Script:SystemProfile = Get-DobbexSystemProfile
        $Script:AiPlan        = Invoke-DobbexAiAnalysis -Profile $Script:SystemProfile
        $Script:ToggleStates  = Get-DobbexLiveToggleStates
        & $renderAll
        $msg = ("Stats refreshed in {0} ms  |  Score: {1}/100 ({2})" -f $Script:SystemProfile.ScanMs, $Script:AiPlan.HealthScore, $Script:AiPlan.ScoreGrade)
        $ctrl['Footer_Text'].Text = $msg
        & $setConsoleState 'READY' $msg 100
        & $appendLog ("[{0}] [OK] {1}" -f (Get-Date -Format 'HH:mm:ss'), $msg)
    }
    $ctrl['Btn_HomeRefresh'].Add_Click($doInstantRefresh)
    $ctrl['Btn_RailRefresh'].Add_Click($doInstantRefresh)

    # Optimize Checkboxes & Instant Switches
    $optBoxes = @(
        'Opt_PowerPlan', 'Opt_CpuOptimize', 'Opt_CpuPriority38', 'Opt_GpuOptimize', 'Opt_GpuMsiMode', 'Opt_GameModeDvr',
        'Opt_RamStorage', 'Opt_BackgroundReduce', 'Opt_NetworkOptimize', 'Opt_SafeDebloat', 'Opt_TelemetryPrivacy',
        'Opt_CleanShadersTemp', 'Opt_CleanWuCache', 'Opt_InputMouseKbUsb', 'Opt_VisualFpsTrim', 'Opt_ServicesSafe',
        'Opt_ServicesComp', 'Opt_HostsShield'
    )
    $togBoxes = @(
        'Tog_GameMode', 'Tog_DisableGameDvr', 'Tog_Hags', 'Tog_DisableMpo', 'Tog_DarkTheme', 'Tog_ShowFileExt',
        'Tog_DisableTransparency', 'Tog_DisableBgApps', 'Tog_DisablePowerThrottle', 'Tog_DisableWinUpdate',
        'Tog_DisableXboxSvc', 'Tog_DisablePrint', 'Tog_DisableBluetooth', 'Tog_DisableRdp', 'Tog_DisableSearch'
    )

    $updateOptCount = {
        $c = 0
        foreach ($b in $optBoxes) { if ($ctrl[$b].IsChecked -eq $true) { $c++ } }
        $ctrl['Btn_ApplySelected'].Content = ("Apply Selected ({0})" -f $c)
    }
    foreach ($b in $optBoxes) { $ctrl[$b].Add_Click({ & $updateOptCount }) }

    $pickBest = {
        foreach ($b in $optBoxes) { $ctrl[$b].IsChecked = $false }
        foreach ($b in @('Opt_PowerPlan', 'Opt_CpuOptimize', 'Opt_CpuPriority38', 'Opt_GpuOptimize', 'Opt_GpuMsiMode', 'Opt_GameModeDvr', 'Opt_RamStorage', 'Opt_BackgroundReduce', 'Opt_NetworkOptimize', 'Opt_SafeDebloat', 'Opt_TelemetryPrivacy', 'Opt_CleanShadersTemp', 'Opt_InputMouseKbUsb', 'Opt_ServicesSafe')) {
            $ctrl[$b].IsChecked = $true
        }
        if ($null -ne $Script:AiPlan -and $Script:AiPlan.AggressiveVisuals) { $ctrl['Opt_VisualFpsTrim'].IsChecked = $true }
        & $updateOptCount
    }

    foreach ($tb in $togBoxes) {
        $ctrl[$tb].Add_Click({
            param($sender, $e)
            if ($Script:SuppressToggleEvents) { return }
            $k = [string]$sender.Tag
            $v = ($sender.IsChecked -eq $true)
            & $startBgJob ("Updating switch: {0}..." -f $k) {
                param($arg)
                Set-DobbexLiveToggle -ToggleKey $arg.K -Enabled $arg.V
            } ([PSCustomObject]@{ K = $k; V = $v }) {
                param($res, $err, $a)
                & $renderAll
                if (-not $err) { $ctrl['Footer_Text'].Text = ("Updated switch: {0}" -f $a.K) }
            }
        })
    }

    # Live Search Filter on Optimize Page
    $ctrl['Txt_SearchTweaks'].Add_GotFocus({ if ($ctrl['Txt_SearchTweaks'].Text -eq 'Search options...') { $ctrl['Txt_SearchTweaks'].Text = '' } })
    $ctrl['Txt_SearchTweaks'].Add_LostFocus({ if ([string]::IsNullOrWhiteSpace($ctrl['Txt_SearchTweaks'].Text)) { $ctrl['Txt_SearchTweaks'].Text = 'Search options...' } })
    $ctrl['Txt_SearchTweaks'].Add_TextChanged({
        $q = $ctrl['Txt_SearchTweaks'].Text
        if ($q -eq 'Search options...') { $q = '' }
        $q = $q.Trim().ToLower()
        foreach ($b in $optBoxes) {
            $sp = $ctrl[$b].Content
            $txt = ''
            if ($sp -is [System.Windows.Controls.StackPanel]) {
                foreach ($ch in $sp.Children) { if ($ch -is [System.Windows.Controls.TextBlock]) { $txt += ' ' + $ch.Text } }
            } else { $txt = [string]$sp }
            $ctrl[$b].Visibility = if (-not $q -or $txt.ToLower().Contains($q)) { [System.Windows.Visibility]::Visible } else { [System.Windows.Visibility]::Collapsed }
        }
        foreach ($tb in $togBoxes) {
            $ctrl[$tb].Visibility = if (-not $q -or ([string]$ctrl[$tb].Content).ToLower().Contains($q)) { [System.Windows.Visibility]::Visible } else { [System.Windows.Visibility]::Collapsed }
        }
    })

    # Home Page Button Handlers
    $ctrl['Btn_HomeCustomize'].Add_Click({ & $pickBest; & $switchPage 'Page_Optimize' })
    $ctrl['Btn_SmartOptimize'].Add_Click({
        & $startBgJob 'Running Smart Optimize (Auto Restore Point + Full Windows 10 Balance)...' {
            param($arg)
            return (Invoke-DobbexAiAutoOptimize)
        } $null {
            param($res, $err)
            & $renderAll
            if ($null -ne $res -and -not $err) {
                [System.Windows.MessageBox]::Show(
                    ("DOBBEX HEX Smart Optimize Complete!`r`n`r`nPC Score: {0}/100 -> {1}/100`r`nBackground Processes: {2} -> {3}`r`nFree RAM: {4} MB -> {5} MB`r`n`r`nA System Restore Point & backup snapshot were saved automatically.`r`nRestart Windows 10 to activate all improvements." -f $res.ScoreBefore, $res.ScoreAfter, $res.ProcsBefore, $res.ProcsAfter, $res.RamFreeBefore, $res.RamFreeAfter),
                    'DOBBEX HEX - Windows 10 Optimizer', 'OK', 'Information'
                ) | Out-Null
            }
        }
    })

    $ctrl['Btn_QuickBg'].Add_Click({
        & $startBgJob 'Trimming background apps & processes...' {
            param($arg)
            return (Invoke-DobbexBackgroundReduce)
        } $null {
            param($res, $err)
            & $renderAll
            if ($null -ne $res -and -not $err) { $ctrl['Footer_Text'].Text = ("Background processes: {0} -> {1} | Freed ~{2} MB RAM" -f $res.ProcsBefore, $res.ProcsAfter, $res.FreedMB) }
        }
    })
    $ctrl['Btn_QuickRam'].Add_Click({
        & $startBgJob 'Freeing standby RAM...' {
            param($arg)
            return (Invoke-DobbexLiveRamClean)
        } $null {
            param($res, $err)
            & $renderAll
            if (-not $err) { $ctrl['Footer_Text'].Text = ("Freed ~{0} MB of standby RAM." -f $res) }
        }
    })
    $ctrl['Btn_QuickClean'].Add_Click({
        & $startBgJob 'Cleaning temp files & GPU shader caches...' {
            param($arg)
            return (Invoke-DobbexJunkCleaner)
        } $null {
            param($res, $err)
            & $renderAll
            if (-not $err) { $ctrl['Footer_Text'].Text = ("Cleanup finished ({0} MB freed)." -f $res) }
        }
    })
    $ctrl['Btn_QuickPlan'].Add_Click({
        & $startBgJob 'Activating DOBBEX Performance Power Plan...' {
            param($arg)
            Invoke-DobbexPowerPlan | Out-Null
        } $null {
            param($res, $err)
            & $renderAll
            if (-not $err) { $ctrl['Footer_Text'].Text = 'DOBBEX Performance Power Plan activated.' }
        }
    })

    # Optimize Page Action Handlers
    $ctrl['Btn_AutoPickBest'].Add_Click({ & $pickBest; $ctrl['Footer_Text'].Text = 'Best Windows 10 optimizations picked for your PC hardware.' })
    $ctrl['Btn_ClearSelected'].Add_Click({ foreach ($b in $optBoxes) { $ctrl[$b].IsChecked = $false }; & $updateOptCount })
    $ctrl['Btn_ApplySelected'].Add_Click({
        $sel = New-Object System.Collections.Generic.List[string]
        foreach ($b in $optBoxes) { if ($ctrl[$b].IsChecked -eq $true) { $sel.Add([string]$ctrl[$b].Tag) } }
        if ($sel.Count -eq 0) { $ctrl['Footer_Text'].Text = 'Select at least one option (or click Auto-Pick Best).'; return }
        & $startBgJob ("Applying {0} selected optimization(s)..." -f $sel.Count) {
            param($keys)
            return (Invoke-DobbexSelectedTweaks -SelectedKeys $keys)
        } (@($sel)) {
            param($res, $err)
            & $renderAll
            if (-not $err) { $ctrl['Footer_Text'].Text = ("Optimizations complete! New Score: {0}/100" -f $Script:AiPlan.HealthScore) }
        }
    })

    $doUndoBackup = {
        $ans = [System.Windows.MessageBox]::Show('Undo changes using your latest DOBBEX HEX backup snapshot?', 'DOBBEX HEX - Undo Backup', 'YesNo', 'Question')
        if ($ans -eq 'Yes') {
            & $startBgJob 'Restoring settings from latest backup...' {
                param($arg)
                Restore-DobbexFromBackup | Out-Null
            } $null {
                param($res, $err)
                & $renderAll
                if (-not $err) { $ctrl['Footer_Text'].Text = 'Backup restored. Restart PC to finish.' }
            }
        }
    }
    $ctrl['Btn_UndoSelected'].Add_Click($doUndoBackup)
    $ctrl['Btn_BkRestore'].Add_Click($doUndoBackup)

    # Network & Visual DNS Cards
    $ctrl['Btn_NetOpt'].Add_Click({
        & $startBgJob 'Optimizing Windows 10 network stack...' { param($arg) Invoke-DobbexNetworkOptimize } $null {
            param($res, $err); & $renderAll; if (-not $err) { $ctrl['Footer_Text'].Text = 'Network optimized for lower ping.' }
        }
    })
    $ctrl['Btn_NetPing'].Add_Click({
        & $startBgJob 'Testing live ping & jitter...' { param($arg) Test-DobbexGamingPing } $null {
            param($res, $err); if (-not $err) { $ctrl['Footer_Text'].Text = 'Ping test complete (see console below).' }
        }
    })
    $ctrl['Btn_NetRepair'].Add_Click({
        & $startBgJob 'Repairing network & flushing DNS...' { param($arg) Repair-DobbexNetworkStack } $null {
            param($res, $err); if (-not $err) { $ctrl['Footer_Text'].Text = 'Network stack repaired.' }
        }
    })
    $ctrl['Btn_NetBench'].Add_Click({
        & $startBgJob 'Testing DNS speeds...' { param($arg) return @(Test-DobbexDnsLatency) } $null {
            param($res, $err)
            if ($null -ne $res) {
                $best = $null
                foreach ($r in @($res)) {
                    $msCtrl  = "DnsMs_$($r.Name)"
                    $barCtrl = "DnsBar_$($r.Name)"
                    if ($ctrl.ContainsKey($msCtrl) -and $null -ne $ctrl[$msCtrl]) { $ctrl[$msCtrl].Text = $r.Status }
                    if ($ctrl.ContainsKey($barCtrl) -and $null -ne $ctrl[$barCtrl]) {
                        $val = if ($r.AvgMs -lt 999) { [Math]::Min(150, $r.AvgMs) } else { 150 }
                        $ctrl[$barCtrl].Value = $val
                        $ctrl[$barCtrl].Foreground = if ($r.AvgMs -le 25) { $brGreen } elseif ($r.AvgMs -le 60) { $brBlue } else { $brAmber }
                    }
                    if ($null -eq $best -and $r.AvgMs -lt 999) { $best = $r }
                }
                if ($null -ne $best) {
                    $ctrl['Net_BenchSummary'].Text = ("Fastest DNS right now: {0} ({1}) at {2} ms. Click its card below to switch." -f $best.Name, $best.Primary, $best.AvgMs)
                }
            }
            if (-not $err) { $ctrl['Footer_Text'].Text = 'DNS speed test finished.' }
        }
    })

    foreach ($d in @(@{B='Btn_Dns_Cloudflare';P='Cloudflare'}, @{B='Btn_Dns_Google';P='Google'}, @{B='Btn_Dns_Quad9';P='Quad9'}, @{B='Btn_Dns_OpenDNS';P='OpenDNS'}, @{B='Btn_Dns_AdGuard';P='AdGuard'}, @{B='Btn_Dns_AutoDHCP';P='AutoDHCP'})) {
        $btn = $ctrl[$d.B]; $btn.Tag = $d.P
        $btn.Add_Click({
            param($s, $e)
            $prov = [string]$s.Tag
            & $startBgJob ("Switching DNS to {0}..." -f $prov) { param($p) Set-DobbexDnsProvider -Provider $p } $prov {
                param($res, $err, $a); if (-not $err) { $ctrl['Footer_Text'].Text = ("DNS switched to {0}." -f $a) }
            }
        })
    }

    # Cleaner, Power Plans & Repair Handlers
    foreach ($pl in @(@{B='Btn_PlanDobbex';P='DOBBEX'}, @{B='Btn_PlanHigh';P='HighPerformance'}, @{B='Btn_PlanBalanced';P='Balanced'}, @{B='Btn_PlanSaver';P='PowerSaver'})) {
        $btn = $ctrl[$pl.B]; $btn.Tag = $pl.P
        $btn.Add_Click({
            param($s, $e)
            $pr = [string]$s.Tag
            & $startBgJob ("Switching Power Plan to {0}..." -f $pr) { param($x) Set-DobbexPowerPlanPreset -Preset $x | Out-Null } $pr {
                param($res, $err, $a); & $renderAll; if (-not $err) { $ctrl['Footer_Text'].Text = ("Power Plan switched to {0}." -f $a) }
            }
        })
    }
    $ctrl['Btn_ToolRam'].Add_Click({ $ctrl['Btn_QuickRam'].RaiseEvent((New-Object System.Windows.RoutedEventArgs([System.Windows.Controls.Primitives.ButtonBase]::ClickEvent))) })
    $ctrl['Btn_ToolClean'].Add_Click({ $ctrl['Btn_QuickClean'].RaiseEvent((New-Object System.Windows.RoutedEventArgs([System.Windows.Controls.Primitives.ButtonBase]::ClickEvent))) })
    $ctrl['Btn_ToolCleanAll'].Add_Click({
        & $startBgJob 'Running Deep Clean (+ Update Cache)...' { param($arg) return (Invoke-DobbexJunkCleaner -IncludeWindowsUpdateCache) } $null {
            param($res, $err); & $renderAll; if (-not $err) { $ctrl['Footer_Text'].Text = ("Deep clean freed {0} MB." -f $res) }
        }
    })
    $ctrl['Btn_ToolRepair'].Add_Click({
        & $startBgJob 'Repairing Windows 10 files (DISM + SFC)...' { param($arg) Invoke-DobbexSystemRepair } $null {
            param($res, $err); if (-not $err) { $ctrl['Footer_Text'].Text = 'Windows integrity repair complete.' }
        }
    })
    $ctrl['Btn_ToolStartup'].Add_Click({
        & $startBgJob 'Checking startup programs...' { param($arg) Get-DobbexStartupAudit | Out-Null } $null {
            param($res, $err); if (-not $err) { $ctrl['Footer_Text'].Text = 'Startup check complete (see console below).' }
        }
    })
    $ctrl['Btn_ToolUnblockHosts'].Add_Click({
        & $startBgJob 'Removing telemetry hosts block...' { param($arg) Remove-DobbexTelemetryHosts | Out-Null } $null {
            param($res, $err); if (-not $err) { $ctrl['Footer_Text'].Text = 'Telemetry hosts block removed.' }
        }
    })
    $ctrl['Btn_ToolRestoreSvcs'].Add_Click({
        & $startBgJob 'Restoring default Windows 10 services...' { param($arg) Restore-DobbexDefaultServices } $null {
            param($res, $err); & $renderAll; if (-not $err) { $ctrl['Footer_Text'].Text = 'Default services restored.' }
        }
    })

    # Backup & Terms Handlers
    $doRestorePt = {
        & $startBgJob 'Creating Windows System Restore Point...' { param($arg) return (New-DobbexRestorePoint -Description 'DOBBEX_HEX_ManualPoint') } $null {
            param($res, $err); & $renderAll
            $ctrl['Footer_Text'].Text = if ($res) { 'System Restore Point created.' } else { 'Restore Point finished with notice (see console).' }
        }
    }
    $ctrl['Btn_BkCreateRp'].Add_Click($doRestorePt)
    $ctrl['Btn_TermsRp'].Add_Click($doRestorePt)
    $ctrl['Btn_TermsBackup'].Add_Click({ & $switchPage 'Page_Backup' })
    $ctrl['Btn_BkFolder'].Add_Click({ Initialize-DobbexFolders; try { Start-Process -FilePath 'explorer.exe' -ArgumentList $Script:BaseDir } catch { } })

    $doFactoryReset = {
        $ans = [System.Windows.MessageBox]::Show('Reset ALL DOBBEX HEX tweaks back to safe Windows 10 defaults?', 'DOBBEX HEX - Reset Defaults', 'YesNo', 'Warning')
        if ($ans -eq 'Yes') {
            & $startBgJob 'Resetting to Windows 10 defaults...' { param($arg) return (Reset-DobbexWindowsDefaults) } $null {
                param($res, $err); & $renderAll; if (-not $err) { $ctrl['Footer_Text'].Text = 'Windows 10 defaults restored. Restart recommended.' }
            }
        }
    }
    $ctrl['Btn_BkReset'].Add_Click($doFactoryReset)
    $ctrl['Btn_TermsReset'].Add_Click($doFactoryReset)

    # Populate UI IMMEDIATELY BEFORE showing window -> opens with 100% real data, NEVER stuck on Scanning!
    & $switchPage 'Page_Home'
    & $renderAll
    $initMsg = ("Ready ({0} ms scan)  |  Score: {1}/100 ({2})  |  {3} Active Processes" -f $initProfile.ScanMs, $initAi.HealthScore, $initAi.ScoreGrade, $initProfile.ProcessCount)
    $ctrl['Footer_Text'].Text = $initMsg
    & $setConsoleState 'READY' $initMsg 100
    & $appendLog ("[{0}] [OK] DOBBEX HEX Windows 10 Optimizer v{1} ready ({2} ms)." -f (Get-Date -Format 'HH:mm:ss'), $Script:AppVersion, $initProfile.ScanMs)
    & $appendLog ("[{0}] [SAFE] System Optimizer only (no overclocking, no game file changes). Automatic Restore Point enabled." -f (Get-Date -Format 'HH:mm:ss'))

    # Hide background PowerShell window cleanly while WPF desktop window is open
    Set-DobbexConsoleWindowVisibility -Visible $false
    try {
        [void]$window.ShowDialog()
    } finally {
        Set-DobbexConsoleWindowVisibility -Visible $true
    }
    return $true
}

# ==============================================================================
# SECTION 7: CONSOLE TUI FALLBACK (-CLI)
# ==============================================================================

function Start-DobbexConsoleTui {
    $Script:UiLogCallback = $null; $Script:UiProgCallback = $null
    while ($true) {
        $p = Get-DobbexSystemProfile
        $a = Invoke-DobbexAiAnalysis -Profile $p
        Clear-Host
        try { $Host.UI.RawUI.WindowTitle = 'DOBBEX HEX - Windows 10 Optimizer' } catch { }
        Write-Host ''
        Write-Host '  DOBBEX HEX  |  WINDOWS 10 OPTIMIZER v4.0  |  dobbexhex.com' -ForegroundColor White
        Write-Host '  --------------------------------------------------------------------' -ForegroundColor DarkGray
        Write-Host ("  PC     : {0} ({1}) | {2} ({3} GB)" -f $p.Cpu.DisplayName, $p.Cpu.GenLabel, $p.PrimaryGpu.Name, $p.PrimaryGpu.VramGB) -ForegroundColor Gray
        Write-Host ("  STATUS : RAM {0}% Used ({1} MB Free) | Disk {2}% ({3}) | {4} Procs" -f $p.RamUsedPct, $p.RamFreeMB, $p.DiskUsedPct, $p.DiskType, $p.ProcessCount) -ForegroundColor Gray
        Write-Host ("  SCORE  : {0}/100 ({1})  |  Scan: {2} ms  |  Auto Restore Point ON" -f $a.HealthScore, $a.ScoreGrade, $p.ScanMs) -ForegroundColor Cyan
        Write-Host '  --------------------------------------------------------------------' -ForegroundColor DarkGray
        Write-Host '  [1] Smart Optimize (1-Click Full Windows 10 Balance)' -ForegroundColor Green
        Write-Host '  [2] Trim Background Processes & Free RAM' -ForegroundColor White
        Write-Host '  [3] Activate DOBBEX Performance Power Plan' -ForegroundColor White
        Write-Host '  [4] Optimize Graphics, Game Mode & Disable DVR' -ForegroundColor White
        Write-Host '  [5] Optimize Network & Test Fastest DNS' -ForegroundColor White
        Write-Host '  [6] Clean Junk, Temp & GPU Shader Caches' -ForegroundColor White
        Write-Host '  [7] Undo Last Backup   |   [8] Reset to Windows 10 Defaults' -ForegroundColor Yellow
        Write-Host '  [9] View Terms & Risk  |   [0] Exit' -ForegroundColor DarkGray
        Write-Host ''
        $sel = (Read-Host '  Select').Trim()
        switch ($sel) {
            '1' { Invoke-DobbexAiAutoOptimize | Out-Null; Read-Host '  Press ENTER' | Out-Null }
            '2' { Invoke-DobbexBackgroundReduce | Out-Null; Read-Host '  Press ENTER' | Out-Null }
            '3' { Invoke-DobbexPowerPlan | Out-Null; Read-Host '  Press ENTER' | Out-Null }
            '4' { Invoke-DobbexGpuOptimize; Read-Host '  Press ENTER' | Out-Null }
            '5' { Invoke-DobbexNetworkOptimize; Test-DobbexDnsLatency | Out-Null; Read-Host '  Press ENTER' | Out-Null }
            '6' { Invoke-DobbexJunkCleaner | Out-Null; Read-Host '  Press ENTER' | Out-Null }
            '7' { Restore-DobbexFromBackup | Out-Null; Read-Host '  Press ENTER' | Out-Null }
            '8' { Reset-DobbexWindowsDefaults | Out-Null; Read-Host '  Press ENTER' | Out-Null }
            '9' {
                Write-Host ''
                Write-Host '  TERMS: Use at your own risk, especially maximum optimizations.' -ForegroundColor Yellow
                Write-Host '  This is a Windows 10 Optimizer only (not overclocking, no game changes).' -ForegroundColor Gray
                Read-Host '  Press ENTER' | Out-Null
            }
            '0' { return }
        }
    }
}

# ==============================================================================
# SECTION 8: MAIN ENTRYPOINT
# ==============================================================================

if (-not (Invoke-DobbexSelfElevate)) { return }
Initialize-DobbexFolders

if ($AutoAI) { Invoke-DobbexAiAutoOptimize | Out-Null; return }
if ($CLI)    { Start-DobbexConsoleTui; return }

if (-not (Start-DobbexWpfGui)) {
    Start-DobbexConsoleTui
}
