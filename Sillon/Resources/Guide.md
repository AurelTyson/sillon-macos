# Guide de Sillon

Ce guide se lit aussi dans l’app : menu **Aide › Guide de Sillon**, ou ⌘?.

## Premiers pas

Sillon corrige et range les informations de ta musique : titres, artistes, pochettes, paroles. On les appelle des tags, et ils sont écrits dans les fichiers eux-mêmes. Toutes tes autres apps en profitent.

1. **Ajoute ta musique.** Dépose un dossier dans la fenêtre, ou choisis-le avec ⌘O. Des morceaux seuls et des playlists M3U marchent aussi.
2. **Corrige.** Sélectionne un ou plusieurs morceaux, et modifie leurs tags dans l’éditeur, à droite.
3. **Enregistre.** Avec ⌘S, Sillon écrit tes modifications dans les fichiers. Avant ça, rien ne change sur le disque.

### Où est ma musique ?

Là où tu l’as mise. Sillon ne copie pas tes fichiers et ne les déplace pas, sauf si tu le lui demandes.

Il retient les dossiers que tu ajoutes : ce sont les **dossiers suivis**, en bas de la barre latérale. Un morceau que tu y déposes plus tard apparaît tout seul quand tu reviens dans Sillon.

### Quels fichiers ?

MP3, M4A (AAC et Apple Lossless), FLAC, WAV et AIFF.

### Revoir le didacticiel

Il s’ouvre au premier lancement, et tu le retrouves dans le menu **Aide › Revoir le didacticiel**.

## Parcourir la bibliothèque

La barre latérale présente ta musique de plusieurs façons. **Morceaux** montre tout, et **Ajouts récents** les trente derniers jours. **Albums**, **Artistes** et **Genres** montrent des vignettes : un clic les sélectionne, un double-clic les ouvre.

La recherche, en haut à droite, porte sur le titre, l’artiste, l’album, le genre, le compositeur, le commentaire et le nom du fichier. Les accents et les majuscules ne comptent pas.

### Ce qui reste à faire

La section **À ranger** rassemble ce qui demande ton attention :

- **Non enregistrés** : les morceaux modifiés, pas encore écrits sur le disque.
- **À compléter** : ceux à qui il manque un titre, un artiste, un album, un numéro de piste, un genre, une année ou une pochette. Les boutons du haut n’en gardent qu’une partie.
- **Doublons** : même artiste, même titre, et une durée à trois secondes près.

### Les statistiques

**Statistiques** montre ta bibliothèque en chiffres : genres, décennies, artistes, formats, qualité du son, notes, et ce qui manque aux morceaux. Un clic sur une barre ouvre les morceaux qu’elle compte ; la flèche en haut à gauche ramène aux statistiques. La recherche s’y applique aussi : tape un artiste pour ne voir que ses chiffres.

La qualité se lit d’après le format et le débit du fichier. Elle ne dit pas si un FLAC a été fabriqué à partir d’un MP3.

### Le tableau

- Clique sur un en-tête pour trier.
- Fais un clic droit sur les en-têtes pour choisir les colonnes : BPM, tonalité, débit, date d’ajout et d’autres sont cachées au départ.
- Double-clique sur un morceau pour l’écouter. La barre d’espace lance la lecture et la met en pause.

### Retirer des morceaux

La touche Supprimer retire les morceaux choisis de la bibliothèque. Les fichiers restent sur ton Mac, et ⌘Z fait revenir les morceaux.

Pour un dossier suivi, fais un clic droit sur son nom : tu peux arrêter de le suivre, avec ou sans ses morceaux.

## Modifier les tags

L’éditeur, à droite, agit sur toute la sélection. S’il est caché, ⌥⌘I le ramène.

**Plusieurs morceaux à la fois :** ce que tu tapes va dans tous. « Valeurs multiples » signale un champ qui n’est pas le même partout. Tant que tu n’y touches pas, chaque morceau garde le sien.

Quatre onglets se partagent le travail :

- **Tags** : les champs courants, puis les détails, les crédits et l’ordre de tri. « Autres champs » montre ceux que Sillon ne connaît pas par leur nom, et permet d’en ajouter.
- **Images** : la pochette et les autres images du morceau.
- **Paroles** : le texte de la chanson.
- **Fichier** : le nom du fichier, son format, son débit, sa taille.

### Changer une pochette

Dépose une image sur la pochette, depuis le Finder ou un navigateur. Tu peux aussi cliquer dessus pour choisir un fichier, ou faire un clic droit pour coller une image, l’enregistrer ou la retirer.

### Copier les tags d’un morceau à l’autre

⇧⌘C copie les tags du premier morceau sélectionné, et ⇧⌘V les colle dans la sélection. Ce qui est propre à un morceau n’est pas collé : titre, numéro de piste, paroles, note et code ISRC.

### Noter

Clique sur les étoiles, ou tape ⌃⌘1 à ⌃⌘5. ⌃⌘0 retire la note.

## Enregistrer et annuler

Une modification reste dans Sillon jusqu’à ce que tu enregistres avec ⌘S. En attendant, un point coloré la signale, et la rubrique **Non enregistrés** les rassemble.

- ⌘Z annule la dernière action, ⇧⌘Z la rétablit. Une action sur mille morceaux s’annule d’un coup.
- « Annuler les modifications », dans l’éditeur ou au clic droit, ramène un morceau à ce qui est sur le disque.
- Si tu quittes avec des modifications en attente, Sillon te demande quoi en faire.

Après un enregistrement, ⌘Z marche encore : il remet les anciennes valeurs, qu’il reste à enregistrer.

Une seule commande agit tout de suite sur les fichiers : [Ranger](#ranger-les-dossiers).

## Traiter par lot

Pour corriger beaucoup de morceaux d’un coup, sélectionne-les et tape ⌘B. Sans sélection, le traitement porte sur tout ce qui est affiché.

Ajoute une ou plusieurs étapes. Elles s’enchaînent de haut en bas, et l’aperçu montre en direct ce qui change. Rien n’est fait avant de cliquer sur **Appliquer**, et ⌘Z annule le tout.

| Étape | Ce qu’elle fait |
| --- | --- |
| Remplir un champ | Écrit la même valeur partout. Elle peut contenir des jetons. |
| Vider des champs | Efface les champs choisis. |
| Copier un champ, Échanger deux champs | Déplace une valeur d’un champ à l’autre. |
| Rechercher et remplacer | Dans un, plusieurs ou tous les champs texte, avec des expressions régulières si besoin. |
| Changer la casse | Majuscule à chaque mot, au début, partout ou nulle part. |
| Nettoyer | Espaces en trop, accents abîmés, tirets bas, « feat. », commentaires. |
| Numéroter les pistes | Dans l’ordre affiché, en recommençant à chaque album si tu veux. |
| Lire le nom du fichier | Remplit les tags d’après le nom du fichier. |
| Renommer les fichiers | L’inverse : fabrique le nom d’après les tags. |
| Mettre une pochette, Réduire les pochettes, Retirer les images | Agit sur les images. |

« Lire le nom du fichier » et « Renommer les fichiers » s’appuient sur des [modèles de noms](#modèles-de-noms).

### Garder une recette

Une suite d’étapes qui te plaît se garde : **Recettes › Garder ces étapes…**. Elle sera là la prochaine fois.

### Écrire tout de suite

L’option **Écrire aussitôt dans les fichiers** enregistre sans attendre ⌘S.

## Compléter depuis Internet

⇧⌘I cherche un album sur MusicBrainz, une base libre et gratuite, et propose ce qui manque à tes morceaux : titres, artistes, numéros, date, genre, label et pochette.

1. Sélectionne un album. Avec plusieurs, Sillon les passe l’un après l’autre.
2. Vérifie l’artiste et l’album cherchés. Sans tags, Sillon part du nom du dossier.
3. Choisis une édition à gauche. Celles qui ont le bon nombre de pistes viennent en premier.
4. Regarde l’avant et l’après, puis applique. Rien n’est écrit avant ⌘S, et ⌘Z annule.

- **Ce qui manque** ne touche pas à ce que tu as déjà rempli. Les noms par défaut, comme « Piste 01 » ou « Unknown Artist », comptent comme vides.
- **Tout, en remplaçant** reprend l’édition telle quelle. Le menu **Champs** choisit ce qui est repris.
- Sillon reconnaît chaque piste à son titre, son numéro et sa durée. S’il se trompe, choisis la bonne dans la liste à droite du morceau.
- La date est celle de la première sortie de l’album, pas celle de la réédition.

Sillon n’envoie que l’artiste, l’album et le nombre de morceaux, à l’ouverture de cette fenêtre puis à chaque recherche. Les pochettes viennent de Cover Art Archive.

### Reconnaître un morceau au son

⇧⌘K fait écouter les morceaux sélectionnés à Shazam. C’est utile quand un fichier s’appelle « Piste 01 » et n’a aucun tag.

1. Sélectionne un ou plusieurs morceaux. L’écoute commence dès l’ouverture de la fenêtre.
2. À droite de chaque morceau, lis ce que Shazam a reconnu.
3. Vérifie ce qui change, et décoche ce que tu ne veux pas.
4. Applique. Rien n’est écrit avant ⌘S, et ⌘Z annule.

- Shazam donne le titre, l’artiste, l’album, le numéro, la date, le genre, le compositeur et la pochette, quand il les connaît.
- Si Shazam ne connaît pas l’album, Sillon le cherche sur MusicBrainz.
- Ce que Shazam connaît remplace ce qui est déjà rempli. Pour garder tes tags et ne remplir que les vides, choisis **Ce qui manque**. Le menu **Champs** choisit ce qui est repris.
- Un morceau paraît souvent sur plusieurs disques, et Shazam peut en nommer un autre que le tien. Avec **Ce qui manque**, ou si tu décoches **Album** dans **Champs**, Sillon garde le tien et n’ajoute ni numéro ni pochette.
- Pour l’artiste de l’album et le nombre de pistes, applique, puis complète l’album avec ⇧⌘I.

Le son ne quitte pas ton Mac : Shazam ne reçoit qu’une empreinte de courts extraits. La pochette vient des serveurs d’Apple. MusicBrainz n’est interrogé que si l’album manque : il reçoit le code ISRC du morceau, et s’il ne le trouve pas ainsi, son titre et son artiste.

## Modèles de noms

Un modèle décrit un nom de fichier avec des jetons entre accolades. `{piste} - {artiste} - {titre}` correspond à « 1 - Les Marées - Le Phare ».

| Jeton | Valeur |
| --- | --- |
| `{titre}` | Titre |
| `{artiste}` | Artiste |
| `{artistealbum}` | Artiste de l’album |
| `{album}` | Album |
| `{piste}`, `{disque}` | Numéro de piste, numéro de disque |
| `{annee}` | Année |
| `{genre}` | Genre |
| `{fichier}` | Nom actuel du fichier, quand on renomme |
| `{ignorer}` | Partie à laisser de côté, quand on lit un nom |

Le menu **Jetons**, à côté du champ, les propose tous.

- `{piste:2}` écrit le numéro sur deux chiffres : 01, 02, 03.
- Un `/` crée un dossier, ou lit celui où se trouve le fichier : `{artiste}/{album}/{piste:2} - {titre}`.
- Un champ vide emporte son séparateur : sans numéro de piste, `{piste} - {titre}` donne « Le Phare ».

Ces modèles servent aussi à [ranger les dossiers](#ranger-les-dossiers) et à [copier sur un baladeur](#copier-sur-un-baladeur).

## Playlists

⌘N crée une playlist vide, ⇧⌘N une playlist avec les morceaux sélectionnés. Tu peux ensuite glisser des morceaux sur son nom, ou directement depuis le Finder.

Dans une playlist, glisse un morceau pour changer sa place. Si tu as trié le tableau par une colonne, quitte la playlist et reviens-y pour retrouver ton ordre.

La touche Supprimer retire un morceau de la playlist, pas de la bibliothèque.

### Playlists intelligentes

⌥⌘N ouvre l’éditeur de règles. Une playlist intelligente se remplit toute seule avec les morceaux qui les respectent, par exemple « Note au moins 4 » et « Genre contient jazz ». Elle suit tes modifications au fur et à mesure.

### Ouvrir une playlist M3U

Dépose un fichier M3U ou M3U8 dans Sillon : la playlist et ses morceaux rejoignent ta bibliothèque. S’il manque des fichiers, Sillon les nomme.

## Exporter en M3U

⌘E exporte la sélection, ou tout ce qui est affiché quand rien n’est sélectionné. ⇧⌘E exporte toutes tes playlists.

- **Fichier** : M3U8 convient presque partout. Choisis M3U pour un vieux lecteur qui affiche mal les accents.
- **Chemins** : les chemins relatifs marchent encore quand on déplace la playlist avec sa musique. Les chemins absolus désignent un endroit précis de ton Mac.
- **Pour Windows** : écrit les chemins comme Windows les attend.
- **Copier aussi les morceaux** : pose la musique dans un dossier à côté de la playlist, prête à partir sur une clé.

Pour remplir une carte ou une clé, [Copier sur un baladeur](#copier-sur-un-baladeur) va plus loin : il ne recopie que ce qui a changé.

## Ranger les dossiers

⇧⌘L range les fichiers d’un dossier suivi d’après leurs tags, par exemple `Les Marées/Marée haute/01 - Le Phare.mp3`. Choisis un modèle, ou écris le tien. L’aperçu montre où ira chaque morceau.

**Cette commande déplace les fichiers tout de suite.** Pour revenir en arrière, tape ⌘Z puis ⌘S.

- Les modifications en attente des morceaux déplacés sont enregistrées en même temps.
- Seuls les morceaux bougent. Les images, textes et playlists M3U posés à côté restent en place.
- Les dossiers devenus vides sont retirés.
- Un morceau sans artiste, album ou titre reste où il est, sauf si tu coches **Ranger aussi les morceaux incomplets**.

## Copier sur un baladeur

⇧⌘D copie ta musique sur une carte SD, une clé ou un baladeur qui s’affiche comme un disque dans le Finder.

1. Branche le support : il apparaît dans la liste. Tu peux aussi choisir un dossier.
2. Choisis toute la bibliothèque, ou seulement quelques playlists.
3. Vérifie l’aperçu, puis lance la copie.

La fois suivante, seul ce qui a changé est recopié. Une copie interrompue reprend où elle en était.

- **Tes fichiers sur le Mac ne changent pas.** Sur le support, Sillon ne remplace et ne supprime que ce qu’il a copié. Il s’en souvient grâce à un fichier caché, `.sillon.json`, posé à côté des morceaux.
- **Tags pour anciens baladeurs** écrit les tags des MP3 en ID3v2.3, que presque tous les lecteurs comprennent.
- **Retirer ce qui n’est plus dans la liste** garde le support identique à ton choix.
- **Autres formats que MP3** décide du sort des FLAC, WAV, AIFF et M4A : les copier tels quels, les laisser de côté, ou les convertir.

### Convertir pendant la copie

**Convertir en AAC** allège les morceaux sans perte : FLAC, WAV, AIFF et Apple Lossless deviennent des `.m4a`, avec leurs tags et leur pochette. Un FLAC de 30 Mo pèse environ 8 Mo à 256 kbit/s. Les MP3 et les AAC partent tels quels : les convertir encore les abîmerait.

Presque tous les baladeurs lisent l’AAC. Si le tien ne lit que le MP3, choisis **Ne pas copier** : macOS ne sait pas fabriquer de MP3.

Si tu changes la qualité, ou si tu arrêtes de convertir, la copie suivante remplace les morceaux concernés.

### Playlists sur un TempoTec ou un HiBy

Ces baladeurs ne lisent pas les playlists posées à côté de la musique. Dans **Playlists**, choisis **Pour TempoTec et HiBy** : Sillon les écrit comme ils les attendent, dans le dossier `playlist_data`, à la racine de la carte.

- La première fois, crée d’abord une playlist sur le baladeur : certains modèles ignorent un dossier qu’ils n’ont pas créé.
- Sur le baladeur, mets la base de données à jour, puis ouvre la liste des playlists. Si la tienne n’y est pas, charge-la avec **Load playlist**, sur le même écran.

### À savoir

La copie prend les fichiers tels qu’ils sont sur le disque : enregistre d’abord tes modifications avec ⌘S.

## Avec un assistant IA

Claude, ou un autre assistant, peut chercher dans ta bibliothèque et corriger tes tags à ta place. Tu lui demandes en français, par exemple :

- « Quels albums n’ont pas de genre ? Propose-m’en un pour chacun. »
- « Remets de l’ordre dans les titres de l’album Marée haute. »
- « Fais-moi une playlist d’une heure, calme, avec ce que j’ai noté quatre étoiles ou plus. »

Il parle à Sillon par **MCP**, un protocole que comprennent la plupart des assistants. Sillon n’a pas besoin d’être ouvert.

### Le brancher

Place Sillon dans le dossier Applications, ouvre **Sillon › Réglages › Assistant IA**, et copie ce qu’il te faut.

**Claude Code** : colle la commande dans le Terminal.

```bash
claude mcp add --scope user sillon -- /Applications/Sillon.app/Contents/MacOS/Sillon --mcp
```

**L’app Claude** : colle la configuration dans le fichier `~/Library/Application Support/Claude/claude_desktop_config.json`, puis quitte et rouvre Claude. Si le fichier contient déjà `mcpServers`, ajoute seulement la partie `sillon`.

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

**Cursor et les autres** : la même configuration convient. Si l’app demande une commande et ses arguments, donne le chemin ci-dessus et `--mcp`.

### Ce qu’il peut faire

| Outil | Ce qu’il fait |
| --- | --- |
| `search_library` | Cherche des morceaux, y compris ceux à qui il manque un tag ou une pochette. |
| `read_tags` | Lit tous les tags de quelques morceaux. |
| `list_playlists` | Donne tes playlists. |
| `find_album_online` | Cherche un album sur MusicBrainz et lit ses pistes, comme [Compléter depuis Internet](#compléter-depuis-internet). |
| `edit_tags` | Écrit des tags. |
| `run_batch` | Enchaîne des étapes, comme [Traiter par lot](#traiter-par-lot). |
| `create_playlist` | Crée un fichier M3U8 dans un dossier suivi. Dépose-le dans Sillon pour le voir dans la barre latérale. |

### Ce qui protège ta musique

- Il ne voit que les morceaux de ta bibliothèque, et ne peut ni les supprimer, ni les déplacer, ni les renommer.
- `edit_tags` et `run_batch` rendent un aperçu, sauf si l’assistant demande expressément d’écrire. Sillon lui dit d’attendre ton accord, mais ne peut pas l’y forcer : ne l’autorise pas à utiliser ces deux outils sans te demander.
- Ce qu’il écrit va droit dans les fichiers : ⌘Z ne l’annule pas. Il reçoit les anciennes valeurs, donc demande-lui de les remettre dans la même conversation.
- La date de modification des fichiers qu’il corrige change toujours, même si tes réglages demandent de la garder : c’est à elle que Sillon voit ses corrections.
- Enregistre tes modifications en attente avant de le laisser écrire : dans Sillon, les tiennes l’emportent sur les siennes.
- Les titres, chemins et tags qu’il lit partent chez le fournisseur de l’assistant, comme le reste de ta conversation.

### S’il ne trouve rien

Ouvre Sillon une fois et ajoute un dossier de musique : l’assistant lit la même bibliothèque. Si macOS demande l’accès à un dossier ou à un disque, c’est au nom de l’assistant, puisque c’est lui qui lance Sillon.

## Réglages et mises à jour

Tape ⌘, pour ouvrir les réglages.

### Écriture

- **Version des tags ID3** : par défaut, Sillon garde celle de chaque fichier. Choisis ID3v2.3 si un autoradio ou un vieux lecteur n’affiche pas tes tags.
- **Ancien tag ID3v1** : un petit tag limité à 30 caractères par champ, que seuls de très vieux lecteurs utilisent.
- **Garder la date de modification des fichiers** : utile si tu tries ta musique par date dans le Finder.

### Mises à jour

Sillon peut chercher une nouvelle version chaque jour, et l’installer sans demander. Pour vérifier tout de suite : menu **Sillon › Rechercher les mises à jour…**.

### Langue

Sillon parle français et anglais, et suit la langue de ton Mac. Pour en choisir une autre pour Sillon seulement : **Réglages Système › Général › Langue et région › Applications**.

Les modèles de noms acceptent les jetons des deux langues : ceux que tu as gardés marchent encore si tu en changes.

## En cas de souci

### Un morceau affiche un triangle jaune

Son fichier a été déplacé, renommé ou supprimé en dehors de Sillon, ou son disque n’est pas branché. Fais un clic droit puis **Retrouver les fichiers absents…**, et montre le dossier où il se trouve.

### Mon autoradio n’affiche pas les bons titres

Choisis ID3v2.3 dans les réglages. Il ne sert que pour les prochains enregistrements : modifie les morceaux concernés, puis enregistre-les.

### Des accents s’affichent mal, comme « Ã© »

Dans le [traitement par lot](#traiter-par-lot), l’étape **Nettoyer** les répare.

### Mes fichiers n’ont que leur nom, sans aucun tag

L’étape **Lire le nom du fichier** du [traitement par lot](#traiter-par-lot) remplit les tags à partir du nom.

### Un fichier modifié dans une autre app n’est pas à jour

Sillon relit les fichiers quand tu reviens dans sa fenêtre. ⌘R le fait tout de suite.

### Sauvegarder ma bibliothèque

Les tags sont dans tes fichiers : une sauvegarde de ton dossier de musique les contient. Les playlists et les recettes sont dans `~/Library/Application Support/Sillon`, que Time Machine sauvegarde avec le reste.

## Raccourcis

| Touches | Action |
| --- | --- |
| ⌘O | Ajouter des morceaux, des dossiers ou des playlists |
| ⌘S | Écrire les modifications dans les fichiers |
| ⌘Z, ⇧⌘Z | Annuler, rétablir |
| ⌘R | Relire les fichiers et les dossiers suivis |
| ⌘B | Traiter par lot |
| ⇧⌘I | Compléter depuis Internet |
| ⇧⌘K | Reconnaître avec Shazam |
| ⇧⌘C, ⇧⌘V | Copier et coller les tags |
| ⌃⌘0 à ⌃⌘5 | Noter |
| ⌘N, ⇧⌘N, ⌥⌘N | Nouvelle playlist : vide, avec la sélection, intelligente |
| ⌘E, ⇧⌘E | Exporter la vue, ou toutes les playlists |
| ⇧⌘L | Ranger un dossier |
| ⇧⌘D | Copier sur un baladeur |
| Espace, ⌘P | Lire ou mettre en pause |
| ⌥⌘→, ⌥⌘← | Morceau suivant, morceau précédent |
| ⇧⌘R | Afficher dans le Finder |
| ⌥⌘I | Afficher ou masquer l’éditeur |
| ⌘? | Ouvrir ce guide |
