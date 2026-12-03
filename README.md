<p align="center">
  <img src="assets/logo/myfifty_light.png#gh-light-mode-only" width="160" alt="myFifty">
  <img src="assets/logo/myfifty_dark.png#gh-dark-mode-only" width="160" alt="myFifty">
</p>

# myFifty

App Android per dividere le spese di casa tra coinquilini, mese per mese.
Dati salvati su [Supabase](https://supabase.com) e sincronizzati in tempo reale tra i membri.

<p align="center">
  <img src="docs/screenshots/1_home-light.png" width="200">
  <img src="docs/screenshots/1_home-dark.png" width="200">
  <img src="docs/screenshots/4_editor-light.png" width="200">
  <img src="docs/screenshots/3_statistiche-light.png" width="200">
</p>

## Funzioni

- **Case e membri**: crea una casa e invita gli altri con un codice di 8 caratteri. Puoi far parte di più case.
- **Un'unica schermata per i movimenti**: importo, descrizione, data, categoria, chi ha pagato e tra chi
  dividere. L'interruttore *È un rimborso* serve per i soldi ricevuti (conguaglio bolletta, reso…) che
  spettano a più persone.
- **Modificabili in ogni momento**, anche da altri membri (l'app mostra chi ha fatto l'ultima modifica).
- **Categorie personalizzabili**, condivise da tutta la casa: nome, icona e colore. Si aggiungono anche
  direttamente mentre inserisci una spesa. Eliminando una categoria i suoi movimenti passano ad *Altro*.
- **Spese ricorrenti** (affitto, internet…): ogni mese l'app propone di ricopiarle.
- **Vista mensile** con totale, la tua quota, quanto hai pagato e il saldo del mese.
- **Saldo di fine mese**: negli ultimi 3 giorni del mese e nei primi 10 del successivo (se il mese non è
  ancora in pari) compare la scheda *Saldo di …* con il minor numero di pagamenti per pareggiare i conti;
  *Pagato* li registra.
- **Statistiche**: andamento mensile, ripartizione per categoria, chi ha pagato cosa, medie;
  per mese, ultimi 12 mesi, anno in corso o tutto.
- **Sincronizzazione automatica** via Supabase Realtime: quello che inseriscono gli altri compare
  subito. Si aggiorna anche trascinando giù la lista o quando riapri l'app.
- **Ricerca e filtri** su tutti i movimenti: testo (descrizione, note, categoria, chi ha pagato, importo),
  periodo, categoria, chi ha pagato e tipo, con i totali dei risultati.
- **Funziona offline**: i dati restano sul telefono; spese, modifiche, eliminazioni e categorie fatte senza
  rete vengono messe in coda e sincronizzate da sole al ritorno della connessione.
- **Notifiche**: attività dei coinquilini ("Bruno ha aggiunto «Spesa» · 86,40 €"), promemoria del saldo di
  fine mese e delle spese ricorrenti. Senza servizi esterni: Android controlla le novità ogni ~15 minuti,
  iOS quando il sistema lo concede. Si attivano/disattivano in *Altro → Notifiche*.
- **Invito tramite link**: il codice invito si condivide come link
  (`https://<utente>.github.io/<repo>/invito/?c=CODICE`) che apre l'app pronta a entrare nella casa.
- **Import/Export**: backup JSON completo (reimportabile senza duplicati, anche in un'altra casa)
  e CSV con `;` per Excel / Fogli Google. L'import accetta anche CSV scritti a mano.
- **Tema chiaro/scuro** che segue il telefono (o forzato dalle impostazioni). Logo, icona e splash
  screen cambiano con il tema; icona monocromatica per le icone a tema di Android 13+.

## Configurazione

1. **Supabase**: segui [docs/SUPABASE_SETUP.md](docs/SUPABASE_SETUP.md) (crei il progetto ed esegui
   [`supabase/schema.sql`](supabase/schema.sql)).
2. **Installazione**: scarica l'APK dagli *Artifacts* dell'ultima esecuzione di
   [GitHub Actions](../../actions) oppure dalle *Releases* (pubblicate a ogni tag `v*`, es. `v1.0.0`).
3. URL e chiave *anon* sono inseriti nell'APK in fase di build (secret `SUPABASE_URL` e `SUPABASE_ANON_KEY`
   o file `supabase.properties`): chi installa l'app deve solo registrarsi.

### Pagina web dell'invito (GitHub Pages)

Il link d'invito apre una piccola pagina (`docs/site`) che porta nell'app o mostra il codice e i link
di download. Si attiva una volta sola: **Settings → Pages → Source: GitHub Actions**; il workflow
`pages.yml` la pubblica a ogni modifica su `main`.

### Aggiornamenti e release

L'app controlla da sola (al massimo ogni 12 ore, o da **Altro → Aggiornamenti**) l'ultima
[release](../../releases) di questo repository: se è più recente propone di scaricarla e installarla.

Per pubblicare una nuova versione:

1. aggiorna `appVersion` in `gradle.properties` e aggiungi le novità in [`CHANGELOG.md`](CHANGELOG.md)
   (sezione `## x.y.z`, diventa il testo della release);
2. pubblica: da **Actions → Android → Run workflow** spunta *Pubblica la release* (crea il tag
   `v<appVersion>`), oppure crea e pubblica il tag a mano:
   ```bash
   git tag v1.1.0 && git push origin v1.1.0
   ```
   GitHub Actions compila, firma e pubblica la release con l'APK.

Android installa un aggiornamento solo se è firmato con **la stessa chiave** della versione installata,
quindi le release richiedono questi secret (**Settings → Secrets and variables → Actions**):

| Secret | Valore |
|---|---|
| `SIGNING_KEYSTORE_BASE64` | il keystore codificato in base64 |
| `SIGNING_STORE_PASSWORD` | password del keystore |
| `SIGNING_KEY_ALIAS` | alias della chiave |
| `SIGNING_KEY_PASSWORD` | password della chiave |

Conserva il keystore in un posto sicuro: se lo perdi, gli utenti dovranno disinstallare e reinstallare.

## Sviluppo

Requisiti: JDK 17+, Android SDK 35 (Android Studio recente va benissimo).

```bash
./gradlew testDebugUnitTest   # test di logica (divisioni, saldi, import/export)
./gradlew assembleDebug       # APK in app/build/outputs/apk/debug/
```

URL e chiave si leggono (in ordine) da variabili d'ambiente, `local.properties` o `supabase.properties`:

```properties
supabase.url=https://xxxx.supabase.co
supabase.anonKey=...
```

Screenshot di tutte le schermate con dati finti (Robolectric, nessun backend necessario):

```bash
SCREENSHOTS=1 ./gradlew testDebugUnitTest --tests '*ScreenshotTest*'   # → app/build/screenshots/ (test in app/src/screenshotTest)
```

### Struttura

```
app/src/main/java/com/nanobuo/myfifty/
├── domain/     modelli, categorie, importi, calcolo di quote/saldi/statistiche (Kotlin puro, testato)
├── data/       Repository Supabase (auth, PostgREST, realtime) e impostazioni locali (DataStore)
├── io/         import/export JSON e CSV
└── ui/         Jetpack Compose + Material 3: tema, schermate, grafici
supabase/schema.sql   tabelle, policy RLS, funzioni e realtime
```

Scelte principali:

- **Importi in centesimi** (`bigint`) ovunque, niente virgola mobile. Il resto della divisione va ai
  primi membri in ordine di id, così tutti i dispositivi calcolano le stesse quote.
- **Sicurezza nel database**: le policy RLS e un trigger di validazione garantiscono che si possano
  leggere e scrivere solo i dati delle proprie case e che chi paga / partecipa sia un membro.
- **Kotlin + Jetpack Compose + Material 3**, [supabase-kt](https://github.com/supabase-community/supabase-kt) 3.x, minSdk 26.
