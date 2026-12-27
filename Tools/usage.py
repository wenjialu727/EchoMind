"""Select a small English-only usage supplement from Tatoeba's CC0 export.
This utility is for refreshing the reference table, not needed on a normal build.
"""
import hashlib
import re
from pathlib import Path
import sys
import tarfile

SOURCE = "https://downloads.tatoeba.org/exports/sentences_CC0.tar.bz2"
DIGEST = "e3d9c1a27edafe352f4692ec3c58802b09723aaf7585b952f5e3582c6b15e2a9"
SIMPLE = re.compile(r"^[A-Z][a-z]*(?: [a-z]+){4,11}[.?]$")
OMIT = re.compile("abuse|alcohol|assault|attack|bad|blood|bomb|breast|crim|damn|dead|death|depress|"
                  "die|disease|drink|drunk|drug|evil|fight|fool|gay|god|gun|hate|hell|hit|hurt|idiot|"
                  "kill|knife|lie|love|mad|murder|naked|pain|politic|porn|pregnan|prison|race|racis|"
                  "rape|religio|rob|sex|shoot|shot|sick|slave|smok|stupid|suicid|terror|viol|war|weapon|wine|"
                  "suck|dick|mouth|church|fascis|pray|shit|piss|fuck|moron|penis|bitch|boob|ass|fart|priest|"
                  "predator|propaganda|poison|extrem|tortur|bribe|ghost|dirty|homophob|prostitut|dictator|cunt|"
                  "gun|homeless|cheat|substance|vagina|porn|vulgar|smell|censor|explos|police|testicle|refugee|"
                  "buff|naff|nodding out|homo|mental|victim|minister|shame|medical|hospital|crash|fever|phob|"
                  "crazy|kiss|antisem|zionis|stole|steal|corrupt|protest|zombie|toxic|hunting|hunt |arrest|nude")
TOPICS = set("""read book books library computer study teacher learn school campus university lesson write
writing word language dictionary vocabulary science museum research project class students homework
technology information business music film photo camera mobile phone meeting garden ground plant plants
tree trees forest river riverbank water rain snow wind sky bright cloud ocean mountain beach island
sea valley bird birds cat dog flowers butterfly green weather light nature animal animals morning
afternoon weekend station road village city street walk walking bicycle plane train airport bag
trip passport travel boat bus ticket bridge car luggage flight hotel park town road drive driving
school learning piano paint painting artist song art dinner breakfast lunch kitchen cake food cook
bread tea coffee fruit apple apples restaurant store market table room window garden desk""".split())


def extract(file):
    if hashlib.sha256(file.read_bytes()).hexdigest() != DIGEST:
        raise ValueError("Use the 2026-12-26 CC0 export for this snapshot")
    best = {}
    with tarfile.open(file, "r|bz2") as archive:
        for entry in archive:
            if entry.name != "sentences_CC0.csv":
                continue
            for line in archive.extractfile(entry):
                parts = line.rstrip().split(b"\t")
                if len(parts) < 3 or parts[1] != b"eng":
                    continue
                text = parts[2].decode()
                if not SIMPLE.fullmatch(text) or OMIT.search(text.lower()):
                    continue
                words = text[:-1].lower().split()
                if not TOPICS.intersection(words):
                    continue
                if len(set(words)) < len(words)-1:
                    continue
                score = (abs(len(words) - 8), len(text), int(parts[0]), text)
                for word in words:
                    if word not in best or score < best[word]:
                        best[word] = score
    out = Path(__file__).with_name("Usage.tsv")
    with out.open("w", encoding="utf8", newline="\n") as dst:
        for _, _, number, text in sorted(set(best.values())):
            dst.write(f"{number}\t{text}\n")
    print(len(best), "distinct tokens,", len(set(best.values())), "CC0 sentences")


if __name__ == "__main__":
    extract(Path(sys.argv[1]))
