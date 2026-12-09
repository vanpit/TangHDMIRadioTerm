# Analiza ostrzeżeń buildu po refaktoryzacji BSRAM

Zakres: `refactor/bsram-optimization`, punkt bazowy `45802a9`
(`Optimize logo ROM block RAM mapping`). Porównano build bazowy z buildem po
zmianie interfejsu renderera tekstu. Osobno wykonano dwa próbne buildy z
`CLOCK_LOC` dla zegara pikseli; constraints próbne usunięto z końcowego drzewa.
Nie programowano FPGA ani nie publikowano release.

## Przyczyna i poprawka `EX2565`

W bazowym buildzie Gowin zgłaszał niepodłączone wejścia `text[127:0]` i
`colors[127:0]` przy każdej z trzech instancji produkcyjnej
`text_renderer` w `video.v` (linie 449, 464 i 479). Były to pozostałości
kompatybilnego, szerokiego interfejsu starej ścieżki renderowania. Instancje
produkcyjne już wybierały znak i kolor we wcześniejszym etapie i przekazywały
rendererowi tylko `text_char[7:0]` oraz `text_color[7:0]`. Szerokie porty nie
miały wpływu na obraz; przy stałym parametrze `MAIN_MEMORY=1` nie były
używane, ale pozostawały wejściami modułu.

Usunięto nieużywane porty oraz parametr `MAIN_MEMORY`; renderer korzysta teraz
wyłącznie z wąskich wejść. Test porównawczy zachował szeroki model referencyjny
w wrapperze testowym, który wybiera 8-bitowy znak i kolor przed podaniem ich
do rendererowego potoku. Istniejące testy potwierdzają identyczne piksele i
latencję, w tym 13 porównań renderera tekstu widma. Paleta i wartości kolorów
pozostały bez zmian.

W tym samym module poszerzono stałą `1` w obliczeniu `phase_last` z 4 do
5 bitów. Dla skali o przesunięciu 4 wynik pozostaje równy `4'hf`, ale Gowin
nie zgłasza już ostrzeżenia EX3041 o przesunięciu co najmniej szerokości
operandu.

W pełnym logu bazowym było **768 ostrzeżeń EX2565**: po 128 bitów `text` i
`colors` na trzech instancjach. Występowały też trzy ostrzeżenia EX3073 o
niepodłączonym porcie `text` na tych instancjach. Po poprawce wszystkie te
ostrzeżenia zniknęły.

## `PR1014` i droga zegarowa

RTL prowadzi `clk` z pinu 4 do `rPLL`; `CLKOUT` PLL generuje
`serial_clk=371.250 MHz`, a sprzętowy `CLKDIV` z `DIV_MODE("5")` generuje
`pixel_clk=74.250 MHz`. To `CLKDIV.CLKOUT` jest źródłem zegara obrazu i
odpowiada wewnętrznemu aliasowi `clk_d` w raporcie Gowin. Szczegóły ścieżki
timingowej wskazują `divider/CLKOUT`, a raport global clock wymienia zarówno
`clk_d`, jak i `pixel_clk` jako `PRIMARY`. Ostrzeżenie nie dotyczy
bezpośrednio wejściowego zegara 27 MHz ani przypisania pinu 4.

Sprawdzono osobno:

1. `CLOCK_LOC "clk_d" BUFG = CLK;`
2. `CLOCK_LOC "pixel_clk" BUFG = CLK;`

Oba pełne buildy i routingi zakończyły się, ale nadal zgłaszały PR1014;
wykorzystanie zasobów zegarowych i Fmax pozostały takie same. Próby
usunięto. Nie stwierdzono udokumentowanej i zweryfikowanej w narzędziu
metody wymuszenia PCLK dla wyjścia `CLKDIV`. `CLKDIVG` nie jest alternatywą
dla GW2AR-18C według tabeli 5-36 UG286E. Nie zmieniano PLL, wejścia zegara,
resetu, HDMI, UART ani CDC; ostrzeżenie PR1014 pozostaje jawne, a jego
nierozstrzygnięta przyczyna została opisana w
[clock-cdc-audit.md](./clock-cdc-audit.md).

## Porównanie syntezy i routingu

Pomiary po pełnym place-and-route na Gowin V1.9.11.03 Education,
GW2AR-LV18QN88C8/I7. Wartości przed/po są identyczne:

| Parametr | Constraint / punkt bazowy | Po zmianie | Wynik |
|---|---:|---:|---|
| BSRAM | 41 / 46 | 41 / 46 | bez regresji |
| LUT | 4749 | 4749 | bez zmian |
| ALU | 663 | 663 | bez zmian |
| FF logiczne | 4577 | 4577 | bez zmian |
| Rejestry łącznie | 4579 | 4579 | bez zmian |
| SSRAM (RAM16) | 39 | 39 | bez zmian |
| `clk` Fmax | 27.000 MHz → 71.553 MHz | 27.000 MHz → 71.553 MHz | PASS |
| `pixel_clk` Fmax | 74.250 MHz → 98.984 MHz | 74.250 MHz → 98.984 MHz | PASS |
| Setup WNS / TNS | 3.365 ns / 0.000 ns | 3.365 ns / 0.000 ns | bez regresji |
| Hold WNS / TNS | 0.074 ns / 0.000 ns | 0.074 ns / 0.000 ns | bez regresji |
| Skew na najgorszych raportowanych ścieżkach | 0.000 ns | 0.000 ns | bez zmian |
| Fanout `divider/CLKOUT` w raporcie ścieżki | 1707 | 1707 | bez zmian |

Raport zasobów zegarowych po obu stronach: PRIMARY 4/8, LW 8/8,
GCLK_PIN 1/5, CLKDIV 1/8, rPLL 1/2. Raport wskazuje
`clk_d` i `pixel_clk` jako PRIMARY oraz `serial_clk` jako HCLK
`BANK4_BANK5_HCLK0`.

SDC pozostaje bez zmian: zegary bazowe `clk` (37.037 ns) i `pixel_clk`
(13.468 ns) oraz jawna asynchroniczna grupa między nimi. Raport rozpoznaje
wyjścia PLL, ale nie znajduje dla nich ścieżek timingowych do analizy.
Zmiana nie dodaje ani nie usuwa constraints. Nie ma `set_output_delay` dla
portów TMDS; pomiary Fmax/WNS dotyczą ścieżek analizowanych przez obecny
projekt Gowin, nie stanowią osobnej walidacji czasów zewnętrznego odbiornika
HDMI.

## Liczba ostrzeżeń

| Kod | Bazowo | Po zmianie | Uwagi |
|---|---:|---:|---|
| EX2565 | 768 | 0 | `text`/`colors` odłączone w rendererach produkcyjnych |
| EX3073 | 6 | 3 | usunięto trzy ostrzeżenia portu `text`; pozostały `packet_pending`, `CLKOUTP`, `contour_x` |
| EX3041 | 1 | 0 | poszerzono operand stałego przesunięcia w `text_renderer.v` |
| PR1014 | 1 | 1 | wymaga dalszej dokumentacji/analizy ścieżki Gowin `CLKDIV` |
| **Razem** | **776** | **4** | **772 ostrzeżenia mniej** |

Pozostałe trzy ostrzeżenia EX3073 dotyczą nieużywanych portów
`packet_pending`, `CLKOUTP` i `contour_x`; nie są związane z analizowanymi
ścieżkami renderowania ani zegarem i nie zostały zmienione w tym zakresie.

## Weryfikacja

- `.\simulate.ps1`: wszystkie 13 symulacji PASS, zarówno przed zmianą, jak i
  po niej.
- `python -m unittest -v test_generate_logo`: 5/5 PASS.
- `.\build.ps1`: pełna synteza, place-and-route, analiza timingowa i
  generowanie bitstreamu PASS. PR1014 pozostaje.
- `nextpnr` nie jest zainstalowany w środowisku; wieloseedowego przebiegu
  nim nie wykonano. Weryfikacją sprzętową był pełny, docelowy flow Gowin.
- Końcowy raport po routingu: dodatni setup/hold slack, TNS=0, Fmax
  `pixel_clk` 98.984 MHz przy wymaganych 74.250 MHz.
- Urządzenie FPGA nie było programowane.
