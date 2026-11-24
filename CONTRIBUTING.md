# Contribuer à Bloqus

Merci de votre intérêt ! Bloqus est un petit projet : les contributions simples et
ciblées sont les plus faciles à intégrer.

## Signaler un problème

- **Bug** : ouvrez une issue avec le modèle « Bug », en indiquant votre version de macOS
  et les étapes pour reproduire.
- **Navigateur** : Vivaldi, Brave, Edge, Arc et Chromium n'ont pas encore été testés. Si
  vous en utilisez un, le modèle « Test d'un navigateur » est très utile, que ça marche
  ou non.
- **Contourner Bloqus** n'est pas un bug en soi : la section « Ce que Bloqus ne fait pas »
  du README liste les limites connues et assumées. Une proposition pour en fermer une
  sans privilèges administrateur reste bienvenue.

## Proposer une modification

1. Pour un changement important, ouvrez d'abord une issue pour en discuter.
2. Créez une branche depuis `main`.
3. Vérifiez que tout compile et que les tests passent :

   ```bash
   swift build
   ./scripts/test.sh
   ```

4. Testez l'app pour de vrai si vous touchez à l'interface ou au blocage :

   ```bash
   ./scripts/build-app.sh --install
   ```

   Pour ne pas toucher à votre propre configuration, lancez l'app sur une config de test :
   `BLOQUS_CONFIG=/chemin/vers/config-test.json`.

5. Ouvrez une pull request en décrivant ce qui change et comment vous l'avez testé.

## Repères

- La logique pure (horaires, domaines, import, stats) va dans `Sources/BloqusCore` et
  s'accompagne de tests dans `Tests/BloqusCoreTests` (Swift Testing).
- L'app (`Sources/Bloqus`) reste fine : elle appelle `BloqusCore` et gère l'interface et
  les interactions avec macOS.
- Pas de dépendance externe, pas de réseau, pas de privilèges administrateur : ce sont
  des choix du projet. Voir [ARCHITECTURE.md](ARCHITECTURE.md).
- Les textes de l'interface s'écrivent en français dans le code, puis se traduisent (voir
  ci-dessous). Les messages de commit sont en français, de préférence.

## Traductions

L'interface est écrite en français dans le code ; les autres langues vivent dans
`Resources/<langue>.lproj/Localizable.strings`. La clé de chaque traduction est le texte
français tel qu'il apparaît dans le code (`Text("Nouveau blocage")`, `String(localized: …)`).

- **Après avoir ajouté ou modifié un texte**, lancez `./scripts/check-strings.sh` : il liste
  les traductions anglaises manquantes ou devenues inutiles. La CI le vérifie aussi.
- **Ajouter une langue** : créez `Resources/xx.lproj/Localizable.strings` (en partant de
  `en.lproj`), ajoutez `xx` à `CFBundleLocalizations` dans `Resources/Info.plist` et un cas
  à `AppLanguage` dans `Sources/Bloqus/Language.swift`.
- **Voir le résultat sans tout cliquer** : en debug, Bloqus peut dessiner chaque page dans
  un PNG (voir `Sources/Bloqus/Snapshot.swift`).

## Licence

En contribuant, vous acceptez que votre contribution soit distribuée sous licence
[GPL-3.0](LICENSE), comme le reste du projet.
