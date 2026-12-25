# Sillon

App macOS de gestion des métadonnées audio. SwiftUI, Swift 6, macOS 26 minimum. Projet personnel, équipe `A6GX9BV832`.

## Repères

- `TagKit/` : le moteur, un paquet Swift sans interface ni dépendance. Lecture et écriture des tags, M3U, modèles de noms, traitement par lot. `tagtool` l'expose en ligne de commande.
- `Sillon/Model/` : `Library` (morceaux, playlists, annulation, enregistrement), `Browser` (ce que montre la fenêtre), `TrackFiles` (travail sur le disque).
- `Sillon/App/AppModel.swift` : actions partagées par les menus, la barre d'outils et les menus contextuels.
- `Sillon/Organize/` : rangement des dossiers d'après les tags. `Sillon/Device/` : copie sur carte SD ou baladeur, avec son carnet `.sillon.json`, et conversion en AAC.
- `Sillon/Online/` : recherche d'un album sur MusicBrainz et complétion des tags, reconnaissance d'un morceau par Shazam. `Sillon/Statistics/` : la bibliothèque en chiffres.
- `Sillon/Guide/` : le guide et le didacticiel. Le texte du guide est dans `Sillon/Resources/Guide.md` et sa traduction `Guide.en.md`, lus par l'app et lisibles sur GitHub.
- `Sillon/Assistant/` : le serveur MCP. L'app lancée avec `--mcp` (voir `Launcher`) parle à un assistant par l'entrée et la sortie standard, sans fenêtre.
- `docs/JOURNAL.md` : choix faits et pourquoi.

## Règles

- Commentaires, documentation, textes affichés et commits en français ; identifiants en anglais.
- Un texte affiché s'écrit en français dans le code, par `Text("…")` ou `String(localized: "…")`, moteur compris. `scripts/strings.sh` le relève dans `Localizable.xcstrings` ; y ajouter l'anglais, et les pluriels des deux langues. Un texte partagé entre deux sens demande deux formulations.
- L'app est isolée au `MainActor` par défaut. Les valeurs du modèle sont `nonisolated`, le travail sur les fichiers passe par `@concurrent`.
- Une modification passe par `Library.edit`, `type` ou `apply` : ces méthodes gèrent l'annulation et l'état « non enregistré ».
- Une cellule de `Table`, une ligne de `List` et un menu contextuel reçoivent `AppModel` en paramètre, jamais par `@Environment` : SwiftUI les dessine parfois avant de leur transmettre l'environnement, et l'app s'arrête.
- `TrackRow.fileURL` est le fichier sur le disque, `url` celui qu'il aura après l'enregistrement. Lire un fichier passe toujours par `fileURL`.
- Le moteur ne réécrit que ce qui a changé, et garde tout ce qu'il ne comprend pas. Toute écriture est atomique.
- Sur un support amovible, ne toucher qu'à ce que le carnet dit copié par Sillon, et passer par `FileStream` : il retire les « ._ » que macOS sème sur les disques FAT.
- Le serveur MCP n'écrit jamais `library.json`, refuse tout fichier hors de la bibliothèque, et rend un aperçu tant que `apply` n'est pas vrai. Avec `--mcp`, rien d'autre que le protocole ne va sur la sortie standard.
- Ce qui change pour l'utilisateur change aussi dans `Guide.md` et `Guide.en.md`, bloc pour bloc. Un nouveau chapitre s'ajoute à `GuideTopic`.
- Vers Internet, `Sillon/Online/` n'envoie que l'artiste, l'album et le nombre de morceaux ; pour la reconnaissance, une empreinte sonore à Shazam, puis, si l'album manque, l'ISRC ou le titre et l'artiste à MusicBrainz. La pochette se télécharge chez Apple.
- Un résultat de Shazam affiché porte son lien Apple Music.
- Un paquet ajouté ou mis à jour : relancer `scripts/licenses.sh`, qui rassemble les licences montrées dans « À propos de Sillon ».
- La clé privée Sparkle est dans le trousseau, compte `sillon`. Elle n'entre jamais dans le dépôt.

## Vérifier

- `scripts/test.sh` avant chaque commit.
- `scripts/test-ui.sh` après un changement dans une vue, et toujours avant de publier : il attrape une vue qui arrête l'app en se dessinant. Une feuille, une fenêtre ou une rubrique ajoutée s'ajoute aussi à `StressScenario`.
- `scripts/verify-with-mutagen.sh` après un changement dans l'écriture des tags : mutagen relit nos fichiers.
- `scripts/test-device.sh` après un changement dans `Sillon/Device/`.
- `uv run scripts/test-mcp.py` après un changement dans `Sillon/Assistant/` ou dans le démarrage de l'app.
- `scripts/capture.sh` pour voir l'interface, `LANGUE=en scripts/capture.sh` pour la voir en anglais. `scripts/test-update.sh` après un changement qui touche Sparkle ou la fermeture de l'app.
