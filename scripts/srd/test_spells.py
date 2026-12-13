"""Run with python3 scripts/srd/test_spells.py /path/to/English-SRD-5.2.1.pdf."""
from pathlib import Path
import sys
import unittest

import pymupdf

if __package__:
    from . import catalog, spells
else:
    import catalog
    import spells


class SpellTests(unittest.TestCase):
    pdf = None

    @classmethod
    def setUpClass(cls):
        if cls.pdf is None:
            raise unittest.SkipTest("Pass the official SRD 5.2.1 PDF as the script's first argument.")
        with pymupdf.open(cls.pdf) as doc:
            cls.library = spells.load_spells(doc)
            cards = catalog.build(doc)
        spells.attach_spells(cards, cls.library)
        cls.casting = {
            card["name"]: {item["name"]: item["text"] for item in card["spells"]}
            for card in cards
        }

    def test_full_text_and_tables(self):
        self.assertEqual(len(self.library), 339)
        for name, text in self.library.items():
            lines = text.splitlines()
            self.assertRegex(lines[0], r"^(Level [1-9] |\w+ Cantrip )", name)
            self.assertEqual([line.split(":")[0] for line in lines[1:5]],
                             ["Casting Time", "Range", "Components", "Duration"], name)
            self.assertEqual(lines[5], "", name)
            self.assertTrue(lines[6].strip(), name)
            self.assertRegex(lines[-1], r"^SRD 5\.2\.1 · pp?\. \d+(–\d+)?$", name)
        self.assertIn("Slam damage increases", self.library["Animate Objects"])
        self.assertIn("Animated Object · stat block · p. 109", self.library["Animate Objects"])
        self.assertIn("Otherworldly Steed · stat block · p. 131", self.library["Find Steed"])
        self.assertIn("Healing Touch (Celestial Only; Recharges after a Long Rest).", self.library["Find Steed"])
        self.assertIn("Viewed once or described | 01–43 | 44–53 | 54–73 | 74–00", self.library["Teleport"])
        self.assertIn("5 | Storm", self.library["Control Weather"])
        self.assertIn("10 | Tiefling", self.library["Reincarnate"])
        self.assertIn("7–8 | The target", self.library["Confusion"])
        self.assertIn("8 | Special.", self.library["Prismatic Spray"])
        self.assertIn("simple tool, [The SRD text ends here.]", self.library["Telekinesis"])

    def test_printed_caster_coverage(self):
        counts = [len(items) for items in self.casting.values()]
        distinct = {spell for items in self.casting.values() for spell in items}
        self.assertEqual((sum(map(bool, counts)), sum(counts), len(distinct)), (65, 379, 117))
        for items in self.casting.values():
            for name, text in items.items():
                self.assertTrue(text.endswith(self.library[name]), name)
        self.assertEqual(set(self.casting["Pit Fiend"]), {"Fireball", "Hold Monster", "Wall of Fire"})
        self.assertIn("Wish", self.casting["Djinni"])
        self.assertIn("Counterspell", self.casting["Lich"])
        self.assertIn("Shield", self.casting["Mage"])
        self.assertIn("Command", self.casting["Vampire"])
        self.assertNotIn("Magic Circle", self.casting["Night Hag"])
        self.assertNotIn("Wish", self.casting["Spirit Naga"])
        self.assertNotIn("Weakening Breath", self.casting["Adult Gold Dragon"])
        self.assertFalse(self.casting["Tarrasque"])
        self.assertFalse(self.casting["Black Pudding"])

    def test_source_specific_context(self):
        def note(card, name):
            return self.casting[card][name].splitlines()[0]

        self.assertIn("Wisdom · spell save DC 13", note("Priest", "Spirit Guardians"))
        self.assertIn("1/Day", note("Priest", "Spirit Guardians"))
        self.assertIn("shared uses", note("Priest", "Healing Word"))
        self.assertIn("Coven Magic", note("Green Hag", "Scrying"))
        self.assertIn("Intelligence · spell save DC 11", note("Green Hag", "Scrying"))
        self.assertIn("Wisdom · spell save DC 12", note("Green Hag", "Disguise Self"))
        self.assertIn("+4 to hit", note("Cultist Fanatic", "Spiritual Weapon"))
        self.assertIn("level 5 version", note("Pit Fiend", "Fireball"))
        self.assertIn("level 7 version", note("Pit Fiend", "Hold Monster"))
        self.assertNotIn("version", note("Pit Fiend", "Wall of Fire"))
        self.assertNotIn("DC 13", note("Priest Acolyte", "Sanctuary"))
        self.assertNotIn("to hit", note("Ancient Bronze Dragon", "Detect Magic"))


class UnavailableSpellTests(unittest.TestCase):
    def test_unknown_reference_is_explicit(self):
        card = {"actions": [{"name": "Spellcasting", "text": "At Will: Light"}]}
        spells.attach_spells([card], {})
        self.assertEqual(card["spells"][0]["name"], "Light")
        self.assertIn("No spell description available", card["spells"][0]["text"])


if __name__ == "__main__":
    if len(sys.argv) > 1 and not sys.argv[1].startswith("-"):
        SpellTests.pdf = Path(sys.argv.pop(1))
    unittest.main()
