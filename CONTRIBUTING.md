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
- L'interface est en français. Les messages de commit aussi, de préférence.

## Licence

En contribuant, vous acceptez que votre contribution soit distribuée sous licence
[GPL-3.0](LICENSE), comme le reste du projet.
