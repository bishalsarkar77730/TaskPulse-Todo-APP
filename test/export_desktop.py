"""Export files made and read by the real desktop code, for the app's tests.

    python export_desktop.py make <folder>   -> writes an export there
    python export_desktop.py read <file>     -> imports it into a new account
"""
import json
import os
import sys
import tempfile
from pathlib import Path

os.environ["APPDATA"] = tempfile.mkdtemp(prefix="taskpulse-export-tests-")
sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "soft"))

from taskpulse.controllers.vault import VaultController  # noqa: E402
from taskpulse.models import Database  # noqa: E402
from taskpulse.models.backup import EXPORT_COLLECTIONS, import_export  # noqa: E402
from taskpulse.models.export import export_all  # noqa: E402

MASTER = "correct horse 1"


def make(db, folder: str) -> dict:
    db.tasks.save_day("2026-12-20", [{"id": "a", "text": "Gym", "completed": True},
                                     {"id": "b", "text": "Report", "completed": False}])
    db.notes.save({"id": "n", "title": "बैंक", "content": "<p>Ask about the ₹ loan</p>"})
    db.reminders.save({"id": "r", "text": "Water", "mode": "interval", "interval": 30})
    db.spends.save({"id": "s", "name": "Tea", "amount": 12.5, "category": "Food", "date": "2026-12-20"})
    db.wallets.save({"id": "बैंक खाता", "balance": 42000.5})
    db.habits.save({"id": "h", "name": "Read", "history": ["2026-12-19"]})
    db.goals.save({"id": "g", "title": "Run", "steps": [{"text": "5 km", "done": False}]})
    db.budget.store({"monthly_salary": 50000, "salary_date": 5})
    db.monthly_bills.set("bill", "2026-12", "paid", "s")
    vault = VaultController(db)
    vault.create_master(MASTER)
    vault.add_entry("Mail", "me", "s3cret ₹")
    ok, path = export_all(db, folder)
    assert ok, path
    return {"path": path}


def read(db, path: str) -> dict:
    ok, counts = import_export(db, path)
    assert ok, counts
    vault, secrets = VaultController(db), {}
    if db.passwords.all():
        assert vault.unlock(MASTER)
        secrets = {e["service"]: vault.reveal(e["id"]) for e in vault.entries()}
    again = import_export(db, path)[1]
    return {"counts": counts, "again": sum(again.values()), "secrets": secrets,
            "records": {key: getattr(db, attr).all() for key, (attr, _) in EXPORT_COLLECTIONS.items()}}


if __name__ == "__main__":
    database = Database(folder=Path(tempfile.mkdtemp(prefix="taskpulse-export-pc-")), connect=False)
    ok, message, _ = database.auth.register("Asha", "asha@example.com", "password123")
    assert ok, message
    result = (make if sys.argv[1] == "make" else read)(database, sys.argv[2])
    sys.stdout.buffer.write(("\n@@" + json.dumps(result)).encode())
    sys.stdout.flush()
    os._exit(0)
