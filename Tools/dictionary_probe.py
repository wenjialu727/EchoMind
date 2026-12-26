"""Local-only, disposable SQLite index probe. Reports counts and timings, never definitions."""
import argparse
import csv
import hashlib
import json
import math
from pathlib import Path
import random
import sqlite3
import statistics
import tempfile
import time
import unicodedata


def normalized(text):
    return ' '.join(unicodedata.normalize('NFC', text).replace('’', "'").lower().split())


def read_rows(path):
    with path.open(encoding="utf-8-sig", newline="") as source:
        for row in csv.DictReader(source):
            yield (normalized(row['word']), row['word'], row['phonetic'],
                   row['translation'], row['exchange'], row['tag'])


def run(path, root):
    root.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=root) as temp:
        data = Path(temp) / 'lexicon.sqlite'
        t = time.perf_counter()
        writer = sqlite3.connect(data)
        try:
            writer.execute('CREATE TABLE entries (term TEXT, spelling TEXT, sound TEXT, gloss TEXT, forms TEXT, tags TEXT)')
            writer.executemany('INSERT INTO entries VALUES (?,?,?,?,?,?)', read_rows(path))
            writer.execute('CREATE INDEX idx_term ON entries(term)')
            writer.commit()
        finally:
            writer.close()
        created = time.perf_counter()-t
        lookup = 'SELECT spelling, sound, gloss, forms, tags FROM entries WHERE term=?'
        t = time.perf_counter()
        db = sqlite3.connect(data.as_uri()+'?mode=ro', uri=True)
        try:
            first = db.execute(lookup, ('bank',)).fetchall()
            opened_ms = (time.perf_counter()-t)*1000
            assert len(first) >= 1
            count, unique = db.execute('SELECT count(*), count(DISTINCT term) FROM entries').fetchone()
            plan = db.execute('EXPLAIN QUERY PLAN '+lookup, ('bank',)).fetchone()[-1]
            assert 'idx_term' in plan and db.execute('PRAGMA quick_check').fetchone()[0]=='ok'
            positive = ['BANK', 'take  off', 'lead', 'leaves', 'put off', 'address', 'in advance']
            for x in positive:
                assert any(r[2] for r in db.execute(lookup,(normalized(x),))),x
            assert not db.execute(lookup,('qzxvplorn',)).fetchall()
            rng = random.Random(1001)
            keys = [db.execute('SELECT term FROM entries WHERE rowid=?', (i,)).fetchone()[0]
                    for i in rng.sample(range(1,count+1), min(2500,count))]
            rng.shuffle(keys)
            timings = []
            for term in keys:
                t = time.perf_counter_ns()
                found = db.execute(lookup,(term,)).fetchall()
                timings.append((time.perf_counter_ns()-t)/1_000_000)
                assert found
        finally:
            db.close()
        with path.open('rb') as stream:
            digest = hashlib.file_digest(stream,'sha256').hexdigest()
        return dict(sqlite=sqlite3.sqlite_version, sourceSHA256=digest,
                    rows=count, uniqueKeys=unique, indexBytes=data.stat().st_size,
                    loadSeconds=round(created,2), firstConnectAndQueryMs=round(opened_ms,3),
                    samples=len(timings), medianMs=round(statistics.median(timings),4),
                    p95Ms=round(sorted(timings)[math.ceil(.95*len(timings))-1],4),
                    queryPlan=plan, sanityChecks=len(positive)+1)


if __name__=='__main__':
    arg = argparse.ArgumentParser()
    arg.add_argument('csv',type=Path)
    args = arg.parse_args()
    folder = Path(__file__).resolve().parents[1]/'build'
    report = json.dumps(run(args.csv,folder),indent=2)
    (folder/'dictionary.json').write_text(report+'\n',encoding='utf8')
    print(report)
