"""Run the built Mac app on disposable notes. Measure action to next runner tick, in ms."""
from collections import defaultdict
from pathlib import Path
from statistics import median
import json
import os
import sqlite3
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
APP = ROOT / "dist/DaisyNotes.app/Contents/MacOS/DaisyNotes"


def stress(count, paragraphs, folder):
    def play(actions, live=False):
        env = dict(os.environ, DAISYNOTES_DATA_DIR=folder, DAISYNOTES_TRACE=str(int(live)),
                   DAISYNOTES_SCRIPT="\n".join(actions))
        return subprocess.run([APP], env=env, check=True, timeout=55,
                              stderr=subprocess.PIPE, text=True).stderr

    play(["wait 10"])
    db = sqlite3.connect(Path(folder) / "daisynotes.sqlite3")
    for table in ("agent_notes", "bodies", "entries"):
        db.execute(f"DELETE FROM {table}")
    db.executemany("INSERT OR REPLACE INTO meta VALUES (?,?)",
                   [("state.last_open_entry", "0"), ("setting.discover.panel", "closed")])
    body = "\n".join(" ".join(f"word{(j*7+k*13)%900}" for k in range(50))
                     for j in range(paragraphs))
    expected = {}
    for i in range(count):
        title = f"Field journal {i}"
        text = title + "\n" + (body if i < 2 else body[:800])
        expected[str(i)] = text
        db.execute("INSERT INTO entries(id,title,preview,created_at,touched_at) VALUES(?,?,?,?,?)",
                   (str(i), title, text[20:130], 1700000000000, 1790000000000-i))
        db.execute("INSERT INTO bodies VALUES(?,?,?)", (str(i), json.dumps(dict(v=1, text=text)), text))
    db.commit()
    burst = "abcdefghijklmnopqrstuvwx"
    actions = ["wait 150", "key cmd+down"] + ["type " + burst]*18
    actions += ["rawkey 13 0"]*40 + ["rawkey 127 0"]*40
    actions += ["rawkey 63234 2"]*35 + ["rawkey 63235 2"]*35
    actions += ["key cmd+up", "down 376 150"]
    actions += [f"move {382+i*4} {150+i*3}" for i in range(100)]
    actions += ["up 778 447", "key backspace", "do Undo", "key cmd+down"]
    # The last edited note moves to row 0 when switching away.
    actions += ["type abc", "switch 1", "key cmd+down", "type xyz", "switch 0"]
    actions += ["type abc", "switch 0", "key cmd+down", "type xyz", "switch 0"]*24
    actions += ["wait 100"]
    timings = defaultdict(list)
    for line in play(actions, True).splitlines():
        if not line.startswith("frame "):
            print(line)
            continue
        index, _, elapsed = map(int, line.split()[1:])
        # The driver prepends one startup wait and reports the next 1-based index.
        action = actions[index-2]
        timings["drag" if action.startswith("move ") else action].append(elapsed/1000)
    print(count, "notes,", paragraphs*50, "body words")
    for action, times in timings.items():
        if len(times) >= 10:
            print(f"{action:30} n={len(times):3} median={median(times):5.2f} ms "
                  f"p95={sorted(times)[int(.95*len(times))]:5.2f} ms")
    expected["0"] += burst*18 + "abc"*25
    expected["1"] += "xyz"*25
    assert db.execute("PRAGMA integrity_check").fetchone() == ("ok",)
    assert dict(db.execute("SELECT entry_id,plain FROM bodies")) == expected
    assert all(json.loads(doc)["text"] == text for doc, text in db.execute("SELECT doc,plain FROM bodies"))
    db.close()


if __name__ == "__main__":
    for count, paragraphs in [(10, 1000), (1000, 10)]:
        with tempfile.TemporaryDirectory(prefix="daisy-stress-") as folder:
            stress(count, paragraphs, folder)
