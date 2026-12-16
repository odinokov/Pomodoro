#Requires -Version 5.1
<#
.SYNOPSIS
  Pomodoro timer for Windows. Press P to pause or resume, S to skip, Q to quit.
.DESCRIPTION
  Only completed work sessions count toward long breaks and focus time.
  Skipping work starts a short break. Breaks run even while Windows is locked.
.PARAMETER WorkMinutes
  Focus duration (default 25).
.PARAMETER ShortBreakMinutes
  Short break duration (default 5).
.PARAMETER LongBreakMinutes
  Long break duration (default 15).
.PARAMETER LongBreakEvery
  Completed sessions per long break (default 4).
.PARAMETER LogPath
  Optional CSV event log.
.PARAMETER NoSound
  Disable timer sounds.
.PARAMETER NoTray
  Use only the console.
.PARAMETER LockScreen
  Request a workstation lock when work expires. The timer warns 30 seconds before expiry.
.PARAMETER NoLockScreen
  Compatibility switch. Locking is already off by default.
.EXAMPLE
  .\pomodoro.ps1 -WorkMinutes 50 -ShortBreakMinutes 10 -LockScreen
#>
[CmdletBinding(DefaultParameterSetName = 'Default')]
param(
    [ValidateRange(1, 120)][int]$WorkMinutes       = 25,
    [ValidateRange(1, 60)][int]$ShortBreakMinutes = 5,
    [ValidateRange(1, 60)][int]$LongBreakMinutes  = 15,
    [ValidateRange(2, 20)][int]$LongBreakEvery    = 4,
    [string]$LogPath,
    [switch]$NoSound,
    [switch]$NoTray,
    [Parameter(ParameterSetName = 'Lock')][switch]$LockScreen,
    [Parameter(ParameterSetName = 'Default')][switch]$NoLockScreen
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$script:PomodoroCount = 0
$script:SkippedCount = 0
$script:TrayIcon = $null
$script:TrayAction = $null
$script:LoggingEnabled = -not [string]::IsNullOrWhiteSpace($LogPath)

function Write-Log([string]$Event, [string]$Phase = '', [string]$Detail = '') {
    if (-not $script:LoggingEnabled) { return }
    try {
        [pscustomobject]@{
            Timestamp = (Get-Date).ToString('s')
            Event     = $Event
            Phase     = $Phase
            Count     = $script:PomodoroCount
            Detail    = $Detail
        } | Export-Csv -LiteralPath $LogPath -NoTypeInformation -Append -Encoding UTF8
    } catch {
        $script:LoggingEnabled = $false
        Write-Warning "Logging disabled. Cannot write '$LogPath'. $_"
    }
}

function Format-Countdown([int]$Seconds) {
    # TimeSpan's mm component wraps at 60 minutes.
    '{0:00}:{1:00}' -f [Math]::Floor($Seconds / 60), ($Seconds % 60)
}

function Format-Duration([long]$Seconds) {
    '{0}h {1:00}m' -f [Math]::Floor($Seconds / 3600), [Math]::Floor(($Seconds % 3600) / 60)
}

# ----- Windows integration --------------------------------------------
function Initialize-Desktop {
    if ('Pomodoro.Desktop' -as [type]) { return }
    Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;

namespace Pomodoro {
    public static class Desktop {
        [DllImport("user32.dll")]
        public static extern bool LockWorkStation();

        [DllImport("wtsapi32.dll", ExactSpelling = true)]
        private static extern bool WTSQuerySessionInformationW(IntPtr server,
            int session, int infoClass, out IntPtr buffer, out int bytes);

        [DllImport("wtsapi32.dll")]
        private static extern void WTSFreeMemory(IntPtr buffer);

        // WTSINFOEXW begins with Level, then an 8-byte-aligned level 1 union.
        // Read only its SessionState and SessionFlags fields.
        public static bool? IsUnlocked() {
            const int CurrentSession = -1, SessionInfoEx = 25;
            const int Active = 0, Unlocked = 1;
            IntPtr data;
            int bytes;
            if (!WTSQuerySessionInformationW(IntPtr.Zero, CurrentSession,
                    SessionInfoEx, out data, out bytes)) return null;
            try {
                if (bytes < 20 || Marshal.ReadInt32(data) != 1) return null;
                int state = Marshal.ReadInt32(data, 12);
                int flags = Marshal.ReadInt32(data, 16);
                if (flags != 0 && flags != Unlocked) return null;
                return state == Active && flags == Unlocked;
            } finally {
                WTSFreeMemory(data);
            }
        }
    }
}
'@
}

function Get-DesktopReady {
    try { return [Pomodoro.Desktop]::IsUnlocked() } catch { return $null }
}

function Request-ScreenLock {
    try {
        if ([Pomodoro.Desktop]::LockWorkStation()) {
            # Windows starts the operation asynchronously.
            Write-Log 'LOCK_REQUESTED' 'WORK'
            return
        }
    } catch { }
    Write-Log 'LOCK_FAILED' 'WORK'
    Write-Warning 'Could not request a workstation lock. The break will continue.'
}

function Send-Sound([string]$Phase) {
    if ($NoSound) { return }
    try {
        # SystemSound.Play returns immediately.
        if ($Phase -eq 'WORK') { [System.Media.SystemSounds]::Asterisk.Play() }
        else { [System.Media.SystemSounds]::Exclamation.Play() }
    } catch { }
}

function Show-Notification([string]$Title, [string]$Body) {
    if ($script:TrayIcon) {
        try {
            $script:TrayIcon.ShowBalloonTip(5000, $Title, $Body, 'Info')
            return
        } catch { }
    }
    Write-Host "  [$Title] $Body" -ForegroundColor Yellow
}

function Initialize-Tray {
    if ($NoTray) { return }
    try {
        Add-Type -AssemblyName System.Windows.Forms
        Add-Type -AssemblyName System.Drawing
        $script:TrayIcon = New-Object System.Windows.Forms.NotifyIcon
        $script:TrayIcon.Text = 'Pomodoro'
        $script:TrayIcon.Icon = [System.Drawing.SystemIcons]::Application
        $menu = New-Object System.Windows.Forms.ContextMenuStrip
        $script:TrayIcon.ContextMenuStrip = $menu
        $menu.Items.Add('Pause').Add_Click({ $script:TrayAction = 'p' })
        $menu.Items.Add('Skip').Add_Click({ $script:TrayAction = 's' })
        [void]$menu.Items.Add((New-Object System.Windows.Forms.ToolStripSeparator))
        $menu.Items.Add('Quit').Add_Click({ $script:TrayAction = 'q' })
        $script:TrayIcon.Visible = $true
    } catch {
        Remove-Tray
        Write-Warning "Tray unavailable. Use P, S and Q in the console. $_"
    }
}

function Remove-Tray {
    if ($script:TrayIcon) {
        $menu = $script:TrayIcon.ContextMenuStrip
        $script:TrayIcon.Visible = $false
        $script:TrayIcon.Dispose()
        if ($menu) { $menu.Dispose() }
        $script:TrayIcon = $null
    }
}

function Set-Status([string]$Status, [string]$Action, [bool]$CanSkip) {
    if ($script:TrayIcon) {
        $menu = $script:TrayIcon.ContextMenuStrip
        $menu.Items[0].Enabled = $Action -ne ''
        $menu.Items[0].Text = if ($Action) { $Action } else { 'Resume' }
        $menu.Items[1].Enabled = $CanSkip
        $tip = "Pomodoro - $Status"
        $script:TrayIcon.Text = $tip.Substring(0, [Math]::Min(63, $tip.Length))
    }
    try { $Host.UI.RawUI.WindowTitle = "Pomodoro | $Status" } catch { }
}

function Read-Action {
    if ($script:TrayIcon) {
        [System.Windows.Forms.Application]::DoEvents()
        if ($script:TrayAction) {
            $key = $script:TrayAction
            $script:TrayAction = $null
            return $key
        }
    }
    try {
        if ([Console]::KeyAvailable) { return [Console]::ReadKey($true).KeyChar.ToString() }
    } catch { }
}

# ----- countdown engine ------------------------------------------------
function Start-Countdown([string]$Phase, [int]$Seconds) {
    $clock = [Diagnostics.Stopwatch]::StartNew()
    $warned = $false
    $lastStatus = ''
    $number = $script:PomodoroCount + $script:SkippedCount
    if ($Phase -eq 'WORK') { $number++ }
    while ($true) {
        $key = Read-Action
        if ($key -eq 'q') { Write-Host ''; return 'QUIT' }
        if ($key -eq 's') { Write-Host ''; return 'SKIP' }
        $remain = [Math]::Max(0, $Seconds - [int][Math]::Floor($clock.Elapsed.TotalSeconds))
        if ($key -eq 'p' -and $remain -gt 0) {
            if ($clock.IsRunning) {
                $clock.Stop()
                Write-Log 'PAUSE' $Phase
            } else {
                $clock.Start()
                Write-Log 'RESUME' $Phase
            }
        }

        $label = if ($clock.IsRunning) { $Phase } else { "PAUSED $Phase" }
        $action = if ($clock.IsRunning) { 'Pause' } else { 'Resume' }
        $time = Format-Countdown $remain
        $status = "$label $time (#$number)"
        if ($status -ne $lastStatus) {
            $percent = [int][Math]::Floor(100 * ($Seconds - $remain) / $Seconds)
            $filled = [int][Math]::Floor($percent / 4)
            $bar = '[' + ('#' * $filled) + ('-' * (25 - $filled)) + ']'
            $line = "  $status  $bar  $percent%"
            Write-Host ("`r" + $line.PadRight(72)) -NoNewline
            Set-Status $status $action $true
            $lastStatus = $status
        }
        if ($remain -eq 0) { Write-Host ''; return 'DONE' }
        if ($LockScreen -and $Phase -eq 'WORK' -and $clock.IsRunning -and
            -not $warned -and $remain -le 30) {
            $warned = $true
            Write-Host ''
            $message = "Windows will lock in $time. P pauses, S skips without locking."
            Write-Host "  $message" -ForegroundColor Yellow
            if ($script:TrayIcon) { Show-Notification 'Lock warning' $message }
            Send-Sound 'WARNING'
            $lastStatus = ''
        }
        Start-Sleep -Milliseconds 100
    }
}

function Wait-ForDesktop {
    $lastMessage = ''
    while ($true) {
        $ready = Get-DesktopReady
        if ($ready) { return $true }
        $manual = $null -eq $ready
        $action = if ($manual) { 'Resume' } else { '' }
        $message = if ($manual) { 'Cannot check Windows session. Press P to start work.' }
                   else { 'Waiting for Windows unlock' }
        if ($message -ne $lastMessage) {
            Set-Status $message $action $false
            Write-Host "  $message" -ForegroundColor Yellow
            Write-Log 'WAIT_FOR_DESKTOP' 'WORK' $message
            $lastMessage = $message
        }
        $key = Read-Action
        if ($key -eq 'q') { return $false }
        if ($manual -and $key -eq 'p') { return $true }
        Start-Sleep -Milliseconds 250
    }
}

function Start-Pomodoro {
    $script:PomodoroCount = 0
    $script:SkippedCount = 0
    $session = [Diagnostics.Stopwatch]::StartNew()
    $originalTitle = $null
    try { $originalTitle = $Host.UI.RawUI.WindowTitle } catch { }
    try {
        Initialize-Tray
        Write-Host "  Pomodoro | Work $WorkMinutes min | Short $ShortBreakMinutes min | Long $LongBreakMinutes min every $LongBreakEvery completed"
        Write-Host '  [P] Pause/resume   [S] Skip   [Q] Quit'
        if ($script:TrayIcon) { Write-Host '  Right-click the tray icon for controls.' }
        if ($LockScreen) { Write-Host '  Auto-lock ON after completed work.' -ForegroundColor Yellow }
        else { Write-Host '  Auto-lock OFF' }
        Write-Log 'SESSION_START'

        while ($true) {
            Write-Log 'PHASE_START' 'WORK'
            Send-Sound 'WORK'
            $result = Start-Countdown 'WORK' ($WorkMinutes * 60)
            if ($result -eq 'QUIT') { break }

            $completed = $result -eq 'DONE'
            if ($completed) {
                $script:PomodoroCount++
                $notice = "Completed $($script:PomodoroCount). Focus time $(Format-Duration ($script:PomodoroCount * $WorkMinutes * 60))."
            } else {
                $script:SkippedCount++
                $notice = 'Work skipped. Taking a short break.'
            }
            Write-Log "WORK_$result" 'WORK' "count=$($script:PomodoroCount)"

            if ($completed -and ($script:PomodoroCount % $LongBreakEvery) -eq 0) {
                $breakName = 'LONG BREAK'
                $breakSec = $LongBreakMinutes * 60
            } else {
                $breakName = 'SHORT BREAK'
                $breakSec = $ShortBreakMinutes * 60
            }
            Show-Notification $breakName $notice
            if ($completed -and $LockScreen) { Request-ScreenLock }

            Write-Log 'PHASE_START' $breakName
            Send-Sound $breakName
            $result = Start-Countdown $breakName $breakSec
            if ($result -eq 'QUIT') { break }
            Write-Log "BREAK_$result" $breakName
            if (-not (Wait-ForDesktop)) { break }
            Show-Notification 'WORK' "Break over. Starting a $WorkMinutes-minute focus session."
        }
    } finally {
        Write-Log 'SESSION_END' '' "skipped=$($script:SkippedCount)"
        Remove-Tray
        if ($null -ne $originalTitle) {
            try { $Host.UI.RawUI.WindowTitle = $originalTitle } catch { }
        }
        $elapsed = Format-Duration ([Math]::Floor($session.Elapsed.TotalSeconds))
        $focus = Format-Duration ($script:PomodoroCount * $WorkMinutes * 60)
        Write-Host "`n  Completed: $($script:PomodoroCount) | Skipped: $($script:SkippedCount) | Focus: $focus | Session: $elapsed"
        if ($script:LoggingEnabled) { Write-Host "  Log: $LogPath" }
    }
}

function Start-TimerInstance {
    # Keep the handle open for the session. No thread ownership or abandoned mutex.
    $created = $false
    $mutex = [Threading.Mutex]::new($false, 'Local\Odinokov.Pomodoro', [ref]$created)
    try {
        if (-not $created) {
            Write-Warning 'Pomodoro is already running in this Windows session.'
            return
        }
        try { Initialize-Desktop } catch {
            if ($LockScreen) { throw "Cannot enable -LockScreen. $_" }
            Write-Warning 'Windows session detection unavailable. Press P after each break.'
        }
        Start-Pomodoro
    } finally {
        $mutex.Dispose()
    }
}

# Dot-sourcing loads the functions for tests without launching a timer.
if ($MyInvocation.InvocationName -ne '.') {
    Start-TimerInstance
}
