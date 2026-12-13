# Write a Party Up monster

Start with [Bell Hound](../Examples/bell-hound.md). Save a copy as a UTF-8 `.md` file, give the copy a new `id`, and edit the numbers and text. Each file describes one creature. A whole card can be this short.

```markdown
---
format: party-up/1
id: local/rain-moth
name: Rain Moth
cr: "1/2"
hp: 6
ac: 12
---

## Actions

### Borrowed Voice

The moth repeats the last sentence it heard. The voice comes from a point it can see within 30 ft.
```

## The header

Put `---` on its own line at each end of the header. The first one starts the file. Use one `key: value` per line. This is a small field list with no general YAML features, comments, includes or expressions. Use exact lowercase keys. Unknown or repeated fields produce an error.

| Field | What to write | If omitted |
| --- | --- | --- |
| `format` | `party-up/1` | Required |
| `id` | A stable key such as `bell-hound` or `lantern-wood/bell-hound` | Required |
| `name` | Display name | Required |
| `cr` | 0 through 200 in steps of ⅛. Use a whole number, decimal or fraction with denominator 2, 4 or 8. Examples include `0`, `1.25`, `"1/2"` and `9/8`. | Required |
| `hp` | Whole number from 1 through 99999 | Required |
| `ac` | Whole number from 0 through 99 | Required |
| `initiative_bonus` | Whole number from −99 through 99. Use `-1` or `+3`, for example. | `0` |
| `kind` | A label such as `Small Fey` | `Creature` |
| `speed` | Text such as `30 ft., Fly 60 ft.` | `30 ft.` |
| `abilities` | Six integers from 1 through 30, in STR, DEX, CON, INT, WIS, CHA order | `[10, 10, 10, 10, 10, 10]` |
| `tags` | Up to 32 labels of 1–40 characters each, such as `[forest, fey]` | None |

An ID uses up to 128 lowercase ASCII letters and digits, with single hyphens or slashes between groups. A slash separates namespaces within the ID. It never opens a directory. Keep the same ID when renaming an existing monster. Give a distinct creature its own ID.

Use bare text or JSON double quotes for text fields. To include commas inside tags, quote every tag, as in `["dusk, dawn", "fey"]`. In quoted text, escape a double quote with `\"` and a backslash with `\\`. Names, kinds, speeds and entry titles take 1–120 characters each on one line, without outer spaces.

## The card

Add any of `## Details`, `## Traits`, `## Actions` and `## Spells` after the header. Use each section at most once. Each holds up to 128 entries. Start an entry with `### ` and its title, then give it at least one line of description. A blank line between paragraphs stays in the description. Put range, uses, timing, saves and effects directly in the text so you can run the creature without another reference.

Party Up displays descriptions as plain text. Links, HTML and dice expressions stay literal. To include a line beginning with `#` or a line containing just `---`, indent it by one space. Unattached prose, unknown headings and empty descriptions produce errors.

Keep each file and its exported form within 256 KiB. Export uses a consistent field and section order, writes default values explicitly and normalizes line endings and spacing between entries. It preserves the monster’s data and paragraph breaks. This format is for personal monsters. Bundled SRD entries remain separate with their own attribution and license.

## Credits and variants

An optional `## Credits` section carries source information, license notices and changes. Each credit needs a `###` title and a description. Keep multiline notices together under one title. You can add more entries, including another change note with the same title. Party Up preserves them in order.

```markdown
## Credits

### Source

Bell Hound, lantern-wood/bell-hound

### Changes

Raised HP to 24 and rewrote the bark for a winter encounter.
Kept the original bell and its habit of snoring.
```

The card shows credits separately from the fields you can edit. Every variant inherits the existing credits, and its Markdown export carries them along. Variants of bundled SRD monsters keep the full attribution and change notices with the card. Retain these notices when sharing or editing the file outside Party Up.

For an original creature with no credits, omit the section. Older files without credits still export in the same format. Empty credit sections and entries with missing titles or descriptions produce errors.
