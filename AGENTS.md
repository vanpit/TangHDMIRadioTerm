# Zasady rozwoju projektu dla modeli AI

Poniższe zasady obowiązują przy każdej modyfikacji tego projektu. Wynikają
z refaktoryzacji architektury renderera HDMI opisanej w
[docs/video-pipeline-refactoring.md](docs/video-pipeline-refactoring.md).

## Architektura

- **Zachowaj rozdzielenie modułów**: layout engine (`video_layout.v`),
  renderery (`text_renderer.v`, `box_renderer.v`, `logo_renderer.v`), timing
  (`video_timing.v`), kompozycja (`video.v`) i koder TMDS (`tmds.v`) pozostają
  osobnymi modułami o wąskich interfejsach. Nie przenoś logiki renderowania
  z powrotem do `video.v`.
- **Geometria wyłącznie przez layout engine**: wszystkie współrzędne, rozmiary
  i skale elementów interfejsu są liczone w `video_layout.v` poza ścieżką
  pikselową i **zatwierdzane tylko podczas vertical blanking (lub resetu)**.
  Nowe elementy interfejsu dodawaj według tego samego wzorca; renderery mogą
  porównywać pozycję wyłącznie z zarejestrowanymi wyjściami layout engine.
- **Preferuj modyfikacje lokalne**: rozszerzaj pojedyncze moduły lub dodawaj
  nowe renderery zamiast przebudowywać całą architekturę.

## Ścieżki czasowe (timing)

- **Unikaj rozbudowanych ścieżek kombinacyjnych** w domenie zegara piksela
  (74.25 MHz). Mnożenia, dzielenia i długie łańcuchy porównań nie mogą trafić
  do logiki per-piksel; należą do layout engine lub do obliczeń per-linia
  (rejestrowanych przy `line_start`).
- **Preferuj liczniki i obliczenia rejestrowane**: pozycję w obrębie regionu
  śledź licznikami startującymi na zarejestrowanej krawędzi regionu
  (wzorzec z `text_renderer.v`), nie arytmetyką od współrzędnej `x`.
- **Nie przesyłaj szerokich magistral przez pipeline**: z magistral typu
  `callsign[127:0]` pobieraj wąskie wartości (np. 8-bitowy znak) jednym
  wczesnym etapem; przez linie opóźnień prowadź tylko wąskie sygnały.
- **Koder TMDS pozostaje dwustopniowy** (q_m/popcount → decyzja dysparycji).
  Wszystkie trzy kanały muszą mieć identyczne opóźnienie.

## Synchronizacja obrazu

- Wyjścia `hsync`, `vsync`, `active` i `rgb` muszą pozostać wyrównane co do
  cyklu. Każda nowa gałąź renderowania musi być dopięta do wspólnego
  `PIPELINE_DELAY` w `video.v` (domyślnie i minimalnie 11); przy zmianie
  głębokości którejś gałęzi zaktualizuj jej linię opóźnień, nie constraint.
- `video_sim.v` weryfikuje wyrównanie potoku co do cyklu — po zmianie opóźnień
  zaktualizuj oczekiwania testów świadomie, nigdy „na ślepo".

## Constraints i weryfikacja

- **Constraint zegara piksela to 74.25 MHz i nie wolno go zmieniać** w celu
  „naprawienia" timingu. Ukrywanie naruszeń timingowych przez osłabianie
  constraints jest niedopuszczalne — problem należy rozwiązać architektonicznie
  (rejestry, liczniki, podział ścieżki).
- **Po każdej zmianie logiki sprzętowej obowiązkowo**:
  1. uruchom wszystkie symulacje: `.\simulate.ps1` (komplet PASS),
  2. zweryfikuj timing końcowy po routingu: `.\build.ps1` i raport
     `Max frequency for clock 'blue.clk'` (PASS przy 74.25 MHz),
  3. przy zmianach w ścieżce pikselowej sprawdź kilka seedów nextpnr
     (`--seed N`) — pojedynczy przechodzący seed nie dowodzi domknięcia
     timingu; oceniaj wynik najgorszego seeda.
- Raportuj wyniki uczciwie: estymata po placemencie to nie wynik końcowy;
  liczy się raport po routingu.

## Programowanie flash Tang Nano 20K

- Do trwałego zapisu używaj Gowin Programmer CLI (`programmer_cli.exe`),
  a nie `program-sram.ps1` ani operacji SRAM. `build\radio_callsign.fs`
  musi pochodzić z aktualnego, poprawnego builda.
- Najpierw przeskanuj kable i użyj lokalizacji USB zgłoszonej dla płytki;
  nie zakładaj, że numer lokalizacji jest stały:

  ```powershell
  $ProgrammerCli = 'C:\path\to\programmer_cli.exe'
  & $ProgrammerCli --scan-cables F
  ```

- Znana lokalizacja bieżącego środowiska testowego: `168225`.
  Po każdym skanie traktuj ją jako bieżącą wartość dozwoloną do użycia,
  ale nadal sprawdzaj aktualną lokalizację i identyfikuj płytkę przed zapisem:

- Dla kabla `USB Debugger A` użyj `--cable-index 4`. Przed zapisem potwierdź
  układ i ID przez skan urządzeń, podstawiając lokalizację z poprzedniego
  polecenia:

  ```powershell
  $UsbLocation = 168225
  & $ProgrammerCli --scan --cable-index 4 --location $UsbLocation
  ```

  Oczekiwany układ to `GW2AR-18C` (ID `0x0000081B`).
- Trwałe programowanie z kasowaniem i weryfikacją wykonuje operacja 9
  (`exFlash Erase,Program,Verify`):

  ```powershell
  & $ProgrammerCli --cable-index 4 --location $UsbLocation `
    --device GW2AR-18C --operation_index 9 `
    --fsFile 'build\radio_callsign.fs'
  ```

- Kontynuuj tylko po kodzie wyjścia 0 i komunikacie `SPI program and verify
  success!`. Operacja SRAM (`--write-sram` lub indeks 2) nie zapisuje flash
  i jej wynik nie przetrwa wyłączenia zasilania.
