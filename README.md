# Pomodoro Timer

[![License: MIT](https://img.shields.io/badge/license-MIT-green.svg)](LICENSE)
![Platform: Windows 10+](https://img.shields.io/badge/platform-Windows%2010%2B-blue.svg)
![PowerShell 5.1+](https://img.shields.io/badge/PowerShell-5.1%2B-5391FE.svg)

A console timer for Windows 10 or later with optional system tray controls. It runs with Windows PowerShell 5.1 and requires no installation or administrator privileges.

## Start

Keep `pomodoro.cmd` and `pomodoro.ps1` together. Double-click `pomodoro.cmd` to start a 25-minute focus session. The timer takes a 5-minute break after each session and a 15-minute break after every fourth completed session. Only one timer runs per Windows session.

**Automatic locking is now off by default.** To restore automatic locking, start the timer with `-LockScreen`. See the [changelog](CHANGELOG.md) for other changes.

Run any of these examples from PowerShell in the timer folder.

```powershell
# Start with the defaults
.\pomodoro.cmd

# Change the schedule and save events to a CSV file
.\pomodoro.cmd -WorkMinutes 50 -ShortBreakMinutes 10 -LongBreakMinutes 30 -LogPath ".\focus log.csv"

# Lock Windows after each completed focus session
.\pomodoro.cmd -LockScreen

# Run the script directly without the tray or timer sounds
.\pomodoro.ps1 -NoTray -NoSound
```

## Controls

Press a key with the console focused, or right-click the tray icon.

| Key | Action |
| --- | --- |
| **P** | Pause or resume the current phase. |
| **S** | Skip work to take a short break, or end a break early. |
| **Q** | Quit and show the session summary. |

The number in parentheses identifies the current attempt and its break. Only completed work contributes to total focus time and the long-break schedule.

With `-LockScreen`, the timer gives a 30-second warning before requesting a lock. Press **P** to pause or **S** to skip without locking. Breaks continue while Windows is locked. When a break ends, the next focus session waits for an active, unlocked desktop. If Windows cannot report the session state, press **P** or select **Resume** to continue.

## Options

| Parameter | Default | Description |
| --- | --- | --- |
| `-WorkMinutes` | 25 | Focus duration, 1–120 minutes. |
| `-ShortBreakMinutes` | 5 | Short break, 1–60 minutes. |
| `-LongBreakMinutes` | 15 | Long break, 1–60 minutes. |
| `-LongBreakEvery` | 4 | Completed sessions between long breaks, 2–20. |
| `-LogPath` | Disabled | Append events to a CSV file in an existing directory. |
| `-NoSound` | Off | Disable timer sounds. Windows controls notification sounds separately. |
| `-NoTray` | Off | Use console controls and messages only. |
| `-LockScreen` | Off | Request a lock after completed work. |
| `-NoLockScreen` | Optional | Retained for compatibility. Cannot be combined with `-LockScreen`. |

## Tests

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\tests\cli.ps1
```

The suite simulates session transitions and lock requests. It does not lock the workstation. On Windows, it also checks the tray menu and calls the session query.

## License

[MIT](LICENSE) (c) 2025
