# ADR-004: Notatki do zmian stanu i znacznik inwentaryzacji

- **Status:** Zaakceptowany (do ponownej oceny, gdy Part-DB udostępni komentarz zdarzenia w API)
- **Data:** 2026-09-27

## Kontekst

Przy korekcie stanu użytkownik może wpisać komentarz („Dostawa TME”, „zużycie
do projektu”). Aplikacja wysyłała go w polu `description` partii, czyli
**nadpisywała trwały opis partii** przy każdej korekcie. Inwentaryzacja
wpisywała tam stały tekst `Stock taking`.

W interfejsie WWW Part-DB taki komentarz trafia do dziennika zdarzeń
(`EventCommentHelper`). Sprawdziłem źródła Part-DB 2.18: **REST API nie ma
sposobu przekazania komentarza zdarzenia** (brak nagłówka czy pola), a
dedykowanych operacji pobrania/dodania/przeniesienia stanu w API nie ma.
Od 2.16 dziennik zdarzeń zapisuje jednak, że zmiana przyszła z REST API.

Partia ma dwa pola tekstowe: `description` i `comment`; oba są trwałe.
Ma też pole `last_stocktake_at`, którego aplikacja nie używała.

## Decyzja

1. `description` partii **nigdy** nie jest modyfikowane przez aplikację.
2. Komentarz wpisany przez użytkownika jest **dopisywany na początku** pola
   `comment` partii jako linia `[RRRR-MM-DD] treść`; dotychczasowa treść
   zostaje pod spodem. Bez wpisanego komentarza pole nie jest ruszane.
3. Inwentaryzacja nie pisze komentarza. Dla **każdej** policzonej partii
   (także zgodnej ze stanem) wysyła `amount` i `last_stocktake_at`.
4. Po zapisie bez błędów lista inwentaryzacji jest czyszczona (zapobiega
   podwójnemu zapisowi).

## Konsekwencje

- Historia notatek jest widoczna w Part-DB w komentarzu partii; sama zmiana
  ilości i tak trafia do dziennika zdarzeń serwera.
- Pole `comment` rośnie przy częstym komentowaniu. Nie przycinam go
  automatycznie, bo to też byłoby usuwanie danych użytkownika.
- Part-DB pokazuje datę ostatniej inwentaryzacji partii.

## Rozważane alternatywy

- **Zapisywać komentarz w `comment` przez nadpisanie** — dalej niszczy dane.
- **Nie zapisywać komentarza wcale** — traci informację, której użytkownik
  oczekuje (pole jest w UI). Możliwe, jeśli dopisywanie okaże się uciążliwe.
- **Lokalny dziennik na telefonie** — niewidoczny w Part-DB i dla innych osób.
