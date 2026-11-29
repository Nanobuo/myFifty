# myFifty per iOS

Porting SwiftUI dell'app Android: stesso database Supabase, stesse funzioni, file di backup
compatibili tra le due piattaforme. Android e iOS possono convivere nella stessa casa.

<p align="center">
  <img src="../docs/screenshots/ios/1_movimenti.png" width="200">
  <img src="../docs/screenshots/ios/1_movimenti_scuro.png" width="200">
  <img src="../docs/screenshots/ios/2_statistiche.png" width="200">
  <img src="../docs/screenshots/ios/4_editor.png" width="200">
</p>

## Funzioni

| | Android | iOS |
|---|---|---|
| Registrazione/accesso, case con codice invito | ✅ | ✅ |
| Spese e rimborsi in un'unica schermata, divisione tra membri | ✅ | ✅ |
| Categorie personalizzabili (nome, icona, colore) | ✅ | ✅ (icone SF Symbols equivalenti) |
| Spese ricorrenti, saldo di fine mese | ✅ | ✅ |
| Statistiche | ✅ | ✅ (Swift Charts) |
| Sincronizzazione in tempo reale | ✅ | ✅ |
| Import/export JSON e CSV | ✅ | ✅ (stessi formati) |
| Tema chiaro/scuro/sistema, logo adattivo | ✅ | ✅ (+ icona scura e tinta di iOS 18) |
| Controllo aggiornamenti | scarica e installa | avvisa e apre la pagina della release ¹ |

¹ iOS non permette a un'app di installare aggiornamenti da sola fuori dall'App Store.

Requisiti: iOS 17 o successivo.

## Struttura

```
ios/
├── MyFiftyCore/        logica (Swift puro, testata anche su Linux): quote, saldi, statistiche,
│                       ricorrenze, saldo mensile, import/export, versioni
├── MyFifty/            app SwiftUI
│   ├── App/            AppModel (stato e azioni), dati demo
│   ├── Data/           SupabaseService (auth, PostgREST, realtime), aggiornamenti
│   ├── UI/             schermate
│   └── Assets.xcassets icona (chiara/scura/tinta), logo, colori chiaro/scuro
├── Config/App.xcconfig impostazioni; Supabase.xcconfig è generato (non versionato)
├── scripts/            gen-config.sh, bootstrap.sh, screenshots.sh
└── project.yml         progetto Xcode (XcodeGen)
```

La versione dell'app è la stessa di Android (`appVersion` in `gradle.properties`), e URL/chiave
Supabase vengono dagli stessi secret (`SUPABASE_URL`, `SUPABASE_ANON_KEY`) o da `supabase.properties`.

## Compilare su un Mac

Serve Xcode 16.3 o successivo.

```bash
brew install xcodegen
```

```bash
cd ios && ./scripts/bootstrap.sh
```

```bash
open ios/MyFifty.xcodeproj
```

In Xcode: seleziona il target **MyFifty → Signing & Capabilities**, scegli il tuo *Team* (va bene
anche un Apple ID gratuito), collega l'iPhone e premi ▶︎. Con un Apple ID gratuito l'app installata
dura 7 giorni, poi va reinstallata da Xcode.

Per non doverlo reimpostare a ogni rigenerazione, metti il Team ID in `Config/App.xcconfig`
(`DEVELOPMENT_TEAM = ABCDE12345`).

## Installare senza Mac (sideload)

GitHub Actions produce a ogni push un `.ipa` **non firmato** (artifact `myFifty-ios`). iOS non
installa app non firmate, quindi va firmato con il proprio Apple ID tramite uno strumento come
[AltStore](https://altstore.io) o [Sideloadly](https://sideloadly.io) (da un computer Windows o Mac).
Con un Apple ID gratuito la firma dura 7 giorni (AltStore la rinnova da solo).

## Distribuzione "vera"

Per installare l'app come una normale app dell'App Store, o con TestFlight per i membri della casa,
serve un account Apple Developer (99 €/anno). Con l'account si possono aggiungere al workflow la firma
e il caricamento su TestFlight: chiedi pure se vuoi procedere.

## CI

Il workflow `.github/workflows/ios.yml`:

1. esegue i test di `MyFiftyCore` su Linux;
2. su macOS genera il progetto, compila l'app per il simulatore, salva gli screenshot delle schermate
   principali in modalità demo (artifact `ios-screenshots`) e crea l'`.ipa` non firmato;
3. avviato a mano con *Allega l'.ipa alla release*, aggiunge l'`.ipa` alla release `v<appVersion>`.

### Modalità demo

Avviando l'app con l'argomento `-demo` (in Xcode: *Edit Scheme → Run → Arguments*) si vedono dati di
esempio senza server. Altri argomenti: `-demoDark`, `-demoTab 1|2`, `-demoEditor`.
