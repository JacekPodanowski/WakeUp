# WakeUp

Android-only Flutter alarm: soft synthesized signals that ring at a time or after a delay and stop by themselves.
Product vision and current state: `Vision.md`. Design rules: the global `mobile-app-design` skill (Real Sites tool look).

## How it works

One path for every change: `Store._sync` saves `wakeup.json` (version 3) atomically, renders the WAV each armed
alarm needs into `files/render/` (name = hash of sound + rhythm), writes `schedule.json` (ring events, echoes
included) and calls `Native.reschedule`. Kotlin `Scheduler` sets ONE `AlarmManager.setAlarmClock` for the earliest
event; `AlarmReceiver` (also boot, update, time and zone change) starts `RingService`, which plays the WAV on the alarm
stream and stops when it ends. No plugins: one MethodChannel `wakeup`.

| Area | Files |
|---|---|
| Model (sounds, rhythms, alarms, ring events) | `lib/core/model.dart` |
| State, save, render, schedule | `lib/core/store.dart` |
| Synth (waves, swell, delay, reverb, WAV), runs in an isolate | `lib/core/synth.dart` |
| Channel to Android | `lib/core/native.dart`, `android/.../MainActivity.kt` |
| Polish time words | `lib/core/format.dart` |
| Jank log (`[frames]` in logcat, debug/profile) | `lib/core/frame_watch.dart` |
| Look: tokens, glow, motion; parts; charts and the day dial | `lib/ui/theme.dart`, `parts.dart`, `charts.dart` |
| Screens: home, alarm sheet, sound/rhythm library and editors | `lib/screens/` |
| Native ring path | `android/.../Scheduler.kt`, `AlarmReceiver.kt`, `RingService.kt`, `Player.kt` |
| Icon (vector, adaptive) | `res/drawable/ic_hourglass.xml`, `res/mipmap-anydpi-v26/ic_launcher.xml` |

## Rules

- Presets are the user's own, named: sounds and rhythms are separate, and an alarm picks one of each. No built-in
  sample presets. The last preset of a kind cannot be deleted.
- Nothing to tap when it rings. Never add a dismiss screen or vibration.
- Keep it light: no new plugins unless a feature cannot be built with the channel.

## Development (PowerShell)

```powershell
flutter analyze; flutter test
flutter build apk --profile --target-platform android-arm64
& "$env:LOCALAPPDATA\Android\sdk\platform-tools\adb.exe" install -r build\app\outputs\flutter-apk\app-profile.apk
```

Profile builds keep the `[frames]` log: `adb logcat -s flutter`. The end-to-end check: set a „Za 1 min” alarm, lock the
phone, it must play and `RingService` must stop by itself.
