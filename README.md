# Knight TV ♞

Client **non ufficiale** di [Lichess](https://lichess.org) per TV
(Fire TV con Fire OS, Android TV / Google TV), scritto in Dart/Flutter e
pensato interamente per il telecomando (D-pad).

> Knight TV is an unofficial Lichess client for TV. It is not affiliated
> with or endorsed by Lichess. All chess data comes from the public
> Lichess API.

## Funzionalità

- **Guarda** — canali Lichess TV (Rapid, Classical, Blitz, Bullet,
  varianti, Bot…), partita in diretta via stream NDJSON
  (`/api/tv/{channel}/feed`), scacchiera grande, nomi, rating e orologi
  con conto alla rovescia locale, passaggio automatico alla partita
  successiva, riconnessione con backoff (60 s in caso di HTTP 429).
  Nota: il feed TV è ritardato di alcune mosse per anti-cheating, quindi
  gli orologi sono approssimativi.
- **Puzzle** — puzzle del giorno (`/api/puzzle/daily`) e nuovi puzzle
  (`/api/puzzle/next`, anche senza login) interamente giocabili col
  telecomando: cursore sulla scacchiera, mosse legali evidenziate,
  risposta automatica dell'avversario, feedback giusto/sbagliato,
  promozione con scelta D-pad, riprova e mostra soluzione.
- **Gioca** — login OAuth2 con PKCE (client pubblico, scope
  `board:play`, nessuna password in app, token in secure storage),
  QR code per autorizzare dal telefono o browser TV con deep link
  `knighttv://oauth`, ricerca partita rapid/classical via Board API
  (`/api/board/seek`), stream eventi e partita, mosse col D-pad,
  orologi, proposta di patta, abbandono/annulla.
  Limiti Board API rispettati: avversari casuali solo
  rapid/classical/correspondence (niente bullet/blitz), nessun engine o
  suggerimento durante le partite (fair play Lichess).

Offline o con Lichess irraggiungibile, Guarda e Puzzle mostrano dati
demo chiaramente etichettati invece di una schermata vuota.

## Architettura

```
lib/
  chess/      regole scacchi pure Dart (FEN, mosse legali, SAN/PGN,
              arrocco, en passant, promozione) — nessuna dipendenza UI
  models/     parsing difensivo del JSON Lichess (canali, feed, puzzle,
              Board API)
  services/   client API Lichess (http iniettabile), OAuth PKCE,
              token store, dati demo offline
  state/      controller/logica di stato testabile (orologi, puzzle,
              watch, play)
  widgets/    scacchiera D-pad e controlli TV con focus sempre visibile
  screens/    Home, Guarda, Puzzle, Gioca
test/         unit + widget test (mock HTTP, stream simulati, D-pad)
integration_test/  smoke test su dispositivo reale
```

La logica è separata dalla UI per rendere più facile un eventuale
porting futuro (es. Vega OS, Samsung Tizen, LG webOS).

## Sviluppo

Requisiti: Flutter stable (Dart 3.x). Per la build Android serve
l'Android SDK; per provare su Fire TV serve ADB sulla stessa rete.

```bash
python3 tool/generate_placeholder_images.py
flutter pub get
flutter analyze
flutter test --coverage
dart format lib test integration_test
```

Anteprima web (utile per sviluppo, non è il target):

```bash
flutter build web --release
# oppure: flutter run -d web-server
```

Build APK debug:

```bash
flutter build apk --debug
```

### Installazione su Fire TV via ADB

1. Sulla Fire TV: Impostazioni → La mia Fire TV → Informazioni →
   premi 7 volte OK sul nome del dispositivo per attivare le opzioni
   sviluppatore, poi attiva **Debug ADB** e **App da origini sconosciute**.
2. Trova l'IP della Stick in Impostazioni → La mia Fire TV →
   Informazioni → Rete.
3. Dal computer, sulla stessa rete Wi-Fi:

```bash
adb connect <IP-della-Stick>:5555
adb install -r build/app/outputs/flutter-apk/app-debug.apk
```

L'app dichiara `LEANBACK_LAUNCHER`, banner TV 320×180, touchscreen non
richiesto, landscape e `minSdk 24` (il default Flutter attuale), quindi
appare nella home Fire TV / Android TV come app TV.

### APK senza installare Flutter (GitHub Actions)

Se il repository è su GitHub, la workflow **Build APK**
(`.github/workflows/build-apk.yml`) compila l'APK debug in cloud:
Actions → Build APK → Run workflow, poi scarica l'artifact
`knight-tv-debug-apk` e installalo sulla Stick con ADB come sopra
(o con un'app di sideloading). Parte anche da sola con un tag `v*`.

### Installazione senza computer (zero installazioni)

Con un tag `v*` (es. `v0.1.0`) la workflow allega anche l'APK a una
**Release** GitHub. Se il repository è pubblico, puoi installare tutto
dalla Stick, senza PC e senza ADB:

1. Sulla Fire TV installa l'app gratuita **Downloader** dall'Amazon
   Appstore e consenti l'installazione da origini sconosciute per
   Downloader (Impostazioni → La mia Fire TV → Opzioni sviluppatore).
2. In Downloader apri l'URL della Release del repository e scarica
   `app-debug.apk`.
3. Apri il file scaricato e conferma l'installazione.

### Test su dispositivo

```bash
flutter test integration_test/app_test.dart -d <device-id>
```

## Roadmap

- [ ] Verifica login OAuth e partita reale su Fire TV Stick
- [ ] Icona/banner definitivi e screenshot per gli store
- [ ] Pubblicazione Amazon Appstore (Fire OS) e Google Play (Android TV)
- [ ] Samsung Tizen / LG webOS via embedder Flutter ufficiali
- [ ] Vega OS se/when Flutter sarà supportato (stesso package name
      `dev.knighttv.app` già riservato per la scheda unica Amazon)
- [ ] Correspondence, sfide dirette, chat partita
- [ ] Localizzazione inglese completa

## Licenza

GPL-3.0 — vedi [LICENSE](LICENSE).

Knight TV non è affiliata a Lichess. "Lichess" è un marchio dei
rispettivi proprietari; i dati delle partite e dei puzzle appartengono
alla community Lichess e sono accessibili tramite le API pubbliche.
