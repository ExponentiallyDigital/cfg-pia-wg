# Play Store listing material

Everything the Google Play listing needs that is not the app itself.

| File | What it is | Who edits it |
| --- | --- | --- |
| `description.md` | The full store description for `en-AU`. Google Play allows 4,000 characters; the workflow stops at 4,000 or more. | By hand, then published by the **Update Google Play listing** workflow |
| `description_short.md` | The short store description for `en-AU`, at most 80 characters. | By hand, published with the full one |
| `copy_reqs.md` | The character limits for both descriptions. | By hand |
| `privacy.html` | The privacy policy, published at the URL the listing points to. | By hand |
| `screenshots/phone/`, `tablet-7/`, `tablet-10/` | The eight listing screenshots for each device type, each a caption in large type over an app screenshot, 9:16. Upload them in number order: the first two or three show in search. | Built by `python scripts/redraw-pictures.py` with the screens they show; captions and order are in `scripts/play-screenshots.py` |
| `<code>/screenshots/` | The same sets for each other language's listings, such as `es/` and `fr/`: `phone/`, `tablet-7/` and `tablet-10/`, built from that language's screens in `images/<code>/` and `<code>/screenshots/tablet-source/`, with its own captions. |
| `screenshots/tablet-source/` | The tablet screenshots the tablet sets are built from, with every name, address, MAC and credential already replaced by invented ones. | Drawn with the phone's picture of the same screen by `python scripts/redraw-pictures.py` |
| `361 (0.7.01).txt` | A release note from before the pipeline wrote them. Kept as a sample of the house voice. | Nobody - historical |

---

## Release notes are NOT written here any more

**The "what's new" text lives in `CHANGELOG.md`, in the release block, inside a fenced ` ```play ` block.** `tool/release_notes.dart` extracts it, at build time in `release.yml` or by hand with `dart run tool/release_notes.dart --tag vX.Y.Z`, and writes it to `whatsnew-en-AU` in this folder, and the upload puts it on the Play listing. That file is tracked, so the note each release carried can be read in git, but it is the tool's output: edit the fence, never the file. You should never have to type a release note into Play Console again.

Write it under the date line, first thing, while the release is fresh:

````markdown
2026-09-12 v0.8.71 build 441 - the watchdog checks it can survive a reboot

```play
Watchdog reliability, and two device assignment fixes.

Fixed: a device sent to the plain internet stayed there, ignoring later changes.
```

- FIX: the developer-facing bullets carry on as normal, outside the fence.
````

Everything **outside** the fence becomes the GitHub release body. The fence itself becomes the Play
note. One block, two audiences, written at the same moment so they cannot drift.

A release covers **every block since the previous tag**, not only its own, because not every build is
tagged (ID-044). The GitHub body carries each of those blocks under its own heading, newest first. The
Play note is the tagged block's fence when it has one, otherwise the fences of the older blocks the
release covers, joined. When builds were skipped, write one fence in the tagged block that speaks for
the whole release: joined fences read as separate notes and reach the 500-character limit sooner.

### The rules that will bite you

- **500 Unicode characters**, per language. Google's documented limit. **The build FAILS if you go over**, naming the count, so you find out in CI rather than from a rejected upload. The first draft of build 441's note was 512 characters and was refused.
- **No markdown.** Asterisks render as asterisks. Write plain sentences.
- **No links.** A URL appears as dead text nobody can tap. Say "see the changelog" rather than pasting one.
- **No fence, no note.** A release block without one gets a warning in the build log and Play falls back to a link to the hosted changelog. Not a failure, but not what anyone wants either.
- Rendered on GitHub the fence shows as a plain monospace block. That is deliberate: it is an honest preview of how Play will show it, with no formatting to flatter it.

### Why the format differs from `361 (0.7.01).txt`

That older file wraps its text in `<en-AU>` tags. The upload action used here takes a **directory of plain-text files named by locale** instead - `whatsnew-en-AU`, no tags, no wrapper. The directory is this folder, and the action reads only the files named `whatsnew-<locale>`, so the listing text and screenshots beside them are left alone. Do not copy the tags into a ` ```play ` fence; they would be published literally.

### Adding another language

Give the language its store folder and locales in `lib/l10n/languages.json`, and write a ` ```play-<code> ` fence for it in every release block from then on, beside the English ` ```play `. `tool/release_notes.dart` writes `whatsnew-<locale>` for each of its Google Play locales, `scripts/app_store_connect.py` gives its App Store locales the same note, and nothing else needs editing (ID-1097). A language with a listing and no note, or one over 500 characters, fails the release preflight before the tag.

---
