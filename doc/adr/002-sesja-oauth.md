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
5. Zakresy OAuth: **`read_only edit`** (oba naraz). Part-DB 2.17 zamienia
   każdy zakres OAuth na dokładnie jedną rolę `ROLE_API_<ZAKRES>`, bez niższych
   poziomów, które token API tego samego poziomu dostaje automatycznie
   (`ApiTokenLevel::getAdditionalRoles()`). Odczyt przez API
   (`api.access_api`, `parts.read`) wymaga `ROLE_API_READ_ONLY`, a zmiany
   `ROLE_API_EDIT`, więc token z samym `edit` nie mógł niczego odczytać (403).
   Samodzielnie zarejestrowany klient może dostać najwyżej `edit`; `full`
   nie jest potrzebny.
6. Rejestracja klienta (DCR) wysyła `scope`; bez niego Part-DB nadaje
   klientowi tylko `read_only`. Aplikacja zapamiętuje zakresy, z jakimi
   zarejestrowała klienta (`partdb_oauth_client_scope`), i przy zmianie
   rejestruje nowego klienta.
7. Po logowaniu OAuth dostęp sprawdzany jest przez `GET /api/parts?itemsPerPage=1`
   (`/api/tokens/current` zna tylko tokeny API i zwraca 403), a użytkownik
   i przyznane zakresy odczytywane są z tokena (JWT). Na ekranie zgody można
   wybrać niższy poziom — wtedy aplikacja ostrzega o dostępie tylko do odczytu.

## Konsekwencje

- Starzy klienci zarejestrowani z innym zestawem zakresów zostają na serwerze
  (Narzędzia → OAuth Clients) — można ich usunąć ręcznie.
- Gdy Part-DB zacznie dołączać niższe role do zakresów OAuth, `read_only`
  stanie się zbędny, ale nieszkodliwy.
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
