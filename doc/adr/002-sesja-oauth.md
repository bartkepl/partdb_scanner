# ADR-002: Model sesji OAuth: zakres, blokada odświeżania, trwały tryb logowania

- **Status:** Zaakceptowany
- **Data:** 2026-09-27

## Kontekst

Part-DB 2.15 dodał serwer OAuth2 (Authorization Code + PKCE, refresh token).
Token dostępu żyje 1 h, refresh token 30 dni i jest **rotowany** (każde
odświeżenie unieważnia poprzedni). Pierwsza implementacja miała trzy problemy:

1. **Wyścig odświeżania.** Równoległe żądania (np. `Future.wait` na ekranie
   przeglądu) uruchamiały kilka odświeżeń naraz; drugie używało już zużytego
   refresh tokena, dostawało błąd, a obsługa błędu wylogowywała użytkownika.
2. **Wylogowanie przy braku sieci.** Każdy wyjątek podczas odświeżania, także
   timeout czy brak Wi-Fi, czyścił sesję.
3. **Nietrwały tryb logowania.** `saveConfig()` ustawiał `authMethod = 'token'`
   tylko w pamięci. Po restarcie aplikacja wracała do trybu `oauth`
   i próbowała odświeżać sesję, kasując lub podmieniając ręcznie wpisany token.

Dodatkowo aplikacja prosiła o zakres `full`, który pozwala też zmienić hasło
użytkownika i tworzyć tokeny API.

## Decyzja

1. **Jedno odświeżenie naraz:** `_refreshInFlight` przechowuje trwające
   odświeżenie; kolejne żądania czekają na ten sam `Future`.
2. **Sesję kończy tylko odrzucony refresh token** (HTTP 400/401 z `/oauth/token`).
   Błędy sieci są przekazywane dalej, sesja zostaje.
3. **Odpowiedź 401 z API** w trybie OAuth wymusza jedno odświeżenie
   i ponowienie żądania (token mógł zostać unieważniony po stronie serwera).
4. `saveConfig()` zapisuje `partdb_auth_method = token` i czyści dane sesji
   OAuth (poza `client_id`). Logowanie OAuth używa nowej metody
   `saveServerUrl()`, która nie rusza trybu logowania.
5. Zakres OAuth: **`edit`** (odczyt i zapis danych niewrażliwych), wystarcza
   do wszystkich funkcji aplikacji.

## Konsekwencje

- Użytkownicy zalogowani wcześniej przez OAuth z zakresem `full` zachowują
  działającą sesję; nowy zakres obowiązuje od następnego logowania.
- Jeśli kiedyś aplikacja będzie potrzebować danych wrażliwych (np. użytkownicy),
  trzeba będzie podnieść zakres do `admin` — to świadoma decyzja, nie domyślna.
- Testy w `test/api_service_test.dart` sprawdzają: jedno odświeżenie przy
  3 równoległych żądaniach, zachowanie sesji przy błędzie sieci, zakończenie
  sesji przy `invalid_grant` oraz trwałość trybu tokena po restarcie.

## Rozważane alternatywy

- **Odświeżanie w tle na timerze** — nie rozwiązuje wyścigu przy starcie
  aplikacji i budzi urządzenie bez potrzeby.
- **Zakres `read_only`** — niewystarczający (aplikacja zmienia stany, IPN,
  parametry, dodaje zdjęcia).
