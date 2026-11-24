# Architecture de Bloqus

Bloqueur local d'apps et de sites par créneaux horaires, pour macOS. Aucune donnée ne
quitte la machine, aucun privilège administrateur n'est nécessaire.

## Choix structurants

| Sujet | Choix | Pourquoi |
|---|---|---|
| Privilèges | Aucun : pas de service root, pas de `/etc/hosts` | Installation sans mot de passe administrateur, rien qui puisse abîmer le système |
| Sites | Apple Events vers les navigateurs Chromium | Gère les sous-domaines et les onglets déjà ouverts, sans extension ni proxy |
| Déblocage | Phrase à recopier (collage refusé), attente, ou les deux | Un effort délibéré, pas un mot de passe |
| Quitter l'app | Pendant un blocage, demande la même épreuve que débloquer | Quitter lèverait tous les blocages |
| Modifier une règle | Brouillon, appliqué seulement par « Enregistrer » | Éviter qu'une saisie en cours déclenche un blocage verrouillé |

Conséquence assumée : Bloqus est un frein, pas un coffre-fort. Forcer la fermeture,
éditer `config.json` ou changer l'heure le contournent (voir le README).

## Fonctionnement

- **Interface** : Swift + SwiftUI, app de barre de menus (`MenuBarExtra`, `LSUIElement`)
  et fenêtre de réglages. Construite avec Swift Package Manager, Xcode non requis.
- **Horloge** : un minuteur d'une seconde recalcule l'état (`ScheduleEngine.state`) :
  règles en cours, apps et domaines bloqués, prochain changement.
- **Apps** : `NSWorkspace` notifie lancements, activations et réaffichages ; une app
  bloquée est masquée puis fermée (fermeture forcée après 3 s si elle vient d'être
  lancée). Une app qui demande d'enregistrer un document reste masquée. Finder, Dock,
  Réglages Système… ne sont jamais fermés (`ProtectedApps`).
- **Sites** : Bloqus lit `URL of every tab of every window` par AppleScript, toutes les
  secondes pour le navigateur au premier plan et toutes les 4 s pour les autres. Un
  onglet sur un domaine bloqué est redirigé vers `blocked.html`, seulement s'il affiche
  toujours l'URL lue. Les scripts tournent sur une file série (`NSAppleScript` n'est pas
  thread-safe).
- **Verrouillage** : une règle en cours (non en pause) est verrouillée, ainsi que ses
  groupes ; les réglages de déblocage aussi tant qu'un blocage est actif.
- **Sortie** : `applicationShouldTerminate` refuse de quitter pendant un blocage, sauf
  épreuve réussie ou fin de session (déconnexion, redémarrage, extinction).
- **Langues** : les textes sont écrits en français dans le code (`Text("…")`,
  `String(localized:)`) et traduits dans `Resources/en.lproj/Localizable.strings`. Le
  compilateur Swift extrait les clés (`-emit-localized-strings`) ; `scripts/check-strings.sh`
  les compare aux traductions. Le choix de langue (Réglages › Général) écrit
  `AppleLanguages` pour l'app et s'applique au redémarrage.
- **Signature** : un certificat local auto-signé (« Bloqus Local Signing ») garde
  l'autorisation Automatisation d'une compilation à l'autre.

## Données

Dans `~/Library/Application Support/Bloqus/`, ou le chemin de `$BLOQUS_CONFIG` :

- `config.json` : règles, groupes, pauses, réglages de déblocage.
- `stats.json` : agrégats par jour (400 jours), enregistrés toutes les 30 s et à la sortie.
- `blocked.html` : page affichée à la place des sites bloqués.

```json
{
  "rules": [{
    "id": "…uuid…",
    "name": "Focus travail",
    "isEnabled": true,
    "days": [1, 2, 3, 4, 5],
    "slots": [
      { "start": "10:00", "end": "12:00" },
      { "start": "14:00", "end": "18:00" }
    ],
    "apps": ["com.tinyspeck.slackmacgap"],
    "domains": ["youtube.com", "x.com"],
    "groupIDs": []
  }],
  "groups": [],
  "pauses": [{ "ruleID": "…uuid…", "until": "2026-11-19T10:45:00Z" }],
  "unlockPhrase": "Je choisis consciemment de débloquer cette distraction",
  "unlock": { "method": "phrase", "waitSeconds": 10, "progressive": true }
}
```

- Jours : 1 = lundi … 7 = dimanche.
- Plusieurs créneaux par règle ; créneaux qui se chevauchent ou se touchent fusionnés.
- Créneau qui passe minuit (22:00 → 07:00) géré ; `start == end` = 24 h. La fin est
  calculée en heure locale, ce qui reste juste lors des changements d'heure.
- Décodage tolérant : l'ancien format (`start`/`end` au niveau de la règle) est lu.

## Structure du code

```
Sources/
  BloqusCore/      logique pure et testée
    Models.swift           règles, créneaux, groupes, config
    ScheduleEngine.swift   fenêtres de blocage, état courant, prochain changement
    Domain.swift           normalisation et correspondance des domaines
    UnlockChallenge.swift  phrase, attente progressive
    Presets.swift          listes de sites prêtes à l'emploi, apps protégées
    ConfigStore.swift      lecture / écriture atomique de config.json
    Import.swift           import Jomo, export / import Bloqus
    Stats.swift            statistiques par jour
  Bloqus/          app SwiftUI
    BloqusApp.swift        scènes, AppDelegate (ouverture, sortie protégée)
    Language.swift         choix de langue, liens, couleur de l'app
    BlockController.swift  état observable, actions, brouillons de règles
    AppBlocker.swift       blocage des apps
    BrowserBlocker.swift   blocage des sites (Apple Events)
    MenuBarView.swift      panneau de la barre de menus, épreuve de déblocage
    SettingsView.swift     fenêtre principale : barre latérale et pages
    Snapshot.swift         (debug) dessine chaque page dans un PNG
    StatsView.swift, ImportView.swift, BlockedPage.swift, Support.swift
  bloqusctl/       outil CLI de debug (status, check-url, check-app, import-jomo)
Tests/BloqusCoreTests/
scripts/
  test.sh                 tests, avec ou sans Xcode
  build-app.sh            assemble et signe Bloqus.app (--install pour ~/Applications)
  create-signing-cert.sh  certificat de signature local
  make-icon.swift         dessine l'icône
  check-strings.sh        vérifie les traductions
```

## Pistes

- Import depuis d'autres apps (Opal…), à ajouter dans `Import.swift` une fois leur format connu.
- Navigateurs : Vivaldi, Brave, Edge, Arc et Chromium utilisent le même mécanisme que
  Chrome mais n'ont pas été testés. Safari et Firefox ne sont pas pilotables de la même façon.
- Distribution binaire : nécessite une signature Developer ID et la notarisation Apple.
