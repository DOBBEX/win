<#
.SYNOPSIS
    DOBBEX HEX - Windows 10 Ultimate Gaming & Performance Optimizer
.DESCRIPTION
    Hardware-aware, AI-assisted Windows 10 gaming and latency optimization suite.
    Designed to run directly via: irm https://dobbexhex.com/win10 | iex
    Features hybrid Neon Cyber-Hex WPF GUI with automatic Console TUI fallback.
    Wi-Fi, Audio, Windows Defender, Store/Xbox, and Anti-Cheat safe by design.
.PARAMETER CLI
    Force the interactive Neon Cyber-Hex Console TUI instead of the WPF GUI.
.PARAMETER AutoAI
    Automatically run the AI Hardware Analysis and Safe Auto-Optimization in console mode.
.PARAMETER NoElevation
    Skip automatic Administrator UAC elevation check (intended for dry-run inspection only).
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
# SECTION 1: CONFIGURATION, CONSTANTS & SAFE BOOTSTRAPPER
# ==============================================================================

$Script:AppName         = 'DOBBEX HEX'
$Script:AppSubtitle     = 'WINDOWS 10 ULTIMATE GAMING & PERFORMANCE ENGINE'
$Script:AppVersion      = '2.0.0'
$Script:AppWebsite      = 'https://dobbexhex.com'
$Script:RemoteUrl       = 'https://dobbexhex.com/win10'
$Script:BaseDir         = Join-Path $env:SystemDrive 'DobbexHex'
$Script:BackupDir       = Join-Path $Script:BaseDir 'Backups'
$Script:LogDir          = Join-Path $Script:BaseDir 'Logs'
$Script:SessionStamp    = (Get-Date -Format 'yyyyMMdd_HHmmss')
$Script:LogFile         = Join-Path $Script:LogDir ("dobbex_win10_{0}.log" -f $Script:SessionStamp)
$Script:ActiveBackup    = $null
$Script:SystemProfile   = $null
$Script:AiPlan          = $null
$Script:UiMode          = 'CLI'
$Script:UiLogCallback   = $null
$Script:UiProgCallback  = $null
$Script:UiPumpCallback  = $null
$Script:IsBusy          = $false

# Hardcoded immutable safety shield: these services can NEVER be disabled by DOBBEX HEX.
# Protects Wi-Fi, Networking, Audio, Anti-Cheats, Security, and Core Windows stability.
$Script:ProtectedServices = @(
    'WlanSvc', 'NlaSvc', 'Netman', 'Dhcp', 'Dnscache', 'nsi', 'WinHttpAutoProxySvc',
    'NetProfm', 'BFE', 'MpsSvc', 'W32Time', 'AudioSrv', 'AudioEndpointBuilder',
    'RpcSs', 'RpcEptMapper', 'DcomLaunch', 'PlugPlay', 'Power', 'ProfSvc',
    'CryptSvc', 'EventLog', 'EventSystem', 'LSM', 'SamSs', 'Schedule',
    'SystemEventsBroker', 'UserManager', 'BrokerInfrastructure', 'CoreMessagingRegistrar',
    'WinDefend', 'WdNisSvc', 'SecurityHealthService', 'Sense', 'mpssvc',
    'vgc', 'vgk', 'EasyAntiCheat', 'EasyAntiCheat_EOS', 'BEService', 'FACEIT',
    'PnkBstrA', 'PnkBstrB', 'Richochet', 'nvlddmkm', 'amdkmdag', 'igfxCUIService2.0.0.0'
)

# Enforce TLS 1.2 for PowerShell 5.1 web operations
try {
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
} catch { }

function Test-DobbexAdmin {
    try {
        $identity  = [Security.Principal.WindowsIdentity]::GetCurrent()
        $principal = New-Object Security.Principal.WindowsPrincipal($identity)
        return $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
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
    Write-Host '  [DOBBEX HEX] Requesting UAC elevation...' -ForegroundColor Yellow

    $psExe = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    if (-not (Test-Path -LiteralPath $psExe)) {
        $psExe = 'powershell.exe'
    }

    $flagList = New-Object System.Collections.Generic.List[string]
    if ($CLI)    { $flagList.Add('-CLI') }
    if ($AutoAI) { $flagList.Add('-AutoAI') }
    $flagStr = ($flagList -join ' ')

    try {
        if ($PSCommandPath -and (Test-Path -LiteralPath $PSCommandPath)) {
            $argLine = "-NoProfile -ExecutionPolicy Bypass -STA -File `"$PSCommandPath`""
            if ($flagStr) { $argLine = "$argLine $flagStr" }
            Start-Process -FilePath $psExe -Verb RunAs -ArgumentList $argLine | Out-Null
        } else {
            $innerCmd = "[Net.ServicePointManager]::SecurityProtocol=[Net.SecurityProtocolType]::Tls12; & ([scriptblock]::Create((irm '$($Script:RemoteUrl)')))"
            if ($flagStr) { $innerCmd = "$innerCmd $flagStr" }
            $argLine = "-NoProfile -ExecutionPolicy Bypass -STA -Command `"$innerCmd`""
            Start-Process -FilePath $psExe -Verb RunAs -ArgumentList $argLine | Out-Null
        }
        return $false
    } catch {
        Write-Host ''
        Write-Host '  [ERROR] Elevation cancelled or blocked by UAC.' -ForegroundColor Red
        Write-Host '  Please open PowerShell as Administrator and run again:' -ForegroundColor White
        Write-Host ("    irm {0} | iex" -f $Script:RemoteUrl) -ForegroundColor Cyan
        Write-Host ''
        return $false
    }
}

function Initialize-DobbexFolders {
    foreach ($dir in @($Script:BaseDir, $Script:BackupDir, $Script:LogDir)) {
        if (-not (Test-Path -LiteralPath $dir)) {
            try { New-Item -Path $dir -ItemType Directory -Force | Out-Null } catch { }
        }
    }
}

function Invoke-DobbexUiPump {
    if ($null -ne $Script:UiPumpCallback) {
        try { & $Script:UiPumpCallback } catch { }
    }
}

function Write-DobbexLog {
    param(
        [Parameter(Mandatory = $true)][string]$Message,
        [ValidateSet('INFO', 'OK', 'WARN', 'ERROR', 'AI', 'SAFE', 'STEP')][string]$Level = 'INFO'
    )

    $ts = Get-Date -Format 'HH:mm:ss'
    $formatted = "[{0}] [{1}] {2}" -f $ts, $Level, $Message

    try {
        Add-Content -LiteralPath $Script:LogFile -Value $formatted -Encoding ASCII -ErrorAction SilentlyContinue
    } catch { }

    if ($null -ne $Script:UiLogCallback) {
        try { & $Script:UiLogCallback $formatted $Level } catch { }
        Invoke-DobbexUiPump
    } else {
        $color = 'Gray'
        switch ($Level) {
            'OK'    { $color = 'Green' }
            'WARN'  { $color = 'Yellow' }
            'ERROR' { $color = 'Red' }
            'AI'    { $color = 'Cyan' }
            'SAFE'  { $color = 'Magenta' }
            'STEP'  { $color = 'White' }
        }
        Write-Host ("  {0}" -f $formatted) -ForegroundColor $color
    }
}

function Set-DobbexProgress {
    param(
        [int]$Percent = 0,
        [string]$Status = ''
    )
    if ($Percent -lt 0)   { $Percent = 0 }
    if ($Percent -gt 100) { $Percent = 100 }
    if ($null -ne $Script:UiProgCallback) {
        try { & $Script:UiProgCallback $Percent $Status } catch { }
        Invoke-DobbexUiPump
    }
}

# Run an external process asynchronously while pumping the WPF message loop so the GUI stays responsive
function Invoke-DobbexProcess {
    param(
        [Parameter(Mandatory = $true)][string]$FilePath,
        [string]$Arguments = '',
        [int]$TimeoutSeconds = 90
    )

    $result = [PSCustomObject]@{
        ExitCode = -1
        StdOut   = ''
        StdErr   = ''
        TimedOut = $false
    }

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

        $outTask = $proc.StandardOutput.ReadToEndAsync()
        $errTask = $proc.StandardError.ReadToEndAsync()
        $deadline = (Get-Date).AddSeconds($TimeoutSeconds)

        while (-not $proc.HasExited) {
            if ((Get-Date) -gt $deadline) {
                try { $proc.Kill() } catch { }
                $result.TimedOut = $true
                break
            }
            Invoke-DobbexUiPump
            Start-Sleep -Milliseconds 40
        }

        if (-not $result.TimedOut) {
            $proc.WaitForExit(2000) | Out-Null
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
# SECTION 2: BACKUP, RESTORE POINT & SAFE REGISTRY/SERVICE PRIMITIVES
# ==============================================================================

function Start-DobbexBackupSession {
    param([string]$Label = 'AutoSnapshot')

    if ($null -ne $Script:ActiveBackup) {
        return $Script:ActiveBackup
    }

    $activeScheme = ''
    try {
        $pcOut = (Invoke-DobbexProcess -FilePath 'powercfg.exe' -Arguments '/getactivescheme' -TimeoutSeconds 10).StdOut
        if ($pcOut -match '([0-9a-fA-F]{8}-(?:[0-9a-fA-F]{4}-){3}[0-9a-fA-F]{12})') {
            $activeScheme = $Matches[1]
        }
    } catch { }

    $dnsSnap = @()
    try {
        $upAdapters = @(Get-NetAdapter -ErrorAction SilentlyContinue | Where-Object { $_.Status -eq 'Up' })
        foreach ($ad in $upAdapters) {
            $dnsCfg = Get-DnsClientServerAddress -InterfaceIndex $ad.ifIndex -AddressFamily IPv4 -ErrorAction SilentlyContinue
            $dnsSnap += [PSCustomObject]@{
                InterfaceAlias = $ad.Name
                InterfaceIndex = $ad.ifIndex
                Addresses      = @($dnsCfg.ServerAddresses)
            }
        }
    } catch { }

    $Script:ActiveBackup = [PSCustomObject]@{
        Version          = $Script:AppVersion
        CreatedAt        = (Get-Date -Format 'yyyy-MM-dd HH:mm:ss')
        Label            = $Label
        OriginalPowerPlan = $activeScheme
        Registry         = @{}
        Services         = @{}
        DnsServers       = $dnsSnap
        HostsModified    = $false
        FilePath         = (Join-Path $Script:BackupDir ("backup_{0}_{1}.json" -f $Script:SessionStamp, ($Label -replace '[^A-Za-z0-9_-]', '')))
    }

    return $Script:ActiveBackup
}

function Save-DobbexBackup {
    if ($null -eq $Script:ActiveBackup) { return }
    try {
        Initialize-DobbexFolders
        $json = $Script:ActiveBackup | ConvertTo-Json -Depth 6
        Set-Content -LiteralPath $Script:ActiveBackup.FilePath -Value $json -Encoding ASCII -Force
    } catch {
        Write-DobbexLog ("Could not write backup snapshot: {0}" -f $_.Exception.Message) 'WARN'
    }
}

function Record-DobbexRegistryBackup {
    param(
        [string]$Path,
        [string]$Name
    )
    $bk = Start-DobbexBackupSession
    $id = "{0}||{1}" -f $Path, $Name
    if ($bk.Registry.ContainsKey($id)) { return }

    $exists = $false
    $val    = $null
    $kind   = 'None'

    try {
        if (Test-Path -LiteralPath $Path) {
            $item = Get-Item -LiteralPath $Path -ErrorAction Stop
            $valNames = @($item.GetValueNames())
            if ($valNames -contains $Name) {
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
        Path   = $Path
        Name   = $Name
        Exists = $exists
        Kind   = $kind
        Value  = $val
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
        Write-DobbexLog ("Registry write failed [{0}\{1}]: {2}" -f $Path, $Name, $_.Exception.Message) 'WARN'
        return $false
    }
}

function Remove-DobbexRegistryValue {
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [Parameter(Mandatory = $true)][string]$Name
    )
    try {
        Record-DobbexRegistryBackup -Path $Path -Name $Name
        if (Test-Path -LiteralPath $Path) {
            Remove-ItemProperty -LiteralPath $Path -Name $Name -Force -ErrorAction SilentlyContinue
        }
        return $true
    } catch {
        return $false
    }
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
        Write-DobbexLog ("SAFETY SHIELD: Blocked attempt to disable protected service '{0}'." -f $Name) 'SAFE'
        return $false
    }

    $svc = Get-Service -Name $Name -ErrorAction SilentlyContinue
    if ($null -eq $svc) {
        return $false
    }

    try {
        $bk = Start-DobbexBackupSession
        if (-not $bk.Services.ContainsKey($Name)) {
            $cimSvc = Get-CimInstance -ClassName Win32_Service -Filter ("Name='{0}'" -f ($Name -replace "'", "''")) -ErrorAction SilentlyContinue
            $origMode = if ($null -ne $cimSvc) { $cimSvc.StartMode } else { 'Manual' }
            if ($origMode -eq 'Auto') { $origMode = 'Automatic' }
            $bk.Services[$Name] = [PSCustomObject]@{
                Name      = $Name
                StartMode = $origMode
                WasRunning = ($svc.Status -eq 'Running')
            }
        }

        Set-Service -Name $Name -StartupType $StartupType -ErrorAction Stop

        if ($StopNow -and $svc.Status -ne 'Stopped') {
            Stop-Service -Name $Name -Force -NoWait -ErrorAction SilentlyContinue
        }
        if ($StartNow -and $svc.Status -ne 'Running') {
            Start-Service -Name $Name -ErrorAction SilentlyContinue
        }
        return $true
    } catch {
        # Fallback to direct Start DWORD registry update if SCM blocks Set-Service
        try {
            $svcKey = "HKLM:\SYSTEM\CurrentControlSet\Services\$Name"
            if (Test-Path -LiteralPath $svcKey) {
                $startVal = switch ($StartupType) {
                    'Automatic' { 2 }
                    'Manual'    { 3 }
                    'Disabled'  { 4 }
                }
                Set-DobbexRegistry -Path $svcKey -Name 'Start' -Value $startVal -Type DWord | Out-Null
                return $true
            }
        } catch { }
        return $false
    }
}

function Set-DobbexScheduledTaskState {
    param(
        [Parameter(Mandatory = $true)][string]$TaskPath,
        [Parameter(Mandatory = $true)][string]$TaskName,
        [bool]$Disable = $true
    )
    try {
        $task = Get-ScheduledTask -TaskPath $TaskPath -TaskName $TaskName -ErrorAction SilentlyContinue
        if ($null -eq $task) { return $false }
        if ($Disable) {
            if ($task.State -ne 'Disabled') {
                Disable-ScheduledTask -TaskPath $TaskPath -TaskName $TaskName -ErrorAction SilentlyContinue | Out-Null
            }
        } else {
            Enable-ScheduledTask -TaskPath $TaskPath -TaskName $TaskName -ErrorAction SilentlyContinue | Out-Null
        }
        return $true
    } catch {
        return $false
    }
}

function New-DobbexRestorePoint {
    param([string]$Description = 'DOBBEX_HEX_PreOptimize')

    Write-DobbexLog 'Creating Windows System Restore Point...' 'STEP'
    Set-DobbexProgress -Percent 10 -Status 'Preparing System Restore Point...'
    try {
        # Ensure System Restore is enabled on the OS drive and bypass the 24-hour creation cooldown safely
        $srKey = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\SystemRestore'
        if (Test-Path -LiteralPath $srKey) {
            New-ItemProperty -LiteralPath $srKey -Name 'SystemRestorePointCreationFrequency' -Value 0 -PropertyType DWord -Force -ErrorAction SilentlyContinue | Out-Null
        }
        Enable-ComputerRestore -Drive ($env:SystemDrive + '\') -ErrorAction SilentlyContinue

        $cmd = "Checkpoint-Computer -Description '$Description' -RestorePointType 'MODIFY_SETTINGS' -ErrorAction Stop"
        $res = Invoke-DobbexProcess -FilePath 'powershell.exe' -Arguments ("-NoProfile -ExecutionPolicy Bypass -Command `"{0}`"" -f $cmd) -TimeoutSeconds 90

        if ($res.ExitCode -eq 0) {
            Write-DobbexLog ("System Restore Point '{0}' created successfully." -f $Description) 'OK'
            return $true
        } else {
            Write-DobbexLog ("System Restore Point skipped/warned (Volume Shadow Copy may be restricted): {0}" -f ($res.StdErr.Trim())) 'WARN'
            return $false
        }
    } catch {
        Write-DobbexLog ("System Restore Point warning: {0}" -f $_.Exception.Message) 'WARN'
        return $false
    }
}

function Get-DobbexLatestBackup {
    if (-not (Test-Path -LiteralPath $Script:BackupDir)) { return $null }
    $files = @(Get-ChildItem -LiteralPath $Script:BackupDir -Filter 'backup_*.json' -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending)
    if ($files.Count -gt 0) { return $files[0] }
    return $null
}

function Restore-DobbexFromBackup {
    param([string]$BackupPath = '')

    if (-not $BackupPath) {
        $latest = Get-DobbexLatestBackup
        if ($null -eq $latest) {
            Write-DobbexLog 'No DOBBEX HEX backup snapshot found in C:\DobbexHex\Backups.' 'WARN'
            return $false
        }
        $BackupPath = $latest.FullName
    }

    Write-DobbexLog ("Restoring system settings from backup: {0}" -f (Split-Path $BackupPath -Leaf)) 'STEP'
    Set-DobbexProgress -Percent 10 -Status 'Loading backup snapshot...'

    try {
        $raw = Get-Content -LiteralPath $BackupPath -Raw -Encoding ASCII -ErrorAction Stop
        $data = $raw | ConvertFrom-Json -ErrorAction Stop

        # 1. Restore Registry keys
        if ($null -ne $data.Registry) {
            $regProps = @($data.Registry.PSObject.Properties)
            $total = [Math]::Max(1, $regProps.Count)
            $idx = 0
            foreach ($prop in $regProps) {
                $idx++
                $entry = $prop.Value
                try {
                    if ($entry.Exists -eq $true) {
                        if (-not (Test-Path -LiteralPath $entry.Path)) {
                            New-Item -Path $entry.Path -Force -ErrorAction SilentlyContinue | Out-Null
                        }
                        $valToWrite = $entry.Value
                        if ($entry.Kind -eq 'Binary' -and $null -ne $valToWrite) {
                            $valToWrite = [Convert]::FromBase64String([string]$valToWrite)
                        }
                        New-ItemProperty -LiteralPath $entry.Path -Name $entry.Name -Value $valToWrite -PropertyType $entry.Kind -Force -ErrorAction SilentlyContinue | Out-Null
                    } else {
                        if (Test-Path -LiteralPath $entry.Path) {
                            Remove-ItemProperty -LiteralPath $entry.Path -Name $entry.Name -Force -ErrorAction SilentlyContinue
                        }
                    }
                } catch { }
                if (($idx % 10) -eq 0) {
                    Set-DobbexProgress -Percent (10 + [int](($idx / $total) * 45)) -Status ("Restoring registry ({0}/{1})..." -f $idx, $total)
                }
            }
            Write-DobbexLog ("Restored {0} registry values." -f $regProps.Count) 'OK'
        }

        # 2. Restore Services
        Set-DobbexProgress -Percent 65 -Status 'Restoring services...'
        if ($null -ne $data.Services) {
            $svcProps = @($data.Services.PSObject.Properties)
            foreach ($prop in $svcProps) {
                $s = $prop.Value
                try {
                    $mode = [string]$s.StartMode
                    if ($mode -notin @('Automatic', 'Manual', 'Disabled')) { $mode = 'Manual' }
                    Set-Service -Name $s.Name -StartupType $mode -ErrorAction SilentlyContinue
                    if ($s.WasRunning -eq $true) {
                        Start-Service -Name $s.Name -ErrorAction SilentlyContinue
                    }
                } catch { }
            }
            Write-DobbexLog ("Restored {0} services." -f $svcProps.Count) 'OK'
        }

        # 3. Restore Power Plan
        Set-DobbexProgress -Percent 80 -Status 'Restoring power plan...'
        if ($data.OriginalPowerPlan) {
            Invoke-DobbexProcess -FilePath 'powercfg.exe' -Arguments ("/setactive {0}" -f $data.OriginalPowerPlan) -TimeoutSeconds 10 | Out-Null
            Write-DobbexLog ("Restored Power Plan GUID: {0}" -f $data.OriginalPowerPlan) 'OK'
        }

        # 4. Restore Hosts File markers
        Set-DobbexProgress -Percent 90 -Status 'Cleaning hosts entries...'
        Remove-DobbexTelemetryHosts | Out-Null

        # 5. Restore DNS
        if ($null -ne $data.DnsServers) {
            foreach ($d in @($data.DnsServers)) {
                try {
                    if ($null -ne $d.Addresses -and @($d.Addresses).Count -gt 0) {
                        Set-DnsClientServerAddress -InterfaceIndex $d.InterfaceIndex -ServerAddresses @($d.Addresses) -ErrorAction SilentlyContinue
                    } else {
                        Set-DnsClientServerAddress -InterfaceIndex $d.InterfaceIndex -ResetServerAddresses -ErrorAction SilentlyContinue
                    }
                } catch { }
            }
        }

        # 6. Restore dynamic tick safely
        Invoke-DobbexProcess -FilePath 'bcdedit.exe' -Arguments '/deletevalue disabledynamictick' -TimeoutSeconds 10 | Out-Null

        $Script:ActiveBackup = $null
        Set-DobbexProgress -Percent 100 -Status 'Backup restore complete.'
        Write-DobbexLog 'DOBBEX HEX backup restored cleanly. A system restart is recommended.' 'OK'
        return $true
    } catch {
        Write-DobbexLog ("Restore failed: {0}" -f $_.Exception.Message) 'ERROR'
        return $false
    }
}

# ==============================================================================
# SECTION 3: DEEP HARDWARE PROFILER (ALL CPUS/GENS, GPUS, RAM, DISK, NET)
# ==============================================================================

function Resolve-DobbexCpuDetails {
    param(
        [string]$RawName = 'Unknown Processor',
        [string]$Manufacturer = '',
        [int]$Cores = 2,
        [int]$Threads = 4,
        [int]$MaxClockMhz = 0,
        [int]$L3CacheKB = 0
    )

    $clean = ($RawName -replace '\(R\)|\(TM\)|CPU|Processor|with Radeon.*|w/ Radeon.*', '' -replace '\s+', ' ').Trim()
    $vendor = 'Other'
    if ($RawName -match 'Intel' -or $Manufacturer -match 'GenuineIntel') { $vendor = 'Intel' }
    elseif ($RawName -match 'AMD|Ryzen|Athlon|Threadripper|EPYC' -or $Manufacturer -match 'AuthenticAMD') { $vendor = 'AMD' }

    $family      = 'Standard'
    $generation  = 0
    $genLabel    = 'Unknown Gen'
    $skuSuffix   = ''
    $isHybrid    = $false
    $isX3D       = $false
    $isMobileSku = $false
    $tier        = 'Mid'

    if ($vendor -eq 'Intel') {
        if ($clean -match 'Core\s*Ultra\s*(\d)\s*(\d)(\d{2})([A-Za-z]*)') {
            $family     = "Core Ultra $($Matches[1])"
            $seriesNum  = [int]$Matches[2]
            $generation = 14 + $seriesNum
            $genLabel   = "Core Ultra Series $seriesNum"
            $skuSuffix  = $Matches[4].ToUpper()
            $isHybrid   = $true
        } elseif ($clean -match '(i[3579])[\s-]+(\d{4,5})([A-Za-z0-9]*)') {
            $family    = "Core $($Matches[1].ToLower())"
            $modelNum  = $Matches[2]
            $skuSuffix = $Matches[3].ToUpper()

            if ($modelNum.Length -eq 5) {
                $generation = [int]$modelNum.Substring(0, 2)
            } elseif ($modelNum.Length -eq 4) {
                $generation = [int]$modelNum.Substring(0, 1)
            }
            $genLabel = "Gen $generation"

            # Intel 12th-14th Gen Hybrid P+E core detection
            # Non-hybrid 12th-14th exceptions: i3-12100/13100/14100 & i5-12400/12500/12600 (non-K)
            if ($generation -ge 12) {
                $isNonHybridDesktop = ($modelNum -match '^(121|123|131|141|124|125)\d{2}$') -or ($modelNum -eq '12600' -and $skuSuffix -notmatch 'K')
                if (-not $isNonHybridDesktop) {
                    $isHybrid = $true
                }
            }
        } elseif ($clean -match '(i[3579])[\s-]+(\d{3})([A-Za-z]*)') {
            $family     = "Core $($Matches[1].ToLower())"
            $generation = 1
            $genLabel   = '1st Gen (Legacy)'
            $skuSuffix  = $Matches[3].ToUpper()
        } elseif ($clean -match 'Xeon') {
            $family   = 'Xeon'
            $genLabel = 'Workstation / Server'
        } elseif ($clean -match 'Pentium') {
            $family   = 'Pentium'
            $genLabel = 'Entry Intel'
        } elseif ($clean -match 'Celeron|Atom|N\d{2,3}') {
            $family   = 'Celeron / N-Series'
            $genLabel = 'Ultra-Low Power'
        }

        if ($skuSuffix -match '(U|Y|P|H|HK|HX|G\d|M|MQ|HQ)') {
            $isMobileSku = $true
        }
    } elseif ($vendor -eq 'AMD') {
        if ($clean -match 'Ryzen\s+AI\s*(\d)\s*(?:HX|HS|H|U|MAX\+?)?\s*(\d{3})([A-Za-z]*)') {
            $family      = "Ryzen AI $($Matches[1])"
            $generation  = 9
            $genLabel    = 'Zen 5 AI'
            $skuSuffix   = $Matches[3].ToUpper()
            $isMobileSku = $true
        } elseif ($clean -match 'Ryzen\s*(\d)\s*(\d)(\d{3})([A-Za-z0-9]*)') {
            $family    = "Ryzen $($Matches[1])"
            $seriesNum = [int]$Matches[2]
            $skuSuffix = $Matches[4].ToUpper()
            $generation = $seriesNum
            switch ($seriesNum) {
                1 { $genLabel = '1000 Series (Zen 1)' }
                2 { $genLabel = '2000 Series (Zen+)' }
                3 { $genLabel = '3000 Series (Zen 2)' }
                4 { $genLabel = '4000 Series (Zen 2 APU)' }
                5 { $genLabel = '5000 Series (Zen 3)' }
                6 { $genLabel = '6000 Series (Zen 3+)' }
                7 { $genLabel = '7000 Series (Zen 4)' }
                8 { $genLabel = '8000 Series (Zen 4 APU)' }
                9 { $genLabel = '9000 Series (Zen 5)' }
                default { $genLabel = "${seriesNum}000 Series" }
            }
            if ($skuSuffix -match 'X3D' -or $clean -match 'X3D') { $isX3D = $true }
            if ($skuSuffix -match '(U|H|HS|HX)') { $isMobileSku = $true }
        } elseif ($clean -match 'Threadripper') {
            $family   = 'Threadripper'
            $genLabel = 'HEDT Multi-CCD'
        } elseif ($clean -match 'FX[\s-]*\d') {
            $family   = 'AMD FX'
            $genLabel = 'Bulldozer/Piledriver (Legacy)'
        } elseif ($clean -match 'Athlon|A\d+-\d') {
            $family   = 'Athlon / A-Series'
            $genLabel = 'Entry AMD'
        }
    }

    # Determine performance tier
    if ($isX3D -or ($Cores -ge 8 -and ($generation -ge 10 -or ($vendor -eq 'AMD' -and $generation -ge 5)))) {
        $tier = 'Enthusiast'
    } elseif ($Cores -ge 6 -and ($generation -ge 8 -or ($vendor -eq 'AMD' -and $generation -ge 3))) {
        $tier = 'High'
    } elseif ($Cores -ge 4 -and $family -notmatch 'Celeron|Pentium|Athlon|FX') {
        $tier = 'Mid'
    } else {
        $tier = 'Low'
    }

    return [PSCustomObject]@{
        RawName      = $RawName
        DisplayName  = $clean
        Vendor       = $vendor
        Family       = $family
        Generation   = $generation
        GenLabel     = $genLabel
        SkuSuffix    = $skuSuffix
        Cores        = $Cores
        Threads      = $Threads
        MaxClockMhz  = $MaxClockMhz
        L3CacheKB    = $L3CacheKB
        IsHybrid     = $isHybrid
        IsX3D        = $isX3D
        IsMobileSku  = $isMobileSku
        Tier         = $tier
    }
}

function Get-DobbexGpuDetails {
    $gpus = New-Object System.Collections.Generic.List[object]
    $classRoot = 'HKLM:\SYSTEM\CurrentControlSet\Control\Class\{4d36e968-e325-11ce-bfc1-08002be10318}'
    $classKeys = @()
    try {
        if (Test-Path -LiteralPath $classRoot) {
            $classKeys = @(Get-ChildItem -LiteralPath $classRoot -ErrorAction SilentlyContinue | Where-Object { $_.PSChildName -match '^\d{4}$' })
        }
    } catch { }

    $controllers = @()
    try {
        $controllers = @(Get-CimInstance -ClassName Win32_VideoController -ErrorAction SilentlyContinue)
    } catch { }

    foreach ($vc in $controllers) {
        $name = [string]$vc.Name
        if ([string]::IsNullOrWhiteSpace($name)) { continue }
        # Skip virtual display drivers
        if ($name -match 'Microsoft Basic Display|Parsec|Citrix|Virtual|RDPDD|Mirror|TeamViewer|AnyDesk') { continue }

        $vendor = 'Other'
        if ($name -match 'NVIDIA|GeForce|Quadro|RTX|GTX|GT\s?\d') { $vendor = 'NVIDIA' }
        elseif ($name -match 'AMD|Radeon|RX\s?\d|Vega|FirePro')     { $vendor = 'AMD' }
        elseif ($name -match 'Intel|UHD|Iris|HD Graphics|Arc')     { $vendor = 'Intel' }

        $isIntegrated = $false
        if ($vendor -eq 'Intel' -and $name -notmatch 'Arc\s*A\d|Arc\s*B\d') { $isIntegrated = $true }
        if ($vendor -eq 'AMD' -and $name -match 'Radeon\(TM\) Graphics|Radeon Graphics$|Vega\s*(3|6|7|8|10|11)|R[2-7]\s*Graphics') { $isIntegrated = $true }

        # Match exact Display Class registry path (fixes hardcoded \0000 bug on Optimus/Hybrid PCs)
        $matchedClassPath = ''
        $trueVramBytes    = [int64]0
        $pnpId            = [string]$vc.PNPDeviceID

        foreach ($ck in $classKeys) {
            try {
                $props = Get-ItemProperty -LiteralPath $ck.PSPath -ErrorAction SilentlyContinue
                $desc  = [string]$props.DriverDesc
                $matchId = [string]$props.MatchingDeviceId
                $isMatch = $false
                if ($desc -and ($desc -ieq $name)) {
                    $isMatch = $true
                } elseif ($matchId -and $pnpId -and ($pnpId.ToUpper().StartsWith($matchId.ToUpper()))) {
                    $isMatch = $true
                }
                if ($isMatch) {
                    $matchedClassPath = $ck.PSPath
                    if ($null -ne $props.'HardwareInformation.qwMemorySize') {
                        $trueVramBytes = [int64]$props.'HardwareInformation.qwMemorySize'
                    } elseif ($null -ne $props.'HardwareInformation.MemorySize') {
                        $rawMem = $props.'HardwareInformation.MemorySize'
                        if ($rawMem -is [byte[]] -and $rawMem.Length -ge 4) {
                            $trueVramBytes = [int64][BitConverter]::ToUInt32($rawMem, 0)
                        } else {
                            $trueVramBytes = [int64]$rawMem
                        }
                    }
                    break
                }
            } catch { }
        }

        if ($trueVramBytes -le 0 -and $null -ne $vc.AdapterRAM) {
            $trueVramBytes = [int64]$vc.AdapterRAM
        }
        $vramMB = [int][Math]::Round($trueVramBytes / 1MB)
        $vramGB = [Math]::Round($trueVramBytes / 1GB, 1)

        # Check MSI (Message Signaled Interrupts) support on PCIe device
        $msiRegPath = ''
        $msiEnabled = $false
        $supportsMsi = $false
        if ($pnpId -match '^PCI\\') {
            $msiRegPath = "HKLM:\SYSTEM\CurrentControlSet\Enum\$pnpId\Device Parameters\Interrupt Management\MessageSignaledInterruptProperties"
            $supportsMsi = $true
            try {
                if (Test-Path -LiteralPath $msiRegPath) {
                    $msiProp = Get-ItemProperty -LiteralPath $msiRegPath -Name 'MSISupported' -ErrorAction SilentlyContinue
                    if ($null -ne $msiProp -and $msiProp.MSISupported -eq 1) {
                        $msiEnabled = $true
                    }
                }
            } catch { }
        }

        # Check HAGS capability heuristic (NVIDIA GTX 10+/RTX or AMD RX 5000+ or Intel Arc)
        $supportsHags = $false
        if ($vendor -eq 'NVIDIA' -and $name -match 'RTX|GTX\s*(10|16)\d{2}') { $supportsHags = $true }
        if ($vendor -eq 'AMD' -and $name -match 'RX\s*(5|6|7|9)\d{3}')       { $supportsHags = $true }
        if ($vendor -eq 'Intel' -and $name -match 'Arc')                     { $supportsHags = $true }

        $gpus.Add([PSCustomObject]@{
            Name          = $name
            Vendor        = $vendor
            IsIntegrated  = $isIntegrated
            VramMB        = $vramMB
            VramGB        = $vramGB
            DriverVersion = [string]$vc.DriverVersion
            PnpDeviceId   = $pnpId
            ClassRegPath  = $matchedClassPath
            MsiRegPath    = $msiRegPath
            SupportsMsi   = $supportsMsi
            MsiEnabled    = $msiEnabled
            SupportsHags  = $supportsHags
        })
    }

    if ($gpus.Count -eq 0) {
        $gpus.Add([PSCustomObject]@{
            Name = 'Standard Display Adapter'; Vendor = 'Other'; IsIntegrated = $true
            VramMB = 0; VramGB = 0; DriverVersion = 'Unknown'; PnpDeviceId = ''
            ClassRegPath = ''; MsiRegPath = ''; SupportsMsi = $false; MsiEnabled = $false; SupportsHags = $false
        })
    }

    return @($gpus)
}

function Get-DobbexSystemProfile {
    Write-DobbexLog 'Scanning system hardware, OS build, storage, GPU, RAM, and network...' 'AI'

    # 1. OS Info
    $osCaption   = 'Windows 10'
    $osBuild     = [System.Environment]::OSVersion.Version.Build
    $osDisplay   = ''
    try {
        $cv = Get-ItemProperty -LiteralPath 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion' -ErrorAction SilentlyContinue
        if ($null -ne $cv) {
            if ($cv.ProductName)    { $osCaption = [string]$cv.ProductName }
            if ($cv.DisplayVersion) { $osDisplay = [string]$cv.DisplayVersion }
            elseif ($cv.ReleaseId)  { $osDisplay = [string]$cv.ReleaseId }
            if ($cv.CurrentBuildNumber) { $osBuild = [int]$cv.CurrentBuildNumber }
        }
    } catch { }
    $isWin11 = ($osBuild -ge 22000)

    # 2. CPU Info
    $rawCpuName = 'Unknown Processor'
    $cpuManuf   = ''
    $cpuCores   = [int][Environment]::ProcessorCount
    $cpuThreads = [int][Environment]::ProcessorCount
    $cpuClock   = 0
    $cpuL3      = 0
    try {
        $cpuCim = @(Get-CimInstance -ClassName Win32_Processor -ErrorAction SilentlyContinue)
        if ($cpuCim.Count -gt 0) {
            $rawCpuName = [string]$cpuCim[0].Name
            $cpuManuf   = [string]$cpuCim[0].Manufacturer
            $cpuCores   = ($cpuCim | Measure-Object -Property NumberOfCores -Sum).Sum
            $cpuThreads = ($cpuCim | Measure-Object -Property NumberOfLogicalProcessors -Sum).Sum
            $cpuClock   = [int]$cpuCim[0].MaxClockSpeed
            $cpuL3      = [int]$cpuCim[0].L3CacheSize
        }
    } catch { }
    $cpu = Resolve-DobbexCpuDetails -RawName $rawCpuName -Manufacturer $cpuManuf -Cores $cpuCores -Threads $cpuThreads -MaxClockMhz $cpuClock -L3CacheKB $cpuL3

    # 3. Laptop / Desktop Form Factor Detection
    $isLaptop = $false
    try {
        $bat = @(Get-CimInstance -ClassName Win32_Battery -ErrorAction SilentlyContinue)
        if ($bat.Count -gt 0) { $isLaptop = $true }
        if (-not $isLaptop) {
            $enc = Get-CimInstance -ClassName Win32_SystemEnclosure -ErrorAction SilentlyContinue
            if ($null -ne $enc -and $null -ne $enc.ChassisTypes) {
                $laptopChassis = @(8, 9, 10, 11, 12, 14, 18, 21, 30, 31, 32)
                foreach ($ct in @($enc.ChassisTypes)) {
                    if ($laptopChassis -contains [int]$ct) { $isLaptop = $true; break }
                }
            }
        }
    } catch { }
    if ($cpu.IsMobileSku) { $isLaptop = $true }

    # 4. GPU Info (Select primary dedicated GPU if hybrid)
    $allGpus = @(Get-DobbexGpuDetails)
    $primaryGpu = $allGpus | Where-Object { -not $_.IsIntegrated } | Sort-Object VramMB -Descending | Select-Object -First 1
    if ($null -eq $primaryGpu) {
        $primaryGpu = $allGpus | Sort-Object VramMB -Descending | Select-Object -First 1
    }
    $isHybridGpu = ($allGpus.Count -gt 1) -and (@($allGpus | Where-Object { -not $_.IsIntegrated }).Count -gt 0)

    # 5. RAM Info
    $ramBytes = [int64]8GB
    $ramFreeMB = 0
    $ramSpeedMhz = 0
    $ramSticks = 0
    try {
        $cs = Get-CimInstance -ClassName Win32_ComputerSystem -ErrorAction SilentlyContinue
        if ($null -ne $cs -and $cs.TotalPhysicalMemory) { $ramBytes = [int64]$cs.TotalPhysicalMemory }
        $osCim = Get-CimInstance -ClassName Win32_OperatingSystem -ErrorAction SilentlyContinue
        if ($null -ne $osCim -and $osCim.FreePhysicalMemory) { $ramFreeMB = [int][Math]::Round($osCim.FreePhysicalMemory / 1024) }
        $sticks = @(Get-CimInstance -ClassName Win32_PhysicalMemory -ErrorAction SilentlyContinue)
        $ramSticks = $sticks.Count
        if ($ramSticks -gt 0) {
            $spd = ($sticks | Where-Object { $_.ConfiguredClockSpeed -gt 0 } | Select-Object -First 1).ConfiguredClockSpeed
            if (-not $spd) { $spd = ($sticks | Where-Object { $_.Speed -gt 0 } | Select-Object -First 1).Speed }
            if ($spd) { $ramSpeedMhz = [int]$spd }
        }
    } catch { }

    $ramTotalGB = [Math]::Round($ramBytes / 1GB, 1)
    $ramTotalMB = [int][Math]::Round($ramBytes / 1MB)
    $ramTotalKB = [int][Math]::Min([int]::MaxValue, [Math]::Round($ramBytes / 1KB))
    $ramTier = if ($ramTotalGB -le 5) { 'CriticalLow' } elseif ($ramTotalGB -le 9) { 'Budget8GB' } elseif ($ramTotalGB -le 18) { 'Gaming16GB' } else { 'Enthusiast32GBPlus' }

    $memCompression = $true
    try {
        $mm = Get-MMAgent -ErrorAction SilentlyContinue
        if ($null -ne $mm) { $memCompression = [bool]$mm.MemoryCompression }
    } catch { }

    # 6. Storage Info (OS Drive C:)
    $diskType   = 'SSD'
    $diskBus    = 'Unknown'
    $diskFreeGB = 0
    $diskModel  = 'System Drive'
    try {
        $sysLetter = $env:SystemDrive.TrimEnd(':')
        $part = Get-Partition -DriveLetter $sysLetter -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($null -ne $part) {
            $pd = Get-PhysicalDisk -ErrorAction SilentlyContinue | Where-Object { $_.DeviceId -eq [string]$part.DiskNumber } | Select-Object -First 1
            if ($null -ne $pd) {
                $diskModel = [string]$pd.FriendlyName
                $diskBus   = [string]$pd.BusType
                if ($pd.BusType -eq 'NVMe') { $diskType = 'NVMe SSD' }
                elseif ($pd.MediaType -eq 'SSD') { $diskType = 'SATA SSD' }
                elseif ($pd.MediaType -eq 'HDD') { $diskType = 'HDD' }
            }
        }
        $vol = Get-CimInstance -ClassName Win32_LogicalDisk -Filter ("DeviceID='{0}'" -f $env:SystemDrive) -ErrorAction SilentlyContinue
        if ($null -ne $vol) { $diskFreeGB = [Math]::Round($vol.FreeSpace / 1GB, 1) }
    } catch { }
    $isSsd = ($diskType -ne 'HDD')

    # 7. Network Info
    $netType = 'Disconnected'
    $netName = 'None'
    $netSpeed = ''
    $hasWifi  = $false
    $activeAdapters = @()
    try {
        $activeAdapters = @(Get-NetAdapter -ErrorAction SilentlyContinue | Where-Object { $_.Status -eq 'Up' -and $_.Virtual -eq $false })
        if ($activeAdapters.Count -eq 0) {
            $activeAdapters = @(Get-NetAdapter -ErrorAction SilentlyContinue | Where-Object { $_.Status -eq 'Up' })
        }
        foreach ($ad in $activeAdapters) {
            if ($ad.Name -match 'Wi-?Fi|Wireless|WLAN' -or $ad.InterfaceDescription -match 'Wi-?Fi|Wireless|802\.11|WLAN') {
                $hasWifi = $true
            }
        }
        if ($activeAdapters.Count -gt 0) {
            $primaryNet = $activeAdapters[0]
            $netName  = $primaryNet.Name
            $netSpeed = [string]$primaryNet.LinkSpeed
            if ($primaryNet.Name -match 'Wi-?Fi|Wireless|WLAN' -or $primaryNet.InterfaceDescription -match 'Wi-?Fi|Wireless|802\.11|WLAN') {
                $netType = 'Wi-Fi'
            } else {
                $netType = 'Ethernet'
            }
        }
    } catch { }

    # 8. Current Bottleneck Audit
    $activePlanName = 'Unknown'
    $activePlanGuid = ''
    try {
        $pc = (Invoke-DobbexProcess -FilePath 'powercfg.exe' -Arguments '/getactivescheme' -TimeoutSeconds 8).StdOut
        if ($pc -match '([0-9a-fA-F]{8}-(?:[0-9a-fA-F]{4}-){3}[0-9a-fA-F]{12})\s*\((.+?)\)') {
            $activePlanGuid = $Matches[1]
            $activePlanName = $Matches[2].Trim()
        }
    } catch { }

    $gameDvrOn = $true
    try {
        $dvrReg = Get-ItemProperty -LiteralPath 'HKCU:\System\GameConfigStore' -Name 'GameDVR_Enabled' -ErrorAction SilentlyContinue
        if ($null -ne $dvrReg -and $dvrReg.GameDVR_Enabled -eq 0) { $gameDvrOn = $false }
    } catch { }

    $gameModeOn = $false
    try {
        $gmReg = Get-ItemProperty -LiteralPath 'HKCU:\Software\Microsoft\GameBar' -Name 'AutoGameModeEnabled' -ErrorAction SilentlyContinue
        if ($null -ne $gmReg -and $gmReg.AutoGameModeEnabled -eq 1) { $gameModeOn = $true }
    } catch { }

    $hagsOn = $false
    try {
        $hgReg = Get-ItemProperty -LiteralPath 'HKLM:\SYSTEM\CurrentControlSet\Control\GraphicsDrivers' -Name 'HwSchMode' -ErrorAction SilentlyContinue
        if ($null -ne $hgReg -and $hgReg.HwSchMode -eq 2) { $hagsOn = $true }
    } catch { }

    $telemetryRunning = $false
    $dtSvc = Get-Service -Name 'DiagTrack' -ErrorAction SilentlyContinue
    if ($null -ne $dtSvc -and $dtSvc.Status -eq 'Running') { $telemetryRunning = $true }

    $sysMainRunning = $false
    $smSvc = Get-Service -Name 'SysMain' -ErrorAction SilentlyContinue
    if ($null -ne $smSvc -and $smSvc.Status -eq 'Running') { $sysMainRunning = $true }

    $netThrottlingDisabled = $false
    try {
        $ntReg = Get-ItemProperty -LiteralPath 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile' -Name 'NetworkThrottlingIndex' -ErrorAction SilentlyContinue
        if ($null -ne $ntReg -and ([uint32]$ntReg.NetworkThrottlingIndex -eq 0xFFFFFFFF -or $ntReg.NetworkThrottlingIndex -eq -1)) {
            $netThrottlingDisabled = $true
        }
    } catch { }

    $priorityOpt = $false
    try {
        $prReg = Get-ItemProperty -LiteralPath 'HKLM:\SYSTEM\CurrentControlSet\Control\PriorityControl' -Name 'Win32PrioritySeparation' -ErrorAction SilentlyContinue
        if ($null -ne $prReg -and ($prReg.Win32PrioritySeparation -in @(38, 42, 26))) { $priorityOpt = $true }
    } catch { }

    $profile = [PSCustomObject]@{
        OsCaption             = $osCaption
        OsDisplayVersion      = $osDisplay
        OsBuild               = $osBuild
        IsWin11               = $isWin11
        Cpu                   = $cpu
        IsLaptop              = $isLaptop
        FormFactor            = if ($isLaptop) { 'Laptop / Mobile' } else { 'Desktop PC' }
        Gpus                  = $allGpus
        PrimaryGpu            = $primaryGpu
        IsHybridGpu           = $isHybridGpu
        RamTotalGB            = $ramTotalGB
        RamTotalMB            = $ramTotalMB
        RamTotalKB            = $ramTotalKB
        RamFreeMB             = $ramFreeMB
        RamSpeedMhz           = $ramSpeedMhz
        RamSticks             = $ramSticks
        RamTier               = $ramTier
        MemoryCompression     = $memCompression
        DiskType              = $diskType
        DiskBus               = $diskBus
        DiskModel             = $diskModel
        DiskFreeGB            = $diskFreeGB
        IsSsd                 = $isSsd
        NetworkType           = $netType
        NetworkName           = $netName
        NetworkSpeed          = $netSpeed
        HasWifi               = $hasWifi
        ActiveAdapters        = $activeAdapters
        ActivePowerPlanName   = $activePlanName
        ActivePowerPlanGuid   = $activePlanGuid
        GameDvrEnabled        = $gameDvrOn
        GameModeEnabled       = $gameModeOn
        HagsEnabled           = $hagsOn
        TelemetryRunning      = $telemetryRunning
        SysMainRunning        = $sysMainRunning
        NetThrottlingDisabled = $netThrottlingDisabled
        CpuPriorityOptimized  = $priorityOpt
    }

    $Script:SystemProfile = $profile
    return $profile
}

# ==============================================================================
# SECTION 4: DOBBEX HEX AI SMART DECISION ENGINE
# ==============================================================================

function Invoke-DobbexAiAnalysis {
    param([Parameter(Mandatory = $true)]$Profile)

    # 1. Calculate current Gaming Readiness Health Score (0-100)
    $score = 100
    $bottlenecks = New-Object System.Collections.Generic.List[string]

    if ($Profile.ActivePowerPlanName -notmatch 'DOBBEX|Ultimate|High performance') {
        $score -= 14
        $bottlenecks.Add("Power plan is '$($Profile.ActivePowerPlanName)' (causes CPU clock lag/parking)")
    }
    if ($Profile.GameDvrEnabled) {
        $score -= 14
        $bottlenecks.Add('Xbox Game DVR / Background Recording is ON (reduces FPS & 1% lows)')
    }
    if (-not $Profile.GameModeEnabled) {
        $score -= 7
        $bottlenecks.Add('Windows 10 Game Mode is OFF')
    }
    if ($Profile.PrimaryGpu.SupportsMsi -and -not $Profile.PrimaryGpu.MsiEnabled) {
        $score -= 10
        $bottlenecks.Add("Primary GPU ($($Profile.PrimaryGpu.Name)) is not using MSI interrupt mode")
    }
    if ($Profile.PrimaryGpu.SupportsHags -and $Profile.OsBuild -ge 19041 -and -not $Profile.HagsEnabled) {
        $score -= 7
        $bottlenecks.Add('Hardware-Accelerated GPU Scheduling (HAGS) is OFF on a supported GPU')
    }
    if ($Profile.TelemetryRunning) {
        $score -= 10
        $bottlenecks.Add('Windows Telemetry service (DiagTrack) is running in background')
    }
    if ($Profile.IsSsd -and $Profile.SysMainRunning) {
        $score -= 8
        $bottlenecks.Add("SysMain (Superfetch) is running on $($Profile.DiskType) (unnecessary I/O overhead)")
    }
    if (-not $Profile.NetThrottlingDisabled) {
        $score -= 10
        $bottlenecks.Add('Windows Multimedia Network Throttling is active (increases ping jitter)')
    }
    if (-not $Profile.CpuPriorityOptimized) {
        $score -= 10
        $bottlenecks.Add('Win32PrioritySeparation is at default value (higher input latency)')
    }
    if ($Profile.RamTotalGB -ge 15.5 -and $Profile.MemoryCompression) {
        $score -= 6
        $bottlenecks.Add("Memory Compression is ON with $($Profile.RamTotalGB) GB RAM (extra CPU cycles)")
    }
    if ($Profile.RamTotalGB -le 8.5 -and -not $Profile.MemoryCompression) {
        $score -= 8
        $bottlenecks.Add("Memory Compression is OFF on $($Profile.RamTotalGB) GB RAM (OOM crash risk!)")
    }

    if ($score -lt 10) { $score = 10 }
    if ($score -gt 100) { $score = 100 }

    # 2. Determine AI Hardware Profile Archetype
    $profileCode  = 'BALANCED_DESKTOP'
    $profileTitle = 'BALANCED GAMING DESKTOP'
    $profileBadge = 'TIER A'

    if ($Profile.IsLaptop) {
        if ($Profile.PrimaryGpu.IsIntegrated -or $Profile.Cpu.Tier -eq 'Low' -or $Profile.RamTotalGB -le 8.5) {
            $profileCode  = 'FPS_RESCUE_LAPTOP'
            $profileTitle = 'FPS RESCUE LAPTOP (THERMAL & LOW-RAM SMART)'
            $profileBadge = 'RESCUE-M'
        } else {
            $profileCode  = 'THERMAL_GAMING_LAPTOP'
            $profileTitle = 'THERMAL-SMART GAMING LAPTOP'
            $profileBadge = 'GAMING-M'
        }
    } elseif ($Profile.Cpu.IsHybrid -or $Profile.Cpu.IsX3D) {
        $profileCode  = 'HYBRID_PRO'
        $profileTitle = 'HYBRID / X3D PRO DESKTOP'
        $profileBadge = 'TIER S+'
    } elseif ($Profile.PrimaryGpu.IsIntegrated -or $Profile.Cpu.Tier -eq 'Low' -or $Profile.RamTotalGB -le 8.5 -or -not $Profile.IsSsd) {
        $profileCode  = 'FPS_RESCUE_DESKTOP'
        $profileTitle = 'FPS RESCUE / LOW-END DESKTOP'
        $profileBadge = 'RESCUE'
    } elseif ($Profile.Cpu.Cores -ge 6 -and $Profile.RamTotalGB -ge 15.5 -and -not $Profile.PrimaryGpu.IsIntegrated) {
        $profileCode  = 'EXTREME_DESKTOP'
        $profileTitle = 'EXTREME GAMING DESKTOP'
        $profileBadge = 'TIER S'
    }

    # 3. Compute exact hardware-tailored AI flags
    $usePowerThrottlingOff = (-not $Profile.IsLaptop)
    $useDisableDynamicTick = (-not $Profile.IsLaptop)
    $useUnparkAllCores     = (-not $Profile.IsLaptop) -and (-not $Profile.Cpu.IsHybrid)
    $boostModeAC           = if ($Profile.IsLaptop) { 4 } else { 2 }  # 4 = Efficient Aggressive (cool), 2 = Aggressive
    $minCpuStateAC         = if ($Profile.IsLaptop -or $Profile.Cpu.IsHybrid) { 5 } else { 100 }
    $enableHags            = ($Profile.PrimaryGpu.SupportsHags -and $Profile.OsBuild -ge 19041)
    $enableMsiMode         = $Profile.PrimaryGpu.SupportsMsi
    $disableMpo            = (-not $Profile.PrimaryGpu.IsIntegrated) -and ($Profile.PrimaryGpu.Vendor -in @('NVIDIA', 'AMD'))
    $keepMemCompression    = ($Profile.RamTotalGB -lt 15.5)
    $disablePagingExec     = ($Profile.RamTotalGB -ge 15.5)
    $disableSysMain        = $Profile.IsSsd
    $aggressiveVisuals     = ($profileCode -match 'RESCUE') -or ($Profile.PrimaryGpu.IsIntegrated) -or ($Profile.RamTotalGB -le 8.5)
    $netResponsiveness     = if ($Profile.Cpu.Cores -ge 6 -and -not $Profile.IsLaptop) { 0 } else { 10 }

    # 4. Build Explainable AI Recommendations List
    $actions = New-Object System.Collections.Generic.List[object]

    $cpuReason = if ($Profile.Cpu.IsHybrid) {
        "Detected $($Profile.Cpu.Family) $($Profile.Cpu.GenLabel) Hybrid P+E architecture: preserves Intel Thread Director & P/E scheduling while cutting input latency."
    } elseif ($Profile.Cpu.IsX3D) {
        "Detected AMD $($Profile.Cpu.Family) X3D V-Cache: preserves CPPC preferred cores and boosts game thread priority."
    } elseif ($Profile.IsLaptop) {
        "Detected Laptop ($($Profile.Cpu.Family) $($Profile.Cpu.GenLabel)): max FPS on AC with Efficient Aggressive boost to prevent 95C thermal throttle; DC battery stays safe."
    } else {
        "Detected Desktop $($Profile.Cpu.Vendor) $($Profile.Cpu.Family) ($($Profile.Cpu.GenLabel), $($Profile.Cpu.Cores)C/$($Profile.Cpu.Threads)T): unparks cores, sets DOBBEX Ultimate Plan & Win32PrioritySeparation=38."
    }
    $actions.Add([PSCustomObject]@{ Category = 'CPU & Power'; Decision = 'DOBBEX Ultimate Plan + Scheduler'; Reason = $cpuReason })

    $gpuDecision = "$($Profile.PrimaryGpu.Vendor) Tuning + Game Mode ON + DVR OFF"
    if ($enableMsiMode) { $gpuDecision += ' + MSI Mode' }
    if ($enableHags)    { $gpuDecision += ' + HAGS ON' }
    if ($disableMpo)    { $gpuDecision += ' + MPO Fix' }
    $gpuReason = "Matched $($Profile.PrimaryGpu.Name) ($($Profile.PrimaryGpu.VramGB) GB VRAM)"
    if ($Profile.IsHybridGpu) { $gpuReason += ' [Hybrid Dual-GPU detected - targeting exact PnP keys]' }
    if ($Profile.PrimaryGpu.Vendor -eq 'AMD') { $gpuReason += ' - disabling ULPS stutter.' }
    elseif ($Profile.PrimaryGpu.Vendor -eq 'NVIDIA') { $gpuReason += ' - enabling Per-Core DPC & clean telemetry off.' }
    elseif ($Profile.PrimaryGpu.Vendor -eq 'Intel') { $gpuReason += ' - boosting iGPU segment & reducing DWM load.' }
    $actions.Add([PSCustomObject]@{ Category = 'GPU & FPS'; Decision = $gpuDecision; Reason = $gpuReason })

    $ramDecision = if ($keepMemCompression) {
        "Keep Memory Compression ON + SvcHost=$($Profile.RamTotalKB)KB"
    } else {
        "Disable Memory Compression + DisablePagingExec + SvcHost=$($Profile.RamTotalKB)KB"
    }
    $ramReason = if ($keepMemCompression) {
        "Detected $($Profile.RamTotalGB) GB RAM: keeping compression ON prevents game crashes while freeing background memory."
    } else {
        "Detected $($Profile.RamTotalGB) GB RAM: ample RAM allows disabling compression to cut CPU stutter."
    }
    $actions.Add([PSCustomObject]@{ Category = 'RAM & Memory'; Decision = $ramDecision; Reason = $ramReason })

    $diskDecision = if ($disableSysMain) { "SSD/NVMe NTFS Tuning + TRIM + SysMain OFF" } else { "HDD NTFS Tuning + Keep SysMain ON" }
    $diskReason   = if ($disableSysMain) { "Detected $($Profile.DiskType): disabling SysMain removes background disk thrashing." } else { "Detected mechanical HDD: keeping SysMain ON prevents slow game & Windows loading." }
    $actions.Add([PSCustomObject]@{ Category = 'Storage'; Decision = $diskDecision; Reason = $diskReason })

    $netReason = "Active link: $($Profile.NetworkType) ($($Profile.NetworkName)). Disables Nagle & power-saving lag while keeping Wi-Fi 100% PROTECTED."
    $actions.Add([PSCustomObject]@{ Category = 'Network & Ping'; Decision = 'Low-Ping TCP/NIC + Wi-Fi Shield'; Reason = $netReason })

    $visDecision = if ($aggressiveVisuals) { 'FPS Rescue Visual Trim + Safe Bloat Removal + Raw 1:1 Mouse' } else { 'Gaming Visuals + Telemetry Off + Raw 1:1 Mouse + MMCSS High' }
    $visReason   = 'Removes preinstalled bloat & telemetry while keeping Defender, Store, Xbox, Windows Update, Audio & Anti-Cheats intact.'
    $actions.Add([PSCustomObject]@{ Category = 'Debloat & Input'; Decision = $visDecision; Reason = $visReason })

    $plan = [PSCustomObject]@{
        HealthScore           = $score
        Bottlenecks           = @($bottlenecks)
        ProfileCode           = $profileCode
        ProfileTitle          = $profileTitle
        ProfileBadge          = $profileBadge
        UsePowerThrottlingOff = $usePowerThrottlingOff
        UseDisableDynamicTick = $useDisableDynamicTick
        UseUnparkAllCores     = $useUnparkAllCores
        BoostModeAC           = $boostModeAC
        MinCpuStateAC         = $minCpuStateAC
        EnableHags            = $enableHags
        EnableMsiMode         = $enableMsiMode
        DisableMpo            = $disableMpo
        KeepMemCompression    = $keepMemCompression
        DisablePagingExec     = $disablePagingExec
        DisableSysMain        = $disableSysMain
        AggressiveVisuals     = $aggressiveVisuals
        NetResponsiveness     = $netResponsiveness
        Actions               = @($actions)
    }

    $Script:AiPlan = $plan
    return $plan
}

# ==============================================================================
# SECTION 5A: CPU, POWER & GAME PRIORITY OPTIMIZER
# ==============================================================================

function Invoke-DobbexPowerPlan {
    param($Profile = $Script:SystemProfile, $Ai = $Script:AiPlan)

    Write-DobbexLog 'Configuring DOBBEX HEX Ultimate Gaming Power Plan...' 'STEP'
    Start-DobbexBackupSession -Label 'PowerPlan' | Out-Null

    # Check if DOBBEX HEX plan already exists; otherwise duplicate Ultimate or High Performance
    $existingList = (Invoke-DobbexProcess -FilePath 'powercfg.exe' -Arguments '/list' -TimeoutSeconds 10).StdOut
    $targetGuid = ''

    foreach ($line in ($existingList -split "`r?`n")) {
        if ($line -match '([0-9a-fA-F]{8}-(?:[0-9a-fA-F]{4}-){3}[0-9a-fA-F]{12}).*DOBBEX HEX') {
            $targetGuid = $Matches[1]
            break
        }
    }

    if (-not $targetGuid) {
        # Try duplicating Ultimate Performance first, fallback to High Performance, then Balanced
        foreach ($baseGuid in @('e9a42b02-d5df-448d-aa00-03f14749eb61', '8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c', '381b4222-f694-41f0-9685-ff5bb260df2e')) {
            $dup = Invoke-DobbexProcess -FilePath 'powercfg.exe' -Arguments ("/duplicatescheme {0}" -f $baseGuid) -TimeoutSeconds 10
            if ($dup.StdOut -match '([0-9a-fA-F]{8}-(?:[0-9a-fA-F]{4}-){3}[0-9a-fA-F]{12})') {
                $targetGuid = $Matches[1]
                break
            }
        }
    }

    if (-not $targetGuid) {
        Write-DobbexLog 'Could not duplicate power scheme; applying tuning to SCHEME_CURRENT.' 'WARN'
        $targetGuid = 'SCHEME_CURRENT'
    } else {
        $desc = if ($Profile.IsLaptop) { 'DOBBEX HEX Thermal-Smart Gaming Plan (Win10)' } else { 'DOBBEX HEX Ultimate Gaming Plan (Win10)' }
        Invoke-DobbexProcess -FilePath 'powercfg.exe' -Arguments ("/changename {0} `"DOBBEX HEX Ultimate Gaming`" `"{1}`"" -f $targetGuid, $desc) -TimeoutSeconds 10 | Out-Null
    }

    $isLaptop   = $Profile.IsLaptop
    $isHybrid   = $Profile.Cpu.IsHybrid
    $boostAC    = if ($null -ne $Ai) { $Ai.BoostModeAC } elseif ($isLaptop) { 4 } else { 2 }
    $minCpuAC   = if ($null -ne $Ai) { $Ai.MinCpuStateAC } elseif ($isLaptop -or $isHybrid) { 5 } else { 100 }
    $minCoresAC = if ($isHybrid) { 100 } elseif ($isLaptop) { 100 } else { 100 }

    $pcCmds = New-Object System.Collections.Generic.List[string]

    # Processor Max/Min State (AC = Max FPS, DC = Battery-Safe on Laptops)
    $pcCmds.Add("/setacvalueindex $targetGuid SUB_PROCESSOR PROCTHROTTLEMAX 100")
    $pcCmds.Add("/setacvalueindex $targetGuid SUB_PROCESSOR PROCTHROTTLEMIN $minCpuAC")
    if ($isLaptop) {
        $pcCmds.Add("/setdcvalueindex $targetGuid SUB_PROCESSOR PROCTHROTTLEMAX 85")
        $pcCmds.Add("/setdcvalueindex $targetGuid SUB_PROCESSOR PROCTHROTTLEMIN 5")
    } else {
        $pcCmds.Add("/setdcvalueindex $targetGuid SUB_PROCESSOR PROCTHROTTLEMAX 100")
        $pcCmds.Add("/setdcvalueindex $targetGuid SUB_PROCESSOR PROCTHROTTLEMIN $minCpuAC")
    }

    # Core Parking & Heterogeneous / Hybrid Awareness
    if (-not $isHybrid) {
        $pcCmds.Add("/setacvalueindex $targetGuid SUB_PROCESSOR 0cc5b647-c1df-4637-891a-dec35c318583 $minCoresAC")
        if ($isLaptop) {
            $pcCmds.Add("/setdcvalueindex $targetGuid SUB_PROCESSOR 0cc5b647-c1df-4637-891a-dec35c318583 50")
        }
    } else {
        # Intel 12th-14th Gen / Core Ultra Hybrid: keep P-cores responsive without breaking Thread Director
        $pcCmds.Add("/setacvalueindex $targetGuid SUB_PROCESSOR 0cc5b647-c1df-4637-891a-dec35c318583 100")
        $pcCmds.Add("/setacvalueindex $targetGuid SUB_PROCESSOR 7f2f5cfa-f10c-4823-b5e1-e93ae85f46b5 0")
    }

    # Processor Boost Mode (2=Aggressive Desktop, 4=Efficient Aggressive Laptop)
    $pcCmds.Add("/setacvalueindex $targetGuid SUB_PROCESSOR be337238-0d82-4146-a960-4f3749d470c7 $boostAC")
    if ($isLaptop) {
        $pcCmds.Add("/setdcvalueindex $targetGuid SUB_PROCESSOR be337238-0d82-4146-a960-4f3749d470c7 3")
    }

    # Active Cooling Policy on AC
    $pcCmds.Add("/setacvalueindex $targetGuid SUB_PROCESSOR 94d3a615-a899-4ac5-ae2b-e4d8f634367f 1")

    # Keep C-States Enabled (0) so single-core Turbo Boost / AMD PBO works at peak clocks!
    $pcCmds.Add("/setacvalueindex $targetGuid SUB_PROCESSOR 5d76a2ca-e8c0-402f-a133-2158492d58ad 0")

    # PCIe Link State Power Management (ASPM) = OFF on AC (reduces GPU & NVMe wake lag)
    $pcCmds.Add("/setacvalueindex $targetGuid 501a4d13-42af-4429-9fd1-a8218c268e20 ee12f906-d277-404b-b6da-e5fa1a576df5 0")

    # USB Selective Suspend = OFF on AC (eliminates gaming mouse/headset micro-stutter)
    $pcCmds.Add("/setacvalueindex $targetGuid 2a737441-1930-4402-8d77-b2bebba308a3 48e6b7a6-50f5-4782-a5d4-53bb8f07e226 0")

    # Hard Disk Turn Off = Never (0) on AC
    $pcCmds.Add("/setacvalueindex $targetGuid 0012ee47-9041-4b5d-9b77-535fba8b1442 6738e2c4-e8a5-4a42-b16a-e040e769756e 0")

    # Wireless Adapter Power Saving = Maximum Performance (0) on AC (Wi-Fi Protected & Zero Lag Spikes!)
    $pcCmds.Add("/setacvalueindex $targetGuid 19cbb8fa-5279-450e-9fac-8a3d5fedd0c1 12bbebe6-58d6-4636-95bb-3217ef867c1a 0")

    # Intel Graphics Power Plan = Maximum Performance (2) on AC if present
    $pcCmds.Add("/setacvalueindex $targetGuid 44f3beca-a7c0-460e-9df2-bb8b99e0cba6 3619c3f2-afb2-4afc-b0e9-e7fef372de36 2")

    foreach ($arg in $pcCmds) {
        Invoke-DobbexProcess -FilePath 'powercfg.exe' -Arguments $arg -TimeoutSeconds 8 | Out-Null
    }

    Invoke-DobbexProcess -FilePath 'powercfg.exe' -Arguments ("/setactive {0}" -f $targetGuid) -TimeoutSeconds 10 | Out-Null
    Write-DobbexLog ("Activated DOBBEX HEX Ultimate Gaming Power Plan ({0})." -f $targetGuid) 'OK'
    return $true
}

function Set-DobbexWin32Priority {
    param([int]$Value = 38)
    $label = switch ($Value) {
        38 { '38 (0x26 - Low Latency Gaming Short/Variable 3:1)' }
        42 { '42 (0x2A - Competitive Short/Fixed)' }
        26 { '26 (0x1A - Balanced Gaming)' }
        2  { '2 (Windows 10 Default)' }
        default { "$Value" }
    }
    Set-DobbexRegistry -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\PriorityControl' -Name 'Win32PrioritySeparation' -Value $Value -Type DWord | Out-Null
    Write-DobbexLog ("Win32PrioritySeparation set to {0}." -f $label) 'OK'
}

function Invoke-DobbexCpuOptimize {
    param(
        $Profile = $Script:SystemProfile,
        $Ai = $Script:AiPlan,
        [int]$PriorityValue = 38
    )

    Write-DobbexLog ("Optimizing CPU & Kernel Scheduler for {0} ({1}, {2})..." -f $Profile.Cpu.DisplayName, $Profile.Cpu.GenLabel, $Profile.FormFactor) 'STEP'
    Start-DobbexBackupSession -Label 'CpuOptimize' | Out-Null

    # 1. Power Plan
    Invoke-DobbexPowerPlan -Profile $Profile -Ai $Ai | Out-Null

    # 2. Foreground Gaming Thread Priority
    Set-DobbexWin32Priority -Value $PriorityValue

    # 3. Kernel Timer & Latency Tweaks
    Set-DobbexRegistry -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Kernel' -Name 'GlobalTimerResolutionRequests' -Value 1 -Type DWord | Out-Null
    Set-DobbexRegistry -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Kernel' -Name 'CoalescingTimerDisabled' -Value 1 -Type DWord | Out-Null
    Set-DobbexRegistry -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Power' -Name 'CoalescingTimerInterval' -Value 0 -Type DWord | Out-Null

    # 4. Power Throttling (Desktops only by default to protect laptop battery/thermals)
    if (-not $Profile.IsLaptop) {
        Set-DobbexRegistry -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\Power\PowerThrottling' -Name 'PowerThrottlingOff' -Value 1 -Type DWord | Out-Null
        Write-DobbexLog 'Power Throttling disabled for Desktop max sustained clocks.' 'OK'
    } else {
        Write-DobbexLog 'Laptop detected: keeping Power Throttling adaptive for safe thermals & battery.' 'SAFE'
    }

    # 5. Vendor-Specific CPU Optimizations
    if ($Profile.Cpu.Vendor -eq 'Intel') {
        # Ensure intelppm is active so Intel SpeedStep / SpeedShift / Turbo works cleanly
        if (Test-Path -LiteralPath 'HKLM:\SYSTEM\CurrentControlSet\Services\intelppm') {
            Set-DobbexRegistry -Path 'HKLM:\SYSTEM\CurrentControlSet\Services\intelppm' -Name 'Start' -Value 3 -Type DWord | Out-Null
        }
        if ($Profile.Cpu.IsHybrid) {
            Write-DobbexLog ("Intel Hybrid ({0}) detected: preserved P/E Thread Director scheduling." -f $Profile.Cpu.GenLabel) 'AI'
        } else {
            Write-DobbexLog ("Intel ({0}) detected: optimized SpeedShift & unparked AC cores." -f $Profile.Cpu.GenLabel) 'AI'
        }
    } elseif ($Profile.Cpu.Vendor -eq 'AMD') {
        # Ensure amdppm is active so CPPC / Precision Boost Overdrive works cleanly
        if (Test-Path -LiteralPath 'HKLM:\SYSTEM\CurrentControlSet\Services\amdppm') {
            Set-DobbexRegistry -Path 'HKLM:\SYSTEM\CurrentControlSet\Services\amdppm' -Name 'Start' -Value 3 -Type DWord | Out-Null
        }
        if ($Profile.Cpu.IsX3D) {
            Write-DobbexLog 'AMD X3D 3D V-Cache detected: preserved CPPC preferred core ranking.' 'AI'
        } else {
            Write-DobbexLog ("AMD {0} ({1}) detected: optimized Ryzen boost & power profile." -f $Profile.Cpu.Family, $Profile.Cpu.GenLabel) 'AI'
        }
    }

    # 6. Clean BCD Timer Settings (removes broken legacy HPET overrides; sets disabledynamictick on Desktop only)
    Invoke-DobbexProcess -FilePath 'bcdedit.exe' -Arguments '/deletevalue useplatformclock' -TimeoutSeconds 10 | Out-Null
    Invoke-DobbexProcess -FilePath 'bcdedit.exe' -Arguments '/deletevalue useplatformtick' -TimeoutSeconds 10 | Out-Null
    if (-not $Profile.IsLaptop) {
        Invoke-DobbexProcess -FilePath 'bcdedit.exe' -Arguments '/set disabledynamictick yes' -TimeoutSeconds 10 | Out-Null
        Write-DobbexLog 'BCD timers cleaned (removed forced HPET, enabled Desktop static tick).' 'OK'
    } else {
        Invoke-DobbexProcess -FilePath 'bcdedit.exe' -Arguments '/deletevalue disabledynamictick' -TimeoutSeconds 10 | Out-Null
        Write-DobbexLog 'BCD timers cleaned (Laptop dynamic tick preserved for battery safety).' 'SAFE'
    }

    # 7. Disable Idle Maintenance tasks that spike CPU mid-game
    Set-DobbexScheduledTaskState -TaskPath '\Microsoft\Windows\TaskScheduler\' -TaskName 'Idle Maintenance' -Disable $true | Out-Null
    Set-DobbexScheduledTaskState -TaskPath '\Microsoft\Windows\TaskScheduler\' -TaskName 'Maintenance Configurator' -Disable $true | Out-Null

    Save-DobbexBackup
    Write-DobbexLog 'CPU & Power optimization completed.' 'OK'
}

function Set-DobbexGamePriorities {
    param(
        [string[]]$Executables = @(
            'VALORANT-Win64-Shipping.exe',
            'FortniteClient-Win64-Shipping.exe',
            'cs2.exe',
            'r5apex.exe',
            'cod.exe',
            'GTA5.exe',
            'FiveM.exe',
            'FiveM_GTAProcess.exe',
            'javaw.exe',
            'RobloxPlayerBeta.exe',
            'TslGame.exe',
            'Overwatch.exe',
            'League of Legends.exe',
            'RocketLeague.exe',
            'RainbowSix.exe',
            'dota2.exe'
        ),
        [switch]$Revert
    )

    Start-DobbexBackupSession -Label 'GamePriorities' | Out-Null
    $count = 0

    foreach ($exe in $Executables) {
        $cleanExe = $exe.Trim()
        if ([string]::IsNullOrWhiteSpace($cleanExe)) { continue }
        if ($cleanExe -notmatch '\.exe$') { $cleanExe = "$cleanExe.exe" }

        $ifeoPath = "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Image File Execution Options\$cleanExe\PerfOptions"
        if ($Revert) {
            Remove-DobbexRegistryValue -Path $ifeoPath -Name 'CpuPriorityClass' | Out-Null
            Remove-DobbexRegistryValue -Path $ifeoPath -Name 'IoPriority' | Out-Null
            $count++
        } else {
            # CpuPriorityClass 3 = High (SAFE! Never use 4/Realtime which causes input freezes)
            Set-DobbexRegistry -Path $ifeoPath -Name 'CpuPriorityClass' -Value 3 -Type DWord | Out-Null
            Set-DobbexRegistry -Path $ifeoPath -Name 'IoPriority' -Value 3 -Type DWord | Out-Null
            $count++
        }
    }

    Save-DobbexBackup
    if ($Revert) {
        Write-DobbexLog ("Reverted IFEO game process priorities for {0} executables." -f $count) 'OK'
    } else {
        Write-DobbexLog ("Applied safe HIGH CPU & I/O priority to {0} gaming executables." -f $count) 'OK'
    }
}

# ==============================================================================
# SECTION 5B: GPU, DIRECTX & FPS OPTIMIZER
# ==============================================================================

function Set-DobbexGameDvrAndMode {
    param([bool]$Optimize = $true)

    Start-DobbexBackupSession -Label 'GameModeDvr' | Out-Null
    if ($Optimize) {
        # Enable Windows 10 Game Mode (reduces background interference on 2004+)
        Set-DobbexRegistry -Path 'HKCU:\Software\Microsoft\GameBar' -Name 'AllowAutoGameMode' -Value 1 -Type DWord | Out-Null
        Set-DobbexRegistry -Path 'HKCU:\Software\Microsoft\GameBar' -Name 'AutoGameModeEnabled' -Value 1 -Type DWord | Out-Null
        Set-DobbexRegistry -Path 'HKCU:\Software\Microsoft\GameBar' -Name 'UseNexusForGameBarEnabled' -Value 0 -Type DWord | Out-Null

        # Disable Xbox Game DVR / Background Recording (major FPS & frame-time gain)
        Set-DobbexRegistry -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\GameDVR' -Name 'AppCaptureEnabled' -Value 0 -Type DWord | Out-Null
        Set-DobbexRegistry -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\GameDVR' -Name 'AudioCaptureEnabled' -Value 0 -Type DWord | Out-Null
        Set-DobbexRegistry -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\GameDVR' -Name 'CursorCaptureEnabled' -Value 0 -Type DWord | Out-Null
        Set-DobbexRegistry -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\GameDVR' -Name 'HistoricalCaptureEnabled' -Value 0 -Type DWord | Out-Null
        Set-DobbexRegistry -Path 'HKCU:\System\GameConfigStore' -Name 'GameDVR_Enabled' -Value 0 -Type DWord | Out-Null
        Set-DobbexRegistry -Path 'HKCU:\System\GameConfigStore' -Name 'GameDVR_FSEBehaviorMode' -Value 2 -Type DWord | Out-Null
        Set-DobbexRegistry -Path 'HKCU:\System\GameConfigStore' -Name 'GameDVR_HonorUserFSEBehaviorMode' -Value 1 -Type DWord | Out-Null
        Set-DobbexRegistry -Path 'HKCU:\System\GameConfigStore' -Name 'GameDVR_DXGIHonorFSEWindowsCompatible' -Value 1 -Type DWord | Out-Null
        Set-DobbexRegistry -Path 'HKCU:\System\GameConfigStore' -Name 'GameDVR_EFSEFeatureFlags' -Value 0 -Type DWord | Out-Null
        Set-DobbexRegistry -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\GameDVR' -Name 'AllowGameDVR' -Value 0 -Type DWord | Out-Null
        Write-DobbexLog 'Windows Game Mode ENABLED and Xbox Game DVR / Background Recording DISABLED.' 'OK'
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
    Start-DobbexBackupSession -Label 'HAGS' | Out-Null
    $val = if ($Enable) { 2 } else { 1 }
    Set-DobbexRegistry -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\GraphicsDrivers' -Name 'HwSchMode' -Value $val -Type DWord | Out-Null
    Save-DobbexBackup
    Write-DobbexLog ("Hardware-Accelerated GPU Scheduling (HAGS) set to {0} (reboot required)." -f $(if ($Enable) { 'ENABLED' } else { 'DISABLED' })) 'OK'
}

function Set-DobbexMpo {
    param([bool]$DisableMpo = $true)
    Start-DobbexBackupSession -Label 'MPO' | Out-Null
    if ($DisableMpo) {
        Set-DobbexRegistry -Path 'HKLM:\SOFTWARE\Microsoft\Windows\DWM' -Name 'OverlayTestMode' -Value 5 -Type DWord | Out-Null
        Write-DobbexLog 'Multi-Plane Overlay (MPO) DISABLED (reduces DX11/DX12 stutter & black screens).' 'OK'
    } else {
        Remove-DobbexRegistryValue -Path 'HKLM:\SOFTWARE\Microsoft\Windows\DWM' -Name 'OverlayTestMode' | Out-Null
        Write-DobbexLog 'Multi-Plane Overlay (MPO) RESTORED to Windows default.' 'OK'
    }
    Save-DobbexBackup
}

function Enable-DobbexGpuMsiMode {
    param($Profile = $Script:SystemProfile)
    Start-DobbexBackupSession -Label 'GpuMsi' | Out-Null
    $applied = 0
    foreach ($gpu in @($Profile.Gpus)) {
        if ($gpu.SupportsMsi -and $gpu.MsiRegPath) {
            Set-DobbexRegistry -Path $gpu.MsiRegPath -Name 'MSISupported' -Value 1 -Type DWord | Out-Null
            $affinityPath = $gpu.MsiRegPath -replace 'MessageSignaledInterruptProperties$', 'Affinity Policy'
            Set-DobbexRegistry -Path $affinityPath -Name 'DevicePriority' -Value 3 -Type DWord | Out-Null
            Write-DobbexLog ("Enabled MSI Interrupt Mode (High Priority) for GPU: {0}" -f $gpu.Name) 'OK'
            $applied++
        }
    }
    if ($applied -eq 0) {
        Write-DobbexLog 'No PCIe GPU eligible for MSI Mode override was detected.' 'INFO'
    }
    Save-DobbexBackup
}

function Clear-DobbexShaderCache {
    Write-DobbexLog 'Cleaning DirectX, NVIDIA, AMD, and Intel GPU shader caches...' 'STEP'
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
    $freedBytes = [int64]0
    foreach ($p in $paths) {
        if (Test-Path -LiteralPath $p) {
            $items = @(Get-ChildItem -LiteralPath $p -Recurse -File -Force -ErrorAction SilentlyContinue)
            foreach ($f in $items) {
                $sz = $f.Length
                try {
                    Remove-Item -LiteralPath $f.FullName -Force -ErrorAction Stop
                    $freedBytes += $sz
                } catch { }
            }
        }
    }
    $mb = [Math]::Round($freedBytes / 1MB, 1)
    Write-DobbexLog ("GPU & DirectX Shader Cache cleaned ({0} MB freed)." -f $mb) 'OK'
    return $mb
}

function Invoke-DobbexGpuOptimize {
    param(
        $Profile = $Script:SystemProfile,
        $Ai = $Script:AiPlan,
        [switch]$CompetitiveNvidiaPState
    )

    Write-DobbexLog ("Optimizing GPU pipeline for {0} ({1})..." -f $Profile.PrimaryGpu.Name, $Profile.PrimaryGpu.Vendor) 'STEP'
    Start-DobbexBackupSession -Label 'GpuOptimize' | Out-Null

    # 1. Game Mode ON + DVR OFF
    Set-DobbexGameDvrAndMode -Optimize $true

    # 2. GraphicsDrivers stability & latency (never sets DisableIndependentFlip=1!)
    Set-DobbexRegistry -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\GraphicsDrivers' -Name 'TdrDelay' -Value 10 -Type DWord | Out-Null
    Set-DobbexRegistry -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\GraphicsDrivers' -Name 'TdrDdiDelay' -Value 10 -Type DWord | Out-Null
    Set-DobbexRegistry -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\GraphicsDrivers' -Name 'PlatformSupportMiracast' -Value 0 -Type DWord | Out-Null
    # Clean legacy bad tweak if user previously ran old batch script
    Remove-DobbexRegistryValue -Path 'HKLM:\SOFTWARE\Microsoft\Windows\DWM' -Name 'DisableIndependentFlip' | Out-Null

    # 3. HAGS (AI-decided)
    if ($null -ne $Ai -and $Ai.EnableHags) {
        Set-DobbexHags -Enable $true
    }

    # 4. MSI Mode
    if ($null -eq $Ai -or $Ai.EnableMsiMode) {
        Enable-DobbexGpuMsiMode -Profile $Profile
    }

    # 5. MPO Stutter Fix (on discrete NVIDIA/AMD GPUs)
    if ($null -ne $Ai -and $Ai.DisableMpo) {
        Set-DobbexMpo -DisableMpo $true
    }

    # 6. Per-GPU Vendor Safe & Proven Tweaks (iterates EVERY detected GPU using exact matched class key!)
    foreach ($gpu in @($Profile.Gpus)) {
        if ($gpu.Vendor -eq 'NVIDIA') {
            Write-DobbexLog ("Applying NVIDIA optimizations for {0}..." -f $gpu.Name) 'AI'
            Set-DobbexRegistry -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\GraphicsDrivers' -Name 'RmGpsPsEnablePerCpuCoreDpc' -Value 1 -Type DWord | Out-Null
            Set-DobbexRegistry -Path 'HKLM:\SYSTEM\CurrentControlSet\Services\nvlddmkm\Global\NVTweak' -Name 'DisplayPowerSaving' -Value 0 -Type DWord | Out-Null
            Set-DobbexRegistry -Path 'HKLM:\SYSTEM\CurrentControlSet\Services\nvlddmkm' -Name 'DisableWriteCombining' -Value 1 -Type DWord | Out-Null

            # Optional Desktop Competitive P-State Lock (NOT enabled by default on laptops)
            if ($CompetitiveNvidiaPState -and -not $Profile.IsLaptop -and $gpu.ClassRegPath) {
                Set-DobbexRegistry -Path $gpu.ClassRegPath -Name 'DisableDynamicPstate' -Value 1 -Type DWord | Out-Null
                Write-DobbexLog 'NVIDIA Competitive Dynamic P-State lock applied on matched GPU class.' 'WARN'
            }

            # Cleanly disable NVIDIA Telemetry service & scheduled tasks (NEVER deletes DriverStore DLLs!)
            Set-DobbexService -Name 'NvTelemetryContainer' -StartupType Disabled -StopNow | Out-Null
            foreach ($nvTask in @('NvTmMon_{B2FE1952-0186-46C3-BAEC-A80AA35AC5B8}', 'NvTmRep_{B2FE1952-0186-46C3-BAEC-A80AA35AC5B8}', 'NvTmRepOnLogon_{B2FE1952-0186-46C3-BAEC-A80AA35AC5B8}')) {
                Set-DobbexScheduledTaskState -TaskPath '\' -TaskName $nvTask -Disable $true | Out-Null
            }
        } elseif ($gpu.Vendor -eq 'AMD') {
            Write-DobbexLog ("Applying AMD Radeon optimizations for {0}..." -f $gpu.Name) 'AI'
            if ($gpu.ClassRegPath) {
                # Disable ULPS (Ultra Low Power State) - #1 fix for AMD clock drop stutter!
                Set-DobbexRegistry -Path $gpu.ClassRegPath -Name 'EnableUlps' -Value 0 -Type DWord | Out-Null
                Set-DobbexRegistry -Path $gpu.ClassRegPath -Name 'EnableUlps_NA' -Value '0' -Type String | Out-Null
                Set-DobbexRegistry -Path $gpu.ClassRegPath -Name 'PP_SclkDeepSleepDisable' -Value 1 -Type DWord | Out-Null
                $umdPath = Join-Path $gpu.ClassRegPath 'UMD'
                if (Test-Path -LiteralPath $umdPath) {
                    Set-DobbexRegistry -Path $umdPath -Name 'StutterMode' -Value 0 -Type DWord | Out-Null
                }
            }
            foreach ($amdTask in @('AMDInstallLauncher', 'AMDLinkUpdate', 'StartCN', 'StartDVR', 'ModifyLinkUpdate')) {
                Set-DobbexScheduledTaskState -TaskPath '\' -TaskName $amdTask -Disable $true | Out-Null
            }
        } elseif ($gpu.Vendor -eq 'Intel') {
            Write-DobbexLog ("Applying Intel Graphics optimizations for {0}..." -f $gpu.Name) 'AI'
            if ($gpu.IsIntegrated -and $Profile.PrimaryGpu.Name -eq $gpu.Name) {
                $segSize = if ($Profile.RamTotalGB -ge 15.5) { 1024 } elseif ($Profile.RamTotalGB -ge 7.5) { 512 } else { 256 }
                Set-DobbexRegistry -Path 'HKLM:\SOFTWARE\Intel\GMM' -Name 'DedicatedSegmentSize' -Value $segSize -Type DWord | Out-Null
                if ($gpu.ClassRegPath) {
                    Set-DobbexRegistry -Path $gpu.ClassRegPath -Name 'IncreaseFixedSegment' -Value 1 -Type DWord | Out-Null
                }
                Write-DobbexLog ("Configured Intel iGPU DedicatedSegmentSize hint to {0} MB." -f $segSize) 'OK'
            }
        }
    }

    Save-DobbexBackup
    Write-DobbexLog 'GPU & DirectX optimization completed.' 'OK'
}

# ==============================================================================
# SECTION 5C: RAM, MEMORY & STORAGE OPTIMIZER
# ==============================================================================

function Invoke-DobbexRamStorageOptimize {
    param($Profile = $Script:SystemProfile, $Ai = $Script:AiPlan)

    Write-DobbexLog ("Optimizing RAM ({0} GB, {1}) & Storage ({2})..." -f $Profile.RamTotalGB, $Profile.RamTier, $Profile.DiskType) 'STEP'
    Start-DobbexBackupSession -Label 'RamStorage' | Out-Null

    # 1. Exact RAM-calibrated SvcHostSplitThresholdInKB
    Set-DobbexRegistry -Path 'HKLM:\SYSTEM\CurrentControlSet\Control' -Name 'SvcHostSplitThresholdInKB' -Value $Profile.RamTotalKB -Type DWord | Out-Null
    Write-DobbexLog ("Calibrated SvcHostSplitThresholdInKB = {0} KB (exact installed RAM)." -f $Profile.RamTotalKB) 'OK'

    # 2. Memory Management (explicitly ensures LargeSystemCache=0 to fix gaming stutter!)
    $mmPath = 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Memory Management'
    Set-DobbexRegistry -Path $mmPath -Name 'LargeSystemCache' -Value 0 -Type DWord | Out-Null
    Set-DobbexRegistry -Path $mmPath -Name 'ClearPageFileAtShutdown' -Value 0 -Type DWord | Out-Null

    $disablePaging = if ($null -ne $Ai) { $Ai.DisablePagingExec } else { $Profile.RamTotalGB -ge 15.5 }
    $keepComp      = if ($null -ne $Ai) { $Ai.KeepMemCompression } else { $Profile.RamTotalGB -lt 15.5 }

    Set-DobbexRegistry -Path $mmPath -Name 'DisablePagingExecutive' -Value $(if ($disablePaging) { 1 } else { 0 }) -Type DWord | Out-Null

    # 3. Tier-Aware Memory Compression
    try {
        if ($keepComp) {
            Enable-MMAgent -MemoryCompression -ErrorAction SilentlyContinue
            Write-DobbexLog ("Memory Compression KEPT ON (Safe for {0} GB RAM - prevents game OOM crashes)." -f $Profile.RamTotalGB) 'SAFE'
        } else {
            Disable-MMAgent -MemoryCompression -ErrorAction SilentlyContinue
            Write-DobbexLog ("Memory Compression DISABLED ({0} GB RAM detected - eliminates CPU decompression lag)." -f $Profile.RamTotalGB) 'OK'
        }
    } catch { }

    # 4. NTFS & Storage Latency Optimizations
    Invoke-DobbexProcess -FilePath 'fsutil.exe' -Arguments 'behavior set disablelastaccess 1' -TimeoutSeconds 10 | Out-Null
    Invoke-DobbexProcess -FilePath 'fsutil.exe' -Arguments 'behavior set disable8dot3 1' -TimeoutSeconds 10 | Out-Null
    Set-DobbexRegistry -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\FileSystem' -Name 'NtfsMemoryUsage' -Value 2 -Type DWord | Out-Null
    Set-DobbexRegistry -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\FileSystem' -Name 'NtfsDisableLastAccessUpdate' -Value 1 -Type DWord | Out-Null

    if ($Profile.IsSsd) {
        # Ensure SSD TRIM is active and disable SysMain (Superfetch)
        Invoke-DobbexProcess -FilePath 'fsutil.exe' -Arguments 'behavior set DisableDeleteNotify 0' -TimeoutSeconds 10 | Out-Null
        Set-DobbexService -Name 'SysMain' -StartupType Disabled -StopNow | Out-Null
        Write-DobbexLog ("SSD/NVMe detected ({0}): TRIM verified ON and SysMain disabled." -f $Profile.DiskType) 'OK'
    } else {
        # Keep SysMain ON for mechanical HDDs!
        Set-DobbexService -Name 'SysMain' -StartupType Automatic -StartNow | Out-Null
        Write-DobbexLog 'Mechanical HDD detected: SysMain KEPT ON so Windows & games load faster.' 'SAFE'
    }

    Save-DobbexBackup
    Write-DobbexLog 'RAM & Storage optimization completed.' 'OK'
}

function Invoke-DobbexLiveRamClean {
    Write-DobbexLog 'Running Live Standby / Working Set RAM Purge...' 'STEP'
    $beforeMB = 0
    try {
        $osBefore = Get-CimInstance -ClassName Win32_OperatingSystem -ErrorAction SilentlyContinue
        if ($null -ne $osBefore) { $beforeMB = [int][Math]::Round($osBefore.FreePhysicalMemory / 1024) }
    } catch { }

    try {
        if (-not ('DobbexRamCleaner' -as [type])) {
            $csCode = @'
using System;
using System.Runtime.InteropServices;
public static class DobbexRamCleaner {
    [DllImport("psapi.dll", SetLastError = true)]
    public static extern bool EmptyWorkingSet(IntPtr hProcess);
}
'@
            Add-Type -TypeDefinition $csCode -ErrorAction Stop
        }

        $procs = @(Get-Process -ErrorAction SilentlyContinue)
        $cleaned = 0
        foreach ($p in $procs) {
            try {
                if ($p.Id -gt 4 -and $p.Handle -ne [IntPtr]::Zero) {
                    if ([DobbexRamCleaner]::EmptyWorkingSet($p.Handle)) {
                        $cleaned++
                    }
                }
            } catch { }
        }
        [System.GC]::Collect()
        [System.GC]::WaitForPendingFinalizers()
        Start-Sleep -Milliseconds 300

        $afterMB = $beforeMB
        $osAfter = Get-CimInstance -ClassName Win32_OperatingSystem -ErrorAction SilentlyContinue
        if ($null -ne $osAfter) { $afterMB = [int][Math]::Round($osAfter.FreePhysicalMemory / 1024) }
        $freed = [Math]::Max(0, ($afterMB - $beforeMB))
        Write-DobbexLog ("Live RAM Purge complete: trimmed {0} processes | Freed ~{1} MB | Free RAM now: {2} MB." -f $cleaned, $freed, $afterMB) 'OK'
        return $freed
    } catch {
        Write-DobbexLog ("Live RAM Purge partial warning: {0}" -f $_.Exception.Message) 'WARN'
        return 0
    }
}

function Invoke-DobbexJunkCleaner {
    param([switch]$IncludeWindowsUpdateCache)

    Write-DobbexLog 'Scanning and cleaning temporary files, logs, and crash dumps...' 'STEP'
    $freedBytes = [int64]0

    $targets = @(
        $env:TEMP,
        (Join-Path $env:SystemRoot 'Temp'),
        (Join-Path $env:LOCALAPPDATA 'CrashDumps'),
        (Join-Path $env:SystemRoot 'Minidump'),
        (Join-Path $env:SystemRoot 'SoftwareDistribution\DeliveryOptimization')
    )

    $wuWasRunning = $false
    if ($IncludeWindowsUpdateCache) {
        $wu = Get-Service -Name 'wuauserv' -ErrorAction SilentlyContinue
        if ($null -ne $wu -and $wu.Status -eq 'Running') {
            $wuWasRunning = $true
            Stop-Service -Name 'wuauserv' -Force -ErrorAction SilentlyContinue
        }
        $targets += (Join-Path $env:SystemRoot 'SoftwareDistribution\Download')
    }

    foreach ($dir in $targets) {
        if (-not $dir -or -not (Test-Path -LiteralPath $dir)) { continue }
        Invoke-DobbexUiPump
        $files = @(Get-ChildItem -LiteralPath $dir -Recurse -File -Force -ErrorAction SilentlyContinue)
        foreach ($f in $files) {
            $sz = $f.Length
            try {
                Remove-Item -LiteralPath $f.FullName -Force -ErrorAction Stop
                $freedBytes += $sz
            } catch { }
        }
    }

    if ($wuWasRunning) {
        Start-Service -Name 'wuauserv' -ErrorAction SilentlyContinue
    }

    # Also clean GPU shader caches
    $shaderMB = Clear-DobbexShaderCache
    $totalMB = [Math]::Round(($freedBytes / 1MB) + $shaderMB, 1)
    Write-DobbexLog ("Deep Junk & Cache Cleanup complete: reclaimed {0} MB total." -f $totalMB) 'OK'
    return $totalMB
}

# ==============================================================================
# SECTION 5D: NETWORK & LOW-PING OPTIMIZER (100% WI-FI PROTECTED)
# ==============================================================================

function Invoke-DobbexNetworkOptimize {
    param($Profile = $Script:SystemProfile, $Ai = $Script:AiPlan)

    Write-DobbexLog 'Optimizing Windows 10 Network Stack & Gaming Ping (Wi-Fi Protected)...' 'STEP'
    Start-DobbexBackupSession -Label 'NetworkOptimize' | Out-Null

    # 1. MMCSS Network Throttling Off & SystemResponsiveness
    $respVal = if ($null -ne $Ai) { $Ai.NetResponsiveness } else { 10 }
    $mmProfile = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile'
    Set-DobbexRegistry -Path $mmProfile -Name 'NetworkThrottlingIndex' -Value 4294967295 -Type DWord | Out-Null
    Set-DobbexRegistry -Path $mmProfile -Name 'SystemResponsiveness' -Value $respVal -Type DWord | Out-Null

    # 2. Modern Windows 10 TCP/IP Stack Tuning (Safe & High Throughput - preserves AutoTuning=Normal & RSS=Enabled!)
    $netshCmds = @(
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
    )
    foreach ($nc in $netshCmds) {
        Invoke-DobbexProcess -FilePath 'netsh.exe' -Arguments $nc -TimeoutSeconds 10 | Out-Null
    }

    # 3. DNS Cache Optimization (faster lookups, zero stale negative cache)
    Set-DobbexRegistry -Path 'HKLM:\SYSTEM\CurrentControlSet\Services\Dnscache\Parameters' -Name 'MaxCacheTtl' -Value 86400 -Type DWord | Out-Null
    Set-DobbexRegistry -Path 'HKLM:\SYSTEM\CurrentControlSet\Services\Dnscache\Parameters' -Name 'MaxNegativeCacheTtl' -Value 0 -Type DWord | Out-Null

    # 4. Per-Active-Interface Nagle Disabler (applies ONLY to real active IPv4 GUID interfaces!)
    $nagleCount = 0
    $ifRoot = 'HKLM:\SYSTEM\CurrentControlSet\Services\Tcpip\Parameters\Interfaces'
    try {
        $activeGuids = @()
        $upNics = @(Get-NetAdapter -ErrorAction SilentlyContinue | Where-Object { $_.Status -eq 'Up' })
        foreach ($nic in $upNics) {
            if ($nic.InterfaceGuid) { $activeGuids += $nic.InterfaceGuid }
        }

        if ($activeGuids.Count -gt 0) {
            foreach ($g in $activeGuids) {
                $ifKey = Join-Path $ifRoot $g
                if (Test-Path -LiteralPath $ifKey) {
                    Set-DobbexRegistry -Path $ifKey -Name 'TcpAckFrequency' -Value 1 -Type DWord | Out-Null
                    Set-DobbexRegistry -Path $ifKey -Name 'TCPNoDelay' -Value 1 -Type DWord | Out-Null
                    Set-DobbexRegistry -Path $ifKey -Name 'TcpDelAckTicks' -Value 0 -Type DWord | Out-Null
                    $nagleCount++
                }
            }
        }
    } catch { }
    Write-DobbexLog ("Disabled Nagle's Algorithm on {0} active network interface(s)." -f $nagleCount) 'OK'

    # 5. Safe NIC Power-Saving Disabler via Set-NetAdapterAdvancedProperty
    # STRICT RULE: Only disables power-saving sleep/EEE lag properties. NEVER zeros SpeedDuplex, RSS, or Buffers!
    $safePowerDisableKeywords = @(
        '*EEE', 'EEELinkAdvertisement', 'EnableGreenEthernet', 'GreenEthernet',
        'PowerSavingMode', 'AutoPowerSaveModeEnabled', 'UltraLowPowerMode',
        'AdvancedEEE', 'GigaLite', 'ReduceSpeedOnPowerDown', 'S5WakeOnLan'
    )
    $nicTweaked = 0
    try {
        $upNics = @(Get-NetAdapter -ErrorAction SilentlyContinue | Where-Object { $_.Status -eq 'Up' -and $_.Virtual -eq $false })
        foreach ($nic in $upNics) {
            $advProps = @(Get-NetAdapterAdvancedProperty -Name $nic.Name -ErrorAction SilentlyContinue)
            foreach ($ap in $advProps) {
                if ($safePowerDisableKeywords -contains $ap.RegistryKeyword) {
                    try {
                        Set-NetAdapterAdvancedProperty -Name $nic.Name -RegistryKeyword $ap.RegistryKeyword -RegistryValue 0 -NoRestart -ErrorAction Stop | Out-Null
                        $nicTweaked++
                    } catch { }
                }
            }
        }
    } catch { }
    Write-DobbexLog ("Disabled {0} NIC power-saving lag flag(s) without affecting Wi-Fi or link speed." -f $nicTweaked) 'SAFE'

    # 6. Verify Wi-Fi & Core Network Services remain active
    foreach ($coreNet in @('WlanSvc', 'Dhcp', 'Dnscache', 'NlaSvc', 'Netman')) {
        $svc = Get-Service -Name $coreNet -ErrorAction SilentlyContinue
        if ($null -ne $svc -and $svc.StartType -eq 'Disabled') {
            Set-Service -Name $coreNet -StartupType Automatic -ErrorAction SilentlyContinue
        }
    }

    Invoke-DobbexProcess -FilePath 'ipconfig.exe' -Arguments '/flushdns' -TimeoutSeconds 10 | Out-Null
    Save-DobbexBackup
    Write-DobbexLog 'Network & Low-Ping optimization completed (Wi-Fi 100% protected).' 'OK'
}

function Test-DobbexDnsLatency {
    Write-DobbexLog 'Benchmarking Gaming DNS providers (ping latency test)...' 'STEP'
    $providers = @(
        [PSCustomObject]@{ Name = 'Cloudflare'; Primary = '1.1.1.1';       Secondary = '1.0.0.1' },
        [PSCustomObject]@{ Name = 'Google';     Primary = '8.8.8.8';       Secondary = '8.8.4.4' },
        [PSCustomObject]@{ Name = 'Quad9';      Primary = '9.9.9.9';       Secondary = '149.112.112.112' },
        [PSCustomObject]@{ Name = 'OpenDNS';    Primary = '208.67.222.222'; Secondary = '208.67.220.220' },
        [PSCustomObject]@{ Name = 'AdGuard';    Primary = '94.140.14.14';  Secondary = '94.140.15.15' }
    )

    $results = New-Object System.Collections.Generic.List[object]
    $ping = New-Object System.Net.NetworkInformation.Ping

    foreach ($p in $providers) {
        Invoke-DobbexUiPump
        $samples = New-Object System.Collections.Generic.List[int]
        for ($i = 0; $i -lt 3; $i++) {
            try {
                $reply = $ping.Send($p.Primary, 700)
                if ($reply.Status -eq [System.Net.NetworkInformation.IPStatus]::Success) {
                    $samples.Add([int]$reply.RoundtripTime)
                }
            } catch { }
        }
        $avgMs = if ($samples.Count -gt 0) {
            [int][Math]::Round(($samples | Measure-Object -Average).Average)
        } else { 999 }

        $results.Add([PSCustomObject]@{
            Name      = $p.Name
            Primary   = $p.Primary
            Secondary = $p.Secondary
            AvgMs     = $avgMs
            Status    = if ($avgMs -lt 999) { "{0} ms" -f $avgMs } else { 'Timeout' }
        })
    }
    $ping.Dispose()

    $sorted = @($results | Sort-Object AvgMs)
    foreach ($r in $sorted) {
        Write-DobbexLog ("  DNS {0,-10} ({1,-15}) -> {2}" -f $r.Name, $r.Primary, $r.Status) 'INFO'
    }
    if ($sorted.Count -gt 0 -and $sorted[0].AvgMs -lt 999) {
        Write-DobbexLog ("Fastest Gaming DNS detected: {0} ({1}) at {2} ms!" -f $sorted[0].Name, $sorted[0].Primary, $sorted[0].AvgMs) 'AI'
    }
    return $sorted
}

function Set-DobbexDnsProvider {
    param(
        [Parameter(Mandatory = $true)][ValidateSet('Cloudflare', 'Google', 'Quad9', 'OpenDNS', 'AdGuard', 'AutoDHCP')][string]$Provider
    )

    Start-DobbexBackupSession -Label 'DnsSwitch' | Out-Null
    $dnsMap = @{
        'Cloudflare' = @('1.1.1.1', '1.0.0.1')
        'Google'     = @('8.8.8.8', '8.8.4.4')
        'Quad9'      = @('9.9.9.9', '149.112.112.112')
        'OpenDNS'    = @('208.67.222.222', '208.67.220.220')
        'AdGuard'    = @('94.140.14.14', '94.140.15.15')
    }

    $upAdapters = @(Get-NetAdapter -ErrorAction SilentlyContinue | Where-Object { $_.Status -eq 'Up' -and $_.Virtual -eq $false })
    if ($upAdapters.Count -eq 0) {
        $upAdapters = @(Get-NetAdapter -ErrorAction SilentlyContinue | Where-Object { $_.Status -eq 'Up' })
    }

    $changed = 0
    foreach ($ad in $upAdapters) {
        try {
            if ($Provider -eq 'AutoDHCP') {
                Set-DnsClientServerAddress -InterfaceIndex $ad.ifIndex -ResetServerAddresses -ErrorAction Stop
            } else {
                Set-DnsClientServerAddress -InterfaceIndex $ad.ifIndex -ServerAddresses $dnsMap[$Provider] -ErrorAction Stop
            }
            $changed++
        } catch {
            Write-DobbexLog ("Could not update DNS on '{0}': {1}" -f $ad.Name, $_.Exception.Message) 'WARN'
        }
    }

    Invoke-DobbexProcess -FilePath 'ipconfig.exe' -Arguments '/flushdns' -TimeoutSeconds 10 | Out-Null
    Save-DobbexBackup
    if ($Provider -eq 'AutoDHCP') {
        Write-DobbexLog ("Reset DNS to Automatic (DHCP) on {0} active adapter(s)." -f $changed) 'OK'
    } else {
        Write-DobbexLog ("Applied {0} DNS ({1}) to {2} active adapter(s)." -f $Provider, ($dnsMap[$Provider] -join ', '), $changed) 'OK'
    }
}

function Repair-DobbexNetworkStack {
    Write-DobbexLog 'Running Network & Wi-Fi Health Repair...' 'STEP'
    foreach ($coreNet in @('WlanSvc', 'Dhcp', 'Dnscache', 'NlaSvc', 'Netman', 'WinHttpAutoProxySvc')) {
        $svc = Get-Service -Name $coreNet -ErrorAction SilentlyContinue
        if ($null -ne $svc) {
            if ($svc.StartType -eq 'Disabled') {
                Set-Service -Name $coreNet -StartupType Automatic -ErrorAction SilentlyContinue
            }
            if ($svc.Status -ne 'Running' -and $coreNet -ne 'WinHttpAutoProxySvc') {
                Start-Service -Name $coreNet -ErrorAction SilentlyContinue
            }
        }
    }
    Invoke-DobbexProcess -FilePath 'ipconfig.exe' -Arguments '/flushdns' -TimeoutSeconds 10 | Out-Null
    Invoke-DobbexProcess -FilePath 'netsh.exe' -Arguments 'winsock reset' -TimeoutSeconds 15 | Out-Null
    Write-DobbexLog 'DNS cache flushed, Winsock reset, and Wi-Fi services verified healthy.' 'OK'
}

# ==============================================================================
# SECTION 5E: SYSTEM DEBLOATER, TELEMETRY SHIELD & INPUT LATENCY
# ==============================================================================

function Invoke-DobbexSafeDebloat {
    Write-DobbexLog 'Running Safe Gaming Bloatware Removal (Store, Xbox, Audio & GPU Panels Protected)...' 'STEP'

    # Strictly safe bloat list - NEVER includes Store, Xbox, Calculator, Photos, Snipping Tool, Audio/GPU Control Panels
    $bloatPatterns = @(
        'king.com.CandyCrush*',
        'Microsoft.BingNews',
        'Microsoft.BingWeather',
        'Microsoft.BingFinance',
        'Microsoft.BingSports',
        'Microsoft.MicrosoftSolitaireCollection',
        'Microsoft.SkypeApp',
        'Microsoft.MixedReality.Portal',
        'Microsoft.Microsoft3DViewer',
        'Microsoft.WindowsFeedbackHub',
        'Microsoft.GetHelp',
        'Microsoft.Getstarted',
        'Microsoft.MicrosoftOfficeHub',
        'Microsoft.YourPhone',
        'Microsoft.People',
        'Microsoft.WindowsMaps',
        'Microsoft.Office.OneNote',
        'Microsoft.MSPaint',
        'Microsoft.549981C3F5F10',
        'Clipchamp.Clipchamp',
        'Microsoft.ZuneVideo',
        'Microsoft.ZuneMusic',
        'Microsoft.WindowsSoundRecorder',
        'Microsoft.Todos',
        'Microsoft.PowerAutomateDesktop',
        'SpotifyAB.SpotifyMusic',
        'Disney.37853FC22B2CE',
        'BytedancePte.Ltd.TikTok'
    )

    $removed = 0
    $total = $bloatPatterns.Count
    $idx = 0

    foreach ($pat in $bloatPatterns) {
        $idx++
        Invoke-DobbexUiPump
        try {
            $pkgs = @(Get-AppxPackage -Name $pat -ErrorAction SilentlyContinue)
            foreach ($pkg in $pkgs) {
                try {
                    Remove-AppxPackage -Package $pkg.PackageFullName -ErrorAction Stop
                    Write-DobbexLog ("Removed bloat app: {0}" -f $pkg.Name) 'OK'
                    $removed++
                } catch { }
            }
            $prov = @(Get-AppxProvisionedPackage -Online -ErrorAction SilentlyContinue | Where-Object { $_.DisplayName -like $pat })
            foreach ($pp in $prov) {
                try {
                    Remove-AppxProvisionedPackage -Online -PackageName $pp.PackageName -ErrorAction SilentlyContinue | Out-Null
                } catch { }
            }
        } catch { }
    }

    Write-DobbexLog ("Safe Debloat finished: removed {0} bloatware package(s). Store & Xbox intact." -f $removed) 'OK'
    return $removed
}

function Invoke-DobbexTelemetryPrivacy {
    Write-DobbexLog 'Disabling Windows 10 Telemetry, Ads, Spotlight & Background UWP Apps...' 'STEP'
    Start-DobbexBackupSession -Label 'TelemetryPrivacy' | Out-Null

    # Core Telemetry Policies
    Set-DobbexRegistry -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\DataCollection' -Name 'AllowTelemetry' -Value 0 -Type DWord | Out-Null
    Set-DobbexRegistry -Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\DataCollection' -Name 'AllowTelemetry' -Value 0 -Type DWord | Out-Null
    Set-DobbexRegistry -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\DataCollection' -Name 'DoNotShowFeedbackNotifications' -Value 1 -Type DWord | Out-Null

    # Disable Background UWP Apps (frees CPU & RAM without breaking Store/Xbox!)
    Set-DobbexRegistry -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\BackgroundAccessApplications' -Name 'GlobalUserDisabled' -Value 1 -Type DWord | Out-Null
    Set-DobbexRegistry -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Search' -Name 'BackgroundAppGlobalToggle' -Value 0 -Type DWord | Out-Null

    # Disable Advertising ID, Activity History, Tailored Experiences & Start Menu Ads
    Set-DobbexRegistry -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\AdvertisingInfo' -Name 'Enabled' -Value 0 -Type DWord | Out-Null
    Set-DobbexRegistry -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Privacy' -Name 'TailoredExperiencesWithDiagnosticDataEnabled' -Value 0 -Type DWord | Out-Null
    Set-DobbexRegistry -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\System' -Name 'EnableActivityFeed' -Value 0 -Type DWord | Out-Null
    Set-DobbexRegistry -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\System' -Name 'PublishUserActivities' -Value 0 -Type DWord | Out-Null
    Set-DobbexRegistry -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\System' -Name 'UploadUserActivities' -Value 0 -Type DWord | Out-Null

    $cdm = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager'
    foreach ($adVal in @('SubscribedContent-338388Enabled', 'SubscribedContent-338389Enabled', 'SubscribedContent-353694Enabled', 'SubscribedContent-353696Enabled', 'SystemPaneSuggestionsEnabled', 'SilentInstalledAppsEnabled', 'SoftLandingEnabled', 'RotatingLockScreenOverlayEnabled')) {
        Set-DobbexRegistry -Path $cdm -Name $adVal -Value 0 -Type DWord | Out-Null
    }

    # Disable Cortana & Bing Web Search in Start Menu
    Set-DobbexRegistry -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\Windows Search' -Name 'AllowCortana' -Value 0 -Type DWord | Out-Null
    Set-DobbexRegistry -Path 'HKCU:\Software\Policies\Microsoft\Windows\Explorer' -Name 'DisableSearchBoxSuggestions' -Value 1 -Type DWord | Out-Null

    # Disable Microsoft Edge Startup Boost & Background Running
    Set-DobbexRegistry -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Edge' -Name 'StartupBoostEnabled' -Value 0 -Type DWord | Out-Null
    Set-DobbexRegistry -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Edge' -Name 'BackgroundModeEnabled' -Value 0 -Type DWord | Out-Null

    # Disable Telemetry Scheduled Tasks
    $telemetryTasks = @(
        @{ Path = '\Microsoft\Windows\Application Experience\'; Name = 'Microsoft Compatibility Appraiser' },
        @{ Path = '\Microsoft\Windows\Application Experience\'; Name = 'ProgramDataUpdater' },
        @{ Path = '\Microsoft\Windows\Application Experience\'; Name = 'StartupAppTask' },
        @{ Path = '\Microsoft\Windows\Autochk\';                Name = 'Proxy' },
        @{ Path = '\Microsoft\Windows\Customer Experience Improvement Program\'; Name = 'Consolidator' },
        @{ Path = '\Microsoft\Windows\Customer Experience Improvement Program\'; Name = 'UsbCeip' },
        @{ Path = '\Microsoft\Windows\DiskDiagnostic\';         Name = 'Microsoft-Windows-DiskDiagnosticDataCollector' },
        @{ Path = '\Microsoft\Windows\Feedback\Siuf\';          Name = 'DmClient' },
        @{ Path = '\Microsoft\Windows\Feedback\Siuf\';          Name = 'DmClientOnScenarioDownload' },
        @{ Path = '\Microsoft\Windows\Windows Error Reporting\'; Name = 'QueueReporting' }
    )
    $disabledTasks = 0
    foreach ($t in $telemetryTasks) {
        if (Set-DobbexScheduledTaskState -TaskPath $t.Path -TaskName $t.Name -Disable $true) {
            $disabledTasks++
        }
    }

    Save-DobbexBackup
    Write-DobbexLog ("Telemetry, Ads, Edge Background & {0} telemetry scheduled task(s) disabled." -f $disabledTasks) 'OK'
}

function Add-DobbexTelemetryHosts {
    Write-DobbexLog 'Applying reversible DOBBEX HEX Telemetry Hosts Shield (Store/Xbox Auth Excluded)...' 'STEP'
    $hostsPath = Join-Path $env:SystemRoot 'System32\drivers\etc\hosts'

    # Strictly verified telemetry-only domains (NO login, NO Store, NO Xbox Live domains)
    $domains = @(
        'vortex.data.microsoft.com',
        'vortex-win.data.microsoft.com',
        'telecommand.telemetry.microsoft.com',
        'oca.telemetry.microsoft.com',
        'sqm.telemetry.microsoft.com',
        'watson.telemetry.microsoft.com',
        'watson.microsoft.com',
        'watson.ppe.telemetry.microsoft.com',
        'wes.df.telemetry.microsoft.com',
        'services.wes.df.telemetry.microsoft.com',
        'sqm.df.telemetry.microsoft.com',
        'telemetry.microsoft.com',
        'telemetry.appex.bing.net',
        'telemetry.urs.microsoft.com',
        'settings-sandbox.data.microsoft.com',
        'v10.vortex-win.data.microsoft.com',
        'v10.events.data.microsoft.com',
        'v10c.events.data.microsoft.com',
        'us-v10c.events.data.microsoft.com',
        'eu-v10c.events.data.microsoft.com',
        'self.events.data.microsoft.com',
        'functional.events.data.microsoft.com',
        'browser.events.data.msn.com',
        'arc.msn.com',
        'ris.api.iris.microsoft.com',
        'fd.api.iris.microsoft.com',
        'config.edge.skype.com',
        'ads.msn.com',
        'adnxs.com',
        'rad.msn.com'
    )

    try {
        Remove-DobbexTelemetryHosts -Silent | Out-Null
        $existing = ''
        if (Test-Path -LiteralPath $hostsPath) {
            $existing = Get-Content -LiteralPath $hostsPath -Raw -ErrorAction SilentlyContinue
        }
        $sb = New-Object System.Text.StringBuilder
        if ($existing) {
            [void]$sb.Append($existing.TrimEnd())
            [void]$sb.Append("`r`n`r`n")
        }
        [void]$sb.Append("# DOBBEX-HEX-START`r`n")
        foreach ($d in $domains) {
            [void]$sb.Append("0.0.0.0`t$d`r`n")
        }
        [void]$sb.Append("# DOBBEX-HEX-END`r`n")
        Set-Content -LiteralPath $hostsPath -Value $sb.ToString() -Encoding ASCII -Force -ErrorAction Stop
        $bk = Start-DobbexBackupSession
        $bk.HostsModified = $true
        Save-DobbexBackup
        Invoke-DobbexProcess -FilePath 'ipconfig.exe' -Arguments '/flushdns' -TimeoutSeconds 8 | Out-Null
        Write-DobbexLog ("Added {0} telemetry domains to hosts file (1-click removable)." -f $domains.Count) 'OK'
        return $true
    } catch {
        Write-DobbexLog ("Could not update hosts file (may be locked by AV): {0}" -f $_.Exception.Message) 'WARN'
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
            if (-not $Silent) { Write-DobbexLog 'Removed DOBBEX HEX entries from hosts file.' 'OK' }
        }
        return $true
    } catch {
        if (-not $Silent) { Write-DobbexLog ("Could not clean hosts file: {0}" -f $_.Exception.Message) 'WARN' }
        return $false
    }
}

function Invoke-DobbexInputLatency {
    param(
        $Profile = $Script:SystemProfile,
        $Ai = $Script:AiPlan,
        [switch]$IncludeVisuals
    )

    Write-DobbexLog 'Optimizing Raw Mouse Input, Keyboard Delay, USB Power & MMCSS Gaming Priority...' 'STEP'
    Start-DobbexBackupSession -Label 'InputLatency' | Out-Null

    # 1. Raw 1:1 Mouse Input (Disable Enhanced Pointer Precision / Acceleration)
    Set-DobbexRegistry -Path 'HKCU:\Control Panel\Mouse' -Name 'MouseSpeed' -Value '0' -Type String | Out-Null
    Set-DobbexRegistry -Path 'HKCU:\Control Panel\Mouse' -Name 'MouseThreshold1' -Value '0' -Type String | Out-Null
    Set-DobbexRegistry -Path 'HKCU:\Control Panel\Mouse' -Name 'MouseThreshold2' -Value '0' -Type String | Out-Null
    $linearX = [byte[]]@(
        0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,
        0xC0,0xCC,0x0C,0x00,0x00,0x00,0x00,0x00,
        0x80,0x99,0x19,0x00,0x00,0x00,0x00,0x00,
        0x40,0x66,0x26,0x00,0x00,0x00,0x00,0x00,
        0x00,0x33,0x33,0x00,0x00,0x00,0x00,0x00
    )
    $linearY = [byte[]]@(
        0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,
        0x00,0x00,0x38,0x00,0x00,0x00,0x00,0x00,
        0x00,0x00,0x70,0x00,0x00,0x00,0x00,0x00,
        0x00,0x00,0xA8,0x00,0x00,0x00,0x00,0x00,
        0x00,0x00,0xE0,0x00,0x00,0x00,0x00,0x00
    )
    Set-DobbexRegistry -Path 'HKCU:\Control Panel\Mouse' -Name 'SmoothMouseXCurve' -Value $linearX -Type Binary | Out-Null
    Set-DobbexRegistry -Path 'HKCU:\Control Panel\Mouse' -Name 'SmoothMouseYCurve' -Value $linearY -Type Binary | Out-Null

    # 2. Keyboard Response Delay & Repeat Rate
    Set-DobbexRegistry -Path 'HKCU:\Control Panel\Keyboard' -Name 'KeyboardDelay' -Value '0' -Type String | Out-Null
    Set-DobbexRegistry -Path 'HKCU:\Control Panel\Keyboard' -Name 'KeyboardSpeed' -Value '31' -Type String | Out-Null

    # 3. USB Selective Suspend OFF (prevents gaming mouse/headset disconnects & polling drops)
    Set-DobbexRegistry -Path 'HKLM:\SYSTEM\CurrentControlSet\Services\USB' -Name 'DisableSelectiveSuspend' -Value 1 -Type DWord | Out-Null

    # 4. MMCSS Games Task Priority (verified Windows 10 real-time audio/game scheduler)
    $gamesMm = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile\Tasks\Games'
    Set-DobbexRegistry -Path $gamesMm -Name 'Affinity' -Value 0 -Type DWord | Out-Null
    Set-DobbexRegistry -Path $gamesMm -Name 'Background Only' -Value 'False' -Type String | Out-Null
    Set-DobbexRegistry -Path $gamesMm -Name 'Clock Rate' -Value 10000 -Type DWord | Out-Null
    Set-DobbexRegistry -Path $gamesMm -Name 'GPU Priority' -Value 8 -Type DWord | Out-Null
    Set-DobbexRegistry -Path $gamesMm -Name 'Priority' -Value 6 -Type DWord | Out-Null
    Set-DobbexRegistry -Path $gamesMm -Name 'Scheduling Category' -Value 'High' -Type String | Out-Null
    Set-DobbexRegistry -Path $gamesMm -Name 'SFIO Priority' -Value 'High' -Type String | Out-Null
    Set-DobbexRegistry -Path $gamesMm -Name 'Latency Sensitive' -Value 'True' -Type String | Out-Null

    # 5. Explorer Startup Delay & Menu Snappiness
    Set-DobbexRegistry -Path 'HKCU:\Control Panel\Desktop' -Name 'MenuShowDelay' -Value '0' -Type String | Out-Null
    Set-DobbexRegistry -Path 'HKCU:\Control Panel\Desktop' -Name 'AutoEndTasks' -Value '1' -Type String | Out-Null
    Set-DobbexRegistry -Path 'HKCU:\Control Panel\Desktop' -Name 'WaitToKillAppTimeout' -Value '2000' -Type String | Out-Null
    Set-DobbexRegistry -Path 'HKCU:\Control Panel\Desktop' -Name 'HungAppTimeout' -Value '1000' -Type String | Out-Null
    Set-DobbexRegistry -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Serialize' -Name 'StartupDelayInMSec' -Value 0 -Type DWord | Out-Null

    # 6. Visual Effects Performance Trim (keeps smooth fonts & thumbnails!)
    if ($IncludeVisuals -or ($null -ne $Ai -and $Ai.AggressiveVisuals)) {
        Set-DobbexRegistry -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize' -Name 'EnableTransparency' -Value 0 -Type DWord | Out-Null
        Set-DobbexRegistry -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\VisualEffects' -Name 'VisualFXSetting' -Value 3 -Type DWord | Out-Null
        Set-DobbexRegistry -Path 'HKCU:\Control Panel\Desktop\WindowMetrics' -Name 'MinAnimate' -Value '0' -Type String | Out-Null
        Set-DobbexRegistry -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' -Name 'TaskbarAnimations' -Value 0 -Type DWord | Out-Null
        Set-DobbexRegistry -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' -Name 'ListviewAlphaSelect' -Value 0 -Type DWord | Out-Null
        Set-DobbexRegistry -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' -Name 'IconsOnly' -Value 0 -Type DWord | Out-Null
        Set-DobbexRegistry -Path 'HKCU:\Control Panel\Desktop' -Name 'FontSmoothing' -Value '2' -Type String | Out-Null
        Write-DobbexLog 'Visual Effects trimmed for max FPS (Transparency & Animations OFF; crisp fonts & thumbnails preserved).' 'OK'
    }

    Save-DobbexBackup
    Write-DobbexLog 'Input Latency, Mouse 1:1, USB & MMCSS Gaming optimization completed.' 'OK'
}

# ==============================================================================
# SECTION 5F: SMART SERVICES MANAGER (NO WI-FI DISABLE - WHITELIST PROTECTED)
# ==============================================================================

function Invoke-DobbexServicesSafePreset {
    param($Profile = $Script:SystemProfile)

    Write-DobbexLog 'Applying Safe Gaming Services Preset (Wi-Fi, Defender, Store, Xbox, Update, Audio & Anti-Cheat Protected)...' 'STEP'
    Start-DobbexBackupSession -Label 'ServicesSafe' | Out-Null

    $safeDisableList = @(
        'DiagTrack',
        'dmwappushservice',
        'RetailDemo',
        'Fax',
        'MapsBroker',
        'WerSvc',
        'RemoteRegistry',
        'WMPNetworkSvc',
        'diagnosticshub.standardcollector.service',
        'wisvc'
    )

    if ($null -ne $Profile -and $Profile.IsSsd) {
        $safeDisableList += 'SysMain'
    }

    $cnt = 0
    foreach ($s in $safeDisableList) {
        if (Set-DobbexService -Name $s -StartupType Disabled -StopNow) { $cnt++ }
    }

    Save-DobbexBackup
    Write-DobbexLog ("Safe Gaming Services Preset applied: disabled {0} junk/telemetry service(s). All core & Wi-Fi services untouched." -f $cnt) 'OK'
}

function Invoke-DobbexServicesCompetitivePreset {
    param($Profile = $Script:SystemProfile)

    Write-DobbexLog 'Applying Competitive Max FPS Services Preset (Wi-Fi, Audio, Defender, Store & Anti-Cheat Protected)...' 'STEP'
    Invoke-DobbexServicesSafePreset -Profile $Profile

    $compExtraList = @(
        'WSearch',
        'TabletInputService',
        'lfsvc',
        'WalletService',
        'PhoneSvc',
        'SensorService',
        'SensorDataService',
        'SensrSvc',
        'SharedAccess',
        'WpcMonSvc',
        'TapiSrv',
        'SEMgrSvc',
        'SCardSvr',
        'ScDeviceEnum',
        'SCPolicySvc',
        'TrkWks',
        'CscService',
        'wercplsupport'
    )

    $cnt = 0
    foreach ($s in $compExtraList) {
        if (Set-DobbexService -Name $s -StartupType Disabled -StopNow) { $cnt++ }
    }

    Save-DobbexBackup
    Write-DobbexLog ("Competitive Services Preset applied: disabled {0} additional background service(s). Wi-Fi & Anti-Cheat 100% protected." -f $cnt) 'OK'
}

function Set-DobbexFeatureToggle {
    param(
        [Parameter(Mandatory = $true)][ValidateSet('WindowsUpdate', 'Xbox', 'Print', 'Bluetooth', 'RemoteAccess', 'WindowsSearch')][string]$Feature,
        [Parameter(Mandatory = $true)][bool]$Enable
    )

    Start-DobbexBackupSession -Label ("Toggle_{0}" -f $Feature) | Out-Null

    $featureMap = @{
        'WindowsUpdate' = @{ Services = @('wuauserv', 'UsoSvc', 'WaaSMedicSvc', 'BITS', 'DoSvc'); EnableMode = 'Manual' }
        'Xbox'          = @{ Services = @('XblAuthManager', 'XblGameSave', 'XboxGipSvc', 'XboxNetApiSvc'); EnableMode = 'Manual' }
        'Print'         = @{ Services = @('Spooler', 'PrintNotify'); EnableMode = 'Automatic' }
        'Bluetooth'     = @{ Services = @('bthserv', 'BTAGService', 'BthAvctpSvc'); EnableMode = 'Manual' }
        'RemoteAccess'  = @{ Services = @('TermService', 'SessionEnv', 'UmRdpService', 'RasMan', 'RemoteAccess'); EnableMode = 'Manual' }
        'WindowsSearch' = @{ Services = @('WSearch'); EnableMode = 'Automatic' }
    }

    $cfg = $featureMap[$Feature]
    $mode = if ($Enable) { $cfg.EnableMode } else { 'Disabled' }
    $cnt = 0

    foreach ($svcName in $cfg.Services) {
        if ($Enable) {
            if (Set-DobbexService -Name $svcName -StartupType $mode -StartNow) { $cnt++ }
        } else {
            if (Set-DobbexService -Name $svcName -StartupType Disabled -StopNow) { $cnt++ }
        }
    }

    Save-DobbexBackup
    Write-DobbexLog ("Feature '{0}' -> {1} ({2} service(s) updated)." -f $Feature, $(if ($Enable) { 'RE-ENABLED' } else { 'DISABLED' }), $cnt) 'OK'
}

function Restore-DobbexDefaultServices {
    Write-DobbexLog 'Restoring Windows 10 services to safe factory startup types...' 'STEP'

    $autoServices = @('WlanSvc', 'Dhcp', 'Dnscache', 'NlaSvc', 'Netman', 'AudioSrv', 'AudioEndpointBuilder', 'Spooler', 'WSearch', 'SysMain', 'W32Time', 'WinDefend', 'EventLog', 'Schedule', 'Power', 'PlugPlay', 'ProfSvc', 'CryptSvc', 'BFE', 'MpsSvc')
    $manualServices = @('wuauserv', 'BITS', 'UsoSvc', 'XblAuthManager', 'XblGameSave', 'XboxGipSvc', 'XboxNetApiSvc', 'bthserv', 'BTAGService', 'BthAvctpSvc', 'TermService', 'SessionEnv', 'UmRdpService', 'TabletInputService', 'lfsvc', 'PhoneSvc', 'SensorService', 'WerSvc', 'DiagTrack', 'dmwappushservice', 'MapsBroker', 'TrkWks', 'WinHttpAutoProxySvc')

    $cnt = 0
    foreach ($s in $autoServices) {
        $svc = Get-Service -Name $s -ErrorAction SilentlyContinue
        if ($null -ne $svc) {
            try { Set-Service -Name $s -StartupType Automatic -ErrorAction SilentlyContinue; $cnt++ } catch { }
        }
    }
    foreach ($s in $manualServices) {
        $svc = Get-Service -Name $s -ErrorAction SilentlyContinue
        if ($null -ne $svc) {
            try { Set-Service -Name $s -StartupType Manual -ErrorAction SilentlyContinue; $cnt++ } catch { }
        }
    }

    Write-DobbexLog ("Restored {0} Windows 10 services to safe factory startup types." -f $cnt) 'OK'
}

# ==============================================================================
# SECTION 5G: 1-CLICK AI AUTO-OPTIMIZE, DIAGNOSTICS & FACTORY RESET
# ==============================================================================

function Invoke-DobbexAiAutoOptimize {
    param([switch]$SkipRestorePoint)

    if ($null -eq $Script:SystemProfile) {
        $Script:SystemProfile = Get-DobbexSystemProfile
    }
    $aiBefore = Invoke-DobbexAiAnalysis -Profile $Script:SystemProfile
    $scoreBefore = $aiBefore.HealthScore

    Write-DobbexLog '====================================================================' 'AI'
    Write-DobbexLog ("DOBBEX HEX AI AUTO-OPTIMIZE STARTING | PROFILE: {0}" -f $aiBefore.ProfileTitle) 'AI'
    Write-DobbexLog ("Hardware: {0} ({1}) | {2} | {3} GB RAM | {4}" -f $Script:SystemProfile.Cpu.DisplayName, $Script:SystemProfile.Cpu.GenLabel, $Script:SystemProfile.PrimaryGpu.Name, $Script:SystemProfile.RamTotalGB, $Script:SystemProfile.DiskType) 'AI'
    Write-DobbexLog '====================================================================' 'AI'

    Start-DobbexBackupSession -Label 'AI_AutoOptimize' | Out-Null

    # Step 1: Safety Restore Point
    if (-not $SkipRestorePoint) {
        Set-DobbexProgress -Percent 8 -Status 'Step 1/8: Creating System Restore Point...'
        New-DobbexRestorePoint -Description 'DOBBEX_HEX_AI_PreOptimize' | Out-Null
    }

    # Step 2: CPU & Power Engine
    Set-DobbexProgress -Percent 20 -Status 'Step 2/8: Optimizing CPU & DOBBEX Ultimate Power Plan...'
    Invoke-DobbexCpuOptimize -Profile $Script:SystemProfile -Ai $aiBefore -PriorityValue 38

    # Step 3: GPU, DirectX & FPS Engine
    Set-DobbexProgress -Percent 36 -Status 'Step 3/8: Optimizing GPU, Game Mode, DVR, MSI Mode & HAGS...'
    Invoke-DobbexGpuOptimize -Profile $Script:SystemProfile -Ai $aiBefore

    # Step 4: RAM & Storage Engine
    Set-DobbexProgress -Percent 52 -Status 'Step 4/8: Optimizing RAM, Memory Compression & Storage...'
    Invoke-DobbexRamStorageOptimize -Profile $Script:SystemProfile -Ai $aiBefore

    # Step 5: Network & Low-Ping Engine (Wi-Fi Protected)
    Set-DobbexProgress -Percent 66 -Status 'Step 5/8: Optimizing Network & Gaming Ping (Wi-Fi Protected)...'
    Invoke-DobbexNetworkOptimize -Profile $Script:SystemProfile -Ai $aiBefore

    # Step 6: Debloat, Telemetry & Input Latency
    Set-DobbexProgress -Percent 78 -Status 'Step 6/8: Trimming Telemetry, Bloat, Input Lag & Visuals...'
    Invoke-DobbexTelemetryPrivacy
    Invoke-DobbexSafeDebloat | Out-Null
    Invoke-DobbexInputLatency -Profile $Script:SystemProfile -Ai $aiBefore -IncludeVisuals:$aiBefore.AggressiveVisuals

    # Step 7: Safe Gaming Services Preset
    Set-DobbexProgress -Percent 90 -Status 'Step 7/8: Applying Safe Gaming Services Preset...'
    Invoke-DobbexServicesSafePreset -Profile $Script:SystemProfile

    # Step 8: Clean Shader/Temp Junk + Live RAM Purge + Rescan Score
    Set-DobbexProgress -Percent 96 -Status 'Step 8/8: Purging Junk/Shaders & Verifying New Health Score...'
    Invoke-DobbexJunkCleaner | Out-Null
    Invoke-DobbexLiveRamClean | Out-Null
    Save-DobbexBackup

    $newProfile = Get-DobbexSystemProfile
    $aiAfter    = Invoke-DobbexAiAnalysis -Profile $newProfile

    Set-DobbexProgress -Percent 100 -Status ("AI Auto-Optimize Complete! Score: {0} -> {1}/100" -f $scoreBefore, $aiAfter.HealthScore)
    Write-DobbexLog '====================================================================' 'OK'
    Write-DobbexLog ("AI AUTO-OPTIMIZE FINISHED! Gaming Health Score: {0}/100 -> {1}/100" -f $scoreBefore, $aiAfter.HealthScore) 'OK'
    Write-DobbexLog ("Backup saved to: {0}" -f $Script:ActiveBackup.FilePath) 'SAFE'
    Write-DobbexLog 'Wi-Fi, Defender, Store/Xbox, Windows Update & Anti-Cheats remained 100% intact.' 'SAFE'
    Write-DobbexLog 'Restart your PC to activate all kernel, power, and GPU driver gains!' 'AI'
    Write-DobbexLog '====================================================================' 'OK'

    return [PSCustomObject]@{
        ScoreBefore = $scoreBefore
        ScoreAfter  = $aiAfter.HealthScore
        BackupPath  = $Script:ActiveBackup.FilePath
    }
}

function Invoke-DobbexSystemRepair {
    Write-DobbexLog 'Starting Windows 10 Integrity Repair (DISM + SFC)... This may take 3-8 minutes.' 'STEP'
    Set-DobbexProgress -Percent 15 -Status 'Running DISM /RestoreHealth...'
    $dism = Invoke-DobbexProcess -FilePath 'dism.exe' -Arguments '/Online /Cleanup-Image /RestoreHealth' -TimeoutSeconds 600
    if ($dism.ExitCode -eq 0) {
        Write-DobbexLog 'DISM image health check passed / repaired.' 'OK'
    } else {
        Write-DobbexLog ("DISM finished with exit code {0}." -f $dism.ExitCode) 'WARN'
    }

    Set-DobbexProgress -Percent 60 -Status 'Running sfc /scannow...'
    $sfc = Invoke-DobbexProcess -FilePath 'sfc.exe' -Arguments '/scannow' -TimeoutSeconds 600
    if ($sfc.ExitCode -eq 0) {
        Write-DobbexLog 'SFC system file verification completed cleanly.' 'OK'
    } else {
        Write-DobbexLog ("SFC finished with exit code {0}." -f $sfc.ExitCode) 'WARN'
    }
    Set-DobbexProgress -Percent 100 -Status 'System Integrity Repair finished.'
}

function Get-DobbexStartupAudit {
    Write-DobbexLog 'Auditing Windows Startup Programs...' 'STEP'
    $items = New-Object System.Collections.Generic.List[object]
    $runKeys = @(
        'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run',
        'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Run',
        'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Run'
    )
    foreach ($rk in $runKeys) {
        if (Test-Path -LiteralPath $rk) {
            try {
                $item = Get-Item -LiteralPath $rk -ErrorAction Stop
                foreach ($vn in @($item.GetValueNames())) {
                    if ([string]::IsNullOrWhiteSpace($vn)) { continue }
                    $val = [string]$item.GetValue($vn)
                    $items.Add([PSCustomObject]@{ Scope = $rk.Split(':')[0]; Name = $vn; Command = $val })
                    Write-DobbexLog ("  [Startup/{0}] {1} -> {2}" -f $rk.Split(':')[0], $vn, $val) 'INFO'
                }
            } catch { }
        }
    }
    Write-DobbexLog ("Found {0} registry startup entry(ies)." -f $items.Count) 'AI'
    return @($items)
}

function Test-DobbexGamingPing {
    param([string]$Target = '1.1.1.1', [int]$Count = 8)
    Write-DobbexLog ("Running {0}-packet live ping & jitter test to {1}..." -f $Count, $Target) 'STEP'
    $ping = New-Object System.Net.NetworkInformation.Ping
    $times = New-Object System.Collections.Generic.List[int]
    $lost = 0
    for ($i = 1; $i -le $Count; $i++) {
        Invoke-DobbexUiPump
        try {
            $r = $ping.Send($Target, 1000)
            if ($r.Status -eq [System.Net.NetworkInformation.IPStatus]::Success) {
                $times.Add([int]$r.RoundtripTime)
            } else { $lost++ }
        } catch { $lost++ }
        Start-Sleep -Milliseconds 120
    }
    $ping.Dispose()

    if ($times.Count -gt 0) {
        $min = ($times | Measure-Object -Minimum).Minimum
        $max = ($times | Measure-Object -Maximum).Maximum
        $avg = [int][Math]::Round(($times | Measure-Object -Average).Average)
        $jitter = $max - $min
        $lossPct = [int][Math]::Round(($lost / $Count) * 100)
        Write-DobbexLog ("Ping Results ({0}): Avg={1}ms | Min={2}ms | Max={3}ms | Jitter={4}ms | Loss={5}%" -f $Target, $avg, $min, $max, $jitter, $lossPct) 'OK'
    } else {
        Write-DobbexLog ("All {0} ping packets to {1} timed out (check internet connection)." -f $Count, $Target) 'WARN'
    }
}

function Reset-DobbexWindowsDefaults {
    Write-DobbexLog 'Resetting all DOBBEX HEX tweaks back to safe Windows 10 Factory Defaults...' 'STEP'
    Set-DobbexProgress -Percent 15 -Status 'Restoring Balanced Power Plan & BCD defaults...'

    # Power plan -> Balanced
    Invoke-DobbexProcess -FilePath 'powercfg.exe' -Arguments '/setactive 381b4222-f694-41f0-9685-ff5bb260df2e' -TimeoutSeconds 10 | Out-Null
    Invoke-DobbexProcess -FilePath 'bcdedit.exe' -Arguments '/deletevalue disabledynamictick' -TimeoutSeconds 10 | Out-Null
    Invoke-DobbexProcess -FilePath 'bcdedit.exe' -Arguments '/deletevalue useplatformclock' -TimeoutSeconds 10 | Out-Null

    Set-DobbexProgress -Percent 35 -Status 'Restoring CPU, GPU & Memory defaults...'
    Set-DobbexWin32Priority -Value 2
    Remove-DobbexRegistryValue -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\Power\PowerThrottling' -Name 'PowerThrottlingOff' | Out-Null
    Remove-DobbexRegistryValue -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Kernel' -Name 'GlobalTimerResolutionRequests' | Out-Null
    Remove-DobbexRegistryValue -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Kernel' -Name 'CoalescingTimerDisabled' | Out-Null
    Set-DobbexGameDvrAndMode -Optimize $false
    Set-DobbexMpo -DisableMpo $false
    Set-DobbexGamePriorities -Revert

    Set-DobbexRegistry -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Memory Management' -Name 'LargeSystemCache' -Value 0 -Type DWord | Out-Null
    Set-DobbexRegistry -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Memory Management' -Name 'DisablePagingExecutive' -Value 0 -Type DWord | Out-Null
    Set-DobbexRegistry -Path 'HKLM:\SYSTEM\CurrentControlSet\Control' -Name 'SvcHostSplitThresholdInKB' -Value 3670016 -Type DWord | Out-Null
    try { Enable-MMAgent -MemoryCompression -ErrorAction SilentlyContinue } catch { }

    Set-DobbexProgress -Percent 60 -Status 'Restoring Network, Visuals & Hosts defaults...'
    Set-DobbexRegistry -Path 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile' -Name 'NetworkThrottlingIndex' -Value 10 -Type DWord | Out-Null
    Set-DobbexRegistry -Path 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile' -Name 'SystemResponsiveness' -Value 20 -Type DWord | Out-Null
    Set-DobbexRegistry -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize' -Name 'EnableTransparency' -Value 1 -Type DWord | Out-Null
    Set-DobbexRegistry -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\VisualEffects' -Name 'VisualFXSetting' -Value 0 -Type DWord | Out-Null
    Set-DobbexRegistry -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\BackgroundAccessApplications' -Name 'GlobalUserDisabled' -Value 0 -Type DWord | Out-Null
    Remove-DobbexTelemetryHosts | Out-Null
    Set-DobbexDnsProvider -Provider AutoDHCP

    Set-DobbexProgress -Percent 85 -Status 'Restoring Windows 10 Services defaults...'
    Restore-DobbexDefaultServices
    Repair-DobbexNetworkStack
    $Script:ActiveBackup = $null

    Set-DobbexProgress -Percent 100 -Status 'Factory Defaults Restored!'
    Write-DobbexLog 'All DOBBEX HEX optimizations have been reset to Windows 10 defaults. Please restart.' 'OK'
}

# ==============================================================================
# SECTION 6: DARK NEON CYBER-HEX WPF DESKTOP GUI
# ==============================================================================

function Start-DobbexWpfGui {
    # Verify STA apartment state & WPF assemblies before building GUI
    if ([System.Threading.Thread]::CurrentThread.ApartmentState -ne [System.Threading.ApartmentState]::STA) {
        Write-DobbexLog 'PowerShell thread is not STA; switching cleanly to Console TUI.' 'WARN'
        return $false
    }

    try {
        Add-Type -AssemblyName PresentationFramework -ErrorAction Stop
        Add-Type -AssemblyName PresentationCore -ErrorAction Stop
        Add-Type -AssemblyName WindowsBase -ErrorAction Stop
    } catch {
        Write-DobbexLog ("WPF assemblies unavailable ({0}); switching to Console TUI." -f $_.Exception.Message) 'WARN'
        return $false
    }

    [string]$xaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="DOBBEX HEX - Windows 10 Ultimate Gaming Optimizer"
        Width="1140" Height="740"
        WindowStartupLocation="CenterScreen"
        WindowStyle="None"
        AllowsTransparency="True"
        Background="Transparent"
        ResizeMode="CanMinimize"
        FontFamily="Segoe UI">

    <Window.Resources>
        <SolidColorBrush x:Key="BgDark" Color="#0B0E14"/>
        <SolidColorBrush x:Key="BgPanel" Color="#0F141F"/>
        <SolidColorBrush x:Key="BgCard" Color="#141B29"/>
        <SolidColorBrush x:Key="BgCardHover" Color="#1C263B"/>
        <SolidColorBrush x:Key="BorderSubtle" Color="#243047"/>
        <SolidColorBrush x:Key="NeonCyan" Color="#00F0FF"/>
        <SolidColorBrush x:Key="NeonPurple" Color="#9D4EDD"/>
        <SolidColorBrush x:Key="NeonGreen" Color="#00FF9D"/>
        <SolidColorBrush x:Key="NeonAmber" Color="#FFB020"/>
        <SolidColorBrush x:Key="NeonRed" Color="#FF3B5C"/>
        <SolidColorBrush x:Key="TextPrimary" Color="#F1F5F9"/>
        <SolidColorBrush x:Key="TextSecondary" Color="#94A3B8"/>
        <SolidColorBrush x:Key="TextMuted" Color="#64748B"/>

        <LinearGradientBrush x:Key="CyanPurpleGrad" StartPoint="0,0" EndPoint="1,0">
            <GradientStop Color="#00F0FF" Offset="0"/>
            <GradientStop Color="#8A2BE2" Offset="1"/>
        </LinearGradientBrush>

        <Style x:Key="NavButtonStyle" TargetType="Button">
            <Setter Property="Background" Value="Transparent"/>
            <Setter Property="Foreground" Value="#94A3B8"/>
            <Setter Property="BorderThickness" Value="3,0,0,0"/>
            <Setter Property="BorderBrush" Value="Transparent"/>
            <Setter Property="Height" Value="42"/>
            <Setter Property="HorizontalContentAlignment" Value="Left"/>
            <Setter Property="Padding" Value="16,0,12,0"/>
            <Setter Property="FontSize" Value="13"/>
            <Setter Property="FontWeight" Value="SemiBold"/>
            <Setter Property="Cursor" Value="Hand"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="Button">
                        <Border x:Name="Bd" Background="{TemplateBinding Background}"
                                BorderBrush="{TemplateBinding BorderBrush}"
                                BorderThickness="{TemplateBinding BorderThickness}"
                                CornerRadius="0,8,8,0" Margin="0,2,10,2" Padding="{TemplateBinding Padding}">
                            <ContentPresenter VerticalAlignment="Center" HorizontalAlignment="Left"/>
                        </Border>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsMouseOver" Value="True">
                                <Setter TargetName="Bd" Property="Background" Value="#172033"/>
                                <Setter Property="Foreground" Value="#F1F5F9"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>

        <Style x:Key="PrimaryBtn" TargetType="Button">
            <Setter Property="Background" Value="{StaticResource CyanPurpleGrad}"/>
            <Setter Property="Foreground" Value="#070A10"/>
            <Setter Property="FontSize" Value="13"/>
            <Setter Property="FontWeight" Value="Bold"/>
            <Setter Property="Padding" Value="18,10"/>
            <Setter Property="Cursor" Value="Hand"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="Button">
                        <Border x:Name="Bd" Background="{TemplateBinding Background}" CornerRadius="8" Padding="{TemplateBinding Padding}">
                            <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
                        </Border>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsMouseOver" Value="True">
                                <Setter TargetName="Bd" Property="Opacity" Value="0.88"/>
                            </Trigger>
                            <Trigger Property="IsEnabled" Value="False">
                                <Setter TargetName="Bd" Property="Opacity" Value="0.45"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>

        <Style x:Key="ActionBtn" TargetType="Button">
            <Setter Property="Background" Value="#182235"/>
            <Setter Property="Foreground" Value="#E2E8F0"/>
            <Setter Property="BorderBrush" Value="#2D3E5E"/>
            <Setter Property="BorderThickness" Value="1"/>
            <Setter Property="FontSize" Value="12.5"/>
            <Setter Property="FontWeight" Value="SemiBold"/>
            <Setter Property="Padding" Value="14,9"/>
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
                                <Setter TargetName="Bd" Property="Background" Value="#22314D"/>
                                <Setter TargetName="Bd" Property="BorderBrush" Value="#00F0FF"/>
                                <Setter Property="Foreground" Value="#00F0FF"/>
                            </Trigger>
                            <Trigger Property="IsEnabled" Value="False">
                                <Setter TargetName="Bd" Property="Opacity" Value="0.45"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>

        <Style x:Key="SafeBtn" TargetType="Button" BasedOn="{StaticResource ActionBtn}">
            <Setter Property="Background" Value="#0F2922"/>
            <Setter Property="BorderBrush" Value="#00C47B"/>
            <Setter Property="Foreground" Value="#00FF9D"/>
        </Style>

        <Style x:Key="DangerBtn" TargetType="Button" BasedOn="{StaticResource ActionBtn}">
            <Setter Property="Background" Value="#2B141D"/>
            <Setter Property="BorderBrush" Value="#B91C4A"/>
            <Setter Property="Foreground" Value="#FF6B86"/>
        </Style>

        <Style x:Key="ChromeBtn" TargetType="Button">
            <Setter Property="Background" Value="Transparent"/>
            <Setter Property="Foreground" Value="#94A3B8"/>
            <Setter Property="Width" Value="34"/>
            <Setter Property="Height" Value="28"/>
            <Setter Property="FontWeight" Value="Bold"/>
            <Setter Property="Cursor" Value="Hand"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="Button">
                        <Border x:Name="Bd" Background="{TemplateBinding Background}" CornerRadius="6">
                            <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
                        </Border>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsMouseOver" Value="True">
                                <Setter TargetName="Bd" Property="Background" Value="#243047"/>
                                <Setter Property="Foreground" Value="#FFFFFF"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>

        <Style x:Key="CardBorder" TargetType="Border">
            <Setter Property="Background" Value="{StaticResource BgCard}"/>
            <Setter Property="BorderBrush" Value="{StaticResource BorderSubtle}"/>
            <Setter Property="BorderThickness" Value="1"/>
            <Setter Property="CornerRadius" Value="10"/>
            <Setter Property="Padding" Value="16"/>
        </Style>

        <Style TargetType="CheckBox">
            <Setter Property="Foreground" Value="#CBD5E1"/>
            <Setter Property="FontSize" Value="12"/>
            <Setter Property="VerticalContentAlignment" Value="Center"/>
        </Style>
    </Window.Resources>

    <Border Background="{StaticResource BgDark}" BorderBrush="#26344E" BorderThickness="1.2" CornerRadius="14">
        <Grid>
            <Grid.RowDefinitions>
                <RowDefinition Height="3"/>
                <RowDefinition Height="58"/>
                <RowDefinition Height="*"/>
                <RowDefinition Height="154"/>
            </Grid.RowDefinitions>

            <!-- Top Neon Accent Strip -->
            <Border Grid.Row="0" Background="{StaticResource CyanPurpleGrad}" CornerRadius="14,14,0,0"/>

            <!-- Custom Frameless Header Bar -->
            <Border x:Name="TitleBar" Grid.Row="1" Background="{StaticResource BgPanel}" BorderBrush="#1D273B" BorderThickness="0,0,0,1" Padding="16,0">
                <Grid>
                    <Grid.ColumnDefinitions>
                        <ColumnDefinition Width="Auto"/>
                        <ColumnDefinition Width="*"/>
                        <ColumnDefinition Width="Auto"/>
                    </Grid.ColumnDefinitions>

                    <!-- Hex Vector Brand Logo -->
                    <StackPanel Grid.Column="0" Orientation="Horizontal" VerticalAlignment="Center">
                        <Grid Width="34" Height="34" Margin="0,0,10,0">
                            <Polygon Points="17,1 32,9 32,25 17,33 2,25 2,9" Stroke="{StaticResource CyanPurpleGrad}" StrokeThickness="2.2" Fill="#121A2B"/>
                            <TextBlock Text="HX" Foreground="#00F0FF" FontWeight="ExtraBold" FontSize="11" HorizontalAlignment="Center" VerticalAlignment="Center"/>
                        </Grid>
                        <StackPanel VerticalAlignment="Center">
                            <StackPanel Orientation="Horizontal">
                                <TextBlock Text="DOBBEX HEX" Foreground="#FFFFFF" FontSize="17" FontWeight="ExtraBold"/>
                                <TextBlock Text="  WIN10 ULTIMATE" Foreground="#00F0FF" FontSize="12" FontWeight="Bold" VerticalAlignment="Center"/>
                            </StackPanel>
                            <TextBlock Text="dobbexhex.com  |  AI-Powered Safe Gaming Optimizer v2.0" Foreground="#64748B" FontSize="10.5"/>
                        </StackPanel>
                    </StackPanel>

                    <!-- Live Status Badges -->
                    <StackPanel Grid.Column="1" Orientation="Horizontal" HorizontalAlignment="Right" VerticalAlignment="Center" Margin="0,0,16,0">
                        <Border Background="#0D2A22" BorderBrush="#00C47B" BorderThickness="1" CornerRadius="12" Padding="10,3" Margin="0,0,8,0">
                            <TextBlock Text="WI-FI PROTECTED" Foreground="#00FF9D" FontSize="10.5" FontWeight="Bold"/>
                        </Border>
                        <Border Background="#1B1330" BorderBrush="#8A2BE2" BorderThickness="1" CornerRadius="12" Padding="10,3" Margin="0,0,8,0">
                            <TextBlock x:Name="HdrOsBadge" Text="WIN10" Foreground="#D8B4FE" FontSize="10.5" FontWeight="Bold"/>
                        </Border>
                        <Border Background="#0E2433" BorderBrush="#00F0FF" BorderThickness="1" CornerRadius="12" Padding="10,3">
                            <TextBlock x:Name="HdrProfileBadge" Text="SCANNING..." Foreground="#00F0FF" FontSize="10.5" FontWeight="Bold"/>
                        </Border>
                    </StackPanel>

                    <!-- Window Controls -->
                    <StackPanel Grid.Column="2" Orientation="Horizontal" VerticalAlignment="Center">
                        <Button x:Name="BtnMinimize" Content="_" Style="{StaticResource ChromeBtn}" Margin="0,0,4,0"/>
                        <Button x:Name="BtnClose" Content="X" Style="{StaticResource ChromeBtn}"/>
                    </StackPanel>
                </Grid>
            </Border>

            <!-- Main Workspace: Sidebar + Pages -->
            <Grid Grid.Row="2">
                <Grid.ColumnDefinitions>
                    <ColumnDefinition Width="216"/>
                    <ColumnDefinition Width="*"/>
                </Grid.ColumnDefinitions>

                <!-- Left Navigation Sidebar -->
                <Border Grid.Column="0" Background="{StaticResource BgPanel}" BorderBrush="#1D273B" BorderThickness="0,0,1,0" Padding="0,12,0,12">
                    <Grid>
                        <Grid.RowDefinitions>
                            <RowDefinition Height="*"/>
                            <RowDefinition Height="Auto"/>
                        </Grid.RowDefinitions>

                        <StackPanel Grid.Row="0">
                            <TextBlock Text="CONTROL MODULES" Foreground="#475569" FontSize="10" FontWeight="Bold" Margin="18,0,0,8"/>
                            <Button x:Name="Nav_Dashboard" Content="AI Dashboard" Style="{StaticResource NavButtonStyle}"/>
                            <Button x:Name="Nav_Cpu" Content="CPU &amp; Power" Style="{StaticResource NavButtonStyle}"/>
                            <Button x:Name="Nav_Gpu" Content="GPU &amp; FPS" Style="{StaticResource NavButtonStyle}"/>
                            <Button x:Name="Nav_Ram" Content="RAM &amp; Storage" Style="{StaticResource NavButtonStyle}"/>
                            <Button x:Name="Nav_Net" Content="Network &amp; Ping" Style="{StaticResource NavButtonStyle}"/>
                            <Button x:Name="Nav_Debloat" Content="Debloat &amp; Input" Style="{StaticResource NavButtonStyle}"/>
                            <Button x:Name="Nav_Services" Content="Services Manager" Style="{StaticResource NavButtonStyle}"/>
                            <Button x:Name="Nav_Repair" Content="Repair &amp; Backup" Style="{StaticResource NavButtonStyle}"/>
                        </StackPanel>

                        <StackPanel Grid.Row="1" Margin="12,8,12,0">
                            <Button x:Name="SideBtn_Rescan" Content="Re-Scan Hardware" Style="{StaticResource ActionBtn}" Margin="0,0,0,6"/>
                            <Button x:Name="SideBtn_Restore" Content="Undo Last Backup" Style="{StaticResource DangerBtn}"/>
                        </StackPanel>
                    </Grid>
                </Border>

                <!-- Right Content Views -->
                <Grid Grid.Column="1" Margin="16,12,16,8">

                    <!-- PAGE 1: AI DASHBOARD -->
                    <ScrollViewer x:Name="Page_Dashboard" VerticalScrollBarVisibility="Auto" Visibility="Visible">
                        <StackPanel Margin="0,0,6,8">
                            <!-- Hero AI Banner -->
                            <Border Style="{StaticResource CardBorder}" BorderBrush="#00F0FF" Margin="0,0,0,12">
                                <Grid>
                                    <Grid.ColumnDefinitions>
                                        <ColumnDefinition Width="*"/>
                                        <ColumnDefinition Width="Auto"/>
                                    </Grid.ColumnDefinitions>

                                    <StackPanel Grid.Column="0" Margin="0,0,16,0">
                                        <TextBlock Text="DOBBEX HEX AI HARDWARE ENGINE" Foreground="#00F0FF" FontSize="11" FontWeight="Bold"/>
                                        <TextBlock x:Name="Dash_AiTitle" Text="Analyzing System..." Foreground="#FFFFFF" FontSize="19" FontWeight="ExtraBold" Margin="0,3,0,4"/>
                                        <TextBlock x:Name="Dash_AiSubtitle" Text="Inspecting CPU generation, GPU architecture, RAM tier, storage type, and network..." Foreground="#94A3B8" FontSize="12" TextWrapping="Wrap"/>

                                        <Grid Margin="0,12,0,0">
                                            <Grid.ColumnDefinitions>
                                                <ColumnDefinition Width="Auto"/>
                                                <ColumnDefinition Width="*"/>
                                                <ColumnDefinition Width="Auto"/>
                                            </Grid.ColumnDefinitions>
                                            <TextBlock Grid.Column="0" Text="GAMING READINESS SCORE:" Foreground="#CBD5E1" FontSize="11.5" FontWeight="Bold" VerticalAlignment="Center" Margin="0,0,10,0"/>
                                            <ProgressBar x:Name="Dash_ScoreBar" Grid.Column="1" Height="10" Minimum="0" Maximum="100" Value="0" Background="#1E293B" Foreground="#00F0FF" BorderThickness="0" VerticalAlignment="Center"/>
                                            <TextBlock x:Name="Dash_ScoreText" Grid.Column="2" Text="-- / 100" Foreground="#00FF9D" FontSize="13" FontWeight="ExtraBold" Margin="10,0,0,0" VerticalAlignment="Center"/>
                                        </Grid>
                                    </StackPanel>

                                    <StackPanel Grid.Column="1" VerticalAlignment="Center">
                                        <Button x:Name="Btn_RunAiOptimize" Content="RUN 1-CLICK AI OPTIMIZE" Style="{StaticResource PrimaryBtn}" Height="46" Width="225"/>
                                        <CheckBox x:Name="Chk_SkipRestorePoint" Content="Skip Restore Point (Faster)" Margin="2,8,0,0"/>
                                    </StackPanel>
                                </Grid>
                            </Border>

                            <!-- 4 Live Hardware Cards -->
                            <UniformGrid Columns="2" Margin="0,0,0,12">
                                <Border Style="{StaticResource CardBorder}" Margin="0,0,6,6">
                                    <StackPanel>
                                        <TextBlock Text="PROCESSOR (CPU)" Foreground="#00F0FF" FontSize="10.5" FontWeight="Bold"/>
                                        <TextBlock x:Name="Card_CpuName" Text="Detecting..." Foreground="#FFFFFF" FontSize="13.5" FontWeight="Bold" TextTrimming="CharacterEllipsis" Margin="0,4,0,2"/>
                                        <TextBlock x:Name="Card_CpuMeta" Text="..." Foreground="#94A3B8" FontSize="11.5" TextWrapping="Wrap"/>
                                    </StackPanel>
                                </Border>
                                <Border Style="{StaticResource CardBorder}" Margin="6,0,0,6">
                                    <StackPanel>
                                        <TextBlock Text="GRAPHICS (GPU)" Foreground="#9D4EDD" FontSize="10.5" FontWeight="Bold"/>
                                        <TextBlock x:Name="Card_GpuName" Text="Detecting..." Foreground="#FFFFFF" FontSize="13.5" FontWeight="Bold" TextTrimming="CharacterEllipsis" Margin="0,4,0,2"/>
                                        <TextBlock x:Name="Card_GpuMeta" Text="..." Foreground="#94A3B8" FontSize="11.5" TextWrapping="Wrap"/>
                                    </StackPanel>
                                </Border>
                                <Border Style="{StaticResource CardBorder}" Margin="0,6,6,0">
                                    <StackPanel>
                                        <TextBlock Text="MEMORY &amp; STORAGE" Foreground="#00FF9D" FontSize="10.5" FontWeight="Bold"/>
                                        <TextBlock x:Name="Card_RamName" Text="Detecting..." Foreground="#FFFFFF" FontSize="13.5" FontWeight="Bold" TextTrimming="CharacterEllipsis" Margin="0,4,0,2"/>
                                        <TextBlock x:Name="Card_DiskMeta" Text="..." Foreground="#94A3B8" FontSize="11.5" TextWrapping="Wrap"/>
                                    </StackPanel>
                                </Border>
                                <Border Style="{StaticResource CardBorder}" Margin="6,6,0,0">
                                    <StackPanel>
                                        <TextBlock Text="NETWORK &amp; SYSTEM" Foreground="#FFB020" FontSize="10.5" FontWeight="Bold"/>
                                        <TextBlock x:Name="Card_NetName" Text="Detecting..." Foreground="#FFFFFF" FontSize="13.5" FontWeight="Bold" TextTrimming="CharacterEllipsis" Margin="0,4,0,2"/>
                                        <TextBlock x:Name="Card_OsMeta" Text="..." Foreground="#94A3B8" FontSize="11.5" TextWrapping="Wrap"/>
                                    </StackPanel>
                                </Border>
                            </UniformGrid>

                            <!-- Explainable AI Plan Report -->
                            <Border Style="{StaticResource CardBorder}">
                                <StackPanel>
                                    <TextBlock Text="AI DIAGNOSIS &amp; TAILORED OPTIMIZATION PLAN" Foreground="#00F0FF" FontSize="11.5" FontWeight="Bold" Margin="0,0,0,8"/>
                                    <TextBox x:Name="Dash_AiReportBox" IsReadOnly="True" AcceptsReturn="True" TextWrapping="Wrap"
                                             Background="#0B0F17" Foreground="#CBD5E1" BorderBrush="#1E293B" BorderThickness="1"
                                             FontFamily="Consolas" FontSize="11.5" Padding="10" Height="165"
                                             VerticalScrollBarVisibility="Auto"/>
                                </StackPanel>
                            </Border>
                        </StackPanel>
                    </ScrollViewer>

                    <!-- PAGE 2: CPU & POWER -->
                    <ScrollViewer x:Name="Page_Cpu" VerticalScrollBarVisibility="Auto" Visibility="Collapsed">
                        <StackPanel Margin="0,0,6,8">
                            <TextBlock Text="CPU, POWER PLAN &amp; GAME PRIORITY ENGINE" Foreground="#FFFFFF" FontSize="17" FontWeight="Bold" Margin="0,0,0,10"/>

                            <Border Style="{StaticResource CardBorder}" Margin="0,0,0,10">
                                <StackPanel>
                                    <TextBlock Text="HARDWARE-AWARE CPU &amp; POWER OPTIMIZER" Foreground="#00F0FF" FontSize="11" FontWeight="Bold" Margin="0,0,0,6"/>
                                    <TextBlock x:Name="Cpu_DetailBanner" Text="Supports all Intel Core i3/i5/i7/i9/Ultra (1st-14th+ Gen) &amp; AMD Ryzen/X3D/FX/Athlon processors." Foreground="#94A3B8" FontSize="12" TextWrapping="Wrap" Margin="0,0,0,12"/>
                                    <WrapPanel>
                                        <Button x:Name="Btn_CpuFullOpt" Content="Run Full AI CPU &amp; Power Optimize" Style="{StaticResource PrimaryBtn}" Margin="0,0,8,8"/>
                                        <Button x:Name="Btn_PowerPlanOnly" Content="Activate DOBBEX Ultimate Power Plan" Style="{StaticResource ActionBtn}" Margin="0,0,8,8"/>
                                    </WrapPanel>
                                </StackPanel>
                            </Border>

                            <Border Style="{StaticResource CardBorder}" Margin="0,0,0,10">
                                <StackPanel>
                                    <TextBlock Text="WIN32 PRIORITY SEPARATION (SCHEDULER LATENCY)" Foreground="#9D4EDD" FontSize="11" FontWeight="Bold" Margin="0,0,0,6"/>
                                    <TextBlock Text="Controls foreground game CPU quantum slicing for lower input lag and smoother 1% low FPS." Foreground="#94A3B8" FontSize="12" Margin="0,0,0,10"/>
                                    <WrapPanel>
                                        <Button x:Name="Btn_Prio38" Content="38 / 0x26 (Recommended Gaming)" Style="{StaticResource SafeBtn}" Margin="0,0,8,8"/>
                                        <Button x:Name="Btn_Prio42" Content="42 / 0x2A (Competitive Fixed)" Style="{StaticResource ActionBtn}" Margin="0,0,8,8"/>
                                        <Button x:Name="Btn_Prio26" Content="26 / 0x1A (Balanced)" Style="{StaticResource ActionBtn}" Margin="0,0,8,8"/>
                                        <Button x:Name="Btn_Prio2" Content="2 (Windows Default)" Style="{StaticResource DangerBtn}" Margin="0,0,8,8"/>
                                    </WrapPanel>
                                </StackPanel>
                            </Border>

                            <Border Style="{StaticResource CardBorder}">
                                <StackPanel>
                                    <TextBlock Text="GAME PROCESS PRIORITY BOOSTER (SAFE HIGH PRIORITY)" Foreground="#00FF9D" FontSize="11" FontWeight="Bold" Margin="0,0,0,6"/>
                                    <TextBlock Text="Boosts Valorant, Fortnite, CS2, Apex, Warzone, GTA V, FiveM, Minecraft, Roblox, PUBG, Overwatch 2, LoL, Rocket League, R6, Dota 2." Foreground="#94A3B8" FontSize="12" TextWrapping="Wrap" Margin="0,0,0,10"/>
                                    <WrapPanel Margin="0,0,0,10">
                                        <Button x:Name="Btn_BoostTopGames" Content="Boost Top 15 Competitive Games" Style="{StaticResource SafeBtn}" Margin="0,0,8,8"/>
                                        <Button x:Name="Btn_RevertTopGames" Content="Revert Game Priorities" Style="{StaticResource DangerBtn}" Margin="0,0,8,8"/>
                                    </WrapPanel>
                                    <StackPanel Orientation="Horizontal">
                                        <TextBox x:Name="Txt_CustomGameExe" Width="260" Height="34" Background="#0B0F17" Foreground="#FFFFFF" BorderBrush="#2D3E5E" Padding="8,6" FontFamily="Consolas" Text="MyGame.exe" Margin="0,0,8,0"/>
                                        <Button x:Name="Btn_BoostCustomGame" Content="Boost Custom .EXE" Style="{StaticResource ActionBtn}"/>
                                    </StackPanel>
                                </StackPanel>
                            </Border>
                        </StackPanel>
                    </ScrollViewer>

                    <!-- PAGE 3: GPU & FPS -->
                    <ScrollViewer x:Name="Page_Gpu" VerticalScrollBarVisibility="Auto" Visibility="Collapsed">
                        <StackPanel Margin="0,0,6,8">
                            <TextBlock Text="GPU, DIRECTX &amp; FPS ENGINE" Foreground="#FFFFFF" FontSize="17" FontWeight="Bold" Margin="0,0,0,10"/>

                            <Border Style="{StaticResource CardBorder}" Margin="0,0,0,10">
                                <StackPanel>
                                    <TextBlock Text="AUTO-DETECTED GRAPHICS ADAPTER(S)" Foreground="#9D4EDD" FontSize="11" FontWeight="Bold" Margin="0,0,0,6"/>
                                    <TextBlock x:Name="Gpu_DetailBanner" Text="Dynamic PnP class detection enabled for NVIDIA, AMD Radeon, Intel UHD/Iris/Arc, and Hybrid Dual-GPU laptops." Foreground="#94A3B8" FontSize="12" TextWrapping="Wrap" Margin="0,0,0,12"/>
                                    <WrapPanel>
                                        <Button x:Name="Btn_GpuFullOpt" Content="Run Full AI GPU &amp; DirectX Optimize" Style="{StaticResource PrimaryBtn}" Margin="0,0,8,8"/>
                                        <Button x:Name="Btn_GpuMsiMode" Content="Enable PCIe GPU MSI Interrupt Mode" Style="{StaticResource SafeBtn}" Margin="0,0,8,8"/>
                                        <Button x:Name="Btn_ClearShaders" Content="Clean GPU &amp; DirectX Shader Cache" Style="{StaticResource ActionBtn}" Margin="0,0,8,8"/>
                                    </WrapPanel>
                                </StackPanel>
                            </Border>

                            <Border Style="{StaticResource CardBorder}" Margin="0,0,0,10">
                                <StackPanel>
                                    <TextBlock Text="WINDOWS 10 GAMING PIPELINE CONTROLS" Foreground="#00F0FF" FontSize="11" FontWeight="Bold" Margin="0,0,0,10"/>
                                    <WrapPanel>
                                        <Button x:Name="Btn_DvrOff" Content="Game Mode ON + Game DVR OFF" Style="{StaticResource SafeBtn}" Margin="0,0,8,8"/>
                                        <Button x:Name="Btn_DvrOn" Content="Restore Game DVR Default" Style="{StaticResource ActionBtn}" Margin="0,0,8,8"/>
                                        <Button x:Name="Btn_HagsOn" Content="Enable HAGS (Reboot)" Style="{StaticResource ActionBtn}" Margin="0,0,8,8"/>
                                        <Button x:Name="Btn_HagsOff" Content="Disable HAGS (Reboot)" Style="{StaticResource ActionBtn}" Margin="0,0,8,8"/>
                                        <Button x:Name="Btn_MpoOff" Content="Disable MPO (Fix DX11/12 Stutter)" Style="{StaticResource ActionBtn}" Margin="0,0,8,8"/>
                                        <Button x:Name="Btn_MpoOn" Content="Restore MPO Default" Style="{StaticResource ActionBtn}" Margin="0,0,8,8"/>
                                    </WrapPanel>
                                </StackPanel>
                            </Border>

                            <Border Style="{StaticResource CardBorder}">
                                <StackPanel>
                                    <TextBlock Text="ADVANCED COMPETITIVE GPU OPTION (DESKTOP ONLY)" Foreground="#FFB020" FontSize="11" FontWeight="Bold" Margin="0,0,0,6"/>
                                    <TextBlock Text="Locks NVIDIA GPU Dynamic P-State to max clocks on desktops (slightly higher idle watts, zero clock ramp delay). Skipped on laptops automatically." Foreground="#94A3B8" FontSize="12" TextWrapping="Wrap" Margin="0,0,0,10"/>
                                    <Button x:Name="Btn_NvidiaPState" Content="Apply NVIDIA Competitive P-State Lock (Desktop)" Style="{StaticResource ActionBtn}" HorizontalAlignment="Left"/>
                                </StackPanel>
                            </Border>
                        </StackPanel>
                    </ScrollViewer>

                    <!-- PAGE 4: RAM & STORAGE -->
                    <ScrollViewer x:Name="Page_Ram" VerticalScrollBarVisibility="Auto" Visibility="Collapsed">
                        <StackPanel Margin="0,0,6,8">
                            <TextBlock Text="RAM, MEMORY &amp; STORAGE ENGINE" Foreground="#FFFFFF" FontSize="17" FontWeight="Bold" Margin="0,0,0,10"/>

                            <Border Style="{StaticResource CardBorder}" Margin="0,0,0,10">
                                <StackPanel>
                                    <TextBlock Text="TIER-AWARE RAM &amp; STORAGE TUNING" Foreground="#00FF9D" FontSize="11" FontWeight="Bold" Margin="0,0,0,6"/>
                                    <TextBlock x:Name="Ram_DetailBanner" Text="Auto-calibrates SvcHostSplitThresholdInKB to exact RAM, smartly toggles Memory Compression by RAM tier, and adapts SysMain to SSD vs HDD." Foreground="#94A3B8" FontSize="12" TextWrapping="Wrap" Margin="0,0,0,12"/>
                                    <WrapPanel>
                                        <Button x:Name="Btn_RamFullOpt" Content="Run AI RAM &amp; Storage Optimize" Style="{StaticResource PrimaryBtn}" Margin="0,0,8,8"/>
                                        <Button x:Name="Btn_RamLivePurge" Content="Instant Live RAM Purge (Free Standby RAM)" Style="{StaticResource SafeBtn}" Margin="0,0,8,8"/>
                                    </WrapPanel>
                                </StackPanel>
                            </Border>

                            <Border Style="{StaticResource CardBorder}">
                                <StackPanel>
                                    <TextBlock Text="DEEP JUNK, TEMP &amp; CACHE CLEANER" Foreground="#00F0FF" FontSize="11" FontWeight="Bold" Margin="0,0,0,6"/>
                                    <TextBlock Text="Reclaims disk space from Temp folders, Crash Dumps, Delivery Optimization, and GPU Shader Caches." Foreground="#94A3B8" FontSize="12" TextWrapping="Wrap" Margin="0,0,0,10"/>
                                    <WrapPanel>
                                        <Button x:Name="Btn_CleanTemp" Content="Clean Temp, Crash Dumps &amp; Shaders" Style="{StaticResource ActionBtn}" Margin="0,0,8,8"/>
                                        <Button x:Name="Btn_CleanTempWU" Content="Deep Clean (+ Windows Update Cache)" Style="{StaticResource ActionBtn}" Margin="0,0,8,8"/>
                                    </WrapPanel>
                                </StackPanel>
                            </Border>
                        </StackPanel>
                    </ScrollViewer>

                    <!-- PAGE 5: NETWORK & PING -->
                    <ScrollViewer x:Name="Page_Net" VerticalScrollBarVisibility="Auto" Visibility="Collapsed">
                        <StackPanel Margin="0,0,6,8">
                            <TextBlock Text="NETWORK &amp; LOW-PING ENGINE (WI-FI PROTECTED)" Foreground="#FFFFFF" FontSize="17" FontWeight="Bold" Margin="0,0,0,10"/>

                            <Border Background="#0C241E" BorderBrush="#00C47B" BorderThickness="1" CornerRadius="8" Padding="12" Margin="0,0,0,10">
                                <TextBlock Text="WI-FI SHIELD ACTIVE: DOBBEX HEX NEVER disables Wi-Fi or breaks link speed/RSS. Only latency-causing power sleep and Nagle delays are removed." Foreground="#00FF9D" FontSize="12" FontWeight="SemiBold" TextWrapping="Wrap"/>
                            </Border>

                            <Border Style="{StaticResource CardBorder}" Margin="0,0,0,10">
                                <StackPanel>
                                    <TextBlock Text="GAMING TCP/IP, NAGLE &amp; NIC OPTIMIZER" Foreground="#00F0FF" FontSize="11" FontWeight="Bold" Margin="0,0,0,10"/>
                                    <WrapPanel>
                                        <Button x:Name="Btn_NetFullOpt" Content="Run Low-Ping Network Optimizer" Style="{StaticResource PrimaryBtn}" Margin="0,0,8,8"/>
                                        <Button x:Name="Btn_PingTest" Content="Live Ping &amp; Jitter Test" Style="{StaticResource ActionBtn}" Margin="0,0,8,8"/>
                                        <Button x:Name="Btn_NetRepair" Content="Repair Network &amp; Wi-Fi Stack" Style="{StaticResource SafeBtn}" Margin="0,0,8,8"/>
                                    </WrapPanel>
                                </StackPanel>
                            </Border>

                            <Border Style="{StaticResource CardBorder}">
                                <StackPanel>
                                    <TextBlock Text="GAMING DNS BENCHMARK &amp; 1-CLICK SWITCHER" Foreground="#9D4EDD" FontSize="11" FontWeight="Bold" Margin="0,0,0,6"/>
                                    <TextBlock x:Name="Net_DnsBenchResult" Text="Click Benchmark DNS to test which gaming DNS gives the lowest ping from your ISP." Foreground="#94A3B8" FontSize="12" TextWrapping="Wrap" Margin="0,0,0,10"/>
                                    <WrapPanel>
                                        <Button x:Name="Btn_DnsBench" Content="Benchmark Fastest DNS" Style="{StaticResource SafeBtn}" Margin="0,0,8,8"/>
                                        <Button x:Name="Btn_DnsCF" Content="Cloudflare (1.1.1.1)" Style="{StaticResource ActionBtn}" Margin="0,0,8,8"/>
                                        <Button x:Name="Btn_DnsGoogle" Content="Google (8.8.8.8)" Style="{StaticResource ActionBtn}" Margin="0,0,8,8"/>
                                        <Button x:Name="Btn_DnsQuad9" Content="Quad9 (9.9.9.9)" Style="{StaticResource ActionBtn}" Margin="0,0,8,8"/>
                                        <Button x:Name="Btn_DnsOpen" Content="OpenDNS" Style="{StaticResource ActionBtn}" Margin="0,0,8,8"/>
                                        <Button x:Name="Btn_DnsAuto" Content="Reset Auto (DHCP)" Style="{StaticResource DangerBtn}" Margin="0,0,8,8"/>
                                    </WrapPanel>
                                </StackPanel>
                            </Border>
                        </StackPanel>
                    </ScrollViewer>

                    <!-- PAGE 6: DEBLOAT & INPUT -->
                    <ScrollViewer x:Name="Page_Debloat" VerticalScrollBarVisibility="Auto" Visibility="Collapsed">
                        <StackPanel Margin="0,0,6,8">
                            <TextBlock Text="DEBLOAT, PRIVACY &amp; INPUT LATENCY ENGINE" Foreground="#FFFFFF" FontSize="17" FontWeight="Bold" Margin="0,0,0,10"/>

                            <Border Style="{StaticResource CardBorder}" Margin="0,0,0,10">
                                <StackPanel>
                                    <TextBlock Text="SAFE WINDOWS 10 DEBLOATER &amp; TELEMETRY SHIELD" Foreground="#00F0FF" FontSize="11" FontWeight="Bold" Margin="0,0,0,6"/>
                                    <TextBlock Text="Removes preinstalled bloat apps, ads, and telemetry while preserving Microsoft Store, Xbox Gaming Services, Audio/GPU Control Panels, Calculator &amp; Photos." Foreground="#94A3B8" FontSize="12" TextWrapping="Wrap" Margin="0,0,0,10"/>
                                    <WrapPanel>
                                        <Button x:Name="Btn_SafeDebloat" Content="Remove Safe Bloatware Apps" Style="{StaticResource PrimaryBtn}" Margin="0,0,8,8"/>
                                        <Button x:Name="Btn_TelemetryOff" Content="Disable Telemetry, Ads &amp; Edge BG" Style="{StaticResource ActionBtn}" Margin="0,0,8,8"/>
                                        <Button x:Name="Btn_HostsAdd" Content="Enable Telemetry Hosts Shield" Style="{StaticResource ActionBtn}" Margin="0,0,8,8"/>
                                        <Button x:Name="Btn_HostsRem" Content="Remove Hosts Shield" Style="{StaticResource DangerBtn}" Margin="0,0,8,8"/>
                                    </WrapPanel>
                                </StackPanel>
                            </Border>

                            <Border Style="{StaticResource CardBorder}">
                                <StackPanel>
                                    <TextBlock Text="RAW INPUT LATENCY &amp; VISUAL PERFORMANCE" Foreground="#00FF9D" FontSize="11" FontWeight="Bold" Margin="0,0,0,6"/>
                                    <TextBlock Text="Applies 1:1 raw mouse curve (zero acceleration), fastest keyboard repeat, USB Selective Suspend OFF, MMCSS High Gaming Priority, and optional Visual FPS trim." Foreground="#94A3B8" FontSize="12" TextWrapping="Wrap" Margin="0,0,0,10"/>
                                    <WrapPanel>
                                        <Button x:Name="Btn_InputOnly" Content="Optimize Mouse, Keyboard, USB &amp; MMCSS" Style="{StaticResource SafeBtn}" Margin="0,0,8,8"/>
                                        <Button x:Name="Btn_InputAndVisuals" Content="Optimize Input + FPS Visual Effects Trim" Style="{StaticResource PrimaryBtn}" Margin="0,0,8,8"/>
                                    </WrapPanel>
                                </StackPanel>
                            </Border>
                        </StackPanel>
                    </ScrollViewer>

                    <!-- PAGE 7: SERVICES MANAGER -->
                    <ScrollViewer x:Name="Page_Services" VerticalScrollBarVisibility="Auto" Visibility="Collapsed">
                        <StackPanel Margin="0,0,6,8">
                            <TextBlock Text="SMART SERVICES MANAGER (WI-FI &amp; ANTI-CHEAT PROTECTED)" Foreground="#FFFFFF" FontSize="17" FontWeight="Bold" Margin="0,0,0,10"/>

                            <Border Style="{StaticResource CardBorder}" Margin="0,0,0,10">
                                <StackPanel>
                                    <TextBlock Text="CURATED GAMING SERVICE PRESETS" Foreground="#00F0FF" FontSize="11" FontWeight="Bold" Margin="0,0,0,6"/>
                                    <TextBlock Text="Wi-Fi, Audio, Defender, Store, Anti-Cheats (Vanguard/EAC/BattlEye/FACEIT) and Core Windows are permanently protected by the Safety Shield." Foreground="#94A3B8" FontSize="12" TextWrapping="Wrap" Margin="0,0,0,10"/>
                                    <WrapPanel>
                                        <Button x:Name="Btn_SvcSafe" Content="Safe Gaming Preset (Recommended)" Style="{StaticResource PrimaryBtn}" Margin="0,0,8,8"/>
                                        <Button x:Name="Btn_SvcComp" Content="Competitive Max FPS Preset" Style="{StaticResource ActionBtn}" Margin="0,0,8,8"/>
                                        <Button x:Name="Btn_SvcRestore" Content="Restore All Services to Default" Style="{StaticResource SafeBtn}" Margin="0,0,8,8"/>
                                    </WrapPanel>
                                </StackPanel>
                            </Border>

                            <Border Style="{StaticResource CardBorder}">
                                <StackPanel>
                                    <TextBlock Text="OPTIONAL FEATURE TOGGLES (MANUAL CONTROL)" Foreground="#9D4EDD" FontSize="11" FontWeight="Bold" Margin="0,0,0,10"/>
                                    <UniformGrid Columns="2">
                                        <StackPanel Orientation="Horizontal" Margin="0,4,8,4">
                                            <TextBlock Text="Windows Update" Foreground="#E2E8F0" Width="125" VerticalAlignment="Center"/>
                                            <Button x:Name="Btn_WuOff" Content="Disable" Style="{StaticResource DangerBtn}" Padding="10,5" Margin="0,0,6,0"/>
                                            <Button x:Name="Btn_WuOn" Content="Enable" Style="{StaticResource SafeBtn}" Padding="10,5"/>
                                        </StackPanel>
                                        <StackPanel Orientation="Horizontal" Margin="8,4,0,4">
                                            <TextBlock Text="Xbox / Game Bar" Foreground="#E2E8F0" Width="125" VerticalAlignment="Center"/>
                                            <Button x:Name="Btn_XboxOff" Content="Disable" Style="{StaticResource DangerBtn}" Padding="10,5" Margin="0,0,6,0"/>
                                            <Button x:Name="Btn_XboxOn" Content="Enable" Style="{StaticResource SafeBtn}" Padding="10,5"/>
                                        </StackPanel>
                                        <StackPanel Orientation="Horizontal" Margin="0,4,8,4">
                                            <TextBlock Text="Print Spooler" Foreground="#E2E8F0" Width="125" VerticalAlignment="Center"/>
                                            <Button x:Name="Btn_PrintOff" Content="Disable" Style="{StaticResource DangerBtn}" Padding="10,5" Margin="0,0,6,0"/>
                                            <Button x:Name="Btn_PrintOn" Content="Enable" Style="{StaticResource SafeBtn}" Padding="10,5"/>
                                        </StackPanel>
                                        <StackPanel Orientation="Horizontal" Margin="8,4,0,4">
                                            <TextBlock Text="Bluetooth" Foreground="#E2E8F0" Width="125" VerticalAlignment="Center"/>
                                            <Button x:Name="Btn_BtOff" Content="Disable" Style="{StaticResource DangerBtn}" Padding="10,5" Margin="0,0,6,0"/>
                                            <Button x:Name="Btn_BtOn" Content="Enable" Style="{StaticResource SafeBtn}" Padding="10,5"/>
                                        </StackPanel>
                                        <StackPanel Orientation="Horizontal" Margin="0,4,8,4">
                                            <TextBlock Text="Remote Access" Foreground="#E2E8F0" Width="125" VerticalAlignment="Center"/>
                                            <Button x:Name="Btn_RdpOff" Content="Disable" Style="{StaticResource DangerBtn}" Padding="10,5" Margin="0,0,6,0"/>
                                            <Button x:Name="Btn_RdpOn" Content="Enable" Style="{StaticResource SafeBtn}" Padding="10,5"/>
                                        </StackPanel>
                                        <StackPanel Orientation="Horizontal" Margin="8,4,0,4">
                                            <TextBlock Text="Windows Search" Foreground="#E2E8F0" Width="125" VerticalAlignment="Center"/>
                                            <Button x:Name="Btn_SearchOff" Content="Disable" Style="{StaticResource DangerBtn}" Padding="10,5" Margin="0,0,6,0"/>
                                            <Button x:Name="Btn_SearchOn" Content="Enable" Style="{StaticResource SafeBtn}" Padding="10,5"/>
                                        </StackPanel>
                                    </UniformGrid>
                                </StackPanel>
                            </Border>
                        </StackPanel>
                    </ScrollViewer>

                    <!-- PAGE 8: REPAIR & BACKUP -->
                    <ScrollViewer x:Name="Page_Repair" VerticalScrollBarVisibility="Auto" Visibility="Collapsed">
                        <StackPanel Margin="0,0,6,8">
                            <TextBlock Text="DIAGNOSTICS, REPAIR &amp; BACKUP CENTER" Foreground="#FFFFFF" FontSize="17" FontWeight="Bold" Margin="0,0,0,10"/>

                            <Border Style="{StaticResource CardBorder}" Margin="0,0,0,10">
                                <StackPanel>
                                    <TextBlock Text="SAFETY SNAPSHOTS &amp; 1-CLICK REVERT" Foreground="#00FF9D" FontSize="11" FontWeight="Bold" Margin="0,0,0,6"/>
                                    <TextBlock x:Name="Rep_BackupInfo" Text="Checking C:\DobbexHex\Backups..." Foreground="#94A3B8" FontSize="12" TextWrapping="Wrap" Margin="0,0,0,10"/>
                                    <WrapPanel>
                                        <Button x:Name="Btn_CreateRestorePt" Content="Create System Restore Point" Style="{StaticResource SafeBtn}" Margin="0,0,8,8"/>
                                        <Button x:Name="Btn_RestoreBackup" Content="Restore Last DOBBEX Backup" Style="{StaticResource ActionBtn}" Margin="0,0,8,8"/>
                                        <Button x:Name="Btn_FactoryReset" Content="Reset ALL to Windows 10 Defaults" Style="{StaticResource DangerBtn}" Margin="0,0,8,8"/>
                                    </WrapPanel>
                                </StackPanel>
                            </Border>

                            <Border Style="{StaticResource CardBorder}">
                                <StackPanel>
                                    <TextBlock Text="SYSTEM HEALTH DIAGNOSTICS &amp; UTILITIES" Foreground="#00F0FF" FontSize="11" FontWeight="Bold" Margin="0,0,0,10"/>
                                    <WrapPanel>
                                        <Button x:Name="Btn_RunDismSfc" Content="Repair Corrupt Windows Files (DISM + SFC)" Style="{StaticResource PrimaryBtn}" Margin="0,0,8,8"/>
                                        <Button x:Name="Btn_AuditStartup" Content="Audit Startup Programs" Style="{StaticResource ActionBtn}" Margin="0,0,8,8"/>
                                        <Button x:Name="Btn_OpenLogs" Content="Open Logs &amp; Backups Folder" Style="{StaticResource ActionBtn}" Margin="0,0,8,8"/>
                                        <Button x:Name="Btn_RebootNow" Content="Restart PC Now" Style="{StaticResource DangerBtn}" Margin="0,0,8,8"/>
                                    </WrapPanel>
                                </StackPanel>
                            </Border>
                        </StackPanel>
                    </ScrollViewer>
                </Grid>
            </Grid>

            <!-- Bottom Live Activity Console & Progress Bar -->
            <Border Grid.Row="3" Background="#090C12" BorderBrush="#1D273B" BorderThickness="0,1,0,0" CornerRadius="0,0,14,14" Padding="14,8,14,10">
                <Grid>
                    <Grid.RowDefinitions>
                        <RowDefinition Height="24"/>
                        <RowDefinition Height="*"/>
                    </Grid.RowDefinitions>

                    <Grid Grid.Row="0" Margin="0,0,0,4">
                        <Grid.ColumnDefinitions>
                            <ColumnDefinition Width="Auto"/>
                            <ColumnDefinition Width="*"/>
                            <ColumnDefinition Width="Auto"/>
                            <ColumnDefinition Width="Auto"/>
                        </Grid.ColumnDefinitions>
                        <TextBlock x:Name="Prog_StatusText" Grid.Column="0" Text="DOBBEX HEX Ready." Foreground="#00F0FF" FontSize="11.5" FontWeight="SemiBold" VerticalAlignment="Center" Margin="0,0,12,0"/>
                        <ProgressBar x:Name="Prog_Bar" Grid.Column="1" Height="7" Minimum="0" Maximum="100" Value="0" Background="#1A2234" Foreground="#00F0FF" BorderThickness="0" VerticalAlignment="Center"/>
                        <TextBlock x:Name="Prog_PctText" Grid.Column="2" Text="0%" Foreground="#94A3B8" FontSize="11" FontFamily="Consolas" VerticalAlignment="Center" Margin="10,0,12,0"/>
                        <Button x:Name="Btn_ClearLog" Grid.Column="3" Content="Clear Log" Style="{StaticResource ActionBtn}" Padding="8,2" FontSize="10.5"/>
                    </Grid>

                    <TextBox x:Name="Log_Box" Grid.Row="1" IsReadOnly="True" AcceptsReturn="True" TextWrapping="Wrap"
                             Background="#06080D" Foreground="#A5F3FC" BorderBrush="#1B2538" BorderThickness="1"
                             FontFamily="Consolas" FontSize="11" Padding="8,5"
                             VerticalScrollBarVisibility="Auto"/>
                </Grid>
            </Border>
        </Grid>
    </Border>
</Window>
'@

    try {
        [xml]$xmlDoc = $xaml
        $reader = New-Object System.Xml.XmlNodeReader($xmlDoc)
        $window = [Windows.Markup.XamlReader]::Load($reader)
    } catch {
        Write-DobbexLog ("Failed to initialize WPF XAML ({0}); falling back to Console TUI." -f $_.Exception.Message) 'WARN'
        return $false
    }

    # Responsive sizing for 1366x768 and smaller screens
    try {
        $wa = [System.Windows.SystemParameters]::WorkArea
        if ($wa.Width -gt 0 -and $wa.Height -gt 0) {
            $window.Width  = [Math]::Min(1140, [Math]::Floor($wa.Width * 0.94))
            $window.Height = [Math]::Min(740,  [Math]::Floor($wa.Height * 0.94))
        }
    } catch { }

    # Lookup all named controls
    $ctrl = @{}
    $names = @(
        'TitleBar', 'HdrOsBadge', 'HdrProfileBadge', 'BtnMinimize', 'BtnClose',
        'Nav_Dashboard', 'Nav_Cpu', 'Nav_Gpu', 'Nav_Ram', 'Nav_Net', 'Nav_Debloat', 'Nav_Services', 'Nav_Repair',
        'SideBtn_Rescan', 'SideBtn_Restore',
        'Page_Dashboard', 'Page_Cpu', 'Page_Gpu', 'Page_Ram', 'Page_Net', 'Page_Debloat', 'Page_Services', 'Page_Repair',
        'Dash_AiTitle', 'Dash_AiSubtitle', 'Dash_ScoreBar', 'Dash_ScoreText', 'Btn_RunAiOptimize', 'Chk_SkipRestorePoint',
        'Card_CpuName', 'Card_CpuMeta', 'Card_GpuName', 'Card_GpuMeta', 'Card_RamName', 'Card_DiskMeta', 'Card_NetName', 'Card_OsMeta',
        'Dash_AiReportBox',
        'Cpu_DetailBanner', 'Btn_CpuFullOpt', 'Btn_PowerPlanOnly',
        'Btn_Prio38', 'Btn_Prio42', 'Btn_Prio26', 'Btn_Prio2',
        'Btn_BoostTopGames', 'Btn_RevertTopGames', 'Txt_CustomGameExe', 'Btn_BoostCustomGame',
        'Gpu_DetailBanner', 'Btn_GpuFullOpt', 'Btn_GpuMsiMode', 'Btn_ClearShaders',
        'Btn_DvrOff', 'Btn_DvrOn', 'Btn_HagsOn', 'Btn_HagsOff', 'Btn_MpoOff', 'Btn_MpoOn', 'Btn_NvidiaPState',
        'Ram_DetailBanner', 'Btn_RamFullOpt', 'Btn_RamLivePurge', 'Btn_CleanTemp', 'Btn_CleanTempWU',
        'Btn_NetFullOpt', 'Btn_PingTest', 'Btn_NetRepair', 'Net_DnsBenchResult',
        'Btn_DnsBench', 'Btn_DnsCF', 'Btn_DnsGoogle', 'Btn_DnsQuad9', 'Btn_DnsOpen', 'Btn_DnsAuto',
        'Btn_SafeDebloat', 'Btn_TelemetryOff', 'Btn_HostsAdd', 'Btn_HostsRem', 'Btn_InputOnly', 'Btn_InputAndVisuals',
        'Btn_SvcSafe', 'Btn_SvcComp', 'Btn_SvcRestore',
        'Btn_WuOff', 'Btn_WuOn', 'Btn_XboxOff', 'Btn_XboxOn', 'Btn_PrintOff', 'Btn_PrintOn',
        'Btn_BtOff', 'Btn_BtOn', 'Btn_RdpOff', 'Btn_RdpOn', 'Btn_SearchOff', 'Btn_SearchOn',
        'Rep_BackupInfo', 'Btn_CreateRestorePt', 'Btn_RestoreBackup', 'Btn_FactoryReset',
        'Btn_RunDismSfc', 'Btn_AuditStartup', 'Btn_OpenLogs', 'Btn_RebootNow',
        'Prog_StatusText', 'Prog_Bar', 'Prog_PctText', 'Btn_ClearLog', 'Log_Box'
    )
    foreach ($n in $names) {
        $ctrl[$n] = $window.FindName($n)
    }

    # Wire WPF live logging, progress, and message pump via Script-scoped references
    $Script:WpfWindow = $window
    $Script:WpfCtrl   = $ctrl
    $Script:UiMode    = 'WPF'
    $Script:UiPumpCallback = {
        try {
            if ($null -ne $Script:WpfWindow) {
                $Script:WpfWindow.Dispatcher.Invoke([Action]{}, [System.Windows.Threading.DispatcherPriority]::Background)
            }
        } catch { }
    }
    $Script:UiLogCallback = {
        param([string]$Line, [string]$Lvl)
        try {
            if ($null -ne $Script:WpfCtrl -and $null -ne $Script:WpfCtrl['Log_Box']) {
                $Script:WpfCtrl['Log_Box'].AppendText($Line + "`r`n")
                $Script:WpfCtrl['Log_Box'].ScrollToEnd()
            }
        } catch { }
    }
    $Script:UiProgCallback = {
        param([int]$Pct, [string]$Stat)
        try {
            if ($null -ne $Script:WpfCtrl) {
                $Script:WpfCtrl['Prog_Bar'].Value = $Pct
                $Script:WpfCtrl['Prog_PctText'].Text = ("{0}%" -f $Pct)
                if ($Stat) { $Script:WpfCtrl['Prog_StatusText'].Text = $Stat }
            }
        } catch { }
    }

    # Navigation tab switcher
    $navPages = @(
        @{ Btn = 'Nav_Dashboard'; Page = 'Page_Dashboard' },
        @{ Btn = 'Nav_Cpu';       Page = 'Page_Cpu' },
        @{ Btn = 'Nav_Gpu';       Page = 'Page_Gpu' },
        @{ Btn = 'Nav_Ram';       Page = 'Page_Ram' },
        @{ Btn = 'Nav_Net';       Page = 'Page_Net' },
        @{ Btn = 'Nav_Debloat';   Page = 'Page_Debloat' },
        @{ Btn = 'Nav_Services';  Page = 'Page_Services' },
        @{ Btn = 'Nav_Repair';    Page = 'Page_Repair' }
    )
    $brushActiveBg     = (New-Object System.Windows.Media.BrushConverter).ConvertFrom('#162136')
    $brushActiveBorder = (New-Object System.Windows.Media.BrushConverter).ConvertFrom('#00F0FF')
    $brushActiveFg     = (New-Object System.Windows.Media.BrushConverter).ConvertFrom('#00F0FF')
    $brushIdleBg       = [System.Windows.Media.Brushes]::Transparent
    $brushIdleBorder   = [System.Windows.Media.Brushes]::Transparent
    $brushIdleFg       = (New-Object System.Windows.Media.BrushConverter).ConvertFrom('#94A3B8')

    $switchTab = {
        param([string]$TargetPage)
        foreach ($np in $navPages) {
            $isSel = ($np.Page -eq $TargetPage)
            $ctrl[$np.Page].Visibility = if ($isSel) { [System.Windows.Visibility]::Visible } else { [System.Windows.Visibility]::Collapsed }
            $ctrl[$np.Btn].Background  = if ($isSel) { $brushActiveBg } else { $brushIdleBg }
            $ctrl[$np.Btn].BorderBrush = if ($isSel) { $brushActiveBorder } else { $brushIdleBorder }
            $ctrl[$np.Btn].Foreground  = if ($isSel) { $brushActiveFg } else { $brushIdleFg }
        }
    }

    foreach ($np in $navPages) {
        $btn = $ctrl[$np.Btn]
        $btn.Tag = $np.Page
        $btn.Add_Click({
            param($sender, $e)
            & $switchTab ([string]$sender.Tag)
        })
    }

    # Clear placeholder text on custom game box focus
    $ctrl['Txt_CustomGameExe'].Add_GotFocus({
        if ($Script:WpfCtrl['Txt_CustomGameExe'].Text -eq 'MyGame.exe') {
            $Script:WpfCtrl['Txt_CustomGameExe'].Text = ''
        }
    })

    # Refresh Dashboard & Hardware Telemetry UI helper
    $refreshDashboard = {
        $prof = Get-DobbexSystemProfile
        $ai   = Invoke-DobbexAiAnalysis -Profile $prof

        $osShort = if ($prof.IsWin11) { "WIN11 B$($prof.OsBuild)" } else { "WIN10 $($prof.OsDisplayVersion) B$($prof.OsBuild)" }
        $ctrl['HdrOsBadge'].Text      = $osShort
        $ctrl['HdrProfileBadge'].Text = $ai.ProfileBadge

        $ctrl['Dash_AiTitle'].Text    = $ai.ProfileTitle
        $ctrl['Dash_AiSubtitle'].Text = ("Detected {0} ({1}) + {2} | {3} GB RAM | {4} | {5}" -f $prof.Cpu.DisplayName, $prof.Cpu.GenLabel, $prof.PrimaryGpu.Name, $prof.RamTotalGB, $prof.DiskType, $prof.FormFactor)
        $ctrl['Dash_ScoreBar'].Value  = $ai.HealthScore
        $ctrl['Dash_ScoreText'].Text  = ("{0} / 100" -f $ai.HealthScore)

        $cpuExtra = "{0} | {1}C/{2}T | {3}" -f $prof.Cpu.GenLabel, $prof.Cpu.Cores, $prof.Cpu.Threads, $prof.FormFactor
        if ($prof.Cpu.IsHybrid) { $cpuExtra += ' | Hybrid P+E' }
        if ($prof.Cpu.IsX3D)    { $cpuExtra += ' | 3D V-Cache' }
        $ctrl['Card_CpuName'].Text = $prof.Cpu.DisplayName
        $ctrl['Card_CpuMeta'].Text = $cpuExtra

        $gpuExtra = "{0} | {1} GB VRAM | MSI: {2} | HAGS: {3}" -f $prof.PrimaryGpu.Vendor, $prof.PrimaryGpu.VramGB, $(if ($prof.PrimaryGpu.MsiEnabled) { 'ON' } else { 'OFF' }), $(if ($prof.HagsEnabled) { 'ON' } else { 'OFF' })
        if ($prof.IsHybridGpu) { $gpuExtra += ' | Dual-GPU' }
        $ctrl['Card_GpuName'].Text = $prof.PrimaryGpu.Name
        $ctrl['Card_GpuMeta'].Text = $gpuExtra

        $ramSpeedStr = if ($prof.RamSpeedMhz -gt 0) { " @ $($prof.RamSpeedMhz) MHz" } else { '' }
        $ctrl['Card_RamName'].Text  = ("{0} GB RAM{1} ({2} MB Free)" -f $prof.RamTotalGB, $ramSpeedStr, $prof.RamFreeMB)
        $ctrl['Card_DiskMeta'].Text = ("OS Drive: {0} ({1} GB Free) | MemComp: {2}" -f $prof.DiskType, $prof.DiskFreeGB, $(if ($prof.MemoryCompression) { 'ON' } else { 'OFF' }))

        $ctrl['Card_NetName'].Text = ("{0}: {1} ({2})" -f $prof.NetworkType, $prof.NetworkName, $prof.NetworkSpeed)
        $ctrl['Card_OsMeta'].Text  = ("Power: {0} | GameDVR: {1}" -f $prof.ActivePowerPlanName, $(if ($prof.GameDvrEnabled) { 'ON (Lag!)' } else { 'OFF' }))

        # Page banners
        $ctrl['Cpu_DetailBanner'].Text = ("CPU: {0} ({1}, {2}C/{3}T, Tier: {4}, {5})" -f $prof.Cpu.DisplayName, $prof.Cpu.GenLabel, $prof.Cpu.Cores, $prof.Cpu.Threads, $prof.Cpu.Tier, $prof.FormFactor)
        $gpuNames = (@($prof.Gpus) | ForEach-Object { "$($_.Name) ($($_.VramGB)GB)" }) -join '  +  '
        $ctrl['Gpu_DetailBanner'].Text = ("Detected GPU(s): {0}" -f $gpuNames)
        $ctrl['Ram_DetailBanner'].Text = ("RAM: {0} GB ({1}) | OS Disk: {2} ({3} GB Free) | SysMain: {4}" -f $prof.RamTotalGB, $prof.RamTier, $prof.DiskType, $prof.DiskFreeGB, $(if ($prof.SysMainRunning) { 'Running' } else { 'Stopped' }))

        # Latest backup indicator
        $latestBk = Get-DobbexLatestBackup
        if ($null -ne $latestBk) {
            $ctrl['Rep_BackupInfo'].Text = ("Latest Backup Snapshot: {0} ({1})" -f $latestBk.Name, $latestBk.LastWriteTime.ToString('yyyy-MM-dd HH:mm'))
        } else {
            $ctrl['Rep_BackupInfo'].Text = 'No DOBBEX HEX snapshot saved yet. One will be created automatically before any tweak runs.'
        }

        # Build AI diagnosis text
        $sb = New-Object System.Text.StringBuilder
        [void]$sb.AppendLine(("=== DOBBEX HEX AI VERDICT: {0} [{1}] ===" -f $ai.ProfileTitle, $ai.ProfileBadge))
        if ($prof.IsWin11) {
            [void]$sb.AppendLine('[NOTE] Windows 11 detected. This script is tuned specifically for Windows 10; proceed safely or wait for Win11 edition.')
        }
        if ($ai.Bottlenecks.Count -gt 0) {
            [void]$sb.AppendLine('')
            [void]$sb.AppendLine(("DETECTED BOTTLENECKS ({0}):" -f $ai.Bottlenecks.Count))
            foreach ($b in $ai.Bottlenecks) {
                [void]$sb.AppendLine(("  [!] {0}" -f $b))
            }
        } else {
            [void]$sb.AppendLine('  [OK] Zero major gaming bottlenecks detected! System is tuned.')
        }
        [void]$sb.AppendLine('')
        [void]$sb.AppendLine('AI RECOMMENDED ACTIONS FOR THIS PC:')
        foreach ($act in $ai.Actions) {
            [void]$sb.AppendLine(("  * [{0}] {1}" -f $act.Category, $act.Decision))
            [void]$sb.AppendLine(("      Reason: {0}" -f $act.Reason))
        }
        $ctrl['Dash_AiReportBox'].Text = $sb.ToString()
    }

    # Safe action runner wrapper prevents double-click race conditions
    $runAction = {
        param([string]$Label, [scriptblock]$ActionBlock, [switch]$RefreshAfter)
        if ($Script:IsBusy) {
            Write-DobbexLog 'An optimization task is already running. Please wait...' 'WARN'
            return
        }
        $Script:IsBusy = $true
        try {
            Set-DobbexProgress -Percent 10 -Status $Label
            & $ActionBlock
            Set-DobbexProgress -Percent 100 -Status ("Done: {0}" -f $Label)
            if ($RefreshAfter) {
                & $refreshDashboard
            }
        } catch {
            Write-DobbexLog ("Action error ({0}): {1}" -f $Label, $_.Exception.Message) 'ERROR'
        } finally {
            $Script:IsBusy = $false
        }
    }

    # Window chrome events
    $ctrl['TitleBar'].Add_MouseLeftButtonDown({ try { $window.DragMove() } catch { } })
    $ctrl['BtnMinimize'].Add_Click({ $window.WindowState = [System.Windows.WindowState]::Minimized })
    $ctrl['BtnClose'].Add_Click({ $window.Close() })
    $ctrl['Btn_ClearLog'].Add_Click({ $ctrl['Log_Box'].Clear() })

    # Sidebar quick buttons
    $ctrl['SideBtn_Rescan'].Add_Click({ & $runAction 'Re-scanning system hardware...' { & $refreshDashboard } })
    $ctrl['SideBtn_Restore'].Add_Click({
        $ans = [System.Windows.MessageBox]::Show('Restore all settings from the latest DOBBEX HEX backup snapshot?', 'DOBBEX HEX - Confirm Restore', 'YesNo', 'Question')
        if ($ans -eq 'Yes') { & $runAction 'Restoring last backup snapshot...' { Restore-DobbexFromBackup | Out-Null } -RefreshAfter }
    })

    # Page 1: AI Dashboard
    $ctrl['Btn_RunAiOptimize'].Add_Click({
        $skipRp = [bool]$ctrl['Chk_SkipRestorePoint'].IsChecked
        & $runAction 'Running DOBBEX HEX 1-Click AI Auto-Optimize...' {
            $res = Invoke-DobbexAiAutoOptimize -SkipRestorePoint:$skipRp
            [System.Windows.MessageBox]::Show(
                ("DOBBEX HEX AI Auto-Optimize Complete!`r`n`r`nGaming Health Score: {0}/100 -> {1}/100`r`nWi-Fi, Defender, Store, Xbox & Anti-Cheats remained 100% protected.`r`n`r`nPlease RESTART your PC to activate all kernel, power & GPU gains." -f $res.ScoreBefore, $res.ScoreAfter),
                'DOBBEX HEX - AI Optimization Complete', 'OK', 'Information'
            ) | Out-Null
        } -RefreshAfter
    })

    # Page 2: CPU & Power
    $ctrl['Btn_CpuFullOpt'].Add_Click({ & $runAction 'Optimizing CPU & Power...' { Invoke-DobbexCpuOptimize } -RefreshAfter })
    $ctrl['Btn_PowerPlanOnly'].Add_Click({ & $runAction 'Activating DOBBEX Ultimate Power Plan...' { Invoke-DobbexPowerPlan | Out-Null } -RefreshAfter })
    $ctrl['Btn_Prio38'].Add_Click({ & $runAction 'Setting Win32PrioritySeparation = 38...' { Set-DobbexWin32Priority -Value 38 } -RefreshAfter })
    $ctrl['Btn_Prio42'].Add_Click({ & $runAction 'Setting Win32PrioritySeparation = 42...' { Set-DobbexWin32Priority -Value 42 } -RefreshAfter })
    $ctrl['Btn_Prio26'].Add_Click({ & $runAction 'Setting Win32PrioritySeparation = 26...' { Set-DobbexWin32Priority -Value 26 } -RefreshAfter })
    $ctrl['Btn_Prio2'].Add_Click({  & $runAction 'Restoring Win32PrioritySeparation = 2...' { Set-DobbexWin32Priority -Value 2 } -RefreshAfter })
    $ctrl['Btn_BoostTopGames'].Add_Click({ & $runAction 'Boosting Top 15 Competitive Games...' { Set-DobbexGamePriorities } })
    $ctrl['Btn_RevertTopGames'].Add_Click({ & $runAction 'Reverting Game Priorities...' { Set-DobbexGamePriorities -Revert } })
    $ctrl['Btn_BoostCustomGame'].Add_Click({
        $exe = $ctrl['Txt_CustomGameExe'].Text
        if ($exe -and $exe -ne 'MyGame.exe') {
            & $runAction ("Boosting custom game: {0}..." -f $exe) { Set-DobbexGamePriorities -Executables @($exe) }
        } else {
            Write-DobbexLog 'Enter a valid game executable name first (e.g. cs2.exe or GTA5.exe).' 'WARN'
        }
    })

    # Page 3: GPU & FPS
    $ctrl['Btn_GpuFullOpt'].Add_Click({ & $runAction 'Optimizing GPU & DirectX...' { Invoke-DobbexGpuOptimize } -RefreshAfter })
    $ctrl['Btn_GpuMsiMode'].Add_Click({ & $runAction 'Enabling PCIe GPU MSI Mode...' { Enable-DobbexGpuMsiMode } -RefreshAfter })
    $ctrl['Btn_ClearShaders'].Add_Click({ & $runAction 'Cleaning GPU Shader Caches...' { Clear-DobbexShaderCache | Out-Null } })
    $ctrl['Btn_DvrOff'].Add_Click({ & $runAction 'Enabling Game Mode & Disabling Game DVR...' { Set-DobbexGameDvrAndMode -Optimize $true } -RefreshAfter })
    $ctrl['Btn_DvrOn'].Add_Click({  & $runAction 'Restoring Game DVR Default...' { Set-DobbexGameDvrAndMode -Optimize $false } -RefreshAfter })
    $ctrl['Btn_HagsOn'].Add_Click({ & $runAction 'Enabling HAGS...' { Set-DobbexHags -Enable $true } -RefreshAfter })
    $ctrl['Btn_HagsOff'].Add_Click({ & $runAction 'Disabling HAGS...' { Set-DobbexHags -Enable $false } -RefreshAfter })
    $ctrl['Btn_MpoOff'].Add_Click({ & $runAction 'Disabling Multi-Plane Overlay (MPO)...' { Set-DobbexMpo -DisableMpo $true } })
    $ctrl['Btn_MpoOn'].Add_Click({  & $runAction 'Restoring Multi-Plane Overlay (MPO)...' { Set-DobbexMpo -DisableMpo $false } })
    $ctrl['Btn_NvidiaPState'].Add_Click({ & $runAction 'Applying NVIDIA Competitive P-State Lock...' { Invoke-DobbexGpuOptimize -CompetitiveNvidiaPState } -RefreshAfter })

    # Page 4: RAM & Storage
    $ctrl['Btn_RamFullOpt'].Add_Click({ & $runAction 'Optimizing RAM & Storage...' { Invoke-DobbexRamStorageOptimize } -RefreshAfter })
    $ctrl['Btn_RamLivePurge'].Add_Click({ & $runAction 'Purging Live Standby RAM...' { Invoke-DobbexLiveRamClean | Out-Null } -RefreshAfter })
    $ctrl['Btn_CleanTemp'].Add_Click({ & $runAction 'Cleaning Temp & Shader Caches...' { Invoke-DobbexJunkCleaner | Out-Null } -RefreshAfter })
    $ctrl['Btn_CleanTempWU'].Add_Click({ & $runAction 'Deep Cleaning Temp + Windows Update Cache...' { Invoke-DobbexJunkCleaner -IncludeWindowsUpdateCache | Out-Null } -RefreshAfter })

    # Page 5: Network & Ping
    $ctrl['Btn_NetFullOpt'].Add_Click({ & $runAction 'Optimizing Network & Low-Ping Stack...' { Invoke-DobbexNetworkOptimize } -RefreshAfter })
    $ctrl['Btn_PingTest'].Add_Click({ & $runAction 'Running Live Ping & Jitter Test...' { Test-DobbexGamingPing } })
    $ctrl['Btn_NetRepair'].Add_Click({ & $runAction 'Repairing Network & Wi-Fi Stack...' { Repair-DobbexNetworkStack } -RefreshAfter })
    $ctrl['Btn_DnsBench'].Add_Click({
        & $runAction 'Benchmarking Gaming DNS Providers...' {
            $res = @(Test-DobbexDnsLatency)
            $summary = ($res | ForEach-Object { "$($_.Name): $($_.Status)" }) -join '  |  '
            $ctrl['Net_DnsBenchResult'].Text = ("Live DNS Ping: {0}" -f $summary)
        }
    })
    $ctrl['Btn_DnsCF'].Add_Click({     & $runAction 'Applying Cloudflare DNS (1.1.1.1)...' { Set-DobbexDnsProvider -Provider Cloudflare } })
    $ctrl['Btn_DnsGoogle'].Add_Click({ & $runAction 'Applying Google DNS (8.8.8.8)...' { Set-DobbexDnsProvider -Provider Google } })
    $ctrl['Btn_DnsQuad9'].Add_Click({  & $runAction 'Applying Quad9 DNS (9.9.9.9)...' { Set-DobbexDnsProvider -Provider Quad9 } })
    $ctrl['Btn_DnsOpen'].Add_Click({   & $runAction 'Applying OpenDNS...' { Set-DobbexDnsProvider -Provider OpenDNS } })
    $ctrl['Btn_DnsAuto'].Add_Click({   & $runAction 'Resetting DNS to Automatic DHCP...' { Set-DobbexDnsProvider -Provider AutoDHCP } })

    # Page 6: Debloat & Input
    $ctrl['Btn_SafeDebloat'].Add_Click({ & $runAction 'Removing Safe Windows Bloatware...' { Invoke-DobbexSafeDebloat | Out-Null } })
    $ctrl['Btn_TelemetryOff'].Add_Click({ & $runAction 'Disabling Telemetry, Ads & Edge BG...' { Invoke-DobbexTelemetryPrivacy } -RefreshAfter })
    $ctrl['Btn_HostsAdd'].Add_Click({ & $runAction 'Enabling Telemetry Hosts Shield...' { Add-DobbexTelemetryHosts | Out-Null } })
    $ctrl['Btn_HostsRem'].Add_Click({ & $runAction 'Removing Telemetry Hosts Shield...' { Remove-DobbexTelemetryHosts | Out-Null } })
    $ctrl['Btn_InputOnly'].Add_Click({ & $runAction 'Optimizing Mouse 1:1, Keyboard, USB & MMCSS...' { Invoke-DobbexInputLatency } })
    $ctrl['Btn_InputAndVisuals'].Add_Click({ & $runAction 'Optimizing Input + Visual FPS Trim...' { Invoke-DobbexInputLatency -IncludeVisuals } })

    # Page 7: Services Manager
    $ctrl['Btn_SvcSafe'].Add_Click({ & $runAction 'Applying Safe Gaming Services Preset...' { Invoke-DobbexServicesSafePreset } -RefreshAfter })
    $ctrl['Btn_SvcComp'].Add_Click({ & $runAction 'Applying Competitive Services Preset...' { Invoke-DobbexServicesCompetitivePreset } -RefreshAfter })
    $ctrl['Btn_SvcRestore'].Add_Click({ & $runAction 'Restoring Default Windows 10 Services...' { Restore-DobbexDefaultServices } -RefreshAfter })
    $ctrl['Btn_WuOff'].Add_Click({     & $runAction 'Disabling Windows Update...' { Set-DobbexFeatureToggle -Feature WindowsUpdate -Enable $false } })
    $ctrl['Btn_WuOn'].Add_Click({      & $runAction 'Re-enabling Windows Update...' { Set-DobbexFeatureToggle -Feature WindowsUpdate -Enable $true } })
    $ctrl['Btn_XboxOff'].Add_Click({   & $runAction 'Disabling Xbox Services...' { Set-DobbexFeatureToggle -Feature Xbox -Enable $false } })
    $ctrl['Btn_XboxOn'].Add_Click({    & $runAction 'Re-enabling Xbox Services...' { Set-DobbexFeatureToggle -Feature Xbox -Enable $true } })
    $ctrl['Btn_PrintOff'].Add_Click({  & $runAction 'Disabling Print Spooler...' { Set-DobbexFeatureToggle -Feature Print -Enable $false } })
    $ctrl['Btn_PrintOn'].Add_Click({   & $runAction 'Re-enabling Print Spooler...' { Set-DobbexFeatureToggle -Feature Print -Enable $true } })
    $ctrl['Btn_BtOff'].Add_Click({     & $runAction 'Disabling Bluetooth Services...' { Set-DobbexFeatureToggle -Feature Bluetooth -Enable $false } })
    $ctrl['Btn_BtOn'].Add_Click({      & $runAction 'Re-enabling Bluetooth Services...' { Set-DobbexFeatureToggle -Feature Bluetooth -Enable $true } })
    $ctrl['Btn_RdpOff'].Add_Click({    & $runAction 'Disabling Remote Access...' { Set-DobbexFeatureToggle -Feature RemoteAccess -Enable $false } })
    $ctrl['Btn_RdpOn'].Add_Click({     & $runAction 'Re-enabling Remote Access...' { Set-DobbexFeatureToggle -Feature RemoteAccess -Enable $true } })
    $ctrl['Btn_SearchOff'].Add_Click({ & $runAction 'Disabling Windows Search Indexing...' { Set-DobbexFeatureToggle -Feature WindowsSearch -Enable $false } })
    $ctrl['Btn_SearchOn'].Add_Click({  & $runAction 'Re-enabling Windows Search Indexing...' { Set-DobbexFeatureToggle -Feature WindowsSearch -Enable $true } })

    # Page 8: Repair & Backup
    $ctrl['Btn_CreateRestorePt'].Add_Click({ & $runAction 'Creating System Restore Point...' { New-DobbexRestorePoint -Description 'DOBBEX_HEX_ManualRestorePoint' | Out-Null } })
    $ctrl['Btn_RestoreBackup'].Add_Click({
        $ans = [System.Windows.MessageBox]::Show('Restore all settings from the latest DOBBEX HEX backup snapshot?', 'DOBBEX HEX - Confirm Restore', 'YesNo', 'Question')
        if ($ans -eq 'Yes') { & $runAction 'Restoring Last Backup...' { Restore-DobbexFromBackup | Out-Null } -RefreshAfter }
    })
    $ctrl['Btn_FactoryReset'].Add_Click({
        $ans = [System.Windows.MessageBox]::Show('Reset ALL DOBBEX HEX optimizations back to safe Windows 10 Factory Defaults?', 'DOBBEX HEX - Factory Reset', 'YesNo', 'Warning')
        if ($ans -eq 'Yes') { & $runAction 'Resetting to Windows 10 Defaults...' { Reset-DobbexWindowsDefaults } -RefreshAfter }
    })
    $ctrl['Btn_RunDismSfc'].Add_Click({ & $runAction 'Running DISM + SFC Windows Repair...' { Invoke-DobbexSystemRepair } })
    $ctrl['Btn_AuditStartup'].Add_Click({ & $runAction 'Auditing Startup Programs...' { Get-DobbexStartupAudit | Out-Null } })
    $ctrl['Btn_OpenLogs'].Add_Click({
        Initialize-DobbexFolders
        try { Start-Process -FilePath 'explorer.exe' -ArgumentList $Script:BaseDir } catch { }
    })
    $ctrl['Btn_RebootNow'].Add_Click({
        $ans = [System.Windows.MessageBox]::Show('Restart your computer now to apply all optimizations?', 'DOBBEX HEX - Restart PC', 'YesNo', 'Question')
        if ($ans -eq 'Yes') { Start-Process -FilePath 'shutdown.exe' -ArgumentList '/r /t 3' }
    })

    # Initial load when window renders
    $window.Add_ContentRendered({
        & $switchTab 'Page_Dashboard'
        Write-DobbexLog ("DOBBEX HEX v{0} launched ({1}) - Wi-Fi Protection Shield ACTIVE." -f $Script:AppVersion, $Script:AppWebsite) 'AI'
        & $refreshDashboard
        Set-DobbexProgress -Percent 100 -Status 'Hardware scan complete. Ready to optimize.'
    })

    [void]$window.ShowDialog()
    $Script:UiLogCallback  = $null
    $Script:UiProgCallback = $null
    $Script:UiPumpCallback = $null
    return $true
}

# ==============================================================================
# SECTION 7: NEON CYBER-HEX CONSOLE TUI FALLBACK (-CLI)
# ==============================================================================

function Show-DobbexCliHeader {
    Clear-Host
    try { $Host.UI.RawUI.WindowTitle = ("{0} v{1} | {2}" -f $Script:AppName, $Script:AppVersion, $Script:AppWebsite) } catch { }
    Write-Host ''
    Write-Host '   ____   ___  ____  ____  _______  __   _   _ _______  __' -ForegroundColor Cyan
    Write-Host '  |  _ \ / _ \| __ )| __ )| ____\ \/ /  | | | | ____\ \/ /' -ForegroundColor Cyan
    Write-Host '  | | | | | | |  _ \|  _ \|  _|  \  /   | |_| |  _|  \  / ' -ForegroundColor Magenta
    Write-Host '  | |_| | |_| | |_) | |_) | |___ /  \   |  _  | |___ /  \ ' -ForegroundColor Magenta
    Write-Host '  |____/ \___/|____/|____/|_____/_/\_\  |_| |_|_____/_/\_\' -ForegroundColor Cyan
    Write-Host ''
    Write-Host ("  {0}  |  v{1}  |  {2}" -f $Script:AppSubtitle, $Script:AppVersion, $Script:AppWebsite) -ForegroundColor White
    Write-Host '  ========================================================================' -ForegroundColor DarkCyan

    if ($null -ne $Script:SystemProfile -and $null -ne $Script:AiPlan) {
        $p = $Script:SystemProfile
        $a = $Script:AiPlan
        Write-Host ("  CPU   : {0} ({1}, {2}C/{3}T, {4})" -f $p.Cpu.DisplayName, $p.Cpu.GenLabel, $p.Cpu.Cores, $p.Cpu.Threads, $p.FormFactor) -ForegroundColor Cyan
        Write-Host ("  GPU   : {0} ({1} GB VRAM | MSI: {2} | HAGS: {3})" -f $p.PrimaryGpu.Name, $p.PrimaryGpu.VramGB, $(if ($p.PrimaryGpu.MsiEnabled) { 'ON' } else { 'OFF' }), $(if ($p.HagsEnabled) { 'ON' } else { 'OFF' })) -ForegroundColor Magenta
        Write-Host ("  RAM   : {0} GB ({1} MB Free) | Disk: {2} ({3} GB Free)" -f $p.RamTotalGB, $p.RamFreeMB, $p.DiskType, $p.DiskFreeGB) -ForegroundColor White
        Write-Host ("  NET   : {0} ({1})  [WI-FI PROTECTED]" -f $p.NetworkType, $p.NetworkName) -ForegroundColor Green
        Write-Host ("  AI    : [{0}] {1}  |  HEALTH SCORE: {2}/100" -f $a.ProfileBadge, $a.ProfileTitle, $a.HealthScore) -ForegroundColor Yellow
        Write-Host '  ========================================================================' -ForegroundColor DarkCyan
    }
    Write-Host ''
}

function Pause-DobbexCli {
    Write-Host ''
    Read-Host '  Press [ENTER] to continue' | Out-Null
}

function Start-DobbexConsoleTui {
    $Script:UiMode         = 'CLI'
    $Script:UiLogCallback  = $null
    $Script:UiProgCallback = $null
    $Script:UiPumpCallback = $null

    Get-DobbexSystemProfile | Out-Null
    Invoke-DobbexAiAnalysis -Profile $Script:SystemProfile | Out-Null

    while ($true) {
        Show-DobbexCliHeader
        Write-Host '  +----------------------------------------------------------------------+' -ForegroundColor DarkCyan
        Write-Host '  |  [1]  1-CLICK AI AUTO-OPTIMIZE (RECOMMENDED - HARDWARE ADAPTIVE)     |' -ForegroundColor Green
        Write-Host '  |  [2]  View Full AI Diagnosis & Bottleneck Report                     |' -ForegroundColor Cyan
        Write-Host '  +----------------------------------------------------------------------+' -ForegroundColor DarkCyan
        Write-Host '  |  [3]  CPU, Power Plan & Game Process Priority Booster                |' -ForegroundColor White
        Write-Host '  |  [4]  GPU, DirectX, MSI Mode, HAGS, MPO & Shader Cache Cleaner       |' -ForegroundColor White
        Write-Host '  |  [5]  RAM, Storage, Live RAM Purge & Deep Junk Cleaner               |' -ForegroundColor White
        Write-Host '  |  [6]  Network, Low-Ping & DNS Benchmark (Wi-Fi Protected)            |' -ForegroundColor White
        Write-Host '  |  [7]  Safe System Debloat, Privacy & Raw Input Latency               |' -ForegroundColor White
        Write-Host '  |  [8]  Smart Services Manager (Presets & Feature Toggles)             |' -ForegroundColor White
        Write-Host '  |  [9]  Repair, Diagnostics, Restore Point & Full Undo/Reset           |' -ForegroundColor Yellow
        Write-Host '  +----------------------------------------------------------------------+' -ForegroundColor DarkCyan
        Write-Host '  |  [R]  Re-Scan PC Hardware           [0]  Exit DOBBEX HEX             |' -ForegroundColor Gray
        Write-Host '  +----------------------------------------------------------------------+' -ForegroundColor DarkCyan
        Write-Host ''

        $sel = (Read-Host '  DOBBEX HEX > Select Option').Trim().ToUpper()

        switch ($sel) {
            '1' {
                Show-DobbexCliHeader
                Invoke-DobbexAiAutoOptimize | Out-Null
                Pause-DobbexCli
            }
            '2' {
                Show-DobbexCliHeader
                Write-Host '  --- DETECTED BOTTLENECKS ---' -ForegroundColor Yellow
                foreach ($b in $Script:AiPlan.Bottlenecks) { Write-Host ("  [!] {0}" -f $b) -ForegroundColor Yellow }
                Write-Host ''
                Write-Host '  --- AI TAILORED DECISIONS ---' -ForegroundColor Cyan
                foreach ($act in $Script:AiPlan.Actions) {
                    Write-Host ("  * [{0}] {1}" -f $act.Category, $act.Decision) -ForegroundColor White
                    Write-Host ("      -> {0}" -f $act.Reason) -ForegroundColor Gray
                }
                Pause-DobbexCli
            }
            '3' {
                Show-DobbexCliHeader
                Write-Host '  [1] Full Hardware-Aware CPU & Power Optimize' -ForegroundColor Cyan
                Write-Host '  [2] Activate DOBBEX Ultimate Gaming Power Plan Only' -ForegroundColor White
                Write-Host '  [3] Set Win32PrioritySeparation = 38 (Low Latency Gaming)' -ForegroundColor White
                Write-Host '  [4] Set Win32PrioritySeparation = 42 (Competitive Fixed)' -ForegroundColor White
                Write-Host '  [5] Boost Top 15 Competitive Games (Safe High Priority)' -ForegroundColor Green
                Write-Host '  [6] Boost Custom Game .EXE' -ForegroundColor White
                Write-Host '  [7] Revert Game Process Priorities' -ForegroundColor Yellow
                Write-Host '  [0] Back' -ForegroundColor Gray
                $c = (Read-Host '  CPU Menu >').Trim()
                if ($c -eq '1') { Invoke-DobbexCpuOptimize; Pause-DobbexCli }
                elseif ($c -eq '2') { Invoke-DobbexPowerPlan | Out-Null; Pause-DobbexCli }
                elseif ($c -eq '3') { Set-DobbexWin32Priority -Value 38; Pause-DobbexCli }
                elseif ($c -eq '4') { Set-DobbexWin32Priority -Value 42; Pause-DobbexCli }
                elseif ($c -eq '5') { Set-DobbexGamePriorities; Pause-DobbexCli }
                elseif ($c -eq '6') {
                    $g = Read-Host '  Enter game executable (e.g. cs2.exe)'
                    if ($g) { Set-DobbexGamePriorities -Executables @($g) }
                    Pause-DobbexCli
                }
                elseif ($c -eq '7') { Set-DobbexGamePriorities -Revert; Pause-DobbexCli }
            }
            '4' {
                Show-DobbexCliHeader
                Write-Host '  [1] Full Auto GPU & DirectX Optimize (NVIDIA / AMD / Intel)' -ForegroundColor Cyan
                Write-Host '  [2] Enable PCIe GPU MSI Interrupt Mode' -ForegroundColor Green
                Write-Host '  [3] Enable Game Mode & Disable Game DVR' -ForegroundColor White
                Write-Host '  [4] Enable HAGS  |  [5] Disable HAGS' -ForegroundColor White
                Write-Host '  [6] Disable MPO (Fix Stutter)  |  [7] Restore MPO' -ForegroundColor White
                Write-Host '  [8] Clean GPU & DirectX Shader Cache' -ForegroundColor Yellow
                Write-Host '  [0] Back' -ForegroundColor Gray
                $c = (Read-Host '  GPU Menu >').Trim()
                if ($c -eq '1') { Invoke-DobbexGpuOptimize; Pause-DobbexCli }
                elseif ($c -eq '2') { Enable-DobbexGpuMsiMode; Pause-DobbexCli }
                elseif ($c -eq '3') { Set-DobbexGameDvrAndMode -Optimize $true; Pause-DobbexCli }
                elseif ($c -eq '4') { Set-DobbexHags -Enable $true; Pause-DobbexCli }
                elseif ($c -eq '5') { Set-DobbexHags -Enable $false; Pause-DobbexCli }
                elseif ($c -eq '6') { Set-DobbexMpo -DisableMpo $true; Pause-DobbexCli }
                elseif ($c -eq '7') { Set-DobbexMpo -DisableMpo $false; Pause-DobbexCli }
                elseif ($c -eq '8') { Clear-DobbexShaderCache | Out-Null; Pause-DobbexCli }
            }
            '5' {
                Show-DobbexCliHeader
                Write-Host '  [1] AI Tier-Aware RAM & Storage Optimize' -ForegroundColor Cyan
                Write-Host '  [2] Instant Live RAM Purge (Free Standby Memory)' -ForegroundColor Green
                Write-Host '  [3] Deep Temp, Crash Dumps & Shader Cache Cleaner' -ForegroundColor White
                Write-Host '  [4] Deep Cleaner + Windows Update Download Cache' -ForegroundColor Yellow
                Write-Host '  [0] Back' -ForegroundColor Gray
                $c = (Read-Host '  RAM Menu >').Trim()
                if ($c -eq '1') { Invoke-DobbexRamStorageOptimize; Pause-DobbexCli }
                elseif ($c -eq '2') { Invoke-DobbexLiveRamClean | Out-Null; Pause-DobbexCli }
                elseif ($c -eq '3') { Invoke-DobbexJunkCleaner | Out-Null; Pause-DobbexCli }
                elseif ($c -eq '4') { Invoke-DobbexJunkCleaner -IncludeWindowsUpdateCache | Out-Null; Pause-DobbexCli }
            }
            '6' {
                Show-DobbexCliHeader
                Write-Host '  [WI-FI PROTECTION ACTIVE - Wi-Fi is NEVER disabled]' -ForegroundColor Green
                Write-Host '  [1] Run Low-Ping TCP, Nagle & NIC Power Optimizer' -ForegroundColor Cyan
                Write-Host '  [2] Benchmark Fastest Gaming DNS Providers' -ForegroundColor Green
                Write-Host '  [3] Set Cloudflare DNS (1.1.1.1)  |  [4] Set Google DNS (8.8.8.8)' -ForegroundColor White
                Write-Host '  [5] Set Quad9 DNS (9.9.9.9)       |  [6] Reset Auto DNS (DHCP)' -ForegroundColor White
                Write-Host '  [7] Live Ping & Jitter Test       |  [8] Repair Network & Wi-Fi Stack' -ForegroundColor Yellow
                Write-Host '  [0] Back' -ForegroundColor Gray
                $c = (Read-Host '  Network Menu >').Trim()
                if ($c -eq '1') { Invoke-DobbexNetworkOptimize; Pause-DobbexCli }
                elseif ($c -eq '2') { Test-DobbexDnsLatency | Out-Null; Pause-DobbexCli }
                elseif ($c -eq '3') { Set-DobbexDnsProvider -Provider Cloudflare; Pause-DobbexCli }
                elseif ($c -eq '4') { Set-DobbexDnsProvider -Provider Google; Pause-DobbexCli }
                elseif ($c -eq '5') { Set-DobbexDnsProvider -Provider Quad9; Pause-DobbexCli }
                elseif ($c -eq '6') { Set-DobbexDnsProvider -Provider AutoDHCP; Pause-DobbexCli }
                elseif ($c -eq '7') { Test-DobbexGamingPing; Pause-DobbexCli }
                elseif ($c -eq '8') { Repair-DobbexNetworkStack; Pause-DobbexCli }
            }
            '7' {
                Show-DobbexCliHeader
                Write-Host '  [1] Remove Safe Windows Bloatware (Keeps Store & Xbox)' -ForegroundColor Cyan
                Write-Host '  [2] Disable Telemetry, Ads & Edge Background' -ForegroundColor White
                Write-Host '  [3] Enable Telemetry Hosts Shield  |  [4] Remove Hosts Shield' -ForegroundColor White
                Write-Host '  [5] Optimize Raw 1:1 Mouse, Keyboard, USB & MMCSS' -ForegroundColor Green
                Write-Host '  [6] Optimize Input + FPS Visual Effects Trim' -ForegroundColor Green
                Write-Host '  [0] Back' -ForegroundColor Gray
                $c = (Read-Host '  Debloat Menu >').Trim()
                if ($c -eq '1') { Invoke-DobbexSafeDebloat | Out-Null; Pause-DobbexCli }
                elseif ($c -eq '2') { Invoke-DobbexTelemetryPrivacy; Pause-DobbexCli }
                elseif ($c -eq '3') { Add-DobbexTelemetryHosts | Out-Null; Pause-DobbexCli }
                elseif ($c -eq '4') { Remove-DobbexTelemetryHosts | Out-Null; Pause-DobbexCli }
                elseif ($c -eq '5') { Invoke-DobbexInputLatency; Pause-DobbexCli }
                elseif ($c -eq '6') { Invoke-DobbexInputLatency -IncludeVisuals; Pause-DobbexCli }
            }
            '8' {
                Show-DobbexCliHeader
                Write-Host '  [1] Safe Gaming Services Preset (Recommended)' -ForegroundColor Cyan
                Write-Host '  [2] Competitive Max FPS Services Preset' -ForegroundColor White
                Write-Host '  [3] Disable Windows Update   |  [4] Re-enable Windows Update' -ForegroundColor White
                Write-Host '  [5] Disable Xbox Services    |  [6] Re-enable Xbox Services' -ForegroundColor White
                Write-Host '  [7] Disable Print Spooler    |  [8] Re-enable Print Spooler' -ForegroundColor White
                Write-Host '  [9] Disable Bluetooth        |  [10] Re-enable Bluetooth' -ForegroundColor White
                Write-Host '  [11] Disable Remote Access   |  [12] Re-enable Remote Access' -ForegroundColor White
                Write-Host '  [13] Disable Windows Search  |  [14] Re-enable Windows Search' -ForegroundColor White
                Write-Host '  [15] Restore All Services to Windows 10 Defaults' -ForegroundColor Green
                Write-Host '  [0] Back' -ForegroundColor Gray
                $c = (Read-Host '  Services Menu >').Trim()
                if ($c -eq '1') { Invoke-DobbexServicesSafePreset; Pause-DobbexCli }
                elseif ($c -eq '2') { Invoke-DobbexServicesCompetitivePreset; Pause-DobbexCli }
                elseif ($c -eq '3') { Set-DobbexFeatureToggle -Feature WindowsUpdate -Enable $false; Pause-DobbexCli }
                elseif ($c -eq '4') { Set-DobbexFeatureToggle -Feature WindowsUpdate -Enable $true; Pause-DobbexCli }
                elseif ($c -eq '5') { Set-DobbexFeatureToggle -Feature Xbox -Enable $false; Pause-DobbexCli }
                elseif ($c -eq '6') { Set-DobbexFeatureToggle -Feature Xbox -Enable $true; Pause-DobbexCli }
                elseif ($c -eq '7') { Set-DobbexFeatureToggle -Feature Print -Enable $false; Pause-DobbexCli }
                elseif ($c -eq '8') { Set-DobbexFeatureToggle -Feature Print -Enable $true; Pause-DobbexCli }
                elseif ($c -eq '9') { Set-DobbexFeatureToggle -Feature Bluetooth -Enable $false; Pause-DobbexCli }
                elseif ($c -eq '10') { Set-DobbexFeatureToggle -Feature Bluetooth -Enable $true; Pause-DobbexCli }
                elseif ($c -eq '11') { Set-DobbexFeatureToggle -Feature RemoteAccess -Enable $false; Pause-DobbexCli }
                elseif ($c -eq '12') { Set-DobbexFeatureToggle -Feature RemoteAccess -Enable $true; Pause-DobbexCli }
                elseif ($c -eq '13') { Set-DobbexFeatureToggle -Feature WindowsSearch -Enable $false; Pause-DobbexCli }
                elseif ($c -eq '14') { Set-DobbexFeatureToggle -Feature WindowsSearch -Enable $true; Pause-DobbexCli }
                elseif ($c -eq '15') { Restore-DobbexDefaultServices; Pause-DobbexCli }
            }
            '9' {
                Show-DobbexCliHeader
                Write-Host '  [1] Create Windows System Restore Point' -ForegroundColor Green
                Write-Host '  [2] Restore Last DOBBEX HEX Backup Snapshot' -ForegroundColor Cyan
                Write-Host '  [3] Reset ALL Tweaks to Windows 10 Factory Defaults' -ForegroundColor Red
                Write-Host '  [4] Repair Corrupt Windows Files (DISM + SFC)' -ForegroundColor Yellow
                Write-Host '  [5] Audit Startup Programs' -ForegroundColor White
                Write-Host '  [0] Back' -ForegroundColor Gray
                $c = (Read-Host '  Repair Menu >').Trim()
                if ($c -eq '1') { New-DobbexRestorePoint -Description 'DOBBEX_HEX_ManualRestorePoint' | Out-Null; Pause-DobbexCli }
                elseif ($c -eq '2') { Restore-DobbexFromBackup | Out-Null; Pause-DobbexCli }
                elseif ($c -eq '3') { Reset-DobbexWindowsDefaults; Pause-DobbexCli }
                elseif ($c -eq '4') { Invoke-DobbexSystemRepair; Pause-DobbexCli }
                elseif ($c -eq '5') { Get-DobbexStartupAudit | Out-Null; Pause-DobbexCli }
            }
            'R' {
                Get-DobbexSystemProfile | Out-Null
                Invoke-DobbexAiAnalysis -Profile $Script:SystemProfile | Out-Null
            }
            '0' {
                Write-Host '  Exiting DOBBEX HEX. Stay fast, gamer!' -ForegroundColor Cyan
                break
            }
        }
        if ($sel -eq '0') { break }
    }
}

# ==============================================================================
# SECTION 8: MAIN ENTRYPOINT
# ==============================================================================

if (-not (Invoke-DobbexSelfElevate)) {
    return
}

Initialize-DobbexFolders

if ($AutoAI) {
    Get-DobbexSystemProfile | Out-Null
    Invoke-DobbexAiAnalysis -Profile $Script:SystemProfile | Out-Null
    Invoke-DobbexAiAutoOptimize | Out-Null
    return
}

if ($CLI) {
    Start-DobbexConsoleTui
    return
}

# Hybrid Default: Launch Dark Neon Cyber-Hex WPF GUI, auto-fallback to Console TUI if unavailable
$guiOk = Start-DobbexWpfGui
if (-not $guiOk) {
    Start-DobbexConsoleTui
}
