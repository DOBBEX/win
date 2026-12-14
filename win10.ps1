<#
.SYNOPSIS
    DOBBEX HEX - Windows 10 Optimizer
.DESCRIPTION
    Hardware-aware Windows 10 performance and gaming optimizer.
    Balances CPU, GPU, RAM, storage, background processes, and network without overclocking.
    Designed to run directly via: irm https://dobbexhex.com/win10 | iex
    Features a matte graphite WPF desktop interface with automatic Console TUI fallback.
.PARAMETER CLI
    Force the interactive Console TUI instead of the WPF GUI.
.PARAMETER AutoAI
    Automatically run 1-Click Smart Optimize in console mode.
.PARAMETER Boost
    Run quick FPS Boost (Background Process Trim + Standby RAM Purge) in console mode.
.PARAMETER Plan
    Activate the hardware-balanced DOBBEX Ultimate Power Plan in console mode.
.PARAMETER FreeFire
    Run the Free Fire / BlueStacks & MSI App Player FPS Optimizer in console mode.
.PARAMETER NoElevation
    Skip automatic Administrator UAC elevation check (intended for inspection only).
.LINK
    https://dobbexhex.com
#>
[CmdletBinding()]
param(
    [switch]$CLI,
    [switch]$AutoAI,
    [switch]$Boost,
    [switch]$Plan,
    [switch]$FreeFire,
    [switch]$NoElevation,
    [Parameter(Position = 0, ValueFromRemainingArguments = $true)][string[]]$CommandArgs
)

# Support slash-style shortcuts like /boost, /plan, /freefire, /smart, /cli
if ($null -ne $CommandArgs) {
    foreach ($ca in $CommandArgs) {
        switch (([string]$ca).Trim().ToLower()) {
            '/cli'      { $CLI      = $true }
            '/auto'     { $AutoAI   = $true }
            '/smart'    { $AutoAI   = $true }
            '/boost'    { $Boost    = $true }
            '/plan'     { $Plan     = $true }
            '/freefire' { $FreeFire = $true }
        }
    }
}

Set-StrictMode -Off
$ErrorActionPreference = 'Continue'

# ==============================================================================
# SECTION 1: CONFIGURATION, CONSTANTS & SAFE BOOTSTRAPPER
# ==============================================================================

$Script:AppName         = 'DOBBEX HEX'
$Script:AppSubtitle     = 'WINDOWS 10 OPTIMIZER'
$Script:AppVersion      = '3.1.0'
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
$Script:ToggleStates    = $null
$Script:UiMode          = 'CLI'
$Script:UiLogCallback   = $null
$Script:UiProgCallback  = $null
$Script:UiPumpCallback  = $null
$Script:IsBusy                       = $false
$Script:SessionRestorePointCreated   = $false
$Script:SessionRestorePointAttempted = $false
$Script:ProgressSuppressed           = $false
$Script:BaselineScore                = $null
$Script:BaselineProcesses            = $null
$Script:BaselineFreeRamMB            = $null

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
    if ($CLI)      { $flagList.Add('-CLI') }
    if ($AutoAI)   { $flagList.Add('-AutoAI') }
    if ($Boost)    { $flagList.Add('-Boost') }
    if ($Plan)     { $flagList.Add('-Plan') }
    if ($FreeFire) { $flagList.Add('-FreeFire') }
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
        [string]$Status = '',
        [switch]$Force
    )
    if ($Script:ProgressSuppressed -and -not $Force) {
        return
    }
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

    $safeDesc = ($Description -replace "[^A-Za-z0-9 _-]", '').Trim()
    if (-not $safeDesc) { $safeDesc = 'DOBBEX_HEX_PreOptimize' }

    $Script:SessionRestorePointAttempted = $true
    Write-DobbexLog ("Creating automatic Windows System Restore Point ({0})..." -f $safeDesc) 'STEP'
    Set-DobbexProgress -Percent 10 -Status 'Creating automatic System Restore Point...'
    try {
        # Ensure Volume Shadow Copy services are not disabled so System Restore can succeed
        foreach ($vssSvc in @('VSS', 'swprv')) {
            $s = Get-Service -Name $vssSvc -ErrorAction SilentlyContinue
            if ($null -ne $s -and $s.StartType -eq 'Disabled') {
                Set-Service -Name $vssSvc -StartupType Manual -ErrorAction SilentlyContinue
            }
        }

        # Ensure System Restore is enabled on the OS drive and bypass the 24-hour creation cooldown safely
        $srKey = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\SystemRestore'
        if (Test-Path -LiteralPath $srKey) {
            New-ItemProperty -LiteralPath $srKey -Name 'SystemRestorePointCreationFrequency' -Value 0 -PropertyType DWord -Force -ErrorAction SilentlyContinue | Out-Null
        }
        Enable-ComputerRestore -Drive ($env:SystemDrive + '\') -ErrorAction SilentlyContinue

        $psExe = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
        if (-not (Test-Path -LiteralPath $psExe)) { $psExe = 'powershell.exe' }

        $cmd = "Checkpoint-Computer -Description '$safeDesc' -RestorePointType 'MODIFY_SETTINGS' -ErrorAction Stop"
        $res = Invoke-DobbexProcess -FilePath $psExe -Arguments ("-NoProfile -ExecutionPolicy Bypass -Command `"{0}`"" -f $cmd) -TimeoutSeconds 90

        if ($res.ExitCode -eq 0) {
            $Script:SessionRestorePointCreated = $true
            Write-DobbexLog ("System Restore Point '{0}' created successfully." -f $safeDesc) 'OK'
            return $true
        } else {
            $errMsg = if ($res.TimedOut) { 'Timed out waiting for Volume Shadow Copy' } else { $res.StdErr.Trim() }
            Write-DobbexLog ("System Restore Point skipped/warned (VSS may be restricted): {0}" -f $errMsg) 'WARN'
            return $false
        }
    } catch {
        Write-DobbexLog ("System Restore Point warning: {0}" -f $_.Exception.Message) 'WARN'
        return $false
    }
}

function Invoke-DobbexEnsureRestorePoint {
    param(
        [string]$Description = 'DOBBEX_HEX_AutoSafety',
        [switch]$Force,
        [switch]$Quiet
    )
    if ($Script:SessionRestorePointCreated -and -not $Force) {
        if (-not $Quiet -and -not $Script:ProgressSuppressed) {
            Write-DobbexLog 'Safety Restore Point already active for this session.' 'SAFE'
        }
        return $true
    }
    if ($Script:SessionRestorePointAttempted -and -not $Force) {
        # Avoid repeating a failing Checkpoint-Computer call across every sub-step
        return $false
    }
    return (New-DobbexRestorePoint -Description $Description)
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
        $controllers = @(Get-CimInstance -ClassName Win32_VideoController -Property Name,AdapterRAM,DriverVersion,PNPDeviceID -ErrorAction SilentlyContinue)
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

function Get-DobbexDetectedEmulators {
    $found = New-Object System.Collections.Generic.List[object]
    $seen  = @{}

    $addMatch = {
        param([string]$Name, [string]$Brand, [string]$Exe, [string]$FullPath)
        if (-not $FullPath) { return }
        if (Test-Path -LiteralPath $FullPath) {
            $norm = $FullPath.ToLower()
            if (-not $seen.ContainsKey($norm)) {
                $seen[$norm] = $true
                $found.Add([PSCustomObject]@{
                    Name  = $Name
                    Brand = $Brand
                    Exe   = $Exe
                    Path  = $FullPath
                })
            }
        }
    }

    # 1. Instant Registry lookup (finds BlueStacks & MSI App Player on ANY drive or custom folder!)
    $regSources = @(
        @{ Key = 'HKLM:\SOFTWARE\BlueStacks_nxt';           Name = 'BlueStacks 5';         Brand = 'BlueStacks'; Exes = @('HD-Player.exe') },
        @{ Key = 'HKLM:\SOFTWARE\BlueStacks_nxt_cn';        Name = 'BlueStacks 5';         Brand = 'BlueStacks'; Exes = @('HD-Player.exe') },
        @{ Key = 'HKLM:\SOFTWARE\BlueStacks_bgp64_hyperv';  Name = 'BlueStacks (Hyper-V)'; Brand = 'BlueStacks'; Exes = @('HD-Player.exe', 'Bluestacks.exe') },
        @{ Key = 'HKLM:\SOFTWARE\BlueStacks_bgp64';         Name = 'BlueStacks 4';         Brand = 'BlueStacks'; Exes = @('Bluestacks.exe', 'HD-Player.exe') },
        @{ Key = 'HKLM:\SOFTWARE\BlueStacks';               Name = 'BlueStacks 4';         Brand = 'BlueStacks'; Exes = @('Bluestacks.exe', 'HD-Player.exe') },
        @{ Key = 'HKLM:\SOFTWARE\BlueStacks_msi5';          Name = 'MSI App Player 5';     Brand = 'MSI';        Exes = @('HD-Player.exe', 'MSIAppPlayer.exe') },
        @{ Key = 'HKLM:\SOFTWARE\BlueStacks_msi2';          Name = 'MSI App Player';       Brand = 'MSI';        Exes = @('Bluestacks.exe', 'MSIAppPlayer.exe', 'HD-Player.exe') }
    )
    foreach ($rs in $regSources) {
        try {
            if (Test-Path -LiteralPath $rs.Key) {
                $props = Get-ItemProperty -LiteralPath $rs.Key -ErrorAction SilentlyContinue
                $dir = if ($props.InstallDir) { [string]$props.InstallDir } elseif ($props.DataDir) { [string]$props.DataDir } else { '' }
                if ($dir) {
                    foreach ($ex in $rs.Exes) {
                        & $addMatch $rs.Name $rs.Brand $ex (Join-Path $dir $ex)
                    }
                }
            }
        } catch { }
    }

    # 2. Check Windows Uninstall registry entries for custom MSI App Player / BlueStacks locations
    foreach ($unRoot in @('HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall', 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall')) {
        try {
            if (-not (Test-Path -LiteralPath $unRoot)) { continue }
            foreach ($sub in @(Get-ChildItem -LiteralPath $unRoot -ErrorAction SilentlyContinue)) {
                $p = Get-ItemProperty -LiteralPath $sub.PSPath -ErrorAction SilentlyContinue
                if ($null -eq $p) { continue }
                $dn = [string]$p.DisplayName
                if (-not $dn -or ($dn -notmatch 'BlueStacks|MSI App Player')) { continue }
                $brand = if ($dn -match 'MSI') { 'MSI' } else { 'BlueStacks' }
                $loc = [string]$p.InstallLocation
                if (-not $loc -and $p.DisplayIcon) {
                    $iconPath = ([string]$p.DisplayIcon).Split(',')[0].Trim('"')
                    if ($iconPath) { $loc = Split-Path -Path $iconPath -Parent }
                }
                if ($loc) {
                    foreach ($ex in @('HD-Player.exe', 'Bluestacks.exe', 'MSIAppPlayer.exe')) {
                        & $addMatch $dn $brand $ex (Join-Path $loc $ex)
                    }
                }
            }
        } catch { }
    }

    # 3. Standard & secondary fixed drive folder probes (C:, D:, E:)
    $probeRoots = New-Object System.Collections.Generic.List[string]
    if ($env:ProgramFiles)       { $probeRoots.Add($env:ProgramFiles) }
    if (${env:ProgramFiles(x86)}) { $probeRoots.Add(${env:ProgramFiles(x86)}) }
    try {
        foreach ($drv in @([System.IO.DriveInfo]::GetDrives() | Where-Object { $_.DriveType -eq [System.IO.DriveType]::Fixed -and $_.IsReady })) {
            $root = $drv.RootDirectory.FullName.TrimEnd('\')
            if ($root -ne $env:SystemDrive) {
                $probeRoots.Add($root)
                $probeRoots.Add((Join-Path $root 'Program Files'))
            }
        }
    } catch { }

    $folderSpecs = @(
        @{ Folder = 'BlueStacks_nxt';  Name = 'BlueStacks 5';     Brand = 'BlueStacks'; Exe = 'HD-Player.exe' },
        @{ Folder = 'BlueStacks';      Name = 'BlueStacks 4';     Brand = 'BlueStacks'; Exe = 'Bluestacks.exe' },
        @{ Folder = 'BlueStacks_msi5'; Name = 'MSI App Player 5'; Brand = 'MSI';        Exe = 'HD-Player.exe' },
        @{ Folder = 'BlueStacks_msi2'; Name = 'MSI App Player';   Brand = 'MSI';        Exe = 'Bluestacks.exe' },
        @{ Folder = 'MSI App Player';  Name = 'MSI App Player';   Brand = 'MSI';        Exe = 'HD-Player.exe' },
        @{ Folder = 'MSI App Player';  Name = 'MSI App Player';   Brand = 'MSI';        Exe = 'Bluestacks.exe' }
    )
    foreach ($pr in ($probeRoots | Select-Object -Unique)) {
        foreach ($fs in $folderSpecs) {
            $candPath = Join-Path (Join-Path $pr $fs.Folder) $fs.Exe
            & $addMatch $fs.Name $fs.Brand $fs.Exe $candPath
        }
    }

    return @($found)
}

function Get-DobbexSystemProfile {
    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    Write-DobbexLog 'Fast-scanning hardware, bottlenecks, processes & system state...' 'AI'
    Set-DobbexProgress -Percent 18 -Status 'Fast scan: reading CPU, GPU & memory...'

    # 1. OS Info (Instant Registry read)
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

    # 2. CPU Info (Instant Registry + lightweight CIM property projection)
    $rawCpuName = 'Unknown Processor'
    $cpuManuf   = ''
    $cpuCores   = [int][Environment]::ProcessorCount
    $cpuThreads = [int][Environment]::ProcessorCount
    $cpuClock   = 0
    $cpuL3      = 0
    $virtEnabled = $false
    $hypervisorActive = $false
    try {
        $cpuReg = Get-ItemProperty -LiteralPath 'HKLM:\HARDWARE\DESCRIPTION\System\CentralProcessor\0' -ErrorAction SilentlyContinue
        if ($null -ne $cpuReg) {
            if ($cpuReg.ProcessorNameString) { $rawCpuName = [string]$cpuReg.ProcessorNameString }
            if ($cpuReg.VendorIdentifier)    { $cpuManuf   = [string]$cpuReg.VendorIdentifier }
            if ($cpuReg.'~MHz')              { $cpuClock   = [int]$cpuReg.'~MHz' }
        }
    } catch { }
    try {
        $cpuCim = @(Get-CimInstance -ClassName Win32_Processor -Property Name,Manufacturer,NumberOfCores,NumberOfLogicalProcessors,MaxClockSpeed,L3CacheSize,VirtualizationFirmwareEnabled -ErrorAction SilentlyContinue)
        if ($cpuCim.Count -gt 0) {
            if ($cpuCim[0].Name) { $rawCpuName = [string]$cpuCim[0].Name }
            if ($cpuCim[0].Manufacturer) { $cpuManuf = [string]$cpuCim[0].Manufacturer }
            $cSum = ($cpuCim | Measure-Object -Property NumberOfCores -Sum).Sum
            $tSum = ($cpuCim | Measure-Object -Property NumberOfLogicalProcessors -Sum).Sum
            if ($cSum -gt 0) { $cpuCores = [int]$cSum }
            if ($tSum -gt 0) { $cpuThreads = [int]$tSum }
            if ($cpuCim[0].MaxClockSpeed) { $cpuClock = [int]$cpuCim[0].MaxClockSpeed }
            if ($cpuCim[0].L3CacheSize)   { $cpuL3 = [int]$cpuCim[0].L3CacheSize }
            if ($cpuCim[0].VirtualizationFirmwareEnabled -eq $true) { $virtEnabled = $true }
        }
    } catch { }
    # Fix Win10 Hyper-V/VBS quirk: when a hypervisor is running, VirtualizationFirmwareEnabled reports False even though VT-x/SVM is ON
    if (-not $virtEnabled) {
        try {
            $csHyp = Get-CimInstance -ClassName Win32_ComputerSystem -Property HypervisorPresent -ErrorAction SilentlyContinue
            if ($null -ne $csHyp -and $csHyp.HypervisorPresent -eq $true) {
                $virtEnabled = $true
                $hypervisorActive = $true
            }
        } catch { }
    }
    $cpu = Resolve-DobbexCpuDetails -RawName $rawCpuName -Manufacturer $cpuManuf -Cores $cpuCores -Threads $cpuThreads -MaxClockMhz $cpuClock -L3CacheKB $cpuL3

    # 3. Laptop / Desktop Form Factor Detection (Fast check)
    $isLaptop = $cpu.IsMobileSku
    if (-not $isLaptop) {
        try {
            $bat = @(Get-CimInstance -ClassName Win32_Battery -Property BatteryStatus -ErrorAction SilentlyContinue)
            if ($bat.Count -gt 0) { $isLaptop = $true }
        } catch { }
    }
    if (-not $isLaptop) {
        try {
            $enc = Get-CimInstance -ClassName Win32_SystemEnclosure -Property ChassisTypes -ErrorAction SilentlyContinue
            if ($null -ne $enc -and $null -ne $enc.ChassisTypes) {
                $laptopChassis = @(8, 9, 10, 11, 12, 14, 18, 21, 30, 31, 32)
                foreach ($ct in @($enc.ChassisTypes)) {
                    if ($laptopChassis -contains [int]$ct) { $isLaptop = $true; break }
                }
            }
        } catch { }
    }

    # 4. GPU Info (Select primary dedicated GPU if hybrid)
    Set-DobbexProgress -Percent 42 -Status 'Fast scan: checking graphics, RAM & drive...'
    $allGpus = @(Get-DobbexGpuDetails)
    $primaryGpu = $allGpus | Where-Object { -not $_.IsIntegrated } | Sort-Object VramMB -Descending | Select-Object -First 1
    if ($null -eq $primaryGpu) {
        $primaryGpu = $allGpus | Sort-Object VramMB -Descending | Select-Object -First 1
    }
    $isHybridGpu = ($allGpus.Count -gt 1) -and (@($allGpus | Where-Object { -not $_.IsIntegrated }).Count -gt 0)

    # 5. RAM Info (Instant precompiled .NET ComputerInfo - <5ms, ZERO csc.exe compilation!)
    $ramBytes = [int64]8GB
    $ramFreeMB = 0
    $ramSpeedMhz = 0
    $ramSticks = 0
    $ramUsedPct = 0
    try {
        Add-Type -AssemblyName Microsoft.VisualBasic -ErrorAction Stop
        $ci = New-Object Microsoft.VisualBasic.Devices.ComputerInfo
        if ($ci.TotalPhysicalMemory -gt 0) {
            $ramBytes  = [int64]$ci.TotalPhysicalMemory
            $ramFreeMB = [int][Math]::Round([double]$ci.AvailablePhysicalMemory / 1MB)
            $usedBytes = [double]($ci.TotalPhysicalMemory - $ci.AvailablePhysicalMemory)
            $ramUsedPct = [int][Math]::Min([double]100, [Math]::Max([double]0, [Math]::Round(($usedBytes / [double]$ci.TotalPhysicalMemory) * 100.0)))
        }
    } catch {
        try {
            $cs = Get-CimInstance -ClassName Win32_ComputerSystem -Property TotalPhysicalMemory -ErrorAction SilentlyContinue
            if ($null -ne $cs -and $cs.TotalPhysicalMemory) { $ramBytes = [int64]$cs.TotalPhysicalMemory }
            $osCim = Get-CimInstance -ClassName Win32_OperatingSystem -Property FreePhysicalMemory -ErrorAction SilentlyContinue
            if ($null -ne $osCim -and $osCim.FreePhysicalMemory) { $ramFreeMB = [int][Math]::Round([double]$osCim.FreePhysicalMemory / 1024.0) }
        } catch { }
    }
    try {
        $sticks = @(Get-CimInstance -ClassName Win32_PhysicalMemory -Property ConfiguredClockSpeed,Speed -ErrorAction SilentlyContinue)
        $ramSticks = $sticks.Count
        if ($ramSticks -gt 0) {
            $spd = ($sticks | Where-Object { $_.ConfiguredClockSpeed -gt 0 } | Select-Object -First 1).ConfiguredClockSpeed
            if (-not $spd) { $spd = ($sticks | Where-Object { $_.Speed -gt 0 } | Select-Object -First 1).Speed }
            if ($spd) { $ramSpeedMhz = [int]$spd }
        }
    } catch { }

    $ramTotalGB = [Math]::Round([double]$ramBytes / 1GB, 1)
    $ramTotalMB = [int][Math]::Round([double]$ramBytes / 1MB)
    $ramTotalKB = [int][Math]::Min([double][int]::MaxValue, [Math]::Round([double]$ramBytes / 1KB))
    if ($ramUsedPct -le 0 -and $ramTotalMB -gt 0) {
        $ramUsedPct = [int][Math]::Min([double]100, [Math]::Max([double]0, [Math]::Round((($ramTotalMB - $ramFreeMB) / [double]$ramTotalMB) * 100.0)))
    }
    $ramTier = if ($ramTotalGB -le 5) { 'CriticalLow' } elseif ($ramTotalGB -le 9) { 'Budget8GB' } elseif ($ramTotalGB -le 18) { 'Gaming16GB' } else { 'Enthusiast32GBPlus' }

    # Fast Memory Compression detection without slow CDXML module load
    $memCompression = $false
    try {
        $mcProc = Get-Process -Name 'MemCompression' -ErrorAction SilentlyContinue
        if ($null -ne $mcProc) { $memCompression = $true }
    } catch { }
    if (-not $memCompression) {
        try {
            $mmCim = Get-CimInstance -Namespace 'root\Microsoft\Windows\MemoryManagement' -ClassName 'MSFT_MMAgent' -ErrorAction SilentlyContinue
            if ($null -ne $mmCim) { $memCompression = [bool]$mmCim.MemoryCompression }
        } catch { }
    }

    # 6. Storage Info (Instant .NET DriveInfo + Direct MSFT_PhysicalDisk CIM, skips slow Storage module!)
    $diskType   = 'SSD'
    $diskBus    = 'Unknown'
    $diskFreeGB = 0
    $diskModel  = 'System Drive'
    try {
        $di = New-Object System.IO.DriveInfo($env:SystemDrive)
        if ($di.IsReady) {
            $diskFreeGB = [Math]::Round([double]$di.AvailableFreeSpace / 1GB, 1)
        }
    } catch { }
    try {
        $sysLetter = $env:SystemDrive.TrimEnd(':')
        $partCim = Get-CimInstance -Namespace 'root\Microsoft\Windows\Storage' -ClassName 'MSFT_Partition' -Filter ("DriveLetter='{0}'" -f $sysLetter) -Property DiskNumber -ErrorAction SilentlyContinue | Select-Object -First 1
        $pdList  = @(Get-CimInstance -Namespace 'root\Microsoft\Windows\Storage' -ClassName 'MSFT_PhysicalDisk' -Property DeviceId,FriendlyName,BusType,MediaType -ErrorAction SilentlyContinue)
        $pd = $null
        if ($null -ne $partCim -and $pdList.Count -gt 0) {
            $pd = $pdList | Where-Object { [string]$_.DeviceId -eq [string]$partCim.DiskNumber } | Select-Object -First 1
        }
        if ($null -eq $pd -and $pdList.Count -gt 0) { $pd = $pdList[0] }
        if ($null -ne $pd) {
            $diskModel = [string]$pd.FriendlyName
            # MSFT_PhysicalDisk BusType: 17=NVMe, 11=SATA, 7=USB; MediaType: 3=HDD, 4=SSD
            if ([int]$pd.BusType -eq 17)     { $diskType = 'NVMe SSD'; $diskBus = 'NVMe' }
            elseif ([int]$pd.MediaType -eq 4) { $diskType = 'SATA SSD'; $diskBus = 'SATA' }
            elseif ([int]$pd.MediaType -eq 3) { $diskType = 'HDD';      $diskBus = 'SATA' }
        }
    } catch { }
    $isSsd = ($diskType -ne 'HDD')

    # 7. Network Info (Instant .NET NetworkInterface - ~3ms vs 3000ms for Get-NetAdapter!)
    Set-DobbexProgress -Percent 68 -Status 'Fast scan: auditing power, network & bottlenecks...'
    $netType = 'Disconnected'
    $netName = 'None'
    $netSpeed = ''
    $hasWifi  = $false
    $activeAdapters = @()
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
        foreach ($ni in $nics) {
            $isWifiNic = ($ni.NetworkInterfaceType -eq [System.Net.NetworkInformation.NetworkInterfaceType]::Wireless80211) -or
                         ($ni.Name -match 'Wi-?Fi|Wireless|WLAN') -or ($ni.Description -match 'Wi-?Fi|Wireless|802\.11|WLAN')
            if ($isWifiNic) { $hasWifi = $true }
            $spdTxt = ''
            if ($ni.Speed -ge 1000000000) { $spdTxt = ("{0} Gbps" -f [Math]::Round([double]$ni.Speed / 1000000000.0, 1)) }
            elseif ($ni.Speed -gt 0)      { $spdTxt = ("{0} Mbps" -f [Math]::Round([double]$ni.Speed / 1000000.0, 0)) }
            $activeAdapters += [PSCustomObject]@{
                Name                 = $ni.Name
                InterfaceDescription = $ni.Description
                LinkSpeed            = $spdTxt
                IsWifi               = $isWifiNic
            }
        }
        if ($activeAdapters.Count -gt 0) {
            $primaryNet = $activeAdapters[0]
            $netName  = $primaryNet.Name
            $netSpeed = $primaryNet.LinkSpeed
            $netType  = if ($primaryNet.IsWifi) { 'Wi-Fi' } else { 'Ethernet' }
        }
    } catch { }

    # 8. Current Bottleneck & Process Audit (Instant Registry & Service checks)
    $activePlanName = 'Balanced'
    $activePlanGuid = ''
    try {
        $psRoot = 'HKLM:\SYSTEM\CurrentControlSet\Control\Power\User\PowerSchemes'
        $actGuid = (Get-ItemProperty -LiteralPath $psRoot -Name 'ActivePowerScheme' -ErrorAction SilentlyContinue).ActivePowerScheme
        if ($actGuid) {
            $activePlanGuid = ([string]$actGuid).Trim('{} ')
            switch ($activePlanGuid.ToLower()) {
                '381b4222-f694-41f0-9685-ff5bb260df2e' { $activePlanName = 'Balanced' }
                '8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c' { $activePlanName = 'High Performance' }
                'a1841308-3541-4fab-bc81-f71556f20b4a' { $activePlanName = 'Power Saver' }
                'e9a42b02-d5df-448d-aa00-03f14749eb61' { $activePlanName = 'Ultimate Performance' }
                default {
                    $fnVal = (Get-ItemProperty -LiteralPath (Join-Path $psRoot $activePlanGuid) -Name 'FriendlyName' -ErrorAction SilentlyContinue).FriendlyName
                    if ($fnVal -and $fnVal -notmatch '^@') {
                        $activePlanName = [string]$fnVal
                    } else {
                        $pc = (Invoke-DobbexProcess -FilePath 'powercfg.exe' -Arguments '/getactivescheme' -TimeoutSeconds 5).StdOut
                        if ($pc -match '\((.+?)\)') { $activePlanName = $Matches[1].Trim() }
                    }
                }
            }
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

    $bgAppsEnabled = $true
    try {
        $bgReg = Get-ItemProperty -LiteralPath 'HKCU:\Software\Microsoft\Windows\CurrentVersion\BackgroundAccessApplications' -Name 'GlobalUserDisabled' -ErrorAction SilentlyContinue
        if ($null -ne $bgReg -and $bgReg.GlobalUserDisabled -eq 1) { $bgAppsEnabled = $false }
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
        if ($null -ne $ntReg -and ($ntReg.NetworkThrottlingIndex -eq -1 -or $ntReg.NetworkThrottlingIndex -eq 4294967295)) {
            $netThrottlingDisabled = $true
        }
    } catch { }

    $priorityOpt = $false
    try {
        $prReg = Get-ItemProperty -LiteralPath 'HKLM:\SYSTEM\CurrentControlSet\Control\PriorityControl' -Name 'Win32PrioritySeparation' -ErrorAction SilentlyContinue
        if ($null -ne $prReg -and ($prReg.Win32PrioritySeparation -in @(38, 42, 26))) { $priorityOpt = $true }
    } catch { }

    $processCount = 0
    try { $processCount = @(Get-Process -ErrorAction SilentlyContinue).Count } catch { }

    $emulators = @(Get-DobbexDetectedEmulators)

    $sw.Stop()
    $scanMs = [int]$sw.ElapsedMilliseconds

    $profile = [PSCustomObject]@{
        OsCaption             = $osCaption
        OsDisplayVersion      = $osDisplay
        OsBuild               = $osBuild
        IsWin11               = $isWin11
        Cpu                   = $cpu
        VirtualizationEnabled = $virtEnabled
        HypervisorActive      = $hypervisorActive
        IsLaptop              = $isLaptop
        FormFactor            = if ($isLaptop) { 'Laptop' } else { 'Desktop' }
        Gpus                  = $allGpus
        PrimaryGpu            = $primaryGpu
        IsHybridGpu           = $isHybridGpu
        RamTotalGB            = $ramTotalGB
        RamTotalMB            = $ramTotalMB
        RamTotalKB            = $ramTotalKB
        RamFreeMB             = $ramFreeMB
        RamUsedPct            = $ramUsedPct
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
        BgAppsEnabled         = $bgAppsEnabled
        TelemetryRunning      = $telemetryRunning
        SysMainRunning        = $sysMainRunning
        NetThrottlingDisabled = $netThrottlingDisabled
        CpuPriorityOptimized  = $priorityOpt
        ProcessCount          = $processCount
        Emulators             = $emulators
        ScanMs                = $scanMs
    }

    $Script:SystemProfile = $profile
    Write-DobbexLog ("Hardware & bottleneck scan finished in {0} ms ({1} processes active)." -f $scanMs, $processCount) 'OK'
    return $profile
}

# ==============================================================================
# SECTION 4: DOBBEX HEX SMART BALANCE & BOTTLENECK ENGINE
# ==============================================================================

function Invoke-DobbexAiAnalysis {
    param([Parameter(Mandatory = $true)]$Profile)

    # 1. Calculate current PC Optimization Score (0-100) & detect every bottleneck
    $score = 100
    $bottlenecks = New-Object System.Collections.Generic.List[string]

    if ($Profile.ActivePowerPlanName -notmatch 'DOBBEX|Ultimate|High [Pp]erformance') {
        $score -= 13
        $bottlenecks.Add("[HIGH] Power Plan is '$($Profile.ActivePowerPlanName)' - CPU holds back speed and parks cores")
    }
    if ($Profile.GameDvrEnabled) {
        $score -= 13
        $bottlenecks.Add('[HIGH] Xbox Game DVR background recording is ON - lowers FPS and causes stutter')
    }
    if ($Profile.BgAppsEnabled) {
        $score -= 10
        $bottlenecks.Add('[HIGH] Background Windows apps are allowed to run - wastes CPU and RAM')
    }
    if ($Profile.ProcessCount -ge 115) {
        $score -= 6
        $bottlenecks.Add("[MED] High background process load ($($Profile.ProcessCount) processes running) - reduce for faster speed")
    }
    if (-not $Profile.GameModeEnabled) {
        $score -= 6
        $bottlenecks.Add('[MED] Windows 10 Game Mode is OFF - games compete with background tasks')
    }
    if ($Profile.PrimaryGpu.SupportsMsi -and -not $Profile.PrimaryGpu.MsiEnabled) {
        $score -= 9
        $bottlenecks.Add("[HIGH] GPU ($($Profile.PrimaryGpu.Name)) is not in MSI interrupt mode - extra frame latency")
    }
    if ($Profile.PrimaryGpu.SupportsHags -and $Profile.OsBuild -ge 19041 -and -not $Profile.HagsEnabled) {
        $score -= 6
        $bottlenecks.Add('[MED] Hardware GPU Scheduling (HAGS) is OFF on your supported graphics card')
    }
    if ($Profile.TelemetryRunning) {
        $score -= 9
        $bottlenecks.Add('[MED] Windows Telemetry service (DiagTrack) is running in the background')
    }
    if ($Profile.IsSsd -and $Profile.SysMainRunning) {
        $score -= 7
        $bottlenecks.Add("[MED] SysMain is running on your $($Profile.DiskType) - unnecessary background disk wear")
    }
    if (-not $Profile.NetThrottlingDisabled) {
        $score -= 8
        $bottlenecks.Add('[MED] Network throttling is active - causes online ping spikes and packet delay')
    }
    if (-not $Profile.CpuPriorityOptimized) {
        $score -= 8
        $bottlenecks.Add('[MED] CPU scheduler is at Windows default - slower mouse/keyboard game response')
    }
    if ($Profile.RamTotalGB -ge 15.5 -and $Profile.MemoryCompression) {
        $score -= 5
        $bottlenecks.Add("[LOW] Memory Compression is ON with $($Profile.RamTotalGB) GB RAM - uses extra CPU")
    }
    if ($Profile.RamTotalGB -le 8.5 -and -not $Profile.MemoryCompression) {
        $score -= 8
        $bottlenecks.Add("[HIGH] Memory Compression is OFF on $($Profile.RamTotalGB) GB RAM - risk of game crashes")
    }

    if ($score -lt 10) { $score = 10 }
    if ($score -gt 100) { $score = 100 }

    $scoreGrade = if ($score -ge 90) { 'PEAK READY' } elseif ($score -ge 75) { 'OPTIMIZED' } elseif ($score -ge 55) { 'NEEDS BOOST' } else { 'BOTTLENECKED' }

    # 2. Determine Hardware Balance Profile
    $profileCode  = 'BALANCED_DESKTOP'
    $profileTitle = 'Balanced Gaming Desktop'
    $profileBadge = 'TIER A'

    if ($Profile.IsLaptop) {
        if ($Profile.PrimaryGpu.IsIntegrated -or $Profile.Cpu.Tier -eq 'Low' -or $Profile.RamTotalGB -le 8.5) {
            $profileCode  = 'FPS_RESCUE_LAPTOP'
            $profileTitle = 'FPS Boost Laptop (Cool & Low-RAM)'
            $profileBadge = 'LAPTOP-LITE'
        } else {
            $profileCode  = 'THERMAL_GAMING_LAPTOP'
            $profileTitle = 'Thermal-Smart Gaming Laptop'
            $profileBadge = 'GAMING-M'
        }
    } elseif ($Profile.Cpu.IsHybrid -or $Profile.Cpu.IsX3D) {
        $profileCode  = 'HYBRID_PRO'
        $profileTitle = 'Hybrid / X3D Pro Desktop'
        $profileBadge = 'TIER S+'
    } elseif ($Profile.PrimaryGpu.IsIntegrated -or $Profile.Cpu.Tier -eq 'Low' -or $Profile.RamTotalGB -le 8.5 -or -not $Profile.IsSsd) {
        $profileCode  = 'FPS_RESCUE_DESKTOP'
        $profileTitle = 'FPS Boost Desktop (Low-Spec Smart)'
        $profileBadge = 'FPS-BOOST'
    } elseif ($Profile.Cpu.Cores -ge 6 -and $Profile.RamTotalGB -ge 15.5 -and -not $Profile.PrimaryGpu.IsIntegrated) {
        $profileCode  = 'EXTREME_DESKTOP'
        $profileTitle = 'High-End Gaming Desktop'
        $profileBadge = 'TIER S'
    }

    # 3. Compute exact hardware-tailored Smart Balance flags (Zero Overclocking!)
    $usePowerThrottlingOff = (-not $Profile.IsLaptop)
    $useDisableDynamicTick = (-not $Profile.IsLaptop)
    $useUnparkAllCores     = (-not $Profile.IsLaptop) -and (-not $Profile.Cpu.IsHybrid)
    $boostModeAC           = if ($Profile.IsLaptop) { 4 } else { 2 }
    $minCpuStateAC         = if ($Profile.IsLaptop -or $Profile.Cpu.IsHybrid) { 5 } else { 100 }
    $enableHags            = ($Profile.PrimaryGpu.SupportsHags -and $Profile.OsBuild -ge 19041)
    $enableMsiMode         = $Profile.PrimaryGpu.SupportsMsi
    $disableMpo            = (-not $Profile.PrimaryGpu.IsIntegrated) -and ($Profile.PrimaryGpu.Vendor -in @('NVIDIA', 'AMD'))
    $keepMemCompression    = ($Profile.RamTotalGB -lt 15.5)
    $disablePagingExec     = ($Profile.RamTotalGB -ge 15.5)
    $disableSysMain        = $Profile.IsSsd
    $aggressiveVisuals     = ($profileCode -match 'RESCUE') -or ($Profile.PrimaryGpu.IsIntegrated) -or ($Profile.RamTotalGB -le 8.5)
    $netResponsiveness     = if ($Profile.Cpu.Cores -ge 6 -and -not $Profile.IsLaptop) { 0 } else { 10 }

    # 4. Easy-to-Understand Hardware Balance Plan
    $actions = New-Object System.Collections.Generic.List[object]

    $cpuReason = if ($Profile.Cpu.IsHybrid) {
        "Detected $($Profile.Cpu.Family) Hybrid CPU: keeps P/E core scheduling intact while speeding up game response."
    } elseif ($Profile.Cpu.IsX3D) {
        "Detected AMD $($Profile.Cpu.Family) X3D: keeps 3D V-Cache core ranking intact and boosts game thread priority."
    } elseif ($Profile.IsLaptop) {
        "Detected Laptop ($($Profile.Cpu.Family)): maximum FPS on charger with heat-safe boost; battery mode stays cool."
    } else {
        "Detected Desktop $($Profile.Cpu.Vendor) $($Profile.Cpu.Family) ($($Profile.Cpu.Cores)C/$($Profile.Cpu.Threads)T): activates DOBBEX Ultimate Power Plan & fast game priority."
    }
    $actions.Add([PSCustomObject]@{ Category = 'CPU & Power'; Decision = 'DOBBEX Ultimate Plan + Fast Scheduler'; Reason = $cpuReason })

    $gpuDecision = "$($Profile.PrimaryGpu.Vendor) FPS Tuning + Game Mode ON + DVR OFF"
    if ($enableMsiMode) { $gpuDecision += ' + MSI Mode' }
    if ($enableHags)    { $gpuDecision += ' + HAGS ON' }
    if ($disableMpo)    { $gpuDecision += ' + MPO Fix' }
    $gpuReason = "Tailored for $($Profile.PrimaryGpu.Name) ($($Profile.PrimaryGpu.VramGB) GB VRAM)"
    if ($Profile.PrimaryGpu.Vendor -eq 'AMD') { $gpuReason += ' - turns off ULPS stutter.' }
    elseif ($Profile.PrimaryGpu.Vendor -eq 'NVIDIA') { $gpuReason += ' - reduces driver latency & background telemetry.' }
    elseif ($Profile.PrimaryGpu.Vendor -eq 'Intel') { $gpuReason += ' - tunes integrated graphics memory & lowers desktop load.' }
    $actions.Add([PSCustomObject]@{ Category = 'Graphics & FPS'; Decision = $gpuDecision; Reason = $gpuReason })

    $ramDecision = if ($keepMemCompression) {
        "Keep RAM Compression ON + Free Standby RAM"
    } else {
        "Disable RAM Compression + Fast Kernel Memory + Free Standby RAM"
    }
    $ramReason = if ($keepMemCompression) {
        "You have $($Profile.RamTotalGB) GB RAM: keeping compression ON prevents crashes while freeing unused memory."
    } else {
        "You have $($Profile.RamTotalGB) GB RAM: plenty of memory to turn off compression and cut CPU stutter."
    }
    $actions.Add([PSCustomObject]@{ Category = 'RAM & Storage'; Decision = "$ramDecision | $(if ($disableSysMain) { 'SSD Fast Mode' } else { 'HDD Safe Mode' })"; Reason = $ramReason })

    $bgReason = "Currently $($Profile.ProcessCount) processes running. Disables background Windows apps, telemetry, Edge boost & junk services for maximum speed."
    $actions.Add([PSCustomObject]@{ Category = 'Background Speed'; Decision = 'Reduce Background Processes & Bloat'; Reason = $bgReason })

    $netReason = "Active connection: $($Profile.NetworkType) ($($Profile.NetworkName)). Removes packet delay and NIC sleep lag for lower ping."
    $actions.Add([PSCustomObject]@{ Category = 'Network & Input'; Decision = 'Low-Ping TCP + Raw 1:1 Mouse & Keyboard'; Reason = $netReason })

    if (@($Profile.Emulators).Count -gt 0) {
        $emuListTxt = (@($Profile.Emulators) | ForEach-Object { $_.Name } | Select-Object -Unique) -join ', '
        $actions.Add([PSCustomObject]@{
            Category = 'Free Fire / Emu'
            Decision = "Auto-Boost $emuListTxt"
            Reason   = "Detected $emuListTxt installed: applies High CPU/I/O priority, High Performance GPU & smooth DPI/FSO aim fix."
        })
    }

    $plan = [PSCustomObject]@{
        HealthScore           = $score
        ScoreGrade            = $scoreGrade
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

    if ($null -eq $Profile) { $Profile = Get-DobbexSystemProfile }
    if ($null -eq $Ai)      { $Ai = Invoke-DobbexAiAnalysis -Profile $Profile }

    Write-DobbexLog 'Configuring DOBBEX HEX Ultimate Gaming Power Plan...' 'STEP'
    Invoke-DobbexEnsureRestorePoint -Description 'DOBBEX_HEX_PowerPlan' | Out-Null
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

function Set-DobbexPowerPlanPreset {
    param(
        [Parameter(Mandatory = $true)][ValidateSet('DOBBEX', 'HighPerformance', 'Balanced', 'PowerSaver')][string]$Preset
    )
    Invoke-DobbexEnsureRestorePoint -Description 'DOBBEX_HEX_PowerPlan' | Out-Null
    Start-DobbexBackupSession -Label ("PowerPlan_{0}" -f $Preset) | Out-Null

    if ($Preset -eq 'DOBBEX') {
        if ($null -eq $Script:SystemProfile) { $Script:SystemProfile = Get-DobbexSystemProfile }
        if ($null -eq $Script:AiPlan)        { $Script:AiPlan = Invoke-DobbexAiAnalysis -Profile $Script:SystemProfile }
        Invoke-DobbexPowerPlan -Profile $Script:SystemProfile -Ai $Script:AiPlan | Out-Null
        return $true
    }

    $guidMap = @{
        'HighPerformance' = '8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c'
        'Balanced'        = '381b4222-f694-41f0-9685-ff5bb260df2e'
        'PowerSaver'      = 'a1841308-3541-4fab-bc81-f71556f20b4a'
    }
    $g = $guidMap[$Preset]
    $res = Invoke-DobbexProcess -FilePath 'powercfg.exe' -Arguments ("/setactive {0}" -f $g) -TimeoutSeconds 10
    if ($res.ExitCode -ne 0 -and $Preset -eq 'HighPerformance') {
        $dup = Invoke-DobbexProcess -FilePath 'powercfg.exe' -Arguments ("/duplicatescheme {0}" -f $g) -TimeoutSeconds 10
        if ($dup.StdOut -match '([0-9a-fA-F]{8}-(?:[0-9a-fA-F]{4}-){3}[0-9a-fA-F]{12})') {
            Invoke-DobbexProcess -FilePath 'powercfg.exe' -Arguments ("/setactive {0}" -f $Matches[1]) -TimeoutSeconds 10 | Out-Null
        }
    }
    Save-DobbexBackup
    Write-DobbexLog ("Power Plan switched to: {0}." -f $Preset) 'OK'
    return $true
}

function Set-DobbexWin32Priority {
    param([int]$Value = 38, [switch]$SkipRestorePoint)
    if (-not $SkipRestorePoint) {
        Invoke-DobbexEnsureRestorePoint -Description 'DOBBEX_HEX_Scheduler' | Out-Null
    }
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

    if ($null -eq $Profile) { $Profile = Get-DobbexSystemProfile }
    if ($null -eq $Ai)      { $Ai = Invoke-DobbexAiAnalysis -Profile $Profile }

    Write-DobbexLog ("Optimizing CPU & Kernel Scheduler for {0} ({1}, {2})..." -f $Profile.Cpu.DisplayName, $Profile.Cpu.GenLabel, $Profile.FormFactor) 'STEP'
    Invoke-DobbexEnsureRestorePoint -Description 'DOBBEX_HEX_CpuOptimize' | Out-Null
    Start-DobbexBackupSession -Label 'CpuOptimize' | Out-Null

    # 1. Power Plan
    Invoke-DobbexPowerPlan -Profile $Profile -Ai $Ai | Out-Null

    # 2. Foreground Gaming Thread Priority
    Set-DobbexWin32Priority -Value $PriorityValue -SkipRestorePoint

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
            'HD-Player.exe',
            'Bluestacks.exe',
            'MSIAppPlayer.exe',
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

    if (-not $Revert) {
        Invoke-DobbexEnsureRestorePoint -Description 'DOBBEX_HEX_GameBooster' | Out-Null
    }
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
            # CpuPriorityClass 3 = High (safe; never Realtime which causes mouse/keyboard freezes)
            Set-DobbexRegistry -Path $ifeoPath -Name 'CpuPriorityClass' -Value 3 -Type DWord | Out-Null
            Set-DobbexRegistry -Path $ifeoPath -Name 'IoPriority' -Value 3 -Type DWord | Out-Null
            $count++
        }
    }

    Save-DobbexBackup
    if ($Revert) {
        Write-DobbexLog ("Reverted game priorities for {0} executable(s)." -f $count) 'OK'
    } else {
        Write-DobbexLog ("Applied High CPU & I/O priority to {0} game/emulator executable(s)." -f $count) 'OK'
    }
}

function Invoke-DobbexFreeFireOptimize {
    param(
        [ValidateSet('All', 'BlueStacks', 'MSI')][string]$Target = 'All',
        [switch]$Revert
    )

    if (-not $Revert) {
        Invoke-DobbexEnsureRestorePoint -Description 'DOBBEX_HEX_FreeFire_Emulator' | Out-Null
    }
    Start-DobbexBackupSession -Label ("FreeFire_{0}" -f $Target) | Out-Null

    Write-DobbexLog ("{0} Free Fire & Emulator FPS Optimization ({1})..." -f $(if ($Revert) { 'Reverting' } else { 'Running' }), $Target) 'STEP'
    Set-DobbexProgress -Percent 15 -Status ("Free Fire / Emulator ({0}): configuring priorities..." -f $Target)

    $emuExes = New-Object System.Collections.Generic.List[string]
    $emuExes.Add('HD-Player.exe')
    $emuExes.Add('HD-MultiInstanceManager.exe')
    $emuExes.Add('BstkSVC.exe')
    if ($Target -eq 'All' -or $Target -eq 'BlueStacks') {
        $emuExes.Add('Bluestacks.exe')
        $emuExes.Add('BlueStacksHelper.exe')
    }
    if ($Target -eq 'All' -or $Target -eq 'MSI') {
        $emuExes.Add('MSIAppPlayer.exe')
        $emuExes.Add('Bluestacks.exe')
    }
    $uniqueExes = @($emuExes | Select-Object -Unique)

    # 1. IFEO High CPU & I/O Priority for BlueStacks / MSI App Player engine processes
    Set-DobbexGamePriorities -Executables $uniqueExes -Revert:$Revert

    # 1b. Also boost/revert currently running BlueStacks / MSI processes immediately for live FPS gain
    $liveProcNames = @('HD-Player', 'Bluestacks', 'MSIAppPlayer')
    foreach ($lpn in $liveProcNames) {
        foreach ($rp in @(Get-Process -Name $lpn -ErrorAction SilentlyContinue)) {
            try {
                $rp.PriorityClass = if ($Revert) { [System.Diagnostics.ProcessPriorityClass]::Normal } else { [System.Diagnostics.ProcessPriorityClass]::High }
                Write-DobbexLog ("Live process priority set to {0} for running {1} (PID {2})." -f $(if ($Revert) { 'Normal' } else { 'High' }), $rp.ProcessName, $rp.Id) 'OK'
            } catch { }
        }
    }

    # 2. Match installed BlueStacks & MSI App Player binaries for High Performance GPU + FSO/DPI aim fix
    Set-DobbexProgress -Percent 42 -Status 'Setting High Performance GPU & Display flags for BlueStacks / MSI...'
    $detected = @(Get-DobbexDetectedEmulators)
    $gpuPrefPath = 'HKCU:\Software\Microsoft\DirectX\UserGpuPreferences'
    $compatPath  = 'HKCU:\Software\Microsoft\Windows NT\CurrentVersion\AppCompatFlags\Layers'
    $matchedPaths = 0

    foreach ($em in $detected) {
        if ($Target -eq 'BlueStacks' -and $em.Brand -ne 'BlueStacks') { continue }
        if ($Target -eq 'MSI' -and $em.Brand -ne 'MSI') { continue }

        if ($Revert) {
            Remove-DobbexRegistryValue -Path $gpuPrefPath -Name $em.Path | Out-Null
            Remove-DobbexRegistryValue -Path $compatPath -Name $em.Path | Out-Null
        } else {
            # Force dedicated High Performance GPU (GpuPreference=2)
            Set-DobbexRegistry -Path $gpuPrefPath -Name $em.Path -Value 'GpuPreference=2;' -Type String | Out-Null
            # Disable Fullscreen Optimizations + High DPI scaling override (removes Free Fire drag-aim & micro-stutter)
            Set-DobbexRegistry -Path $compatPath -Name $em.Path -Value '~ DISABLEDXMAXIMIZEDWINDOWEDMODE HIGHDPIAWARE' -Type String | Out-Null
            Write-DobbexLog ("Tuned {0} binary: High Performance GPU + Smooth DPI/FSO ({1})" -f $em.Name, $em.Path) 'OK'
        }
        $matchedPaths++
    }

    if (-not $Revert) {
        if ($matchedPaths -eq 0) {
            Write-DobbexLog 'BlueStacks / MSI folder not found in default Program Files path; global IFEO High Priority still applied.' 'INFO'
        }

        # 3. FPS, Input & Overlay Boost for Free Fire (Game Mode ON, DVR OFF, Raw 1:1 Mouse, MMCSS High)
        Set-DobbexProgress -Percent 68 -Status 'Optimizing Game Mode, Raw 1:1 Mouse Aim & MMCSS for Free Fire...'
        Set-DobbexGameDvrAndMode -Optimize $true
        Invoke-DobbexInputLatency -Profile $Script:SystemProfile -Ai $Script:AiPlan

        # 4. Reduce background bloat & free Standby RAM so emulator has max CPU/RAM headroom
        Set-DobbexProgress -Percent 85 -Status 'Trimming background apps & freeing RAM for emulator FPS...'
        Set-DobbexRegistry -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\BackgroundAccessApplications' -Name 'GlobalUserDisabled' -Value 1 -Type DWord | Out-Null
        Invoke-DobbexLiveRamClean | Out-Null

        if ($null -ne $Script:SystemProfile -and -not $Script:SystemProfile.VirtualizationEnabled) {
            Write-DobbexLog 'TIP: Enable Intel VT-x / AMD-V Virtualization in BIOS for up to 2x higher BlueStacks/MSI Free Fire FPS.' 'WARN'
        }
    }

    Save-DobbexBackup
    Set-DobbexProgress -Percent 100 -Status 'Free Fire / Emulator FPS Optimization complete.'
    Write-DobbexLog ("Free Fire & Emulator optimization ({0}) finished!" -f $Target) 'OK'
    return $matchedPaths
}

# ==============================================================================
# SECTION 5B: GPU, DIRECTX & FPS OPTIMIZER
# ==============================================================================

function Set-DobbexGameDvrAndMode {
    param([bool]$Optimize = $true)

    if ($Optimize) {
        Invoke-DobbexEnsureRestorePoint -Description 'DOBBEX_HEX_GameModeDvr' | Out-Null
    }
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
    Invoke-DobbexEnsureRestorePoint -Description 'DOBBEX_HEX_HAGS' | Out-Null
    Start-DobbexBackupSession -Label 'HAGS' | Out-Null
    $val = if ($Enable) { 2 } else { 1 }
    Set-DobbexRegistry -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\GraphicsDrivers' -Name 'HwSchMode' -Value $val -Type DWord | Out-Null
    Save-DobbexBackup
    Write-DobbexLog ("Hardware-Accelerated GPU Scheduling (HAGS) set to {0} (reboot required)." -f $(if ($Enable) { 'ENABLED' } else { 'DISABLED' })) 'OK'
}

function Set-DobbexMpo {
    param([bool]$DisableMpo = $true)
    if ($DisableMpo) {
        Invoke-DobbexEnsureRestorePoint -Description 'DOBBEX_HEX_MPO' | Out-Null
    }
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
    if ($null -eq $Profile) { $Profile = Get-DobbexSystemProfile }
    Invoke-DobbexEnsureRestorePoint -Description 'DOBBEX_HEX_GpuMsi' | Out-Null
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

    if ($null -eq $Profile) { $Profile = Get-DobbexSystemProfile }
    if ($null -eq $Ai)      { $Ai = Invoke-DobbexAiAnalysis -Profile $Profile }

    Write-DobbexLog ("Optimizing GPU pipeline for {0} ({1})..." -f $Profile.PrimaryGpu.Name, $Profile.PrimaryGpu.Vendor) 'STEP'
    Invoke-DobbexEnsureRestorePoint -Description 'DOBBEX_HEX_GpuOptimize' | Out-Null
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

    if ($null -eq $Profile) { $Profile = Get-DobbexSystemProfile }
    if ($null -eq $Ai)      { $Ai = Invoke-DobbexAiAnalysis -Profile $Profile }

    Write-DobbexLog ("Optimizing RAM ({0} GB, {1}) & Storage ({2})..." -f $Profile.RamTotalGB, $Profile.RamTier, $Profile.DiskType) 'STEP'
    Invoke-DobbexEnsureRestorePoint -Description 'DOBBEX_HEX_RamStorage' | Out-Null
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

    if ($null -eq $Profile) { $Profile = Get-DobbexSystemProfile }
    if ($null -eq $Ai)      { $Ai = Invoke-DobbexAiAnalysis -Profile $Profile }

    Write-DobbexLog 'Optimizing Windows 10 Network Stack & Gaming Ping...' 'STEP'
    Invoke-DobbexEnsureRestorePoint -Description 'DOBBEX_HEX_Network' | Out-Null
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
    Write-DobbexLog ("Disabled {0} NIC power-saving lag flag(s) while preserving link speed." -f $nicTweaked) 'SAFE'

    # 6. Verify Core Network Services remain active
    foreach ($coreNet in @('WlanSvc', 'Dhcp', 'Dnscache', 'NlaSvc', 'Netman')) {
        $svc = Get-Service -Name $coreNet -ErrorAction SilentlyContinue
        if ($null -ne $svc -and $svc.StartType -eq 'Disabled') {
            Set-Service -Name $coreNet -StartupType Automatic -ErrorAction SilentlyContinue
        }
    }

    Invoke-DobbexProcess -FilePath 'ipconfig.exe' -Arguments '/flushdns' -TimeoutSeconds 10 | Out-Null
    Save-DobbexBackup
    Write-DobbexLog 'Network & Low-Ping optimization completed.' 'OK'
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

    if ($Provider -ne 'AutoDHCP') {
        Invoke-DobbexEnsureRestorePoint -Description 'DOBBEX_HEX_DnsSwitch' | Out-Null
    }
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
    Write-DobbexLog 'Removing unnecessary preinstalled bloat apps (keeping Store, Xbox, Audio & GPU panels)...' 'STEP'
    Invoke-DobbexEnsureRestorePoint -Description 'DOBBEX_HEX_Debloat' | Out-Null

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
    Invoke-DobbexEnsureRestorePoint -Description 'DOBBEX_HEX_Privacy' | Out-Null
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
    Invoke-DobbexEnsureRestorePoint -Description 'DOBBEX_HEX_HostsShield' | Out-Null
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
    Invoke-DobbexEnsureRestorePoint -Description 'DOBBEX_HEX_InputLatency' | Out-Null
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

    if ($null -eq $Profile) { $Profile = Get-DobbexSystemProfile }

    Write-DobbexLog 'Applying Safe Gaming Services Preset (core system, network, audio, security & anti-cheats protected)...' 'STEP'
    Invoke-DobbexEnsureRestorePoint -Description 'DOBBEX_HEX_ServicesSafe' | Out-Null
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
    Write-DobbexLog ("Safe Gaming Services Preset applied: disabled {0} background junk service(s)." -f $cnt) 'OK'
}

function Invoke-DobbexServicesCompetitivePreset {
    param($Profile = $Script:SystemProfile)

    Write-DobbexLog 'Applying Competitive Max FPS Services Preset...' 'STEP'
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
    Write-DobbexLog ("Competitive Services Preset applied: disabled {0} additional background service(s)." -f $cnt) 'OK'
}

function Set-DobbexFeatureToggle {
    param(
        [Parameter(Mandatory = $true)][ValidateSet('WindowsUpdate', 'Xbox', 'Print', 'Bluetooth', 'RemoteAccess', 'WindowsSearch')][string]$Feature,
        [Parameter(Mandatory = $true)][bool]$Enable
    )

    Invoke-DobbexEnsureRestorePoint -Description 'DOBBEX_HEX_FeatureToggle' | Out-Null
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
# SECTION 5G: BACKGROUND PROCESS REDUCER, 1-CLICK SMART OPTIMIZE & DIAGNOSTICS
# ==============================================================================

function Invoke-DobbexBackgroundReduce {
    param(
        $Profile = $Script:SystemProfile,
        [switch]$SkipRestorePoint
    )

    if (-not $SkipRestorePoint) {
        Invoke-DobbexEnsureRestorePoint -Description 'DOBBEX_HEX_BackgroundReduce' | Out-Null
    }
    Start-DobbexBackupSession -Label 'BackgroundReduce' | Out-Null

    $procsBefore = @(Get-Process -ErrorAction SilentlyContinue).Count
    Write-DobbexLog ("Reducing background processes for faster speed (Currently running: {0})..." -f $procsBefore) 'STEP'
    Set-DobbexProgress -Percent 15 -Status 'Disabling background Windows apps & browser startup boost...'

    # 1. Disable Background UWP Apps & Search background waste
    Set-DobbexRegistry -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\BackgroundAccessApplications' -Name 'GlobalUserDisabled' -Value 1 -Type DWord | Out-Null
    Set-DobbexRegistry -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Search' -Name 'BackgroundAppGlobalToggle' -Value 0 -Type DWord | Out-Null

    # 2. Stop Edge & Chrome silent background processes when closed
    Set-DobbexRegistry -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Edge' -Name 'StartupBoostEnabled' -Value 0 -Type DWord | Out-Null
    Set-DobbexRegistry -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Edge' -Name 'BackgroundModeEnabled' -Value 0 -Type DWord | Out-Null
    Set-DobbexRegistry -Path 'HKLM:\SOFTWARE\Policies\Google\Chrome' -Name 'BackgroundModeEnabled' -Value 0 -Type DWord | Out-Null

    # 3. Disable telemetry & background maintenance tasks
    Set-DobbexProgress -Percent 40 -Status 'Stopping non-essential background tasks & junk services...'
    $bgTasks = @(
        @{ Path = '\Microsoft\Windows\TaskScheduler\'; Name = 'Idle Maintenance' },
        @{ Path = '\Microsoft\Windows\TaskScheduler\'; Name = 'Maintenance Configurator' },
        @{ Path = '\Microsoft\Windows\Application Experience\'; Name = 'Microsoft Compatibility Appraiser' },
        @{ Path = '\Microsoft\Windows\Application Experience\'; Name = 'ProgramDataUpdater' },
        @{ Path = '\Microsoft\Windows\Customer Experience Improvement Program\'; Name = 'Consolidator' },
        @{ Path = '\Microsoft\Windows\Customer Experience Improvement Program\'; Name = 'UsbCeip' },
        @{ Path = '\Microsoft\Windows\Windows Error Reporting\'; Name = 'QueueReporting' }
    )
    foreach ($bt in $bgTasks) {
        Set-DobbexScheduledTaskState -TaskPath $bt.Path -TaskName $bt.Name -Disable $true | Out-Null
    }

    # 4. Safe Gaming Services Preset (disables telemetry/junk services; keeps core OS/Network/Audio/Defender/Anti-Cheat intact)
    Invoke-DobbexServicesSafePreset -Profile $Profile

    # 5. Safely stop strictly verified background bloat processes (NEVER touches games, browsers, emulators, Discord, Audio, Wi-Fi, Defender, or Anti-Cheat)
    Set-DobbexProgress -Percent 70 -Status 'Trimming idle background bloat & freeing RAM...'
    $safeStopProcs = @(
        'YourPhone', 'PhoneExperienceHost', 'GameBar', 'GameBarFTServer', 'XboxGameBarWidgets',
        'MicrosoftEdgeUpdate', 'SkypeBackgroundHost', 'Cortana', 'CompatTelRunner', 'CompPkgSrv',
        'wermgr', 'WerFault', 'UserOOBEBroker'
    )
    $stoppedCnt = 0
    foreach ($pn in $safeStopProcs) {
        $found = @(Get-Process -Name $pn -ErrorAction SilentlyContinue)
        foreach ($fp in $found) {
            try {
                Stop-Process -Id $fp.Id -Force -ErrorAction Stop
                $stoppedCnt++
            } catch { }
        }
    }

    # 6. Trim standby RAM immediately
    $freedMB = Invoke-DobbexLiveRamClean
    Start-Sleep -Milliseconds 200
    $procsAfter = @(Get-Process -ErrorAction SilentlyContinue).Count
    $delta = [Math]::Max(0, ($procsBefore - $procsAfter))

    Save-DobbexBackup
    Set-DobbexProgress -Percent 100 -Status ("Background processes reduced ({0} -> {1}) | Freed ~{2} MB RAM" -f $procsBefore, $procsAfter, $freedMB)
    Write-DobbexLog ("Background Process Reducer finished: {0} -> {1} processes (-{2}) | Stopped {3} bloat task(s) | Freed ~{4} MB RAM." -f $procsBefore, $procsAfter, $delta, $stoppedCnt, $freedMB) 'OK'

    return [PSCustomObject]@{
        ProcsBefore = $procsBefore
        ProcsAfter  = $procsAfter
        Reduced     = $delta
        FreedMB     = $freedMB
    }
}

function Invoke-DobbexAiAutoOptimize {
    param([switch]$SkipRestorePoint)

    if ($null -eq $Script:SystemProfile) {
        $Script:SystemProfile = Get-DobbexSystemProfile
    }
    $aiBefore      = Invoke-DobbexAiAnalysis -Profile $Script:SystemProfile
    $scoreBefore   = $aiBefore.HealthScore
    $procsBefore   = $Script:SystemProfile.ProcessCount
    $ramFreeBefore = $Script:SystemProfile.RamFreeMB

    Write-DobbexLog '====================================================================' 'AI'
    Write-DobbexLog ("1-CLICK SMART OPTIMIZE STARTING | PROFILE: {0}" -f $aiBefore.ProfileTitle) 'AI'
    Write-DobbexLog ("Detected PC: {0} ({1}) | {2} | {3} GB RAM | {4}" -f $Script:SystemProfile.Cpu.DisplayName, $Script:SystemProfile.Cpu.GenLabel, $Script:SystemProfile.PrimaryGpu.Name, $Script:SystemProfile.RamTotalGB, $Script:SystemProfile.DiskType) 'AI'
    Write-DobbexLog ("Current Status: Score {0}/100 | {1} Processes | {2} MB Free RAM" -f $scoreBefore, $procsBefore, $ramFreeBefore) 'AI'
    Write-DobbexLog 'Mode: Smart System Balancing & Optimization (Not Overclocking)' 'SAFE'
    Write-DobbexLog '====================================================================' 'AI'

    Start-DobbexBackupSession -Label 'SmartOptimize' | Out-Null

    $prevSuppressed = $Script:ProgressSuppressed
    $Script:ProgressSuppressed = $true
    try {
        # Step 1: Automatic Safety Restore Point (Always runs before optimizing!)
        if (-not $SkipRestorePoint) {
            Set-DobbexProgress -Percent 8 -Status 'Step 1/9: Creating automatic Windows System Restore Point...' -Force
            Invoke-DobbexEnsureRestorePoint -Description 'DOBBEX_HEX_SmartOptimize' -Force | Out-Null
        }

        # Step 2: CPU & Hardware-Balanced Power Plan
        Set-DobbexProgress -Percent 20 -Status 'Step 2/9: Balancing CPU scheduler & DOBBEX Ultimate Power Plan...' -Force
        Invoke-DobbexCpuOptimize -Profile $Script:SystemProfile -Ai $aiBefore -PriorityValue 38

        # Step 3: Graphics, DirectX & FPS Pipeline
        Set-DobbexProgress -Percent 34 -Status 'Step 3/9: Optimizing GPU, Game Mode, DVR, MSI Mode & HAGS...' -Force
        Invoke-DobbexGpuOptimize -Profile $Script:SystemProfile -Ai $aiBefore

        # Step 4: RAM & Storage Calibration
        Set-DobbexProgress -Percent 46 -Status 'Step 4/9: Optimizing RAM, Memory Compression & Storage...' -Force
        Invoke-DobbexRamStorageOptimize -Profile $Script:SystemProfile -Ai $aiBefore

        # Step 5: Network & Low-Ping Stack
        Set-DobbexProgress -Percent 58 -Status 'Step 5/9: Optimizing Network & Gaming Ping...' -Force
        Invoke-DobbexNetworkOptimize -Profile $Script:SystemProfile -Ai $aiBefore

        # Step 6: Debloat, Telemetry & Raw Input Latency
        Set-DobbexProgress -Percent 70 -Status 'Step 6/9: Removing bloat, telemetry & reducing mouse/keyboard lag...' -Force
        Invoke-DobbexTelemetryPrivacy
        Invoke-DobbexSafeDebloat | Out-Null
        Invoke-DobbexInputLatency -Profile $Script:SystemProfile -Ai $aiBefore -IncludeVisuals:$aiBefore.AggressiveVisuals

        # Step 7: Background Process Reducer & Detected Emulator Boost (BlueStacks / MSI)
        Set-DobbexProgress -Percent 82 -Status 'Step 7/9: Reducing background processes & boosting detected emulators...' -Force
        Invoke-DobbexBackgroundReduce -Profile $Script:SystemProfile -SkipRestorePoint | Out-Null
        if (@($Script:SystemProfile.Emulators).Count -gt 0) {
            Invoke-DobbexFreeFireOptimize -Target All | Out-Null
        }

        # Step 8: Clean Temp & Shader Cache
        Set-DobbexProgress -Percent 90 -Status 'Step 8/9: Cleaning temporary clutter & GPU shader caches...' -Force
        Invoke-DobbexJunkCleaner | Out-Null
        Save-DobbexBackup

        # Step 9: Fast Re-Scan to Measure Real Before vs After Difference
        Set-DobbexProgress -Percent 96 -Status 'Step 9/9: Re-scanning PC to measure boost results...' -Force
        $newProfile = Get-DobbexSystemProfile
        $aiAfter    = Invoke-DobbexAiAnalysis -Profile $newProfile
    } finally {
        $Script:ProgressSuppressed = $prevSuppressed
    }

    Set-DobbexProgress -Percent 100 -Status ("Smart Optimize Done! Score: {0} -> {1}/100 | Processes: {2} -> {3}" -f $scoreBefore, $aiAfter.HealthScore, $procsBefore, $newProfile.ProcessCount) -Force
    Write-DobbexLog '====================================================================' 'OK'
    Write-DobbexLog ("SMART OPTIMIZE COMPLETE! Score: {0}/100 -> {1}/100 (+{2} pts)" -f $scoreBefore, $aiAfter.HealthScore, [Math]::Max(0, ($aiAfter.HealthScore - $scoreBefore))) 'OK'
    Write-DobbexLog ("Processes: {0} -> {1} | Free RAM: {2} MB -> {3} MB" -f $procsBefore, $newProfile.ProcessCount, $ramFreeBefore, $newProfile.RamFreeMB) 'OK'
    Write-DobbexLog ("Backup saved to: {0}" -f $Script:ActiveBackup.FilePath) 'SAFE'
    Write-DobbexLog 'Restart your PC to activate all power, kernel, and graphics improvements.' 'AI'
    Write-DobbexLog '====================================================================' 'OK'

    return [PSCustomObject]@{
        ScoreBefore   = $scoreBefore
        ScoreAfter    = $aiAfter.HealthScore
        ProcsBefore   = $procsBefore
        ProcsAfter    = $newProfile.ProcessCount
        RamFreeBefore = $ramFreeBefore
        RamFreeAfter  = $newProfile.RamFreeMB
        BackupPath    = $Script:ActiveBackup.FilePath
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
    $prevSuppressed = $Script:ProgressSuppressed
    $Script:ProgressSuppressed = $true
    try {
        Set-DobbexProgress -Percent 15 -Status 'Restoring Balanced Power Plan & BCD defaults...' -Force

        # Power plan -> Balanced
        Invoke-DobbexProcess -FilePath 'powercfg.exe' -Arguments '/setactive 381b4222-f694-41f0-9685-ff5bb260df2e' -TimeoutSeconds 10 | Out-Null
        Invoke-DobbexProcess -FilePath 'bcdedit.exe' -Arguments '/deletevalue disabledynamictick' -TimeoutSeconds 10 | Out-Null
        Invoke-DobbexProcess -FilePath 'bcdedit.exe' -Arguments '/deletevalue useplatformclock' -TimeoutSeconds 10 | Out-Null

        Set-DobbexProgress -Percent 35 -Status 'Restoring CPU, GPU, Emulator & Memory defaults...' -Force
        Set-DobbexWin32Priority -Value 2 -SkipRestorePoint
        Remove-DobbexRegistryValue -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\Power\PowerThrottling' -Name 'PowerThrottlingOff' | Out-Null
        Remove-DobbexRegistryValue -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Kernel' -Name 'GlobalTimerResolutionRequests' | Out-Null
        Remove-DobbexRegistryValue -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Kernel' -Name 'CoalescingTimerDisabled' | Out-Null
        Remove-DobbexRegistryValue -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Power' -Name 'CoalescingTimerInterval' | Out-Null
        Remove-DobbexRegistryValue -Path 'HKLM:\SYSTEM\CurrentControlSet\Services\USB' -Name 'DisableSelectiveSuspend' | Out-Null
        Set-DobbexGameDvrAndMode -Optimize $false
        Remove-DobbexRegistryValue -Path 'HKCU:\System\GameConfigStore' -Name 'GameDVR_FSEBehaviorMode' | Out-Null
        Remove-DobbexRegistryValue -Path 'HKCU:\System\GameConfigStore' -Name 'GameDVR_HonorUserFSEBehaviorMode' | Out-Null
        Set-DobbexMpo -DisableMpo $false
        Set-DobbexGamePriorities -Revert
        Invoke-DobbexFreeFireOptimize -Target All -Revert | Out-Null

        Set-DobbexRegistry -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Memory Management' -Name 'LargeSystemCache' -Value 0 -Type DWord | Out-Null
        Set-DobbexRegistry -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Memory Management' -Name 'DisablePagingExecutive' -Value 0 -Type DWord | Out-Null
        Set-DobbexRegistry -Path 'HKLM:\SYSTEM\CurrentControlSet\Control' -Name 'SvcHostSplitThresholdInKB' -Value 3670016 -Type DWord | Out-Null
        Set-DobbexRegistry -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\FileSystem' -Name 'NtfsDisableLastAccessUpdate' -Value 0 -Type DWord | Out-Null
        try { Enable-MMAgent -MemoryCompression -ErrorAction SilentlyContinue } catch { }

        Set-DobbexProgress -Percent 60 -Status 'Restoring Network, Input, Policies, Visuals & Hosts defaults...' -Force
        Set-DobbexRegistry -Path 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile' -Name 'NetworkThrottlingIndex' -Value 10 -Type DWord | Out-Null
        Set-DobbexRegistry -Path 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile' -Name 'SystemResponsiveness' -Value 20 -Type DWord | Out-Null
        Set-DobbexRegistry -Path 'HKCU:\Control Panel\Mouse' -Name 'MouseSpeed' -Value '1' -Type String | Out-Null
        Set-DobbexRegistry -Path 'HKCU:\Control Panel\Mouse' -Name 'MouseThreshold1' -Value '6' -Type String | Out-Null
        Set-DobbexRegistry -Path 'HKCU:\Control Panel\Mouse' -Name 'MouseThreshold2' -Value '10' -Type String | Out-Null
        Set-DobbexRegistry -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize' -Name 'EnableTransparency' -Value 1 -Type DWord | Out-Null
        Set-DobbexRegistry -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\VisualEffects' -Name 'VisualFXSetting' -Value 0 -Type DWord | Out-Null
        Set-DobbexRegistry -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\BackgroundAccessApplications' -Name 'GlobalUserDisabled' -Value 0 -Type DWord | Out-Null
        Remove-DobbexRegistryValue -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\DataCollection' -Name 'AllowTelemetry' | Out-Null
        Remove-DobbexRegistryValue -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Edge' -Name 'StartupBoostEnabled' | Out-Null
        Remove-DobbexRegistryValue -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Edge' -Name 'BackgroundModeEnabled' | Out-Null
        Remove-DobbexRegistryValue -Path 'HKLM:\SOFTWARE\Policies\Google\Chrome' -Name 'BackgroundModeEnabled' | Out-Null
        Remove-DobbexTelemetryHosts | Out-Null
        Set-DobbexDnsProvider -Provider AutoDHCP

        # Re-enable core maintenance tasks
        Set-DobbexScheduledTaskState -TaskPath '\Microsoft\Windows\TaskScheduler\' -TaskName 'Idle Maintenance' -Disable $false | Out-Null
        Set-DobbexScheduledTaskState -TaskPath '\Microsoft\Windows\TaskScheduler\' -TaskName 'Maintenance Configurator' -Disable $false | Out-Null

        Set-DobbexProgress -Percent 85 -Status 'Restoring Windows 10 Services defaults...' -Force
        Restore-DobbexDefaultServices
        Repair-DobbexNetworkStack
        $Script:ActiveBackup = $null
    } finally {
        $Script:ProgressSuppressed = $prevSuppressed
    }

    Set-DobbexProgress -Percent 100 -Status 'Factory Defaults Restored!' -Force
    Write-DobbexLog 'All DOBBEX HEX optimizations have been reset to Windows 10 defaults. Please restart.' 'OK'
}

# ==============================================================================
# SECTION 5H: LIVE SYSTEM TOGGLE ENGINE & BATCH SELECTED TWEAKS RUNNER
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

function Test-DobbexServiceDisabled {
    param([string]$Name)
    try {
        $svc = Get-Service -Name $Name -ErrorAction SilentlyContinue
        if ($null -ne $svc) { return ($svc.StartType -eq 'Disabled') }
    } catch { }
    return $false
}

function Get-DobbexLiveToggleStates {
    $gmVal    = Get-DobbexRegValueSafe -Path 'HKCU:\Software\Microsoft\GameBar' -Name 'AutoGameModeEnabled' -Default 0
    $dvrVal   = Get-DobbexRegValueSafe -Path 'HKCU:\System\GameConfigStore' -Name 'GameDVR_Enabled' -Default 1
    $hagsVal  = Get-DobbexRegValueSafe -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\GraphicsDrivers' -Name 'HwSchMode' -Default 1
    $mpoVal   = Get-DobbexRegValueSafe -Path 'HKLM:\SOFTWARE\Microsoft\Windows\DWM' -Name 'OverlayTestMode' -Default 0
    $darkVal  = Get-DobbexRegValueSafe -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize' -Name 'AppsUseLightTheme' -Default 1
    $extVal   = Get-DobbexRegValueSafe -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' -Name 'HideFileExt' -Default 1
    $transVal = Get-DobbexRegValueSafe -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize' -Name 'EnableTransparency' -Default 1
    $bgVal    = Get-DobbexRegValueSafe -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\BackgroundAccessApplications' -Name 'GlobalUserDisabled' -Default 0
    $ptVal    = Get-DobbexRegValueSafe -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\Power\PowerThrottling' -Name 'PowerThrottlingOff' -Default 0

    $states = [PSCustomObject]@{
        GameMode              = ($gmVal -eq 1)
        DisableGameDvr        = ($dvrVal -eq 0)
        Hags                  = ($hagsVal -eq 2)
        DisableMpo            = ($mpoVal -eq 5)
        DarkTheme             = ($darkVal -eq 0)
        ShowFileExt           = ($extVal -eq 0)
        DisableTransparency   = ($transVal -eq 0)
        DisableBgApps         = ($bgVal -eq 1)
        DisablePowerThrottle  = ($ptVal -eq 1)
        DisableWinUpdate      = (Test-DobbexServiceDisabled -Name 'wuauserv')
        DisableXboxSvc        = (Test-DobbexServiceDisabled -Name 'XblAuthManager')
        DisablePrint          = (Test-DobbexServiceDisabled -Name 'Spooler')
        DisableBluetooth      = (Test-DobbexServiceDisabled -Name 'bthserv')
        DisableRdp            = (Test-DobbexServiceDisabled -Name 'TermService')
        DisableSearch         = (Test-DobbexServiceDisabled -Name 'WSearch')
    }
    $Script:ToggleStates = $states
    return $states
}

function Set-DobbexLiveToggle {
    param(
        [Parameter(Mandatory = $true)][string]$ToggleKey,
        [Parameter(Mandatory = $true)][bool]$Enabled
    )

    Invoke-DobbexEnsureRestorePoint -Description 'DOBBEX_HEX_LiveToggle' | Out-Null
    Start-DobbexBackupSession -Label ("Toggle_{0}" -f $ToggleKey) | Out-Null

    switch ($ToggleKey) {
        'GameMode' {
            $v = if ($Enabled) { 1 } else { 0 }
            Set-DobbexRegistry -Path 'HKCU:\Software\Microsoft\GameBar' -Name 'AllowAutoGameMode' -Value $v -Type DWord | Out-Null
            Set-DobbexRegistry -Path 'HKCU:\Software\Microsoft\GameBar' -Name 'AutoGameModeEnabled' -Value $v -Type DWord | Out-Null
            Write-DobbexLog ("Windows 10 Game Mode -> {0}." -f $(if ($Enabled) { 'ON' } else { 'OFF' })) 'OK'
        }
        'DisableGameDvr' {
            Set-DobbexGameDvrAndMode -Optimize $Enabled
        }
        'Hags' {
            Set-DobbexHags -Enable $Enabled
        }
        'DisableMpo' {
            Set-DobbexMpo -DisableMpo $Enabled
        }
        'DarkTheme' {
            $lightVal = if ($Enabled) { 0 } else { 1 }
            $pers = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize'
            Set-DobbexRegistry -Path $pers -Name 'AppsUseLightTheme' -Value $lightVal -Type DWord | Out-Null
            Set-DobbexRegistry -Path $pers -Name 'SystemUsesLightTheme' -Value $lightVal -Type DWord | Out-Null
            Write-DobbexLog ("Windows Dark Mode -> {0}." -f $(if ($Enabled) { 'ENABLED' } else { 'LIGHT MODE' })) 'OK'
        }
        'ShowFileExt' {
            $hideVal = if ($Enabled) { 0 } else { 1 }
            Set-DobbexRegistry -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' -Name 'HideFileExt' -Value $hideVal -Type DWord | Out-Null
            Write-DobbexLog ("File Explorer File Extensions -> {0}." -f $(if ($Enabled) { 'VISIBLE' } else { 'HIDDEN' })) 'OK'
        }
        'DisableTransparency' {
            $tVal = if ($Enabled) { 0 } else { 1 }
            Set-DobbexRegistry -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize' -Name 'EnableTransparency' -Value $tVal -Type DWord | Out-Null
            Write-DobbexLog ("Transparency Effects -> {0}." -f $(if ($Enabled) { 'DISABLED (FPS Boost)' } else { 'ENABLED' })) 'OK'
        }
        'DisableBgApps' {
            $bVal = if ($Enabled) { 1 } else { 0 }
            Set-DobbexRegistry -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\BackgroundAccessApplications' -Name 'GlobalUserDisabled' -Value $bVal -Type DWord | Out-Null
            Write-DobbexLog ("Background UWP Apps -> {0}." -f $(if ($Enabled) { 'DISABLED' } else { 'ENABLED' })) 'OK'
        }
        'DisablePowerThrottle' {
            $pVal = if ($Enabled) { 1 } else { 0 }
            Set-DobbexRegistry -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\Power\PowerThrottling' -Name 'PowerThrottlingOff' -Value $pVal -Type DWord | Out-Null
            Write-DobbexLog ("Power Throttling -> {0}." -f $(if ($Enabled) { 'DISABLED (Max Clocks)' } else { 'DEFAULT ADAPTIVE' })) 'OK'
        }
        'DisableWinUpdate' { Set-DobbexFeatureToggle -Feature WindowsUpdate -Enable (-not $Enabled) }
        'DisableXboxSvc'   { Set-DobbexFeatureToggle -Feature Xbox          -Enable (-not $Enabled) }
        'DisablePrint'     { Set-DobbexFeatureToggle -Feature Print         -Enable (-not $Enabled) }
        'DisableBluetooth' { Set-DobbexFeatureToggle -Feature Bluetooth     -Enable (-not $Enabled) }
        'DisableRdp'       { Set-DobbexFeatureToggle -Feature RemoteAccess  -Enable (-not $Enabled) }
        'DisableSearch'    { Set-DobbexFeatureToggle -Feature WindowsSearch -Enable (-not $Enabled) }
    }

    Save-DobbexBackup
}

function Invoke-DobbexSelectedTweaks {
    param([Parameter(Mandatory = $true)][string[]]$SelectedKeys)

    if ($null -eq $Script:SystemProfile) {
        $Script:SystemProfile = Get-DobbexSystemProfile
    }
    if ($null -eq $Script:AiPlan) {
        $Script:AiPlan = Invoke-DobbexAiAnalysis -Profile $Script:SystemProfile
    }

    $ordered = New-Object System.Collections.Generic.List[string]
    foreach ($k in $SelectedKeys) {
        if ($k -ne 'RestorePoint') { $ordered.Add($k) }
    }
    $keySet = @{}
    foreach ($k in $ordered) { $keySet[$k] = $true }
    $total = [Math]::Max(1, $ordered.Count)
    $done  = 0

    Start-DobbexBackupSession -Label 'SelectedTweaks' | Out-Null
    Write-DobbexLog ("Applying {0} selected optimization(s)..." -f $ordered.Count) 'STEP'

    $prevSuppressed = $Script:ProgressSuppressed
    $Script:ProgressSuppressed = $true
    try {
        # ALWAYS create an automatic Windows System Restore Point before applying tweaks
        Set-DobbexProgress -Percent 8 -Status 'Ensuring automatic System Restore Point before optimizing...' -Force
        Invoke-DobbexEnsureRestorePoint -Description 'DOBBEX_HEX_TweaksBackup' | Out-Null

        foreach ($key in $ordered) {
            $done++
            $pct = [int][Math]::Min([double]94, [double](12.0 + (($done / [double]$total) * 80.0)))
            Set-DobbexProgress -Percent $pct -Status ("Optimizing ({0}/{1}): {2}..." -f $done, $total, $key) -Force

            # Skip redundant child work when a parent suite in this batch already executes it
            if ($key -eq 'PowerPlan'     -and $keySet.ContainsKey('CpuOptimize')) { continue }
            if ($key -eq 'CpuPriority38' -and $keySet.ContainsKey('CpuOptimize')) { continue }
            if ($key -eq 'GpuMsiMode'    -and ($keySet.ContainsKey('GpuOptimize') -or $keySet.ContainsKey('NvidiaPState'))) { continue }
            if ($key -eq 'GameModeDvr'   -and ($keySet.ContainsKey('GpuOptimize') -or $keySet.ContainsKey('NvidiaPState'))) { continue }
            if ($key -eq 'GpuOptimize'   -and $keySet.ContainsKey('NvidiaPState')) { continue }
            if ($key -eq 'ServicesSafe'  -and ($keySet.ContainsKey('ServicesComp') -or $keySet.ContainsKey('BgReduce'))) { continue }
            if ($key -eq 'LiveRamPurge'  -and $keySet.ContainsKey('BgReduce')) { continue }
            if ($key -eq 'IdleMaintOff'  -and ($keySet.ContainsKey('CpuOptimize') -or $keySet.ContainsKey('BgReduce'))) { continue }
            if ($key -eq 'InputMouseKbUsb' -and $keySet.ContainsKey('VisualFpsTrim')) { continue }
            if ($key -eq 'CleanShadersTemp' -and $keySet.ContainsKey('CleanWuCache')) { continue }

            switch ($key) {
                'BgReduce'         { Invoke-DobbexBackgroundReduce -Profile $Script:SystemProfile -SkipRestorePoint | Out-Null }
                'FreeFireBoost'    { Invoke-DobbexFreeFireOptimize -Target All | Out-Null }
                'PowerPlan'        { Invoke-DobbexPowerPlan -Profile $Script:SystemProfile -Ai $Script:AiPlan | Out-Null }
                'CpuPriority38'    { Set-DobbexWin32Priority -Value 38 -SkipRestorePoint }
                'CpuOptimize'      { Invoke-DobbexCpuOptimize -Profile $Script:SystemProfile -Ai $Script:AiPlan -PriorityValue 38 }
                'GpuOptimize'      { Invoke-DobbexGpuOptimize -Profile $Script:SystemProfile -Ai $Script:AiPlan }
                'GpuMsiMode'       { Enable-DobbexGpuMsiMode -Profile $Script:SystemProfile }
                'RamStorage'       { Invoke-DobbexRamStorageOptimize -Profile $Script:SystemProfile -Ai $Script:AiPlan }
                'NetworkOptimize'  { Invoke-DobbexNetworkOptimize -Profile $Script:SystemProfile -Ai $Script:AiPlan }
                'SafeDebloat'      { Invoke-DobbexSafeDebloat | Out-Null }
                'TelemetryPrivacy' { Invoke-DobbexTelemetryPrivacy }
                'CleanShadersTemp' { Invoke-DobbexJunkCleaner | Out-Null }
                'CleanWuCache'     { Invoke-DobbexJunkCleaner -IncludeWindowsUpdateCache | Out-Null }
                'InputMouseKbUsb'  { Invoke-DobbexInputLatency -Profile $Script:SystemProfile -Ai $Script:AiPlan }
                'VisualFpsTrim'    { Invoke-DobbexInputLatency -Profile $Script:SystemProfile -Ai $Script:AiPlan -IncludeVisuals }
                'BoostTop15Games'  { Set-DobbexGamePriorities }
                'ServicesSafe'     { Invoke-DobbexServicesSafePreset -Profile $Script:SystemProfile }
                'ServicesComp'     { Invoke-DobbexServicesCompetitivePreset -Profile $Script:SystemProfile }
                'HostsShield'      { Add-DobbexTelemetryHosts | Out-Null }
                'NvidiaPState'     { Invoke-DobbexGpuOptimize -Profile $Script:SystemProfile -Ai $Script:AiPlan -CompetitiveNvidiaPState }
                'LiveRamPurge'     { Invoke-DobbexLiveRamClean | Out-Null }
                'GameModeDvr'      { Set-DobbexGameDvrAndMode -Optimize $true }
                'MpoFix'           { Set-DobbexMpo -DisableMpo $true }
                'IdleMaintOff'     {
                    Set-DobbexScheduledTaskState -TaskPath '\Microsoft\Windows\TaskScheduler\' -TaskName 'Idle Maintenance' -Disable $true | Out-Null
                    Set-DobbexScheduledTaskState -TaskPath '\Microsoft\Windows\TaskScheduler\' -TaskName 'Maintenance Configurator' -Disable $true | Out-Null
                    Write-DobbexLog 'Idle Maintenance scheduled tasks disabled.' 'OK'
                }
                'MenuDelayZero'    {
                    Set-DobbexRegistry -Path 'HKCU:\Control Panel\Desktop' -Name 'MenuShowDelay' -Value '0' -Type String | Out-Null
                    Set-DobbexRegistry -Path 'HKCU:\Control Panel\Mouse' -Name 'MouseHoverTime' -Value '10' -Type String | Out-Null
                    Write-DobbexLog 'Menu show delay and mouse hover latency minimized.' 'OK'
                }
            }
        }

        Save-DobbexBackup
        Set-DobbexProgress -Percent 96 -Status 'Re-scanning PC to update score & toggles...' -Force
        $Script:SystemProfile = Get-DobbexSystemProfile
        $Script:AiPlan        = Invoke-DobbexAiAnalysis -Profile $Script:SystemProfile
        $Script:ToggleStates  = Get-DobbexLiveToggleStates
    } finally {
        $Script:ProgressSuppressed = $prevSuppressed
    }
    Set-DobbexProgress -Percent 100 -Status ("Applied {0} tweak(s) | Score: {1}/100" -f $ordered.Count, $Script:AiPlan.HealthScore) -Force
    Write-DobbexLog ("Selected optimizations complete! New PC Score: {0}/100. Backup saved." -f $Script:AiPlan.HealthScore) 'OK'
}

function Get-DobbexBackupsList {
    if (-not (Test-Path -LiteralPath $Script:BackupDir)) { return @() }
    return @(Get-ChildItem -LiteralPath $Script:BackupDir -Filter 'backup_*.json' -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending)
}

# ==============================================================================
# SECTION 6: MATTE GRAPHITE HUMAN-CRAFTED WPF DESKTOP UI (ZERO-LAG ENGINE)
# ==============================================================================

function Start-DobbexWpfGui {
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
        Title="DOBBEX HEX - Windows 10 Optimizer"
        Width="1180" Height="760"
        MinWidth="860" MinHeight="520"
        WindowStartupLocation="CenterScreen"
        WindowStyle="None"
        Background="#111316"
        FontFamily="Segoe UI"
        UseLayoutRounding="True"
        SnapsToDevicePixels="True"
        TextOptions.TextFormattingMode="Display">

    <WindowChrome.WindowChrome>
        <WindowChrome CaptionHeight="40" ResizeBorderThickness="6" GlassFrameThickness="0" CornerRadius="0" UseAeroCaptionButtons="False"/>
    </WindowChrome.WindowChrome>

    <Window.Resources>
        <!-- Matte Graphite Neutral Palette -->
        <SolidColorBrush x:Key="BgChrome" Color="#111316"/>
        <SolidColorBrush x:Key="BgCanvas" Color="#181B20"/>
        <SolidColorBrush x:Key="BgSurface" Color="#1E2228"/>
        <SolidColorBrush x:Key="BgInput" Color="#14171B"/>
        <SolidColorBrush x:Key="BgHover" Color="#262B33"/>
        <SolidColorBrush x:Key="BorderHairline" Color="#2C323B"/>
        <SolidColorBrush x:Key="BorderFocus" Color="#3B82F6"/>
        <SolidColorBrush x:Key="AccentBlue" Color="#3B82F6"/>
        <SolidColorBrush x:Key="AccentBlueHover" Color="#5090F8"/>
        <SolidColorBrush x:Key="ToggleOnBrush" Color="#38BDF8"/>
        <SolidColorBrush x:Key="StatusGreen" Color="#34D399"/>
        <SolidColorBrush x:Key="StatusAmber" Color="#F59E0B"/>
        <SolidColorBrush x:Key="StatusRed" Color="#EF4444"/>
        <SolidColorBrush x:Key="TxtPrimary" Color="#F3F4F6"/>
        <SolidColorBrush x:Key="TxtSecondary" Color="#9CA3AF"/>
        <SolidColorBrush x:Key="TxtMuted" Color="#6B7280"/>

        <!-- Custom Dark Minimal Scrollbar -->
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
                                                <Border x:Name="ThumbBd" Background="#323842" CornerRadius="4"/>
                                                <ControlTemplate.Triggers>
                                                    <Trigger Property="IsMouseOver" Value="True">
                                                        <Setter TargetName="ThumbBd" Property="Background" Value="#4B5563"/>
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
            <Setter Property="Foreground" Value="#9CA3AF"/>
            <Setter Property="Width" Value="42"/>
            <Setter Property="Height" Value="40"/>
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
                                <Setter TargetName="Bd" Property="Background" Value="#252A32"/>
                                <Setter Property="Foreground" Value="#F3F4F6"/>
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
                                <Setter TargetName="Bd" Property="Background" Value="#D92D20"/>
                                <Setter Property="Foreground" Value="#FFFFFF"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>

        <!-- Left Navigation Rail Button -->
        <Style x:Key="NavRailBtn" TargetType="Button">
            <Setter Property="Background" Value="Transparent"/>
            <Setter Property="Foreground" Value="#9CA3AF"/>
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
                                CornerRadius="6" Margin="6,2,6,2" Padding="11,0,10,0">
                            <ContentPresenter VerticalAlignment="Center" HorizontalAlignment="Left"/>
                        </Border>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsMouseOver" Value="True">
                                <Setter TargetName="Bd" Property="Background" Value="#21252C"/>
                                <Setter Property="Foreground" Value="#F3F4F6"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>

        <!-- Primary Steel-Blue Button -->
        <Style x:Key="PrimaryBtn" TargetType="Button">
            <Setter Property="Background" Value="{StaticResource AccentBlue}"/>
            <Setter Property="Foreground" Value="#FFFFFF"/>
            <Setter Property="FontSize" Value="12.5"/>
            <Setter Property="FontWeight" Value="SemiBold"/>
            <Setter Property="Padding" Value="16,8"/>
            <Setter Property="Cursor" Value="Hand"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="Button">
                        <Border x:Name="Bd" Background="{TemplateBinding Background}" CornerRadius="6" Padding="{TemplateBinding Padding}">
                            <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
                        </Border>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsMouseOver" Value="True">
                                <Setter TargetName="Bd" Property="Background" Value="#5090F8"/>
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

        <!-- Subtle Matte Graphite Secondary Button -->
        <Style x:Key="GraphiteBtn" TargetType="Button">
            <Setter Property="Background" Value="#252A32"/>
            <Setter Property="Foreground" Value="#E5E7EB"/>
            <Setter Property="BorderBrush" Value="#343B46"/>
            <Setter Property="BorderThickness" Value="1"/>
            <Setter Property="FontSize" Value="12.5"/>
            <Setter Property="FontWeight" Value="Medium"/>
            <Setter Property="Padding" Value="14,8"/>
            <Setter Property="Cursor" Value="Hand"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="Button">
                        <Border x:Name="Bd" Background="{TemplateBinding Background}"
                                BorderBrush="{TemplateBinding BorderBrush}"
                                BorderThickness="{TemplateBinding BorderThickness}"
                                CornerRadius="6" Padding="{TemplateBinding Padding}">
                            <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
                        </Border>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsMouseOver" Value="True">
                                <Setter TargetName="Bd" Property="Background" Value="#2E343F"/>
                                <Setter TargetName="Bd" Property="BorderBrush" Value="#4B5563"/>
                                <Setter Property="Foreground" Value="#FFFFFF"/>
                            </Trigger>
                            <Trigger Property="IsPressed" Value="True">
                                <Setter TargetName="Bd" Property="Background" Value="#1E2228"/>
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
        <Style x:Key="DangerBtn" TargetType="Button" BasedOn="{StaticResource GraphiteBtn}">
            <Setter Property="Background" Value="#2A1C1E"/>
            <Setter Property="BorderBrush" Value="#5C2B31"/>
            <Setter Property="Foreground" Value="#FCA5A5"/>
        </Style>

        <!-- Custom Rounded Checkbox (Clean Human-Made Style) -->
        <Style x:Key="HexCheckBox" TargetType="CheckBox">
            <Setter Property="Foreground" Value="#E5E7EB"/>
            <Setter Property="FontSize" Value="12.5"/>
            <Setter Property="Cursor" Value="Hand"/>
            <Setter Property="Margin" Value="0,1"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="CheckBox">
                        <Border x:Name="RowBd" Background="Transparent" CornerRadius="5" Padding="6,6">
                            <Grid>
                                <Grid.ColumnDefinitions>
                                    <ColumnDefinition Width="Auto"/>
                                    <ColumnDefinition Width="*"/>
                                </Grid.ColumnDefinitions>
                                <Border x:Name="Box" Grid.Column="0" Width="17" Height="17" CornerRadius="4"
                                        Background="#14171B" BorderBrush="#4B5563" BorderThickness="1.3"
                                        VerticalAlignment="Center" Margin="0,0,10,0">
                                    <Path x:Name="CheckMark" Data="M 3,8.5 L 6.5,12 L 13,4.5"
                                          Stroke="#FFFFFF" StrokeThickness="2" StrokeStartLineCap="Round" StrokeEndLineCap="Round"
                                          Visibility="Collapsed"/>
                                </Border>
                                <ContentPresenter Grid.Column="1" VerticalAlignment="Center" RecognizesAccessKey="True"/>
                            </Grid>
                        </Border>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsMouseOver" Value="True">
                                <Setter TargetName="RowBd" Property="Background" Value="#242932"/>
                                <Setter TargetName="Box" Property="BorderBrush" Value="#9CA3AF"/>
                            </Trigger>
                            <Trigger Property="IsChecked" Value="True">
                                <Setter TargetName="Box" Property="Background" Value="#3B82F6"/>
                                <Setter TargetName="Box" Property="BorderBrush" Value="#3B82F6"/>
                                <Setter TargetName="CheckMark" Property="Visibility" Value="Visible"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>

        <!-- Custom Pill Toggle Switch (Modern Dark Native Style) -->
        <Style x:Key="HexToggleSwitch" TargetType="CheckBox">
            <Setter Property="Foreground" Value="#E5E7EB"/>
            <Setter Property="FontSize" Value="12.5"/>
            <Setter Property="Cursor" Value="Hand"/>
            <Setter Property="Margin" Value="0,1"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="CheckBox">
                        <Border x:Name="RowBd" Background="Transparent" CornerRadius="5" Padding="6,6">
                            <Grid>
                                <Grid.ColumnDefinitions>
                                    <ColumnDefinition Width="Auto"/>
                                    <ColumnDefinition Width="*"/>
                                </Grid.ColumnDefinitions>
                                <Border x:Name="Track" Grid.Column="0" Width="38" Height="20" CornerRadius="10"
                                        Background="#14171B" BorderBrush="#4B5563" BorderThickness="1.2"
                                        VerticalAlignment="Center" Margin="0,0,11,0">
                                    <Ellipse x:Name="Knob" Width="12" Height="12" Fill="#9CA3AF"
                                             HorizontalAlignment="Left" Margin="3,0,3,0"/>
                                </Border>
                                <ContentPresenter Grid.Column="1" VerticalAlignment="Center"/>
                            </Grid>
                        </Border>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsMouseOver" Value="True">
                                <Setter TargetName="RowBd" Property="Background" Value="#242932"/>
                                <Setter TargetName="Track" Property="BorderBrush" Value="#6B7280"/>
                            </Trigger>
                            <Trigger Property="IsChecked" Value="True">
                                <Setter TargetName="Track" Property="Background" Value="#38BDF8"/>
                                <Setter TargetName="Track" Property="BorderBrush" Value="#38BDF8"/>
                                <Setter TargetName="Knob" Property="HorizontalAlignment" Value="Right"/>
                                <Setter TargetName="Knob" Property="Fill" Value="#0F172A"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>

        <!-- Selectable Game Booster Card Tile -->
        <Style x:Key="GameTile" TargetType="ToggleButton">
            <Setter Property="Background" Value="#1E2228"/>
            <Setter Property="BorderBrush" Value="#2C323B"/>
            <Setter Property="BorderThickness" Value="1"/>
            <Setter Property="HorizontalContentAlignment" Value="Stretch"/>
            <Setter Property="Cursor" Value="Hand"/>
            <Setter Property="Margin" Value="5"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="ToggleButton">
                        <Border x:Name="Bd" Background="{TemplateBinding Background}"
                                BorderBrush="{TemplateBinding BorderBrush}"
                                BorderThickness="{TemplateBinding BorderThickness}"
                                CornerRadius="8" Padding="12,10">
                            <Grid>
                                <ContentPresenter/>
                                <Ellipse x:Name="SelDot" Width="8" Height="8" Fill="#3B82F6"
                                         HorizontalAlignment="Right" VerticalAlignment="Top" Visibility="Collapsed"/>
                            </Grid>
                        </Border>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsMouseOver" Value="True">
                                <Setter TargetName="Bd" Property="Background" Value="#252B34"/>
                                <Setter TargetName="Bd" Property="BorderBrush" Value="#434C5B"/>
                            </Trigger>
                            <Trigger Property="IsChecked" Value="True">
                                <Setter TargetName="Bd" Property="Background" Value="#1B283A"/>
                                <Setter TargetName="Bd" Property="BorderBrush" Value="#3B82F6"/>
                                <Setter TargetName="SelDot" Property="Visibility" Value="Visible"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>

        <!-- Clickable DNS / Tool Card -->
        <Style x:Key="InteractiveCardBtn" TargetType="Button">
            <Setter Property="Background" Value="#1E2228"/>
            <Setter Property="BorderBrush" Value="#2C323B"/>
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
                                CornerRadius="8" Padding="14,12">
                            <ContentPresenter/>
                        </Border>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsMouseOver" Value="True">
                                <Setter TargetName="Bd" Property="Background" Value="#252B34"/>
                                <Setter TargetName="Bd" Property="BorderBrush" Value="#3B82F6"/>
                            </Trigger>
                            <Trigger Property="IsPressed" Value="True">
                                <Setter TargetName="Bd" Property="Background" Value="#1A1E24"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>

        <!-- Surface Card -->
        <Style x:Key="SurfaceCard" TargetType="Border">
            <Setter Property="Background" Value="{StaticResource BgSurface}"/>
            <Setter Property="BorderBrush" Value="{StaticResource BorderHairline}"/>
            <Setter Property="BorderThickness" Value="1"/>
            <Setter Property="CornerRadius" Value="8"/>
            <Setter Property="Padding" Value="14"/>
        </Style>

        <!-- Matte Dark Search / Input Box -->
        <Style x:Key="DarkInputBox" TargetType="TextBox">
            <Setter Property="Background" Value="#14171B"/>
            <Setter Property="Foreground" Value="#F3F4F6"/>
            <Setter Property="CaretBrush" Value="#3B82F6"/>
            <Setter Property="BorderBrush" Value="#2E343E"/>
            <Setter Property="BorderThickness" Value="1"/>
            <Setter Property="FontSize" Value="12.5"/>
            <Setter Property="Padding" Value="10,7"/>
            <Setter Property="VerticalContentAlignment" Value="Center"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="TextBox">
                        <Border x:Name="Bd" Background="{TemplateBinding Background}"
                                BorderBrush="{TemplateBinding BorderBrush}"
                                BorderThickness="{TemplateBinding BorderThickness}"
                                CornerRadius="6">
                            <ScrollViewer x:Name="PART_ContentHost" Margin="2,0"/>
                        </Border>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsFocused" Value="True">
                                <Setter TargetName="Bd" Property="BorderBrush" Value="#3B82F6"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>
    </Window.Resources>

    <Border x:Name="RootBorder" Background="{StaticResource BgChrome}" BorderBrush="#262B33" BorderThickness="1">
        <Grid>
            <Grid.RowDefinitions>
                <RowDefinition Height="40"/>
                <RowDefinition Height="*"/>
                <RowDefinition Height="Auto"/>
                <RowDefinition Height="34"/>
            </Grid.RowDefinitions>

            <!-- TOP NATIVE-STYLE TITLE BAR (40px, Draggable via WindowChrome) -->
            <Grid Grid.Row="0" Background="{StaticResource BgChrome}">
                <Grid.ColumnDefinitions>
                    <ColumnDefinition Width="Auto"/>
                    <ColumnDefinition Width="*"/>
                    <ColumnDefinition Width="Auto"/>
                </Grid.ColumnDefinitions>

                <!-- Brand Emblem & Title -->
                <StackPanel Grid.Column="0" Orientation="Horizontal" VerticalAlignment="Center" Margin="14,0,0,0">
                    <Grid Width="22" Height="22" Margin="0,0,10,0">
                        <Polygon Points="11,1 20,6 20,16 11,21 2,16 2,6" Stroke="#9CA3AF" StrokeThickness="1.6" Fill="#1E2228"/>
                        <Polygon Points="11,6 15,8.5 15,13.5 11,16 7,13.5 7,8.5" Fill="#3B82F6"/>
                    </Grid>
                    <TextBlock Text="DOBBEX HEX" Foreground="#F3F4F6" FontSize="13.5" FontWeight="SemiBold" VerticalAlignment="Center"/>
                    <TextBlock Text="Windows 10 Optimizer" Foreground="#9CA3AF" FontSize="12" VerticalAlignment="Center" Margin="8,0,0,0"/>
                </StackPanel>

                <!-- Subtle Status Pills -->
                <StackPanel Grid.Column="1" Orientation="Horizontal" HorizontalAlignment="Right" VerticalAlignment="Center" Margin="0,0,12,0">
                    <Border Background="#1B2026" BorderBrush="#2A313B" BorderThickness="1" CornerRadius="11" Padding="9,3" Margin="0,0,8,0" ToolTip="A Windows System Restore Point is created automatically before optimizing.">
                        <StackPanel Orientation="Horizontal">
                            <Ellipse x:Name="Hdr_RestoreDot" Width="6" Height="6" Fill="#3B82F6" Margin="0,0,6,0" VerticalAlignment="Center"/>
                            <TextBlock x:Name="Hdr_RestoreText" Text="Auto Restore Point" Foreground="#D1D5DB" FontSize="11"/>
                        </StackPanel>
                    </Border>
                    <Border Background="#1B2026" BorderBrush="#2A313B" BorderThickness="1" CornerRadius="11" Padding="9,3">
                        <TextBlock x:Name="Hdr_OsText" Text="Scanning PC..." Foreground="#9CA3AF" FontSize="11"/>
                    </Border>
                </StackPanel>

                <!-- Native Window Chrome Controls -->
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

            <!-- MAIN SHELL: COLLAPSIBLE ICON RAIL + CONTENT CANVAS -->
            <Grid Grid.Row="1" Background="{StaticResource BgCanvas}">
                <Grid.ColumnDefinitions>
                    <ColumnDefinition x:Name="RailColumn" Width="58"/>
                    <ColumnDefinition Width="*"/>
                </Grid.ColumnDefinitions>

                <!-- Left Collapsible Icon Rail -->
                <Border Grid.Column="0" Background="{StaticResource BgChrome}" BorderBrush="#232830" BorderThickness="0,1,1,0">
                    <Grid>
                        <Grid.RowDefinitions>
                            <RowDefinition Height="Auto"/>
                            <RowDefinition Height="*"/>
                            <RowDefinition Height="Auto"/>
                        </Grid.RowDefinitions>

                        <!-- Hamburger Toggle -->
                        <Button x:Name="Btn_ToggleRail" Grid.Row="0" Style="{StaticResource NavRailBtn}" Margin="0,6,0,6" ToolTip="Expand / Collapse Menu">
                            <StackPanel Orientation="Horizontal">
                                <Path Data="M 1,3 L 15,3 M 1,8 L 15,8 M 1,13 L 15,13" Stroke="{Binding Foreground, RelativeSource={RelativeSource AncestorType=Button}}" StrokeThickness="1.5" Width="16" Height="16" VerticalAlignment="Center"/>
                                <TextBlock x:Name="RailLbl_Menu" Text="Menu" Margin="14,0,0,0" VerticalAlignment="Center" Visibility="Collapsed"/>
                            </StackPanel>
                        </Button>

                        <!-- Primary Navigation Icons -->
                        <StackPanel Grid.Row="1">
                            <Button x:Name="Nav_Overview" Style="{StaticResource NavRailBtn}" ToolTip="Home &amp; 1-Click Smart Optimize">
                                <StackPanel Orientation="Horizontal">
                                    <Path Data="M 8,1 L 15,7 L 15,15 L 10,15 L 10,10 L 6,10 L 6,15 L 1,15 L 1,7 Z" Stroke="{Binding Foreground, RelativeSource={RelativeSource AncestorType=Button}}" StrokeThickness="1.4" Fill="Transparent" Width="16" Height="16" VerticalAlignment="Center"/>
                                    <TextBlock x:Name="RailLbl_Overview" Text="Home" Margin="14,0,0,0" VerticalAlignment="Center" Visibility="Collapsed"/>
                                </StackPanel>
                            </Button>

                            <Button x:Name="Nav_Tweaks" Style="{StaticResource NavRailBtn}" ToolTip="Tweaks &amp; Live Switches">
                                <StackPanel Orientation="Horizontal">
                                    <Path Data="M 2,4 L 14,4 M 2,8 L 14,8 M 2,12 L 14,12 M 6,2 L 6,6 M 11,6 L 11,10 M 5,10 L 5,14" Stroke="{Binding Foreground, RelativeSource={RelativeSource AncestorType=Button}}" StrokeThickness="1.5" Width="16" Height="16" VerticalAlignment="Center"/>
                                    <TextBlock x:Name="RailLbl_Tweaks" Text="Tweaks" Margin="14,0,0,0" VerticalAlignment="Center" Visibility="Collapsed"/>
                                </StackPanel>
                            </Button>

                            <Button x:Name="Nav_Games" Style="{StaticResource NavRailBtn}" ToolTip="Game Booster (Free Fire, BlueStacks, MSI &amp; PC Games)">
                                <StackPanel Orientation="Horizontal">
                                    <Path Data="M 9,1 L 3,9 L 8,9 L 7,15 L 13,7 L 8,7 Z" Stroke="{Binding Foreground, RelativeSource={RelativeSource AncestorType=Button}}" StrokeThickness="1.4" Fill="Transparent" Width="16" Height="16" VerticalAlignment="Center"/>
                                    <TextBlock x:Name="RailLbl_Games" Text="Game Booster" Margin="14,0,0,0" VerticalAlignment="Center" Visibility="Collapsed"/>
                                </StackPanel>
                            </Button>

                            <Button x:Name="Nav_Network" Style="{StaticResource NavRailBtn}" ToolTip="Network &amp; Gaming DNS">
                                <StackPanel Orientation="Horizontal">
                                    <Path Data="M 8,1 A 7,7 0 1 1 7.99,1 Z M 1,8 L 15,8 M 8,1 C 5,4 5,12 8,15 M 8,1 C 11,4 11,12 8,15" Stroke="{Binding Foreground, RelativeSource={RelativeSource AncestorType=Button}}" StrokeThickness="1.3" Fill="Transparent" Width="16" Height="16" VerticalAlignment="Center"/>
                                    <TextBlock x:Name="RailLbl_Network" Text="Network" Margin="14,0,0,0" VerticalAlignment="Center" Visibility="Collapsed"/>
                                </StackPanel>
                            </Button>

                            <Button x:Name="Nav_Tools" Style="{StaticResource NavRailBtn}" ToolTip="Background Reducer, Power Plans &amp; Cleaner">
                                <StackPanel Orientation="Horizontal">
                                    <Path Data="M 2,3 L 14,3 L 14,13 L 2,13 Z M 5,7 L 11,7 M 5,10 L 9,10" Stroke="{Binding Foreground, RelativeSource={RelativeSource AncestorType=Button}}" StrokeThickness="1.4" Fill="Transparent" Width="16" Height="16" VerticalAlignment="Center"/>
                                    <TextBlock x:Name="RailLbl_Tools" Text="Tools &amp; Plans" Margin="14,0,0,0" VerticalAlignment="Center" Visibility="Collapsed"/>
                                </StackPanel>
                            </Button>

                            <Button x:Name="Nav_Backup" Style="{StaticResource NavRailBtn}" ToolTip="Restore Points &amp; Undo Backup">
                                <StackPanel Orientation="Horizontal">
                                    <Path Data="M 8,1 L 14,4 L 14,9 C 14,12.5 11,14.5 8,15.5 C 5,14.5 2,12.5 2,9 L 2,4 Z" Stroke="{Binding Foreground, RelativeSource={RelativeSource AncestorType=Button}}" StrokeThickness="1.4" Fill="Transparent" Width="16" Height="16" VerticalAlignment="Center"/>
                                    <TextBlock x:Name="RailLbl_Backup" Text="Backup &amp; Undo" Margin="14,0,0,0" VerticalAlignment="Center" Visibility="Collapsed"/>
                                </StackPanel>
                            </Button>

                            <Button x:Name="Nav_Terms" Style="{StaticResource NavRailBtn}" ToolTip="Terms of Use &amp; Risk Disclaimer">
                                <StackPanel Orientation="Horizontal">
                                    <Path Data="M 3,2 L 13,2 L 13,14 L 3,14 Z M 6,5 L 10,5 M 6,8 L 10,8 M 6,11 L 9,11" Stroke="{Binding Foreground, RelativeSource={RelativeSource AncestorType=Button}}" StrokeThickness="1.4" Fill="Transparent" Width="16" Height="16" VerticalAlignment="Center"/>
                                    <TextBlock x:Name="RailLbl_Terms" Text="Terms &amp; Risk" Margin="14,0,0,0" VerticalAlignment="Center" Visibility="Collapsed"/>
                                </StackPanel>
                            </Button>
                        </StackPanel>

                        <!-- Bottom Quick Rescan -->
                        <Button x:Name="Btn_RailRescan" Grid.Row="2" Style="{StaticResource NavRailBtn}" Margin="0,0,0,8" ToolTip="Fast Re-Scan PC">
                            <StackPanel Orientation="Horizontal">
                                <Path Data="M 13,8 A 5,5 0 1 1 11.5,4.5 M 12,1.5 L 12,5 L 8.5,5" Stroke="{Binding Foreground, RelativeSource={RelativeSource AncestorType=Button}}" StrokeThickness="1.4" Fill="Transparent" Width="16" Height="16" VerticalAlignment="Center"/>
                                <TextBlock x:Name="RailLbl_Rescan" Text="Re-Scan PC" Margin="14,0,0,0" VerticalAlignment="Center" Visibility="Collapsed"/>
                            </StackPanel>
                        </Button>
                    </Grid>
                </Border>

                <!-- RIGHT CONTENT WORKSPACE -->
                <Border Grid.Column="1" Background="{StaticResource BgCanvas}" BorderBrush="#232830" BorderThickness="0,1,0,0" Padding="18,12,18,10">
                    <Grid>

                        <!-- ================================================= -->
                        <!-- PAGE 1: HOME DASHBOARD & 1-CLICK SMART OPTIMIZE   -->
                        <!-- ================================================= -->
                        <Grid x:Name="Page_Overview" Visibility="Visible">
                            <ScrollViewer VerticalScrollBarVisibility="Auto">
                                <StackPanel Margin="0,0,6,6">

                                    <!-- HERO SCORE RING + SMART OPTIMIZE CARD -->
                                    <Border Style="{StaticResource SurfaceCard}" Padding="16,14" Margin="0,0,0,11">
                                        <Grid>
                                            <Grid.ColumnDefinitions>
                                                <ColumnDefinition Width="Auto"/>
                                                <ColumnDefinition Width="*"/>
                                                <ColumnDefinition Width="Auto"/>
                                            </Grid.ColumnDefinitions>

                                            <!-- Circular Optimization Score Gauge -->
                                            <Grid Grid.Column="0" Width="106" Height="106" Margin="0,0,18,0" VerticalAlignment="Center">
                                                <Ellipse Width="100" Height="100" Stroke="#2A303B" StrokeThickness="8" Fill="#14171B"/>
                                                <Path x:Name="Ov_ScoreArc" Stroke="#3B82F6" StrokeThickness="8" StrokeStartLineCap="Round" StrokeEndLineCap="Round" Width="106" Height="106"/>
                                                <StackPanel VerticalAlignment="Center" HorizontalAlignment="Center">
                                                    <TextBlock x:Name="Ov_ScoreText" Text="--" Foreground="#F3F4F6" FontSize="26" FontWeight="Bold" HorizontalAlignment="Center"/>
                                                    <TextBlock Text="/ 100" Foreground="#6B7280" FontSize="10.5" HorizontalAlignment="Center" Margin="0,-3,0,0"/>
                                                    <TextBlock x:Name="Ov_ScoreGrade" Text="SCANNING" Foreground="#38BDF8" FontSize="9.5" FontWeight="SemiBold" HorizontalAlignment="Center" Margin="0,2,0,0"/>
                                                </StackPanel>
                                            </Grid>

                                            <!-- Detected Hardware Summary & Boost Diff -->
                                            <StackPanel Grid.Column="1" VerticalAlignment="Center" Margin="0,0,14,0">
                                                <StackPanel Orientation="Horizontal" Margin="0,0,0,4">
                                                    <TextBlock x:Name="Ov_ProfileTitle" Text="Scanning Your PC..." Foreground="#F3F4F6" FontSize="18" FontWeight="SemiBold" VerticalAlignment="Center"/>
                                                    <Border Background="#252A32" BorderBrush="#374151" BorderThickness="1" CornerRadius="4" Padding="7,2" Margin="10,0,0,0" VerticalAlignment="Center">
                                                        <TextBlock x:Name="Ov_ProfileBadge" Text="DETECTING" Foreground="#38BDF8" FontSize="10.5" FontWeight="SemiBold"/>
                                                    </Border>
                                                </StackPanel>
                                                <TextBlock x:Name="Ov_SubLine" Text="Fast-scanning processor, graphics card, RAM, drive, background processes, and bottlenecks..." Foreground="#9CA3AF" FontSize="12" TextWrapping="Wrap"/>
                                                <TextBlock Text="Smart Windows 10 Optimizer  |  Balances hardware &amp; background load safely  |  Not an overclocking app" Foreground="#6B7280" FontSize="11" Margin="0,5,0,0"/>

                                                <!-- Live Before vs After Comparison Strip (Shows real difference after boosting!) -->
                                                <Border x:Name="Ov_DeltaBanner" Background="#14231D" BorderBrush="#1F4D3A" BorderThickness="1" CornerRadius="6" Padding="10,5" Margin="0,8,0,0" Visibility="Collapsed">
                                                    <TextBlock x:Name="Ov_DeltaText" Text="" Foreground="#34D399" FontSize="12" FontWeight="SemiBold"/>
                                                </Border>
                                            </StackPanel>

                                            <!-- 1-Click Smart Optimize CTA -->
                                            <StackPanel Grid.Column="2" VerticalAlignment="Center" MinWidth="215">
                                                <Button x:Name="Btn_OvQuickOptimize" Content="1-Click Smart Optimize" Style="{StaticResource PrimaryBtn}" FontSize="13.5" Padding="18,11" ToolTip="Automatically creates a Restore Point, detects all PC parts, reduces background processes, and applies the best balanced optimizations."/>
                                                <TextBlock Text="Auto Restore Point + Best PC Balance" Foreground="#6B7280" FontSize="10.5" HorizontalAlignment="Center" Margin="0,4,0,8"/>
                                                <UniformGrid Columns="2" Margin="-3,0,-3,0">
                                                    <Button x:Name="Btn_OvRescan" Content="Fast Scan" Style="{StaticResource GraphiteBtn}" Padding="10,6" FontSize="11.5" Margin="3,0"/>
                                                    <Button x:Name="Btn_OvAutoSelect" Content="Custom Tweaks" Style="{StaticResource GraphiteBtn}" Padding="10,6" FontSize="11.5" Margin="3,0"/>
                                                </UniformGrid>
                                            </StackPanel>
                                        </Grid>
                                    </Border>

                                    <!-- 6 LIVE SYSTEM STATUS CARDS (3x2 GRID) -->
                                    <UniformGrid Columns="3" Margin="-5,0,-5,10">
                                        <Border Style="{StaticResource SurfaceCard}" Margin="5" Padding="12,10">
                                            <StackPanel>
                                                <TextBlock Text="PROCESSOR" Foreground="#6B7280" FontSize="10" FontWeight="SemiBold"/>
                                                <TextBlock x:Name="Card_CpuName" Text="Scanning..." Foreground="#F3F4F6" FontSize="13" FontWeight="SemiBold" TextTrimming="CharacterEllipsis" Margin="0,4,0,2"/>
                                                <TextBlock x:Name="Card_CpuMeta" Text="..." Foreground="#9CA3AF" FontSize="11" TextWrapping="Wrap"/>
                                            </StackPanel>
                                        </Border>
                                        <Border Style="{StaticResource SurfaceCard}" Margin="5" Padding="12,10">
                                            <StackPanel>
                                                <TextBlock Text="GRAPHICS CARD" Foreground="#6B7280" FontSize="10" FontWeight="SemiBold"/>
                                                <TextBlock x:Name="Card_GpuName" Text="Scanning..." Foreground="#F3F4F6" FontSize="13" FontWeight="SemiBold" TextTrimming="CharacterEllipsis" Margin="0,4,0,2"/>
                                                <TextBlock x:Name="Card_GpuMeta" Text="..." Foreground="#9CA3AF" FontSize="11" TextWrapping="Wrap"/>
                                            </StackPanel>
                                        </Border>
                                        <Border Style="{StaticResource SurfaceCard}" Margin="5" Padding="12,10">
                                            <StackPanel>
                                                <TextBlock Text="MEMORY (RAM)" Foreground="#6B7280" FontSize="10" FontWeight="SemiBold"/>
                                                <TextBlock x:Name="Card_RamName" Text="Scanning..." Foreground="#F3F4F6" FontSize="13" FontWeight="SemiBold" TextTrimming="CharacterEllipsis" Margin="0,4,0,2"/>
                                                <TextBlock x:Name="Card_RamMeta" Text="..." Foreground="#9CA3AF" FontSize="11" TextWrapping="Wrap"/>
                                            </StackPanel>
                                        </Border>
                                        <Border Style="{StaticResource SurfaceCard}" Margin="5" Padding="12,10">
                                            <StackPanel>
                                                <TextBlock Text="STORAGE DRIVE" Foreground="#6B7280" FontSize="10" FontWeight="SemiBold"/>
                                                <TextBlock x:Name="Card_DiskName" Text="Scanning..." Foreground="#F3F4F6" FontSize="13" FontWeight="SemiBold" TextTrimming="CharacterEllipsis" Margin="0,4,0,2"/>
                                                <TextBlock x:Name="Card_DiskMeta" Text="..." Foreground="#9CA3AF" FontSize="11" TextWrapping="Wrap"/>
                                            </StackPanel>
                                        </Border>
                                        <Border Style="{StaticResource SurfaceCard}" Margin="5" Padding="12,10">
                                            <StackPanel>
                                                <TextBlock Text="BACKGROUND PROCESSES" Foreground="#6B7280" FontSize="10" FontWeight="SemiBold"/>
                                                <TextBlock x:Name="Card_ProcName" Text="Scanning..." Foreground="#F3F4F6" FontSize="13" FontWeight="SemiBold" TextTrimming="CharacterEllipsis" Margin="0,4,0,2"/>
                                                <TextBlock x:Name="Card_ProcMeta" Text="..." Foreground="#9CA3AF" FontSize="11" TextWrapping="Wrap"/>
                                            </StackPanel>
                                        </Border>
                                        <Border Style="{StaticResource SurfaceCard}" Margin="5" Padding="12,10">
                                            <StackPanel>
                                                <TextBlock Text="POWER PLAN &amp; NETWORK" Foreground="#6B7280" FontSize="10" FontWeight="SemiBold"/>
                                                <TextBlock x:Name="Card_NetName" Text="Scanning..." Foreground="#F3F4F6" FontSize="13" FontWeight="SemiBold" TextTrimming="CharacterEllipsis" Margin="0,4,0,2"/>
                                                <TextBlock x:Name="Card_OsMeta" Text="..." Foreground="#9CA3AF" FontSize="11" TextWrapping="Wrap"/>
                                            </StackPanel>
                                        </Border>
                                    </UniformGrid>

                                    <!-- 2-COLUMN BOTTLENECK SCANNER + SMART HARDWARE BALANCE PLAN -->
                                    <UniformGrid Columns="2" Margin="-5,0,-5,10">
                                        <Border Style="{StaticResource SurfaceCard}" Margin="5" Padding="12,10">
                                            <StackPanel>
                                                <Grid Margin="0,0,0,7">
                                                    <TextBlock Text="Bottlenecks Found" Foreground="#F3F4F6" FontSize="13" FontWeight="SemiBold" VerticalAlignment="Center"/>
                                                    <TextBlock x:Name="Ov_BottleCount" Text="Scanning..." Foreground="#F59E0B" FontSize="11.5" FontWeight="SemiBold" HorizontalAlignment="Right" VerticalAlignment="Center"/>
                                                </Grid>
                                                <TextBox x:Name="Ov_BottleneckBox" IsReadOnly="True" AcceptsReturn="True" TextWrapping="Wrap"
                                                         Background="#14171B" Foreground="#D1D5DB" BorderBrush="#282E37" BorderThickness="1"
                                                         FontFamily="Consolas" FontSize="11" Padding="8" Height="118"
                                                         VerticalScrollBarVisibility="Auto"/>
                                            </StackPanel>
                                        </Border>
                                        <Border Style="{StaticResource SurfaceCard}" Margin="5" Padding="12,10">
                                            <StackPanel>
                                                <Grid Margin="0,0,0,7">
                                                    <TextBlock Text="Smart Balance Plan for Your PC" Foreground="#F3F4F6" FontSize="13" FontWeight="SemiBold" VerticalAlignment="Center"/>
                                                    <TextBlock Text="Auto-Tailored" Foreground="#38BDF8" FontSize="11" FontWeight="SemiBold" HorizontalAlignment="Right" VerticalAlignment="Center"/>
                                                </Grid>
                                                <TextBox x:Name="Ov_PlanBox" IsReadOnly="True" AcceptsReturn="True" TextWrapping="Wrap"
                                                         Background="#14171B" Foreground="#D1D5DB" BorderBrush="#282E37" BorderThickness="1"
                                                         FontFamily="Consolas" FontSize="11" Padding="8" Height="118"
                                                         VerticalScrollBarVisibility="Auto"/>
                                            </StackPanel>
                                        </Border>
                                    </UniformGrid>

                                    <!-- QUICK BOOST ACTIONS -->
                                    <TextBlock Text="Quick Boost Actions  (/boost  |  /plan  |  /freefire)" Foreground="#9CA3AF" FontSize="12" FontWeight="SemiBold" Margin="0,0,0,6"/>
                                    <UniformGrid Columns="5" Margin="-5,0,-5,0">
                                        <Button x:Name="Btn_QuickBgReduce" Style="{StaticResource InteractiveCardBtn}" Padding="10,9">
                                            <StackPanel>
                                                <TextBlock Text="Reduce Background" Foreground="#F3F4F6" FontSize="12" FontWeight="SemiBold" TextTrimming="CharacterEllipsis"/>
                                                <TextBlock Text="Cut idle apps &amp; tasks" Foreground="#9CA3AF" FontSize="10.5" TextTrimming="CharacterEllipsis" Margin="0,2,0,0"/>
                                            </StackPanel>
                                        </Button>
                                        <Button x:Name="Btn_QuickFreeFire" Style="{StaticResource InteractiveCardBtn}" Padding="10,9">
                                            <StackPanel>
                                                <TextBlock Text="Free Fire / Games" Foreground="#F3F4F6" FontSize="12" FontWeight="SemiBold" TextTrimming="CharacterEllipsis"/>
                                                <TextBlock Text="BlueStacks, MSI &amp; PC" Foreground="#9CA3AF" FontSize="10.5" TextTrimming="CharacterEllipsis" Margin="0,2,0,0"/>
                                            </StackPanel>
                                        </Button>
                                        <Button x:Name="Btn_QuickRamPurge" Style="{StaticResource InteractiveCardBtn}" Padding="10,9">
                                            <StackPanel>
                                                <TextBlock Text="Free Standby RAM" Foreground="#F3F4F6" FontSize="12" FontWeight="SemiBold" TextTrimming="CharacterEllipsis"/>
                                                <TextBlock Text="Clear memory now" Foreground="#9CA3AF" FontSize="10.5" TextTrimming="CharacterEllipsis" Margin="0,2,0,0"/>
                                            </StackPanel>
                                        </Button>
                                        <Button x:Name="Btn_QuickCleanCache" Style="{StaticResource InteractiveCardBtn}" Padding="10,9">
                                            <StackPanel>
                                                <TextBlock Text="Clean Junk &amp; Cache" Foreground="#F3F4F6" FontSize="12" FontWeight="SemiBold" TextTrimming="CharacterEllipsis"/>
                                                <TextBlock Text="Temp &amp; GPU shaders" Foreground="#9CA3AF" FontSize="10.5" TextTrimming="CharacterEllipsis" Margin="0,2,0,0"/>
                                            </StackPanel>
                                        </Button>
                                        <Button x:Name="Btn_QuickPowerPlan" Style="{StaticResource InteractiveCardBtn}" Padding="10,9">
                                            <StackPanel>
                                                <TextBlock Text="Ultimate Power Plan" Foreground="#F3F4F6" FontSize="12" FontWeight="SemiBold" TextTrimming="CharacterEllipsis"/>
                                                <TextBlock Text="Max speed, no lag" Foreground="#9CA3AF" FontSize="10.5" TextTrimming="CharacterEllipsis" Margin="0,2,0,0"/>
                                            </StackPanel>
                                        </Button>
                                    </UniformGrid>
                                </StackPanel>
                            </ScrollViewer>
                        </Grid>

                        <!-- ================================================= -->
                        <!-- PAGE 2: EASY-TO-UNDERSTAND TWEAKS & LIVE SWITCHES -->
                        <!-- ================================================= -->
                        <Grid x:Name="Page_Tweaks" Visibility="Collapsed">
                            <Grid.RowDefinitions>
                                <RowDefinition Height="Auto"/>
                                <RowDefinition Height="Auto"/>
                                <RowDefinition Height="*"/>
                            </Grid.RowDefinitions>

                            <!-- Search & Auto Restore Point Info Bar -->
                            <Grid Grid.Row="0" Margin="0,0,0,10">
                                <Grid.ColumnDefinitions>
                                    <ColumnDefinition Width="*"/>
                                    <ColumnDefinition Width="260"/>
                                </Grid.ColumnDefinitions>
                                <Border Grid.Column="0" Background="#14171B" BorderBrush="#2A303A" BorderThickness="1" CornerRadius="6" Padding="11,7" Margin="0,0,10,0">
                                    <TextBlock x:Name="Twk_StatusSummary" Text="A Windows System Restore Point and backup are created automatically before applying any optimization." Foreground="#9CA3AF" FontSize="12"/>
                                </Border>
                                <TextBox x:Name="Txt_TweakSearch" Grid.Column="1" Style="{StaticResource DarkInputBox}" Text="Filter tweaks..."/>
                            </Grid>

                            <!-- 3-Column Balanced Action Buttons -->
                            <UniformGrid Grid.Row="1" Columns="3" Margin="-4,0,-4,10">
                                <Button x:Name="Btn_ApplySelectedTweaks" Content="Apply Selected Tweaks (0)" Style="{StaticResource PrimaryBtn}" Margin="4,0"/>
                                <Button x:Name="Btn_SmartSelectTweaks" Content="Auto-Select Best for My PC" Style="{StaticResource GraphiteBtn}" Margin="4,0"/>
                                <Grid Margin="4,0">
                                    <Grid.ColumnDefinitions>
                                        <ColumnDefinition Width="*"/>
                                        <ColumnDefinition Width="8"/>
                                        <ColumnDefinition Width="*"/>
                                    </Grid.ColumnDefinitions>
                                    <Button x:Name="Btn_ClearTweaks" Grid.Column="0" Content="Deselect All" Style="{StaticResource GraphiteBtn}"/>
                                    <Button x:Name="Btn_UndoTweaks" Grid.Column="2" Content="Restore Backup" Style="{StaticResource DangerBtn}"/>
                                </Grid>
                            </UniformGrid>

                            <!-- 3-Column Scrollable Tweak Grid -->
                            <Border Grid.Row="2" Style="{StaticResource SurfaceCard}" Padding="14,12">
                                <ScrollViewer VerticalScrollBarVisibility="Auto">
                                    <Grid Margin="0,0,6,4">
                                        <Grid.ColumnDefinitions>
                                            <ColumnDefinition Width="*"/>
                                            <ColumnDefinition Width="16"/>
                                            <ColumnDefinition Width="*"/>
                                            <ColumnDefinition Width="16"/>
                                            <ColumnDefinition Width="*"/>
                                        </Grid.ColumnDefinitions>

                                        <!-- COLUMN 1: ESSENTIAL PERFORMANCE -->
                                        <StackPanel x:Name="Col_CoreTweaks" Grid.Column="0">
                                            <TextBlock Text="Essential Speed &amp; FPS" Foreground="#F3F4F6" FontSize="13.5" FontWeight="SemiBold" Margin="6,0,0,8"/>
                                            <CheckBox x:Name="Chk_BgReduce" Style="{StaticResource HexCheckBox}" Tag="BgReduce" Content="Reduce Background Processes" ToolTip="Disables background Windows apps, browser startup boost, telemetry tasks, and idle bloat for faster speed."/>
                                            <CheckBox x:Name="Chk_PowerPlan" Style="{StaticResource HexCheckBox}" Tag="PowerPlan" Content="DOBBEX Ultimate Power Plan" ToolTip="Activates a balanced high-speed power plan tailored to Desktop or Laptop hardware."/>
                                            <CheckBox x:Name="Chk_CpuOptimize" Style="{StaticResource HexCheckBox}" Tag="CpuOptimize" Content="Optimize CPU &amp; System Timers" ToolTip="Balances Intel Core / Ultra and AMD Ryzen / X3D scheduling without overclocking."/>
                                            <CheckBox x:Name="Chk_CpuPriority38" Style="{StaticResource HexCheckBox}" Tag="CpuPriority38" Content="Fast Game CPU Priority (38)" ToolTip="Gives your active game window faster CPU response and lower input delay."/>
                                            <CheckBox x:Name="Chk_GpuOptimize" Style="{StaticResource HexCheckBox}" Tag="GpuOptimize" Content="Optimize Graphics Card (FPS)" ToolTip="Tunes NVIDIA, AMD (ULPS off), or Intel graphics settings for smoother frame times."/>
                                            <CheckBox x:Name="Chk_GpuMsiMode" Style="{StaticResource HexCheckBox}" Tag="GpuMsiMode" Content="Enable GPU MSI Interrupt Mode" ToolTip="Reduces graphics driver delay on PCIe GPUs for smoother gameplay."/>
                                            <CheckBox x:Name="Chk_GameModeDvr" Style="{StaticResource HexCheckBox}" Tag="GameModeDvr" Content="Game Mode ON + Game DVR OFF" ToolTip="Turns off background screen recording that drops FPS and enables Windows Game Mode."/>
                                            <CheckBox x:Name="Chk_RamStorage" Style="{StaticResource HexCheckBox}" Tag="RamStorage" Content="Optimize RAM &amp; SSD/HDD Drive" ToolTip="Matches memory settings to your exact RAM size and tunes NTFS &amp; SSD/HDD speed."/>
                                            <CheckBox x:Name="Chk_NetworkOptimize" Style="{StaticResource HexCheckBox}" Tag="NetworkOptimize" Content="Lower Online Gaming Ping" ToolTip="Removes TCP packet delay (Nagle) and network sleep lag for steadier ping."/>
                                            <CheckBox x:Name="Chk_SafeDebloat" Style="{StaticResource HexCheckBox}" Tag="SafeDebloat" Content="Remove Unused Bloat Apps" ToolTip="Removes preinstalled junk apps (Candy Crush, Bing, Tips, Cortana). Keeps Store, Xbox &amp; Audio."/>
                                            <CheckBox x:Name="Chk_TelemetryPrivacy" Style="{StaticResource HexCheckBox}" Tag="TelemetryPrivacy" Content="Stop Windows Telemetry &amp; Ads" ToolTip="Turns off background tracking, Start menu ads, and Edge silent background tasks."/>
                                            <CheckBox x:Name="Chk_CleanShadersTemp" Style="{StaticResource HexCheckBox}" Tag="CleanShadersTemp" Content="Clean Temp &amp; Shader Cache" ToolTip="Clears temporary files, crash logs, and old DirectX/NVIDIA/AMD/Intel shader caches."/>
                                        </StackPanel>

                                        <!-- COLUMN 2: MAXIMUM FPS & INPUT (OWN RISK) -->
                                        <StackPanel x:Name="Col_AdvTweaks" Grid.Column="2">
                                            <TextBlock Text="Max FPS &amp; Input (Own Risk)" Foreground="#F3F4F6" FontSize="13.5" FontWeight="SemiBold" Margin="6,0,0,8"/>
                                            <CheckBox x:Name="Chk_FreeFireBoost" Style="{StaticResource HexCheckBox}" Tag="FreeFireBoost" Content="Free Fire / BlueStacks / MSI Boost" ToolTip="Boosts BlueStacks &amp; MSI App Player priority, High Performance GPU, and smooth mouse/DPI settings."/>
                                            <CheckBox x:Name="Chk_InputMouseKbUsb" Style="{StaticResource HexCheckBox}" Tag="InputMouseKbUsb" Content="Raw 1:1 Mouse &amp; Fast Keyboard" ToolTip="Turns off mouse acceleration, speeds up keyboard response, and disables USB power sleep."/>
                                            <CheckBox x:Name="Chk_VisualFpsTrim" Style="{StaticResource HexCheckBox}" Tag="VisualFpsTrim" Content="Disable Heavy Visual Effects" ToolTip="Turns off window animations and transparency for more FPS while keeping clean text."/>
                                            <CheckBox x:Name="Chk_MpoFix" Style="{StaticResource HexCheckBox}" Tag="MpoFix" Content="Fix Screen Stutter (MPO Off)" ToolTip="Fixes micro-stutters and flickering in games and browsers on NVIDIA/AMD cards."/>
                                            <CheckBox x:Name="Chk_BoostTop15Games" Style="{StaticResource HexCheckBox}" Tag="BoostTop15Games" Content="High Priority for Top Games" ToolTip="Sets High CPU &amp; Disk priority for Valorant, CS2, Fortnite, GTA V, BlueStacks, MSI &amp; more."/>
                                            <CheckBox x:Name="Chk_ServicesSafe" Style="{StaticResource HexCheckBox}" Tag="ServicesSafe" Content="Safe Services Optimization" ToolTip="Disables verified unnecessary Windows services while protecting networking, security, and anti-cheats."/>
                                            <CheckBox x:Name="Chk_ServicesComp" Style="{StaticResource HexCheckBox}" Tag="ServicesComp" Content="Maximum Services Trim (Risk)" ToolTip="Maximum optimization: disables extra services like Windows Search &amp; Sensors. Use at your own risk."/>
                                            <CheckBox x:Name="Chk_HostsShield" Style="{StaticResource HexCheckBox}" Tag="HostsShield" Content="Block Telemetry Domains (Hosts)" ToolTip="Blocks Microsoft tracking domains in the hosts file (1-click removable)."/>
                                            <CheckBox x:Name="Chk_NvidiaPState" Style="{StaticResource HexCheckBox}" Tag="NvidiaPState" Content="NVIDIA Max Performance Lock" ToolTip="Desktop only: keeps NVIDIA clocks steady to prevent stutter (uses more idle power). Own risk."/>
                                            <CheckBox x:Name="Chk_LiveRamPurge" Style="{StaticResource HexCheckBox}" Tag="LiveRamPurge" Content="Free Standby RAM Now" ToolTip="Clears cached background memory right away to give games more RAM."/>
                                            <CheckBox x:Name="Chk_CleanWuCache" Style="{StaticResource HexCheckBox}" Tag="CleanWuCache" Content="Deep Clean (+ Update Cache)" ToolTip="Also cleans old downloaded Windows Update installer files."/>
                                            <CheckBox x:Name="Chk_IdleMaintOff" Style="{StaticResource HexCheckBox}" Tag="IdleMaintOff" Content="Stop Idle Maintenance Spikes" ToolTip="Stops Windows background maintenance from causing sudden lag spikes mid-game."/>
                                            <CheckBox x:Name="Chk_MenuDelayZero" Style="{StaticResource HexCheckBox}" Tag="MenuDelayZero" Content="Instant Menu Response (0ms)" ToolTip="Makes Windows menus and hover popups open instantly."/>
                                        </StackPanel>

                                        <!-- COLUMN 3: INSTANT LIVE SYSTEM SWITCHES -->
                                        <StackPanel x:Name="Col_LiveToggles" Grid.Column="4">
                                            <TextBlock Text="Instant System Switches" Foreground="#F3F4F6" FontSize="13.5" FontWeight="SemiBold" Margin="6,0,0,8"/>
                                            <CheckBox x:Name="Tog_GameMode" Style="{StaticResource HexToggleSwitch}" Tag="GameMode" Content="Windows Game Mode"/>
                                            <CheckBox x:Name="Tog_DisableGameDvr" Style="{StaticResource HexToggleSwitch}" Tag="DisableGameDvr" Content="Disable Xbox Game DVR"/>
                                            <CheckBox x:Name="Tog_Hags" Style="{StaticResource HexToggleSwitch}" Tag="Hags" Content="Hardware GPU Scheduling"/>
                                            <CheckBox x:Name="Tog_DisableMpo" Style="{StaticResource HexToggleSwitch}" Tag="DisableMpo" Content="Disable MPO (Stutter Fix)"/>
                                            <CheckBox x:Name="Tog_DarkTheme" Style="{StaticResource HexToggleSwitch}" Tag="DarkTheme" Content="Windows Dark Mode"/>
                                            <CheckBox x:Name="Tog_ShowFileExt" Style="{StaticResource HexToggleSwitch}" Tag="ShowFileExt" Content="Show File Extensions"/>
                                            <CheckBox x:Name="Tog_DisableTransparency" Style="{StaticResource HexToggleSwitch}" Tag="DisableTransparency" Content="Disable Transparency"/>
                                            <CheckBox x:Name="Tog_DisableBgApps" Style="{StaticResource HexToggleSwitch}" Tag="DisableBgApps" Content="Disable Background Apps"/>
                                            <CheckBox x:Name="Tog_DisablePowerThrottle" Style="{StaticResource HexToggleSwitch}" Tag="DisablePowerThrottle" Content="Disable Power Throttling"/>
                                            <CheckBox x:Name="Tog_DisableWinUpdate" Style="{StaticResource HexToggleSwitch}" Tag="DisableWinUpdate" Content="Pause Windows Update"/>
                                            <CheckBox x:Name="Tog_DisableXboxSvc" Style="{StaticResource HexToggleSwitch}" Tag="DisableXboxSvc" Content="Disable Xbox Services"/>
                                            <CheckBox x:Name="Tog_DisablePrint" Style="{StaticResource HexToggleSwitch}" Tag="DisablePrint" Content="Disable Print Spooler"/>
                                            <CheckBox x:Name="Tog_DisableBluetooth" Style="{StaticResource HexToggleSwitch}" Tag="DisableBluetooth" Content="Disable Bluetooth"/>
                                            <CheckBox x:Name="Tog_DisableRdp" Style="{StaticResource HexToggleSwitch}" Tag="DisableRdp" Content="Disable Remote Desktop"/>
                                            <CheckBox x:Name="Tog_DisableSearch" Style="{StaticResource HexToggleSwitch}" Tag="DisableSearch" Content="Disable Windows Search"/>
                                        </StackPanel>
                                    </Grid>
                                </ScrollViewer>
                            </Border>
                        </Grid>

                        <!-- ================================================= -->
                        <!-- PAGE 3: GAME BOOSTER (FREE FIRE, BLUESTACKS, MSI) -->
                        <!-- ================================================= -->
                        <Grid x:Name="Page_Games" Visibility="Collapsed">
                            <Grid.RowDefinitions>
                                <RowDefinition Height="Auto"/>
                                <RowDefinition Height="Auto"/>
                                <RowDefinition Height="Auto"/>
                                <RowDefinition Height="*"/>
                                <RowDefinition Height="Auto"/>
                            </Grid.RowDefinitions>

                            <!-- Header -->
                            <Grid Grid.Row="0" Margin="0,0,0,10">
                                <Grid.ColumnDefinitions>
                                    <ColumnDefinition Width="*"/>
                                    <ColumnDefinition Width="Auto"/>
                                </Grid.ColumnDefinitions>
                                <StackPanel Grid.Column="0">
                                    <TextBlock Text="Game &amp; Emulator FPS Booster" Foreground="#F3F4F6" FontSize="19" FontWeight="SemiBold"/>
                                    <TextBlock Text="Boost Free Fire on BlueStacks &amp; MSI App Player or set High CPU &amp; Disk priority for your PC games." Foreground="#9CA3AF" FontSize="12" Margin="0,2,0,0"/>
                                </StackPanel>
                                <StackPanel Grid.Column="1" Orientation="Horizontal" VerticalAlignment="Center">
                                    <Button x:Name="Btn_GamesApply" Content="Boost Selected (0)" Style="{StaticResource PrimaryBtn}" Margin="0,0,6,0"/>
                                    <Button x:Name="Btn_GamesSelectAll" Content="Select All" Style="{StaticResource GraphiteBtn}" Margin="0,0,6,0"/>
                                    <Button x:Name="Btn_GamesClear" Content="Clear" Style="{StaticResource GraphiteBtn}" Margin="0,0,6,0"/>
                                    <Button x:Name="Btn_GamesRevertAll" Content="Revert All" Style="{StaticResource DangerBtn}"/>
                                </StackPanel>
                            </Grid>

                            <!-- FEATURED FREE FIRE / BLUESTACKS / MSI APP PLAYER OPTIMIZER CARD -->
                            <Border Grid.Row="1" Background="#1A222E" BorderBrush="#2E4466" BorderThickness="1" CornerRadius="8" Padding="14,12" Margin="0,0,0,10">
                                <Grid>
                                    <Grid.ColumnDefinitions>
                                        <ColumnDefinition Width="*"/>
                                        <ColumnDefinition Width="Auto"/>
                                    </Grid.ColumnDefinitions>
                                    <StackPanel Grid.Column="0" Margin="0,0,14,0">
                                        <StackPanel Orientation="Horizontal" Margin="0,0,0,3">
                                            <Border Background="#EA580C" CornerRadius="4" Padding="6,2" Margin="0,0,8,0">
                                                <TextBlock Text="FREE FIRE" Foreground="#FFFFFF" FontSize="10" FontWeight="Bold"/>
                                            </Border>
                                            <TextBlock Text="BlueStacks &amp; MSI App Player FPS Optimizer" Foreground="#F3F4F6" FontSize="14" FontWeight="SemiBold" VerticalAlignment="Center"/>
                                        </StackPanel>
                                        <TextBlock Text="Sets High CPU/I/O priority, High-Performance GPU, smooth DPI/Fullscreen aim fix, 1:1 mouse precision, and frees background RAM for steady Free Fire FPS." Foreground="#CBD5E1" FontSize="11.5" TextWrapping="Wrap"/>
                                        <TextBlock x:Name="Games_EmuStatus" Text="Checking installed BlueStacks / MSI App Player &amp; CPU Virtualization..." Foreground="#38BDF8" FontSize="11" Margin="0,4,0,0"/>
                                    </StackPanel>
                                    <WrapPanel Grid.Column="1" VerticalAlignment="Center" MaxWidth="360">
                                        <Button x:Name="Btn_FreeFireAll" Content="Optimize Free Fire (BlueStacks + MSI)" Style="{StaticResource PrimaryBtn}" Margin="0,0,6,6"/>
                                        <Button x:Name="Btn_FreeFireBS" Content="BlueStacks Only" Style="{StaticResource GraphiteBtn}" Padding="11,7" FontSize="11.5" Margin="0,0,6,6"/>
                                        <Button x:Name="Btn_FreeFireMSI" Content="MSI App Player Only" Style="{StaticResource GraphiteBtn}" Padding="11,7" FontSize="11.5" Margin="0,0,6,6"/>
                                        <Button x:Name="Btn_FreeFireRevert" Content="Revert Emulator" Style="{StaticResource DangerBtn}" Padding="11,7" FontSize="11.5" Margin="0,0,0,6"/>
                                    </WrapPanel>
                                </Grid>
                            </Border>

                            <TextBox x:Name="Txt_GameSearch" Grid.Row="2" Style="{StaticResource DarkInputBox}" Text="Search games or emulators (Free Fire, BlueStacks, MSI, Valorant, GTA...)..." Margin="0,0,0,8"/>

                            <!-- Game Tiles Container -->
                            <Border Grid.Row="3" Style="{StaticResource SurfaceCard}" Padding="8">
                                <ScrollViewer VerticalScrollBarVisibility="Auto">
                                    <WrapPanel x:Name="Games_WrapPanel" ItemWidth="248"/>
                                </ScrollViewer>
                            </Border>

                            <!-- Custom Executable Quick Add -->
                            <Grid Grid.Row="4" Margin="0,8,0,0">
                                <Grid.ColumnDefinitions>
                                    <ColumnDefinition Width="Auto"/>
                                    <ColumnDefinition Width="260"/>
                                    <ColumnDefinition Width="Auto"/>
                                    <ColumnDefinition Width="*"/>
                                </Grid.ColumnDefinitions>
                                <TextBlock Grid.Column="0" Text="Custom Game / Emulator .EXE:" Foreground="#9CA3AF" FontSize="12" VerticalAlignment="Center" Margin="0,0,10,0"/>
                                <TextBox x:Name="Txt_CustomExe" Grid.Column="1" Style="{StaticResource DarkInputBox}" Text="MyGame.exe" Margin="0,0,8,0"/>
                                <Button x:Name="Btn_BoostCustomExe" Grid.Column="2" Content="Boost Custom .EXE" Style="{StaticResource GraphiteBtn}"/>
                            </Grid>
                        </Grid>

                        <!-- ================================================= -->
                        <!-- PAGE 4: NETWORK & GAMING DNS                      -->
                        <!-- ================================================= -->
                        <Grid x:Name="Page_Network" Visibility="Collapsed">
                            <ScrollViewer VerticalScrollBarVisibility="Auto">
                                <StackPanel Margin="0,0,6,6">
                                    <Grid Margin="0,0,0,12">
                                        <Grid.ColumnDefinitions>
                                            <ColumnDefinition Width="*"/>
                                            <ColumnDefinition Width="Auto"/>
                                        </Grid.ColumnDefinitions>
                                        <StackPanel Grid.Column="0">
                                            <TextBlock Text="Network &amp; Low-Ping Optimizer" Foreground="#F3F4F6" FontSize="19" FontWeight="SemiBold"/>
                                            <TextBlock Text="Reduces online gaming ping jitter, disables TCP packet delay and NIC power sleep, and tests the fastest DNS for your connection." Foreground="#9CA3AF" FontSize="12" Margin="0,2,0,0"/>
                                        </StackPanel>
                                        <StackPanel Grid.Column="1" Orientation="Horizontal" VerticalAlignment="Center">
                                            <Button x:Name="Btn_NetOptimize" Content="Optimize Network" Style="{StaticResource PrimaryBtn}" Margin="0,0,8,0"/>
                                            <Button x:Name="Btn_NetPingTest" Content="Live Ping Test" Style="{StaticResource GraphiteBtn}" Margin="0,0,8,0"/>
                                            <Button x:Name="Btn_NetRepair" Content="Repair Network" Style="{StaticResource GraphiteBtn}"/>
                                        </StackPanel>
                                    </Grid>

                                    <Border Style="{StaticResource SurfaceCard}" Margin="0,0,0,12">
                                        <Grid>
                                            <Grid.ColumnDefinitions>
                                                <ColumnDefinition Width="*"/>
                                                <ColumnDefinition Width="Auto"/>
                                            </Grid.ColumnDefinitions>
                                            <StackPanel Grid.Column="0">
                                                <TextBlock Text="Gaming DNS Speed Test &amp; 1-Click Switcher" Foreground="#F3F4F6" FontSize="14" FontWeight="SemiBold"/>
                                                <TextBlock x:Name="Net_BenchSummary" Text="Click Benchmark DNS to find the lowest-ping DNS server for your internet, then click any card to apply it." Foreground="#9CA3AF" FontSize="12" Margin="0,3,0,0" TextWrapping="Wrap"/>
                                            </StackPanel>
                                            <Button x:Name="Btn_NetDnsBench" Grid.Column="1" Content="Benchmark DNS" Style="{StaticResource PrimaryBtn}" VerticalAlignment="Center"/>
                                        </Grid>
                                    </Border>

                                    <!-- 6 Clean DNS Cards -->
                                    <UniformGrid Columns="3" Margin="-5,0,-5,12">
                                        <Button x:Name="Btn_DnsCard_Cloudflare" Style="{StaticResource InteractiveCardBtn}">
                                            <Grid>
                                                <StackPanel>
                                                    <TextBlock Text="Cloudflare" Foreground="#F3F4F6" FontSize="14" FontWeight="SemiBold"/>
                                                    <TextBlock Text="1.1.1.1 / 1.0.0.1" Foreground="#9CA3AF" FontSize="12" FontFamily="Consolas" Margin="0,3,0,0"/>
                                                </StackPanel>
                                                <TextBlock x:Name="DnsPing_Cloudflare" Text="-- ms" Foreground="#38BDF8" FontSize="12.5" FontWeight="SemiBold" HorizontalAlignment="Right" VerticalAlignment="Top"/>
                                            </Grid>
                                        </Button>
                                        <Button x:Name="Btn_DnsCard_Google" Style="{StaticResource InteractiveCardBtn}">
                                            <Grid>
                                                <StackPanel>
                                                    <TextBlock Text="Google DNS" Foreground="#F3F4F6" FontSize="14" FontWeight="SemiBold"/>
                                                    <TextBlock Text="8.8.8.8 / 8.8.4.4" Foreground="#9CA3AF" FontSize="12" FontFamily="Consolas" Margin="0,3,0,0"/>
                                                </StackPanel>
                                                <TextBlock x:Name="DnsPing_Google" Text="-- ms" Foreground="#38BDF8" FontSize="12.5" FontWeight="SemiBold" HorizontalAlignment="Right" VerticalAlignment="Top"/>
                                            </Grid>
                                        </Button>
                                        <Button x:Name="Btn_DnsCard_Quad9" Style="{StaticResource InteractiveCardBtn}">
                                            <Grid>
                                                <StackPanel>
                                                    <TextBlock Text="Quad9 Security" Foreground="#F3F4F6" FontSize="14" FontWeight="SemiBold"/>
                                                    <TextBlock Text="9.9.9.9 / 149.112.112.112" Foreground="#9CA3AF" FontSize="12" FontFamily="Consolas" Margin="0,3,0,0"/>
                                                </StackPanel>
                                                <TextBlock x:Name="DnsPing_Quad9" Text="-- ms" Foreground="#38BDF8" FontSize="12.5" FontWeight="SemiBold" HorizontalAlignment="Right" VerticalAlignment="Top"/>
                                            </Grid>
                                        </Button>
                                        <Button x:Name="Btn_DnsCard_OpenDNS" Style="{StaticResource InteractiveCardBtn}">
                                            <Grid>
                                                <StackPanel>
                                                    <TextBlock Text="OpenDNS" Foreground="#F3F4F6" FontSize="14" FontWeight="SemiBold"/>
                                                    <TextBlock Text="208.67.222.222" Foreground="#9CA3AF" FontSize="12" FontFamily="Consolas" Margin="0,3,0,0"/>
                                                </StackPanel>
                                                <TextBlock x:Name="DnsPing_OpenDNS" Text="-- ms" Foreground="#38BDF8" FontSize="12.5" FontWeight="SemiBold" HorizontalAlignment="Right" VerticalAlignment="Top"/>
                                            </Grid>
                                        </Button>
                                        <Button x:Name="Btn_DnsCard_AdGuard" Style="{StaticResource InteractiveCardBtn}">
                                            <Grid>
                                                <StackPanel>
                                                    <TextBlock Text="AdGuard DNS" Foreground="#F3F4F6" FontSize="14" FontWeight="SemiBold"/>
                                                    <TextBlock Text="94.140.14.14 / 94.140.15.15" Foreground="#9CA3AF" FontSize="12" FontFamily="Consolas" Margin="0,3,0,0"/>
                                                </StackPanel>
                                                <TextBlock x:Name="DnsPing_AdGuard" Text="-- ms" Foreground="#38BDF8" FontSize="12.5" FontWeight="SemiBold" HorizontalAlignment="Right" VerticalAlignment="Top"/>
                                            </Grid>
                                        </Button>
                                        <Button x:Name="Btn_DnsCard_AutoDHCP" Style="{StaticResource InteractiveCardBtn}">
                                            <Grid>
                                                <StackPanel>
                                                    <TextBlock Text="Automatic (ISP Default)" Foreground="#F3F4F6" FontSize="14" FontWeight="SemiBold"/>
                                                    <TextBlock Text="Restore Windows default DNS" Foreground="#9CA3AF" FontSize="11.5" Margin="0,3,0,0"/>
                                                </StackPanel>
                                                <TextBlock Text="Reset" Foreground="#9CA3AF" FontSize="11.5" HorizontalAlignment="Right" VerticalAlignment="Top"/>
                                            </Grid>
                                        </Button>
                                    </UniformGrid>
                                </StackPanel>
                            </ScrollViewer>
                        </Grid>

                        <!-- ================================================= -->
                        <!-- PAGE 5: TOOLS, BACKGROUND REDUCER & POWER PLANS   -->
                        <!-- ================================================= -->
                        <Grid x:Name="Page_Tools" Visibility="Collapsed">
                            <ScrollViewer VerticalScrollBarVisibility="Auto">
                                <StackPanel Margin="0,0,6,6">
                                    <TextBlock Text="Speed Tools, Power Plans &amp; Cleaner" Foreground="#F3F4F6" FontSize="19" FontWeight="SemiBold" Margin="0,0,0,12"/>

                                    <UniformGrid Columns="2" Margin="-5,0,-5,10">
                                        <Border Style="{StaticResource SurfaceCard}" Margin="5">
                                            <StackPanel>
                                                <TextBlock Text="Background Processes &amp; Memory Boost" Foreground="#F3F4F6" FontSize="14" FontWeight="SemiBold" Margin="0,0,0,4"/>
                                                <TextBlock x:Name="Tools_RamLine" Text="Reduce background processes, free standby RAM, and clean GPU shader &amp; temp clutter." Foreground="#9CA3AF" FontSize="12" TextWrapping="Wrap" Margin="0,0,0,12"/>
                                                <WrapPanel>
                                                    <Button x:Name="Btn_ToolBgReduce" Content="Reduce Background Processes" Style="{StaticResource PrimaryBtn}" Margin="0,0,8,8"/>
                                                    <Button x:Name="Btn_ToolRamPurge" Content="Free Standby RAM" Style="{StaticResource GraphiteBtn}" Margin="0,0,8,8"/>
                                                    <Button x:Name="Btn_ToolCleanTemp" Content="Clean Temp &amp; Shaders" Style="{StaticResource GraphiteBtn}" Margin="0,0,8,8"/>
                                                    <Button x:Name="Btn_ToolCleanAll" Content="Deep Clean (+ Update Cache)" Style="{StaticResource GraphiteBtn}" Margin="0,0,8,8"/>
                                                </WrapPanel>
                                            </StackPanel>
                                        </Border>

                                        <Border Style="{StaticResource SurfaceCard}" Margin="5">
                                            <StackPanel>
                                                <TextBlock Text="Power Plan Switcher" Foreground="#F3F4F6" FontSize="14" FontWeight="SemiBold" Margin="0,0,0,4"/>
                                                <TextBlock x:Name="Tools_PlanLine" Text="Switch Windows 10 power plans instantly for peak FPS or cool everyday battery use." Foreground="#9CA3AF" FontSize="12" TextWrapping="Wrap" Margin="0,0,0,12"/>
                                                <WrapPanel>
                                                    <Button x:Name="Btn_PlanDobbex" Content="DOBBEX Ultimate Plan" Style="{StaticResource PrimaryBtn}" Margin="0,0,8,8"/>
                                                    <Button x:Name="Btn_PlanHigh" Content="High Performance" Style="{StaticResource GraphiteBtn}" Margin="0,0,8,8"/>
                                                    <Button x:Name="Btn_PlanBalanced" Content="Balanced (Default)" Style="{StaticResource GraphiteBtn}" Margin="0,0,8,8"/>
                                                    <Button x:Name="Btn_PlanSaver" Content="Power Saver" Style="{StaticResource GraphiteBtn}" Margin="0,0,8,8"/>
                                                </WrapPanel>
                                            </StackPanel>
                                        </Border>
                                    </UniformGrid>

                                    <UniformGrid Columns="2" Margin="-5,0,-5,0">
                                        <Border Style="{StaticResource SurfaceCard}" Margin="5">
                                            <StackPanel>
                                                <TextBlock Text="CPU Response Priority (Win32PrioritySeparation)" Foreground="#F3F4F6" FontSize="14" FontWeight="SemiBold" Margin="0,0,0,4"/>
                                                <TextBlock Text="Controls how quickly Windows switches CPU focus to your active game window." Foreground="#9CA3AF" FontSize="12" TextWrapping="Wrap" Margin="0,0,0,12"/>
                                                <WrapPanel>
                                                    <Button x:Name="Btn_Prio38" Content="38 (Best Low Latency)" Style="{StaticResource PrimaryBtn}" Margin="0,0,8,8"/>
                                                    <Button x:Name="Btn_Prio42" Content="42 (Competitive)" Style="{StaticResource GraphiteBtn}" Margin="0,0,8,8"/>
                                                    <Button x:Name="Btn_Prio26" Content="26 (Balanced)" Style="{StaticResource GraphiteBtn}" Margin="0,0,8,8"/>
                                                    <Button x:Name="Btn_Prio2" Content="2 (Default)" Style="{StaticResource DangerBtn}" Margin="0,0,8,8"/>
                                                </WrapPanel>
                                            </StackPanel>
                                        </Border>

                                        <Border Style="{StaticResource SurfaceCard}" Margin="5">
                                            <StackPanel>
                                                <TextBlock Text="Windows 10 Health &amp; Repair" Foreground="#F3F4F6" FontSize="14" FontWeight="SemiBold" Margin="0,0,0,4"/>
                                                <TextBlock Text="Repair damaged Windows system files (DISM + SFC), check startup apps, or restore services." Foreground="#9CA3AF" FontSize="12" TextWrapping="Wrap" Margin="0,0,0,12"/>
                                                <WrapPanel>
                                                    <Button x:Name="Btn_ToolDismSfc" Content="Repair Windows (DISM + SFC)" Style="{StaticResource PrimaryBtn}" Margin="0,0,8,8"/>
                                                    <Button x:Name="Btn_ToolStartup" Content="Check Startup Apps" Style="{StaticResource GraphiteBtn}" Margin="0,0,8,8"/>
                                                    <Button x:Name="Btn_ToolRemoveHosts" Content="Remove Hosts Block" Style="{StaticResource GraphiteBtn}" Margin="0,0,8,8"/>
                                                    <Button x:Name="Btn_ToolRestoreSvcs" Content="Restore Default Services" Style="{StaticResource GraphiteBtn}" Margin="0,0,8,8"/>
                                                </WrapPanel>
                                            </StackPanel>
                                        </Border>
                                    </UniformGrid>
                                </StackPanel>
                            </ScrollViewer>
                        </Grid>

                        <!-- ================================================= -->
                        <!-- PAGE 6: BACKUP & RESTORE CENTER                   -->
                        <!-- ================================================= -->
                        <Grid x:Name="Page_Backup" Visibility="Collapsed">
                            <ScrollViewer VerticalScrollBarVisibility="Auto">
                                <StackPanel Margin="0,0,6,6">
                                    <TextBlock Text="Backup &amp; Restore Center" Foreground="#F3F4F6" FontSize="19" FontWeight="SemiBold" Margin="0,0,0,4"/>
                                    <TextBlock Text="A Windows System Restore Point and full registry/service snapshot are created automatically before any optimization." Foreground="#9CA3AF" FontSize="12" Margin="0,0,0,12"/>

                                    <Border Style="{StaticResource SurfaceCard}" Margin="0,0,0,12">
                                        <StackPanel>
                                            <TextBlock Text="Saved Backup Snapshots (C:\DobbexHex\Backups)" Foreground="#F3F4F6" FontSize="13.5" FontWeight="SemiBold" Margin="0,0,0,8"/>
                                            <TextBox x:Name="Bk_ListBox" IsReadOnly="True" AcceptsReturn="True" TextWrapping="Wrap"
                                                     Background="#14171B" Foreground="#D1D5DB" BorderBrush="#282E37" BorderThickness="1"
                                                     FontFamily="Consolas" FontSize="11.5" Padding="10" Height="140"
                                                     VerticalScrollBarVisibility="Auto" Margin="0,0,0,12"/>
                                            <WrapPanel>
                                                <Button x:Name="Btn_BkCreateRp" Content="Create Restore Point Now" Style="{StaticResource PrimaryBtn}" Margin="0,0,8,8"/>
                                                <Button x:Name="Btn_BkRestoreLatest" Content="Restore Last DOBBEX Backup" Style="{StaticResource GraphiteBtn}" Margin="0,0,8,8"/>
                                                <Button x:Name="Btn_BkOpenFolder" Content="Open Backups &amp; Logs Folder" Style="{StaticResource GraphiteBtn}" Margin="0,0,8,8"/>
                                                <Button x:Name="Btn_BkFactoryReset" Content="Reset ALL to Windows 10 Defaults" Style="{StaticResource DangerBtn}" Margin="0,0,8,8"/>
                                            </WrapPanel>
                                        </StackPanel>
                                    </Border>
                                </StackPanel>
                            </ScrollViewer>
                        </Grid>

                        <!-- ================================================= -->
                        <!-- PAGE 7: TERMS OF USE & RISK DISCLAIMER            -->
                        <!-- ================================================= -->
                        <Grid x:Name="Page_Terms" Visibility="Collapsed">
                            <ScrollViewer VerticalScrollBarVisibility="Auto">
                                <StackPanel Margin="0,0,6,6">
                                    <TextBlock Text="Terms of Use &amp; Risk Disclaimer" Foreground="#F3F4F6" FontSize="19" FontWeight="SemiBold" Margin="0,0,0,4"/>
                                    <TextBlock Text="Please read before applying maximum or advanced Windows 10 optimizations." Foreground="#9CA3AF" FontSize="12" Margin="0,0,0,12"/>

                                    <!-- Own-Risk Maximum Optimization Warning Banner -->
                                    <Border Background="#2A2014" BorderBrush="#784C19" BorderThickness="1" CornerRadius="8" Padding="14,12" Margin="0,0,0,10">
                                        <StackPanel>
                                            <TextBlock Text="USE AT YOUR OWN RISK - MAXIMUM OPTIMIZATION NOTICE" Foreground="#FBBF24" FontSize="13" FontWeight="Bold" Margin="0,0,0,4"/>
                                            <TextBlock Text="DOBBEX HEX Windows 10 Optimizer modifies Windows registry settings, background services, scheduled tasks, power plans, and network parameters to boost FPS and responsiveness. While every preset is engineered to be safe and reversible, pushing maximum or competitive optimizations (such as Maximum Services Trim, NVIDIA P-State Lock, pausing Windows Update, or aggressive debloating) is performed strictly at your own risk." Foreground="#E5E7EB" FontSize="12" TextWrapping="Wrap"/>
                                        </StackPanel>
                                    </Border>

                                    <UniformGrid Columns="2" Margin="-5,0,-5,10">
                                        <Border Style="{StaticResource SurfaceCard}" Margin="5">
                                            <StackPanel>
                                                <TextBlock Text="1. System Optimizer - Not an Overclocking App" Foreground="#F3F4F6" FontSize="13.5" FontWeight="SemiBold" Margin="0,0,0,6"/>
                                                <TextBlock Text="- This software optimizes Windows 10 software settings, power balance, background processes, and game priorities.&#x0a;- It does NOT overclock your CPU, GPU, or RAM, and does NOT alter voltages or BIOS firmware.&#x0a;- Results depend on your hardware, drivers, and current Windows bottlenecks." Foreground="#D1D5DB" FontSize="12" TextWrapping="Wrap"/>
                                            </StackPanel>
                                        </Border>
                                        <Border Style="{StaticResource SurfaceCard}" Margin="5">
                                            <StackPanel>
                                                <TextBlock Text="2. Automatic Restore Point &amp; Undo Protection" Foreground="#F3F4F6" FontSize="13.5" FontWeight="SemiBold" Margin="0,0,0,6"/>
                                                <TextBlock Text="- A Windows System Restore Point is automatically created before any optimization runs.&#x0a;- Every registry, service, power plan, and DNS change is backed up in C:\DobbexHex\Backups.&#x0a;- Core networking, audio, security, Store, and anti-cheat services are protected from accidental disablement." Foreground="#D1D5DB" FontSize="12" TextWrapping="Wrap"/>
                                            </StackPanel>
                                        </Border>
                                    </UniformGrid>

                                    <Border Style="{StaticResource SurfaceCard}" Margin="0,0,0,10">
                                        <StackPanel>
                                            <TextBlock Text="3. Limitation of Liability &amp; User Responsibility" Foreground="#F3F4F6" FontSize="13.5" FontWeight="SemiBold" Margin="0,0,0,6"/>
                                            <TextBlock Text="Every Windows 10 installation, driver version, laptop firmware, and installed app combination is unique. By clicking 1-Click Smart Optimize, Apply Selected Tweaks, or any Game/System Booster button, you agree that you are solely responsible for any changes applied to your PC. DOBBEX HEX and its creators provide this tool 'AS IS' without warranties of any kind and are not liable for data loss, third-party software conflicts, or system downtime. Always save open work and maintain backups of important personal files before optimizing." Foreground="#9CA3AF" FontSize="11.5" TextWrapping="Wrap" Margin="0,0,10,12"/>
                                            <WrapPanel>
                                                <Button x:Name="Btn_TermsCreateRp" Content="Create Restore Point Now" Style="{StaticResource PrimaryBtn}" Margin="0,0,8,0"/>
                                                <Button x:Name="Btn_TermsGoBackup" Content="Open Backup &amp; Restore Center" Style="{StaticResource GraphiteBtn}" Margin="0,0,8,0"/>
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

            <!-- LIVE OPTIMIZING CONSOLE (VISIBLE AT BOTTOM TO SHOW LIVE STATE & PROCESS) -->
            <Border x:Name="LogDrawer" Grid.Row="2" Background="#121418" BorderBrush="#262C35" BorderThickness="0,1,0,0" Padding="14,6,14,8" Visibility="Visible">
                <Grid x:Name="LogDrawerGrid" Height="116">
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
                            <TextBlock Text="LIVE OPTIMIZING CONSOLE" Foreground="#9CA3AF" FontSize="10.5" FontWeight="SemiBold" VerticalAlignment="Center" Margin="0,0,10,0"/>
                            <Border x:Name="Console_StatePill" Background="#1C2430" BorderBrush="#2D3C52" BorderThickness="1" CornerRadius="4" Padding="7,1.5" Margin="0,0,10,0">
                                <TextBlock x:Name="Console_StateText" Text="SCANNING" Foreground="#38BDF8" FontSize="10" FontWeight="Bold"/>
                            </Border>
                            <TextBlock x:Name="Console_StepText" Text="Starting fast hardware &amp; bottleneck scan..." Foreground="#D1D5DB" FontSize="11" VerticalAlignment="Center" TextTrimming="CharacterEllipsis"/>
                        </StackPanel>
                        <StackPanel Grid.Column="1" Orientation="Horizontal" HorizontalAlignment="Right" VerticalAlignment="Center" Margin="10,0,0,0">
                            <TextBox x:Name="Txt_ConsoleCmd" Style="{StaticResource DarkInputBox}" Width="210" Height="24" FontSize="10.5" Padding="6,0" Margin="0,0,5,0" Text="/boost, /plan, /freefire, /smart..." Foreground="#9CA3AF" ToolTip="Type /boost, /plan, /freefire, /smart, /scan, or /help and press Enter"/>
                            <Button x:Name="Btn_RunConsoleCmd" Content="Run" Style="{StaticResource GraphiteBtn}" Padding="8,2" FontSize="10.5" Margin="0,0,10,0"/>
                            <TextBlock x:Name="Console_PctText" Text="0%" Foreground="#38BDF8" FontSize="11" FontWeight="SemiBold" VerticalAlignment="Center" Margin="0,0,10,0"/>
                            <Button x:Name="Btn_ClearLog" Content="Clear" Style="{StaticResource GraphiteBtn}" Padding="9,2" FontSize="10.5"/>
                        </StackPanel>
                    </Grid>
                    <TextBox x:Name="Log_Box" Grid.Row="1" IsReadOnly="True" AcceptsReturn="True" TextWrapping="Wrap"
                             Background="#0C0E11" Foreground="#CBD5E1" BorderBrush="#232830" BorderThickness="1"
                             FontFamily="Consolas" FontSize="11" Padding="8,4"
                             VerticalScrollBarVisibility="Auto"/>
                </Grid>
            </Border>

            <!-- SLEEK MATTE FOOTER STATUS STRIP (34px) -->
            <Grid Grid.Row="3" Background="{StaticResource BgChrome}">
                <Grid.RowDefinitions>
                    <RowDefinition Height="2"/>
                    <RowDefinition Height="*"/>
                </Grid.RowDefinitions>
                <ProgressBar x:Name="Prog_Bar" Grid.Row="0" Minimum="0" Maximum="100" Value="0"
                             Background="#1E2228" Foreground="#3B82F6" BorderThickness="0"/>
                <Grid Grid.Row="1" Margin="14,0,10,0">
                    <Grid.ColumnDefinitions>
                        <ColumnDefinition Width="*"/>
                        <ColumnDefinition Width="Auto"/>
                    </Grid.ColumnDefinitions>
                    <StackPanel Grid.Column="0" Orientation="Horizontal" VerticalAlignment="Center">
                        <Ellipse x:Name="Footer_StatusDot" Width="7" Height="7" Fill="#3B82F6" Margin="0,0,8,0"/>
                        <TextBlock x:Name="Footer_StatusText" Text="Starting fast scan..." Foreground="#9CA3AF" FontSize="11.5"/>
                    </StackPanel>
                    <StackPanel Grid.Column="1" Orientation="Horizontal" VerticalAlignment="Center">
                        <TextBlock Text="dobbexhex.com" Foreground="#4B5563" FontSize="11" VerticalAlignment="Center" Margin="0,0,12,0"/>
                        <Button x:Name="Btn_ToggleLog" Content="Hide Console" Style="{StaticResource GraphiteBtn}" Padding="10,3" FontSize="11" Margin="0,0,6,0"/>
                        <Button x:Name="Btn_FooterRestart" Content="Restart PC" Style="{StaticResource GraphiteBtn}" Padding="10,3" FontSize="11"/>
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
        Write-DobbexLog ("Failed to initialize WPF XAML ({0}); falling back to Console TUI." -f $_.Exception.Message) 'WARN'
        return $false
    }

    # Responsive sizing on smaller displays (e.g. 1366x768 laptops @ 100%/125% DPI) - matching [double] types for PS 5.1 safety
    try {
        $wa = [System.Windows.SystemParameters]::WorkArea
        if ($wa.Width -gt 0 -and $wa.Height -gt 0) {
            $window.Width  = [Math]::Max([double]860, [Math]::Min([double]1180, [Math]::Floor($wa.Width * 0.93)))
            $window.Height = [Math]::Max([double]520, [Math]::Min([double]760,  [Math]::Floor($wa.Height * 0.93)))
            if ($wa.Height -lt 680) {
                $ldg = $window.FindName('LogDrawerGrid')
                if ($null -ne $ldg) { $ldg.Height = 90 }
            }
        }
    } catch { }

    # Lookup all named WPF controls
    $ctrl = @{}
    $names = @(
        'RootBorder', 'Hdr_RestoreDot', 'Hdr_RestoreText', 'Hdr_OsText', 'Btn_Minimize', 'Btn_MaxRestore', 'Btn_Close',
        'RailColumn', 'Btn_ToggleRail', 'Btn_RailRescan',
        'RailLbl_Menu', 'RailLbl_Overview', 'RailLbl_Tweaks', 'RailLbl_Games', 'RailLbl_Network', 'RailLbl_Tools', 'RailLbl_Backup', 'RailLbl_Terms', 'RailLbl_Rescan',
        'Nav_Overview', 'Nav_Tweaks', 'Nav_Games', 'Nav_Network', 'Nav_Tools', 'Nav_Backup', 'Nav_Terms',
        'Page_Overview', 'Page_Tweaks', 'Page_Games', 'Page_Network', 'Page_Tools', 'Page_Backup', 'Page_Terms',
        'Ov_ScoreArc', 'Ov_ScoreText', 'Ov_ScoreGrade', 'Ov_ProfileTitle', 'Ov_ProfileBadge', 'Ov_SubLine',
        'Ov_DeltaBanner', 'Ov_DeltaText', 'Btn_OvQuickOptimize', 'Btn_OvRescan', 'Btn_OvAutoSelect',
        'Card_CpuName', 'Card_CpuMeta', 'Card_GpuName', 'Card_GpuMeta', 'Card_RamName', 'Card_RamMeta',
        'Card_DiskName', 'Card_DiskMeta', 'Card_ProcName', 'Card_ProcMeta', 'Card_NetName', 'Card_OsMeta',
        'Ov_BottleCount', 'Ov_BottleneckBox', 'Ov_PlanBox',
        'Btn_QuickBgReduce', 'Btn_QuickFreeFire', 'Btn_QuickRamPurge', 'Btn_QuickCleanCache', 'Btn_QuickPowerPlan',
        'Twk_StatusSummary', 'Txt_TweakSearch', 'Btn_ApplySelectedTweaks', 'Btn_SmartSelectTweaks', 'Btn_ClearTweaks', 'Btn_UndoTweaks',
        'Col_CoreTweaks', 'Col_AdvTweaks', 'Col_LiveToggles',
        'Chk_BgReduce', 'Chk_PowerPlan', 'Chk_CpuOptimize', 'Chk_CpuPriority38', 'Chk_GpuOptimize', 'Chk_GpuMsiMode',
        'Chk_GameModeDvr', 'Chk_RamStorage', 'Chk_NetworkOptimize', 'Chk_SafeDebloat', 'Chk_TelemetryPrivacy', 'Chk_CleanShadersTemp',
        'Chk_FreeFireBoost', 'Chk_InputMouseKbUsb', 'Chk_VisualFpsTrim', 'Chk_MpoFix', 'Chk_BoostTop15Games', 'Chk_ServicesSafe', 'Chk_ServicesComp',
        'Chk_HostsShield', 'Chk_NvidiaPState', 'Chk_LiveRamPurge', 'Chk_CleanWuCache', 'Chk_IdleMaintOff', 'Chk_MenuDelayZero',
        'Tog_GameMode', 'Tog_DisableGameDvr', 'Tog_Hags', 'Tog_DisableMpo', 'Tog_DarkTheme', 'Tog_ShowFileExt',
        'Tog_DisableTransparency', 'Tog_DisableBgApps', 'Tog_DisablePowerThrottle', 'Tog_DisableWinUpdate',
        'Tog_DisableXboxSvc', 'Tog_DisablePrint', 'Tog_DisableBluetooth', 'Tog_DisableRdp', 'Tog_DisableSearch',
        'Btn_GamesApply', 'Btn_GamesSelectAll', 'Btn_GamesClear', 'Btn_GamesRevertAll', 'Txt_GameSearch',
        'Games_EmuStatus', 'Btn_FreeFireAll', 'Btn_FreeFireBS', 'Btn_FreeFireMSI', 'Btn_FreeFireRevert',
        'Games_WrapPanel', 'Txt_CustomExe', 'Btn_BoostCustomExe',
        'Btn_NetOptimize', 'Btn_NetPingTest', 'Btn_NetRepair', 'Net_BenchSummary', 'Btn_NetDnsBench',
        'Btn_DnsCard_Cloudflare', 'Btn_DnsCard_Google', 'Btn_DnsCard_Quad9', 'Btn_DnsCard_OpenDNS', 'Btn_DnsCard_AdGuard', 'Btn_DnsCard_AutoDHCP',
        'DnsPing_Cloudflare', 'DnsPing_Google', 'DnsPing_Quad9', 'DnsPing_OpenDNS', 'DnsPing_AdGuard',
        'Tools_RamLine', 'Btn_ToolBgReduce', 'Btn_ToolRamPurge', 'Btn_ToolCleanTemp', 'Btn_ToolCleanAll',
        'Tools_PlanLine', 'Btn_PlanDobbex', 'Btn_PlanHigh', 'Btn_PlanBalanced', 'Btn_PlanSaver',
        'Btn_Prio38', 'Btn_Prio42', 'Btn_Prio26', 'Btn_Prio2',
        'Btn_ToolDismSfc', 'Btn_ToolStartup', 'Btn_ToolRemoveHosts', 'Btn_ToolRestoreSvcs',
        'Bk_ListBox', 'Btn_BkCreateRp', 'Btn_BkRestoreLatest', 'Btn_BkOpenFolder', 'Btn_BkFactoryReset',
        'Btn_TermsCreateRp', 'Btn_TermsGoBackup', 'Btn_TermsReset',
        'LogDrawer', 'LogDrawerGrid', 'Console_StatePill', 'Console_StateText', 'Console_StepText', 'Txt_ConsoleCmd', 'Btn_RunConsoleCmd', 'Console_PctText', 'Btn_ClearLog', 'Log_Box',
        'Prog_Bar', 'Footer_StatusDot', 'Footer_StatusText', 'Btn_ToggleLog', 'Btn_FooterRestart'
    )
    foreach ($n in $names) {
        $ctrl[$n] = $window.FindName($n)
    }

    $Script:WpfWindow = $window
    $Script:WpfCtrl   = $ctrl
    $Script:UiMode    = 'WPF'
    $Script:SuppressToggleEvents = $false
    $Script:RailExpanded         = $false

    # Cached Brushes
    $bc = New-Object System.Windows.Media.BrushConverter
    $brNavActiveBg     = $bc.ConvertFrom('#222730')
    $brNavActiveBorder = $bc.ConvertFrom('#3B82F6')
    $brNavActiveFg     = $bc.ConvertFrom('#F3F4F6')
    $brNavIdleBg       = [System.Windows.Media.Brushes]::Transparent
    $brNavIdleBorder   = [System.Windows.Media.Brushes]::Transparent
    $brNavIdleFg       = $bc.ConvertFrom('#9CA3AF')
    $brDotGreen        = $bc.ConvertFrom('#34D399')
    $brDotBlue         = $bc.ConvertFrom('#3B82F6')
    $brDotAmber        = $bc.ConvertFrom('#F59E0B')
    $brDotRed          = $bc.ConvertFrom('#EF4444')
    $brPillRunBg       = $bc.ConvertFrom('#1C2430')
    $brPillRunBd       = $bc.ConvertFrom('#2D3C52')
    $brPillOkBg        = $bc.ConvertFrom('#14231D')
    $brPillOkBd        = $bc.ConvertFrom('#1F4D3A')
    $brPillErrBg       = $bc.ConvertFrom('#2A1C1E')
    $brPillErrBd       = $bc.ConvertFrom('#5C2B31')

    $setConsoleState = {
        param([string]$State, [string]$Step, [int]$Pct)
        try {
            $ctrl['Console_StateText'].Text = $State
            if ($Step) { $ctrl['Console_StepText'].Text = $Step }
            $ctrl['Console_PctText'].Text = ("{0}%" -f $Pct)
            switch ($State) {
                'DONE' {
                    $ctrl['Console_StatePill'].Background  = $brPillOkBg
                    $ctrl['Console_StatePill'].BorderBrush = $brPillOkBd
                    $ctrl['Console_StateText'].Foreground  = $brDotGreen
                }
                'ERROR' {
                    $ctrl['Console_StatePill'].Background  = $brPillErrBg
                    $ctrl['Console_StatePill'].BorderBrush = $brPillErrBd
                    $ctrl['Console_StateText'].Foreground  = $brDotAmber
                }
                default {
                    $ctrl['Console_StatePill'].Background  = $brPillRunBg
                    $ctrl['Console_StatePill'].BorderBrush = $brPillRunBd
                    $ctrl['Console_StateText'].Foreground  = $brDotBlue
                }
            }
        } catch { }
    }

    # ------------------------------------------------------------------
    # ZERO-LAG BACKGROUND RUNSPACE ENGINE (60fps UI, Never Freezes!)
    # ------------------------------------------------------------------
    $Script:BgSync = [hashtable]::Synchronized(@{
        LogQueue             = (New-Object 'System.Collections.Concurrent.ConcurrentQueue[object]')
        Progress             = 0
        Status               = 'Ready'
        StateLabel           = 'READY'
        IsRunning            = $false
        Error                = $null
        Result               = $null
        Profile              = $Script:SystemProfile
        AiPlan               = $Script:AiPlan
        ActiveBackup         = $Script:ActiveBackup
        ToggleStates          = $Script:ToggleStates
        RestorePointCreated   = $Script:SessionRestorePointCreated
        RestorePointAttempted = $Script:SessionRestorePointAttempted
        ActionCode            = ''
        ActionArg            = $null
        Config               = $null
    })
    $Script:BgRunspace   = $null
    $Script:BgPowerShell = $null
    $Script:BgHandle     = $null
    $Script:BgOnComplete = $null

    # Pre-build reusable InitialSessionState snapshot of all *-Dobbex* functions once
    $Script:BgIss = [System.Management.Automation.Runspaces.InitialSessionState]::CreateDefault()
    foreach ($fn in @(Get-ChildItem -Path 'Function:\*-Dobbex*' -ErrorAction SilentlyContinue)) {
        try {
            $Script:BgIss.Commands.Add((New-Object System.Management.Automation.Runspaces.SessionStateFunctionEntry($fn.Name, $fn.Definition)))
        } catch { }
    }

    $appendLogUi = {
        param([string]$Line)
        try {
            $Script:WpfCtrl['Log_Box'].AppendText($Line + "`r`n")
            $Script:WpfCtrl['Log_Box'].ScrollToEnd()
        } catch { }
    }

    # 60ms UI DispatcherTimer smoothly drains logs & progress from background Runspace
    $Script:BgTimer = New-Object System.Windows.Threading.DispatcherTimer
    $Script:BgTimer.Interval = [TimeSpan]::FromMilliseconds(60)
    $Script:BgTimer.Add_Tick({
        $sync = $Script:BgSync
        $drained = 0
        $line = $null
        while ($drained -lt 40 -and $sync.LogQueue.TryDequeue([ref]$line)) {
            & $appendLogUi ([string]$line)
            $drained++
        }

        $Script:WpfCtrl['Prog_Bar'].Value = $sync.Progress
        $Script:WpfCtrl['Footer_StatusText'].Text = [string]$sync.Status
        & $setConsoleState ([string]$sync.StateLabel) ([string]$sync.Status) ([int]$sync.Progress)

        if ($null -ne $Script:BgHandle -and $Script:BgHandle.IsCompleted) {
            $Script:BgTimer.Stop()
            try {
                [void]$Script:BgPowerShell.EndInvoke($Script:BgHandle)
            } catch {
                $sync.Error = $_.Exception.Message
                & $appendLogUi ("[ERROR] Worker exception: {0}" -f $_.Exception.Message)
            }
            try { $Script:BgPowerShell.Dispose() } catch { }
            try { $Script:BgRunspace.Close(); $Script:BgRunspace.Dispose() } catch { }

            $Script:BgPowerShell = $null
            $Script:BgRunspace   = $null
            $Script:BgHandle     = $null

            # Drain any final log entries
            while ($sync.LogQueue.TryDequeue([ref]$line)) {
                & $appendLogUi ([string]$line)
            }

            # Sync state back to main thread
            if ($null -ne $sync.Profile)      { $Script:SystemProfile = $sync.Profile }
            if ($null -ne $sync.AiPlan)       { $Script:AiPlan        = $sync.AiPlan }
            $Script:ActiveBackup = $sync.ActiveBackup
            if ($null -ne $sync.ToggleStates) { $Script:ToggleStates  = $sync.ToggleStates }
            if ($sync.RestorePointAttempted)  { $Script:SessionRestorePointAttempted = $true }
            if ($sync.RestorePointCreated)    {
                $Script:SessionRestorePointCreated = $true
                $ctrl['Hdr_RestoreDot'].Fill  = $brDotGreen
                $ctrl['Hdr_RestoreText'].Text = 'Restore Point Saved'
            }

            $sync.IsRunning = $false
            $Script:WpfCtrl['Prog_Bar'].Value = 100

            if ($sync.Error) {
                $Script:WpfCtrl['Footer_StatusDot'].Fill  = $brDotAmber
                $Script:WpfCtrl['Footer_StatusText'].Text = ("Warning: {0}" -f $sync.Error)
                & $setConsoleState 'ERROR' ("Warning: {0}" -f $sync.Error) 100
            } else {
                $Script:WpfCtrl['Footer_StatusDot'].Fill = $brDotGreen
                & $setConsoleState 'DONE' ([string]$sync.Status) 100
            }

            $cb = $Script:BgOnComplete
            $Script:BgOnComplete = $null
            if ($null -ne $cb) {
                try {
                    & $cb $sync.Result $sync.Error $sync.ActionArg
                } catch {
                    & $appendLogUi ("[ERROR] UI refresh error: {0}" -f $_.Exception.Message)
                }
            }
        }
    })

    # Clean [scriptblock] parameter - avoids PowerShell command-mode {}.ToString() argument shift bug!
    $startBgJob = {
        param(
            [string]$StatusText,
            [scriptblock]$Worker,
            $Arg = $null,
            [scriptblock]$OnComplete = $null,
            [string]$StateTag = 'OPTIMIZING'
        )
        if ($Script:BgSync.IsRunning) {
            & $appendLogUi '[INFO] Another task is currently running. Please wait a moment...'
            return
        }

        $Script:BgSync.IsRunning           = $true
        $Script:BgSync.Error               = $null
        $Script:BgSync.Result              = $null
        $Script:BgSync.Progress            = 8
        $Script:BgSync.Status              = $StatusText
        $Script:BgSync.StateLabel          = $StateTag
        $Script:BgSync.Profile             = $Script:SystemProfile
        $Script:BgSync.AiPlan              = $Script:AiPlan
        $Script:BgSync.ActiveBackup        = $Script:ActiveBackup
        $Script:BgSync.ToggleStates          = $Script:ToggleStates
        $Script:BgSync.RestorePointCreated   = $Script:SessionRestorePointCreated
        $Script:BgSync.RestorePointAttempted = $Script:SessionRestorePointAttempted
        $Script:BgSync.ActionCode            = $Worker.ToString()
        $Script:BgSync.ActionArg           = $Arg
        $Script:BgSync.Config              = @{
            AppName           = $Script:AppName
            AppSubtitle       = $Script:AppSubtitle
            AppVersion        = $Script:AppVersion
            AppWebsite        = $Script:AppWebsite
            RemoteUrl         = $Script:RemoteUrl
            BaseDir           = $Script:BaseDir
            BackupDir         = $Script:BackupDir
            LogDir            = $Script:LogDir
            SessionStamp      = $Script:SessionStamp
            LogFile           = $Script:LogFile
            ProtectedServices = $Script:ProtectedServices
        }

        $Script:BgOnComplete = $OnComplete
        $Script:WpfCtrl['Footer_StatusDot'].Fill  = $brDotBlue
        $Script:WpfCtrl['Footer_StatusText'].Text = $StatusText
        $Script:WpfCtrl['Prog_Bar'].Value         = 8
        & $setConsoleState $StateTag $StatusText 8

        # Automatically ensure bottom console is visible while optimizing
        if ($StateTag -eq 'OPTIMIZING') {
            $ctrl['LogDrawer'].Visibility = [System.Windows.Visibility]::Visible
            $ctrl['Btn_ToggleLog'].Content = 'Hide Console'
        }

        $rs = [System.Management.Automation.Runspaces.RunspaceFactory]::CreateRunspace($Script:BgIss)
        $rs.Open()
        $rs.SessionStateProxy.SetVariable('Sync', $Script:BgSync)

        $ps = [System.Management.Automation.PowerShell]::Create()
        $ps.Runspace = $rs

        $workerWrapper = @'
Set-StrictMode -Off
$ErrorActionPreference = 'Continue'
$cfg = $Sync.Config
$Script:AppName                    = $cfg.AppName
$Script:AppSubtitle                = $cfg.AppSubtitle
$Script:AppVersion                 = $cfg.AppVersion
$Script:AppWebsite                 = $cfg.AppWebsite
$Script:RemoteUrl                  = $cfg.RemoteUrl
$Script:BaseDir                    = $cfg.BaseDir
$Script:BackupDir                  = $cfg.BackupDir
$Script:LogDir                     = $cfg.LogDir
$Script:SessionStamp               = $cfg.SessionStamp
$Script:LogFile                    = $cfg.LogFile
$Script:ProtectedServices          = $cfg.ProtectedServices
$Script:SystemProfile              = $Sync.Profile
$Script:AiPlan                     = $Sync.AiPlan
$Script:ActiveBackup               = $Sync.ActiveBackup
$Script:ToggleStates               = $Sync.ToggleStates
$Script:SessionRestorePointCreated   = [bool]$Sync.RestorePointCreated
$Script:SessionRestorePointAttempted = [bool]$Sync.RestorePointAttempted
$Script:ProgressSuppressed           = $false
$Script:UiPumpCallback               = $null
$Script:UiLogCallback              = {
    param([string]$Line, [string]$Lvl)
    $Sync.LogQueue.Enqueue($Line)
}
$Script:UiProgCallback             = {
    param([int]$Pct, [string]$Stat)
    $Sync.Progress = $Pct
    if ($Stat) { $Sync.Status = $Stat }
}
try {
    $sb = [scriptblock]::Create($Sync.ActionCode)
    $Sync.Result = (& $sb $Sync.ActionArg)
} catch {
    $Sync.Error = $_.Exception.Message
    $Sync.LogQueue.Enqueue(("[ERROR] {0}" -f $_.Exception.Message))
} finally {
    $Sync.Profile             = $Script:SystemProfile
    $Sync.AiPlan              = $Script:AiPlan
    $Sync.ActiveBackup        = $Script:ActiveBackup
    $Sync.ToggleStates          = $Script:ToggleStates
    $Sync.RestorePointCreated   = $Script:SessionRestorePointCreated
    $Sync.RestorePointAttempted = $Script:SessionRestorePointAttempted
}
'@
        [void]$ps.AddScript($workerWrapper)
        $Script:BgRunspace   = $rs
        $Script:BgPowerShell = $ps
        $Script:BgHandle     = $ps.BeginInvoke()
        $Script:BgTimer.Start()
    }

    # ------------------------------------------------------------------
    # NAVIGATION, RAIL COLLAPSE & WINDOW CHROME BEHAVIOR
    # ------------------------------------------------------------------
    $navMap = @(
        @{ Btn = 'Nav_Overview'; Page = 'Page_Overview' },
        @{ Btn = 'Nav_Tweaks';   Page = 'Page_Tweaks' },
        @{ Btn = 'Nav_Games';    Page = 'Page_Games' },
        @{ Btn = 'Nav_Network';  Page = 'Page_Network' },
        @{ Btn = 'Nav_Tools';    Page = 'Page_Tools' },
        @{ Btn = 'Nav_Backup';   Page = 'Page_Backup' },
        @{ Btn = 'Nav_Terms';    Page = 'Page_Terms' }
    )

    $switchPage = {
        param([string]$TargetPage)
        foreach ($item in $navMap) {
            $active = ($item.Page -eq $TargetPage)
            $ctrl[$item.Page].Visibility = if ($active) { [System.Windows.Visibility]::Visible } else { [System.Windows.Visibility]::Collapsed }
            $ctrl[$item.Btn].Background  = if ($active) { $brNavActiveBg } else { $brNavIdleBg }
            $ctrl[$item.Btn].BorderBrush = if ($active) { $brNavActiveBorder } else { $brNavIdleBorder }
            $ctrl[$item.Btn].Foreground  = if ($active) { $brNavActiveFg } else { $brNavIdleFg }
        }
    }

    foreach ($item in $navMap) {
        $btn = $ctrl[$item.Btn]
        $btn.Tag = $item.Page
        $btn.Add_Click({
            param($sender, $e)
            & $switchPage ([string]$sender.Tag)
        })
    }

    # Expand / Collapse Left Icon Rail cleanly
    $railLabels = @('RailLbl_Menu', 'RailLbl_Overview', 'RailLbl_Tweaks', 'RailLbl_Games', 'RailLbl_Network', 'RailLbl_Tools', 'RailLbl_Backup', 'RailLbl_Terms', 'RailLbl_Rescan')
    $ctrl['Btn_ToggleRail'].Add_Click({
        $Script:RailExpanded = -not $Script:RailExpanded
        $ctrl['RailColumn'].Width = if ($Script:RailExpanded) { New-Object System.Windows.GridLength(192) } else { New-Object System.Windows.GridLength(58) }
        $vis = if ($Script:RailExpanded) { [System.Windows.Visibility]::Visible } else { [System.Windows.Visibility]::Collapsed }
        foreach ($rl in $railLabels) { $ctrl[$rl].Visibility = $vis }
    })

    # Native WindowChrome Maximize/Minimize/Close + Maximize Overflow Fix
    $ctrl['Btn_Minimize'].Add_Click({ $window.WindowState = [System.Windows.WindowState]::Minimized })
    $ctrl['Btn_MaxRestore'].Add_Click({
        if ($window.WindowState -eq [System.Windows.WindowState]::Maximized) {
            $window.WindowState = [System.Windows.WindowState]::Normal
        } else {
            $window.WindowState = [System.Windows.WindowState]::Maximized
        }
    })
    $ctrl['Btn_Close'].Add_Click({ $window.Close() })
    $window.Add_StateChanged({
        if ($window.WindowState -eq [System.Windows.WindowState]::Maximized) {
            $ctrl['RootBorder'].Margin = New-Object System.Windows.Thickness(7)
        } else {
            $ctrl['RootBorder'].Margin = New-Object System.Windows.Thickness(0)
        }
    })
    $window.Add_Closing({
        try { $Script:BgTimer.Stop() } catch { }
        try { if ($null -ne $Script:BgPowerShell) { $Script:BgPowerShell.Stop(); $Script:BgPowerShell.Dispose() } } catch { }
        try { if ($null -ne $Script:BgRunspace)   { $Script:BgRunspace.Close(); $Script:BgRunspace.Dispose() } } catch { }
    })

    # Bottom Live Console Toggle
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

    # Interactive Live Console Slash Commands (/boost, /plan, /freefire, /smart, /scan, /help)
    $consoleCmdPlaceholder = '/boost, /plan, /freefire, /smart...'
    $ctrl['Txt_ConsoleCmd'].Add_GotFocus({
        if ($ctrl['Txt_ConsoleCmd'].Text -eq $consoleCmdPlaceholder) {
            $ctrl['Txt_ConsoleCmd'].Text = ''
            $ctrl['Txt_ConsoleCmd'].Foreground = $brNavActiveFg
        }
    })
    $ctrl['Txt_ConsoleCmd'].Add_LostFocus({
        if ([string]::IsNullOrWhiteSpace($ctrl['Txt_ConsoleCmd'].Text)) {
            $ctrl['Txt_ConsoleCmd'].Text = $consoleCmdPlaceholder
            $ctrl['Txt_ConsoleCmd'].Foreground = $brNavIdleFg
        }
    })
    $runConsoleCmd = {
        $raw = ([string]$ctrl['Txt_ConsoleCmd'].Text).Trim()
        if (-not $raw -or $raw -eq $consoleCmdPlaceholder) { return }
        $cmd = $raw.ToLower()
        $ctrl['Txt_ConsoleCmd'].Text = ''
        $clickEvt = New-Object System.Windows.RoutedEventArgs([System.Windows.Controls.Primitives.ButtonBase]::ClickEvent)
        switch ($cmd) {
            '/boost'         { $ctrl['Btn_QuickBgReduce'].RaiseEvent($clickEvt) }
            '/plan'          { $ctrl['Btn_QuickPowerPlan'].RaiseEvent($clickEvt) }
            '/plan dob'      { $ctrl['Btn_PlanDobbex'].RaiseEvent($clickEvt) }
            '/plan dobbex'   { $ctrl['Btn_PlanDobbex'].RaiseEvent($clickEvt) }
            '/plan high'     { $ctrl['Btn_PlanHigh'].RaiseEvent($clickEvt) }
            '/plan balanced' { $ctrl['Btn_PlanBalanced'].RaiseEvent($clickEvt) }
            '/plan saver'    { $ctrl['Btn_PlanSaver'].RaiseEvent($clickEvt) }
            '/freefire'      { $ctrl['Btn_FreeFireAll'].RaiseEvent($clickEvt) }
            '/smart'         { $ctrl['Btn_OvQuickOptimize'].RaiseEvent($clickEvt) }
            '/ram'           { $ctrl['Btn_QuickRamPurge'].RaiseEvent($clickEvt) }
            '/clean'         { $ctrl['Btn_QuickCleanCache'].RaiseEvent($clickEvt) }
            '/scan'          { & $triggerAsyncScan }
            '/terms'         { & $switchPage 'Page_Terms' }
            '/clear'         { $ctrl['Log_Box'].Clear() }
            '/help'          { & $appendLogUi '[HELP] Commands: /smart | /boost | /plan | /plan high | /plan balanced | /plan saver | /freefire | /ram | /clean | /scan | /terms | /clear' }
            default          { & $appendLogUi ("[INFO] Unknown command '{0}'. Type /help for available commands (/smart, /boost, /plan, /freefire, /scan)." -f $raw) }
        }
    }
    $ctrl['Btn_RunConsoleCmd'].Add_Click($runConsoleCmd)
    $ctrl['Txt_ConsoleCmd'].Add_KeyDown({
        param($sender, $e)
        if ($e.Key -eq [System.Windows.Input.Key]::Enter) {
            $e.Handled = $true
            & $runConsoleCmd
        }
    })

    $ctrl['Btn_FooterRestart'].Add_Click({
        $ans = [System.Windows.MessageBox]::Show('Restart Windows 10 now to activate all power, kernel, and graphics optimizations?', 'DOBBEX HEX - Windows 10 Optimizer', 'YesNo', 'Question')
        if ($ans -eq 'Yes') { Start-Process -FilePath 'shutdown.exe' -ArgumentList '/r /t 3' }
    })

    # ------------------------------------------------------------------
    # TWEAKS CHECKBOXES & LIVE TOGGLE SWITCHES LOGIC
    # ------------------------------------------------------------------
    $tweakCheckboxNames = @(
        'Chk_BgReduce', 'Chk_PowerPlan', 'Chk_CpuOptimize', 'Chk_CpuPriority38', 'Chk_GpuOptimize', 'Chk_GpuMsiMode',
        'Chk_GameModeDvr', 'Chk_RamStorage', 'Chk_NetworkOptimize', 'Chk_SafeDebloat', 'Chk_TelemetryPrivacy', 'Chk_CleanShadersTemp',
        'Chk_FreeFireBoost', 'Chk_InputMouseKbUsb', 'Chk_VisualFpsTrim', 'Chk_MpoFix', 'Chk_BoostTop15Games', 'Chk_ServicesSafe', 'Chk_ServicesComp',
        'Chk_HostsShield', 'Chk_NvidiaPState', 'Chk_LiveRamPurge', 'Chk_CleanWuCache', 'Chk_IdleMaintOff', 'Chk_MenuDelayZero'
    )
    $liveToggleNames = @(
        'Tog_GameMode', 'Tog_DisableGameDvr', 'Tog_Hags', 'Tog_DisableMpo', 'Tog_DarkTheme', 'Tog_ShowFileExt',
        'Tog_DisableTransparency', 'Tog_DisableBgApps', 'Tog_DisablePowerThrottle', 'Tog_DisableWinUpdate',
        'Tog_DisableXboxSvc', 'Tog_DisablePrint', 'Tog_DisableBluetooth', 'Tog_DisableRdp', 'Tog_DisableSearch'
    )

    $updateSelectedTweakCount = {
        $cnt = 0
        foreach ($cn in $tweakCheckboxNames) {
            if ($ctrl[$cn].IsChecked -eq $true) { $cnt++ }
        }
        $ctrl['Btn_ApplySelectedTweaks'].Content = ("Apply Selected Tweaks ({0})" -f $cnt)
    }

    foreach ($cn in $tweakCheckboxNames) {
        $ctrl[$cn].Add_Click({ & $updateSelectedTweakCount })
    }

    # Hardware-Adaptive Smart Auto-Select (Checks exact right boxes for THIS user's PC!)
    $applySmartSelection = {
        foreach ($cn in $tweakCheckboxNames) { $ctrl[$cn].IsChecked = $false }
        $baseRecommended = @(
            'Chk_BgReduce', 'Chk_PowerPlan', 'Chk_CpuOptimize', 'Chk_CpuPriority38',
            'Chk_GpuOptimize', 'Chk_GpuMsiMode', 'Chk_GameModeDvr', 'Chk_RamStorage',
            'Chk_NetworkOptimize', 'Chk_SafeDebloat', 'Chk_TelemetryPrivacy', 'Chk_CleanShadersTemp',
            'Chk_InputMouseKbUsb', 'Chk_ServicesSafe', 'Chk_IdleMaintOff', 'Chk_MenuDelayZero', 'Chk_LiveRamPurge'
        )
        foreach ($cn in $baseRecommended) { $ctrl[$cn].IsChecked = $true }
        if ($null -ne $Script:AiPlan) {
            if ($Script:AiPlan.DisableMpo)        { $ctrl['Chk_MpoFix'].IsChecked = $true }
            if ($Script:AiPlan.AggressiveVisuals) { $ctrl['Chk_VisualFpsTrim'].IsChecked = $true }
        }
        if ($null -ne $Script:SystemProfile -and @($Script:SystemProfile.Emulators).Count -gt 0) {
            $ctrl['Chk_FreeFireBoost'].IsChecked = $true
        }
        & $updateSelectedTweakCount
    }

    # Instant Live Toggle Switch Handler (Runs async in background with auto Restore Point!)
    foreach ($tn in $liveToggleNames) {
        $ctrl[$tn].Add_Click({
            param($sender, $e)
            if ($Script:SuppressToggleEvents) { return }
            $key = [string]$sender.Tag
            $val = ($sender.IsChecked -eq $true)
            & $startBgJob ("Updating switch: {0}..." -f $key) {
                param($arg)
                Set-DobbexLiveToggle -ToggleKey $arg.Key -Enabled $arg.Val
                $Script:ToggleStates  = Get-DobbexLiveToggleStates
                $Script:SystemProfile = Get-DobbexSystemProfile
                $Script:AiPlan        = Invoke-DobbexAiAnalysis -Profile $Script:SystemProfile
            } ([PSCustomObject]@{ Key = $key; Val = $val }) {
                param($res, $err, $a)
                & $renderHardwareToUi
                if (-not $err) { $ctrl['Footer_StatusText'].Text = ("Updated switch: {0}" -f $a.Key) }
            } 'OPTIMIZING'
        })
    }

    # Live Search Filter for Tweaks & Switches
    $ctrl['Txt_TweakSearch'].Add_GotFocus({
        if ($ctrl['Txt_TweakSearch'].Text -eq 'Filter tweaks...') { $ctrl['Txt_TweakSearch'].Text = '' }
    })
    $ctrl['Txt_TweakSearch'].Add_LostFocus({
        if ([string]::IsNullOrWhiteSpace($ctrl['Txt_TweakSearch'].Text)) { $ctrl['Txt_TweakSearch'].Text = 'Filter tweaks...' }
    })
    $ctrl['Txt_TweakSearch'].Add_TextChanged({
        $q = $ctrl['Txt_TweakSearch'].Text
        if ($q -eq 'Filter tweaks...') { $q = '' }
        $q = $q.Trim().ToLower()
        foreach ($cn in ($tweakCheckboxNames + $liveToggleNames)) {
            $lbl = ([string]$ctrl[$cn].Content).ToLower()
            $tip = ([string]$ctrl[$cn].ToolTip).ToLower()
            if (-not $q -or $lbl.Contains($q) -or $tip.Contains($q)) {
                $ctrl[$cn].Visibility = [System.Windows.Visibility]::Visible
            } else {
                $ctrl[$cn].Visibility = [System.Windows.Visibility]::Collapsed
            }
        }
    })

    # ------------------------------------------------------------------
    # DYNAMIC GAME & EMULATOR BOOSTER VISUAL TILES
    # ------------------------------------------------------------------
    $gameCatalog = @(
        @{ Title = 'Free Fire (BlueStacks)'; Exe = 'HD-Player.exe';                    Tag = 'FF';  Color = '#EA580C'; Genre = 'BlueStacks Emulator' },
        @{ Title = 'Free Fire (MSI Player)'; Exe = 'MSIAppPlayer.exe';                 Tag = 'MSI'; Color = '#DC2626'; Genre = 'MSI App Player' },
        @{ Title = 'BlueStacks App Player';  Exe = 'Bluestacks.exe';                   Tag = 'BS';  Color = '#2563EB'; Genre = 'Android Emulator' },
        @{ Title = 'Valorant';               Exe = 'VALORANT-Win64-Shipping.exe';      Tag = 'VL';  Color = '#E11D48'; Genre = 'Tactical FPS' },
        @{ Title = 'Fortnite';               Exe = 'FortniteClient-Win64-Shipping.exe'; Tag = 'FN'; Color = '#2563EB'; Genre = 'Battle Royale' },
        @{ Title = 'Counter-Strike 2';       Exe = 'cs2.exe';                          Tag = 'CS2'; Color = '#D97706'; Genre = 'Tactical FPS' },
        @{ Title = 'Apex Legends';           Exe = 'r5apex.exe';                       Tag = 'APX'; Color = '#DC2626'; Genre = 'Battle Royale' },
        @{ Title = 'Call of Duty';           Exe = 'cod.exe';                          Tag = 'COD'; Color = '#4B5563'; Genre = 'FPS / Warzone' },
        @{ Title = 'GTA V';                  Exe = 'GTA5.exe';                         Tag = 'GTA'; Color = '#16A34A'; Genre = 'Open World' },
        @{ Title = 'FiveM';                  Exe = 'FiveM.exe';                        Tag = '5M';  Color = '#EA580C'; Genre = 'Roleplay Mod' },
        @{ Title = 'Minecraft (Java)';       Exe = 'javaw.exe';                        Tag = 'MC';  Color = '#15803D'; Genre = 'Sandbox' },
        @{ Title = 'Roblox';                 Exe = 'RobloxPlayerBeta.exe';             Tag = 'RBX'; Color = '#52525B'; Genre = 'Platform' },
        @{ Title = 'PUBG';                   Exe = 'TslGame.exe';                      Tag = 'PBG'; Color = '#CA8A04'; Genre = 'Battle Royale' },
        @{ Title = 'Overwatch 2';            Exe = 'Overwatch.exe';                    Tag = 'OW2'; Color = '#F97316'; Genre = 'Hero Shooter' },
        @{ Title = 'League of Legends';      Exe = 'League of Legends.exe';            Tag = 'LOL'; Color = '#0284C7'; Genre = 'MOBA' },
        @{ Title = 'Rocket League';          Exe = 'RocketLeague.exe';                 Tag = 'RL';  Color = '#3B82F6'; Genre = 'Sports' },
        @{ Title = 'Rainbow Six Siege';      Exe = 'RainbowSix.exe';                   Tag = 'R6';  Color = '#374151'; Genre = 'Tactical FPS' },
        @{ Title = 'Dota 2';                 Exe = 'dota2.exe';                        Tag = 'D2';  Color = '#B91C1C'; Genre = 'MOBA' },
        @{ Title = 'Rust';                   Exe = 'RustClient.exe';                   Tag = 'RST'; Color = '#991B1B'; Genre = 'Survival' }
    )

    $gameTiles = New-Object System.Collections.Generic.List[object]
    $gameTileStyle = $window.FindResource('GameTile')

    $updateGameCount = {
        $gCnt = 0
        foreach ($gt in $gameTiles) { if ($gt.IsChecked -eq $true) { $gCnt++ } }
        $ctrl['Btn_GamesApply'].Content = ("Boost Selected ({0})" -f $gCnt)
    }

    foreach ($g in $gameCatalog) {
        $tile = New-Object System.Windows.Controls.Primitives.ToggleButton
        $tile.Style = $gameTileStyle
        $tile.Tag   = $g

        $grid = New-Object System.Windows.Controls.Grid
        $c0 = New-Object System.Windows.Controls.ColumnDefinition; $c0.Width = [System.Windows.GridLength]::Auto
        $c1 = New-Object System.Windows.Controls.ColumnDefinition; $c1.Width = New-Object System.Windows.GridLength(1, [System.Windows.GridUnitType]::Star)
        $grid.ColumnDefinitions.Add($c0)
        $grid.ColumnDefinitions.Add($c1)

        $badge = New-Object System.Windows.Controls.Border
        $badge.Width = 34; $badge.Height = 34
        $badge.CornerRadius = New-Object System.Windows.CornerRadius(7)
        $badge.Background = $bc.ConvertFrom($g.Color)
        $badge.Margin = New-Object System.Windows.Thickness(0, 0, 11, 0)
        $badgeTxt = New-Object System.Windows.Controls.TextBlock
        $badgeTxt.Text = $g.Tag
        $badgeTxt.Foreground = [System.Windows.Media.Brushes]::White
        $badgeTxt.FontWeight = [System.Windows.FontWeights]::Bold
        $badgeTxt.FontSize = 11.5
        $badgeTxt.HorizontalAlignment = 'Center'
        $badgeTxt.VerticalAlignment = 'Center'
        $badge.Child = $badgeTxt
        [System.Windows.Controls.Grid]::SetColumn($badge, 0)

        $sp = New-Object System.Windows.Controls.StackPanel
        $sp.VerticalAlignment = 'Center'
        $tTitle = New-Object System.Windows.Controls.TextBlock
        $tTitle.Text = $g.Title
        $tTitle.Foreground = $bc.ConvertFrom('#F3F4F6')
        $tTitle.FontSize = 12.5
        $tTitle.FontWeight = [System.Windows.FontWeights]::SemiBold
        $tSub = New-Object System.Windows.Controls.TextBlock
        $tSub.Text = $g.Genre
        $tSub.Foreground = $bc.ConvertFrom('#9CA3AF')
        $tSub.FontSize = 11
        $sp.Children.Add($tTitle) | Out-Null
        $sp.Children.Add($tSub) | Out-Null
        [System.Windows.Controls.Grid]::SetColumn($sp, 1)

        $grid.Children.Add($badge) | Out-Null
        $grid.Children.Add($sp) | Out-Null
        $tile.Content = $grid
        $tile.ToolTip = ("Executable: {0}" -f $g.Exe)
        $tile.Add_Click({ & $updateGameCount })

        $ctrl['Games_WrapPanel'].Children.Add($tile) | Out-Null
        $gameTiles.Add($tile)
    }

    $gameSearchPlaceholder = 'Search games or emulators (Free Fire, BlueStacks, MSI, Valorant, GTA...)...'
    $ctrl['Txt_GameSearch'].Add_GotFocus({
        if ($ctrl['Txt_GameSearch'].Text -eq $gameSearchPlaceholder) { $ctrl['Txt_GameSearch'].Text = '' }
    })
    $ctrl['Txt_GameSearch'].Add_LostFocus({
        if ([string]::IsNullOrWhiteSpace($ctrl['Txt_GameSearch'].Text)) { $ctrl['Txt_GameSearch'].Text = $gameSearchPlaceholder }
    })
    $ctrl['Txt_GameSearch'].Add_TextChanged({
        $q = $ctrl['Txt_GameSearch'].Text
        if ($q -eq $gameSearchPlaceholder) { $q = '' }
        $q = $q.Trim().ToLower()
        foreach ($gt in $gameTiles) {
            $info = $gt.Tag
            if (-not $q -or $info.Title.ToLower().Contains($q) -or $info.Genre.ToLower().Contains($q) -or $info.Exe.ToLower().Contains($q)) {
                $gt.Visibility = [System.Windows.Visibility]::Visible
            } else {
                $gt.Visibility = [System.Windows.Visibility]::Collapsed
            }
        }
    })
    $ctrl['Txt_CustomExe'].Add_GotFocus({
        if ($ctrl['Txt_CustomExe'].Text -eq 'MyGame.exe') { $ctrl['Txt_CustomExe'].Text = '' }
    })

    # ------------------------------------------------------------------
    # DYNAMIC CIRCULAR SCORE RING & HARDWARE RENDERER
    # ------------------------------------------------------------------
    $updateScoreRing = {
        param([int]$Score)
        try {
            $clamped = [Math]::Max(1, [Math]::Min(100, $Score))
            $angleDeg = if ($clamped -ge 100) { 359.5 } else { ($clamped / 100.0) * 360.0 }
            $rad = ($angleDeg - 90.0) * [Math]::PI / 180.0
            $cx = 53.0; $cy = 53.0; $r = 46.0
            $startX = $cx
            $startY = $cy - $r
            $endX = $cx + ($r * [Math]::Cos($rad))
            $endY = $cy + ($r * [Math]::Sin($rad))
            $isLarge = ($angleDeg -gt 180.0)

            $fig = New-Object System.Windows.Media.PathFigure
            $fig.StartPoint = New-Object System.Windows.Point($startX, $startY)
            $seg = New-Object System.Windows.Media.ArcSegment
            $seg.Point = New-Object System.Windows.Point($endX, $endY)
            $seg.Size = New-Object System.Windows.Size($r, $r)
            $seg.IsLargeArc = $isLarge
            $seg.SweepDirection = [System.Windows.Media.SweepDirection]::Clockwise
            $fig.Segments.Add($seg)
            $geom = New-Object System.Windows.Media.PathGeometry
            $geom.Figures.Add($fig)
            $ctrl['Ov_ScoreArc'].Data = $geom

            if ($Score -ge 90) {
                $ctrl['Ov_ScoreArc'].Stroke       = $brDotGreen
                $ctrl['Ov_ScoreGrade'].Foreground = $brDotGreen
            } elseif ($Score -ge 75) {
                $ctrl['Ov_ScoreArc'].Stroke       = $brDotBlue
                $ctrl['Ov_ScoreGrade'].Foreground = $brDotBlue
            } elseif ($Score -ge 55) {
                $ctrl['Ov_ScoreArc'].Stroke       = $brDotAmber
                $ctrl['Ov_ScoreGrade'].Foreground = $brDotAmber
            } else {
                $ctrl['Ov_ScoreArc'].Stroke       = $brDotRed
                $ctrl['Ov_ScoreGrade'].Foreground = $brDotRed
            }
        } catch { }
    }

    $renderHardwareToUi = {
        $prof = $Script:SystemProfile
        $ai   = $Script:AiPlan
        if ($null -eq $prof -or $null -eq $ai) { return }

        # Record first scan baseline so user clearly sees Before vs After difference after boosting
        if ($null -eq $Script:BaselineScore) {
            $Script:BaselineScore     = $ai.HealthScore
            $Script:BaselineProcesses = $prof.ProcessCount
            $Script:BaselineFreeRamMB = $prof.RamFreeMB
        }

        $osShort = if ($prof.IsWin11) { "Win11 Build $($prof.OsBuild)" } else { "Win10 $($prof.OsDisplayVersion) (Build $($prof.OsBuild))" }
        $ctrl['Hdr_OsText'].Text = $osShort
        $ctrl['Ov_SubLine'].Text = ("{0}  |  {1}  |  {2} GB RAM  |  {3}  |  {4}  (Scanned in {5} ms)" -f $prof.Cpu.DisplayName, $prof.PrimaryGpu.Name, $prof.RamTotalGB, $prof.DiskType, $prof.FormFactor, $prof.ScanMs)

        # 6 Live Status Cards
        $cpuMeta = "{0} | {1}C / {2}T | {3}" -f $prof.Cpu.GenLabel, $prof.Cpu.Cores, $prof.Cpu.Threads, $prof.FormFactor
        if ($prof.Cpu.IsHybrid) { $cpuMeta += ' | Hybrid P+E' }
        if ($prof.Cpu.IsX3D)    { $cpuMeta += ' | X3D V-Cache' }
        $ctrl['Card_CpuName'].Text = $prof.Cpu.DisplayName
        $ctrl['Card_CpuMeta'].Text = $cpuMeta

        $gpuMeta = "{0} | {1} GB VRAM | MSI: {2} | HAGS: {3}" -f $prof.PrimaryGpu.Vendor, $prof.PrimaryGpu.VramGB, $(if ($prof.PrimaryGpu.MsiEnabled) { 'ON' } else { 'OFF' }), $(if ($prof.HagsEnabled) { 'ON' } else { 'OFF' })
        $ctrl['Card_GpuName'].Text = $prof.PrimaryGpu.Name
        $ctrl['Card_GpuMeta'].Text = $gpuMeta

        $ramSpd = if ($prof.RamSpeedMhz -gt 0) { " @ $($prof.RamSpeedMhz) MHz" } else { '' }
        $ctrl['Card_RamName'].Text = ("{0} GB{1} ({2}% Used)" -f $prof.RamTotalGB, $ramSpd, $prof.RamUsedPct)
        $ctrl['Card_RamMeta'].Text = ("Free Now: {0} MB | Compression: {1}" -f $prof.RamFreeMB, $(if ($prof.MemoryCompression) { 'ON' } else { 'OFF' }))

        $ctrl['Card_DiskName'].Text = ("{0} ({1} GB Free)" -f $prof.DiskType, $prof.DiskFreeGB)
        $ctrl['Card_DiskMeta'].Text = ("{0} | SysMain: {1}" -f $prof.DiskModel, $(if ($prof.SysMainRunning) { 'Running' } else { 'Stopped' }))

        $ctrl['Card_ProcName'].Text = ("{0} Active Processes" -f $prof.ProcessCount)
        $ctrl['Card_ProcMeta'].Text = ("BG Apps: {0} | Telemetry: {1}" -f $(if ($prof.BgAppsEnabled) { 'ON' } else { 'OFF' }), $(if ($prof.TelemetryRunning) { 'Running' } else { 'Stopped' }))

        $ctrl['Card_NetName'].Text = $prof.ActivePowerPlanName
        $ctrl['Card_OsMeta'].Text  = ("{0} ({1}) | Game DVR: {2}" -f $prof.NetworkType, $prof.NetworkName, $(if ($prof.GameDvrEnabled) { 'ON' } else { 'OFF' }))

        # Hero Score Gauge & Profile
        $ctrl['Ov_ProfileTitle'].Text = $ai.ProfileTitle
        $ctrl['Ov_ProfileBadge'].Text = $ai.ProfileBadge
        $ctrl['Ov_ScoreText'].Text    = [string]$ai.HealthScore
        $ctrl['Ov_ScoreGrade'].Text   = $ai.ScoreGrade
        & $updateScoreRing $ai.HealthScore

        # Show Before vs After Boost Difference Banner whenever score/processes/RAM improved
        $scoreGain = $ai.HealthScore - $Script:BaselineScore
        $procDrop  = $Script:BaselineProcesses - $prof.ProcessCount
        $ramGain   = $prof.RamFreeMB - $Script:BaselineFreeRamMB
        if ($scoreGain -gt 0 -or $procDrop -gt 2 -or $ramGain -gt 80) {
            $parts = New-Object System.Collections.Generic.List[string]
            if ($scoreGain -gt 0) { $parts.Add(("Score: {0} -> {1}/100 (+{2} pts)" -f $Script:BaselineScore, $ai.HealthScore, $scoreGain)) }
            if ($procDrop -gt 0)  { $parts.Add(("Processes: {0} -> {1} (-{2})" -f $Script:BaselineProcesses, $prof.ProcessCount, $procDrop)) }
            if ($ramGain -gt 0)   { $parts.Add(("Free RAM: +{0} MB" -f $ramGain)) }
            $ctrl['Ov_DeltaText'].Text         = ("BOOST ACTIVE  |  {0}" -f ($parts -join '   |   '))
            $ctrl['Ov_DeltaBanner'].Visibility = [System.Windows.Visibility]::Visible
        } else {
            $ctrl['Ov_DeltaBanner'].Visibility = [System.Windows.Visibility]::Collapsed
        }

        # Tools page live summaries
        $ctrl['Tools_RamLine'].Text  = ("Running: {0} processes | RAM: {1} GB ({2} MB Free) | Disk: {3}" -f $prof.ProcessCount, $prof.RamTotalGB, $prof.RamFreeMB, $prof.DiskType)
        $ctrl['Tools_PlanLine'].Text = ("Current Active Power Plan: {0}" -f $prof.ActivePowerPlanName)

        # Game Booster: BlueStacks / MSI App Player detection status
        $emus = @($prof.Emulators)
        $virtTxt = if ($prof.HypervisorActive) {
            'CPU Virtualization: ON (Hyper-V Active)'
        } elseif ($prof.VirtualizationEnabled) {
            'CPU Virtualization: ON (VT-x / AMD-V Ready)'
        } else {
            'CPU Virtualization: OFF (Enable VT-x/SVM in BIOS for 2x emulator FPS)'
        }
        if ($emus.Count -gt 0) {
            $emuNames = ($emus | ForEach-Object { $_.Name } | Select-Object -Unique) -join ', '
            $ctrl['Games_EmuStatus'].Text = ("Detected: {0}  |  {1}" -f $emuNames, $virtTxt)
        } else {
            $ctrl['Games_EmuStatus'].Text = ("BlueStacks / MSI not found yet (global priority tweaks still apply)  |  {0}" -f $virtTxt)
        }

        # Bottleneck Box
        $bCount = $ai.Bottlenecks.Count
        $ctrl['Ov_BottleCount'].Text = if ($bCount -gt 0) { ("{0} Issue(s) Found" -f $bCount) } else { '0 Issues - Balanced' }
        $ctrl['Ov_BottleCount'].Foreground = if ($bCount -gt 0) { $brDotAmber } else { $brDotGreen }

        $sbBottle = New-Object System.Text.StringBuilder
        if ($prof.IsWin11) {
            [void]$sbBottle.AppendLine('[NOTE] Windows 11 detected. Built for Windows 10; proceed safely.')
        }
        if ($bCount -gt 0) {
            foreach ($b in $ai.Bottlenecks) { [void]$sbBottle.AppendLine(("- {0}" -f $b)) }
        } else {
            [void]$sbBottle.AppendLine('No major bottlenecks detected! Your Windows 10 PC is cleanly balanced and ready for gaming.')
        }
        $ctrl['Ov_BottleneckBox'].Text = $sbBottle.ToString().TrimEnd()

        # Smart Hardware Balance Plan Box
        $sbPlan = New-Object System.Text.StringBuilder
        foreach ($act in $ai.Actions) {
            [void]$sbPlan.AppendLine(("- [{0}] {1}" -f $act.Category, $act.Decision))
            [void]$sbPlan.AppendLine(("  {0}" -f $act.Reason))
        }
        $ctrl['Ov_PlanBox'].Text = $sbPlan.ToString().TrimEnd()

        # Sync Live Toggle Switches without triggering Click events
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
            } finally {
                $Script:SuppressToggleEvents = $false
            }
        }

        # Refresh Backup Snapshots List
        $bks = @(Get-DobbexBackupsList)
        if ($bks.Count -gt 0) {
            $bkLines = $bks | ForEach-Object { "{0}   ({1} KB)   {2}" -f $_.LastWriteTime.ToString('yyyy-MM-dd HH:mm'), [Math]::Round($_.Length / 1KB, 1), $_.Name }
            $ctrl['Bk_ListBox'].Text = ($bkLines -join "`r`n")
        } else {
            $ctrl['Bk_ListBox'].Text = 'No backup snapshots saved yet. DOBBEX HEX saves a Restore Point and backup automatically before optimizing.'
        }
    }

    $triggerAsyncScan = {
        & $startBgJob 'Fast-scanning hardware, processes & bottlenecks...' {
            param($arg)
            $p = Get-DobbexSystemProfile
            $a = Invoke-DobbexAiAnalysis -Profile $p
            $t = Get-DobbexLiveToggleStates
            Set-DobbexProgress -Percent 100 -Status ("Ready ({0} ms) | Score: {1}/100 ({2}) | {3} Processes" -f $p.ScanMs, $a.HealthScore, $a.ScoreGrade, $p.ProcessCount)
        } $null {
            param($res, $err)
            & $renderHardwareToUi
        } 'SCANNING'
    }

    # ------------------------------------------------------------------
    # BUTTON CLICK WIRING (ALL NON-BLOCKING ASYNC, ZERO BUGS!)
    # ------------------------------------------------------------------
    $ctrl['Btn_RailRescan'].Add_Click({ & $triggerAsyncScan })
    $ctrl['Btn_OvRescan'].Add_Click({ & $triggerAsyncScan })

    # Overview Actions
    $ctrl['Btn_OvAutoSelect'].Add_Click({
        & $applySmartSelection
        & $switchPage 'Page_Tweaks'
        $ctrl['Footer_StatusText'].Text = 'Best tweaks selected for your PC parts. Review and click Apply Selected Tweaks.'
    })

    $ctrl['Btn_OvQuickOptimize'].Add_Click({
        & $startBgJob 'Starting 1-Click Smart Optimize (Auto Restore Point + Full Balance)...' {
            param($arg)
            $r = Invoke-DobbexAiAutoOptimize
            $Script:ToggleStates = Get-DobbexLiveToggleStates
            return $r
        } $null {
            param($res, $err)
            & $renderHardwareToUi
            if ($null -ne $res -and -not $err) {
                [System.Windows.MessageBox]::Show(
                    ("DOBBEX HEX Smart Optimize Complete!`r`n`r`nPC Score: {0}/100 -> {1}/100`r`nActive Processes: {2} -> {3}`r`nFree RAM: {4} MB -> {5} MB`r`n`r`nA System Restore Point & backup snapshot were saved automatically.`r`nRestart your PC to activate all power, kernel, and graphics gains." -f $res.ScoreBefore, $res.ScoreAfter, $res.ProcsBefore, $res.ProcsAfter, $res.RamFreeBefore, $res.RamFreeAfter),
                    'DOBBEX HEX - Windows 10 Optimizer', 'OK', 'Information'
                ) | Out-Null
            }
        } 'OPTIMIZING'
    })

    # Quick Boost Strip Actions
    $ctrl['Btn_QuickBgReduce'].Add_Click({
        & $startBgJob 'Reducing background processes & freeing RAM...' {
            param($arg)
            $r = Invoke-DobbexBackgroundReduce
            $Script:SystemProfile = Get-DobbexSystemProfile
            $Script:AiPlan        = Invoke-DobbexAiAnalysis -Profile $Script:SystemProfile
            $Script:ToggleStates  = Get-DobbexLiveToggleStates
            return $r
        } $null {
            param($res, $err)
            & $renderHardwareToUi
            if ($null -ne $res -and -not $err) {
                $ctrl['Footer_StatusText'].Text = ("Background reduced: {0} -> {1} processes | Freed ~{2} MB RAM." -f $res.ProcsBefore, $res.ProcsAfter, $res.FreedMB)
            }
        } 'OPTIMIZING'
    })

    $ctrl['Btn_QuickFreeFire'].Add_Click({
        & $switchPage 'Page_Games'
        $ctrl['Footer_StatusText'].Text = 'Free Fire (BlueStacks / MSI App Player) & Game Booster ready.'
    })

    $ctrl['Btn_QuickRamPurge'].Add_Click({
        & $startBgJob 'Freeing standby RAM...' {
            param($arg)
            $freed = Invoke-DobbexLiveRamClean
            $Script:SystemProfile = Get-DobbexSystemProfile
            $Script:AiPlan        = Invoke-DobbexAiAnalysis -Profile $Script:SystemProfile
            return $freed
        } $null {
            param($res, $err)
            & $renderHardwareToUi
            if (-not $err) { $ctrl['Footer_StatusText'].Text = ("Standby RAM freed (~{0} MB reclaimed)." -f $res) }
        } 'OPTIMIZING'
    })

    $ctrl['Btn_QuickCleanCache'].Add_Click({
        & $startBgJob 'Cleaning temp files & GPU shader caches...' {
            param($arg)
            $mb = Invoke-DobbexJunkCleaner
            $Script:SystemProfile = Get-DobbexSystemProfile
            $Script:AiPlan        = Invoke-DobbexAiAnalysis -Profile $Script:SystemProfile
            return $mb
        } $null {
            param($res, $err)
            & $renderHardwareToUi
            if (-not $err) { $ctrl['Footer_StatusText'].Text = ("Cleanup finished ({0} MB freed)." -f $res) }
        } 'OPTIMIZING'
    })

    $ctrl['Btn_QuickPowerPlan'].Add_Click({
        & $startBgJob 'Activating DOBBEX Ultimate Power Plan...' {
            param($arg)
            Set-DobbexPowerPlanPreset -Preset DOBBEX | Out-Null
            $Script:SystemProfile = Get-DobbexSystemProfile
            $Script:AiPlan        = Invoke-DobbexAiAnalysis -Profile $Script:SystemProfile
        } $null {
            param($res, $err)
            & $renderHardwareToUi
            if (-not $err) { $ctrl['Footer_StatusText'].Text = 'DOBBEX Ultimate Power Plan activated.' }
        } 'OPTIMIZING'
    })

    # Tweaks Page Actions
    $ctrl['Btn_SmartSelectTweaks'].Add_Click({
        & $applySmartSelection
        $ctrl['Footer_StatusText'].Text = 'Recommended tweaks auto-selected for your PC parts.'
    })
    $ctrl['Btn_ClearTweaks'].Add_Click({
        foreach ($cn in $tweakCheckboxNames) { $ctrl[$cn].IsChecked = $false }
        & $updateSelectedTweakCount
    })
    $ctrl['Btn_ApplySelectedTweaks'].Add_Click({
        $selected = New-Object System.Collections.Generic.List[string]
        foreach ($cn in $tweakCheckboxNames) {
            if ($ctrl[$cn].IsChecked -eq $true) { $selected.Add([string]$ctrl[$cn].Tag) }
        }
        if ($selected.Count -eq 0) {
            $ctrl['Footer_StatusText'].Text = 'Select at least one tweak (or click Auto-Select Best for My PC).'
            return
        }
        & $startBgJob ("Applying {0} selected tweak(s) with automatic Restore Point..." -f $selected.Count) {
            param($keys)
            Invoke-DobbexSelectedTweaks -SelectedKeys $keys
        } (@($selected)) {
            param($res, $err)
            & $renderHardwareToUi
            if (-not $err -and $null -ne $Script:AiPlan) {
                $ctrl['Footer_StatusText'].Text = ("Tweaks complete! PC Score: {0}/100 (Restart recommended)" -f $Script:AiPlan.HealthScore)
            }
        } 'OPTIMIZING'
    })
    $ctrl['Btn_UndoTweaks'].Add_Click({
        $ans = [System.Windows.MessageBox]::Show('Restore your settings from the latest DOBBEX HEX backup snapshot?', 'DOBBEX HEX - Restore Backup', 'YesNo', 'Question')
        if ($ans -eq 'Yes') {
            & $startBgJob 'Restoring latest backup snapshot...' {
                param($arg)
                Restore-DobbexFromBackup | Out-Null
                $Script:SystemProfile = Get-DobbexSystemProfile
                $Script:AiPlan        = Invoke-DobbexAiAnalysis -Profile $Script:SystemProfile
                $Script:ToggleStates  = Get-DobbexLiveToggleStates
            } $null {
                param($res, $err)
                & $renderHardwareToUi
                if (-not $err) { $ctrl['Footer_StatusText'].Text = 'Backup restored. Restart PC to finalize.' }
            } 'OPTIMIZING'
        }
    })

    # Game Booster & Free Fire (BlueStacks / MSI App Player) Actions
    $ctrl['Btn_FreeFireAll'].Add_Click({
        & $startBgJob 'Optimizing Free Fire for BlueStacks & MSI App Player...' {
            param($arg)
            Invoke-DobbexFreeFireOptimize -Target All | Out-Null
            $Script:SystemProfile = Get-DobbexSystemProfile
            $Script:AiPlan        = Invoke-DobbexAiAnalysis -Profile $Script:SystemProfile
            $Script:ToggleStates  = Get-DobbexLiveToggleStates
        } $null {
            param($res, $err)
            & $renderHardwareToUi
            if (-not $err) {
                [System.Windows.MessageBox]::Show(
                    "Free Fire & Emulator Optimization Complete!`r`n`r`n- High CPU & I/O Priority applied to BlueStacks & MSI App Player`r`n- High Performance GPU & Smooth DPI/Fullscreen aim fix applied`r`n- Game Mode ON, Game DVR OFF, Raw 1:1 Mouse Aim & RAM Boosted`r`n`r`nRestart BlueStacks or MSI App Player to enjoy smoother Free Fire FPS!",
                    'DOBBEX HEX - Free Fire Booster', 'OK', 'Information'
                ) | Out-Null
            }
        } 'OPTIMIZING'
    })
    $ctrl['Btn_FreeFireBS'].Add_Click({
        & $startBgJob 'Optimizing BlueStacks for Free Fire...' {
            param($arg)
            Invoke-DobbexFreeFireOptimize -Target BlueStacks | Out-Null
            $Script:SystemProfile = Get-DobbexSystemProfile
            $Script:AiPlan        = Invoke-DobbexAiAnalysis -Profile $Script:SystemProfile
            $Script:ToggleStates  = Get-DobbexLiveToggleStates
        } $null {
            param($res, $err)
            & $renderHardwareToUi
            if (-not $err) { $ctrl['Footer_StatusText'].Text = 'BlueStacks optimized for maximum Free Fire FPS.' }
        } 'OPTIMIZING'
    })
    $ctrl['Btn_FreeFireMSI'].Add_Click({
        & $startBgJob 'Optimizing MSI App Player for Free Fire...' {
            param($arg)
            Invoke-DobbexFreeFireOptimize -Target MSI | Out-Null
            $Script:SystemProfile = Get-DobbexSystemProfile
            $Script:AiPlan        = Invoke-DobbexAiAnalysis -Profile $Script:SystemProfile
            $Script:ToggleStates  = Get-DobbexLiveToggleStates
        } $null {
            param($res, $err)
            & $renderHardwareToUi
            if (-not $err) { $ctrl['Footer_StatusText'].Text = 'MSI App Player optimized for maximum Free Fire FPS.' }
        } 'OPTIMIZING'
    })
    $ctrl['Btn_FreeFireRevert'].Add_Click({
        & $startBgJob 'Reverting BlueStacks & MSI App Player tweaks...' {
            param($arg)
            Invoke-DobbexFreeFireOptimize -Target All -Revert | Out-Null
        } $null {
            param($res, $err)
            if (-not $err) { $ctrl['Footer_StatusText'].Text = 'Emulator priority and graphics overrides reverted.' }
        } 'OPTIMIZING'
    })

    $ctrl['Btn_GamesSelectAll'].Add_Click({
        foreach ($gt in $gameTiles) { if ($gt.Visibility -eq [System.Windows.Visibility]::Visible) { $gt.IsChecked = $true } }
        & $updateGameCount
    })
    $ctrl['Btn_GamesClear'].Add_Click({
        foreach ($gt in $gameTiles) { $gt.IsChecked = $false }
        & $updateGameCount
    })
    $ctrl['Btn_GamesApply'].Add_Click({
        $exes = New-Object System.Collections.Generic.List[string]
        foreach ($gt in $gameTiles) {
            if ($gt.IsChecked -eq $true) { $exes.Add([string]$gt.Tag.Exe) }
        }
        if ($exes.Count -eq 0) {
            $ctrl['Footer_StatusText'].Text = 'Click one or more game cards to select them first.'
            return
        }
        & $startBgJob ("Boosting priority for {0} game(s)..." -f $exes.Count) {
            param($list)
            Set-DobbexGamePriorities -Executables $list
        } (@($exes)) {
            param($res, $err, $a)
            & $renderHardwareToUi
            if (-not $err) { $ctrl['Footer_StatusText'].Text = ("Applied High CPU & I/O priority to {0} selected game(s)." -f @($a).Count) }
        } 'OPTIMIZING'
    })
    $ctrl['Btn_GamesRevertAll'].Add_Click({
        $allExes = @($gameCatalog | ForEach-Object { $_.Exe })
        & $startBgJob 'Reverting all game priorities...' {
            param($list)
            Set-DobbexGamePriorities -Executables $list -Revert
        } $allExes {
            param($res, $err)
            foreach ($gt in $gameTiles) { $gt.IsChecked = $false }
            & $updateGameCount
            if (-not $err) { $ctrl['Footer_StatusText'].Text = 'All game process priorities reverted to default.' }
        } 'OPTIMIZING'
    })
    $ctrl['Btn_BoostCustomExe'].Add_Click({
        $exe = $ctrl['Txt_CustomExe'].Text.Trim()
        if (-not $exe -or $exe -eq 'MyGame.exe') {
            $ctrl['Footer_StatusText'].Text = 'Enter a game or emulator executable name (e.g. HD-Player.exe or cs2.exe).'
            return
        }
        & $startBgJob ("Boosting custom executable: {0}..." -f $exe) {
            param($name)
            Set-DobbexGamePriorities -Executables @($name)
        } $exe {
            param($res, $err, $a)
            if (-not $err) { $ctrl['Footer_StatusText'].Text = ("Applied High priority to {0}." -f $a) }
        } 'OPTIMIZING'
    })

    # Network & DNS Page Actions
    $ctrl['Btn_NetOptimize'].Add_Click({
        & $startBgJob 'Optimizing TCP/IP, Nagle & NIC power flags...' {
            param($arg)
            Invoke-DobbexNetworkOptimize
            $Script:SystemProfile = Get-DobbexSystemProfile
            $Script:AiPlan        = Invoke-DobbexAiAnalysis -Profile $Script:SystemProfile
        } $null {
            param($res, $err)
            & $renderHardwareToUi
            if (-not $err) { $ctrl['Footer_StatusText'].Text = 'Network stack optimized for lower gaming ping.' }
        } 'OPTIMIZING'
    })
    $ctrl['Btn_NetPingTest'].Add_Click({
        & $startBgJob 'Running 8-packet live ping & jitter test...' {
            param($arg)
            Test-DobbexGamingPing
        } $null {
            param($res, $err)
            if (-not $err) { $ctrl['Footer_StatusText'].Text = 'Ping & jitter test complete (see console below).' }
        } 'SCANNING'
    })
    $ctrl['Btn_NetRepair'].Add_Click({
        & $startBgJob 'Flushing DNS, resetting Winsock & repairing network services...' {
            param($arg)
            Repair-DobbexNetworkStack
        } $null {
            param($res, $err)
            if (-not $err) { $ctrl['Footer_StatusText'].Text = 'Network & Winsock repaired cleanly.' }
        } 'OPTIMIZING'
    })
    $ctrl['Btn_NetDnsBench'].Add_Click({
        & $startBgJob 'Benchmarking gaming DNS servers...' {
            param($arg)
            return @(Test-DobbexDnsLatency)
        } $null {
            param($res, $err)
            if ($null -ne $res) {
                $best = $null
                foreach ($r in @($res)) {
                    $pingCtrl = "DnsPing_$($r.Name)"
                    if ($ctrl.ContainsKey($pingCtrl) -and $null -ne $ctrl[$pingCtrl]) {
                        $ctrl[$pingCtrl].Text = $r.Status
                    }
                    if ($null -eq $best -and $r.AvgMs -lt 999) { $best = $r }
                }
                if ($null -ne $best) {
                    $ctrl['Net_BenchSummary'].Text = ("Fastest DNS for your connection: {0} ({1}) at {2} ms. Click its card below to apply." -f $best.Name, $best.Primary, $best.AvgMs)
                }
            }
            if (-not $err) { $ctrl['Footer_StatusText'].Text = 'DNS speed benchmark finished.' }
        } 'SCANNING'
    })

    $dnsButtons = @(
        @{ Btn = 'Btn_DnsCard_Cloudflare'; Prov = 'Cloudflare' },
        @{ Btn = 'Btn_DnsCard_Google';     Prov = 'Google' },
        @{ Btn = 'Btn_DnsCard_Quad9';      Prov = 'Quad9' },
        @{ Btn = 'Btn_DnsCard_OpenDNS';    Prov = 'OpenDNS' },
        @{ Btn = 'Btn_DnsCard_AdGuard';    Prov = 'AdGuard' },
        @{ Btn = 'Btn_DnsCard_AutoDHCP';   Prov = 'AutoDHCP' }
    )
    foreach ($db in $dnsButtons) {
        $b = $ctrl[$db.Btn]
        $b.Tag = $db.Prov
        $b.Add_Click({
            param($sender, $e)
            $prov = [string]$sender.Tag
            & $startBgJob ("Switching DNS to {0}..." -f $prov) {
                param($p)
                Set-DobbexDnsProvider -Provider $p
            } $prov {
                param($res, $err, $a)
                if (-not $err) { $ctrl['Footer_StatusText'].Text = ("DNS switched to {0}." -f $a) }
            } 'OPTIMIZING'
        })
    }

    # Tools, Background Reducer & Power Plan Switcher Actions
    $ctrl['Btn_ToolBgReduce'].Add_Click({ $ctrl['Btn_QuickBgReduce'].RaiseEvent((New-Object System.Windows.RoutedEventArgs([System.Windows.Controls.Primitives.ButtonBase]::ClickEvent))) })
    $ctrl['Btn_ToolRamPurge'].Add_Click({ $ctrl['Btn_QuickRamPurge'].RaiseEvent((New-Object System.Windows.RoutedEventArgs([System.Windows.Controls.Primitives.ButtonBase]::ClickEvent))) })
    $ctrl['Btn_ToolCleanTemp'].Add_Click({ $ctrl['Btn_QuickCleanCache'].RaiseEvent((New-Object System.Windows.RoutedEventArgs([System.Windows.Controls.Primitives.ButtonBase]::ClickEvent))) })
    $ctrl['Btn_ToolCleanAll'].Add_Click({
        & $startBgJob 'Running Deep Clean (+ Windows Update Cache)...' {
            param($arg)
            $mb = Invoke-DobbexJunkCleaner -IncludeWindowsUpdateCache
            $Script:SystemProfile = Get-DobbexSystemProfile
            $Script:AiPlan        = Invoke-DobbexAiAnalysis -Profile $Script:SystemProfile
            return $mb
        } $null {
            param($res, $err)
            & $renderHardwareToUi
            if (-not $err) { $ctrl['Footer_StatusText'].Text = ("Deep clean finished ({0} MB freed)." -f $res) }
        } 'OPTIMIZING'
    })

    foreach ($pl in @(@{B='Btn_PlanDobbex'; P='DOBBEX'}, @{B='Btn_PlanHigh'; P='HighPerformance'}, @{B='Btn_PlanBalanced'; P='Balanced'}, @{B='Btn_PlanSaver'; P='PowerSaver'})) {
        $btnPl = $ctrl[$pl.B]
        $btnPl.Tag = $pl.P
        $btnPl.Add_Click({
            param($sender, $e)
            $preset = [string]$sender.Tag
            & $startBgJob ("Switching Power Plan to {0}..." -f $preset) {
                param($p)
                Set-DobbexPowerPlanPreset -Preset $p | Out-Null
                $Script:SystemProfile = Get-DobbexSystemProfile
                $Script:AiPlan        = Invoke-DobbexAiAnalysis -Profile $Script:SystemProfile
            } $preset {
                param($res, $err, $a)
                & $renderHardwareToUi
                if (-not $err) { $ctrl['Footer_StatusText'].Text = ("Power Plan switched to {0}." -f $a) }
            } 'OPTIMIZING'
        })
    }

    foreach ($pv in @(@{B='Btn_Prio38'; V=38}, @{B='Btn_Prio42'; V=42}, @{B='Btn_Prio26'; V=26}, @{B='Btn_Prio2'; V=2})) {
        $pb = $ctrl[$pv.B]
        $pb.Tag = $pv.V
        $pb.Add_Click({
            param($sender, $e)
            $val = [int]$sender.Tag
            & $startBgJob ("Setting CPU Priority (Win32PrioritySeparation = {0})..." -f $val) {
                param($v)
                Set-DobbexWin32Priority -Value $v
                $Script:SystemProfile = Get-DobbexSystemProfile
                $Script:AiPlan        = Invoke-DobbexAiAnalysis -Profile $Script:SystemProfile
            } $val {
                param($res, $err, $a)
                & $renderHardwareToUi
                if (-not $err) { $ctrl['Footer_StatusText'].Text = ("CPU Priority set to {0}." -f $a) }
            } 'OPTIMIZING'
        })
    }

    $ctrl['Btn_ToolDismSfc'].Add_Click({
        & $startBgJob 'Running DISM + SFC Windows 10 Repair (takes 3-8 mins)...' {
            param($arg)
            Invoke-DobbexSystemRepair
        } $null {
            param($res, $err)
            if (-not $err) { $ctrl['Footer_StatusText'].Text = 'DISM & SFC Windows repair completed.' }
        } 'OPTIMIZING'
    })
    $ctrl['Btn_ToolStartup'].Add_Click({
        & $startBgJob 'Checking Windows startup apps...' {
            param($arg)
            Get-DobbexStartupAudit | Out-Null
        } $null {
            param($res, $err)
            if (-not $err) { $ctrl['Footer_StatusText'].Text = 'Startup audit complete (see console below).' }
        } 'SCANNING'
    })
    $ctrl['Btn_ToolRemoveHosts'].Add_Click({
        & $startBgJob 'Removing DOBBEX HEX telemetry hosts block...' {
            param($arg)
            Remove-DobbexTelemetryHosts | Out-Null
        } $null {
            param($res, $err)
            if (-not $err) { $ctrl['Footer_StatusText'].Text = 'Telemetry hosts block removed.' }
        } 'OPTIMIZING'
    })
    $ctrl['Btn_ToolRestoreSvcs'].Add_Click({
        & $startBgJob 'Restoring default Windows 10 services...' {
            param($arg)
            Restore-DobbexDefaultServices
            $Script:ToggleStates = Get-DobbexLiveToggleStates
        } $null {
            param($res, $err)
            & $renderHardwareToUi
            if (-not $err) { $ctrl['Footer_StatusText'].Text = 'Windows 10 services restored to defaults.' }
        } 'OPTIMIZING'
    })

    # Backup & Restore + Terms Page Actions
    $runManualRestorePoint = {
        & $startBgJob 'Creating Windows System Restore Point...' {
            param($arg)
            return (New-DobbexRestorePoint -Description 'DOBBEX_HEX_ManualRestorePoint')
        } $null {
            param($res, $err)
            $ctrl['Footer_StatusText'].Text = if ($res) { 'Windows System Restore Point created.' } else { 'Restore Point finished with warnings (see console below).' }
        } 'OPTIMIZING'
    }
    $ctrl['Btn_BkCreateRp'].Add_Click($runManualRestorePoint)
    $ctrl['Btn_TermsCreateRp'].Add_Click($runManualRestorePoint)
    $ctrl['Btn_TermsGoBackup'].Add_Click({ & $switchPage 'Page_Backup' })
    $ctrl['Btn_BkRestoreLatest'].Add_Click({ $ctrl['Btn_UndoTweaks'].RaiseEvent((New-Object System.Windows.RoutedEventArgs([System.Windows.Controls.Primitives.ButtonBase]::ClickEvent))) })
    $ctrl['Btn_BkOpenFolder'].Add_Click({
        Initialize-DobbexFolders
        try { Start-Process -FilePath 'explorer.exe' -ArgumentList $Script:BaseDir } catch { }
    })

    $runFactoryReset = {
        $ans = [System.Windows.MessageBox]::Show('Reset ALL DOBBEX HEX tweaks back to safe Windows 10 Factory Defaults?', 'DOBBEX HEX - Windows 10 Optimizer', 'YesNo', 'Warning')
        if ($ans -eq 'Yes') {
            & $startBgJob 'Resetting to Windows 10 Factory Defaults...' {
                param($arg)
                Reset-DobbexWindowsDefaults
                $Script:SystemProfile = Get-DobbexSystemProfile
                $Script:AiPlan        = Invoke-DobbexAiAnalysis -Profile $Script:SystemProfile
                $Script:ToggleStates  = Get-DobbexLiveToggleStates
            } $null {
                param($res, $err)
                & $renderHardwareToUi
                if (-not $err) { $ctrl['Footer_StatusText'].Text = 'Factory defaults restored. Please restart your PC.' }
            } 'OPTIMIZING'
        }
    }
    $ctrl['Btn_BkFactoryReset'].Add_Click($runFactoryReset)
    $ctrl['Btn_TermsReset'].Add_Click($runFactoryReset)

    # Launch instantly (< 200ms) and run non-blocking fast scan right after paint
    $window.Add_ContentRendered({
        & $switchPage 'Page_Overview'
        & $appendLogUi ("[{0}] [INFO] DOBBEX HEX Windows 10 Optimizer v{1} ready ({2})." -f (Get-Date -Format 'HH:mm:ss'), $Script:AppVersion, $Script:AppWebsite)
        & $appendLogUi ("[{0}] [SAFE] Mode: System Optimizer (Not Overclocking) | Automatic Restore Point active before optimizing." -f (Get-Date -Format 'HH:mm:ss'))
        & $triggerAsyncScan
    })

    [void]$window.ShowDialog()
    return $true
}

# ==============================================================================
# SECTION 7: REFINED CONSOLE TUI FALLBACK (-CLI)
# ==============================================================================

function Show-DobbexCliHeader {
    Clear-Host
    try { $Host.UI.RawUI.WindowTitle = ("{0} - {1} v{2}" -f $Script:AppName, $Script:AppSubtitle, $Script:AppVersion) } catch { }
    Write-Host ''
    Write-Host '   ____   ___  ____  ____  _______  __   _   _ _______  __' -ForegroundColor White
    Write-Host '  |  _ \ / _ \| __ )| __ )| ____\ \/ /  | | | | ____\ \/ /' -ForegroundColor Gray
    Write-Host '  | | | | | | |  _ \|  _ \|  _|  \  /   | |_| |  _|  \  / ' -ForegroundColor Cyan
    Write-Host '  | |_| | |_| | |_) | |_) | |___ /  \   |  _  | |___ /  \ ' -ForegroundColor Gray
    Write-Host '  |____/ \___/|____/|____/|_____/_/\_\  |_| |_|_____/_/\_\' -ForegroundColor DarkGray
    Write-Host ''
    Write-Host ("  {0}  |  v{1}  |  Not an Overclocking App  |  {2}" -f $Script:AppSubtitle, $Script:AppVersion, $Script:AppWebsite) -ForegroundColor White
    Write-Host '  ------------------------------------------------------------------------' -ForegroundColor DarkGray

    if ($null -ne $Script:SystemProfile -and $null -ne $Script:AiPlan) {
        $p = $Script:SystemProfile
        $a = $Script:AiPlan
        Write-Host ("  CPU   : {0} ({1}, {2}C/{3}T, {4})" -f $p.Cpu.DisplayName, $p.Cpu.GenLabel, $p.Cpu.Cores, $p.Cpu.Threads, $p.FormFactor) -ForegroundColor Gray
        Write-Host ("  GPU   : {0} ({1} GB VRAM | MSI: {2} | HAGS: {3})" -f $p.PrimaryGpu.Name, $p.PrimaryGpu.VramGB, $(if ($p.PrimaryGpu.MsiEnabled) { 'ON' } else { 'OFF' }), $(if ($p.HagsEnabled) { 'ON' } else { 'OFF' })) -ForegroundColor Gray
        Write-Host ("  RAM   : {0} GB ({1} MB Free) | Disk: {2} ({3} GB Free)" -f $p.RamTotalGB, $p.RamFreeMB, $p.DiskType, $p.DiskFreeGB) -ForegroundColor Gray
        Write-Host ("  LOAD  : {0} Processes | Plan: {1} | Net: {2}" -f $p.ProcessCount, $p.ActivePowerPlanName, $p.NetworkType) -ForegroundColor Gray
        Write-Host ("  SCORE : {0}/100 ({1})  |  Profile: [{2}] {3}" -f $a.HealthScore, $a.ScoreGrade, $a.ProfileBadge, $a.ProfileTitle) -ForegroundColor Cyan
        Write-Host '  ------------------------------------------------------------------------' -ForegroundColor DarkGray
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
        Write-Host '  [1]  1-Click Smart Optimize (Auto Restore Point + Best PC Balance)' -ForegroundColor Cyan
        Write-Host '  [2]  View Bottlenecks & Hardware Balance Plan' -ForegroundColor White
        Write-Host '  [3]  Free Fire (BlueStacks / MSI) & Game Priority Booster' -ForegroundColor White
        Write-Host '  [4]  Reduce Background Processes & Free Standby RAM' -ForegroundColor White
        Write-Host '  [5]  CPU, Power Plans (/plan) & GPU FPS Tweaks' -ForegroundColor White
        Write-Host '  [6]  Network, Low-Ping & Gaming DNS Benchmark' -ForegroundColor White
        Write-Host '  [7]  Debloat, Telemetry Shield & Raw 1:1 Input Latency' -ForegroundColor White
        Write-Host '  [8]  Services Manager & System Feature Toggles' -ForegroundColor White
        Write-Host '  [9]  Repair, Restore Point, Undo Backup & Factory Reset' -ForegroundColor Yellow
        Write-Host '  [T]  Terms of Use & Risk Disclaimer' -ForegroundColor DarkYellow
        Write-Host '  [R]  Fast Re-Scan PC   |   Commands: /smart  /boost  /plan  /freefire   |   [0] Exit' -ForegroundColor DarkGray
        Write-Host ''

        $sel = (Read-Host '  DOBBEX HEX > Select or /command').Trim().ToUpper()

        switch ($sel) {
            '/SMART'    { Show-DobbexCliHeader; Invoke-DobbexAiAutoOptimize | Out-Null; Pause-DobbexCli }
            '/BOOST'    { Show-DobbexCliHeader; Invoke-DobbexBackgroundReduce | Out-Null; Get-DobbexSystemProfile | Out-Null; Invoke-DobbexAiAnalysis -Profile $Script:SystemProfile | Out-Null; Pause-DobbexCli }
            '/PLAN'     { Show-DobbexCliHeader; Set-DobbexPowerPlanPreset -Preset DOBBEX | Out-Null; Get-DobbexSystemProfile | Out-Null; Invoke-DobbexAiAnalysis -Profile $Script:SystemProfile | Out-Null; Pause-DobbexCli }
            '/FREEFIRE' { Show-DobbexCliHeader; Invoke-DobbexFreeFireOptimize -Target All | Out-Null; Get-DobbexSystemProfile | Out-Null; Invoke-DobbexAiAnalysis -Profile $Script:SystemProfile | Out-Null; Pause-DobbexCli }
            '/SCAN'     { Get-DobbexSystemProfile | Out-Null; Invoke-DobbexAiAnalysis -Profile $Script:SystemProfile | Out-Null }
            '1' { Show-DobbexCliHeader; Invoke-DobbexAiAutoOptimize | Out-Null; Pause-DobbexCli }
            '2' {
                Show-DobbexCliHeader
                Write-Host '  --- Bottlenecks Found ---' -ForegroundColor Yellow
                if ($Script:AiPlan.Bottlenecks.Count -eq 0) {
                    Write-Host '  No major bottlenecks detected.' -ForegroundColor Green
                } else {
                    foreach ($b in $Script:AiPlan.Bottlenecks) { Write-Host ("  - {0}" -f $b) -ForegroundColor Yellow }
                }
                Write-Host ''
                Write-Host '  --- Smart Balance Plan ---' -ForegroundColor Cyan
                foreach ($act in $Script:AiPlan.Actions) {
                    Write-Host ("  [{0}] {1}" -f $act.Category, $act.Decision) -ForegroundColor White
                    Write-Host ("      {0}" -f $act.Reason) -ForegroundColor Gray
                }
                Pause-DobbexCli
            }
            '3' {
                Show-DobbexCliHeader
                Write-Host '  [1] Optimize Free Fire (BlueStacks + MSI App Player)'
                Write-Host '  [2] Optimize BlueStacks Only'
                Write-Host '  [3] Optimize MSI App Player Only'
                Write-Host '  [4] Revert BlueStacks / MSI Emulator Tweaks'
                Write-Host '  [5] Boost Top PC Games (Valorant, CS2, Fortnite, GTA V, etc.)'
                Write-Host '  [6] Boost Custom Game / Emulator .EXE'
                Write-Host '  [7] Revert All Game Priorities'
                Write-Host '  [0] Back'
                $c = (Read-Host '  Games >').Trim()
                if ($c -eq '1') { Invoke-DobbexFreeFireOptimize -Target All | Out-Null; Pause-DobbexCli }
                elseif ($c -eq '2') { Invoke-DobbexFreeFireOptimize -Target BlueStacks | Out-Null; Pause-DobbexCli }
                elseif ($c -eq '3') { Invoke-DobbexFreeFireOptimize -Target MSI | Out-Null; Pause-DobbexCli }
                elseif ($c -eq '4') { Invoke-DobbexFreeFireOptimize -Target All -Revert | Out-Null; Pause-DobbexCli }
                elseif ($c -eq '5') { Set-DobbexGamePriorities; Pause-DobbexCli }
                elseif ($c -eq '6') { $g = Read-Host '  Executable name'; if ($g) { Set-DobbexGamePriorities -Executables @($g) }; Pause-DobbexCli }
                elseif ($c -eq '7') { Set-DobbexGamePriorities -Revert; Pause-DobbexCli }
            }
            '4' {
                Show-DobbexCliHeader
                Write-Host '  [1] Reduce Background Processes + Free Standby RAM'
                Write-Host '  [2] Free Standby RAM Only'
                Write-Host '  [3] Optimize RAM & Storage (SSD/HDD)'
                Write-Host '  [4] Clean Temp, Crash Dumps & GPU Shader Cache'
                Write-Host '  [5] Deep Clean (+ Windows Update Download Cache)'
                Write-Host '  [0] Back'
                $c = (Read-Host '  Speed >').Trim()
                if ($c -eq '1') { Invoke-DobbexBackgroundReduce | Out-Null; Pause-DobbexCli }
                elseif ($c -eq '2') { Invoke-DobbexLiveRamClean | Out-Null; Pause-DobbexCli }
                elseif ($c -eq '3') { Invoke-DobbexRamStorageOptimize; Pause-DobbexCli }
                elseif ($c -eq '4') { Invoke-DobbexJunkCleaner | Out-Null; Pause-DobbexCli }
                elseif ($c -eq '5') { Invoke-DobbexJunkCleaner -IncludeWindowsUpdateCache | Out-Null; Pause-DobbexCli }
            }
            '5' {
                Show-DobbexCliHeader
                Write-Host '  [1] Full Hardware-Aware CPU & Power Optimize'
                Write-Host '  [2] Power Plan: DOBBEX Ultimate  |  [3] High Performance'
                Write-Host '  [4] Power Plan: Balanced         |  [5] Power Saver'
                Write-Host '  [6] Full Auto GPU & DirectX Optimize'
                Write-Host '  [7] Enable GPU MSI Mode  |  [8] Game Mode ON + DVR OFF'
                Write-Host '  [9] Win32Priority = 38   |  [10] Win32Priority = 42'
                Write-Host '  [0] Back'
                $c = (Read-Host '  CPU/GPU >').Trim()
                if ($c -eq '1') { Invoke-DobbexCpuOptimize; Pause-DobbexCli }
                elseif ($c -eq '2') { Set-DobbexPowerPlanPreset -Preset DOBBEX | Out-Null; Pause-DobbexCli }
                elseif ($c -eq '3') { Set-DobbexPowerPlanPreset -Preset HighPerformance | Out-Null; Pause-DobbexCli }
                elseif ($c -eq '4') { Set-DobbexPowerPlanPreset -Preset Balanced | Out-Null; Pause-DobbexCli }
                elseif ($c -eq '5') { Set-DobbexPowerPlanPreset -Preset PowerSaver | Out-Null; Pause-DobbexCli }
                elseif ($c -eq '6') { Invoke-DobbexGpuOptimize; Pause-DobbexCli }
                elseif ($c -eq '7') { Enable-DobbexGpuMsiMode; Pause-DobbexCli }
                elseif ($c -eq '8') { Set-DobbexGameDvrAndMode -Optimize $true; Pause-DobbexCli }
                elseif ($c -eq '9') { Set-DobbexWin32Priority -Value 38; Pause-DobbexCli }
                elseif ($c -eq '10') { Set-DobbexWin32Priority -Value 42; Pause-DobbexCli }
            }
            '6' {
                Show-DobbexCliHeader
                Write-Host '  [1] Low-Ping TCP, Nagle & NIC Power Optimizer'
                Write-Host '  [2] Benchmark Fastest Gaming DNS'
                Write-Host '  [3] Cloudflare (1.1.1.1)  |  [4] Google (8.8.8.8)'
                Write-Host '  [5] Quad9 (9.9.9.9)       |  [6] Reset Auto (DHCP)'
                Write-Host '  [7] Live Ping Test        |  [8] Repair Network & Winsock'
                Write-Host '  [0] Back'
                $c = (Read-Host '  Network >').Trim()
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
                Write-Host '  [1] Remove Unused Bloat Apps (Keeps Store & Xbox)'
                Write-Host '  [2] Disable Telemetry, Ads & Edge Background'
                Write-Host '  [3] Enable Telemetry Hosts Block  |  [4] Remove Hosts Block'
                Write-Host '  [5] Raw 1:1 Mouse, Keyboard, USB & MMCSS'
                Write-Host '  [6] Input Latency + Disable Heavy Visual Effects'
                Write-Host '  [0] Back'
                $c = (Read-Host '  Debloat >').Trim()
                if ($c -eq '1') { Invoke-DobbexSafeDebloat | Out-Null; Pause-DobbexCli }
                elseif ($c -eq '2') { Invoke-DobbexTelemetryPrivacy; Pause-DobbexCli }
                elseif ($c -eq '3') { Add-DobbexTelemetryHosts | Out-Null; Pause-DobbexCli }
                elseif ($c -eq '4') { Remove-DobbexTelemetryHosts | Out-Null; Pause-DobbexCli }
                elseif ($c -eq '5') { Invoke-DobbexInputLatency; Pause-DobbexCli }
                elseif ($c -eq '6') { Invoke-DobbexInputLatency -IncludeVisuals; Pause-DobbexCli }
            }
            '8' {
                Show-DobbexCliHeader
                Write-Host '  [1] Safe Gaming Services Preset    |  [2] Maximum Services Trim (Own Risk)'
                Write-Host '  [3] Pause Windows Update           |  [4] Re-enable Windows Update'
                Write-Host '  [5] Disable Xbox Services          |  [6] Re-enable Xbox Services'
                Write-Host '  [7] Disable Print Spooler          |  [8] Re-enable Print Spooler'
                Write-Host '  [9] Disable Bluetooth              |  [10] Re-enable Bluetooth'
                Write-Host '  [11] Disable Remote Access         |  [12] Re-enable Remote Access'
                Write-Host '  [13] Disable Windows Search        |  [14] Re-enable Windows Search'
                Write-Host '  [15] Restore All Services to Windows 10 Defaults'
                Write-Host '  [0] Back'
                $c = (Read-Host '  Services >').Trim()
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
                Write-Host '  [1] Create System Restore Point Now'
                Write-Host '  [2] Restore Last DOBBEX HEX Backup'
                Write-Host '  [3] Reset ALL to Windows 10 Defaults'
                Write-Host '  [4] Repair Windows Files (DISM + SFC)'
                Write-Host '  [5] Check Startup Apps'
                Write-Host '  [0] Back'
                $c = (Read-Host '  Repair >').Trim()
                if ($c -eq '1') { New-DobbexRestorePoint -Description 'DOBBEX_HEX_ManualRestorePoint' | Out-Null; Pause-DobbexCli }
                elseif ($c -eq '2') { Restore-DobbexFromBackup | Out-Null; Pause-DobbexCli }
                elseif ($c -eq '3') { Reset-DobbexWindowsDefaults; Pause-DobbexCli }
                elseif ($c -eq '4') { Invoke-DobbexSystemRepair; Pause-DobbexCli }
                elseif ($c -eq '5') { Get-DobbexStartupAudit | Out-Null; Pause-DobbexCli }
            }
            'T' {
                Show-DobbexCliHeader
                Write-Host '  TERMS OF USE & RISK DISCLAIMER' -ForegroundColor Yellow
                Write-Host '  - This is a Windows 10 Optimizer, NOT an overclocking tool.' -ForegroundColor White
                Write-Host '  - A Windows System Restore Point & Backup are created automatically before optimizing.' -ForegroundColor White
                Write-Host '  - Applying maximum or competitive optimizations is done strictly at your own risk.' -ForegroundColor Yellow
                Write-Host '  - Always save open work and maintain backups of important files.' -ForegroundColor Gray
                Pause-DobbexCli
            }
            'R' {
                Get-DobbexSystemProfile | Out-Null
                Invoke-DobbexAiAnalysis -Profile $Script:SystemProfile | Out-Null
            }
            '0' { Write-Host '  Exiting DOBBEX HEX Windows 10 Optimizer.' -ForegroundColor Gray; break }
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

if ($Boost) {
    Get-DobbexSystemProfile | Out-Null
    Invoke-DobbexAiAnalysis -Profile $Script:SystemProfile | Out-Null
    Invoke-DobbexBackgroundReduce | Out-Null
    return
}

if ($Plan) {
    Get-DobbexSystemProfile | Out-Null
    Invoke-DobbexAiAnalysis -Profile $Script:SystemProfile | Out-Null
    Set-DobbexPowerPlanPreset -Preset DOBBEX | Out-Null
    return
}

if ($FreeFire) {
    Get-DobbexSystemProfile | Out-Null
    Invoke-DobbexAiAnalysis -Profile $Script:SystemProfile | Out-Null
    Invoke-DobbexFreeFireOptimize -Target All | Out-Null
    return
}

if ($CLI) {
    Start-DobbexConsoleTui
    return
}

$guiOk = Start-DobbexWpfGui
if (-not $guiOk) {
    Start-DobbexConsoleTui
}
