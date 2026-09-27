# ADR-003: Ilości jako liczby zmiennoprzecinkowe

- **Status:** Zaakceptowany
- **Data:** 2026-09-27

## Kontekst

Part-DB przechowuje `amount` partii i `minamount` części jako liczby
zmiennoprzecinkowe (przewody w metrach, cyna w gramach). Aplikacja w wielu
miejscach robiła `toInt()`: sumowanie stanu, pola edycji, szybka korekta,
inwentaryzacja, wydruk. Przy zapisie obcięta wartość trafiała na serwer:
2,5 m → 2 m, czyli **trwała utrata danych**.

Dodatkowo model czytał pole `minAmount`, a Part-DB zwraca `minamount`, więc
stan minimalny był zawsze 0 i cała funkcja „niski stan” nie działała.
Partie z `instock_unknown` liczyły się jako 0 szt.

## Decyzja

1. Wszystkie ilości w modelu i UI są typu `double`; `totalStock` też.
2. `lib/models/amount.dart`:
   - `formatAmount()` — `12` zamiast `12.0`, do 3 miejsc po przecinku;
   - `parseAmount()` — akceptuje `,` i `.`, odrzuca wartości ujemne i błędne
     (błędne dane nie są już zamieniane po cichu na poprzednią wartość).
3. Przyciski +/− zmieniają o 1, ale nie zaokrąglają wartości ułamkowych.
4. Placeholdery ilości w tłumaczeniach (`savedQty`, `savedLot`, `stockAmount`)
   są typu `String` (sformatowana liczba).
5. `Part.fromJson` czyta `minamount`; partie z `instock_unknown` nie wliczają
   się do sumy, a ich obecność wyłącza ostrzeżenie o niskim stanie
   (`hasUnknownStock`). Lista wyników pokazuje wtedy `N+?`.

## Konsekwencje

- Baner, licznik na ikonie, filtr i czerwone oznaczenia niskiego stanu
  zaczynają działać — po aktualizacji użytkownik może zobaczyć ostrzeżenia,
  których wcześniej nie było.
- Eksport CSV zawiera ilości ułamkowe (`2.5`).
- Pole jednostki części (`partUnit`) nie jest jeszcze wyświetlane przy
  ilościach — kandydat na kolejną zmianę.

## Rozważane alternatywy

- **Zostawić `int` dla części liczonych w sztukach** — wymagałoby rozróżniania
  jednostek; Part-DB i tak zwraca `float`. Odrzucone jako źródło błędów.
