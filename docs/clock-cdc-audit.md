# Audyt zegarów i CDC - etap 4A

Data audytu: 2026-12-06.
Stan źródłowy: gałąź `refactor/fpga-architecture`, commit opisowy
`0b8ae9e` / aktualny stabilny stan udokumentowany w tym audycie.

## Zakres i metoda

Audyt obejmował RTL, PLL i prymitywy Gowin, `TangHDMIRadioTerm.sdc`,
`tangnano20k.cst`, raport PnR oraz istniejące logi timingowe. Etap 4A nie
modyfikował RTL, SDC, CST ani konfiguracji PLL.

Nie został potwierdzony żadnej nowy wynik symulacji, ponieważ lokalny
Icarus Verilog z OSS CAD Suite przestał uruchamiać procesy w trakcie audytu:
`iverilog` kończył pracę kodem `-1073741511`, a `vvp` nie potrafił załadować
`system.vpi` (`Specified procedure could not be found`). Istniejące pliki
`.vvp` oraz ponowne uruchomienia nie były wykonywalne z poprawnie
załadowaną biblioteką. To ograniczenie należy rozróżnić od porażki RTL.

## Schemat infrastruktury zegarowej

```
27 MHz pin clk
  |
  +--> 27 MHz domena UART/protokółów
  |      uart_rx -> callsign_protocol / spectrum_protocol
  |                 / device_id_response / uart_activity_led
  |
  +--> rPLL (27 MHz wejście)
         |
         +--> serial_clk / CLKOUT = 371.250 MHz
         |      |
         |      +--> HCLK / CLKDIV  HCLKIN
         |      +--> OSER10 FCLK dla 3 kanałów TMDS
         |
         +--> CLKDIV /DIV_MODE=5
                |
                +--> pixel_clk / clk_d = 74.250 MHz
                       |
                       +--> video i renderery
                       +--> trzy TMDS
                       +--> OSER10 PCLK
                       +--> TLVDS_OBUF clock buffer
```

## Tabela domen zegarowych

| Domena | Źródło | Częstotliwość / okres | Odbiorcy i prymitywy | Dystrybucja / uwagi |
|---|---|---:|---|---|
| `clk` | pin 4, wejście 27 MHz | 27 MHz / 37.037 ns | UART RX/TX, protokoły, LED, identyfikacja | źródłowy GCLK do PLL i domeny procesowej |
| `serial_clk` | `rPLL.CLKOUT` | 371.250 MHz / 2.691 ns | `CLKDIV.HCLKIN`, 3×`OSER10.FCLK` | HCLK `BANK4_BANK5_HCLK0`; wymagany stosunek 5:1 |
| `pixel_clk` | `CLKDIV.CLKOUT` z `/5` | 74.250 MHz / 13.468 ns | `video`, 3×`tmds`, 3×`OSER10.PCLK`, bufor zegara LVDS | PRIMARY; sprzętowy dzielnik, nie logiczny przerzutnik |
| `clk_d` | nazwa wewnętrzna netu Gowin powiązana z wyjściem `CLKDIV` | 74.250 MHz / 13.468 ns | 2377 odbiorników logicznych/celek w raporcie; logika obrazu i prymitywy | PRIMARY w raporcie PnR; ten sam zegar że `pixel_clk`, nie osobna domena |
| PLL `LOCK` | wyjście `rPLL.LOCK` | sygnał poziomowy zdarzeniowy | `pixel_reset = !locked`, reset `CLKDIV` i `OSER10` | bez synchronizacji zwalniania/asercji poza resetem |

Niewykorzystane wyjścia PLL, takie jak `CLKOUTP`, `CLKOUTD` i `CLKOUTD3`,
nie są wystawione przez RTL i nie tworzą rzeczywistej domeny. `CLKFB=0`,
`RESET=0`, `RESET_P=0`. Parametry `rPLL` odpowiadają 27 MHz wejścia,
wyjściu 371.250 MHz i dzielnikowi `/5`. PLL i parametry zegara nie zostały
zmienione.

## Ostrzeżenie PR1014 dotyczące `clk_d`

Aktualna treść raportu:

`WARN (PR1014): Generic routing resource will be used to clock signal 'clk_d'
by the specified constraint. And then it may lead to the excessive delay or skew`

Ustalono:

- źródłem jest sprzętowe wyjście `CLKDIV` po dzieleniu `serial_clk` przez 5;
- `clk_d` i `pixel_clk` reprezentują tę samą domenę 74.250 MHz;
- raport po routingu pokazuje `divider/CLKOUT` jako źródło ścieżki zegarowej
  `pixel_clk`; w tej ścieżce raportowany fanout wynosi 1707;
- raport PnR klasyfikuje `clk_d` i `pixel_clk` jako sygnały `PRIMARY`, a
  najgorsza ścieżka setup ma skew 0.000 ns;
- CLKDIV jest prawidłowym prymitywem sprzętowym dla GW2AR-18C;
- sygnał trafia do rejestrów obrazu, TMDS i wejść PCLK prymitywów OSER10;
- nie ma oznak użycia `clk_d` jako kombinacyjnego zegara bramkowanego;
- w raporcie pinout wejście `clk` pozostaje na pinie 4 (`LPLL1_T_in`), zaś
  ostrzeżony `clk_d` pochodzi z wyjścia dzielnika — nie jest bezpośrednio
  wejściowym zegarem 27 MHz;
- plik syntezy `.vg` jest chroniony przez Gowin (`pragma protect`), więc
  połączenie odtworzono z RTL i raportu routingu (`divider/CLKOUT`), a nie
  przez tekstowy odczyt chronionego netlistu.

Sprawdzono możliwość wymuszenia sieci globalnej zgodnie z SUG935, A.8:
`CLOCK_LOC "clk_d" BUFG = CLK;` oraz `CLOCK_LOC "pixel_clk" BUFG = CLK;`.
Oba osobne buildy zakończyły się routingiem, ale PR1014 pozostało, raport
zasobów zegarowych i Fmax nie zmieniły się, dlatego tych constraints nie
zachowano. Dokumentacja Gowin nie definiuje PR1014 ani nie rozstrzyga, czy
wyjście CLKDIV może być bezpośrednio źródłem sieci PCLK.

CLKDIVG nie jest bezpieczną alternatywą: tabela 5-36 w UG286E nie wymienia
GW2AR-18C jako obsługiwanego układu. Zachowano więc `rPLL` → `CLKDIV` `/5`
bez zmian pinu wejściowego, źródła, resetu, HDMI, UART i CDC. Nie zastępowano
zegara rejestrem CE ani logiką kombinacyjną. Klasyfikacja pozostaje **D /
nierozstrzygnięte**: nie ma dowodu na błędny constraint ani udokumentowanego,
bezpiecznego sposobu usunięcia PR1014; ograniczenie sprzętowe dla tej drogi
nie jest jednoznacznie stwierdzone w dostępnych dokumentach.

Źródła producenta: [SUG935E](https://cdn.gowinsemi.com.cn/SUG935E.pdf),
A.8 (Clock Net Constraints); [UG286E](https://cdn.gowinsemi.com.cn/UG286E.pdf),
§5.7–5.8 i tabela 5-36. Raporty potwierdzają również, że `CLKDIV` `/5`
działa z aktualną konfiguracją: 74.250 MHz, dodatni setup slack i zerowy TNS.

## Sygnały PRIMARY

### `picture/line_start_Z`

Źródłem jest kombinacyjne `line_start = x == 0` z `video_timing.v`. Po
syntezie Gowin nadał mu nazwę `picture/line_start_Z`.

Sygnał jest używany jako:

- strobe do inicjalizacji liczników rendererów tekstu i ramek;
- strobe dekodowania znaków;
- wejście stanu/ruchu liczników logo i innych podsystemów;
- sygnał geometryczny o dużym fan-out.

Nie jest:

- wejściem CLK przerzutników;
- samodzielną domeną zegarową;
- zegarem generowanym przez logikę.

GLOBAL PRIMARY dla tego piku logicznego nie jest wadą. Klasyfikacja: **D**.

### `picture/layout/n768_4`

W aktualnym raporcie Gowin sygnał `picture/layout/n768_4` nie występuje;
dotyczy starszego raportu. Nie można przypisać mu aktualnego, jednoznacznego
zbieżnika bez starszego netlisty PnR. Wartości layoutu są rejestrowane na
`pixel_clk`; stage geometryczny jest regularną logiką, nie generatorem zegara.

Klasyfikacja: **C** - nazwa pośrednia wymaga archiwalnego raportu syntezy,
aby potwierdzić pełny fan-out i odbiorniki.

## Oceń PLL i HDMI

Konfiguracja jest zgodna z GW2AR-18C i celami 27/371.250/74.250 MHz.
`CLKDIV("5")` tworzy dokładny stosunek 5:1. `OSER10` używa osobnego PCLK i
FCLK, a LVDS wyprowadza różnicowy sygnał danych i zegara przez `TLVDS_OBUF`.
Reset obrazowy pochodzi z `!LOCK`.

Potencjalne ryzyko:

- brak synchronizowanego reset release dla FF obrazu po asercji/deasercji LOCK;
- utrata LOCK może natychmiast zatrzymać CLKDIV i zresetować OSER10;
- ponowny LOCK nie generuje osobnej, poddomenowej sekwencji startowej.

Bieżąca sekwencja jest prostym sprzętowym resetem, ale jako CDC nie ma
dwustopniowej synchronizacji. Nie wykazano utraty kontrolowanych danych lub
zakleszczenia bez fizycznego testu utraty LOCK.

## Audyt SDC

Aktualny SDC:

```sdc
create_clock -name clk -period 37.037 [get_ports {clk}] -add
create_clock -name pixel_clk -period 13.468 [get_nets {pixel_clk}] -add
set_clock_groups -asynchronous -group [get_clocks {clk}] -group [get_clocks {pixel_clk}]
```

Ocena:

- częstotliwości wejściowe odpowiadają 27 MHz i 74.250 MHz;
- SDC nie definiuje `serial_clk` ani okresu 2.691 ns;
- nie ma `create_generated_clock` dla wyjścia CLKDIV;
- brak clock uncertainty;
- brak input/output delay dla wejścia UART i wyjścia LVDS;
- brak CDC constraints dla 27→74.250 MHz;
- definicja `set_clock_groups(asynchronous)` oznacza odpowiednie domeny
  jako całkowicie asynchroniczne, ale część transferów jest celowo
  synchronicznie/handshake-owa;
- brak formalnego raportu ograniczonych i nieograniczonych ścieżek;
- TNS = 0 nie jest dowodem kompletności ograniczeń.

Klasyfikacja: **B** - niekompletna analiza STA i ograniczenia.

## Zegary generowane przez logikę RTL

Przeszukane moduły nie tworzą zegara głównego przez:

- AND/OR/multipleks;
- counter strob;
- negedge UART;
- zdarzenie/handshake;
- kombinacyjne `line_start`.

Wszystkie główne przerzutniki pracują na `clk` lub `pixel_clk`. Spectrum
tekst i banki RAM używają tych samych domen zapis/odczyt. Brak trybu twojego
zbocza zegara. Klasyfikacja: **D**.

## Zestawienie CDC

| Sygnał/magistrala | Źródło | Cel | Szerokość | Mechanizm | Ocena |
|---|---|---|---:|---|---|
| `uart_rx.rx_sync` | zewnętrzne UART | `clk` | 1 | dwa stopnie przed użyciem FSM | poprawny |
| `received_byte/data_valid` | UART RX | protokoły `clk` | 8+1 | rejestry sąsiedniej domeny | poprawny, bez CDC |
| callsign/frequency/alert/text/colors | 27 MHz | 74.250 MHz | 128/24/poziomy | brak synchronizatora/handshake | **C/A ryzyko*: bundled-data bez synchronizacji |
| alert phase | 27 MHz | pixel | 1 | 2 stopnie + próbka co vblank | poprawny poziom |
| packet ready/ACK | 27 MHz | pixel | toggle 1 | dwa stopnie + toggle seen | poprawny toggle handshake |
| packet read/write banks | 27 MHz/pixel | przeciwna domena | 1 | synchronizacja banku i ACK | poprawny, wymaga review resetu |
| spectrum config toggle/ACK | 27 MHz/pixel | przeciwna domena | toggle 1 | meta/sync po obu stronach | poprawny |
| spectrum config data | 27 MHz | pixel | geometria/tekst 128×4 i pola | stabilizacja do ACK + snapshot podczas pierwszej detekcji toggle | poprawny mechanizm, brak STA przy jednej wide-bus |
| spectrum text 64 chars | 27 MHz work do RAM16 | pixel RAM/tekst | 64×8 | copy only in vblank po snapshot; commit po 64 bajtach | atomowe przy danym stabilnym zakresie, brak formalnego reset-on-ACK |
| PLL LOCK/reset | PLL | pixel/CLKDIV/OSER10 | 1 | bezpośredni `!locked` | C; wymagane oddzielne reset synchronizatory |
| EDID/DDC | nieinstancjonowane w top | - | - | brak rzeczywistego transferu | brak aktywnego pathu |

`*` Nie oznacza to pewnego błędu obrazu: mechanizm layoutu zatwierdza konfigurację
podczas vblank, a teksty mogą być dynamiczne. Brakuje jednak formalnego
synchronizatora i handshake dla wide-busów, więc pojedyncze zmiany komend
mogą być obserwowane w połówkach, a STA ich nie ogranicza.

## Kontrola resetów

- reset obrazu: `pixel_reset = !locked`, synchroniczny/asynchroniczny hybrid;
- reset wyjściowy: `CLKDIV.RESETN = !pixel_reset`, `OSER10.RESET=pixel_reset`;
- brak osobnego synchronizatora od LOCK do każdej domeny;
- handshakes toggle i ACK mają resetowane wartości 0/0;
- przy resecie `config_seen=sync=0` i ACK=0, ale źródło zapisuje 0 toggle,
  więc nie ma prostego fałszywego zdarzenia poza utratą oczekującego ACK;
- możliwe ponowne rozpoczęcie transferu po resecie źródła należy testować;
- UART RX nie ma zewnętrznego resetu, ale stan i synchronizator są
  inicjalizowane wartościami RTL.

## Audit PLL/CLK wyjść bez Fmax

Brak osobnego Fmax dla:

- `pll/CLKOUT`,
- `pll/CLKOUTP`,
- `pll/CLKOUTD`,
- `pll/CLKOUTD3`.

Powód: tylko `CLKOUT` ma rzeczywistego odbiornika sprzetowego, a pozostałe
wyjścia nie są używane. `CLKOUTP`/`CLKOUTD`/`CLKOUTD3` są niewystawione i
nie tworzą analizowanych endpointów. Brak Fmax nie jest dowodem braku problemu;
wynik jest artefaktem braku ograniczonej ścieżki rejestr-rejestr i braku
`create_generated_clock` dla serial/pixel. `CLKOUT` jest przyjmowany przez
CLKDIV i OSER10, więc powinien być ograniczony przez zegar wygenerowany
szeregiem.

## Klasyfikacja ustaleń

- **A - ryzyko funkcjonalne/architekturalne**: brak synchronizacji bundled
  callsign/frequency/alert/colors. Nie potwierdzono błędu, ale architektura
  nie ma gwarantowanego atomowego sample.
- **B - niekompletna STA**: serial_clk i przejścia CDC nie mają clock
  constraints, generated clocks i CDC false-path/multicycle nie są formalnie
  udokumentowane.
- **C - wymagająca weryfikacji**: `n768_4`, LOCK reset/release, utrata LOCK,
  reset handshake, reset obu domen oraz długie/średnie transfery wide-bus.
- **D - ostrzeżenia bez potrzeby zmian**: PR1014 `clk_d`, PRIMARY
  `line_start_Z`, brak zegarów RTL i prawidłowy CLKDIV.
- **E - brak wdrożenia**: nie ma proponowanych usprawnień bez konieczności.

## Wyniki i zasoby

Pełny build Gowin zakończył się sukcesem 2026-12-06.

- LUT 6929
- ALU 663
- Logic FF 3995
- RAM16 31
- BSRAM 46/46
- CLS 5674/10368
- clk 27 MHz
- pixel_clk 74.250 MHz
- setup slack 1.305 ns
- hold slack 0.334 ns
- setup/hold TNS 0
- Gw bitstream `build\radio_callsign.fs`

Wymaga potwierdzenia: build raportuje PR1014 i testy Icarus nie były
wykonane z powodu awarii toolchaina.

## Status etapu 4B

### 4B.0 - symulator

Awaria Icarus wynikała z konfliktu bibliotek DLL w `PATH`: PothosSDR był
dostępny obok OSS CAD Suite i przejmował ładowanie komponentów czasu
uruchomienia. `simulate.ps1` teraz prefiksuje katalog wykrytego `iverilog.exe`
oraz odpowiadający mu katalog `lib` tylko dla bieżącego procesu.

Minimalny UART oraz pełny zestaw 10 testów bazowych przechodzą. Dodano
`main_config_cdc_sim` jako jedenasty test.

### 4B.1 - CDC ekranu głównego

Dodano samodzielny toggle/ACK pomiędzy:

- domeną 27 MHz: `callsign_protocol -> top`,
- domeną 74.250 MHz: `top -> video`.

Publikacja w `top` zachowuje stabilność całego snapshotu; nowe polecenie
podczas trwającego ACK trafia do work-state i nie przerywa przyjmowania UART.
`video` zapisuje snapshot na zmianie toggle, oczekuje co najmniej dwóch taktów
stabilizacji i zatwierdza tekst, długości i kolory podczas vblank.

Mechanizm pozostaje bez dodatkowego BSRAM. Gowin P&R po zmianie używa:

- LUT 7946,
- ALU 662,
- Logic FF 6296,
- RAM16 31,
- BSRAM 46/46.

Wzrost FF jest znaczniejszy niż preferowany zakres „niewielki wzrost”; nie
jest to dodatkowa pamięć BSRAM. Przed dopuszczeniem sprzętowym należy
ponownie ocenić koszt i ewentualnie zoptymalizować duplikację snapshotów.

### 4B.2 - ograniczenia timingowe

Nie dodano nowych wyjątków ani `false_path`. W aktualnej wersji Gowin dostępny
jest TNS=0 i brak nowych naruszeń w bieżącym P&R, ale raport nie udostępnia
formalnego, kompletnego zestawu clock groups/serial clock, więc pozostaje
kategoria B. `pixel_reset` nie jest trzecią domeną zegarową.

Końcowy raport P&R:

- najgorszy setup slack 0.134 ns,
- najgorszy hold slack 0.225 ns,
- setup/hold TNS 0 w raportowanych ścieżkach.

W porównaniu ze stabilnym baseline setup spadł z 1.305 ns do 0.134 ns.
Nie ustanawia to preferowanego marginesu Fmax >80 MHz i wymaga rozważenia
redukcji duplikacji snapshotów przed kolejnym buildem.

### 4B.3 - reset

Wprowadzono dwustopniowe synchronizowanie zwalniania/resetu logiki
pikselowej z `!LOCK`. Sprzętowy `CLKDIV` nadal używa bezpośredniego
`pixel_reset_async`, a OSER10 bezpośredniego resetu LOCK. Nie zmieniono
częstotliwości ani fazy HDMI.

### Status etapu 4C

Usunięto funkcjonalne obejście CDC i surowe wejścia asynchroniczne z
rendererów. Główna konfiguracja ma niezależną flagę valid, toggle/ACK oraz
atomowe zatwierdzanie w vblank. Publikowany stan w top pozostaje stabilny do
ACK; work-state nie jest duplikowany.

Aktywne teksty są adresowane przez jawne RAM16SDP4 w `main_text_memory.v`.
Kopiowanie 16 znaków następuje tylko w vblank, a ACK po zakończeniu wpisów.
Build P&R wygenerował `build/radio_callsign.fs` bez dodatkowego BSRAM.

Raport zasobów po 4C: LUT 7049, ALU 662, Logic FF 5170, RAM16 39,
BSRAM 46/46. LOGIC FF spadł o 1126 względem 6296 w 4B. Nie deklaruje się
pełnej poprawności STA/CDC bez ograniczeń SDC dla bunded-data i serial clock.

## 2026-12-06 - końcowy audyt przed merge

Wykonano czysty przebieg regresji oraz końcowy build Gowin po bieżącym
commitcie gałęzi `refactor/fpga-architecture`.

Symulacje: 11/11 PASS.

Zasoby PnR:

- LUT 7023
- ALU 661
- Logic FF 5167
- RAM16 39
- BSRAM 46/46
- CLS 6406/10368
- rPLL 1/2
- PRIMARY 4/8
- CLKDIV 1/8

Timing PnR po ustawieniu Gowin `place_option=2`,
`route_option=2`, okres pixel_clk 13.468 ns:

- pixel_clk Actual Fmax: 83.768 MHz
- setup slack: 1.530 ns
- hold slack: 0.074 ns
- setup TNS: 0
- hold TNS: 0
- zero naruszeń setup i hold

Najgorsza analiza setup kończyła się na
`picture/spectrum_text_store/read_data_5_s0`, z arrival 14.174 ns
i required 15.704 ns. Najgorszy hold kończył się na
`spectrum_bram/memory_memory_0_0_s/DI[4]`.

Aktualny SDC nadal ogranicza tylko `clk` i `pixel_clk`, oznaczając obie
domeny jako asynchroniczne. Nie definiuje formalnie `serial_clk`,
wyjścia CLKDIV jako generated clock ani dodatkowych ograniczeń wejścia UART,
wyjścia LVDS i bundled-data CDC. Pozostaje to jawnie ograniczone ryzyko
średniej kategorii; nie dodano losowych clock groups, false paths ani
multicycle paths.
