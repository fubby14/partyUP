"""Generate Party Up's two English SRD 5.2.1 catalogs from Wizards' original PDF."""
from pathlib import Path
from fractions import Fraction
import argparse, hashlib, json, re
import pymupdf

ROOT = Path(__file__).resolve().parents[2]
SOURCE = "8974902d109d6e63672d7c490bde9ccf052410503d9cfa768237154fbc5e3d87"
SPECIAL = {109, 131, 136, 166, 222, 232}
SECTIONS = {"Traits":"", "Actions":"", "Reactions":"Reaction · ", "Bonus Actions":"Bonus action · ", "Legendary Actions":"Legendary · "}
ABILITIES = "STR DEX CON INT WIS CHA".split()
def clean(s):
    return " ".join(s.replace("\u00ad","").replace("\u200b","").split())

def rows(doc):
    for n in sorted(SPECIAL | set(range(258,365))):
        page = doc[n-1]
        columns = [[],[]]
        for block in page.get_text("dict", flags=pymupdf.TEXT_PRESERVE_WHITESPACE)["blocks"]:
            for line in block.get("lines",[]):
                x,y = line["spans"][0]["origin"]
                if y < 742:
                    columns[int(x >= 297)].append((y,x,line["spans"]))
        for col in columns:
            lines = []
            for y,x,spans in sorted(col,key=lambda r:r[0]):
                if not lines or y-lines[-1][0] > 1:
                    lines.append((y,[]))
                lines[-1][1].append((x,spans))
            for y,parts in lines:
                spans = [s for x,part in sorted(parts,key=lambda r:r[0]) for s in part if s["text"]]
                t = " ".join("".join(s["text"] for s in part) for x,part in sorted(parts,key=lambda r:r[0]))
                if not clean(t): continue
                first = next(s for s in spans if clean(s["text"]))
                yield n, first["font"], round(first["size"],1),t,first["text"].strip()

def blocks(doc):
    current = []
    for n,font,size,t,first in rows(doc):
        if font=="GillSans-SemiBold" and size==14.8:
            if current: yield current
            current = [(n,font,size,t,first)]
        elif current:
            if (font.startswith("Optima") or (font.startswith("GillSans") and size in (6,6.8,9.8,12) and
                                               (size != 12 or clean(t) in SECTIONS))) and n in ({current[0][0]} if current[0][0] < 258 else range(258,365)):
                current.append((n,font,size,t,first))
            else:
                yield current
                current = []
    if current: yield current

def join(lines):
    """Rejoin print wrapping, retaining measurements and the genuine Shape-Shift hyphen."""
    value = ""
    for line in lines:
        word = clean(line)
        if not word: continue
        if value.endswith("-"):
            if not re.search(r"(?:\d|foot|shape)-$",value,re.I):
                value = value[:-1]
            value += word
        elif value and (line.startswith("\t") or re.match(r"^(?:At Will|\d+/Day(?: Each)?):|^\d+(?:–\d+)?\. |^•", word)):
            value += "\n" + word
        else:
            value += (" " if value else "") + word
    return value

def entry(name,text):
    assert name.strip() and text.strip(), (name,text)
    return dict(name=name.strip(),text=text.strip())

def parse(block):
    page,_,_,title,_ = block[0]
    name = clean(title)
    slug = re.sub("[^a-z0-9]+","-",name.lower()).strip("-")
    i = next(j for j,v in enumerate(block) if v[2]==12) if any(v[2]==12 for v in block) else len(block)
    header = block[1:i]
    body = block[i:]
    kind,alignment = clean(header[0][3]).rsplit(", ",1)
    stats = {}
    for _,font,size,t,first in header[1:]:
        if size in (6,9.8): continue
        if font=="Optima-Bold":
            stats[first]=[t.lstrip()[len(first):]]
        else:
            stats[next(reversed(stats))].append(t)
    stats = {k:join(v) for k,v in stats.items()}
    measurements = stats.pop("AC").replace("−","-").split("Initiative")
    ac = measurements[0].strip()
    initiative = measurements[1].strip() if len(measurements)==2 else None
    bonus = int(initiative.split()[0]) if initiative else None
    hp = stats.pop("HP")
    speed = stats.pop("Speed")
    cr = stats.pop("CR")
    rating = None if cr.startswith("None") else int(8*Fraction(cr.split()[0]))
    cells = clean(" ".join(line[3] for line in header if line[2]==9.8)).replace("−","-").split()
    assert len(cells)==24 and [a.upper() for a in cells[::4]]==ABILITIES,(name,cells)
    abilities = list(map(int,cells[1::4]))
    saves = ", ".join(f"{a} {s}" for a,s in zip(ABILITIES,cells[3::4]))
    details = [entry("Saving throws",saves)]
    details.extend(entry(k,v) for k,v in stats.items())
    details += [entry("Alignment",alignment),entry("Challenge",cr),entry("Hit points",hp)]
    if initiative: details.append(entry("Initiative (printed)",initiative))
    if name == "Giant Fly":
        details.append(entry("Ebony Fly · p. 222", "The figurine can be a mount for up to 12 hours, then needs 2 days before reuse. When invoked by the figurine, it acts immediately after its owner on the owner’s count. Without orders it only defends itself. No action entry is printed."))
    if name == "Avatar of Death":
        details.append(entry("Skull card · p. 232", "The avatar appears near the card’s drawer and targets only that character. It vanishes at 0 HP or when its target dies. An ally who damages it summons another avatar."))
    if rating is not None:
        hp = int(hp.split()[0])
        ac = int(ac)
        assert bonus is not None
    else:
        details += [entry("Armor Class",ac)]
        if not initiative: details.append(entry("Initiative","Shares the caster’s count. No separate modifier is printed."))
    m = dict(id=slug,name=name,kind=kind,ac=ac,hp=hp,initiative=bonus,speed=speed,abilities=abilities,
             details=details,traits=[],actions=[],spells=[],page=page)
    if rating is not None: m["cr8"]=rating
    section = None
    current = []
    def finish():
        if not current: return
        line = join(current)
        if section=="Legendary Actions" and line.startswith("Legendary Action Uses"):
            item = entry("Legendary · Uses",line)
        else:
            title,sep,description = line.partition(".")
            assert sep and len(title)<110,(name,section,line[:120])
            item = entry(SECTIONS[section]+title,description)
        m["traits" if section=="Traits" else "actions"].append(item)
        current.clear()
    for _,font,size,t,first in body:
        if size==12:
            finish()
            section = clean(t)
            assert section in SECTIONS,section
        else:
            if font=="Optima-BoldItalic" and (not current or "." in join(current) or section=="Legendary Actions"):
                finish()
            current.append(t)
    finish()
    return m

def build(doc):
    cards=[]
    for b in blocks(doc):
        try: cards.append(parse(b))
        except Exception:
            print("Check",b[0])
            raise
    assert len(cards)==len({m["id"] for m in cards})==336
    return cards

def main():
    ap=argparse.ArgumentParser(description=__doc__)
    ap.add_argument("pdf",type=Path)
    ap.add_argument("--out",type=Path,default=ROOT / "Sources/PartyUp/SRD")
    args=ap.parse_args()
    assert hashlib.sha256(args.pdf.read_bytes()).hexdigest()==SOURCE, "Expected the official English 5.2.1 PDF"
    from spells import load_spells,attach_spells
    with pymupdf.open(args.pdf) as doc:
        cards=build(doc)
        spells=load_spells(doc)
        attach_spells(cards,spells)
        summoning = {109:"Animate Objects", 131:"Find Steed", 136:"Giant Insect", 166:"Summon Dragon"}
        for m in cards:
            if m["page"] in summoning:
                spell = summoning[m["page"]]
                m["spells"].append(entry(spell,spells[spell]))
    args.out.mkdir(exist_ok=True, parents=True)
    for filename,items in [("monsters",[m for m in cards if "cr8" in m]),("forms",[m for m in cards if "cr8" not in m])]:
        (args.out/(filename+".json")).write_text(json.dumps(items,ensure_ascii=False,indent=2)+"\n",encoding="utf-8")
        print(filename,len(items),sum(len(m["spells"]) for m in items),"spell entries")
if __name__=="__main__": main()
