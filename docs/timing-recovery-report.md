# Odzyskanie marginesu timingowego

## Metoda

Porównano istniejące raporty po routingu dla commita przed poprawką fontu
(`c478751`) i po niej (`af1aece`), a następnie wykonano pięć pełnych buildów
Gowin EDA V1.9.11.03 Education dla układu GW2AR-18C. Nie zmieniano SDC,
częstotliwości zegarów ani PLL. `clk` i `memory_clk` mają wymaganie 27 MHz,
a `pixel_clk` 74,250 MHz. Fmax i slacki pochodzą z raportów końcowych po
routingu, nie z estymat po placement.

W tabeli WNS oznacza najgorszy slack ze szczegółowego globalnego raportu
`report_timing`, a TNS to suma ujemnych slacków raportowana przez Gowin.
Setup i hold TNS wynoszą 0 ns dla każdej z trzech analizowanych domen we
wszystkich wierszach.

| Wariant | Zmiana względem poprzedniego wariantu | `clk` MHz | `pixel_clk` MHz | `memory_clk` MHz | Setup WNS/TNS ns | Hold WNS/TNS ns | Logic | Rejestry | BSRAM |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| Przed poprawką `+` | Zachowany raport `c478751` | 61,914 | 81,567 | 102,625 | +1,208 / 0 | +0,074 / 0 | 11307 | 7536 | 44 |
| Baseline | Zachowany raport `af1aece` | 66,537 | 75,960 | 99,598 | +0,303 / 0 | +0,074 / 0 | 10993 | 7533 | 44 |
| 1 | Baseline; `route_option=1` zamiast 2 | 67,261 | 74,858 | 104,119 | +0,110 / 0 | +0,074 / 0 | 10993 | 7533 | 44 |
| 2 | Powrót do `route_option=2`; uproszczenie warunku linii panelu | 66,171 | 84,080 | 116,536 | +1,575 / 0 | +0,074 / 0 | 11124 | 7536 | 44 |
| 3 | Wariant 2; `route_option=1` | 69,233 | 79,431 | 112,503 | +0,879 / 0 | +0,074 / 0 | 11124 | 7536 | 44 |
| 4 | Wariant 2; `place_option=1` zamiast 2 | 66,171 | 84,080 | 116,536 | +1,575 / 0 | +0,074 / 0 | 11124 | 7536 | 44 |
| 5 | Wariant 2; `route_maxfan=16` zamiast domyślnego 23 | 66,171 | 84,080 | 116,536 | +1,575 / 0 | +0,074 / 0 | 11124 | 7536 | 44 |

Warianty 4 i 5 dały identyczne podane metryki jak wariant 2; nie dowodzi
to identyczności bitstreamów. Wybrano wariant 2, który nie wymaga zmiany
istniejącej konfiguracji buildu. W stosunku do baseline przyrost logic
wynosi 131, rejestrów 3, a BSRAM pozostaje bez zmian. Pixel Fmax wzrósł
o 8,120 MHz i przekroczył wynik sprzed poprawki bitmapy o 2,513 MHz.
Cel minimum został osiągnięty; 85 i 90 MHz nie zostały osiągnięte.

## Ścieżki krytyczne

| Wariant | Najgorsza ścieżka setup: początek → koniec | Poziomy | Logika / routing / tC2Q |
|---|---|---:|---|
| Przed poprawką `+` | `picture/timing/x_2_s0/Q` → `picture/spectrum_text_store/read_data_7_s0/D` | 11 | 4,433 ns (36,262%) / 7,560 ns (61,840%) / 0,232 ns |
| Baseline | `status_panel_memory/descriptor_41_s0/Q` → `picture/status_panel/line_memory[14].memory/WRE` | 12 | 4,732 ns (36,039%) / 8,166 ns (62,194%) / 0,232 ns |
| 1 | `status_panel_memory/descriptor_27_s0/Q` → `picture/status_panel/line_memory[12].memory/WRE` | 13 | 5,279 ns (39,622%) / 7,813 ns (58,636%) / 0,232 ns |
| 2 | `picture/timing/x_1_s0/Q` → `picture/spectrum_text_store/read_data_5_s0/D` | 12 | 4,867 ns (41,043%) / 6,759 ns (57,001%) / 0,232 ns |
| 3 | `picture/timing/x_1_s0/Q` → `picture/spectrum_text_store/read_data_5_s0/D` | 12 | 5,779 ns (46,031%) / 6,543 ns (52,121%) / 0,232 ns |
| 4 | Jak wariant 2 | 12 | Jak wariant 2 |
| 5 | Jak wariant 2 | 12 | Jak wariant 2 |

Przed poprawką bitmapy krytyczny był tor adresu i odczytu tekstu widma.
Po niej najgorsza ścieżka prowadziła przez arytmetykę wysokości i zakresu
obiektu statusu do sygnału zapisu 16 lokalnych RAM. Nie prowadziła przez
dekoder bitmapy plusa. Zmiana syntezowanej stałej zmieniła mapowanie i
rozmieszczenie projektu, ale bez zachowanej netlisty sprzed poprawki nie
można ustalić dokładnej przyczyny spadku logic o 314 elementów. Sam
wynik nie dowodzi, że bitmapa była logiczną przyczyną ścieżki krytycznej.

Zmiana RTL zastępuje `y < object_y + height` równoważnym porównaniem
`y - object_y < height` po sprawdzeniu `y >= object_y`. Odjęcie pozycji
jest współdzielone z wyborem wiersza glifu. Szerokość pośrednia wynosi
13 bitów; maksymalna wysokość 7 × 255 i suma z 12-bitowym `object_y`
mieszczą się w 13 bitach. Nie zmieniono cyklu przygotowania linii,
organizacji RAM ani latencji. Po zmianie krytyczna ścieżka znów przebiega
przez tekst widma.

Najgorszy globalny hold WNS dla obu baseline i wszystkich pięciu buildów
wynosi +0,074 ns. W baseline i wariantach 1–5 ścieżka prowadzi z rejestru
koloru logo do jego pamięci linii; przed poprawką plusa prowadziła z
rejestru danych widma do BSRAM.

## Ostrzeżenia i ograniczenia

Każdy z pięciu buildów zgłosił te same cztery ostrzeżenia EX3073
(niepodłączone porty), cztery EX3791 (obcięcie szerokości wyrażeń) oraz
PR1014 (`clk_d` korzysta z ogólnego routingu zegara). Nie stwierdzono
nowych kategorii ostrzeżeń. Gowin nie raportuje Fmax dla automatycznie
generowanych zegarów PLL bez ścieżek; zerowy TNS dla nich nie stanowi
dowodu ich timingu. Fizyczny interfejs SDRAM i szybki zegar serializacji
nie są w pełni zweryfikowane przez te wyniki.

Oficjalna pomoc `set_option` tej wersji nie udostępnia parametru seed;
nie przeprowadzano prób z alternatywnymi narzędziami. Warianty 1, 3, 4
i 5 odrzucono na rzecz wariantu 2. Bitstream wariantu 2 przywrócono jako
`build/radio_callsign.fs`; pliki robocze `impl` pochodzą z ostatniego
eksperymentalnego buildu 5 i nie są jego raportem.

## Symulacja

Po zmianie RTL wykonano test renderera panelu i test zintegrowanego toru
wideo panelu. Test renderera obejmuje niezależny model wszystkich 35
pikseli plusa, dostępne skale oraz 448 kombinacji granicznych położenia
i skali dla warunku przynależności do linii. Dla wybranego wariantu
uruchomiono pełne `simulate.ps1`.
