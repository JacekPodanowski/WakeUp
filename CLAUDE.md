# WakeUp

Android-only Flutter alarm: soft synthesized signals that ring at a time or after a delay and stop by themselves.
How it is used: `README.md`. Vision: `Vision.md`. Design rules: the global `mobile-app-design` skill (Real Sites tool look).

## How it works

One path for every change: `Store._sync` saves `wakeup.json` (version 6) atomically, renders the WAV each armed
alarm needs into `files/render/` (name = hash of `synth.engine` + sound + rhythm), writes `schedule.json` (ring events, echoes
included) and calls `Native.reschedule`. Kotlin `Scheduler` sets ONE `AlarmManager.setAlarmClock` for the earliest
event; `AlarmReceiver` (also boot, update, time and zone change) starts `RingService`, which plays the WAV on the alarm
stream and stops when it ends. No plugins: one MethodChannel `wakeup`. `Native.playing` is any playback,
`Native.ringing` only a real alarm (the home screen shows a stop button for that, never for a preview).

| Area | Files |
|---|---|
| Model (sounds, rhythms, alarms, ring events) | `lib/core/model.dart` |
| State, save, render, schedule | `lib/core/store.dart` |
| Synth (waves or a sample, swell, delay, reverb and equalizer each on/off, trim, WAV, spectrum), runs in an isolate | `lib/core/synth.dart` |
| Channel to Android | `lib/core/native.dart`, `android/.../MainActivity.kt` |
| Own samples: system file picker, any audio (flac, mp3…) to a mono WAV, up to 5 min | `android/.../Decoder.kt`, `Store.importSample` |
| Polish time words | `lib/core/format.dart` |
| Jank log (`[frames]` in logcat, debug/profile) | `lib/core/frame_watch.dart` |
| Look: tokens, glow, motion; parts; charts and the day dial | `lib/ui/theme.dart`, `parts.dart`, `charts.dart` |
| Screens: home, alarm sheet, sound/rhythm library and editors | `lib/screens/` |
| Native ring path | `android/.../Scheduler.kt`, `AlarmReceiver.kt`, `RingService.kt`, `Player.kt` |
| Random day signals (`RandomSignals`, `randomTimes`: seeded by date, 14 days ahead in `schedule.json`), guide, logo | `model.dart`, `screens/random_sheet.dart`, `guide_screen.dart`, `ui/logo.dart` |
| Default track "Kojące tło": `Store.fetchSoothing` downloads `soothing-3.opus` from the fixed GitHub Release `sounds` on first launch (INTERNET permission), `Native.decodeFile` makes a WAV, `soothingSound` (model.dart) becomes the first sound; offline = the synth signal stays, retried at the next launch | `store.dart`, `model.dart`, `MainActivity.kt` |
| Icon (vector, adaptive) | `res/drawable/ic_hourglass.xml`, `res/mipmap-anydpi-v26/ic_launcher.xml` |

## Rules

- Presets are named: sounds and rhythms are separate, and an alarm picks one of each. The **first** of each list is
  the default (★ moves it to the front); there is no separate default field. The last preset of a kind stays.
- Ready sounds and rhythms live in `presetSounds` / `presetPatterns` (model.dart); an older file gets them added once on load.
- Changing how the synth sounds for the same settings: bump `synth.engine`, so cached renders are made again.
- No clicks: the synth test asserts every preset is smooth (second difference of samples), starts and ends in silence;
  `Player` fades every start, stop and swap. Keep both when touching audio.
- The dial: a tap shows a spot's details, only hold-and-turn sets a timer (the turn counts, not where the finger lands).
- Random signals: native cannot draw new times, so `_sync` writes `randomDays` (14) ahead; opening the app (or a new day while it is open) tops them up.
- A ringing alarm (night, timer, random) opens `RingActivity` over the lock screen (full-screen intent of the service
  notification): black, a dim hourglass, "Dotknij, aby wyciszyć"; a tap anywhere silences, it closes when the ring ends.
  Nothing else on it, never bright, never vibration. MIUI (Xiaomi, Redmi, POCO) blocks it until its own "Show on lock
  screen" and "pop-up windows in the background" permissions are on: `LockScreen.kt` reads both, the home screen shows
  "Pokaż budzik na zablokowanym ekranie" until they are, and its tap opens MIUI's permission page.
- Keep it light: no new plugins unless a feature cannot be built with the channel.

## Development (PowerShell)

```powershell
flutter analyze; flutter test
flutter build apk --profile --target-platform android-arm64
& "$env:LOCALAPPDATA\Android\sdk\platform-tools\adb.exe" install -r build\app\outputs\flutter-apk\app-profile.apk
```

The phone is on USB: test on it directly (`adb exec-out screencap -p` into the scratchpad, `adb shell input …` for
taps and `input motionevent DOWN/MOVE/UP` for a circular drag). A black screenshot usually means a locked phone
(`dumpsys window | grep isKeyguardShowing`); keep it awake with `adb shell svc power stayon true` while charging.
Profile builds keep the `[frames]` log: `adb logcat -s flutter`. The end-to-end check: set a „Za 1 min” alarm, lock the
phone, it must play and `RingService` must stop by itself.
