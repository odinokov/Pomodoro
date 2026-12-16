#Requires -Version 5.1
# Run in a fresh PowerShell process. Never call LockWorkStation in this suite.
$ErrorActionPreference = 'Stop'
$timerPath = Join-Path (Split-Path $PSScriptRoot -Parent) 'pomodoro.ps1'
. $timerPath -NoTray -NoSound
$script:checks = 0
function Assert-Equal($Actual, $Expected, [string]$Label) {
    if ($Actual -cne $Expected) { throw "$Label - expected '$Expected', got '$Actual'" }
    $script:checks++
}

Assert-Equal ([bool]$LockScreen) $false 'Default lock state'
Assert-Equal (Format-Countdown 0) '00:00' 'Zero'
Assert-Equal (Format-Countdown 3599) '59:59' 'Before hour boundary'
Assert-Equal (Format-Countdown 3600) '60:00' 'Full hour'
Assert-Equal (Format-Countdown 7199) '119:59' 'Above one hour'
Assert-Equal (Format-Countdown 7200) '120:00' 'Maximum work duration'
Assert-Equal (Format-Duration 90060) '25h 01m' 'Totals above one day'
. $timerPath -NoLockScreen -NoTray -NoSound
Assert-Equal ([bool]$LockScreen) $false 'Legacy switch'
$rejected = $false
try { . $timerPath -LockScreen -NoLockScreen } catch [System.Management.Automation.ParameterBindingException] { $rejected = $true }
Assert-Equal $rejected $true 'Conflicting switches rejected'
. $timerPath -LockScreen -NoTray -NoSound
Assert-Equal ([bool]$LockScreen) $true 'Explicit locking'
Initialize-Desktop
if ($env:OS -eq 'Windows_NT') {
    $ready = [Pomodoro.Desktop]::IsUnlocked()
    Assert-Equal ($null -eq $ready -or $ready -is [bool]) $true 'Query Windows session'
    $NoTray = $false
    try {
        Initialize-Tray
        Set-Status 'PAUSED WORK 90:00' 'Resume' $true
        Assert-Equal $script:TrayIcon.ContextMenuStrip.Items[0].Text 'Resume' 'Tray resume'
        Set-Status 'WORK 90:00' 'Pause' $true
        Assert-Equal $script:TrayIcon.ContextMenuStrip.Items[0].Text 'Pause' 'Tray pause'
    } finally { Remove-Tray; $NoTray = $true }
}
function Request-ScreenLock { $script:locks += $script:phases.Count }
function Send-Sound([string]$Phase) { $script:sounds += $Phase }
function Show-Notification([string]$Title, [string]$Body) { $script:notices += $Title }
function Read-Action { return $script:keys.Dequeue() }
function Get-DesktopReady { return $script:states.Dequeue() }
function New-Queue([array]$Values) {
    $queue = New-Object System.Collections.Queue
    foreach ($value in $Values) { $queue.Enqueue($value) }
    return ,$queue
}

$script:states = New-Queue @($false, $false, $true)
$script:keys = New-Queue @('p','s')
Assert-Equal (Wait-ForDesktop) $true 'Resume after unlock'
Assert-Equal $script:states.Count 0 'Skip and resume cannot bypass a locked desktop'
$script:states = New-Queue @($null, $null)
$script:keys = New-Queue @('s','P')
Assert-Equal (Wait-ForDesktop) $true 'Manual resume on unknown state'
$script:states = New-Queue @($false)
$script:keys = New-Queue @('Q')
Assert-Equal (Wait-ForDesktop) $false 'Quit while waiting'

$script:sounds = @()
$script:keys = New-Queue @('P','p','','S')
Assert-Equal (Start-Countdown 'WORK' 30) 'SKIP' 'Pause, resume and skip'
Assert-Equal ($script:sounds -join ',') 'WARNING' 'Warn only once'
$script:keys = New-Queue @('q')
Assert-Equal (Start-Countdown 'SHORT BREAK' 60) 'QUIT' 'Quit during break'
$LockScreen = $false
$script:keys = New-Queue (@('') * 100)
Assert-Equal (Start-Countdown 'WORK' 1) 'DONE' 'Natural expiration'

Assert-Equal $script:sounds.Count 1 'No new warning without locking'
$LockScreen = $true

function Start-Countdown([string]$Phase, [int]$Seconds) {
    $script:phases += "$Phase $Seconds"
    return $script:outcomes.Dequeue()
}
$script:locks = @()
$script:phases = @()
$script:notices = @()
$script:states = New-Queue @($true,$true,$true,$true)
$script:outcomes = New-Queue @('SKIP','DONE','DONE','SKIP','DONE','DONE','SKIP','DONE','QUIT')
$LongBreakEvery = 2
$LogPath = [IO.Path]::GetTempFileName()
$script:LoggingEnabled = $true
try {
    Start-Pomodoro
    Assert-Equal $script:PomodoroCount 2 'Completed work'
    Assert-Equal $script:SkippedCount 2 'Skipped work'
    Assert-Equal ($script:locks -join ',') '3,5' 'Only completed work can request locking'
    Assert-Equal ($script:phases -join ',') 'WORK 1500,SHORT BREAK 300,WORK 1500,SHORT BREAK 300,WORK 1500,LONG BREAK 900,WORK 1500,SHORT BREAK 300,WORK 1500' 'Break cadence around skipped work'
    $rows = Import-Csv -LiteralPath $LogPath
    Assert-Equal (($rows | Where-Object Event -eq 'WORK_SKIP' | ForEach-Object { $_.Count }) -join ',') '0,2' 'CSV count for skips'
    Assert-Equal ($script:notices -join ',') 'SHORT BREAK,WORK,SHORT BREAK,WORK,LONG BREAK,WORK,SHORT BREAK,WORK' 'Notification order'
    Assert-Equal $rows[-1].Event 'SESSION_END' 'CSV closed'
} finally {
    Remove-Item -LiteralPath $LogPath
    $script:LoggingEnabled = $false
}

$LockScreen = $false
$script:locks = @()
$script:outcomes = New-Queue @('DONE','QUIT')
Start-Pomodoro
Assert-Equal $script:locks.Count 0 'No lock without opt-in'

Assert-Equal $script:PomodoroCount 1 'Fresh counters on restart'
$LogPath = Join-Path ([IO.Path]::GetTempPath()) "$([guid]::NewGuid())/missing.csv"
$script:LoggingEnabled = $true
Write-Log 'SESSION_START'
Assert-Equal $script:LoggingEnabled $false 'Invalid path disables logging without ending session'

function Start-Pomodoro { $script:starts++ }
$script:starts = 0
$held = [Threading.Mutex]::new($false, 'Local\Odinokov.Pomodoro')
try {
    Start-TimerInstance
    Assert-Equal $script:starts 0 'Duplicate blocked'
} finally { $held.Dispose() }
Start-TimerInstance
Start-TimerInstance
Assert-Equal $script:starts 2 'Mutex released on exit'
Write-Host "Passed $script:checks checks."
