# Audyt BSRAM — Tang Nano 20K

Data pomiaru: 2026-12-08. Wersja projektu: `cc0672f0f4213fc5893e7a0a11275ba485d22bf4`.
Urządzenie: GW2AR-LV18QN88C8/I7. Audyt nie zmienia RTL ani architektury.

## Wnioski

1. **Potwierdzone:** implementacja Gowin zajmuje **46/46 BSRAM**: 44 pROM
   dla `picture/logo/logo_rom` i 2 SDPB dla bufora linii logo i bufora
   widma. Netlista Gowin po routingu pokazuje 44 pROM w organizacji
   16384 × 1; 14 z nich obejmuje tylko ostatnie 3047 słów logo.
2. **Potwierdzone:** pamięć widma już mieści oba banki po 1024 bajty w jednym
   bloku. Tekst i payload widma zajmują SSRAM, nie BSRAM. Glify są powieloną
   logiką, a nie potwierdzonymi konsumentami BSRAM.
3. **Hipoteza:** przepakowanie ostatniego zakresu logo do czterech bloków
   4096 × 4 zamiast 14 jednobitowych mogłoby zaoszczędzić **10 BSRAM**.
   Niezależna synteza Yosys mapuje cały ROM na 32 SPX9; to **nie** jest wynik
   Gowin ani dowód poprawnego routingu i timingu. Obie liczby są celami
   eksperymentów, nie osiągniętymi oszczędnościami.
4. Pozostałe dwa BSRAM są istotne funkcjonalnie. Ich usunięcie za pomocą LUT
   lub FF może kosztować dużo zasobów i pogorszyć timing; nie jest priorytetem.

## Metoda i zakres dowodów

Wykonano kopię plików projektu do izolowanego katalogu sesji, bez kopiowania
starych wyników `build` i `impl`. W kopii uruchomiono niezmienione
`.\build.ps1`, czyli Gowin Designer V1.9.11.03 Education, `run all`,
`place_option=2`, `route_option=2`, z projektowym SDC. Pomiary poniżej
pochodzą z **końcowego routingu**, nie z estymaty po placement. Kod i assety
w kopii były takie same jak w repozytorium; SHA-256 `logo.mem`:
`5254a7d8fe8145d7590f5db0499eb74b10d4f39733283efce0a27ef34a6db103`.

Wykonano też niezależne `read_verilog` plików Verilog z projektu oraz
`synth_gowin -family gw2a -top top -json` w Yosys. To inny syntezator: jego netlista pomaga
rozpoznać struktury i porty, ale **nie jest netlistą Gowin** i nie zastępuje
raportu Gowin. Ponieważ Gowin szyfruje syntezowany `.vg`, w drugiej izolowanej
kopii wykonano taki sam build z dodatkowym `set_option
-gen_verilog_sim_netlist 1`. Gowin wygenerował czytelną netlistę `.vo` po
routingu. Liczby zasobów, Fmax, najgorsze slacki i plik `timing_paths` są
identyczne z baseline; pliki `.fs` mają różne hashe, więc nie stwierdzono
ich binarnej identyczności. Przypisania i parametry prymitywów poniżej
pochodzą z eksportu `.vo`; wyniki czasowe z oryginalnego baseline.

Pliki dowodowe w lokalnym katalogu sesji (nie są częścią repozytorium):

- `gowin-build.log`, `simulations.log`, `python-tests.log`;
- `baseline\impl\gwsynthesis\TangHDMIRadioTerm_syn.rpt.html` oraz
  `TangHDMIRadioTerm_syn_rsc.xml`;
- `baseline\impl\pnr\TangHDMIRadioTerm.rpt.txt`,
  `TangHDMIRadioTerm_tr_content.html` i `TangHDMIRadioTerm.timing_paths`;
- `netlist-export\impl\pnr\TangHDMIRadioTerm.vo` i `gowin-export.log`;
- niezależne `yosys-gw2a.log` i `audit-yosys-gw2a.json`.

## Baseline: testy i zasoby

`.\simulate.ps1`: **11/11 PASS**, w tym UART 3 Mbaud, protokoły i CRC,
kompozycja i wyrównanie wideo, aktualizacje vblank, tekst widma, bufor widma,
top, EDID oraz CDC konfiguracji głównej i reset. Dodatkowo
`python -m unittest -v test_generate_logo`: **3/3 PASS**. Symulacja EDID
testuje moduł, który nie jest podłączony do aktualnego top.

| Zasób | Po routingu |
|---|---:|
| BSRAM | 46/46 (100%): 44 pROM, 2 SDPB |
| SSRAM | 39 RAM16 |
| LUT | 6918 |
| ALU | 663 |
| Logika łącznie | 7815/20736 (38%, według raportu Gowin) |
| Rejestry | 5168/15750 (33%): 5166 logicznych FF, 2 I/O FF |
| Latch | 0 |
| CLS | 6246/10368 (61%) |
| I/O | 12/66 portów; 8 buforów |
| IOLOGIC | 6/121, w tym 3 OSER10 |
| PRIMARY / LW | 4/8 / 8/8 |
| CLKDIV / rPLL | 1/8 / 1/2 |

W syntezie SSRAM to 26 jawnych `RAM16SDP4` i 13 `RAM16S4`.
Wyniki syntezy i końcowego routingu mogą różnić się liczbą LUT/ALU;
nie należy ich sumować ani mieszać.

## Baseline: STA po routingu

Model setup: slow, 0,95 V, 85°C C8/I7; hold: fast, 1,05 V, 0°C C8/I7.
SDC definiuje `clk` 27 MHz i `pixel_clk` 74,250 MHz jako asynchroniczne
grupy. Liczba ścieżek analizowanych: 12323; endpointów: 12768.

| Zegar w raporcie | Wymagana częstotliwość | Fmax | WNS setup | TNS setup | WNS hold | TNS hold |
|---|---:|---:|---:|---:|---:|---:|
| `clk` | 27,000 MHz | 84,260 MHz | nie podano osobno | 0 ns | +0,074 ns | 0 ns |
| `pixel_clk` | 74,250 MHz | 84,470 MHz | +1,630 ns | 0 ns | +0,198 ns | 0 ns |
| `pll/CLKOUT.default_gen_clk` | 371,250 MHz | brak ścieżek | brak danych | 0* | brak danych | 0* |
| `pll/CLKOUTP.default_gen_clk` | 371,250 MHz | brak ścieżek | brak danych | 0* | brak danych | 0* |
| `pll/CLKOUTD.default_gen_clk` | 185,625 MHz | brak ścieżek | brak danych | 0* | brak danych | 0* |
| `pll/CLKOUTD3.default_gen_clk` | 123,750 MHz | brak ścieżek | brak danych | 0* | brak danych | 0* |

`*` Raport podaje TNS zero i zero naruszonych endpointów, ale jednocześnie
brak ścieżek do wyznaczenia Fmax. Nie oznacza to zweryfikowania tych domen.
`CLKOUT` napędza `serial_clk` 371,25 MHz dla OSER10 i wejścia CLKDIV; inne
automatyczne zegary PLL są wymienione w raporcie, nie są deklaracją, że
wszystkie są użyte przez projekt.

Tabela Gowin zawiera 25 najgorszych ścieżek setup globalnie, wszystkie
w `pixel_clk`, dlatego bezpośrednio raportowany WNS setup samego `clk` nie
jest dostępny. Z okresu i zaokrąglonego Fmax można uzyskać orientacyjnie
25,17 ns, lecz **nie jest to odczytany WNS**. W raporcie hold najgorsza
ścieżka `pixel_clk` występuje jako trzecia. Globalny WNS setup to +1,630 ns
(`picture/logo/rom_address_5_s0/Q` → `picture/logo/logo_rom_s32907/D`,
opóźnienie danych 11,803 ns); globalny WNS hold to +0,074 ns
(`spectrum/write_data_5_s0/Q` → `spectrum_bram/.../DI[5]`).
Raport nie pokazuje naruszeń setup ani hold dla analizowanych endpointów.

**Ograniczenia:** projekt nie opisuje w pełni wygenerowanego zegara CLKDIV,
zależności serializera, wszystkich endpointów nieobjętych constraintami ani
bundled-data CDC; istniejące grupy asynchroniczne nie dowodzą bezpieczeństwa
CDC. `PR1014` ostrzega o ogólnym routingu `clk_d`. Synteza zgłasza też
768 `EX2565`, 6 `EX3073` i 1 `EX3041`. Jeden przebieg nie dowodzi
odporności timingu na różne seed/y; porównywanie przyszłych zmian wymaga
końcowego routingu, a nie osłabienia 74,25 MHz.

## Inwentaryzacja pamięci

W tabeli `N × W` oznacza głębokość × szerokość. Bity to rozmiar logiczny
przed optymalizacją, nie koniecznie liczba unikatowych lub przechowywanych
bitów po syntezie. `R/W` oznacza porty logiczne; ich zegary są ważniejsze
niż sama liczba banków w RTL. Ścieżki instancji są względem `top`.

| Instancja / obiekt | Przeznaczenie, organizacja, bity | Gowin BSRAM i inne mapowanie |
|---|---|---|
| `picture/logo/logo_rom` ([RTL](../logo_renderer.v)) | RLE logo; 35815 × 16 = 573040 bitów; synchroniczny odczyt, inicjalizowany ROM: 750 wskaźników wierszy i 35065 kodów serii | **44 pROM**, wszystkie `BIT_WIDTH=1`; 2 dodatkowe płaszczyzny pierwszego zakresu mapowane do LUT/FF. Szczegóły poniżej. |
| `picture/logo/line_pixels` | Podwójny bufor linii; 2048 × 6 = 12288 bitów; osobny zapis i odczyt synchroniczny w `pixel_clk`, bank 1024 pozycji | **1 SDPB**, potwierdzone nazwą w ścieżkach hold. 75% względem 16384 bitów danych, albo 66,7% względem 18432 surowych bitów. |
| `spectrum_bram/memory` ([RTL](../spectrum_buffer.v)) | Dwa banki × 1024 × 8 = 16384 bitów; zapis `clk`, odczyt `pixel_clk`, niezależne adresy i handshake właściciela | **1 SDPB**, potwierdzone nazwą w ścieżkach hold. 100% względem 16384 bitów danych, 88,9% względem 18432 surowych bitów. |
| `picture/logo/palette` | 64 × 24 = 1536 bitów; stała paleta RGB, asynchroniczny odczyt | **0 BSRAM**: wszystkie 44 pROM i jeden SDPB modułu logo przypisano innym obiektom w netliście Gowin. Yosys również mapuje paletę do logiki. |
| `picture/main_text_store` ([RTL](../main_text_memory.v)) | 4 tablice 16 × 8 = 512 bitów: znak i kolor callsign, frequency, alert; jeden zegar, osobne adresy odczytu | **0 BSRAM**, 8 `RAM16SDP4`; dwa prymitywy 16 × 4 na tablicę. |
| `picture/spectrum_text_store` ([RTL](../spectrum_text_memory.v)) | 64 × 8 = 512 bitów; cztery obszary po 16 znaków, oddzielne adresy R/W; wyjście rejestrowane | **0 BSRAM**, 8 `RAM16SDP4`. |
| `spectrum/payload_memory` ([RTL](../spectrum_payload_memory.v)) | 80 × 8 = 640 bitów, 5 banków po 16; osobne adresy R/W, zegar `clk`; A5 payload do 68 bajtów | **0 BSRAM**, 10 `RAM16SDP4`; logicznie maksymalnie 68 × 8 = 544 bitów payload, ostatnie 12 adresów są nadmiarowe względem limitu protokołu. |
| `protocol/payload` ([RTL](../callsign_protocol.v)) | 16 × 8 = 128 bitów, bufor ramki z jednoczesnym równoległym dostępem do bajtów | **0 BSRAM** w hierarchii Gowin `protocol`; logika/rejestry, niezależna netlista potwierdza rejestry i logikę. |
| `picture/callsign_text`, `frequency_text`, `alert_text` ([RTL](../text_renderer.v)); `picture/spectrum_text` ([RTL](../spectrum_text_renderer.v)) | Cztery logiczne dekodery bitmapowych glifów 5 × 7 bitów/znak; niezależne znaki, wiersze i kolumny. Frequency/alert mają rozszerzenia małych liter. | **0 BSRAM** w hierarchii Gowin; logika LUT. Yosys wykrywa logiczne ROM-y `case`, ale mapuje je do logiki. Współdzielenie źródła funkcji nie oznacza fizycznego współdzielenia odczytów. |
| `picture/box` | Stałe tablice/`case` geometrii narożników | **0 BSRAM** w hierarchii Gowin; Yosys mapuje logiczne ROM-y do logiki. |
| Rejestry stanu/snapshot konfiguracji w `top`, `spectrum`, `picture` | Szerokie dane i toggle/ACK, m.in. tekst i parametry widma; rejestry przed publikacją i w domenie pikseli | Nie są osobnymi BSRAM: hierarchia Gowin przypisuje BSRAM tylko modułom logo i `spectrum_bram`. Różne kopie pełnią role pracy, stabilnego snapshotu i commit; nie zakładać, że są zbędne. |
| Tablice opóźnień w `video` i pipeline logo/widma | Wyrównanie RGB, aktywności, koloru i współrzędnych | **0 BSRAM**. Eksport Gowin pokazuje 13 dodatkowych `RAM16S4`: 7 `picture/alert_d...`, 3 `picture/logo/logo_x_s2...` i 3 `picture/spectrum/y_s1...`; są to struktury wnioskowane dla opóźnień, oprócz 26 jawnych `RAM16SDP4`. |
| `edid_reader/edid` | 128 × 8 = 1024 bity w nieinstancjonowanym module | **0 w bieżącym top**: pliku nie ma na liście syntezy projektu; osobna symulacja nie oznacza jego obecności w FPGA. |

### Rozkład fizyczny ROM logo

| Zakres adresów | Logiczne słowa | pROM 16384 × 1 | Wykorzystanie adresów tych pROM | Pozostałe bity |
|---|---:|---:|---:|---|
| 0–16383 | 16384 | 14: `..._0_2_s`–`..._0_15_s` | 100% | Bity 0 i 1 realizowane w logice LUT i rejestrach; dane nie są stałe. |
| 16384–32767 | 16384 | 16: `..._1_0_s`–`..._1_15_s` | 100% | — |
| 32768–35814 | 3047 | 14: `..._2_0_s`–`..._2_13_s` | 18,6% | Bity 14 i 15 danych są w tym zakresie stale zerowe. |

Nazwy mają prefiks `picture/logo/logo_rom_logo_rom` i wskazane sufiksy.
Prymitywy otrzymują 14 młodszych bitów adresu, a dwa starsze wybierają
zakres przez `CE`. Dwie płaszczyzny LUT pierwszego zakresu prowadzą do
rejestrów `logo_rom_s32907` i `logo_rom_s32906`; pierwszy z nich jest celem
najgorszej ścieżki setup. Nie jest to dowód, że przeniesienie ich do BSRAM
automatycznie poprawi timing.

W zakresie poprawnych adresów pROM obsługują
`30 × 16384 + 14 × 3047 = 534178` pozycji bitowych, czyli **74,1%**
`44 × 16384 = 720896` nominalnych bitów danych pROM. Same końcowe pROM
mają 186718 nieużywanych pozycji adresowych. Są to obliczenia wykorzystania
adresowanej pojemności z netlisty i `logo.mem`, a nie liczby niezerowych
bitów. Pozostałe `2 × 16384` logicznych bitów pierwszego zakresu są w logice,
a `2 × 3047` ostatniego zakresu to stałe zera. Względem surowych
44 × 18432 bitów fizycznych stosunek wynosi 65,9%.

Różnice pojemności: dla dwóch SDPB wartości tabeli to stosunek rozmiaru
logicznego do pojemności bloku, nie pomiar bitów odczytanych w każdej klatce.
W buforze logo bank ma 1024 miejsca, ale wyświetlane rozmiary to najwyżej
600 i 150 pikseli; dwa banki po 600 wymagają logicznie 7200 bitów. To nie
oznacza automatycznej oszczędności całego bloku.

Użyteczne dane o logo: 29706 serii dla rozmiaru 600 i 5359 dla 150; wszystkie
64 indeksy koloru występują. Maksymalna długość serii to 600. Wskaźniki
dochodzą do 35814, więc obecnych adresów nie można po prostu obciąć do
15 bitów. Potwierdzoną przyczyną kosztu jest podział na jednobitowe płaszczyzny
16384 adresów, zwłaszcza w częściowym ostatnim zakresie. Netlista nie wskazuje
powielenia tych pROM między rendererami; nie wyklucza to innych powieleń
logiki ani nie dowodzi optymalności syntezy.

## Kandydaci, uszeregowani według potencjału i ryzyka

Oszczędności poniżej nie są addytywne. `0–N` oznacza cel eksperymentu,
nie gwarancję. Każdy wariant ma zachować wszystkie dane, wygląd i zachowanie.

| Priorytet / wariant | Szacowana zmiana BSRAM | LUT/FF i timing | Ryzyko i warunek |
|---|---:|---|---|
| 1. Zbadać inne mapowanie całego ROM logo przy zachowaniu tego samego strumienia danych | **0–12** | LUT/FF mogą wzrosnąć lub spaść; multipleksery banków i krytyczna ścieżka mogą się pogorszyć | Średnie–wysokie. 12 wynika wyłącznie z 44 pROM Gowin vs 32 SPX9 Yosys GW2A; inny syntezator i inne mapowanie nie gwarantują równoważności ani sukcesu Gowin. |
| 2. Przepakować wyłącznie ostatni zakres ROM logo: 3047 × 14 zamiast 14 płaszczyzn 16384 × 1 | **0–10** | Dodatkowe dekodowanie i mux; LUT/FF i timing wymagają pomiaru | Średnie–wysokie. Pojemnościowo mieszczą się cztery bloki 4096 × 4 zamiast 14; vendorowy model pROM dopuszcza `BIT_WIDTH=4`. To projekt eksperymentu, nie zweryfikowane mapowanie Gowin. Zachować pozostałe zakresy, zera bitów 14–15, inicjalizację i latencję. |
| 3. Bezstratne przeorganizowanie/kodowanie serii logo i wskaźników, z pakowaniem kilku kodów w natywne słowa | **0–kilkanaście**, bez potwierdzonej liczby | Więcej logiki unpackera, liczników i FF; możliwe zmniejszenie lub wzrost multiplekserów adresowych; ryzyko w krytycznej ścieżce logo | Wysokie. Hipoteza na danych: podział serii na długości 1–64 daje 37406 kodów 12-bitowych; z 750 × 16 bitami wskaźników to 460872 bitów informacji, przed wyrównaniem, metadanymi i organizacją portów. To nie jest liczba fizycznych bloków. Należy udowodnić odczyt z wymaganą przepustowością, limit 16-bitowych lub odpowiednio poszerzonych wskaźników i ukończenie każdej linii przed następną. |
| 4. Spakować bufor linii logo razem z inną pamięcią | **0–1** | Dodatkowa logika adresów, mux/enable i być może FF; potencjalnie dłuższa ścieżka pikselowa | Wysokie: bufor już wymaga równoczesnego odczytu i zapisu; ROM także jest czytany podczas dekodowania. Mniej niż 1024 użytych pikseli/bank nie zwalnia fizycznego bloku. Upakowanie możliwe tylko po dowodzie braku konfliktów portów i bez zmiany widocznego czasu. |
| 5. Przenieść bufor linii logo do SSRAM/LUT/FF | **0–1** | Teoretycznie 12288 bitów = 192 prymitywy 16 × 4 przed dekoderami/muxami; koszt LUT, trasowania i ewentualnych FF istotny | Wysokie. To zamiana BSRAM na logikę, nie darmowa optymalizacja; porty, pipeline i wszystkie skale muszą pozostać bez zmian. |
| 6. Pakować albo współdzielić bufor widma z inną pamięcią | **0** oczekiwane | Dodatkowe mux/CDC mogą pogorszyć LUT, FF i timing | Bardzo wysokie i niezalecane: jeden BSRAM jest już pełny przy 1024 próbkach × 8 bitów × 2 banki. Jednoczesny UART-write/pixel-read i atomowy swap wykluczają proste współdzielenie portów. Przeniesienie całości do SSRAM to co najmniej 256 RAM16SDP4 dla samych 16384 bitów, bez muxów; nie zaleca się. |
| 7. Łączyć dekodery czcionek lub przenieść tablice do ROM | **0** oczekiwane | Potencjalnie mniej LUT przy współdzieleniu; BSRAM-ROM może przeciwnie zwiększyć zużycie; dodatkowy mux/etap może kosztować FF i slack | Wysokie: odczyty niezależnych regionów mogą przypadać na ten sam cykl, a warianty glifów różnią się. Współdzielenie jest dopuszczalne tylko z dowodem harmonogramu/portów i zachowaniem pipeline; samo scalenie funkcji RTL nie redukuje zasobów. |
| 8. Tekst/payload/config: obcięcie nadmiaru, scalanie rejestrów lub małych RAM | **0** oczekiwane | Możliwa oszczędność części SSRAM/LUT/FF albo koszt muxów; timing kopii tekstu jest już bliski krytycznemu | Średnie–wysokie. Payload potrzebuje 68 bajtów, więc pięć banków po 16 nadal wymaga 10 RAM16SDP4; usunięcie 12 nieużywanych adresów samo nie zwalnia bloku. Równoległe adresy tekstu, vblank i stabilne snapshoty CDC ograniczają pakowanie. |
| 9. Proste stałe tablice jako logika kombinacyjna | **0** potwierdzone w obecnym buildzie | Aktualne glify, box i paleta już mają logikę co najmniej w Yosys; dalsze zmiany mogą zwiększyć LUT i głębokość | Niskie dla samej analizy, średnie dla implementacji. Nie przedstawiać tego jako oszczędności BSRAM bez dowodu z Gowin. |

Przy obecnym dekoderze logo największy wiersz ma 187 serii i 600 pikseli;
po przykładowym podziale na długości ≤64 ma 189 serii. `600 + 189 = 789`
jest jedynie dolnym składnikiem budżetu pracy, nie pełnym czasem dekodowania:
należy doliczyć stany odczytu, wskaźnik, przeskoki i opóźnienia nowego
formatu. Dostępnych jest 1650 taktów na pełną linię 720p, lecz nie wolno
zakładać, że cały ten budżet jest zawsze dostępny bez sprawdzenia FSM.

## Kolejność przyszłych, niezależnie ocenianych etapów

1. Uzyskać osobne raporty setup/hold dla każdej domeny oraz endpointów
   nieobjętych analizą, bez ukrywania ścieżek i bez zmiany częstotliwości.
   Zachować obecny baseline oraz porównywalną konfigurację.
2. Eksperyment mapowania niezmienionego ROM logo, zaczynając od częściowego
   ostatniego zakresu. Porównać liczbę pROM,
   LUT, FF i wyniki po routingu; sprawdzić pełną zawartość obu obrazów.
3. Niezależnie prototypować bezstratny format logo. Porównać ze stanem po
   etapie 2 i z baseline, a nie sumować szacunków; przeprowadzić porównanie
   wszystkich pikseli i dowód przepustowości każdej linii.
4. Dopiero jeśli wymagane są dalsze oszczędności, oddzielnie zmierzyć
   wariant bufora linii; nie naruszać wymagań podwójnego buforowania.
5. Osobno ocenić SSRAM i czcionki jako zadanie optymalizacji logiki, nie
   obiecywać oszczędności BSRAM. Bufor widma pozostawić bez zmian, chyba że
   wiarygodny eksperyment wykaże korzystny bilans pozostałych zasobów.

Po każdej przyszłej zmianie sprzętowej: wszystkie symulacje i testy generatora,
porównanie obrazów, pełne `.\build.ps1` i STA setup/hold po routingu.
Zmiany w ścieżce pikselowej wymagają kilku seedów nextpnr, oceny najgorszego
seeda oraz osobnego vendorowego P&R. Konieczne są testy CDC, atomowego
przełączenia banków, utraty LOCK/resetu, kolejnych pełnych ramek UART oraz
zgodności protokołu; analiza STA nie zastępuje tych testów. Należy zachować
1280 × 720/60 Hz, wszystkie 1024 próbki × 8 bitów, UART 3 Mbaud, wygląd,
bezpieczeństwo CDC i wyrównanie wideo/TMDS.
