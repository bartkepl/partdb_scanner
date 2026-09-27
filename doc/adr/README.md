# Architecture Decision Records

Decyzje architektoniczne aplikacji Part-DB Scanner. Katalog celowo leży poza
`doc/docs/`, więc nie jest publikowany na stronie dokumentacji.

| Nr | Tytuł | Status |
|----|-------|--------|
| [001](001-json-ld-i-stronicowanie.md) | Format odpowiedzi API: JSON-LD i wspólne stronicowanie | Zaakceptowany |
| [002](002-sesja-oauth.md) | Model sesji OAuth: zakres, blokada odświeżania, trwały tryb logowania | Zaakceptowany |
| [003](003-ilosci-zmiennoprzecinkowe.md) | Ilości jako liczby zmiennoprzecinkowe | Zaakceptowany |
| [004](004-notatki-do-zmian-stanu.md) | Notatki do zmian stanu i znacznik inwentaryzacji | Zaakceptowany |
| [005](005-wyszukiwanie.md) | Wyszukiwanie: serwer dla tekstu, lokalny indeks dla wartości parametrów | Zaakceptowany |

Szablon: *Kontekst → Decyzja → Konsekwencje → Rozważane alternatywy*.
Nowy ADR = kolejny numer; zmiana decyzji = nowy ADR, a stary dostaje status
„Zastąpiony przez NNN”.
