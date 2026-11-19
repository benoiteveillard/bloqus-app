# Bloqus — plan technique

Bloqueur local d'apps et de sites par créneaux horaires, pour remplacer Jomo.
Usage personnel, macOS uniquement, aucune donnée ne quitte la machine.

## Décisions

| Sujet | Choix |
|---|---|
| Déblocage | Taper une phrase (collage interdit) → pause temporaire de la règle |
| Navigateurs | Chrome au départ ; étendu à Vivaldi, Brave, Edge, Arc, Chromium |
| Quitter l'app | Désactive tous les blocages (pas de mode strict) |

Conséquence : **pas de service root ni de `/etc/hosts`**. Tout tourne dans l'app,
sans mot de passe administrateur. Quitter l'app = plus rien n'est bloqué.

## Architecture

- **Swift + SwiftUI**, app en barre de menus (`MenuBarExtra`), construite avec
  Swift Package Manager (Xcode non requis).
- **Apps** : `NSWorkspace` notifie les lancements / activations → fermeture de
  l'app bloquée + notification. Au début d'un créneau, les apps déjà ouvertes
  sont fermées.
- **Sites (Chrome)** : via Apple Events, Bloqus lit l'URL des onglets Chrome
  (~1 s, uniquement si Chrome tourne et qu'une règle est active). Un onglet sur
  un domaine bloqué est redirigé vers une page « bloqué ». Avantages : gère les
  sous-domaines (`*.youtube.com`), les onglets déjà ouverts, aucun droit root.
  macOS demandera une fois l'autorisation « Bloqus veut contrôler Google Chrome ».
- **Astuce anti-contournement** : ajouter Safari / Firefox aux apps bloquées
  d'une règle empêche de contourner en changeant de navigateur.

### Données

`~/Library/Application Support/Bloqus/config.json` (lisible et éditable à la main).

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
    "domains": ["youtube.com", "x.com"]
  }],
  "pauses": [{ "ruleID": "…uuid…", "until": "2026-11-19T10:45:00Z" }],
  "unlockPhrase": "Je choisis consciemment de débloquer cette distraction"
}
```

- Jours : 1 = lundi … 7 = dimanche.
- Plusieurs créneaux par règle ; créneaux contigus fusionnés (10–12 + 12–14 = 10–14).
- Créneau qui passe minuit (22:00 → 07:00) géré ; `start == end` = 24 h.
- L'ancien format (`start`/`end` au niveau de la règle) est encore lu.
- Pause : 5 / 15 / 30 min ou jusqu'à la fin du créneau, expire seule.

## Structure

```
Package.swift
Sources/
  BloqusCore/      logique pure + tests (modèles, moteur d'horaires, domaines, config)
  bloqusctl/       petit outil CLI de debug (status, check-url, init)
  Bloqus/          app SwiftUI (phase 2+)
Tests/BloqusCoreTests/
scripts/
  test.sh          lance les tests sans Xcode
  build-app.sh     assemble Bloqus.app + signature locale (phase 4)
```

## Phases

1. **Cœur** ✅ — modèles, moteur d'horaires, domaines, phrase, stockage JSON, tests, CLI.
2. **Blocage des apps** ✅ — `AppBlocker` (NSWorkspace) + notifications.
   Fermeture polie (l'app peut demander d'enregistrer, elle reste alors masquée) ;
   fermeture forcée après 3 s pour une app qu'on vient de lancer. Finder, Dock, Réglages
   Système… ne sont jamais fermés.
3. **Blocage Chrome** ✅ — lecture des onglets toutes les secondes via Apple Events,
   redirection vers `blocked.html` (à côté de la config).
4. **Interface** ✅ — barre de menus (état, compte à rebours, Débloquer avec phrase,
   collage refusé, Reprendre) ; réglages (règles, jours, horaires, apps depuis le Finder
   ou parmi les apps ouvertes, sites, listes prêtes à l'emploi, phrase). Une règle en
   cours est verrouillée : impossible de la modifier ou de la supprimer sans la débloquer.
5. **Finitions** ✅ — lancement à l'ouverture de session, certificat de signature local.
   Reste éventuellement : icône d'app.
6. **Groupes** ✅ — listes réutilisables d'apps + sites (`groups` dans la config,
   `groupIDs` dans chaque règle). Une même liste peut être bloquée à plusieurs
   créneaux. Un groupe utilisé par un blocage en cours est verrouillé.
7. **Statistiques** ✅ — `stats.json` (agrégats par jour, 400 jours) : temps protégé,
   tentatives (apps / sites), déblocages, série sans déblocage. Onglet Statistiques +
   ligne « Aujourd'hui » dans la barre de menus.
8. **Import / export** ✅ — Jomo (JSON local `Mems/rules`, `Mems/appGroups` ; règles
   identiques fusionnées en multi-créneaux ; catégories converties en listes) et format
   d'échange Bloqus. Réimporter ne crée pas de doublons (identifiants conservés).
   Autres sources (Opal…) : à ajouter dans `Import.swift` quand on aura leur format.

## Utilisation

Une seule fois (demande le mot de passe de session) :

```bash
./scripts/create-signing-cert.sh
```

Construire, installer dans ~/Applications et lancer :

```bash
./scripts/build-app.sh --install
```

Tests, et état courant en ligne de commande :

```bash
./scripts/test.sh
swift run bloqusctl status
```

Au premier site bloqué dans Chrome, macOS demande « Bloqus souhaite contrôler
Google Chrome » → Autoriser. Si refusé : Réglages Système › Confidentialité et
sécurité › Automatisation › Bloqus › Google Chrome.
