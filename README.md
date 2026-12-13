<p align="center"><img src="https://raw.githubusercontent.com/JacekPodanowski/Public_Assets/main/github/social/wakeup_05.png" alt="WakeUp" width="640"></p>

# WakeUp

A lucid dreaming signal tool for Android: a gentle alarm that wakes you at night without moving. A few quiet,
synthesized tones swell and fade, then it switches itself off, so you can start meditating at once.

**Site and download:** https://wakeup.realsites.pl

**Install:** download the APK from the [site](https://wakeup.realsites.pl) or the
[latest release](https://github.com/JacekPodanowski/WakeUp/releases/latest), allow "install unknown apps", open it.
Build from source: `flutter pub get`, `flutter run --release`. MIT licence.

*Opis po polsku poniżej.*

Łagodny budzik na Androida do budzenia się w nocy bez ruszania się: kilka cichych, syntezowanych sygnałów, które
narastają i gasną, a potem budzik sam się wyłącza. Nic nie trzeba klikać, więc można od razu medytować.

## Jak się używa

**Ekran główny to tarcza doby** (północ na górze):
- Ikona słońca lub księżyca pokazuje, gdzie jesteś teraz. Każdy budzik to punkt: biały jest włączony, szary
  wyłączony. Świecąca linia prowadzi od teraz do najbliższego budzika, a w środku jest „Włączy się za 3 godz. 25 min”.
- **Stuknij w tarczę**, a w środku pojawią się szczegóły tego miejsca: budzik (godzina, dźwięk, rytm; stuknij, żeby
  go zmienić) albo sama godzina i za ile wypada.
- **Przytrzymaj tarczę i obróć:** to minutnik. Liczy się tylko obrót (pełne koło to 24 h, kroki po 5 min, każdy krok
  lekko pyka). Strzałka pokazuje, kiedy zadzwoni. Po puszczeniu dodaje się jednorazowy budzik z domyślnym dźwiękiem
  i rytmem.

**Lista budzików** pod tarczą, w kolejności dzwonienia. Stuknięcie otwiera edycję, przełącznik włącza i wyłącza.
Przytrzymanie zaznacza budziki do usunięcia (kosz u góry), a przesunięcie w lewo usuwa jeden.

**Nowy budzik:** „O godzinie” (z dniami tygodnia albo jednorazowo) albo „Za” (20 min … 8 h). Dźwięk i rytm wybierasz
osobno z własnych presetów. Wybrany od razu gra.

**Biblioteka** (ikona fali u góry) ma dwie zakładki:
- **Dźwięki**, czyli brzmienie jednego sygnału: fala (sinus, trójkąt, dzwon, plama), wysokość, długość, narastanie,
  głośność, reverb i delay. Edytor gra dźwięk w pętli i rysuje falę na żywo, więc każdą zmianę od razu słychać.
- **Rytmy**: ile sygnałów i jak głośny jest każdy (wykres, który przeciągasz palcem), odstęp, echo (powtórka po
  15 / 30 min, tak samo głośno lub ciszej).
- ★ oznacza domyślny dźwięk i rytm dla nowych budzików. Na start jest 5 gotowych dźwięków: Świt, Mgła, Dzwon
  w oddali, Kryształ i Ciepło.

Jeśli głośność budzika w telefonie jest wyciszona albo brak zgody na dokładne budziki, na ekranie głównym pojawia się
ostrzeżenie z przyciskiem naprawy.

## Jak to działa w środku

- **Dźwięk liczy sama aplikacja**, bez plików audio: syntezator w Dart (48 kHz, reverb na 8 liniach opóźniających,
  miękki delay, dithering). Wynik zapisuje do WAV w osobnym wątku, więc interfejs nie zwalnia.
- **Każda zmiana idzie jedną drogą:** zapis `wakeup.json`, wyrenderowanie dźwięków włączonych budzików, zapis
  `schedule.json` i jedno systemowe `AlarmManager.setAlarmClock` na najbliższy dzwonek (echa też są dzwonkami).
- **Gdy przychodzi czas,** Android budzi aplikację nawet przy wyłączonym ekranie i po restarcie telefonu. Usługa
  odtwarza WAV na strumieniu budzika i kończy się sama po ostatnim sygnale. W powiadomieniu jest „Zatrzymaj”.
- Każde odtwarzanie wchodzi i schodzi płynnie (fade), więc nic nie trzaska przy starcie, zatrzymaniu ani zmianie
  w edytorze.

Architektura, polecenia budowania i testowania na telefonie: [CLAUDE.md](CLAUDE.md). Pomysł: [Vision.md](Vision.md).
