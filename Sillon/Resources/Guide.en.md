# Sillon Guide

You can also read this guide in the app: **Help › Sillon Guide**, or ⌘?.

## Getting Started

Sillon fixes and organizes your music’s information: titles, artists, artwork, lyrics. These are called tags, and they are written in the files themselves. All your other apps benefit from them.

1. **Add your music.** Drop a folder onto the window, or choose it with ⌘O. Single tracks and M3U playlists work too.
2. **Fix it.** Select one or more tracks, and edit their tags in the editor, on the right.
3. **Save.** With ⌘S, Sillon writes your changes to the files. Until then, nothing changes on disk.

### Where is my music?

Where you put it. Sillon doesn’t copy or move your files, unless you ask it to.

It remembers the folders you add: these are the **watched folders**, at the bottom of the sidebar. A track you put there later shows up on its own when you come back to Sillon.

### Which files?

MP3, M4A (AAC and Apple Lossless), FLAC, WAV and AIFF.

### Seeing the tutorial again

It opens the first time you launch the app, and you can find it again in **Help › Show the Tutorial Again**.

## Browsing the Library

The sidebar shows your music in several ways. **Tracks** shows everything, and **Recently Added** the last thirty days. **Albums**, **Artists** and **Genres** show thumbnails: click to select them, double-click to open them.

Search, at the top right, looks at the title, artist, album, genre, composer, comment and file name. Accents and letter case don’t matter.

### What’s left to do

The **Needs Attention** section gathers what you should look at:

- **Unsaved**: tracks you changed that aren’t written to disk yet.
- **Incomplete**: tracks missing a title, artist, album, track number, genre, year or artwork. The buttons at the top narrow the list.
- **Duplicates**: same artist, same title, and a length within three seconds.

### Statistics

**Statistics** shows your library in numbers: genres, decades, artists, formats, sound quality, ratings, and what tracks are missing. Click a bar to open the tracks it counts; the arrow at the top left takes you back to the statistics. Search applies here too: type an artist to see only their numbers.

Quality is read from the file’s format and bit rate. It doesn’t tell whether a FLAC was made from an MP3.

### The table

- Click a header to sort.
- Right-click the headers to choose the columns: BPM, key, bit rate, date added and others are hidden at first.
- Double-click a track to play it. The space bar starts and pauses playback.

### Removing tracks

The Delete key removes the selected tracks from the library. The files stay on your Mac, and ⌘Z brings the tracks back.

For a watched folder, right-click its name: you can stop watching it, with or without its tracks.

## Editing Tags

The editor, on the right, works on the whole selection. If it is hidden, ⌥⌘I brings it back.

**Several tracks at once:** what you type goes into all of them. “Multiple values” marks a field that isn’t the same everywhere. As long as you don’t touch it, each track keeps its own.

Four tabs share the work:

- **Tags**: the common fields, then details, credits and sort order. “Other Fields” shows the ones Sillon doesn’t know by name, and lets you add some.
- **Images**: the artwork and the track’s other images.
- **Lyrics**: the words of the song.
- **File**: the file’s name, format, bit rate and size.

### Changing the artwork

Drop an image onto the artwork, from the Finder or a browser. You can also click it to choose a file, or right-click it to paste an image, save it or remove it.

### Copying tags from one track to another

⇧⌘C copies the tags of the first selected track, and ⇧⌘V pastes them into the selection. What belongs to a single track isn’t pasted: title, track number, lyrics, rating and ISRC code.

### Rating

Click the stars, or press ⌃⌘1 to ⌃⌘5. ⌃⌘0 removes the rating.

## Saving and Undoing

A change stays in Sillon until you save with ⌘S. In the meantime, a colored dot marks it, and the **Unsaved** section gathers them.

- ⌘Z undoes the last action, ⇧⌘Z redoes it. An action on a thousand tracks is undone in one go.
- “Discard Changes”, in the editor or with a right-click, brings a track back to what is on disk.
- If you quit with unsaved changes, Sillon asks you what to do with them.

After saving, ⌘Z still works: it puts the old values back, and you then have to save them.

Only one command acts on the files right away: [Organize](#organizing-folders).

## Batch Editing

To fix many tracks at once, select them and press ⌘B. With no selection, it applies to everything on screen.

Add one or more steps. They run from top to bottom, and the preview shows live what changes. Nothing happens before you click **Apply**, and ⌘Z undoes everything.

| Step | What it does |
| --- | --- |
| Fill In a Field | Writes the same value everywhere. It can contain tokens. |
| Clear Fields | Empties the chosen fields. |
| Copy a Field, Swap Two Fields | Moves a value from one field to another. |
| Find and Replace | In one, several or all text fields, with regular expressions if needed. |
| Change Case | Capitals on every word, at the start, everywhere or nowhere. |
| Clean Up | Extra spaces, broken accents, underscores, “feat.”, comments. |
| Number the Tracks | In the order shown, starting over for each album if you like. |
| Read the File Name | Fills in the tags from the file name. |
| Rename Files | The opposite: builds the name from the tags. |
| Set Artwork, Shrink Artwork, Remove Images | Works on the images. |

“Read the File Name” and “Rename Files” rely on [name patterns](#name-patterns).

### Saving a recipe

You can keep a series of steps you like: **Recipes › Save These Steps…**. It will be there next time.

### Writing right away

The **Write to the files right away** option saves without waiting for ⌘S.

## Completing from the Internet

⇧⌘I looks up an album on MusicBrainz, a free and open database, and offers what your tracks are missing: titles, artists, numbers, date, genre, label and artwork.

1. Select an album. With several, Sillon goes through them one by one.
2. Check the artist and album being searched. Without tags, Sillon starts from the folder name.
3. Choose a release on the left. The ones with the right number of tracks come first.
4. Look at the before and after, then apply. Nothing is written before ⌘S, and ⌘Z undoes.

- **What’s Missing** leaves alone what you already filled in. Default names, such as “Track 01” or “Unknown Artist”, count as empty.
- **Everything, replacing** takes the release as is. The **Fields** menu chooses what is used.
- Sillon recognizes each track by its title, number and length. If it gets one wrong, choose the right one in the list to the right of the track.
- The date is the album’s first release, not the reissue’s.

Sillon only sends the artist, the album and the number of tracks, when this window opens and then with each search. Artwork comes from the Cover Art Archive.

### Recognizing a track by its sound

⇧⌘K has Shazam listen to the selected tracks. It helps when a file is called “Track 01” and has no tags at all.

1. Select one or more tracks. Listening starts as soon as the window opens.
2. To the right of each track, read what Shazam recognized.
3. Check what changes, and uncheck what you don’t want.
4. Apply. Nothing is written before ⌘S, and ⌘Z undoes.

- Shazam gives the title, artist, album, number, date, genre, composer and artwork, when it knows them.
- If Shazam doesn’t know the album, Sillon looks it up on MusicBrainz.
- What Shazam knows replaces what is already filled in. To keep your tags and only fill the empty ones, choose **What’s missing**. The **Fields** menu picks what is used.
- A track is often released on several albums, and Shazam may name a different one from yours. With **What’s missing**, or if you uncheck **Album** in **Fields**, Sillon keeps yours and adds neither number nor artwork.
- For the album artist and the number of tracks, apply, then complete the album with ⇧⌘I.

The audio never leaves your Mac: Shazam only receives a fingerprint of short excerpts. Artwork comes from Apple’s servers. MusicBrainz is only asked when the album is missing: it receives the track’s ISRC code and, if that finds nothing, its title and artist.

## Name Patterns

A pattern describes a file name with tokens in braces. `{track} - {artist} - {title}` matches “1 - Les Marées - Le Phare”.

| Token | Value |
| --- | --- |
| `{title}` | Title |
| `{artist}` | Artist |
| `{albumArtist}` | Album artist |
| `{album}` | Album |
| `{track}`, `{disc}` | Track number, disc number |
| `{year}` | Year |
| `{genre}` | Genre |
| `{filename}` | The file’s current name, when renaming |
| `{skip}` | Part to leave out, when reading a name |

The **Tokens** menu, next to the field, lists them all.

- `{track:2}` writes the number with two digits: 01, 02, 03.
- A `/` creates a folder, or reads the one the file is in: `{artist}/{album}/{track:2} - {title}`.
- An empty field takes its separator with it: without a track number, `{track} - {title}` gives “Le Phare”.

These patterns are also used to [organize folders](#organizing-folders) and to [copy to a music player](#copying-to-a-music-player).

## Playlists

⌘N creates an empty playlist, ⇧⌘N a playlist with the selected tracks. You can then drag tracks onto its name, or straight from the Finder.

In a playlist, drag a track to change its place. If you sorted the table by a column, leave the playlist and come back to find your own order again.

The Delete key removes a track from the playlist, not from the library.

### Smart playlists

⌥⌘N opens the rule editor. A smart playlist fills itself with the tracks that match, for example “Rating is at least 4” and “Genre contains jazz”. It follows your changes as you make them.

### Opening an M3U playlist

Drop an M3U or M3U8 file onto Sillon: the playlist and its tracks join your library. If files are missing, Sillon names them.

## Exporting as M3U

⌘E exports the selection, or everything on screen when nothing is selected. ⇧⌘E exports all your playlists.

- **File**: M3U8 works almost everywhere. Choose M3U for an old player that doesn’t show accents properly.
- **Paths**: relative paths still work when you move the playlist along with its music. Absolute paths point to one exact place on your Mac.
- **For Windows**: writes the paths the way Windows expects them.
- **Copy the tracks too**: puts the music in a folder next to the playlist, ready to go onto a drive.

To fill a card or a drive, [Copy to a Music Player](#copying-to-a-music-player) goes further: it only copies what changed.

## Organizing Folders

⇧⌘L organizes the files of a watched folder by their tags, for example `Les Marées/Marée haute/01 - Le Phare.mp3`. Choose a pattern, or write your own. The preview shows where each track will go.

**This command moves the files right away.** To go back, press ⌘Z then ⌘S.

- Unsaved changes to the moved tracks are saved at the same time.
- Only the tracks move. Images, text files and M3U playlists next to them stay in place.
- Folders left empty are removed.
- A track with no artist, album or title stays where it is, unless you check **Organize incomplete tracks too**.

## Copying to a Music Player

⇧⌘D copies your music to an SD card, a USB drive or a music player that shows up as a disk in the Finder.

1. Plug in the device: it appears in the list. You can also choose a folder.
2. Choose the whole library, or only some playlists.
3. Check the preview, then start the copy.

Next time, only what changed is copied. An interrupted copy picks up where it left off.

- **Your files on the Mac don’t change.** On the device, Sillon only replaces and deletes what it copied. It keeps track with a hidden file, `.sillon.json`, next to the tracks.
- **Tags for older players** writes MP3 tags as ID3v2.3, which almost every player understands.
- **Remove what’s no longer in the list** keeps the device identical to your choice.
- **Formats other than MP3** decides what happens to FLAC, WAV, AIFF and M4A files: copy them as is, leave them out, or convert them.

### Converting during the copy

**Convert to AAC** makes lossless tracks lighter: FLAC, WAV, AIFF and Apple Lossless become `.m4a` files, with their tags and artwork. A 30 MB FLAC takes about 8 MB at 256 kbps. MP3 and AAC files are copied as is: converting them again would damage them.

Almost every player reads AAC. If yours only reads MP3, choose **Don’t copy**: macOS can’t make MP3 files.

If you change the quality, or stop converting, the next copy replaces the tracks concerned.

### Playlists on a TempoTec or a HiBy

These players don’t read playlists placed next to the music. In **Playlists**, choose **For TempoTec and HiBy**: Sillon writes them the way they expect, in the `playlist_data` folder, at the top level of the card.

- The first time, create a playlist on the player beforehand: some models ignore a folder they didn’t create.
- On the player, update the database, then open the list of playlists. If yours isn’t there, load it with **Load playlist**, on the same screen.

### Good to know

The copy takes the files as they are on disk: save your changes first with ⌘S.

## With an AI Assistant

Claude, or another assistant, can search your library and fix your tags for you. Just ask in your own words, for example:

- “Which albums have no genre? Suggest one for each.”
- “Tidy up the titles of the album Marée haute.”
- “Make me a calm, one-hour playlist from what I rated four stars or more.”

It talks to Sillon through **MCP**, a protocol most assistants understand. Sillon doesn’t need to be open.

### Connecting it

Put Sillon in the Applications folder, open **Sillon › Settings › AI Assistant**, and copy what you need.

**Claude Code**: paste the command into Terminal.

```bash
claude mcp add --scope user sillon -- /Applications/Sillon.app/Contents/MacOS/Sillon --mcp
```

**The Claude app**: paste the configuration into the file `~/Library/Application Support/Claude/claude_desktop_config.json`, then quit and reopen Claude. If the file already has `mcpServers`, only add the `sillon` part.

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

**Cursor and others**: the same configuration works. If the app asks for a command and its arguments, give the path above and `--mcp`.

### What it can do

| Tool | What it does |
| --- | --- |
| `search_library` | Searches for tracks, including the ones missing a tag or artwork. |
| `read_tags` | Reads all the tags of a few tracks. |
| `list_playlists` | Lists your playlists. |
| `find_album_online` | Looks up an album on MusicBrainz and reads its tracks, like [Complete from the Internet](#completing-from-the-internet). |
| `edit_tags` | Writes tags. |
| `run_batch` | Runs steps one after the other, like [Batch Edit](#batch-editing). |
| `create_playlist` | Creates an M3U8 file in a watched folder. Drop it onto Sillon to see it in the sidebar. |

### What protects your music

- It only sees the tracks in your library, and can’t delete, move or rename them.
- `edit_tags` and `run_batch` return a preview, unless the assistant explicitly asks to write. Sillon tells it to wait for your agreement, but can’t force it to: don’t let it use these two tools without asking you.
- What it writes goes straight to the files: ⌘Z doesn’t undo it. It receives the old values, so ask it to put them back in the same conversation.
- The modification date of the files it fixes always changes, even if your settings ask to keep it: that is how Sillon notices its corrections.
- Save your pending changes before letting it write: in Sillon, yours win over its own.
- The titles, paths and tags it reads go to the assistant’s provider, like the rest of your conversation.

### If it can’t find anything

Open Sillon once and add a music folder: the assistant reads the same library. If macOS asks for access to a folder or a disk, it does so in the assistant’s name, since the assistant is what launches Sillon.

## Settings and Updates

Press ⌘, to open the settings.

### Writing

- **ID3 tag version**: by default, Sillon keeps each file’s own. Choose ID3v2.3 if a car stereo or an old player doesn’t show your tags.
- **Old ID3v1 tag**: a small tag limited to 30 characters per field, only used by very old players.
- **Keep the files’ modification date**: useful if you sort your music by date in the Finder.

### Updates

Sillon can look for a new version every day, and install it without asking. To check right away: **Sillon › Check for Updates…**.

### Language

Sillon is available in English and French, and follows your Mac’s language. To choose another one for Sillon only: **System Settings › General › Language & Region › Applications**.

Name patterns work with the tokens of both languages, so the ones you saved keep working if you switch.

## Troubleshooting

### A track shows a yellow triangle

Its file was moved, renamed or deleted outside Sillon, or its disk isn’t connected. Right-click it, choose **Locate Missing Files…**, and point to the folder it is in.

### My car stereo doesn’t show the right titles

Choose ID3v2.3 in the settings. It only applies the next time files are saved: change the tracks concerned, then save them.

### Accents look wrong, like “Ã©”

In [batch editing](#batch-editing), the **Clean Up** step repairs them.

### My files only have a name, and no tags

The **Read the File Name** step of [batch editing](#batch-editing) fills in the tags from the name.

### A file changed in another app isn’t up to date

Sillon reads the files again when you come back to its window. ⌘R does it right away.

### Backing up my library

Tags are in your files: a backup of your music folder includes them. Playlists and recipes are in `~/Library/Application Support/Sillon`, which Time Machine backs up with the rest.

## Shortcuts

| Keys | Action |
| --- | --- |
| ⌘O | Add tracks, folders or playlists |
| ⌘S | Write changes to the files |
| ⌘Z, ⇧⌘Z | Undo, redo |
| ⌘R | Read the files and watched folders again |
| ⌘B | Batch edit |
| ⇧⌘I | Complete from the Internet |
| ⇧⌘K | Recognize with Shazam |
| ⇧⌘C, ⇧⌘V | Copy and paste tags |
| ⌃⌘0 to ⌃⌘5 | Rate |
| ⌘N, ⇧⌘N, ⌥⌘N | New playlist: empty, from the selection, smart |
| ⌘E, ⇧⌘E | Export the view, or all playlists |
| ⇧⌘L | Organize a folder |
| ⇧⌘D | Copy to a music player |
| Space, ⌘P | Play or pause |
| ⌥⌘→, ⌥⌘← | Next track, previous track |
| ⇧⌘R | Show in Finder |
| ⌥⌘I | Show or hide the editor |
| ⌘? | Open this guide |
