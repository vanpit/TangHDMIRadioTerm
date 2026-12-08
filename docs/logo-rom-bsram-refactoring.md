# Refaktoryzacja ROM logo: porównanie wariantów

## Decyzja

Pozostawiono wariant A: pierwszy zakres 32768 słów pozostaje 16-bitowy,
ostatnie maksymalnie 4096 słów podzielono na cztery 4-bitowe pamięci.
Zawartość powstaje deterministycznie z `logo.mem`; wszystkie 16 bitów
ostatniego zakresu są zachowane, także dla przyszłych danych. Dla logo
dłuższego niż 36864 słowa używana jest oryginalna organizacja pojedynczej
pamięci, obsługująca do 65536 słów. Kompresja, paleta, bufor linii i inne
moduły funkcjonalne nie zostały zmienione.

ROM nie ma zewnętrznego enable: przed zmianą odczytywał przy każdym zboczu,
również podczas resetu. W wariancie A nieaktywny bank zatrzymuje swój wynik,
ale zarejestrowany wybór wskazuje wynik banku odczytanego w bieżącym takcie.
Latencja i przepustowość widziane przez dekoder pozostają takie same.

## Wyniki Gowin po routingu

Wszystkie przebiegi używały Gowin Designer V1.9.11.03 Education,
`place_option=2`, `route_option=2` i niezmienionych constraints.
Warianty A i B badano niezależnie; dla inspekcji netlisty włączono jedynie
eksport netlisty symulacyjnej. Wyniki A odpowiadają również końcowemu
`build.ps1`. Baseline pochodzi z [audytu](bsram-audit.md).

| Metryka | Baseline | A: ostatni bank | B: cały ROM 4 × 4 bity |
|---|---:|---:|---:|
| BSRAM | 46/46 | **41/46** | 46/46 |
| pROM / SP / SDPB | 44 / 0 / 2 | 37 / 2 / 2 | 46 / 0 / 0 |
| LUT | 6918 | 4749 | 6090 |
| ALU | 663 | 663 | 663 |
| FF, razem z I/O | 5168 | 4579 | 5183 |
| SSRAM, RAM16 | 39 | 39 | 551 |
| CLS | 6246 | 4855 | 7271 |
| Fmax `pixel_clk`, MHz | 84,470 | 98,984 | 74,260 |
| Fmax `clk`, MHz | 84,260 | 71,553 | 68,789 |
| Globalny WNS setup, ns | +1,630 | +3,365 | +0,002 |
| Globalny WNS hold, ns | +0,074 | +0,074 | +0,219 |
| TNS setup / hold, ns | 0 / 0 | 0 / 0 | 0 / 0 |
| Ścieżki / endpointy analizowane | 12323 / 12768 | 11121 / 11587 | 16922 / 17355 |

W A Fmax domeny `clk` jest niższy niż w baseline, ale nadal przekracza jej
constraint 27 MHz; Fmax domeny pikselowej i globalny setup poprawiły się.
Nie jest to dowód odporności na wszystkie warianty routingu. B nie odzyskuje
BSRAM, znacznie zwiększa SSRAM i CLS oraz pozostawia jedynie 0,002 ns
globalnego zapasu setup, dlatego został odrzucony.

### Rzeczywista organizacja pamięci

Potwierdzono nazwy instancji, szerokości i inicjalizację w eksportowanej
netliście Gowin po routingu:

* Baseline: ROM logo zajmuje 44 pROM `16384 × 1`: 14 w pierwszym,
  16 w drugim i 14 w ostatnim zakresie. Dwie płaszczyzny pierwszego zakresu
  są implementowane w logice. Dwa SDPB zajmują bufor widma i linii logo.
* A: ROM logo zajmuje **36 pROM**: 32 `16384 × 1` dla pierwszych 32768 słów
  oraz cztery `4096 × 4` dla końcowych 3047 słów i paddingu. Ostatni bank
  oszczędza 10 pROM, lecz pierwszy używa dwóch bloków więcej. Ponadto synteza
  umieszcza paletę w jednym pROM `BIT_WIDTH=32` i dwie niezwiązane pamięci
  opóźnień kolorów w SP. W sumie projekt odzyskuje pięć bloków BSRAM.
  Oba bufory linii i widma pozostają SDPB.
* B: 46 pROM `16384 × 1`, wszystkie dla logo, odpowiednio 12, 12, 12 i 10
  bloków dla czterech wycinków. Bufory widma i linii nie mieszczą się już
  w BSRAM i są zrealizowane w RAM16, co tłumaczy duży wzrost SSRAM.

Dla A porównano wartości `INIT_RAM` wszystkich 32 bitowych płaszczyzn
pierwszego zakresu oraz czterech 4-bitowych pamięci ostatniego zakresu ze
źródłowym `logo.mem`; zawartość wszystkich płaszczyzn i padding są zgodne.
Jawne prymitywy nie były potrzebne: synteza wymusiła żądaną geometrię
ostatniego zakresu przez dekompozycję RTL.

## Funkcjonalność i regresja

* Oba eksperymenty porównano dla wszystkich 35815 poprawnych adresów,
  4096 odczytów pseudolosowych, granic banków, kolejnych zmian banku i resetu.
* Dla obu eksperymentów sprawdzono 382500 pikseli dekodowanych z
  oryginalnych danych oraz 750 terminów dekodowania linii, własność banków
  i zgodność cyklową ze starym rendererem. Końcowy test dodatkowo sprawdza,
  że wynik ROM nie zmienia się przed zboczem zegara.
* W końcowym wariancie przetestowano również syntetyczne ROM o długościach
  1000, 32768, 32769, 36864, 36865 i 65536 słów, w tym ustawione bity
  14–15 i przejście na organizację baseline.
* `.\simulate.ps1`: wszystkie 11 dotychczasowych symulacji oraz dwa nowe
  testy równoważności PASS. `python -m unittest test_generate_logo`: 5 PASS,
  w tym testy odtwarzalności, paddingu i odrzucania błędnych assetów.
  `.\build.ps1`: pełna synteza i P&R PASS. Ponowny P&R z eksportem netlisty
  dał ten sam bitstream poza komentarzem z czasem utworzenia.

Test obrazu porównuje każdy zapisany indeks piksela z niezależnym dekoderem
RLE oraz wyjścia renderera cykl po cyklu z referencyjnym bezwarunkowym
odczytem oryginalnej pamięci; sprawdza też, że linia jest gotowa przed
końcem 1650 taktów i zapisywany bank nie jest wyświetlany.

## Zakres STA i ograniczenia

SDC definiuje `clk` 27 MHz oraz `pixel_clk` 74,25 MHz jako asynchroniczne
grupy; nie zmieniono ich częstotliwości ani wyjątków. W A raport wskazuje
zero naruszonych endpointów setup i hold oraz TNS 0 dla obu tych domen.
Globalne WNS setup i hold należą do `pixel_clk`. Raport 25 najgorszych
ścieżek nie podaje osobnych WNS setup ani hold domeny `clk`; brak tych wartości
nie oznacza ich zmierzenia.

Automatyczne zegary PLL (`CLKOUT`, `CLKOUTP`, `CLKOUTD`, `CLKOUTD3`) nie
mają ścieżek pozwalających wyznaczyć Fmax; TNS 0 dla zerowej liczby
analizowanych endpointów nie potwierdza ich timingu. W szczególności nie
jest w pełni objęta analiza zegara 371,25 MHz na `OSER10.FCLK`, relacji
serializera i wyjścia `CLKDIV`. Grupy asynchroniczne nie analizują ścieżek
między `clk` i `pixel_clk`, w tym przejść CDC danych i handshake; reset,
LOCK, pozostałe nieograniczone wejścia/wyjścia i endpointy również nie są
kompletnie rozliczone. Raport nie udostępnia pełnej listy ani liczby tych
endpointów. Ostrzeżenie Gowin PR1014 dotyczące routingu `clk_d` występuje
także w tym przebiegu.

Próby nextpnr-himbaechel 0.10-76 dla seedów 1, 2 i 3 zatrzymały się przed
placementem na nieprzypisanym ujemnym wyjściu LVDS. Jawne przypisanie
ujemnych pinów powoduje konflikt z dodatnimi, a usunięcie dodatkowych
buforów z netlisty Yosys kończy się błędem nieobsługiwanego portu
`TLVDS_OBUF`. Nie ma więc końcowych wyników routingu nextpnr ani najgorszego
seeda; nie zastępują one poprawnego P&R Gowin. Yosys mapuje tę wersję
inaczej niż Gowin i jego liczby bloków nie są wynikiem vendorowym.
Na rzeczywistej płytce nie wykonywano testu obrazu.
