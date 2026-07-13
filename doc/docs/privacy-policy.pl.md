# Polityka prywatności

*Ostatnia aktualizacja: 2026-07-13*

**PartDB Scanner** to aplikacja towarzysząca dla Twojego własnego, samodzielnie hostowanego serwera [Part-DB](https://github.com/Part-DB/Part-DB-server). Aplikacja jest tworzona i utrzymywana niezależnie, bez żadnej firmy czy organizacji za nią stojącej.

## Podsumowanie

Twórca PartDB Scanner nie zbiera, nie przechowuje ani nie otrzymuje żadnych danych od Ciebie ani z Twojego urządzenia. Wszystko, co robi aplikacja, dzieje się albo lokalnie na Twoim urządzeniu, albo między Twoim urządzeniem a adresem serwera Part-DB, który **Ty** samodzielnie konfigurujesz.

## Jakie dane obsługuje aplikacja i gdzie trafiają

| Dane | Cel | Gdzie są przechowywane / wysyłane |
|---|---|---|
| Adres serwera Part-DB i token API | Połączenie z Twoim magazynem części | Przechowywane lokalnie na urządzeniu (token API w zaszyfrowanym magazynie). Wysyłane wyłącznie na podany przez Ciebie adres serwera. |
| Obrazy kodów kreskowych / QR / Data Matrix | Odczyt identyfikatorów części (IPN) przez aparat | Przetwarzane lokalnie na urządzeniu (Google ML Kit, model działający offline). Obrazy nigdy nie są zapisywane ani przesyłane. |
| Zdjęcia części | Opcjonalne dodanie zdjęcia do części | Wysyłane wyłącznie na Twój własny serwer Part-DB, ten sam, który skonfigurowałeś. Nigdy nie trafiają do twórcy aplikacji. |
| Historia ostatnio oglądanych części (do 20) | Skrót "ostatnio oglądane" | Przechowywane wyłącznie lokalnie na urządzeniu. |
| Ustawienia aplikacji (poziom zoomu, język, ustawienia drukarki) | Zapamiętanie preferencji | Przechowywane wyłącznie lokalnie na urządzeniu. |

## Uprawnienia

| Uprawnienie | Dlaczego jest wymagane |
|---|---|
| Aparat | Skanowanie kodów kreskowych/QR/Data Matrix, opcjonalne robienie zdjęć części |
| Bluetooth (skanowanie/połączenie) | Połączenie z drukarką etykiet Niimbot |
| Lokalizacja (skanowanie Bluetooth) | Wymagane przez system Android do skanowania urządzeń Bluetooth Low Energy na niektórych wersjach systemu. Aplikacja nie odczytuje, nie przechowuje ani nie przesyła Twojej lokalizacji GPS. |
| Internet | Komunikacja z adresem serwera Part-DB, który skonfigurujesz |

## Podmioty trzecie

Aplikacja nie zawiera pakietów SDK do analityki, reklam ani raportowania awarii. Żadne dane nie są udostępniane podmiotom trzecim. Jedynym miejscem, z którym aplikacja się komunikuje w sieci, jest adres serwera Part-DB, który sam podajesz.

## Usuwanie danych

Odinstalowanie aplikacji usuwa wszystkie dane przechowywane lokalnie na urządzeniu. Dane wprowadzone na Twoim własnym serwerze Part-DB (części, stany magazynowe, zdjęcia itd.) są w pełni kontrolowane przez Ciebie i Twój serwer, niezależnie od tej aplikacji.

## Kontakt

Pytania dotyczące tej polityki: [bartektojawp@gmail.com](mailto:bartektojawp@gmail.com)
