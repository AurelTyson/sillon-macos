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

### Reste à faire

- Certificat Developer ID et notarisation, pour distribuer l'app.
