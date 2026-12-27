"""Read-only checks for exam sense selection. No network, credentials or model."""

import argparse
import json
import re
import struct
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
RES = ROOT / "Resources"


def read_json(name):
    return json.loads((RES / name).read_text(encoding="utf-8"))


def split_row(row):
    part, space, gloss = row.partition(" ")
    if space and part.endswith(".") and len(part) < 8:
        return part, gloss
    return "释", row


def rows_for_exam():
    data = (RES / "English.elex").read_bytes()
    magic, count = struct.unpack_from("<4sI", data)
    start = 12 + 4 * count
    if magic != b"EM01" or start >= len(data):
        raise ValueError("Unexpected English.elex header")

    def offset(index):
        return start + struct.unpack_from("<I", data, 8 + 4 * index)[0]

    def rows(key):
        lo, hi = 0, count
        while lo < hi:
            mid = (lo + hi) // 2
            fields = data[offset(mid):offset(mid + 1)].decode().split("\t")
            if fields[0] == key:
                if fields[3]:
                    raise ValueError(f"Not a headword: {key}")
                return fields[2].splitlines()
            if fields[0] < key:
                lo = mid + 1
            else:
                hi = mid
        raise ValueError(f"Missing headword: {key}")

    return rows


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--changes", action="store_true", help="list old and new rows")
    parser.add_argument("--candidates", action="store_true",
                        help="list unreviewed noun-first rows with alternate parts of speech")
    args = parser.parse_args()
    source = (ROOT / "Core" / "StudyPlan.swift").read_text(encoding="utf-8")
    table = source.split("private static let teaching:", 1)[1].split("\n    ]", 1)[0]
    triples = re.findall(r'"([a-z-]+)":\s*\("([^"]+)",\s*"([^"]+)"\)', table)
    rules = {key: (part, cue) for key, part, cue in triples}
    if len(rules) != len(triples) or len(rules) != 120:
        raise ValueError("Expected 120 distinct 0.8.2 teaching rules")
    curated = {entry["term"] for entry in read_json("Starter.json")["entries"] + read_json("Learning.json")}
    lookup = rows_for_exam()
    seen = set()
    for book, keys in read_json("Exam.json").items():
        changed = curated_count = noun_adjective = 0
        for number, key in enumerate(keys, 1):
            if key in seen:
                raise ValueError(f"Duplicate headword: {key}")
            seen.add(key)
            if key in curated:
                curated_count += 1
                continue
            rows = lookup(key)
            parsed = [split_row(row) for row in rows]
            if not parsed or not parsed[0][1]:
                raise ValueError(f"Empty first row: {key}")
            if parsed[0][0] == "n." and len(parsed) > 1 and parsed[1][0] == "a.":
                noun_adjective += 1
            if key not in rules:
                if args.candidates and parsed[0][0] == "n." and any(
                        part not in {"n.", "释"} for part, _ in parsed[1:]):
                    print(book, number, key, *rows, sep="\t")
                continue
            expected, cue = rules.pop(key)
            matches = [i for i, (part, gloss) in enumerate(parsed)
                       if part == expected and cue in gloss]
            if len(matches) != 1 or matches[0] == 0 or parsed[matches[0]][1] in {
                    gloss for _, gloss in parsed[:matches[0]]}:
                raise ValueError(f"Recheck {key}: {matches}, {rows}")
            index = matches[0]
            changed += 1
            if args.changes:
                print(book, number, key, rows[0], rows[index], f"dict.1.{key}.{key}.{index}", sep="\t")
        print(f"{book}: {len(keys)} headwords, {curated_count} curated, "
              f"{noun_adjective} n. then a., {changed} changed")
    if rules:
        raise ValueError(f"Rules outside ordinary exam headwords: {sorted(rules)}")
    print(f"{len(seen)} distinct headwords. Structural checks only.")


if __name__ == "__main__":
    main()
