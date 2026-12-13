# The Party Up catalog

Source material comes from the [official English SRD 5.2.1](https://www.dndbeyond.com/srd) and its [364-page PDF](https://media.dndbeyond.com/compendium-images/srd/5.2/SRD_CC_v5.2.1.pdf). See the [attribution, CC BY 4.0 terms and change notes](../Sources/PartyUp/SRD/NOTICE.txt). The app ships the JSON and notice and runs offline. The PDF tools below are only for rebuilding and checking the catalog.

## Coverage

| Source | Stat blocks | In Party Up |
| --- | ---: | --- |
| Monsters A–Z, pp. 258–344 | 235 | All printed blocks through Ogre Zombie |
| Animals, pp. 344–364 | 95 | Includes the separate giant, swarm and other named entries |
| Magic items, pp. 222 and 232 | 2 | Giant Fly at CR 0 and Avatar of Death without a CR |
| Spells, pp. 109, 131, 136 and 166 | 4 | Animated Object, Otherworldly Steed, Giant Insect and Draconic Spirit |
| Total | **336** | **331 rated, 5 configurable** |

A distinct printed stat block counts once. Individual dragon ages, NPC ranks and other named blocks get separate entries. Conditional abilities and shape changes stay together. A rule that modifies an existing stat block, such as Phantom Steed using Riding Horse, does not add a separate printed block.

The extraction preserves 1,366 traits, action entries and legendary-use introductions. Cards include printed saves, senses, languages, gear, defenses, challenge information and hit dice where supplied. Bonus actions, reactions and legendary actions have explicit labels. The 65 cards with spellcasting references carry 379 links to 117 distinct spell descriptions. Four special forms also carry the rules of the spell that summoned them. Only the spells required by these cards ship with the app.

## Using the cards

- **Custom encounter** and **Copy a Monster** both offer **Special forms**. Select the size, spell level, creature type or resistance as appropriate. For Avatar of Death, enter the summoner’s maximum HP. Half rounds down. A result below 1 HP cannot start a fight.
- The four spell forms share their caster’s initiative. Pick the caster under **Shared initiative**. Choose **Per copy** to split identical forms between casters. Each summon follows its caster immediately, including when you reorder a tied turn. The steed’s mounted movement and conditional abilities remain rules for the GM. The Avatar has its own +3. Copies preserve the configuration, formulas, credits and turn rule.
- Unrated forms do not contribute to CR totals. CR 0 remains a real rating. A random draw can choose any rated creature, including all 30 CR 0 entries, with a count of 1–20. Repeated creatures are allowed. Twenty CR 30 creatures give a possible total of 600.
- The Giant Fly has no printed attack. Its card retains the printed +1. When using the figurine, follow the item’s shared-turn instruction under Details. Shrieker Fungus has a reaction.
- For the Gray Ooze (p. 293) and Invisible Stalker (p. 301), Party Up uses the signed initiative bonus and retains the inconsistent printed score in Details. The Young White Dragon (p. 340) retains its unsigned INT save of 2. A note on Telekinesis marks where the printing ends mid-example on p. 168. No missing text was filled from other editions.
- Effects conditional on spell slot, proficiency bonus, a lair or a particular form remain visible. The GM applies them at the table. Copied actions and spell notes remain editable text and do not recalculate when an ability score changes.

## Verify or rebuild

From the project root, verify the packaged source data against an independently generated [manifest](../scripts/srd/manifest.json) with Python 3.9 or later. This check uses only the standard library.

```sh
python3 scripts/srd/verify.py --cards Sources/PartyUp/SRD/monsters.json --forms Sources/PartyUp/SRD/forms.json
```

For a new extraction, supply the official PDF. Its SHA-256 is `8974902d109d6e63672d7c490bde9ccf052410503d9cfa768237154fbc5e3d87`. The following commands rebuild into an ignored directory and compare the results. Use a fresh environment for the PDF tools.

```sh
python3 -m venv build/srd-tools
. build/srd-tools/bin/activate
python3 -m pip install PyMuPDF==1.26.5 pypdf==6.21.4
pdf=/path/to/SRD_CC_v5.2.1.pdf
python3 -B scripts/srd/catalog.py "$pdf" --out build/srd-rebuild
python3 -B scripts/srd/verify.py --pdf "$pdf"
python3 -B scripts/srd/verify.py --cards build/srd-rebuild/monsters.json --forms build/srd-rebuild/forms.json
python3 -B scripts/srd/test_spells.py "$pdf"
cmp build/srd-rebuild/monsters.json Sources/PartyUp/SRD/monsters.json
cmp build/srd-rebuild/forms.json Sources/PartyUp/SRD/forms.json
PARTYUP_PROOFS="$PWD/build/srd-proofs" swift test -c release
```

The generator reconstructs columns from character placement before dividing stat blocks by title, heading and entry styles. This keeps Knight and Iron Golem separate on p. 302. The verifier independently indexes source names, page numbers, numeric fields, sections and normalized text hashes. Its reference does not come from the generated JSON. The Swift suite exercises personal copies, Markdown transfer, shared initiative, duplicate creatures, HP and exact-CR encounters with temporary data.
