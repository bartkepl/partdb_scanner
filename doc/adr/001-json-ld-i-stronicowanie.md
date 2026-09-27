# ADR-001: Format odpowiedzi API: JSON-LD i wspólne stronicowanie

- **Status:** Zaakceptowany
- **Data:** 2026-09-27

## Kontekst

Aplikacja wysyłała `Accept: application/json`. W API Platform (na którym stoi
REST API Part-DB) format `json` zwraca kolekcję jako zwykłą tablicę, **bez
metadanych stronicowania** (`hydra:view` / `hydra:next`). Kod w takim
przypadku kończył pętlę po pierwszej stronie, więc `fetchAllParts()`,
generator IPN (sprawdzanie unikalności), baner niskiego stanu i wyszukiwanie
zaawansowane po cichu widziały najwyżej 100 części.

Ta sama pętla stronicowania była skopiowana w 5 metodach, z różnymi limitami
(2000, 200, brak).

## Decyzja

1. Wszystkie żądania wysyłają `Accept: application/ld+json`.
2. Jedna metoda `_fetchPaged()` obsługuje wszystkie kolekcje:
   - akceptuje JSON-LD z prefiksem (`hydra:member`, `hydra:view`, `hydra:next`)
     i bez (`member`, `view`, `next`), bo nowsze wersje API Platform mogą
     pomijać prefiks;
   - link `next` rozwiązywany jest względem adresu serwera (`Uri.resolve`),
     co działa także przy instalacji w podkatalogu (`https://host/partdb`);
   - limit bezpieczeństwa 20 000 rekordów zamiast 2000.
3. `http.Client` jest wstrzykiwalny (testy) i współdzielony między żądaniami.

## Konsekwencje

- Wszystkie listy są kompletne; baner niskiego stanu i unikalność IPN działają
  na pełnych danych.
- Odpowiedzi są nieco większe (pola `@id`, `@type`), bez wpływu na parsowanie.
- Testy `test/api_service_test.dart` pilnują stronicowania i nagłówka.

## Rozważane alternatywy

- **Zostać przy `application/json` i stronicować po `page=N` do pustej
  strony** — o jedno żądanie więcej, brak `totalItems`, a zachowanie przy
  ostatniej stronie zależy od serwera. Odrzucone.
- **Nagłówki `Link`** — API Platform ich domyślnie nie wysyła.
