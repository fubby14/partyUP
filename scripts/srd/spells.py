"""Read the two-column spell chapter of the English SRD 5.2.1, pp. 107–175.

The stat block remains authoritative for casting time, daily uses, slot levels,
components and exceptions. Spell descriptions supply the referenced base rules.
"""
import re
from itertools import groupby

import pymupdf


def _rows(page, number):
    """Read across each physical row, then down a column, ignoring the footer."""
    blocks = page.get_text("dict", flags=pymupdf.TEXTFLAGS_DICT & ~pymupdf.TEXT_PRESERVE_IMAGES)["blocks"]
    cells = []
    for block in blocks:
        for line in block["lines"]:
            spans = line["spans"]
            x, y = spans[0]["origin"]
            raw = "".join(s["text"] for s in spans)
            if y >= 741 or not raw.strip():
                continue
            # Two adjacent short tables: read Temperature before Wind and
            # the first five Reincarnate rolls before the second five.
            side = ((number == 120 and 260 < y < 375 and x > 420)
                    or (number == 158 and 510 < y < 600 and 180 < x < 300))
            after = ((number == 120 and y >= 375 and x > 298)
                     or (number == 158 and y >= 600 and x < 298))
            zone = 2 if after else 1 if side else 0
            cells.append(((x > 298, zone, round(y)), x, raw, spans[0]))
    # PDF object order puts the left-hand stat blocks on pp. 109 and 131
    # after the next column. Use geometry even where the text looks ordered.
    cells.sort(key=lambda c: (c[0], c[1]))
    for (right, _, y), group in groupby(cells, key=lambda c: c[0]):
        row = list(group)
        first = row[0][3]
        parts = [" ".join(c[2].split()) for c in row]
        if number == 168 and not right:
            # Teleport's last three column titles and one row label wrap.
            if parts == ["Similar", "Off", "On"]:
                continue
            if parts == ["Familiarity", "Mishap", "Area", "Target", "Target"]:
                parts[2:] = ["Similar Area", "Off Target", "On Target"]
            if parts[0] == "Viewed once or":
                parts[0] += " described"
            if parts == ["described"]:
                continue
        if parts[0] == "MOD SAVE":
            yield "line", "Ability · Score / Modifier / Save"
            continue
        if len(row) > 1 and first["color"] == 0x540000:
            # Each ability has a score, modifier and saving throw.
            scores = re.findall(r"(Str|Dex|Con|Int|Wis|Cha) (\d+) ([+−]\d+) ([+−]\d+)", " ".join(parts))
            if len(scores) != 3:
                raise ValueError(f"Check the spell creature's ability table on p. {number}")
            yield "line", " · ".join(f"{ability} {value}/{mod}/{save}" for ability, value, mod, save in scores)
            continue
        if len(row) > 1:
            yield "line", " | ".join(parts)
            continue

        font, size = first["font"], round(first["size"], 1)
        text = parts[0]
        if first["color"] == 0x8C2220 and font.startswith("GillSans-SemiBold"):
            if size == 18:  # chapter header
                continue
            if size == 12:
                yield "title", text
                continue
            if size == 14.8:
                yield "paragraph", f"{text} · stat block · p. {number}"
                continue
        if re.match(r"^(Casting Time|Range|Components?|Duration):", text):
            yield "line", re.sub(r"^Component:", "Components:", text)
        elif font == "GillSans-SemiBold" and size == 10.5:
            yield "paragraph", text  # caption
        elif (font == "GillSans" and size == 12):
            yield "paragraph", text
        elif font == "Optima-Bold" or (size == 9 and font == "Optima-Italic"):
            yield "line", text
        elif (row[0][2].lstrip(" ").startswith("\t") or text.startswith("•")
              or (font == "Cambria-Bold" and "." in first["text"])
              or font == "Cambria-BoldItalic"
              or (font == "Optima-BoldItalic" and not text.startswith("Rest)."))):
            yield "paragraph", text
        else:
            yield ("prose" if font.startswith("Cambria") else "wrap"), text


def _join(left, right):
    """Rejoin line-break hyphens, retaining actual compounds in this printing."""
    if not left.endswith("-"):
        return left + " " + right
    if (re.search(r"\d+(?:-foot(?:-by)?)?-$", left)
            or left.endswith(("long-", "nine-"))):
        return left + right
    return left[:-1] + right


def load_spells(doc):
    """Map each printed spell name to its rules text, including the page span."""
    spells = {}
    title, pieces = None, []
    start = end = 0

    def finish():
        if not title:
            return
        body = "".join(pieces).strip()
        for index, label in enumerate(("Casting Time:", "Range:", "Components:", "Duration:"), 1):
            if not body.splitlines()[index].startswith(label) or body.count("\n" + label) != 1:
                raise ValueError(f"Check {label} in {title} on p. {start}")
        if title in spells:
            raise ValueError(f"Duplicate spell {title} on p. {start}")
        pages = f"p. {start}" if end == start else f"pp. {start}–{end}"
        if title == "Telekinesis" and body.endswith(","):
            # The printed English edition stops mid-sentence on page 168.
            body += " [The SRD text ends here.]"
        spells[title] = f"{body}\n\nSRD 5.2.1 · {pages}"

    for number in range(107, 176):
        for kind, text in _rows(doc[number - 1], number):
            if kind == "title":
                finish()
                title, start, pieces = text, number, []
                continue
            end = number
            if not pieces:
                pieces.append(text)
            elif kind == "paragraph" or (kind == "prose" and
                    (pieces[-1].startswith("Duration:") or " | " in pieces[-1])):
                pieces.append("\n\n")
                pieces.append(text)
            elif kind == "line":
                pieces.extend(("\n", text))
            else:
                pieces[-1] = _join(pieces[-1], text)
    finish()
    if len(spells) != 339 or "Acid Arrow" not in spells or "Zone of Truth" not in spells:
        raise ValueError(f"Expected 339 SRD 5.2.1 spells, extracted {len(spells)}")
    return spells


# Match *casting instructions*, never a free-text mention. For example, the
# Night Hag casts Dream, while Magic Circle only protects against that action.
_CAST = re.compile(
    r"\b(?:At Will|\d+/Day(?: Each)?):\s*"
    r"|\bcasts? (?:the )?(?=[A-Z])"
    r"|\bknowing the (?=Wish spell)"
    r"|\breplace one Fireball with "
)
_NEXT = re.compile(r"(?:,\s*(?:or )?| or )(?=[A-Z])")
_UNKNOWN = re.compile(r"[A-Z][\w’/-]*(?: (?:[A-Z][\w’/-]*|and|the|of|with|without|from|into))*")


def _casting_names(entry, known):
    # Conditions inside parentheses can contain commas, lists of creature
    # types, or even a reference to the spell itself. Keep them on the action.
    # Keep (A)/(B) markers. A different multiattack option (Weakening
    # Breath on p. 291) isn't a continuation of the preceding spell list.
    text = re.sub(r"\s*\((?![A-Z]\))[^()]*\)", "", entry["text"])
    text = " ".join(text.split()).replace("'", "’")
    starts = [m.end() for m in _CAST.finditer(text)]
    if entry["name"] == "Coven Magic" and ": " in text:
        starts.append(text.index(": ") + 2)
    for pos in starts:
        while True:
            match = known.match(text, pos) or _UNKNOWN.match(text, pos)
            if not match:
                break
            yield match.group()
            separator = _NEXT.match(text, match.end())
            if not separator:
                break
            pos = separator.end()


def _caster_note(spell, entry, primary, rules):
    """Keep printed modifiers and limits scoped to the action granting this spell."""
    action, text = entry["name"], entry["text"]
    note = [action]
    if action == "Wishes":
        return "Wishes · 30% chance of knowing Wish. See the trait for its limits."
    if action == "Coven Magic":
        note += ["two hag allies within 30 ft.", "once per spell per Long Rest"]
    elif "/Day" in action and ("Divine Aid" in action or "Protective Magic" in action
                              or "Unicorn’s Blessing" in action):
        note.append("shared uses")
    name = r"\b" + re.escape(spell) + r"\b"
    if action == "Spellcasting":
        for line in text.splitlines():
            use = re.match(r"^(At Will|\d+/Day(?: Each)?): ", line)
            if use and re.search(name, line):
                note.append(use[1])
                break
    # Include only the parenthesis immediately following this spell, e.g.
    # the pit fiend's Fireball and Hold Monster have different slot levels.
    restriction = re.search(name + r" \(([^()]+)\)", text)
    if restriction:
        note.append(restriction[1])
    if spell == "Invisibility" and "casts Invisibility on itself" in text:
        note.append("self only")
    if "duration is 24 hours" in text:
        note.append("24 hours")
    # A separately named action can inherit the spellcasting ability, but
    # never silently inherits component exemptions or daily charges.
    stats = primary if "same spellcasting ability as Spellcasting" in text else text
    ability = re.search(r"using (\w+) as (?:the )?spellcasting ability", stats)
    dc = re.search(r"spell save DC \d+", stats)
    attack = re.search(r"[+]\d+ to hit with spell attacks", stats)
    components = re.search(r"requiring (no [\w ]+ components)", text)
    if ability:
        note.append(ability[1])
    if dc and spell != "Bless" and re.search(r"\b(?:saving throw|spell save DC)", rules, re.I):
        note.append(dc[0])
    if attack and "spell attack" in rules.lower():
        note.append(attack[0])
    if components:
        note.append(components[1])
    return " · ".join(note)


def attach_spells(monsters, spells):
    """Fill each card with unique, alphabetized spell references for this SRD."""
    # Prefer a complete name such as Greater Invisibility over Invisibility.
    names = sorted(spells, key=len, reverse=True)
    pattern = re.compile("(?:" + "|".join(map(re.escape, names)) + r")\b") if names else re.compile(r"(?!)")
    for monster in monsters:
        found = {}
        primary = ""
        for field in ("traits", "actions", "details"):
            for entry in monster.get(field, []):
                if entry["name"] == "Spellcasting":
                    primary = entry["text"]
                for name in _casting_names(entry, pattern):
                    # Prefer the printed spell list over a legendary or
                    # multiattack option that calls back to Spellcasting.
                    if name not in found or entry["name"] == "Spellcasting":
                        found[name] = entry
        monster["spells"] = []
        for name in sorted(found):
            body = spells.get(name, "No spell description available in the English SRD 5.2.1. "
                             "See the creature’s casting instructions.")
            note = _caster_note(name, found[name], primary, body)
            monster["spells"].append({"name": name, "text": note + "\n\n" + body})
