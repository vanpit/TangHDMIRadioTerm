# Raport implementacji wodospadu SDR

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

| Metryka | Bazowa integracja SDRAM | Wodospad |
|---|---:|---:|
| BSRAM | 41/46 | 44/46 |
| Logika | 6079 | 8211 |
| pixel_clk Fmax | 98,653 MHz | 91,159 MHz |
| memory_clk Fmax | 110,025 MHz | 112,817 MHz |
| Symulacje | 16 PASS | 29 PASS |

Constraint `pixel_clk` pozostaje bez zmian: okres 13,468 ns (74,250 MHz);
constraint `memory_clk` wynosi 27 MHz. Raport Gowin wykazuje zerowy TNS dla
setup i hold tych domen. Wykorzystanie BSRAM wynosi 96%, pozostają dwa bloki.

W syntezie zgłoszono m.in. EX3791 dla zawężeń indeksu próbek, numeru slotu
i licznika historii. Odpowiednie wartości są ograniczone do 0–1151, 0–72
oraz 0–72. Routing zgłosił PR1014: sygnał `clk_d` korzysta z zasobów
routingu ogólnego, co może zwiększyć opóźnienie lub skew.

Bitstream `build\radio_callsign.fs`, SHA-256:
`92aed840597fdafd482197d55321a20a21c7bb735c0aa3e9f3c762c24e8b6450`.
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
