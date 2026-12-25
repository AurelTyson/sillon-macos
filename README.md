<img src="docs/captures/icone.png" width="128" alt="Icône de Sillon">

# Sillon

Sillon range les métadonnées de ta musique sur Mac : titres, artistes, pochettes, paroles, et tout le reste.
Une app native en SwiftUI, pour macOS 26 et suivants.

![Un album ouvert dans Sillon](docs/captures/album.png)

## Installer

Télécharge la [dernière version](https://github.com/AurelTyson/sillon-macos/releases/latest), ouvre l'archive et glisse Sillon dans le dossier Applications.

L'app n'est pas encore notarisée par Apple : macOS la bloque au premier lancement. Pour l'autoriser, va dans Réglages Système › Confidentialité et sécurité.

## Ce qu'on peut faire

- **Tout modifier** dans les MP3, M4A (AAC et Apple Lossless), FLAC, WAV et AIFF : une quarantaine de champs nommés, les images, les paroles, et les champs propres à chaque format.
- **Modifier plusieurs morceaux d'un coup** : sélectionne-les, ce que tu tapes va dans tous. « Valeurs multiples » signale les champs qui diffèrent.
- **Traiter par lot** (⌘B) : enchaîne des étapes (remplir, rechercher et remplacer, changer la casse, nettoyer, numéroter, lire le nom du fichier, renommer, réduire les pochettes) et vois le résultat avant de l'appliquer. Une suite d'étapes se garde comme recette.
- **Faire des playlists**, à la main ou avec des règles, et les **exporter en M3U ou M3U8** (⌘E), avec ou sans copie des morceaux.
- **Ranger la bibliothèque** (⇧⌘L) : les fichiers d'un dossier se rangent d'après leurs tags, par exemple `Artiste/Album/01 - Titre.mp3`. Sillon montre d'abord ce qui bouge, et retire les dossiers devenus vides.
- **Copier sur un baladeur** (⇧⌘D) : toute la bibliothèque, ou quelques playlists, part sur une carte SD ou une clé. La fois suivante, seul ce qui a changé est recopié.
- **Repérer ce qui cloche** : morceaux incomplets, doublons, fichiers disparus.

| Modifier toute une sélection | Traiter par lot, avec aperçu |
| --- | --- |
| ![Huit morceaux modifiés ensemble](docs/captures/plusieurs.png) | ![Trois étapes et leur résultat](docs/captures/lot.png) |
| **Ranger d'après les tags** | **Copier sur une carte SD** |
| ![Des fichiers en vrac et leur future place](docs/captures/ranger.png) | ![Les morceaux à copier sur la carte](docs/captures/baladeur.png) |
| **Exporter en M3U** | **Parcourir ses albums** |
| ![Export de deux playlists](docs/captures/export-sombre.png) | ![Les albums en mode sombre](docs/captures/albums-sombre.png) |

Ranger et copier sur un baladeur arriveront avec la version 1.1.0. D'ici là, il faut compiler le projet.

Rien n'est écrit dans les fichiers avant d'enregistrer (⌘S), et tout s'annule avec ⌘Z. Seule exception : « Ranger » déplace les fichiers tout de suite, et ⌘Z puis ⌘S les ramènent.

### Sur un baladeur

- Les morceaux sont copiés dans l'ordre, car beaucoup de lecteurs les jouent dans l'ordre où ils ont été écrits.
- Les tags des MP3 y sont écrits en ID3v2.3, que tous les lecteurs comprennent. Les fichiers du Mac ne changent pas.
- Sillon ne remplace et ne supprime que ce qu'il a copié. Il s'en souvient grâce à un fichier caché, `.sillon.json`, posé à côté des morceaux.
- Une copie interrompue reprend où elle en était.
- L'audio n'est pas converti : un FLAC reste un FLAC. Une option permet de ne copier que les MP3.

## Raccourcis

| Touches | Action |
| --- | --- |
| ⌘O | Ajouter des morceaux, des dossiers ou des playlists |
| ⌘S | Écrire les modifications dans les fichiers |
| ⌘B | Traitement par lot |
| ⌘E, ⇧⌘E | Exporter la vue, ou toutes les playlists |
| ⇧⌘L | Ranger la bibliothèque |
| ⇧⌘D | Copier sur un baladeur |
| ⇧⌘C, ⇧⌘V | Copier et coller les tags |
| ⌃⌘0 à ⌃⌘5 | Noter |
| Espace | Lire ou mettre en pause |
| ⌥⌘I | Afficher ou masquer l'éditeur |

## Compiler

Il faut Xcode 27, [SwiftLint](https://github.com/realm/SwiftLint) pour `scripts/test.sh` et [uv](https://docs.astral.sh/uv/) pour les scripts Python.
Le projet est signé avec mon équipe : choisis la tienne dans Xcode, onglet *Signing & Capabilities*.

```bash
scripts/build.sh          # compile l'app (Debug)
scripts/test.sh           # tests du moteur, de l'app, et SwiftLint
scripts/test-device.sh    # essaie la copie sur une vraie carte FAT32 (image disque)
uv run scripts/demo-library.py                               # fabrique une discothèque fictive dans .build/demo
scripts/capture.sh docs/captures album lot sombre:playlist   # refait des captures avec cette discothèque
```

## Publier une version

1. Écrire les nouveautés dans `docs/versions/1.1.0.md` et commiter.
2. Lancer `scripts/release.sh 1.1.0`. Le script compile, signe et prépare le flux Sparkle dans `dist/`, puis affiche les commandes qui publient.

`scripts/test-update.sh` essaie une vraie mise à jour en local, sans rien publier.

L'app cherche ses mises à jour dans les versions GitHub de `AurelTyson/sillon-macos` : le dépôt doit être public.
Pour que l'app s'ouvre sans avertissement sur un autre Mac, il faut aussi un certificat *Developer ID Application* et la notarisation (variable `NOTARY_PROFILE`).
