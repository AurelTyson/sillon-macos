<img src="docs/captures/icone.png" width="128" alt="Icône de Sillon">

# Sillon

Sillon range les métadonnées de ta musique sur Mac : titres, artistes, pochettes, paroles, et tout le reste.
Une app native en SwiftUI, pour macOS 26 et suivants, en français et en anglais.

*Sillon is a native macOS app that edits and organizes your music's tags. It is available in English: [download it](https://github.com/AurelTyson/sillon-macos/releases/latest), then read the [guide](Sillon/Resources/Guide.en.md).*

![Un album ouvert dans Sillon](docs/captures/album.png)

## Installer

Télécharge la [dernière version](https://github.com/AurelTyson/sillon-macos/releases/latest), ouvre l'archive et glisse Sillon dans le dossier Applications.

L'app est signée et notarisée par Apple. Ensuite, elle se met à jour toute seule.

## Ce qu'on peut faire

- **Tout modifier** dans les MP3, M4A (AAC et Apple Lossless), FLAC, WAV et AIFF : une quarantaine de champs nommés, les images, les paroles, et les champs propres à chaque format.
- **Modifier plusieurs morceaux d'un coup** : sélectionne-les, ce que tu tapes va dans tous. « Valeurs multiples » signale les champs qui diffèrent.
- **Traiter par lot** (⌘B) : enchaîne des étapes (remplir, rechercher et remplacer, changer la casse, nettoyer, numéroter, lire le nom du fichier, renommer, réduire les pochettes) et vois le résultat avant de l'appliquer. Une suite d'étapes se garde comme recette.
- **Compléter un album depuis Internet** (⇧⌘I) : titres, numéros, date, genre, label et pochette viennent de MusicBrainz. Tu choisis l'édition, tu vois l'avant et l'après, puis tu appliques.
- **Reconnaître un morceau au son** (⇧⌘K) : Shazam écoute un extrait et remplit le titre, l'artiste, l'album, le genre, la date et la pochette. MusicBrainz aide quand l'album manque. Seule une empreinte du son quitte le Mac.
- **Faire des playlists**, à la main ou avec des règles, et les **exporter en M3U ou M3U8** (⌘E), avec ou sans copie des morceaux.
- **Ranger la bibliothèque** (⇧⌘L) : les fichiers d'un dossier se rangent d'après leurs tags, par exemple `Artiste/Album/01 - Titre.mp3`. Sillon montre d'abord ce qui bouge, et retire les dossiers devenus vides.
- **Copier sur un baladeur** (⇧⌘D) : toute la bibliothèque, ou quelques playlists, part sur une carte SD ou une clé. La fois suivante, seul ce qui a changé est recopié. Les FLAC, WAV et AIFF peuvent être convertis en AAC au passage, sans toucher aux originaux.
- **Voir sa bibliothèque en chiffres** : genres, décennies, artistes, formats, qualité du son, notes. Un clic sur une barre ouvre les morceaux qu'elle compte.
- **Repérer ce qui cloche** : morceaux incomplets, doublons, fichiers disparus.
- **Laisser faire un assistant IA** : Claude, ou un autre, cherche dans la bibliothèque et corrige les tags par [MCP](#avec-un-assistant-ia-mcp).

| Modifier toute une sélection | Traiter par lot, avec aperçu |
| --- | --- |
| ![Huit morceaux modifiés ensemble](docs/captures/plusieurs.png) | ![Trois étapes et leur résultat](docs/captures/lot.png) |
| **Ranger d'après les tags** | **Copier sur une carte SD** |
| ![Des fichiers en vrac et leur future place](docs/captures/ranger.png) | ![Les morceaux à copier sur la carte](docs/captures/baladeur.png) |
| **Compléter depuis Internet** | **Statistiques** |
| ![Les éditions trouvées et ce qu'elles changent](docs/captures/internet.png) | ![Genres, décennies et artistes en barres](docs/captures/statistiques.png) |
| **Reconnaître un morceau au son** | **Playlists à règles** |
| ![Les morceaux reconnus par Shazam et leurs nouveaux tags](docs/captures/shazam.png) | ![Les règles d'une playlist intelligente](docs/captures/regles.png) |
| **Exporter en M3U** | **Parcourir ses albums** |
| ![Export de deux playlists](docs/captures/export-sombre.png) | ![Les albums en mode sombre](docs/captures/albums-sombre.png) |

Rien n'est écrit dans les fichiers avant d'enregistrer (⌘S), et tout s'annule avec ⌘Z. Seule exception : « Ranger » déplace les fichiers tout de suite, et ⌘Z puis ⌘S les ramènent.

## Mode d'emploi

Au premier lancement, un court didacticiel fait essayer Sillon sur des morceaux d'exemple. On le revoit par le menu **Aide › Revoir le didacticiel**.

Le [guide de Sillon](Sillon/Resources/Guide.md) explique tout, des premiers pas aux [raccourcis](Sillon/Resources/Guide.md#raccourcis). Il s'ouvre aussi dans l'app avec ⌘?, et le bouton « ? » d'une fenêtre mène au bon chapitre.

| Le didacticiel | Le guide |
| --- | --- |
| ![Trois morceaux d'exemple à modifier](docs/captures/didacticiel-3.png) | ![Le chapitre sur le traitement par lot](docs/captures/guide-batch.png) |

## Avec un assistant IA (MCP)

Sillon est aussi un serveur [MCP](https://modelcontextprotocol.io), bâti sur le [SDK Swift officiel](https://github.com/modelcontextprotocol/swift-sdk). Un assistant peut chercher des morceaux, lire et corriger leurs tags, et créer des playlists M3U8.

Avec Claude Code, une fois Sillon dans le dossier Applications :

```bash
claude mcp add --scope user sillon -- /Applications/Sillon.app/Contents/MacOS/Sillon --mcp
```

Pour l'app Claude, Cursor et les autres :

```json
{
  "mcpServers": {
    "sillon": {
      "command": "/Applications/Sillon.app/Contents/MacOS/Sillon",
      "args": ["--mcp"]
    }
  }
}
```

**Sillon › Réglages › Assistant IA** copie l'une ou l'autre avec le bon chemin.

![Les boutons qui copient la commande et la configuration](docs/captures/reglages-assistant.png)

L'assistant ne voit que les morceaux de la bibliothèque, et ne peut ni supprimer, ni déplacer, ni renommer un fichier. Il reçoit un aperçu tant qu'il ne demande pas expressément d'écrire. Le serveur tourne sur le Mac et n'écoute pas sur le réseau, mais ce que l'assistant lit part chez son fournisseur. Le [guide](Sillon/Resources/Guide.md#avec-un-assistant-ia) détaille les outils et les précautions.

## Compiler

Il faut Xcode 27, [SwiftLint](https://github.com/realm/SwiftLint) pour `scripts/test.sh` et [uv](https://docs.astral.sh/uv/) pour les scripts Python.
Le projet est signé avec mon équipe : choisis la tienne dans Xcode, onglet *Signing & Capabilities*.

```bash
scripts/build.sh          # compile l'app (Debug)
scripts/test.sh           # tests du moteur, de l'app, et SwiftLint
scripts/test-device.sh    # essaie la copie sur une vraie carte FAT32 (image disque)
scripts/test-ui.sh        # reconnaît, enregistre et fait défiler dans toutes les rubriques, sur des copies de la discothèque fictive
scripts/strings.sh        # relève les textes à traduire dans le catalogue
uv run scripts/demo-library.py                               # fabrique une discothèque fictive dans .build/demo
uv run scripts/test-mcp.py                                   # parle au serveur MCP comme un assistant, avec cette discothèque
scripts/capture.sh docs/captures album lot sombre:playlist   # refait des captures avec cette discothèque (LANGUE=en pour l'anglais)
```

## Publier une version

1. Écrire les nouveautés dans `docs/versions/1.3.0.md` et commiter.
2. Lancer `scripts/release.sh 1.3.0`. Le script compile, signe et prépare le flux Sparkle dans `dist/`, puis affiche les commandes qui publient.

`scripts/test-update.sh` essaie une vraie mise à jour en local, sans rien publier.

L'app cherche ses mises à jour dans les versions GitHub de `AurelTyson/sillon-macos` : le dépôt doit être public.
Pour que l'app s'ouvre sans avertissement sur un autre Mac, le script la signe et la fait notariser. Il lui faut, une fois pour toutes :

- un certificat *Developer ID Application* dans le trousseau ;
- un profil créé avec `xcrun notarytool store-credentials sillon --team-id A6GX9BV832` et un mot de passe pour application.
