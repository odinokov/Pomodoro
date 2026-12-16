# Changelog

## 2026-12-16

### Changes to default behavior

- **Automatic locking is now off.** Use `-LockScreen` to request a lock when work finishes. Existing `-NoLockScreen` commands still work. The two switches are mutually exclusive.
- Skipping work starts a short break. It never locks Windows, adds focus time or advances the long-break schedule. The summary reports completed and skipped sessions separately.
- After a break, the timer waits for an active, unlocked desktop. If session detection is unavailable, press **P** or select **Resume** to start work.

### Fixes and improvements

- Warn 30 seconds before an automatic lock. Report a failed lock request without stopping the timer.
- Prevent duplicate timers in the same Windows session.
- Forward arguments and exit codes through `pomodoro.cmd`.
- Display total minutes through `120:00` in the console, title and tooltip. Preserve fractional seconds across pauses and use a monotonic clock.
- Keep the paused phase visible, switch the tray action between Pause and Resume and restore the previous console title on exit.
- Use asynchronous Windows sounds in place of blocking tone sequences.
- Treat CSV paths literally and warn once if logging fails. The CSV Count column now tracks completed work only. Skips emit a single WORK_SKIP or BREAK_SKIP event. Lock requests emit LOCK_REQUESTED or LOCK_FAILED instead of assuming the screen locked.

### Tests

- Added a dependency-free PowerShell regression suite for timer controls, session transitions, locking decisions, CSV output and duplicate launches.
