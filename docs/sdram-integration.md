# Eksperymentalna integracja SDRAM

## Zmiana na branchu wodospadu

Produkcyjny `top.v` nie uruchamia już destrukcyjnego autotestu ani nie
wyświetla jego statusu. Kontroler nadal inicjalizuje i odświeża pamięć;
klient wodospadu korzysta z lokalnie dodanego trybu ośmiosłowowych burstów
odczytu. Moduł autotestu i jego symulacja pozostają dostępne do testów.
Poniższy opis i wyniki dotyczą historycznego buildu integracji z autotestem,
nie bieżącego obrazu. Użytkownik potwierdził później przejście autotestu
na fizycznym Tang Nano 20K; bieżący obraz nie był testowany sprzętowo.

## Okno odczytu burst

Pomiar CRC A/B i C/D wskazał przesunięcie danych odczytu o jedno słowo w
każdym burście. W trybie `READ_BURST_8` okno `data_ready` przesunięto o
jeden takt wcześniej (`T_RCD+CAS-1` do `T_RCD+CAS+7`); manager nadal
rejestruje dane, adres i valid razem. CAS, pojedynczy odczyt, długość
operacji, auto-precharge oraz zegary pozostają bez zmian. Poprawka wymaga
potwierdzenia na fizycznym FPGA.

Symulacje burstu, deadline i pełnego toru wodospadu zakładają pojawienie
się DQ o takt wcześniej niż w poprzednim modelu. Jest to hipoteza zgodna z
pomiarem, nie niezależny model pamięci ani dowód jej rzeczywistej latencji.
Test burstu uruchomiony także z wcześniejszym modelem pokazuje, że nowe
okno próbuje pierwszy beat przed pojawieniem się danych (`Z`), a następne
beaty zawierają poprzednie słowo. Nie jest to dowód poprawności sprzętowej.

## Status i ograniczenia

Integracja jest eksperymentalna. Bitstream `build\radio_callsign.fs` został
wygenerowany przez Gowin, ale **timing interfejsu SDRAM nie jest zamknięty
ani zweryfikowany sprzętowo**. Nie należy traktować tego obrazu jako
zweryfikowanego rozwiązania. Nie wykonano programowania ani testu na płytce.

SHA-256 obrazu z opisanego poniżej przebiegu:
`3ec95d011c97729069f7cbdf61d4d1b8dd6a64a35c888c90d58c3703ab5e1680`.
Katalogi `build` i `impl` są ignorowane przez Git; ponowny build może dać
inny plik i wyniki.

## Architektura i mapa pamięci

Kontroler `third_party/sdram-tang-nano-20k/sdram.v` jest niezmienionym
kontrolerem nand2mario, commit `918ae4143eed676d29b706df6ec7ebcb61e257c1`,
na licencji Apache 2.0. Źródło i licencję opisuje README w tym katalogu.
Przykład Gowin używa portów najwyższego poziomu `O_sdram_clk`, `O_sdram_cke`,
`O_sdram_cs_n`, `O_sdram_cas_n`, `O_sdram_ras_n`, `O_sdram_wen_n`,
`O_sdram_addr`, `O_sdram_ba`, `O_sdram_dqm` i `IO_sdram_dq`. Gowin
przypisał je do wewnętrznych wyprowadzeń `p...` układu SiP, nie do nowych
pinów użytkownika płytki.

Adres jest bajtowy, od `0x000000` do `0x7fffff`. Bity `[22:21]` wybierają
jeden z czterech banków po 2 MiB, `[20:10]` wiersz, `[9:2]` jedną z 256
kolumn 32-bitowych, a `[1:0]` bajt. Całe 8 MiB jest obecnie przeznaczone do
destrukcyjnego autotestu; nie ma jeszcze obszaru framebuffera ani rezerwacji.

`sdram_manager` pracuje wyłącznie w domenie `memory_clk`. Przyjmuje
`valid && ready` wraz z `write`, `address` i `write_data`; jedno żądanie
może być w toku. Impuls `done` kończy zarówno zapis, jak i odczyt, a
`read_data` jest wtedy ważne dla odczytu. `initialized` informuje o
zakończeniu sekwencji kontrolera. Parametry żądania muszą pozostawać stabilne
do akceptacji. Reset anuluje operację; klient nie może oczekiwać po nim
impulsu zakończenia.

Wodospad używa `READ_BURST_8`: każde wyrównane żądanie odczytu zwraca do
ośmiu kolejnych 32-bitowych słów. Manager próbuje DQ w domenie
`memory_clk` i rejestruje dla każdego beatu równocześnie dane, `valid`
oraz bajtowy adres słowa (`base + 4 * beat`); licznik ogranicza transfer
do ośmiu beatów. Scheduler wyznacza adres zapisu do bufora linii z
zarejestrowanego adresu słowa i zgłasza linię jako kompletną dopiero po
otrzymaniu oczekiwanej liczby słów.

Odświeżanie jest autonomiczne i ma pierwszeństwo przed nowym żądaniem:
licznik zgłasza je co 200 cykli 27 MHz (około 7,41 µs), także w bezczynności;
operacja już w toku może nieco opóźnić komendę. Kontroler inicjuje pamięć po
200 µs, wykonuje precharge, dwa refresh i ustawienie trybu. Pojedyncze
zapisy są bajtowe, z auto-precharge. Żądania są wykonywane pojedynczo, bez
nakładania operacji; odczyty burst korzystają z sekwencyjnego burstu SDRAM.
Obecny klient wodospadu i jego bufor linii działają w domenie `memory_clk`;
przekazanie pamięci do innych domen wymaga arbitrażu i bezpiecznego CDC.

## Zegary i wyświetlanie

Istniejące PLL HDMI i `pixel_clk` 74,25 MHz nie zostały zmienione. Drugie
rPLL generuje `memory_clk` 27 MHz i `CLKOUTP` dla SDRAM. Raport Gowin podaje
zbocze `CLKOUTP` w 18,518 ns przy okresie 37,037 ns, czyli przesunięcie
180°. Jest to zgodne z wymaganiem opisanym w kontrolerze; przykładowy PLL
upstream ma `PSDA_SEL=1010`, który w tym projekcie Gowin raportował jako
225°, dlatego użyto `1000`. `LOCK` asynchronicznie aktywuje reset pamięci,
którego zwolnienie jest synchronizowane do `memory_clk`.

Trzy jednobitowe flagi rozpoczęcia, sukcesu i błędu pozostają ustawione do
resetu, są synchronizowane dwoma rejestrami do `pixel_clk`, a status jest
zatwierdzany podczas VBlank. Tekst INIT/TEST/OK/ERR wykorzystuje wspólny
renderer tekstu widma i istniejące wyrównanie `PIPELINE_DELAY=11`; OK jest
zielony, ERR czerwony. Logika błędu nie resetuje HDMI ani UART.

## Autotest

Po inicjalizacji test zapisuje i odczytuje cały zakres dla `00`, `FF`, `55`,
`AA`, trzech kolejnych bajtów adresu oraz deterministycznego wzorca
pseudolosowego. Trzy wzorce adresowe łącznie rozróżniają wszystkie 23 bity
adresu, co umożliwia wykrycie aliasowania między dowolnymi różnymi adresami.
Po zapisaniu ostatniego wzorca test czeka 1 800 000 cykli (około 66,7 ms)
bez dostępu klienta, a następnie go odczytuje; odświeżanie działa w tym czasie.
Pierwsza niezgodność kończy test statusem ERR, sukces kończy go statusem OK.
Test jest destrukcyjny i trwa wiele sekund; jego rzeczywisty czas nie był
zmierzony na sprzęcie. Brak zapisu adresu pierwszego błędu i watchdogów
awarii PLL/inicjalizacji.

## Weryfikacja symulacyjna

`simulate.ps1`: 16 symulacji PASS, w tym 13 dotychczasowych, nowa symulacja
UART 115200 oraz dwie symulacje SDRAM. Sprawdzono także UART 3 Mbaud,
COBS/CRC, VBlank, wideo i porównanie czterech napisów ze starym rendererem.
Model pinów SDRAM sprawdza zapisy/odczyty w czterech bankach, maski bajtów
i odświeżanie podczas bezczynności oraz ciągłych żądań. Oddzielny model
testuje FSM na **256 bajtach**, wstrzykuje alias i błędne dane, sprawdza
przerwę retencji i pokrycie wszystkich 23 bitów przez wzorce adresowe.
To nie jest symulacja rzeczywistego układu 8 MiB ani dowód parametrów
elektrycznych, retencji fizycznej lub rzeczywistego przesunięcia fazy.

## Gowin: wynik po routingu

Gowin Designer V1.9.11.03 Education, `build.ps1`, `place_option=2`,
`route_option=2`. Baseline to zachowany raport przed zmianą; podane Fmax
baseline odpowiada wartości z ostatniego stabilnego buildu.

| Zasób | Przed | Po |
|---|---:|---:|
| LUT | 4749 | 5141 |
| ALU | 663 | 704 |
| Logika łącznie | 5646 | 6079 |
| FF logiki / FF I/O | 4577 / 2 | 4753 / 21 |
| CLS | 4855 | 5149 |
| SSRAM | 39 | 39 |
| BSRAM | 41/46 | 41/46 |
| rPLL | 1/2 | 2/2 |
| CLKDIV | 1/8 | 1/8 |
| PRIMARY / LW | 4/8 / 8/8 | 5/8 / 8/8 |
| IOLOGIC / OSER10 | 6 / 3 | 6 / 3 |
| Zewnętrzne porty I/O | 12 | 12 |

| Metryka | Przed | Po |
|---|---:|---:|
| pixel_clk Fmax, wymagane 74,250 MHz | 98,984 MHz | 98,653 MHz |
| setup WNS | +3,365 ns | +3,331 ns |
| hold WNS | +0,074 ns | +0,076 ns |
| setup/hold TNS analizowanych ścieżek | 0 | 0 |
| memory_clk Fmax, wymagane 27 MHz | — | 110,025 MHz |
| Symulacje | 13 PASS | 16 PASS |

Wyniki są końcowym raportem routingu Gowin, nie estymatą placement.
**Fmax domeny `memory_clk` obejmuje ścieżki wewnętrzne, nie dowodzi timingu
interfejsu SDRAM.** Raport nie znajduje ścieżek dla przesuniętego
`memory_pll/CLKOUTP`, a porty SDRAM nie mają constraints opóźnień wejścia
i wyjścia. Brakuje wiarygodnych danych timingowych konkretnej pamięci SiP
oraz kompletnego modelu ścieżek do wyprowadzeń wewnętrznych. Należy uzyskać
specyfikację producenta i przeprowadzić analizę setup/hold oraz odczytu
względem rzeczywistego zegara pamięci, bez zgadywania wartości ani false
paths. Sam test sprzętowy nie zastąpi tej analizy. Raport nie obejmuje też
w pełni ścieżek serializera HDMI i asynchronicznych CDC.

Gowin zgłasza PR1014 dla ogólnego routingu `clk_d`; EX3791 dla ucięcia
wyniku inkrementacji 15-bitowego licznika inicjalizacji upstream (próg
5400 mieści się w 15 bitach), oraz EX3073 dla niepodłączonych portów
`packet_pending`, wyjść PLL i `contour_x`. Oba PLL i wszystkie zasoby LW są
zajęte. Trzy próby nextpnr seed 1–3 na osobnej netliście Yosys zatrzymały
się przed placementem: `Unconstrained IO:tmds_d_n_OBUF_O_2`; nie istnieje
wynik po routingu ani najgorszy seed. Yosys dodatkowo ostrzega o ograniczonej
obsłudze tristate. Nie osłabiono constraintu piksela.

## Dalsze kroki sprzętowe

Po uzupełnieniu constraints i analizie timingu należy ręcznie sprawdzić
inicjalizację, pełny autotest i retencję na płytce, obraz HDMI, obie
prędkości UART oraz zachowanie po zimnym starcie i przy błędzie pamięci.
Następnie można zaprojektować arbitraż oraz CDC/FIFO dla odczytu linii
wodospadu; aktualny interfejs bajtowy nie gwarantuje przepustowości obrazu.
