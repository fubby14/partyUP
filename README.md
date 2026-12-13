# Party Up

A local SwiftUI prototype for tabletop GMs on macOS. Set up the party once, bring an encounter to the table, and keep initiative visible while looking up a creature or spell. Play works offline.

## Build and run

Use macOS 14 or later with a Swift 5.9 or newer toolchain and the macOS SDK. The app has no external package dependencies. From this directory, run the following commands in Terminal.

```sh
swift test
./scripts/build.sh
open "build/Party Up.app"
```

The script produces a native, ad hoc signed app for the build Mac’s architecture. You can also double-click **Party Up.app** inside `build/`. A running session keeps its existing appearance until the next launch. The prototype is for local use and has no notarized distribution package.

## Appearance and isolated preview

The dark interface uses installed Baskerville and Helvetica faces. [Ink.swift](Sources/PartyUp/Ink.swift) holds the palette, font fallbacks and wordmark width. The home view draws the bundled [Baskerville Semibold wordmark](Sources/PartyUp/Brand/party-up.svg) in white. Its letters are vector outlines, with a transparent arrow cut into the U.

To try the appearance with an isolated sample roster, run the following commands. This preview opens at Home and starts fresh each launch. The optional proof test renders native views into PNG files without taking a desktop screenshot.

```sh
./scripts/build.sh --preview
open "build/Party Up Bestiary Preview.app"
PARTYUP_PROOFS="$PWD/build/variant-proofs" swift test -c release --filter AppearanceProofTests
```

## First encounter

1. Choose **Create Party**. Type a name and press Return for another row. Each character can have an optional initiative bonus such as `+3` or `-1`. Leave it blank for zero. **Save Party** (⌘S) skips blank rows. **View/Edit Party** lets you change names and bonuses or remove characters.
2. Choose **Create Custom Encounter** to search the bestiary and adjust counts with + and −. Select a creature’s name to open its card. For a quick test, try a Priest and two Wolves.
3. Alternatively, **Create Random Encounter** starts with two creatures totaling CR 3. Enter a count from 1 to 20 and the sum of their challenge ratings. Fractions such as `1/2` and decimals such as `1.5` work. This is a sum only, with no party difficulty calculation. **Keep** pins individual creatures for rerolls. When there’s no exact match, try a suggested total or release a pin.
4. **Roll Initiative** rolls one d20 per creature type and adds its initiative bonus. Enter final party totals by hand or choose **Roll Party** to fill just the blanks with independent d20 rolls plus each character’s bonus. Editing a result makes it manual. **Reroll Auto** changes only automatic party rolls. Clear an individual total with × and use **Roll Party** to roll it again. The creatures have their own **Reroll**. Check the order, then choose **Start Combat** (⌘Return). Ties follow party order first, then creature selection order. Identical creatures have separate turns and HP at the same initiative.
5. The arrow marks the current turn. Select any monster name to inspect its card without advancing. The book marks the card on display. Select **Spells** on a caster for casting details and effects. **Next Turn** (⌘→) advances the tracker and opens the next monster’s card when its turn arrives.
6. Click a monster’s HP bar, enter a positive amount, then press Return for damage or click **Heal**. **Undo HP** (⌘Z) reverses the latest HP change, even after advancing. Creatures at zero HP stay in the order so you can heal them or advance past them.
7. **End Combat** returns home. The roster and personal bestiary persist. Quitting discards the active encounter, rolls and HP changes.

## Add Monster to Bestiary

Choose **Add Monster to Bestiary** on Home at any time before an encounter. You can start without a party.

- **Import Markdown File** opens a Mac file picker. Choose a `.md` or `.markdown` file and review its card. Try [Bell Hound](Examples/bell-hound.md) or choose **Save Example Markdown…** in the packaged app. The [format guide](docs/Monster-Markdown.md) covers every field.
- **Build a Monster** opens the same editor with a blank name and editable defaults. Enter the stats and use **+ Add** for actions, traits, spells or details. The card beside the form shows how it will look in combat.
- **Copy a Monster** searches both the SRD and your own cards. Choose a result, inspect the card and select **Use This Monster**. The editor starts with the full library stats and a fresh name and ID. Rename the copy, adjust any fields, then choose **Save as New Monster**. Cancel returns to the same search. The source stays untouched.

**Save to Bestiary** adds a local copy. Cancel leaves the bestiary unchanged. Each creature needs a unique name and ID across the whole collection. The editor generates an ID for new creatures. Change it under **Advanced** if needed. An import never edits the file you selected.

Search by name, kind, tag or ID in **Create Custom Encounter**, or roll a random encounter at the creature’s CR. To share a creature, choose **Export Markdown…** under **My monsters**. Each `party-up/1` file stands on its own, even when the recipient has never seen the original. For SRD copies, **Credits** on the card shows the source page, license notice and changes. Further copies keep that history in the exported file.

## Local data and testing

The roster lives at `~/Library/Application Support/Party Up/party.json`. Older names-only rosters load with zero bonuses. Opening one leaves it untouched. If a roster cannot be read, the app protects it from being overwritten.

Personal monsters live in `~/Library/Application Support/Party Up/Bestiary/`, separate from the bundled SRD. To revise a saved creature in place, edit its Markdown file while Party Up is closed and reopen the app. Keep the ID stable. The app skips invalid or conflicting files and lists warnings under **My monsters**.

For a disposable profile, launch the isolated preview above. You can also use `open "build/Party Up.app" --args --playtest` when the regular app is closed. The playtest profile uses the Mac’s temporary directory and may persist between test launches.

`swift test` uses isolated temporary directories. The tests cover exact and impossible totals, pins and rerolls, custom selection, mixed manual and automatic initiative, duplicate creatures and characters, inspection, HP limits and undo, round changes, roster reloads, corrupt-file protection, Markdown round trips, conflicts, personal monsters in combat and bundled SRD data.

The bundled selection includes 14 creatures and eight distinct spells. Saving encounters and a full SRD catalog are future work.

## Licenses

The original software uses the [MIT License](LICENSE). The adapted monster and spell data in [Sources/PartyUp/SRD](Sources/PartyUp/SRD) use [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/). The [source notice](Sources/PartyUp/SRD/NOTICE.txt) includes the official attribution from the [System Reference Document 5.2.1](https://www.dndbeyond.com/srd) and describes the changes. The same notice ships with the data and is available from **SRD 5.2.1** in the app toolbar. Keep that attribution and existing change notices with any future SRD-derived exports, and identify further edits.
