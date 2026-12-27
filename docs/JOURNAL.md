# Journal

## 25 décembre 2026 : première version

**Moteur écrit pour l'app.** AVFoundation lit les tags mais n'écrit pas les MP3, et TagLib amène du C++. TagKit lit et écrit ID3 (2.2 à 2.4, et v1), Vorbis/FLAC, MP4 et les blocs WAV/AIFF, et ne réécrit que les champs modifiés. mutagen sert de second avis.

**Rien n'est écrit sans enregistrer.** On prépare ses changements, on les voit (point rouge, rubrique « Non enregistrés »), puis ⌘S écrit. Les renommages suivent la même règle.

**La saisie est un cas à part.** Taper dans un champ met à jour les morceaux à chaque lettre, mais ne retrie pas le tableau et ne crée qu'une étape d'annulation.

**La fermeture est synchrone.** `applicationShouldTerminate` ne rend pas `.terminateLater` : si la demande vient d'une tâche du fil principal, comme Sparkle peut le faire, une autre tâche ne pourrait jamais répondre et l'app resterait figée.

**Pas de bac à sable.** L'app écrit là où se trouve la musique, y compris sur des disques externes, et relit ses dossiers à chaque lancement.

**Mises à jour.** Sparkle, avec le flux `appcast.xml` joint à la dernière version GitHub. Il ne contient que la dernière version. `scripts/test-update.sh` l'a vérifié de bout en bout, archive altérée comprise.

**Icône.** Format Icon Composer (`AppIcon.icon`) : deux dessins SVG et un fond, macOS ajoute le relief.

**Publication.** Dépôt public et première version sur GitHub le jour même, sans certificat Developer ID : l'app s'ouvre sans avertissement sur le Mac qui l'a compilée, macOS la bloque ailleurs.

**Ranger passe par l'enregistrement ordinaire.** Le rangement est une modification comme une autre, enregistrée aussitôt : il s'annule comme le reste. Les morceaux sans artiste, album ou titre ne bougent que si on le demande. Seuls les dossiers vidés par le rangement sont supprimés, et `rmdir` refuse de toute façon un dossier qui contient quelque chose.

**Copie sur un baladeur : un carnet sur la carte.** `.sillon.json` note ce que Sillon a copié. Ce qui n'y figure pas appartient à l'utilisateur, et n'est ni remplacé ni supprimé, même quand c'est le même morceau. Le carnet est remplacé d'un seul coup, pour survivre à une carte arrachée.

**Les « ._ » sur les cartes.** Sur un disque FAT, macOS pose un fichier « ._Nom » à côté de chaque fichier et de chaque dossier, et bien des baladeurs les prennent pour des morceaux illisibles. `FileManager` ne les montre pas : il a fallu lire le dossier avec `readdir` pour les voir, puis les retirer. `scripts/test-device.sh` le vérifie sur une image FAT32.

**Pas de conversion audio.** Convertir un FLAC en MP3 demande un encodeur que macOS n'a pas. L'app prévient et propose de ne copier que les MP3. (La 1.3.0 convertit en AAC, voir plus bas.)

**Version 1.1.0, le même jour.** La 1.0.0 téléchargée depuis GitHub a trouvé et installé la 1.1.0 toute seule : la chaîne de mise à jour marche pour de vrai.

**Notarisation (1.1.1).** Avec plusieurs équipes sur le même compte Apple, Xcode n'arrivait pas à créer le certificat Developer ID : il a été demandé depuis Trousseaux d'accès et créé sur developer.apple.com, en y choisissant l'équipe. `release.sh` s'arrête si Apple refuse l'app ou si macOS ne l'accepte pas.

**Guide et didacticiel (1.2.0).** Le guide est un seul fichier Markdown, `Guide.md` : l'app l'affiche et GitHub aussi, donc rien n'est écrit deux fois. Des tests vérifient que chaque lien mène quelque part et que les raccourcis annoncés existent dans les menus. Le didacticiel fait essayer au lieu de montrer : il passe par le vrai moteur, sur des morceaux qui n'ont pas de fichier. Il s'ouvre quand aucune bibliothèque n'existe sur le disque, sans réglage à retenir : ceux qui ont déjà la leur ne sont pas dérangés.

Un panneau d'ouverture ne se lance ni pendant `onDismiss` (la feuille reste figée derrière) ni dans une `Task` (le fil principal reste bloqué) : il attend le tour suivant de la boucle d'événements.

**Serveur MCP (1.2.0).** Bâti sur le SDK Swift officiel, sorti en 1.0 le 16 décembre 2026. C'est l'app elle-même, lancée avec `--mcp` : pas de second programme à signer ni à mettre à jour, et les réglages d'écriture valent aussi pour l'assistant. Il lit `library.json` sans jamais l'écrire, car l'app peut être ouverte au même moment ; elle voit ensuite les fichiers changés comme après n'importe quelle autre app. Pour cela, il change toujours la date des fichiers, même quand le réglage demande de la garder.

Le prix est le poids du SDK et de ses dépendances : le téléchargement passe d'environ 5,5 à 12 Mo.

Il ne renomme pas : l'app prendrait le fichier pour un nouveau morceau et les playlists le perdraient. Il ne crée pas non plus de playlist dans la barre latérale, seulement un fichier M3U8.

**Compléter depuis Internet (1.3.0).** MusicBrainz est libre, sans compte ni clé, et ses pochettes viennent de Cover Art Archive. L'utilisateur choisit l'édition : deux éditions d'un même album n'ont pas les mêmes pistes, et se tromper en silence serait pire que demander. Par défaut, seul ce qui manque est rempli. Sillon attend une seconde entre deux demandes, comme le service le veut, et n'envoie que l'artiste, l'album et le nombre de morceaux.

**Conversion en AAC (1.3.0).** macOS sait fabriquer de l'AAC, pas du MP3. Seuls les formats sans perte sont convertis : passer un MP3 en AAC l'abîmerait une seconde fois. Le carnet retient le débit choisi, pour savoir quoi refaire quand il change. Quatre morceaux se préparent d'avance pendant que la carte écrit.

**Statistiques (1.3.0).** Une barre ouvre les morceaux qu'elle compte : le chiffre mène à ce qu'il faut corriger. La qualité vient du format et du débit, l'app ne prétend pas deviner un faux FLAC.

**Anglais (1.3.0).** Le français reste la langue du code, et les textes français servent de clés : on lit l'interface dans le code. Un seul catalogue, dans l'app : le moteur y cherche ses textes par `Bundle.main`, et reste en français quand il n'y en a pas, comme dans `tagtool`. Un Mac réglé dans une troisième langue affiche l'anglais (`DEVELOPMENT_LANGUAGE`). Les jetons des modèles de noms existent dans les deux langues et se lisent dans les deux, pour qu'un modèle gardé survive à un changement de langue. Des tests refusent un texte sans traduction et comparent les deux guides bloc par bloc.

**Reconnaître avec Shazam (1.4.0).** Shazam remplit les tags lui-même : titre, artiste, album, numéro, date, genre, compositeur et pochette. Le premier essai ne prenait que des données de MusicBrainz, qui ne connaissait qu'un morceau reconnu sur cinq : il fallait recopier le reste à la main. MusicBrainz ne sert plus que si Shazam ignore l'album, par le code ISRC, ou à défaut le titre et l'artiste. Un même enregistrement y figure sur des dizaines de disques : l'album déjà écrit dans les tags l'emporte, puis l'album d'origine, puis le single, et les compilations en dernier.

Le service ShazamKit s'active sur l'identifiant de l'app, dans le portail développeur. On lit qu'une app Developer ID doit aussi embarquer un profil : mesuré, il ne change rien (7 demandes acceptées sur 12 sans, 6 avec, le jour de l'activation). Apple refusait encore au hasard une demande sur deux, et MusicBrainz, saturé, deux sur trois : les deux se réessaient, à rythme constant. Donner un contact à MusicBrainz n'y change rien (4 demandes acceptées sur 14 avec, 4 sans) : Sillon n'en envoie pas.

**Plantage à l'enregistrement, corrigé en 1.4.1.** Une cellule du tableau lisait `AppModel` dans l'environnement SwiftUI, absent quand macOS la dessine trop tôt : l'app s'arrêtait, en enregistrant ou en faisant défiler. Le défaut datait de la 1.0.0. Les tests ne dessinent aucune fenêtre et ne pouvaient pas le voir : `scripts/test-ui.sh` rejoue maintenant ce parcours dans la vraie app, puis ouvre toutes les feuilles et les fenêtres. Il plantait à chaque fois avant la correction, et n'a trouvé le défaut nulle part ailleurs.

La 1.4.0 s'est mise à jour toute seule vers la 1.4.1 depuis GitHub. Pour refaire cet essai, ouvrir l'app avec `open` : lancée depuis un terminal, macOS lui interdit de remplacer une app notarisée, et Sparkle demande au lieu d'installer.

**Shazam remplace tout par défaut (1.4.2).** Jusque-là, il ne remplissait que les champs vides. Un fichier téléchargé a presque toujours un titre, du genre « Artiste - Titre (Official Video) », et rien d'autre : tout se remplissait sauf lui, et on croyait à un défaut. « Ce qui manque » reste au choix dans la fenêtre. Quand le morceau change d'album, l'artiste d'album, les numéros et les totaux de l'ancien s'effacent si Shazam ne les donne pas : « 4 sur 40 » n'aurait pas de sens.

**Playlists pour TempoTec et HiBy (1.5.0).** Les baladeurs sous HiBy OS ne cherchent leurs playlists que dans `playlist_data`, à la racine de la carte. Sources : le test du TempoTec V1 par HiFi Oasis (dossier, `.m3u`, chemins relatifs avec « \\ ») et le guide de HiBy pour d'autres modèles (UTF-8 avec marque conseillé). La liste ne contient que des chemins, comme dans leurs exemples, après un `#EXTM3U` : si un lecteur ne connaît pas la marque, il n'abîme que cette ligne. Le carnet reste dans le dossier de musique et note ces playlists sous « playlist_data/Nom.m3u », une forme que les versions d'avant ignorent sans dommage. Pas encore essayé sur l'appareil.

**« À ranger » ne s'ouvrait pas (1.5.0).** Les trois lignes de cette section posaient `badge` après `tag`. Dans cet ordre, la liste ne voit plus l'étiquette et refuse la sélection, sans rien signaler. Les épreuves changeaient de rubrique par le modèle et ne pouvaient pas le voir : elles demandent maintenant à la barre latérale elle-même de choisir chaque ligne.

### Reste à faire

- Essayer la copie sur un vrai baladeur : elle n'a été vérifiée que sur une image disque.
- En passant à « Récents », macOS signale une « reentrant operation » dans le tableau, quand le tri change avec la rubrique. Sans effet aujourd'hui, à surveiller.

