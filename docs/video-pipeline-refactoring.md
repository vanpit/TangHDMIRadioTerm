# Refaktoryzacja potoku renderera HDMI

Dokument opisuje refaktoryzację architektury renderera HDMI 720p (`video.v`
i moduły pochodne) wykonaną pod kątem domknięcia timingu (timing closure)
oraz dalszej rozbudowy interfejsu.

## 1. Problemy pierwotnej architektury

Pierwotny `video.v` był monolitem (~870 linii) o następujących problemach:

- **Geometria liczona kombinacyjnie co piksel** — szerokość ramki
  (`callsign_length * 96 + 32`), centrowanie (`(h_active - box_width) >> 1`),
  pozycje logo, tekstu i częstotliwości oraz wybór skali fontu były
  przeliczane w każdej ścieżce pikselowej od wejść modułu, a wyniki
  porównywane z `x`/`y` 12-bitowymi komparatorami w wielu regionach naraz.
- **Dzielenie i modulo przez 6** przy wyznaczaniu indeksu znaku i kolumny
  glifu (`units / 6`, `units % 6`), osobno dla znaku wywoławczego
  i częstotliwości, w obu skalach fontu.
- **Pełne magistrale 128-bitowe w potoku** — `callsign`, `callsign_colors`
  i `frequency` były kopiowane przez trzy stopnie potoku
  (`callsign_stage0..2` itd.), co kosztowało ~1150 przerzutników wyłącznie
  na opóźnianie danych.
- **Ręcznie rozwijany potok** — ~60 indywidualnie nazwanych rejestrów stage
  (`hsync_stage..hsync_stage10`, `border_stage..border_stage10`, ...) bez
  parametryzacji opóźnienia; każda zmiana głębokości wymagała edycji
  kilkudziesięciu linii.
- **Kruche domknięcie timingu** — projekt przechodził P&R tylko dla seeda 1
  używanego w `build.ps1` (patrz §4).

## 2. Analiza rzeczywistych ścieżek krytycznych

Finalne raporty nextpnr (po routingu, constraint 74.25 MHz, okres 13.468 ns)
dla stanu wyjściowego:

| Seed | Fmax `blue.clk` | Wynik | WNS |
|------|-----------------|-------|------------|
| 1 | 78.05 MHz | PASS | +0.66 ns |
| 2 | 70.36 MHz | **FAIL** | **−0.75 ns** |
| 3 | 72.82 MHz | **FAIL** | **−0.26 ns** |

Kluczowe ustalenie: **ścieżka krytyczna we wszystkich seedach nie leżała
w `video.v`**, lecz biegła od rejestru `picture.rgb` przez w pełni
kombinacyjny koder TMDS (`tmds.v`): zliczenie jedynek (popcount), kaskada
XOR/XNOR słowa `q_m`, a następnie decyzja dysparycji z łańcuchami ALU —
łącznie 12.8–14.2 ns w jednym cyklu. Refaktoryzacja samego `video.v` nie
mogła naprawić timingu; konieczne było podzielenie kodera TMDS.

Ścieżki wewnątrz `video.v` (geometria per-piksel, dzielenia) nie były jeszcze
krytyczne, ale zjadały margines i skalowały się źle z każdym kolejnym
elementem interfejsu.

(Uwaga metodologiczna: nextpnr wypisuje dwa raporty — estymatę po placemencie
i wynik końcowy po routingu; wszystkie wartości w tym dokumencie pochodzą
z raportów końcowych. nextpnr nie raportuje TNS wprost; stan naruszeń
odczytano z histogramów slacku.)

## 3. Wykonane zmiany

### 3.1 Dwustopniowy koder TMDS (`tmds.v`)

Stopień 1 rejestruje słowo `q_m` (9 bitów), jego dysparycję oraz opóźnione
`active`/`control`; stopień 2 podejmuje decyzję dysparycji i utrzymuje
`balance`. Wszystkie trzy kanały są opóźnione identycznie, więc strumień DVI
jest jedynie przesunięty o jeden takt zegara piksela — obraz pozostaje
niezmieniony.

### 3.2 Layout engine (`video_layout.v`)

Cała geometria interfejsu (pozycja/rozmiar logo, ramka, tekst, częstotliwość,
skala fontu) jest liczona w dwustopniowym rejestrowanym potoku **poza ścieżką
pikselową** i zatwierdzana do rejestrów wyjściowych **wyłącznie podczas
vertical blanking lub resetu**. Renderery porównują pozycję tylko ze
stabilnymi rejestrami; jedna ramka nigdy nie miesza dwóch layoutów.

### 3.3 Liczniki zamiast dzielenia (`text_renderer.v`)

Indeks znaku, kolumna glifu i faza piksela są śledzone licznikami
startującymi na zarejestrowanej lewej krawędzi obszaru tekstu (wyświetlanie
jest monotoniczne w `x`). Dekodowanie wiersza glifu odbywa się raz na linię
(przy `line_start`). W ścieżce per-piksel nie ma żadnego dzielenia, modulo
ani mnożenia.

### 3.4 Wąskie magistrale w potoku

Z magistral 128-bitowych pobierany jest jednym wczesnym etapem wyłącznie
zaadresowany 8-bitowy znak i 8-bitowy kolor (mux 16:1); przez linie opóźnień
płyną tylko wąskie sygnały. Pełne magistrale nie są już kopiowane przez
stopnie potoku. 24-bitowy potok `frequency_color` pozostał — testy wymagają
jego dokładnego, co-cyklowego wyrównania z pikselami.

### 3.5 Podział na moduły

```
video.v (kompozycja + linie opóźnień + mux priorytetów, parametr PIPELINE_DELAY)
├── video_timing.v    liczniki x/y, dekodowanie sync, strobes (line_start/end, vblank)
├── video_layout.v    layout engine; commit geometrii podczas vblank/resetu
├── text_renderer.v   (×3) znak wywoławczy, częstotliwość i alert; liczniki,
│                     mux 16:1, parametry skali i zestawu glifów
├── spectrum_text_renderer.v (×1) skala widma, nazwy filtrów i ich wartości;
│                     jeden zestaw liczników i współdzielony dekoder glifów
├── box_renderer.v    zaokrąglona ramka; dekodowanie per-linia + liczniki lustrzane
└── logo_renderer.v   dekoder RLE + podwójny bufor linii + paleta (mechanizm bez zmian)

top.v → tmds.v (×3)   dwustopniowy koder TMDS
```

`spectrum_text_renderer.v` wybiera aktywny obszar z zarejestrowanych granic
layoutu i pobiera tylko 8-bitowy znak z odpowiedniego tekstu dynamicznego.
Pozycja znaku, kolumna i faza skanowania są liczone od krawędzi regionu;
statyczne nazwy oraz etykiety skali są dekodowane z prostych stałych. Gałąź
zachowuje dwutaktową klasyfikację piksela, a `video.v` doprowadza ją do etapu
kompozycji wspólną linią opóźniającą `PIPELINE_DELAY`.

Priorytet kompozycji (bez zmian): tekst > częstotliwość > ramka > wypełnienie
> logo > tło.

### 3.6 Parametryzacja opóźnienia potoku

`video.v` ma parametr `PIPELINE_DELAY` (domyślnie i minimalnie 11 —
tyle wymaga potok próbkowania logo). Wszystkie linie opóźnień (sync, tekst,
częstotliwość, ramka, dopełnienie gałęzi logo) są wyprowadzane z parametru;
w symulacji wartość poniżej minimum zatrzymuje test (`$fatal`).

### 3.7 Mechanizmy zachowane bez zmian

- Dekompresja RLE logo i podwójne buforowanie linii (raporty timingowe nie
  wskazywały na ten obszar).
- Interfejs portów `video` (top.v niezmieniony poza niczym), protokół UART,
  tryb 1280×720@60.
- Constraint 74.25 MHz — bez żadnych zmian.

## 4. Porównanie wyników przed i po

Metodologia: identyczne flagi nextpnr, constraint 74.25 MHz, raporty końcowe
po routingu. Okres odniesienia 13.468 ns.

### 4.1 Timing (seedy 1–3, przed vs po)

| Seed | Fmax przed | Fmax po | WNS przed | WNS po |
|------|------------|---------|-----------|--------|
| 1 | 78.05 MHz (PASS) | **92.26 MHz (PASS)** | +0.66 ns | **+2.63 ns** |
| 2 | 70.36 MHz (**FAIL**) | **89.45 MHz (PASS)** | −0.75 ns | **+2.29 ns** |
| 3 | 72.82 MHz (**FAIL**) | **92.58 MHz (PASS)** | −0.26 ns | **+2.67 ns** |

TNS: przed — 0 ns (seed 1), ujemny dla seedów 2 i 3 (po kilkanaście
endpointów z ujemnym slackiem wg histogramu); po — **0 ns we wszystkich
seedach**.

### 4.2 Zasoby (GW2AR-18C)

| Zasób | Przed | Po | Zmiana |
|-------|-------|-----|--------|
| LUT4 | 3314 (15%) | 3339 (16%) | +25 |
| DFF | 2677 (17%) | **1756 (11%)** | **−921 (−34%)** |
| ALU | 1236 (7%) | 1102 (7%) | −134 |
| MUX2_LUT5 | 285 | 382 | +97 |
| BSRAM | 33/46 (71%) | 33/46 (71%) | bez zmian |

Największa redukcja DFF pochodzi z usunięcia 128-bitowych kopii magistral
w potoku. Nowa ścieżka krytyczna (seed 1, 10.84 ns, margines ~20%) to pobranie
znaku → lookup glifu w rendererze częstotliwości.

### 4.3 Stabilność: seedy 1–20 (po refaktoryzacji)

Pełny przegląd końcowego timingu po routingu dla seedów nextpnr 1–20
(constraint 74.25 MHz): **20/20 PASS, zero niepowodzeń**.

| Statystyka | Wartość |
|------------|---------|
| Fmax min | **88.32 MHz** (seed 12) |
| Fmax max | 100.81 MHz (seed 18) |
| Fmax średnia | 93.39 MHz |
| Najgorszy WNS | **+2.146 ns** (seed 12) |
| Seedy FAIL | 0 / 20 |

Wyniki poszczególnych seedów (MHz): 1: 92.26, 2: 89.45, 3: 92.58, 4: 93.64,
5: 97.22, 6: 96.06, 7: 90.48, 8: 95.58, 9: 94.38, 10: 90.93, 11: 90.67,
12: 88.32, 13: 95.49, 14: 92.48, 15: 93.45, 16: 93.44, 17: 93.58, 18: 100.81,
19: 93.72, 20: 93.27.

Dla porównania: przed refaktoryzacją już 2 z 3 sprawdzonych seedów nie
domykały timingu (§4.1).

### 4.4 Symulacje i kompilacja

- `.\simulate.ps1` — **komplet 7 symulacji PASS** (uart_rx,
  uart_activity_led, callsign_protocol, device_id_response, video, top,
  edid_reader).
- `.\build.ps1` — pełny przepływ yosys → nextpnr → gowin_pack kończy się
  bitstreamem `build\radio_callsign.fs` (7 093 KB), 92.26 MHz PASS.

Testbench `video_sim.v` został przepisany: zamiast „teleportacji" rejestru
`x` w dowolne miejsce ekranu testy skanują linie realistycznie (liczniki
rendererów wymagają monotonicznego `x`), a oczekiwania sprawdzane są na
złożonym wyjściu RGB po pełnym opóźnieniu potoku, razem z inwariantami
wyrównania hsync/vsync/active. Intencja każdego pierwotnego testu została
zachowana.

## 5. Świadome zmiany funkcjonalne

1. **Aktualizacja geometrii przy vblank** — zmiana długości znaku
   wywoławczego/częstotliwości (a więc układu ekranu) uwidacznia się od
   następnego vertical blanking (≤16.7 ms), a nie natychmiast w środku
   ramki. Obraz ustalony jest identyczny; znika możliwość przejściowej,
   „rozdartej" ramki mieszającej dwa layouty. Treść tekstu i kolory nadal
   płyną przez potok na żywo (ich wyrównanie co do cyklu jest testowane).
2. **Opóźnienie toru HDMI większe o 1 takt piksela** (dwustopniowy TMDS) —
   wszystkie kanały i sygnały sterujące przesunięte identycznie;
   niezauważalne dla wyświetlacza.
3. **Stan przed pierwszym resetem** — rejestry layoutu mają wartości
   początkowe trybu wyczyszczonego dla 1280×720; każdy inny tryb wymaga
   resetu lub pierwszego vblanku (w sprzęcie reset od PLL-lock następuje
   zawsze przy starcie).

## 6. Pozostałe ograniczenia i potencjalne problemy

- **BSRAM 33/46 (71%)** — ROM logo dominuje; większe/dodatkowe grafiki
  szybko wyczerpią bloki BSRAM. Ewentualna rozbudowa grafiki wymaga
  oszczędniejszego kodowania lub rezygnacji z osobnych rozmiarów logo.
- **`PIPELINE_DELAY` ma minimum 11** narzucone przez potok próbkowania logo;
  skrócenie wymagałoby przebudowy tego potoku.
- **Liczniki wymagają monotonicznego skanowania** — testy i ewentualne
  przyszłe tryby (np. okna przewijane) muszą respektować wzorzec „start na
  krawędzi regionu"; nie można próbkować piksela „z doskoku".
- **Wyniki nextpnr pozostają zależne od seeda** — margines jest teraz duży
  (patrz §4.3), ale każdą zmianę w ścieżce pikselowej należy weryfikować na
  kilku seedach, oceniając najgorszy wynik.
- **Jedna domena zegara piksela** — dalsza znaczna rozbudowa (np. kolejne
  warstwy kompozycji) w końcu ograniczy Fmax; wzorce z `AGENTS.md`
  (liczniki, obliczenia per-linia, wąskie potoki) wyznaczają kierunek.
