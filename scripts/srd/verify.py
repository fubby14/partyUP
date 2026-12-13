#!/usr/bin/env python3
"""Independent stat-block audit for the English SRD 5.2.1 from https://www.dndbeyond.com/srd.

The reference manifest records printed stats, section names and hashes of reflowed
prose. See Sources/PartyUp/SRD/NOTICE.txt for attribution and CC BY 4.0 terms.
No generator code or generated cards are used to produce the reference.

Run from the project root with Python 3.9+. Comparing cards needs only the stdlib.
  python3 scripts/srd/verify.py --cards Sources/PartyUp/SRD/monsters.json --forms Sources/PartyUp/SRD/forms.json

To independently recreate the reference from the official PDF in a virtualenv:
  python3 -m pip install PyMuPDF==1.26.5 pypdf==6.21.4
  python3 scripts/srd/verify.py --pdf /path/to/SRD_CC_v5.2.1.pdf
Add --write only to intentionally replace manifest.json after source review.
"""
import argparse
import hashlib
import json
import re
import unicodedata
from collections import Counter
from fractions import Fraction
from pathlib import Path


MANIFEST = Path(__file__).with_name("manifest.json")
ABILITIES = "STR DEX CON INT WIS CHA".split()
DETAILS = {"Skills", "Resistances", "Vulnerabilities", "Immunities", "Gear", "Senses", "Languages", "CR"}
PREFIX = {"Actions": "", "Bonus Actions": "Bonus action · ", "Reactions": "Reaction · ",
          "Legendary Actions": "Legendary · "}
SPECIAL = {"Animated Object": 109, "Otherworldly Steed": 131, "Giant Insect": 136,
           "Draconic Spirit": 166, "Giant Fly": 222, "Avatar of Death": 232}


def require(condition, message):
    if not condition:
        raise ValueError(message)


def compact(text):
    return " ".join(text.split()).replace("−", "-")


def prose_hash(texts):
    # Ignore whitespace and letter-to-letter hyphenation (PDF line wraps).
    # Retain numeric punctuation, signs, case and the boundaries between entries.
    def normalize(text):
        text = unicodedata.normalize("NFKC", text).replace("\u00ad", "")
        return re.sub(r"(?<=[a-zA-Z])-(?=[a-zA-Z])", "", compact(text).replace(" ", ""))

    return hashlib.sha256("\0".join(map(normalize, texts)).encode()).hexdigest()


def ability_tables(path):
    # Read all pages in PDF content order with an independent text engine.
    # A matrix of three MOD/SAVE columns has two rows, STR to CHA. Keep the
    # unsigned INT save exactly as printed for Young White Dragon on p. 340.
    import pypdf

    text = compact(" ".join(page.extract_text() for page in pypdf.PdfReader(path).pages))
    pattern = r"(?:MOD SAVE ){3}" + " ".join(
        key + r" (\d+) ([+-]\d+) ([+-]?\d+)" for key in ABILITIES
    )
    matrices = re.findall(pattern, text, re.I)
    require(text.count("MOD SAVE") == 3 * len(matrices) == 1008, "Missing ability tables")
    return matrices


def printed_blocks(path):
    import fitz

    blocks = []
    with fitz.open(path) as pdf:
        require(len(pdf) == 364, "Expected the 364-page English SRD 5.2.1")
        # The PDF bookmarks point to the previous page for some entries.
        index = "\n".join(pdf[i].get_text() for i in (1, 2, 3))
        indexed = {name.strip(): int(page) for name, page in
                   re.findall(r"^(.+?)\.{3,}\s*(\d+)$", index, re.M)
                   if int(page) >= 258 and name.strip() not in {"Animals", "Monsters A–Z"}}
        active = None
        for page in pdf:
            data = page.get_text("dict", flags=fitz.TEXTFLAGS_DICT & ~fitz.TEXT_PRESERVE_IMAGES)
            for block in data["blocks"]:
                for line in block.get("lines", []):
                    first = line["spans"][0]
                    font, size = first["font"], round(first["size"], 1)
                    text = compact("".join(s["text"] for s in line["spans"]))
                    if font == "GillSans-SemiBold" and size == 14.8:
                        active = []
                        blocks.append((text, page.number + 1, active))
                    elif font.startswith("Cambria") or (font == "GillSans-SemiBold" and size >= 12):
                        active = None  # Back to item/spell text or a new family heading.
                    elif active is not None and text and size != 11:  # Discard page footers.
                        active.append((font, size, text))

    main = {name: page for name, page, _ in blocks if page >= 258}
    require(len(indexed) == 330 and main == indexed,
            f"Printed index mismatch: {set(indexed.items()) ^ set(main.items())}")
    require({name: page for name, page, _ in blocks if page < 258} == SPECIAL, "Special blocks changed")
    require(len(blocks) == 336, "Duplicate or missing stat blocks")
    return blocks


def read_block(block, matrix):
    name, page, lines = block
    kind, alignment = lines[0][2].rsplit(", ", 1)
    text = " ".join(line[2] for line in lines)
    header = re.search(r" AC (.+?)(?: Initiative ([+-]\d+ \(\d+\)))? HP (.+?) Speed (.+?) MOD SAVE", text)
    require(header, f"{name}: incomplete stat header")
    ac, initiative, hp, speed = header.groups()
    scores = list(map(int, matrix[0::3]))
    require([(s - 10) // 2 for s in scores] == list(map(int, matrix[1::3])), f"{name}: ability mismatch")
    saves = list(matrix[2::3])
    stats = re.search(r"MOD SAVE MOD SAVE MOD SAVE (.+? CHA \d+ [+-]\d+ [+-]?\d+)", text, re.I)
    require(stats and list(matrix) == re.findall(r"[+-]?\d+", stats[1]),
            f"{name}: PDF engines disagree on ability values")
    details = {"Saving throws": ", ".join(f"{k} {v}" for k, v in zip(ABILITIES, saves)),
               "Alignment": alignment, "Hit points": hp}
    if initiative:
        details["Initiative (printed)"] = initiative

    sections = {}
    section = key = None
    for font, size, line in lines:
        if font == "GillSans" and size == 12:
            section = line
            require(section in {"Traits", *PREFIX} and section not in sections,
                    f"{name}: unknown or repeated section {section}")
            sections[section] = []
        elif not section:
            field, _, value = line.partition(" ")
            if font == "Optima-Bold" and field in DETAILS:
                key = "Challenge" if field == "CR" else field
                details[key] = value
            elif key:
                details[key] += " " + line
        elif font.startswith("Optima-"):
            paragraphs = sections[section]
            # A wrapped heading such as Healing Touch on p. 131 continues on
            # the next line in the same typeface until its first full stop.
            begins = font == "Optima-BoldItalic" and (not paragraphs or "." in paragraphs[-1])
            if begins or not paragraphs:
                paragraphs.append(line)
            else:
                paragraphs[-1] += " " + line

    cr = details["Challenge"].split()[0]
    rated = cr != "None"
    if not rated:
        details["Armor Class"] = ac
    titles = {}
    descriptions = []
    for section, paragraphs in sections.items():
        titles[section] = []
        for paragraph in paragraphs:
            if paragraph.startswith("Legendary Action Uses:"):
                title, body = "Uses", paragraph
            else:
                title, _, body = paragraph.partition(".")
            require(title and body.strip(), f"{name}: missing content in {section}")
            titles[section].append(title)
            descriptions.append(body)
    require({"Senses", "Languages", "Challenge"} <= details.keys(), f"{name}: missing details")
    return dict(name=name, page=page, kind=kind, cr8=int(Fraction(cr) * 8) if rated else None,
                ac=int(ac) if rated else ac, hp=int(hp.split()[0]) if rated else hp,
                initiative=int(initiative.split()[0]) if initiative else None, speed=speed,
                abilities=scores, saves=saves, sections=titles, details=list(details),
                detailsHash=prose_hash(details.values()), bodyHash=prose_hash(descriptions))


def extract(path):
    blocks = printed_blocks(path)
    rows = [read_block(b, m) for b, m in zip(blocks, ability_tables(path))]
    require(sum(m["cr8"] is None for m in rows) == 5, "Expected five CR None forms")
    require(sum(sum(map(len, m["sections"].values())) for m in rows) == 1366,
            "Named entries or legendary use introductions missing")
    return rows


def check_cards(reference, cards):
    expected = {r["name"]: r for r in reference}
    counts = Counter(c["name"] for c in cards)
    issues = [f"{name}: expected one card, found {counts[name]}" for name in expected if counts[name] != 1]
    issues.extend(f"Unknown card: {name}" for name in counts.keys() - expected.keys())
    if len({c["id"] for c in cards}) != len(cards):
        issues.append("Duplicate card IDs")
    for card in cards:
        name = card["name"]
        if name not in expected:
            continue
        entry = expected[name]
        for key in ("page", "kind", "cr8", "ac", "hp", "initiative", "speed", "abilities"):
            if card.get(key) != entry[key] or (key == "initiative" and key not in card):
                issues.append(f"{name}: {key} expected {entry[key]!r}, got {card.get(key)!r}")
        details = {item["name"]: item["text"] for item in card["details"]}
        missing = set(entry["details"]) - details.keys()
        if missing or len(details) != len(card["details"]):
            issues.append(f"{name}: missing or duplicate details {sorted(missing)}")
        elif prose_hash(details[key] for key in entry["details"]) != entry["detailsHash"]:
            issues.append(f"{name}: printed details or saving throws differ (expected {entry['saves']})")
        items = card["traits"] + card["actions"]
        names = [PREFIX.get(section, "") + label for section, labels in entry["sections"].items()
                 for label in labels]
        if ([item["name"] for item in items] != names or
                len(card["traits"]) != len(entry["sections"].get("Traits", []))):
            issues.append(f"{name}: section or heading mismatch, expected {names}")
        elif prose_hash(item["text"] for item in items) != entry["bodyHash"]:
            issues.append(f"{name}: trait/action description differs")
    require(not issues, "\n".join(issues))


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--pdf", type=Path)
    parser.add_argument("--write", action="store_true")
    parser.add_argument("--cards", type=Path)
    parser.add_argument("--forms", type=Path)
    args = parser.parse_args()
    if (not args.pdf and not args.cards) or (args.write and not args.pdf) or (args.forms and not args.cards):
        parser.error("Supply --pdf [--write] and/or --cards [--forms].")

    if args.pdf:
        rows = extract(args.pdf)
        if args.write:
            data = ",\n".join(json.dumps(row, ensure_ascii=False) for row in rows)
            MANIFEST.write_text("[\n" + data + "\n]\n", encoding="utf-8")
        require(rows == json.loads(MANIFEST.read_text(encoding="utf-8")), "Source differs from manifest")
        print("Verified printed index, six outside blocks, both PDF readings and reference manifest.")
    if args.cards:
        rows = json.loads(MANIFEST.read_text(encoding="utf-8"))
        cards = json.loads(args.cards.read_text(encoding="utf-8"))
        if args.forms:
            cards.extend(json.loads(args.forms.read_text(encoding="utf-8")))
        check_cards(rows, cards)
        print(f"Verified {len(cards)} cards including five CR None forms and 1,366 trait/action entries.")


if __name__ == "__main__":
    try:
        main()
    except ValueError as error:
        raise SystemExit(str(error))
