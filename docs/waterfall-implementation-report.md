# Raport implementacji wodospadu SDR

## Jawny odczyt bufora linii BSRAM

Bufor linii wykorzystuje dwa jawne prymitywy Gowin `SDPB` o szerokości
16 bitów i głębokości 1024 słów, każdy z `READ_MODE=0` (BYPASS).
Bank i adres słowa są próbkowane przez pamięć na zboczu `pixel_clk`,
a wybór bajtu jest rejestrowany na tym samym zboczu. Istniejące
wyrównanie `valid` i opóźnienie renderera pozostają bez zmian.
Przy zapisie oba bajty każdego bloku są włączone. Interfejs pozostaje
jednotaktowy, bez zmiany SDRAM lub zegarów.

`simulate.ps1` pobiera moduł `SDPB` z lokalnej biblioteki symulacyjnej
Gowin; opcjonalny parametr `-GowinIde` wskazuje instalację. Testy
sprawdzają obie linie po 1152 piksele, granice słów, banki, kolejność,
wyjście RGB oraz bramkowanie `valid`. `build.ps1` eksportuje również
netlistę symulacyjną po routingu dla kontroli parametrów prymitywów.

Build Gowin z 2026-12-13: oba prymitywy bufora linii w netliście `.vo`
mają `READ_MODE=1'b0`; bufor zajmuje dwa BSRAM, a cały projekt 44/46,
bez wzrostu względem poprzedniego buildu. Częstotliwość maksymalna
`pixel_clk` po routingu wyniosła 88,496 MHz przy wymaganych 74,250 MHz;
TNS setup i hold wynosi 0. Wynik nie dowodzi timingu fizycznego SDRAM.
Zgodność ze sprzętem i usunięcie artefaktów wymagają testu na płytce:
poprzedni tryb inferowanej pamięci nie został potwierdzony.

## Zakres i architektura

Branch `feature/sdr-waterfall` utworzono z istniejącego commitu `b628329`
na `feature/sdram-integration`. Produkcyjny autotest SDRAM i jego komunikaty
usunięto z projektu FPGA; kontroler, inicjalizacja i refresh pozostały.
Autotest i test kontrolera nadal są dostępne w symulacji. Awaria zegara
pamięci nie zatrzymuje obrazu ani UART.

Domyślny tryb to widmo audio. Alternatywny wodospad wykorzystuje ten sam
obszar 1152 × 72 piksele i niezależną nakładkę centrum oraz pasma.
Tekst skali jest formatowany przez hosta. Zmiany trybu, geometrii nakładki,
skali i widocznej historii są zatwierdzane podczas VBlank.
Dokładny protokół i instrukcje hosta opisuje
[waterfall-uart-protocol.md](waterfall-uart-protocol.md).

Historia zajmuje 73 cykliczne sloty po 1152 bajty w SDRAM: 72 wyświetlane
wiersze i jeden zapasowy. Nowy poprawny wiersz jest zapisywany do wolnego
slotu bez kopiowania historii i publikowany w kolejnym VBlank. Zmiana
identyfikatora zakresu lub jawne czyszczenie unieważnia historię logicznie.
Osobny bufor odbiorczy przechowuje pełną ramkę do sprawdzenia CRC, a dwa
bufory linii BSRAM pozwalają pobierać piksele z wyprzedzeniem. Odczyty
SDRAM używają sekwencyjnych burstów po osiem słów 32-bitowych. Nakładka
i paleta są obliczane przy renderowaniu, nie są zapisywane do SDRAM.

Nakładka strojenia ma 3 piksele szerokości, a każda granica pasma 2 piksele.
Szerokości są parametrami `video`; zestawy docelowych pozycji pikseli są
przygotowywane i rejestrowane przez layout engine podczas VBlank. Renderer
używa porównań równości, bez dodawania arytmetyki współrzędnych do ścieżki
per-piksel. Dwupikselowa linia jest przesunięta o pół piksela w lewo,
co jest najbliższym symetrycznym położeniem przy nieparzystym środku
nominalnym; linia centralna zachowuje priorytet nad granicami.

## Weryfikacja symulacyjna

`simulate.ps1`: 29 symulacji PASS, w tym dotychczasowe testy regresyjne
oraz testy nowych protokołów, historii, zawijania, przełączenia trybu,
nakładki, skali, buforów i arbitrażu. Test integracyjny sprawdza drogę od
odebranych bajtów UART przez SDRAM do piksela, błędne CRC, zmianę zakresu,
jawne czyszczenie i zachowanie historii po powrocie do audio. Odbiornik
UART 3 Mbaud jest dodatkowo testowany osobno.

Test z kontrolerem i modelem pinów SDRAM wykonuje 72 pełne odczyty
1152-pikselowych linii podczas równoczesnych zapisów i refresh: najdłuższy
odczyt trwa 564 cykle `memory_clk` przy budżecie 600 cykli na linię 720p.
Maksymalna ramka linii 1173 bajty zajmuje 3,91 ms na UART 3 Mbaud 8N1,
poniżej okresu 33,33 ms dla 30 linii/s. Jest to analiza przepustowości i
symulacja, nie długotrwały test transmisji 30 linii/s na rzeczywistym sprzęcie.
Testy Pythona: 7 PASS; przykład C# skompilowano i sprawdzono na wektorach.

## Gowin i ograniczenia

Gowin Designer V1.9.11.03 Education: `build.ps1`, `place_option=2`,
`route_option=2`; wartości Fmax poniżej po routingu:

| Metryka | Bazowa integracja SDRAM | Wodospad przed pogrubieniem | Overlay pogrubiony, przed korektą CDC | Aktualny build z korektą CDC |
|---|---:|---:|---:|---:|
| BSRAM | 41/46 | 44/46 | 44/46 | 44/46 |
| Logika | 6079 | 8211 | 8286 | 8450 |
| pixel_clk Fmax | 98,653 MHz | 91,159 MHz | 89,950 MHz | 87,270 MHz |
| memory_clk Fmax | 110,025 MHz | 112,817 MHz | 140,717 MHz | 126,266 MHz |
| clk Fmax | — | — | 68,858 MHz | 77,284 MHz |
| Symulacje | 16 PASS | 29 PASS | 29 PASS | 29 PASS |

### Audyt zegarów i CDC

Wejście `clk` jest zegarem 27 MHz z oscylatora płytki. `memory_clk` jest
wyjściem `CLKOUT` rPLL `memory_pll`, taktowanego tym samym wejściem; raport
Gowin wykazuje 27 MHz. Dla GW2AR-18C instrukcja rPLL opisuje wyjścia jako
pochodne częstotliwości i fazy od `CLKIN`; `CLKOUT` jest wyjściem bez
korekty fazy/wypełnienia, natomiast przesunięte `CLKOUTP` służy do zegara
fizycznego SDRAM. Po uzyskaniu `LOCK` należy więc traktować `clk` i
`memory_clk` jako zegary synchroniczne o relacji fazowej opisanej przez PLL,
a nie jako niezależne domeny. Przed `LOCK` nie zakłada się stabilnego
zegarowania pamięci. `memory_reset` jest asynchronicznie asertowany przy
utracie `LOCK`, a jego zwolnienie jest synchronizowane dwoma zboczami
narastającymi `memory_clk`.

Podstawa producenta: [Gowin Clock User Guide, UG286-2.1E, §5.1,
pp. 40–52](https://cdn.gowinsemi.com.cn/UG286E.pdf) opisuje rPLL i jego
wyjścia; [Gowin Design Timing Constraints User Guide, SUG940-2.0.5E,
§5.2.2, pp. 57–59](https://cdn.gowinsemi.com.cn/SUG940E.pdf) definiuje
`create_generated_clock`.

Poprzednie `create_clock` na wyjściu `memory_clk` oznaczało je w raporcie
jako niezależny zegar bazowy i gubiło relację PLL. SDC używa teraz
`create_generated_clock` z masterem `clk`, podziałem 1:1 i domyślną fazą
0 ns. Constraint `pixel_clk` pozostaje 74,250 MHz. Grupa asynchroniczna
obejmuje wyłącznie `{clk, memory_clk}` względem `{pixel_clk}`; nie wycina
ścieżek `clk`↔`memory_clk`. Nie dodano ogólnych false paths ani
multicycle paths.

Audyt transferów:

| Kierunek | Transfer | Ochrona |
|---|---|---|
| `clk` → `memory_clk` | `config_toggle`; pola konfiguracji, zakresu i czyszczenia | toggle przez `cfg_meta/cfg_sync`; payload pozostaje stabilny do ACK |
| `clk` → `memory_clk` | `line_pending`; `line_range_id` | poziom przez `line_meta/line_sync`; payload utrzymany do `line_release` |
| `clk` ↔ `memory_clk` | próbki linii wodospadu | dwuzegarowy bufor BSRAM; dane odczytywane po publikacji kompletnej, zweryfikowanej linii |
| `memory_clk` → `clk` | `line_release`, `config_ack` | rejestr na opadającym zboczu `memory_clk`, następnie istniejące dwa stopnie synchronizacji na `clk`; semantyka handshake pozostaje bez zmian |
| `pixel_clk` ↔ `memory_clk` | frame/read toggle, numer wiersza/banku, ACK i `has_data` | synchronizatory toggle/poziomu; bundled row/bank stabilny do ACK; pamięć linii ma niezależne porty zegarowe |
| `memory_clk` → `pixel_clk` | `memory_initialized` | dwa stopnie synchronizacji w `top.v` |

Dwa poprzednie naruszenia hold wynikały z ujemnego skew między clock tree
PLL i zegarem wejściowym: `line_release_s0`→`waterfall_release_meta_s0`
(−1,571 ns) oraz `config_ack_s1`→`memory_ack_meta_s0` (−1,137 ns).
Są to rzeczywiste ścieżki synchroniczne do pierwszych stopni
synchronizatorów, nie dozwolone asynchroniczne wyjątki. Oba sygnały są teraz
próbkowane na opadającym zboczu `memory_clk` przed wejściem do synchronizatora
na `clk`, co daje pół okresu na ustabilizowanie danych i nie zmienia protokołu.
W nowym routingu żaden z tych endpointów nie narusza hold.

| Metryka STA | Przed korektą CDC | Aktualnie po routingu |
|---|---:|---:|
| Setup WNS | 2,351 ns | 2,009 ns |
| Setup TNS / naruszone endpointy | 0,000 ns / 0 | 0,000 ns / 0 |
| Hold WNS | −1,571 ns | 0,074 ns |
| Hold TNS raportowany per-clock / naruszone endpointy z tabeli ścieżek | 0,000 ns / 2 | 0,000 ns / 0 |

Szczegółowe raporty `report_timing` są zapisane w SDC dla obu kierunków
`clk`↔`memory_clk` (do 1000 ścieżek na analizę):

| Kierunek | Ścieżki setup/hold | Najgorszy setup | Najgorszy hold |
|---|---:|---:|---:|
| `clk` → `memory_clk` | 95 / 95 | 26,955 ns | 2,600 ns |
| `memory_clk` → `clk` | 2 / 2 | 20,116 ns | 16,937 ns |

Gowin nie podaje liczbowej liczby endpointów wyciętych przez `set_clock_groups`
w tym raporcie. Zakres wycięcia jest jawny: wszystkie ścieżki między
`pixel_clk` a `clk` lub `memory_clk`, w obu kierunkach. `report_exceptions`
nie wykazuje dodatkowych wyjątków setup/hold; w szczególności nie ma
`set_false_path` ani `set_multicycle_path`.

Aktualny `pixel_clk` Fmax wynosi 87,270 MHz, czyli 13,020 MHz powyżej
74,250 MHz; `memory_clk` Fmax to 126,266 MHz przy constraint 27 MHz.
BSRAM pozostaje 44/46 (96%). W porównaniu z wersją pogrubionego overlay
logika wzrosła o 164, pixel_clk Fmax spadł o 2,680 MHz, a memory_clk Fmax
o 14,451 MHz; najgorszy slack hold poprawił się o 1,645 ns i liczba
naruszonych endpointów spadła z 2 do 0.

W syntezie zgłoszono m.in. EX3791 dla zawężeń indeksu próbek, numeru slotu
i licznika historii. Odpowiednie wartości są ograniczone do 0–1151, 0–72
oraz 0–72. Routing zgłosił PR1014: sygnał `clk_d` korzysta z zasobów
routingu ogólnego, co może zwiększyć opóźnienie lub skew.

Bitstream `build\radio_callsign.fs`, SHA-256:
`9801104f8ed6fc297ff6726374468c6c4f65a806715feb487a50d62fa75ad18b`.
Katalogi `build` i `impl` są ignorowane przez Git: zachowanie bitstreamu
wymaga osobnego skopiowania lub ponownego zbudowania projektu.

Próby nextpnr z seedami 1–3 na aktualnej netliście Yosys zatrzymały się
przed placementem na `Unconstrained IO:tmds_d_n_OBUF_O_2`: ten przepływ
nie obsłużył istniejącej pary LVDS w postaci projektu Gowin. Nie ma więc
wyniku po routingu dla tych seedów ani wyniku najgorszego seeda; pojedynczy
wynik Gowin nie dowodzi odporności na zmianę seeda.

Gowin nie analizuje w pełni timingu fizycznych pinów i fazy zegara SDRAM.
Wodospadu nie zweryfikowano na fizycznej płytce; poprawny routing nie jest
dowodem poprawności elektrycznej ani działania sprzętowego. Nie wykonywano
programowania flash, merge ani publikacji release.
