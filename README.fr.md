# Bloqus

[![CI](https://github.com/benoiteveillard/bloqus-app/actions/workflows/ci.yml/badge.svg)](https://github.com/benoiteveillard/bloqus-app/actions/workflows/ci.yml)
[![Licence : GPL-3.0](https://img.shields.io/badge/licence-GPL--3.0-blue.svg)](LICENSE)
![macOS 14+](https://img.shields.io/badge/macOS-14%2B-lightgrey.svg)

[English](README.md) · **Français**

Bloqueur d'apps et de sites pour macOS, par créneaux horaires. Tout reste sur votre Mac :
aucun compte, aucun serveur, aucune donnée envoyée.

Bloqus vit dans la barre de menus. Vous définissez des règles (« en semaine, 10h–12h et
14h–18h, bloquer Slack, Discord et linkedin.com ») et Bloqus ferme les apps et redirige
les sites concernés pendant ces créneaux. Pour débloquer, il faut un effort délibéré :
recopier une phrase, attendre, ou les deux.

## Fonctionnalités

- **Règles** : jours de la semaine + un ou plusieurs créneaux (y compris de nuit, 22h → 7h).
- **Groupes** réutilisables d'apps et de sites (« Réseaux sociaux »), à cocher dans plusieurs règles.
- **Apps** : une app bloquée est fermée dès son lancement ou son passage au premier plan.
  Une app avec un document non enregistré n'est pas tuée : elle reste masquée.
- **Sites** : les onglets ouverts sur un site bloqué (sous-domaines compris) sont redirigés
  vers une page « Pas maintenant ».
- **Déblocage** au choix : phrase à recopier (collage refusé), attente (éventuellement
  progressive : 5 s, 10 s, 15 s… dans la journée), ou les deux. Pause de 5, 15, 30 min ou
  jusqu'à la fin du créneau. Depuis la barre de menus ou la fenêtre de réglages.
- **Verrouillage** : pendant un blocage, impossible de modifier ou supprimer la règle, ses
  groupes ou les réglages de déblocage. Quitter Bloqus demande la même épreuve que débloquer.
- **Statistiques** locales : temps protégé, tentatives bloquées, déblocages, série de jours
  sans déblocage, distractions les plus tentées.
- **Import** depuis Jomo, et export / import au format Bloqus (sauvegarde, autre Mac).
- **Langues** : français ou anglais (Réglages › Général › Langue).

## Navigateurs

| Navigateur | Sites bloqués |
|---|---|
| Google Chrome | ✅ testé |
| Vivaldi, Brave, Microsoft Edge, Chromium | ✅ même mécanisme que Chrome, non testés |
| Arc | ⚠️ non testé |
| Safari, Firefox | ❌ non pilotables : ajoutez-les aux **apps** bloquées d'une règle |

Chaque navigateur demande une fois l'autorisation « Bloqus souhaite contrôler … ».
En cas de refus : Réglages Système › Confidentialité et sécurité › Automatisation.

## Ce que Bloqus ne fait pas (à lire)

Bloqus est un **frein**, pas un coffre-fort. Il tourne avec vos droits d'utilisateur, sans
privilèges administrateur. C'est un choix : rien à installer en root, rien qui puisse
abîmer le système. En contrepartie, quelqu'un de déterminé peut le contourner :

- **Forcer la fermeture** de Bloqus (Moniteur d'activité › Forcer à quitter, `kill`) lève
  tous les blocages. « Quitter » depuis le menu, lui, demande l'épreuve de déblocage.
- **Modifier `config.json` à la main** contourne le verrouillage de l'interface.
- **Changer l'heure du Mac** décale les créneaux.
- **Un navigateur non pris en charge** (Safari, Firefox…) n'est pas filtré, sauf si vous le
  bloquez comme une app.
- **Le collage refusé** est une heuristique (plus de 3 caractères d'un coup) : coller par
  petits morceaux passe.
- **La phrase de déblocage** est stockée en clair dans la config : ce n'est pas un secret.
- Les **catégories** importées de Jomo sont converties en listes de sites approximatives.

## Installation (depuis les sources)

Prérequis : macOS 14 ou plus récent, et les outils en ligne de commande d'Apple
(`xcode-select --install`). Xcode n'est pas nécessaire.

```bash
git clone https://github.com/benoiteveillard/bloqus-app.git
cd bloqus-app
```

Une seule fois, créez un certificat de signature local. Sans lui, macOS redemande les
autorisations navigateur après chaque recompilation. macOS demande votre mot de passe :

```bash
./scripts/create-signing-cert.sh
```

Construire, installer dans `~/Applications` et lancer :

```bash
./scripts/build-app.sh --install
```

Lors de la signature, macOS peut demander si `codesign` peut utiliser la clé
« Bloqus Local Signing » : choisissez **Toujours autoriser**.

Pour lancer Bloqus à l'ouverture de session : Réglages › Général › Démarrage.

## Données

Tout est dans `~/Library/Application Support/Bloqus/` :

| Fichier | Contenu |
|---|---|
| `config.json` | règles, groupes, pauses, réglages de déblocage (éditable à la main) |
| `stats.json` | statistiques agrégées par jour (400 jours max) |
| `blocked.html` | page affichée à la place des sites bloqués |

Désinstaller : supprimer `~/Applications/Bloqus.app` et ce dossier.

## Développement

```bash
./scripts/test.sh              # tests (Swift Testing, fonctionne sans Xcode)
./scripts/check-strings.sh     # vérifie que chaque texte a sa traduction anglaise
swift run bloqusctl status     # état courant en ligne de commande
swift run bloqusctl import-jomo   # aperçu de l'import Jomo (n'écrit rien)
```

L'icône est dessinée par code. Pour la retoucher, modifier `scripts/make-icon.swift`, puis :

```bash
swift scripts/make-icon.swift && iconutil -c icns Resources/AppIcon.iconset -o Resources/AppIcon.icns
```

- `Sources/BloqusCore` : logique pure et testée (horaires, domaines, config, import, stats).
- `Sources/Bloqus` : app SwiftUI (barre de menus, réglages, blocage apps et navigateurs).
- `Sources/bloqusctl` : outil de debug en ligne de commande.

`BLOQUS_CONFIG=/chemin/config.json` permet de lancer l'app ou `bloqusctl` sur une config
de test sans toucher à la vôtre.

Le fonctionnement interne et les choix techniques sont décrits dans
[ARCHITECTURE.md](ARCHITECTURE.md).

## Contribuer

Les retours et contributions sont bienvenus, en particulier pour tester Bloqus avec
Vivaldi, Brave, Edge ou Arc. Voir [CONTRIBUTING.md](CONTRIBUTING.md).

## Licence

Copyright © 2026 Benoît Eveillard.

Bloqus est un logiciel libre distribué sous licence
[GNU GPL v3.0](LICENSE) : vous pouvez l'utiliser, l'étudier, le modifier et le
redistribuer, à condition que les versions redistribuées restent sous la même licence.
