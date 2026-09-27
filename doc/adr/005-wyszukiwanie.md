# ADR-005: Wyszukiwanie: serwer dla tekstu, lokalny indeks dla wartości parametrów

- **Status:** Zaakceptowany
- **Data:** 2026-09-27

## Kontekst

Wyszukiwanie miało trzy wady:

1. `GET /api/parts?name=zapytanie` — `LikeFilter` Part-DB bez symboli `%`
   porównuje **dokładnie**, więc wyszukiwanie po nazwie trafiało tylko
   w identyczne nazwy. Resztę nadrabiało pobieranie wszystkich części na
   telefon i filtrowanie lokalne.
2. Tryb „Value” szukał w wartościach parametrów z odpowiedzi kolekcji, ale
   kolekcja `/api/parts` zwraca parametry **tylko z nazwą i id** — tryb nie
   mógł niczego znaleźć.
3. Parametry nie mają endpointu kolekcji (`/api/parameters` obsługuje tylko
   GET/PATCH/DELETE pojedynczego elementu), więc filtrowanie wartości po
   stronie serwera jest niemożliwe.

Filtry `LikeFilter` na części: `name`, `ipn`, `description`, `comment`,
`manufacturer_product_number`. Kilka filtrów w jednym żądaniu działa jak AND.

## Decyzja

1. **Tekst (tryby Auto i Name):** `searchParts()` wysyła równolegle 4 żądania
   `?pole=%zapytanie%` (nazwa, IPN, MPN, opis) i łączy wyniki bez duplikatów.
   Nic nie jest pobierane w całości.
2. **Nazwa parametru (tryb Parameter, oraz Auto bez wyników):** pełna lista
   części (nazwy parametrów są w kolekcji), filtrowana lokalnie.
3. **Wartość parametru (tryb Value):** `ParameterIndex` — dla części
   z parametrami pobiera `GET /api/parts/{id}` (6 równolegle), zapisuje
   wartości w pliku w katalogu aplikacji, kluczowane `lastModified` części
   i adresem serwera. Kolejne wyszukiwania pobierają tylko zmienione części.
   Postęp widać w komunikacie „Indeksowanie wartości parametrów N/M”.

## Konsekwencje

- Wyszukiwanie po nazwie znajduje fragmenty i dodatkowo przeszukuje MPN i opis.
- Pierwsze wyszukiwanie po wartości na dużej bazie trwa dłużej (1 żądanie na
  część z parametrami); przerwane w połowie zachowuje postęp.
- Indeks to pierwszy krok w stronę trybu offline (lokalna kopia danych).

## Rozważane alternatywy

- **Usunąć tryb Value** — najprostsze, ale to funkcja, której użytkownik używa.
- **Wyszukiwanie wielopolowe Part-DB 2.14** — dostępne w interfejsie WWW
  i MCP; nie znalazłem odpowiednika w REST API. Do ponownego sprawdzenia przy
  kolejnych wersjach serwera.
