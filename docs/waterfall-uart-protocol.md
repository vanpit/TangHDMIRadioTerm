# Protokół wodospadu SDR dla FTX1Control

## Transport i zgodność

UART 3 000 000 bit/s, 8N1, bez kontroli przepływu. Wszystkie liczby
wielobajtowe są little-endian. Istniejące ramki, identyfikatory i widmo
audio opisuje [protocol.md](protocol.md); nie zmieniono ich znaczenia.
Po resecie FPGA wybrany jest tryb audio, a historia RF jest pusta.
Wodospad wymaga normalnego ekranu ze znakiem wywoławczym; ekran logo
pozostaje bez zmian.

Nowe komendy konfiguracyjne używają istniejącej ramki `A5`/CRC-8:

| Offset | Rozmiar | Pole |
|---:|---:|---|
| 0 | 1 | SOF `A5` |
| 1 | 1 | wersja `01` |
| 2 | 1 | komenda |
| 3 | 1 | długość payloadu |
| 4 | N | payload |
| 4+N | 1 | CRC-8 |

CRC-8: wielomian `07`, init `00`, bez odbicia i XOR końcowego, MSB first,
obejmuje bajty od wersji do końca payloadu, bez `A5`. Maksymalna długość
nowej ramki konfiguracyjnej to **60 bajtów**. Nazwa „ASCII” oznacza tu
istniejącą ramkę A5, nie tekstową linię zakończoną newline.

### `10` — SET_DISPLAY_MODE

Payload 1 bajt, offset 4: `00` = AUDIO_SPECTRUM, `01` = SDR_WATERFALL.
Inne wartości są odrzucane. Zmiana jest zatwierdzana podczas VBlank.
Powrót do audio nie usuwa historii.

### `11` — WATERFALL_OVERLAY

Payload 14 bajtów:

| Offset ramki | Rozmiar | Typ | Znaczenie |
|---:|---:|---|---|
| 4 | 1 | uint8 | bity 0: centrum, 1: lewa granica, 2: prawa granica, 3: wyróżnienie; bity 4–7 muszą być 0 |
| 5 | 1 | uint8 | intensywność wyróżnienia 0–255 |
| 6 | 4 | int32 | pozycja centrum, signed Q16.16 |
| 10 | 4 | int32 | pozycja lewej granicy, signed Q16.16 |
| 14 | 4 | int32 | pozycja prawej granicy, signed Q16.16 |
| 18 | 1 | uint8 | CRC-8 |

Wartość `0` oznacza lewą, `65536` prawą krawędź zakresu; wartości spoza
zakresu są dozwolone. Linia poza zakresem nie jest rysowana. Wyróżnienie
jest przycinane do ekranu; dla odwróconych granic lub pasma całkowicie
poza ekranem nie jest rysowane. Flagi granic nie wyłączają wyróżnienia.
Przy pokryciu linii centrum z granicą widoczne jest białe centrum; granice
są pomarańczowe. Wyróżnienie nie zmienia danych historii.

### `12` — WATERFALL_SCALE

Payload 55 bajtów. Host formatuje trzy etykiety (lewa, środkowa, prawa)
zgodnie z zakresem RF; FPGA nie przelicza częstotliwości.

| Offset ramki | Rozmiar | Typ | Znaczenie |
|---:|---:|---|---|
| 4 | 4 | uint32 | identyfikator zakresu |
| 8 | 1 | uint8 | długość lewej etykiety, 0–16 |
| 9 | 16 | ASCII | lewa etykieta |
| 25 | 1 | uint8 | długość środkowej etykiety, 0–16 |
| 26 | 16 | ASCII | środkowa etykieta |
| 42 | 1 | uint8 | długość prawej etykiety, 0–16 |
| 43 | 16 | ASCII | prawa etykieta |
| 59 | 1 | uint8 | CRC-8 |

Nieużywane bajty tekstu należy wypełnić spacjami. Renderer obsługuje
litery, cyfry, spację, `.`, `,`, `+`, `-`, `/`; pozostałe znaki mogą
wyświetlić się pusto. Zmiana identyfikatora czyści historię atomowo podczas
VBlank. Nadawca **musi** zmienić identyfikator, gdy zmienia się dolna lub
górna częstotliwość zakresu; ponowne wysłanie tego samego identyfikatora
z innym tekstem nie czyści historii.

### `13` — WATERFALL_CLEAR

Payload długości 0. Historia zostaje logicznie wyczyszczona podczas VBlank;
nie jest wymagane zerowanie całej SDRAM.

## `11` — WATERFALL_LINE w COBS/CRC-16

Typ `11` poniżej należy do przestrzeni typów **binarnych** i nie koliduje
z komendą A5 `11` nakładki. Ramka na UART ma postać:

```text
00 COBS(pakiet) 00
```

| Offset przed COBS | Rozmiar | Typ | Znaczenie |
|---:|---:|---|---|
| 0 | 1 | uint8 | wersja `01` |
| 1 | 1 | uint8 | typ `11` |
| 2 | 2 | uint16 | długość payloadu: **1158** |
| 4 | 2 | uint16 | numer sekwencyjny, modulo 65536 |
| 6 | 4 | uint32 | identyfikator zakresu |
| 10 | 2 | uint16 | liczba próbek: **1152** |
| 12 | 1152 | uint8[] | intensywności 0–255, od lewej do prawej |
| 1164 | 2 | uint16 | CRC-16, little-endian |

Pakiet przed COBS ma 1166 bajtów, po COBS najwyżej 1171, a z dwoma
separatorami najwyżej **1173 bajty**. Liczba próbek jest dokładnie równa
szerokości 1152 pikseli; innych długości nie przyjmuje obecna geometria.
FPGA nie interpoluje i nie normalizuje amplitudy. Numer sekwencyjny jest
przyjmowany jako metadane; FPGA nie usuwa duplikatów ani nie rekonstruuje
brakujących linii.

CRC-16/CCITT-FALSE: wielomian `1021`, init `FFFF`, bez odbicia, XOR
końcowy `0000`, MSB first; obliczany od offsetu 0 do 1163 włącznie.
Kontrola `123456789` daje `29B1`. COBS zamienia każdy blok do 254
niezerowych bajtów na bajt kodu (liczba bajtów bloku + 1), a zero
reprezentuje zakończenie bloku; kod `FF` oznacza 254 bajty bez
odtwarzanego zera. Separatory `00` nie należą do CRC ani do danych COBS.

Nieprawidłowa długość, liczba próbek, CRC, wersja lub urwana ramka nie
publikuje linii. Linia ze starym identyfikatorem zakresu jest odrzucana.
Przy zajętym buforze odbiorczym kolejna linia jest odrzucana, nie blokuje
innych komend; nie ma potwierdzenia ani retransmisji UART. W normalnych
warunkach wysyłaj 10–30 linii/s, nie serie bez przerw. Nowa linia pojawia
się u góry dopiero po zapisie do SDRAM i zatwierdzeniu podczas VBlank;
bez poprawnej linii historia nie przesuwa się. Niekompletna ramka jest
porzucana po 100 ms bez bajtu. Komendy należy wysyłać kolejno, nie
wstawiać ich do wnętrza ramki binarnej.

## Inicjalizacja i zmiana zakresu

1. Po starcie lub ponownym połączeniu wyślij znak i pozostałe dotychczasowe
   dane ekranu. W razie potrzeby identyfikuj urządzenie komendą `04`.
2. Wyślij `WATERFALL_SCALE` z nowym identyfikatorem, poczekaj co najmniej
   100 ms, wyślij nakładkę oraz `SET_DISPLAY_MODE=01`.
3. Rozpocznij wysyłanie linii z tym samym identyfikatorem. Po zmianie
   zakresu wyślij nową skalę z innym identyfikatorem i odczekaj 100 ms
   przed pierwszą nową linią.
4. Zmiana samej nakładki nie czyści historii. `SET_DISPLAY_MODE=00` wraca
   do audio bez usuwania historii RF.

Po restarcie FPGA wyślij pełną konfigurację ponownie. Po ponownym otwarciu
portu stan FPGA może być nieznany: wyślij skalę, nakładkę i tryb ponownie;
jeśli potrzebny jest pusty obraz, wyślij także `WATERFALL_CLEAR`. Brak
potwierdzenia nie pozwala hostowi wykryć restartu ani potwierdzić zapisu.

## Kompletne wektory

```text
audio:     A5 01 10 01 00 A1
wodospad:  A5 01 10 01 01 A6
clear:     A5 01 13 00 03
overlay:   A5 01 11 0E 0F 50 00 80 00 00 00 C0 FF FF 00 40 01 00 43
scale:     A5 01 12 37 01 00 00 00 0A 31 34 2E 31 30 30 20 4D 48 7A 20 20 20 20 20 20 0A 31 34 2E 32 30 30 20 4D 48 7A 20 20 20 20 20 20 0A 31 34 2E 33 30 30 20 4D 48 7A 20 20 20 20 20 20 C2
```

Kompletna ramka linii: sekwencja `1`, identyfikator `1`, wszystkie 1152
próbki zero. Dokładna notacja powtórzenia to poniższe bajty, następnie
**1151 bajtów `01`**, następnie końcówka:

```text
00 06 01 11 86 04 01 02 01 01 01 03 80 04
[01 powtórzone 1151 razy]
03 BD F4 00
```

Łącznie 1169 bajtów. CRC przed COBS to `F4BD`.

## Przykład kodowania C# (.NET 6+)

```csharp
using System;
using System.Buffers.Binary;
using System.Collections.Generic;
using System.Text;

public static class WaterfallWire
{
    static byte Crc8(ReadOnlySpan<byte> data)
    {
        byte crc = 0;
        foreach (byte value in data) {
            crc ^= value;
            for (int i = 0; i < 8; i++)
                crc = (byte)(((crc & 0x80) != 0) ? (crc << 1) ^ 0x07 : crc << 1);
        }
        return crc;
    }

    static ushort Crc16(ReadOnlySpan<byte> data)
    {
        ushort crc = 0xffff;
        foreach (byte value in data) {
            crc ^= (ushort)(value << 8);
            for (int i = 0; i < 8; i++)
                crc = (ushort)(((crc & 0x8000) != 0) ? (crc << 1) ^ 0x1021 : crc << 1);
        }
        return crc;
    }

    static byte[] Ascii(byte command, ReadOnlySpan<byte> payload)
    {
        if (payload.Length > 255) throw new ArgumentOutOfRangeException(nameof(payload));
        byte[] frame = new byte[payload.Length + 5];
        frame[0] = 0xa5; frame[1] = 1; frame[2] = command;
        frame[3] = (byte)payload.Length;
        payload.CopyTo(frame.AsSpan(4));
        frame[^1] = Crc8(frame.AsSpan(1, payload.Length + 3));
        return frame;
    }

    static byte[] Cobs(ReadOnlySpan<byte> data)
    {
        var result = new List<byte> { 0 };
        int codeIndex = 0;
        byte code = 1;
        foreach (byte value in data) {
            if (value == 0) {
                result[codeIndex] = code;
                codeIndex = result.Count;
                result.Add(0);
                code = 1;
            } else {
                result.Add(value);
                code++;
                if (code == 255) {
                    result[codeIndex] = code;
                    codeIndex = result.Count;
                    result.Add(0);
                    code = 1;
                }
            }
        }
        result[codeIndex] = code;
        return result.ToArray();
    }

    public static byte[] Mode(bool waterfall) =>
        Ascii(0x10, new byte[] { waterfall ? (byte)1 : (byte)0 });

    public static byte[] Clear() => Ascii(0x13, ReadOnlySpan<byte>.Empty);

    // Positions are signed Q16.16; 0 and 65536 are the range edges.
    public static byte[] Overlay(byte flags, byte strength, int center, int left, int right)
    {
        if ((flags & 0xf0) != 0) throw new ArgumentOutOfRangeException(nameof(flags));
        byte[] payload = new byte[14];
        payload[0] = flags; payload[1] = strength;
        BinaryPrimitives.WriteInt32LittleEndian(payload.AsSpan(2), center);
        BinaryPrimitives.WriteInt32LittleEndian(payload.AsSpan(6), left);
        BinaryPrimitives.WriteInt32LittleEndian(payload.AsSpan(10), right);
        return Ascii(0x11, payload);
    }

    public static byte[] Scale(uint rangeId, string left, string middle, string right)
    {
        byte[] payload = new byte[55];
        BinaryPrimitives.WriteUInt32LittleEndian(payload, rangeId);
        string[] labels = { left, middle, right };
        for (int i = 0; i < 3; i++) {
            foreach (char ch in labels[i])
                if (ch > 127) throw new ArgumentException("ASCII required");
            byte[] text = Encoding.ASCII.GetBytes(labels[i]);
            if (text.Length > 16) throw new ArgumentException("Label exceeds 16 bytes");
            int offset = 4 + 17 * i;
            payload[offset] = (byte)text.Length;
            payload.AsSpan(offset + 1, 16).Fill(0x20);
            text.AsSpan().CopyTo(payload.AsSpan(offset + 1));
        }
        return Ascii(0x12, payload);
    }

    public static byte[] Line(ushort sequence, uint rangeId, ReadOnlySpan<byte> samples)
    {
        if (samples.Length != 1152) throw new ArgumentException("Expected 1152 samples");
        byte[] packet = new byte[1166];
        packet[0] = 1; packet[1] = 0x11;
        BinaryPrimitives.WriteUInt16LittleEndian(packet.AsSpan(2), 1158);
        BinaryPrimitives.WriteUInt16LittleEndian(packet.AsSpan(4), sequence);
        BinaryPrimitives.WriteUInt32LittleEndian(packet.AsSpan(6), rangeId);
        BinaryPrimitives.WriteUInt16LittleEndian(packet.AsSpan(10), 1152);
        samples.CopyTo(packet.AsSpan(12));
        BinaryPrimitives.WriteUInt16LittleEndian(packet.AsSpan(1164), Crc16(packet.AsSpan(0, 1164)));
        byte[] encoded = Cobs(packet);
        byte[] frame = new byte[encoded.Length + 2];
        encoded.AsSpan().CopyTo(frame.AsSpan(1));
        return frame;
    }
}
```

## Test bez FTX1Control

Po zainstalowaniu `pyserial`:

```powershell
python .\tools\waterfall_test.py COM12 --fps 30 --duration 15
```

Skrypt wysyła syntetyczne linie, ruchome centrum i zmienne granice.
Nie programuje FPGA ani nie ocenia obrazu z monitora.
