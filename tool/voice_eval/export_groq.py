"""Export only the fixed, synthetic DEV lab. No microphone, credentials or network."""
import csv
import hashlib
import json
import math
from pathlib import Path
import re
import statistics
import unicodedata

lab = Path("build/voice-lab8062")
out = Path("docs/m6/M6_8062")
out.mkdir(parents=True, exist_ok=True)
cases = {r["id"]: r for r in json.loads(Path("tool/voice_eval/groq_cases.json").read_text(encoding="utf8"))}
assert len(cases) == 30
rows, stats = [], []


def words(s):
    return re.findall(r"[^\W_]+", unicodedata.normalize("NFC", s).casefold())


def distance(a, b):
    costs = list(range(len(b) + 1))
    for i, w in enumerate(a, 1):
        new = [i]
        for j, v in enumerate(b, 1):
            new.append(min(new[-1] + 1, costs[j] + 1, costs[j-1] + (w != v)))
        costs = new
    return costs[-1]


def key(r):
    return r["id"], r["model"], r["prompt"]


def tally(seq, k):
    flags = [r[k] for r in seq if r[k] is not None]
    return f"{sum(flags)}/{len(flags)}" if flags else None


for source, folder, count in [("espeak", lab, 10), ("vais1000", lab/"piper", 30)]:
    scores = {key(r): r for r in json.loads((folder/"scored.json").read_text(encoding="utf8"))}
    data = [json.loads(line) for line in (folder/"output.ndjson").read_text(encoding="utf8").splitlines()]
    assert len(scores) == len(data) == count * (2 if source == "espeak" else 4)
    for r in data:
        c = cases[r["id"]]
        assert re.fullmatch("G[0-9]{2}", r["id"])
        assert hashlib.sha256((folder / (r["id"]+".wav")).read_bytes()).hexdigest() == r["sha256"]
        ref, got = words(c["transcript"]), words(r["actual"])
        rows.append(dict(source=source, category=c["category"], reference=c["transcript"],
                         exact=ref==got, edits=distance(ref, got), words=len(ref),
                         user_corrections=None, **{**r, **scores[key(r)]}))
    for mode in ["off", "on"] if source == "vais1000" else ["off"]:
        for model in ["whisper-large-v3", "whisper-large-v3-turbo"]:
            seq = [r for r in rows if (r["source"],r["prompt"],r["model"]) == (source,mode,model)]
            assert len(seq) == count
            ms = sorted(r["ms"] for r in seq if r["status"] == 200)
            result = dict(source=source, model=model, prompt=mode, requests=len(seq), ok=len(ms),
                          seconds=round(sum(r["seconds"] for r in seq), 2),
                          median_ms=statistics.median(ms),
                          p95_ms=ms[math.ceil(.95*len(ms))-1] if len(ms)>=20 else None,
                          wer_pct=round(100*sum(r["edits"] for r in seq)/sum(r["words"] for r in seq), 2))
            for name in ("exact","parsed","amount","unit","weight","reps","sets","catalog","context","draft"):
                result[name]=tally(seq,name)
            for kind in ("food","workout"):
                result[kind+"_name"]=tally([r for r in seq if cases[r["id"]]["intent"]=="log_"+kind],"name")
            for group in ("simple_food","multi_food"):
                result[group+"_draft"]=tally([r for r in seq if r["category"]==group],"draft")
            stats.append(result)
            print(*result.values())
for filename, data in [("synthetic",rows),("metrics",stats)]:
    (out/(filename+".json")).write_text(json.dumps(data,ensure_ascii=False,indent=2)+"\n",encoding="utf8")
    if filename == "metrics":
        with (out/"metrics.csv").open("w",encoding="utf-8-sig",newline="") as f:
            writer=csv.DictWriter(f,fieldnames=list(data[0]))
            writer.writeheader()
            writer.writerows(data)
