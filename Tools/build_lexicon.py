"""Build a deterministic, memory mappable, UTF-8 sorted pocket dictionary."""
import argparse
import csv
import hashlib
import io
import json
from pathlib import Path
import re
import struct
import subprocess
import tarfile
import unicodedata

ROOT = Path(__file__).resolve().parents[1]
SOURCE = ROOT / "build" / "ecdict.csv"
OUT = ROOT / "Resources" / "English.elex"
PIN = "39cfb9672c0906b63569e0453c2e6abfb9ab182a"
SHA = "d1ecbdf9ee2b920afb6f430ca6b6bb9f559588cf0dff86e04bd255f9390843cc"
CJK = re.compile(r"[\u4e00-\u9fff]")
WORD = re.compile(r"[a-zà-öø-ÿ]+(?:[- '][a-zà-öø-ÿ]+)*")


def valid(file):
    return file.exists() and hashlib.sha256(file.read_bytes()).hexdigest() == SHA


def acquire():
    SOURCE.parent.mkdir(exist_ok=True)
    if not valid(SOURCE):
        code = subprocess.call(["curl", "-q", "-fsSL", "--max-time", "120", "--retry", "1",
                                f"https://raw.githubusercontent.com/skywind3000/ECDICT/{PIN}/ecdict.csv",
                                "-o", str(SOURCE)])
        if code or not valid(SOURCE):
            archive = SOURCE.with_suffix(".tar.gz")
            subprocess.run(["curl", "-q", "-fsSL", "--max-time", "150", "--retry", "1",
                            f"https://codeload.github.com/skywind3000/ECDICT/tar.gz/{PIN}",
                            "-o", str(archive)], check=True)
            with tarfile.open(archive) as package:
                SOURCE.write_bytes(package.extractfile(f"ECDICT-{PIN}/ecdict.csv").read())
    return SOURCE


def build(source, coverage):
    if not valid(source):
        raise SystemExit("ECDICT checksum mismatch")
    rows = {}
    ranks = {}
    aliases = {}
    with source.open(encoding="utf-8-sig", newline="") as stream:
        for word, ipa, _, cn, _, stars, ox, tags, bnc, freq, forms, *_ in csv.reader(stream):
            key = unicodedata.normalize("NFC", word).lower().replace("’", "'")
            if len(key) > 72 or not WORD.fullmatch(key) or not CJK.search(cn):
                continue
            common = stars or ox or tags or bnc not in ("", "0") or freq not in ("", "0")
            if not (common or forms or ipa or (word.islower() and
                    ((" " in key and key.count(" ") <= 3) or re.match(r"^[a-z]{1,5}\.", cn)))):
                continue
            glosses = [" ".join(g.split()) for g in cn.replace("\\r", "").replace("\\n", "\n").splitlines() if CJK.search(g)]
            if not glosses or (key in rows and word != key):
                continue
            props = dict(item.split(":", 1) for item in forms.split("/") if ":" in item)
            lemma = props.get("0", "").lower()
            if lemma == key or not WORD.fullmatch(lemma):
                lemma = ""
            if common:
                for code in "pdi3rst":
                    form = props.get(code, "").lower()
                    if form and form != key and WORD.fullmatch(form):
                        aliases.setdefault(form, key)
            rows[key] = [ipa.strip(), "\n".join(glosses[:12]), lemma, tags.strip()]
            ranks[key] = min([int(v) for v in (bnc, freq) if v.isdigit() and int(v)>0] or [999999])
    for key, lemma in aliases.items():
        if key not in rows:
            rows[key] = ["", "", lemma, ""]
    # Two independently written supplements for otherwise missing accented forms.
    rows["cliché"] = ["", "n. 陈词滥调", "", ""]
    rows["résumé"] = ["", "n. 简历；摘要", "", ""]
    for form in ["was","am","are","were","been","being","is","does","did","done","doing"]:
        if form in rows:
            rows[form][2] = "do" if form.startswith("d") else "be"
    usage = {}
    with Path(__file__).with_name("Usage.tsv").open(encoding="utf-8") as lines:
        for line in lines:
            number, text = line.strip().split("\t")
            words = text.lower()[:-1].split()
            for n in [1,2,3]:
                for i in range(len(words)-n+1):
                    key = " ".join(words[i:i+n])
                    if key in rows and key not in usage:
                        usage[key] = ("#" + number + " " + text)
    # Curated headwords, not an official syllabus. Never infer the level from a translation.
    first = "address issue charge campus lecture lead opportunity academic career evidence hypothesis innovation incentive allocate consensus initiate mechanism".split()
    def order(key):
        return (first.index(key) if key in first else len(first), ranks[key], key)
    groups = {"basic": [], "extensionWords": []}
    for key, (_, chinese, lemma, labels) in rows.items():
        tags = labels.split()
        if lemma or not chinese or not re.fullmatch(r"[a-z]+(?:-[a-z]+)*", key):
            continue
        if not CJK.search(chinese.splitlines()[0]) or chinese.startswith("["):
            continue
        if "cet4" in tags:
            groups["basic"].append(key)
        elif "cet6" in tags:
            groups["extensionWords"].append(key)
    for name, words in groups.items():
        words.sort(key=order)
        if len(words) < 1000:
            raise ValueError("Unexpectedly small " + name)
        print(name, len(words), words[:8])
    OUT.with_name("Exam.json").write_bytes(json.dumps(groups,separators=(",",":")).encode())
    buf = io.BytesIO()
    offsets = []
    for word, fields in sorted(rows.items()):
        offsets.append(buf.tell())
        if word in usage:
            fields.append(usage[word])
        buf.write("\t".join(f.replace("\t", " ") for f in [word]+fields).encode())
    offsets.append(buf.tell())
    temp = OUT.with_suffix(".elex.tmp")
    with temp.open("wb") as out:
        out.write(b"EM01")
        out.write(struct.pack(f"<{len(offsets)+1}I", len(rows), *offsets))
        out.write(buf.getbuffer())
    temp.replace(OUT)
    print(len(rows), "keys,", sum(bool(v[1]) for v in rows.values()), "entries,", len(usage), "example links,", OUT.stat().st_size,
          "bytes,", hashlib.sha256(OUT.read_bytes()).hexdigest())
    if coverage:
        with coverage.open(encoding="utf-8-sig") as f:
            words = {x["lookup"].strip().lower() for x in csv.DictReader(f)}
        missing = sorted(words - rows.keys())
        print("unique local reference terms", len(words), "missing", len(missing), missing[:50])


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--source", type=Path)
    parser.add_argument("--coverage", type=Path)
    args = parser.parse_args()
    build(args.source or acquire(), args.coverage)
