"""Drives the real desktop code for the app's tests.

    python desktop.py fixtures            -> JSON made by the desktop's own code
    python desktop.py <folder> <step>...  -> runs steps on a desktop "computer"

A step is JSON, e.g. ["note", "id", "title"]. Prints the resulting state.

The database address can be a real one, or ``memory:<file.json>``: a simulated
database that both programs load from and save to that file.
"""
import json
import os
import random
import sys
import tempfile
import time
from pathlib import Path

os.environ["APPDATA"] = tempfile.mkdtemp(prefix="taskpulse-app-tests-")
sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "soft"))

from taskpulse.controllers import _crypto  # noqa: E402
from taskpulse.models import auth, merge  # noqa: E402


def fixtures() -> dict:
    rng = random.Random(7)
    auth.PBKDF2_ITERATIONS = 1000
    key = _crypto.derive_key("correct horse 1", b"0123456789abcdef")

    def when():
        return f"2026-12-{rng.randint(10, 16)}T0{rng.randint(0, 9)}:00:00.{rng.randint(0, 999999):06d}"

    def day():
        if rng.random() < .08:
            return None
        tasks = []
        for task_id in rng.sample("abcdef", rng.randint(0, 5)):
            task = {"id": task_id, "text": f"t{rng.randint(0, 3)}", "completed": rng.random() < .5}
            if rng.random() < .8:
                task["updated_at"] = when()
            tasks.append(task)
        doc = {"date": "2026-12-16", "tasks": tasks, "updated_at": when()}
        if rng.random() < .6:
            doc["removed"] = {task_id: when() for task_id in rng.sample("abcdef", rng.randint(0, 3))}
        if rng.random() < .3:
            doc["replicated_to_tomorrow"] = rng.random() < .7
        return doc

    merges = []
    while len(merges) < 400:
        ours, theirs = day(), day()
        if ours or theirs:
            merges.append({"ours": ours, "theirs": theirs, "merged": merge.merge_day(ours, theirs)})
    stamps = []
    for _ in range(200):
        before, after = day(), day() or {"tasks": []}
        stamps.append({"previous": before, "tasks": after["tasks"],
                       "result": merge.stamp_day(before, after["tasks"], "2026-12-17T00:00:00")})
    return {
        "password": "pässword ₹1", "hash": auth.hash_password("pässword ₹1"),
        "master": "correct horse 1", "salt": _crypto.encode_salt(b"0123456789abcdef"),
        "verification": _crypto.encrypt_text(_crypto.VERIFICATION_TEXT, key),
        "secret": _crypto.encrypt_text("s3cret ₹!", key),
        "merges": merges, "stamps": stamps,
    }


def simulate(path: Path):
    """Serve every connection from ``path``. Returns a function that saves it."""
    import mongomock
    from taskpulse.models import cloud, sync
    server = mongomock.MongoClient()
    database = server[cloud.DB_NAME]
    for name, docs in json.loads(path.read_text(encoding="utf-8")).items():
        if docs:
            database[name].insert_many(docs)

    class Client:
        def __getitem__(self, name):
            return server[name]

        def close(self):
            pass

    def bulk_write(self, ops, ordered=True):        # mongomock can't read current pymongo's ops
        for op in ops:
            self.update_one(op._filter, op._doc, upsert=bool(op._upsert))

    mongomock.collection.Collection.bulk_write = bulk_write
    for module in (auth, cloud, sync):
        module.open_client = lambda uri, timeout_ms=0: Client()
    return lambda: path.write_text(json.dumps(
        {n: list(database[n].find({}, {"_id": 0})) for n in database.list_collection_names()}), encoding="utf-8")


def run(folder: str, steps: list) -> dict:
    from taskpulse.models import Database
    db = Database(folder=Path(folder), connect=False)
    out = {}
    for step in steps:
        name, args = step[0], step[1:]
        if name == "register":
            ok, out["message"], _ = db.auth.register(*args)
            assert ok, out
        elif name == "connect":
            ok, out["message"] = db.sync.connect_database(args[0])
            assert ok, out
        elif name == "from_database":
            ok, out["message"], _ = db.auth.sign_in_from_database(*args)
            out["ok"] = ok
        elif name == "note":
            db.notes.save({"id": args[0], "title": args[1], "content": ""})
        elif name == "delete":
            getattr(db, args[0]).delete(args[1])
        elif name == "day":
            db.tasks.save_day(args[0], args[1])
        elif name == "habit":
            db.habits.save({"id": args[0], "name": args[1]})
        elif name == "wallet":
            db.wallets.save({"id": args[0], "balance": args[1]})
        elif name == "setting":
            db.settings.set(*args)
        elif name == "work":
            from taskpulse.controllers.work_mode import WorkModeController
            work = WorkModeController(db)
            work.start(args[0], args[1]) if args else work.stop()
        elif name == "password":
            db.auth.update_profile({"password": args[0]})
        elif name == "vault":
            from taskpulse.controllers.vault import VaultController
            vault = VaultController(db)
            if len(args) == 3:
                vault.create_master(args[0])
                vault.add_entry(args[1], "me", args[2])
            else:
                assert vault.unlock(args[0])
                out["secrets"] = {e["service"]: vault.reveal(e["id"]) for e in vault.entries()}
        elif name == "sync":
            deadline = time.time() + 15
            if not db.cloud.data_connected:
                db.cloud.connect()
            while not db.cloud.data_connected and time.time() < deadline:
                time.sleep(.02)
            db.cloud.flush()
            out["other_device_wrote"] = db.sync.other_device_wrote()
            result = db.sync.full_sync()
            assert not result.error, result
        else:
            raise SystemExit(f"unknown step {name}")
    time.sleep(.05)
    db.cloud.flush()
    out.update(user_id=db.user_id,
               notes={n["id"]: n["title"] for n in db.notes.all()},
               habits={h["id"]: h["name"] for h in db.habits.all()},
               wallets={w["id"]: w["balance"] for w in db.wallets.all()},
               days={d["date"]: {t["id"]: [t["text"], t["completed"]] for t in d["tasks"]} for d in db.tasks.all()},
               currency=db.settings.get("currency"),
               work=db.sync.work_mode())
    db.close()
    return out


if __name__ == "__main__":
    if sys.argv[1] == "fixtures":
        result = fixtures()
    else:
        address = os.environ.get("TASKPULSE_TEST_DATABASE", "")
        save = simulate(Path(address[7:])) if address.startswith("memory:") else lambda: None
        result = run(sys.argv[1], [json.loads(a) for a in sys.argv[2:]])
        save()
    sys.stdout.buffer.write(("\n@@" + json.dumps(result)).encode())
    sys.stdout.flush()
    os._exit(0)
