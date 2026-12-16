"""Runs a random but repeatable sequence of money operations on the desktop's
real FinanceController, for finance_test.dart to repeat on the phone's.

    python finance_desktop.py <seed> <count>

Prints ``{"steps": [...], "final": state}``. A step is ``{"op", "args",
"result", "events", "balances"}`` and, now and then, the whole ``state``.
Ids come from a counter, so both sides hand out the same ones.
"""
import json
import os
import random
import sys
import tempfile
from datetime import date
from itertools import count
from pathlib import Path
from types import SimpleNamespace

FOLDER = tempfile.mkdtemp(prefix="taskpulse-app-finance-")
os.environ["APPDATA"] = FOLDER
os.environ.setdefault("QT_QPA_PLATFORM", "offscreen")
sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "soft"))

from PySide6.QtCore import QCoreApplication  # noqa: E402

from taskpulse.controllers import finance  # noqa: E402
from taskpulse.models import Database  # noqa: E402

ids = count(1)
finance.uuid = SimpleNamespace(uuid4=lambda: f"id-{next(ids):04d}")

COLLECTIONS = ["spends", "fixed_spends", "savings", "wallets", "transfers", "borrowing", "given_money", "budget",
               "monthly_bills", "monthly_savings", "monthly_transfers", "monthly_emis", "initialized_months"]
MONTHS = ["2026-10", "2026-11", "2026-12", "2027-01"]

# Records as older versions left them: no kinds, numbers as text, missing
# fields, statuses kept on the record, unknown fields.
OLD_RECORDS = [
    ("wallets", {"id": "Petty cash", "balance": "300.50", "colour": "green"}),
    ("wallets", {"id": "SBI", "balance": 10000}),
    ("spends", {"id": "old-1", "date": "2026-12-03", "where": "Books", "amount": "450", "source": "SBI",
                "category": "Education"}),
    ("spends", {"id": "old-2", "date": "2026-12-04", "where": "Card bill", "amount": 999.99, "source": "SBI",
                "category": "General", "no_debit": True, "imported": True}),
    ("spends", {"id": "old-3", "date": "2026-11-30", "where": "No category", "amount": 12, "source": ""}),
    ("spends", {"id": "old-4", "date": "2026-12-12", "where": "Own category", "amount": 75, "source": "Petty cash",
                "category": "Pets"}),
    ("spends", {"id": "old-5", "date": "2026-12-01", "where": "BILL: Net", "amount": 500, "source": "SBI",
                "category": "Fixed"}),
    ("fixed_spends", {"id": "old-bill", "where": "Net", "amount": 500, "source": "SBI", "tenure": "Monthly",
                      "cycle": 1, "status": "Paid", "linked_spend_id": "old-5", "note": "fibre"}),
    ("fixed_spends", {"id": "old-bill-2", "where": "Gas", "amount": "910", "source": None, "tenure": "Cyclic",
                      "cycle": 45, "last_paid": "2026-11-10"}),
    ("savings", {"id": "old-saving", "title": "RD", "amount": 100, "source": "SBI", "status": "Paid",
                 "linked_spend_id": None}),
    ("borrowing", {"id": "old-loan", "where": "Car", "amount_rem": 5000, "monthly_pay": 1000, "source": "SBI",
                   "bank": "Axis"}),
    ("monthly_emis", {"id": "old-loan_2026-10", "emi_id": "old-loan", "month": "2026-10", "status": "Paid"}),
    ("given_money", {"id": "old-given", "person": "Mina", "amount": 700, "date": "2026-10-09", "source": "SBI"}),
]


def main(seed: int, steps: int) -> dict:
    rng = random.Random(seed)
    app = QCoreApplication([])  # noqa: F841
    db = Database(folder=Path(FOLDER), connect=False)
    db.user_id = "user-1"
    fin = finance.FinanceController(db)
    fin.today = lambda: date(2026, 12, 16)
    events = []
    fin.limit_exceeded.connect(events.append)

    def clean(value):
        if isinstance(value, dict):
            return {str(k): clean(v) for k, v in value.items() if k not in ("user_id", "updated_at")}
        return [clean(v) for v in value] if isinstance(value, (list, tuple)) else value

    def state() -> dict:
        by_id = {name: {r["id"]: clean(r) for r in getattr(db, name).all()} for name in COLLECTIONS}
        return {
            "records": by_id,
            "trash": sorted(t["payload"]["id"] for t in db.trash.all()),
            "last_account": fin.last_account(), "cash_account": fin.cash_account() is not None,
            "destinations": sorted(fin.transfer_destinations()), "active_month": fin.active_month(),
            "total": fin.total_balance(), "limits": fin.category_limits(),
            "paid_off": sorted(x["id"] for x in fin.loans() if fin.loan_paid_off(x)),
            "owed": {g["id"]: fin.given_outstanding(g) for g in fin.given()},
            "months": {m: clean({
                "overview": fin.overview(m), "plan": fin.plan(m), "progress": fin.month_progress(m),
                "days": fin.day_totals(m), "given": sorted(g["id"] for g in fin.given(m)),
                "costs": {b["id"]: fin.bill_cost(b, m) for b in fin.bills()},
            }) for m in MONTHS},
        }

    def amount(top=3000):
        # mostly quarters, so that sums are exact and limits can be hit exactly
        return rng.choice([rng.randint(1, top * 4) / 4, rng.randint(1, top // 100) * 100.0,
                           round(rng.uniform(.01, top), 2)])

    def pick(repo, unknown=.04):
        rows = sorted(r["id"] for r in getattr(db, repo).all())
        return rng.choice(rows) if rows and rng.random() > unknown else "missing"

    def account():
        return rng.choice(sorted(fin.wallet_names()) * 4 + ["N/A", "Nowhere"])

    def day():
        return f"{rng.choice(MONTHS)}-{rng.randint(1, 30):02d}"

    month = lambda: rng.choice(MONTHS + ["2026-12"] * 3)  # noqa: E731
    category = lambda: rng.choice(finance.ALL_CATEGORIES + ["Food", "Food", "Shopping", "Extras"])  # noqa: E731
    name = lambda: rng.choice(["Lunch", " Rent ", "Shop", "Phone", "Überweisung", ""])  # noqa: E731

    operations = {
        "save_wallet": (3, lambda: [rng.choice(["SBI", "ICICI", "Wallet cash", "Card", "Stocks", " New "]),
                                    rng.choice([amount(20000), -amount(500)]),
                                    rng.choice([None, None, pick("wallets")]),
                                    rng.choice([None, "bank", "cash", "card", "investment", "odd"])]),
        "delete_wallet": (.4, lambda: [pick("wallets")]),
        "add_spend": (12, lambda: [day(), name(), rng.choice([amount(), amount(), 0.0]), account(), category()]),
        "add_extra": (2, lambda: [name(), amount(500), account(), rng.choice([None, day()])]),
        "update_spend": (6, lambda: [pick("spends"), name().strip() or "x", amount(), account(), category()]),
        "delete_spend": (4, lambda: [pick("spends")]),
        "set_budget": (1, lambda: [rng.choice([None, 0.0, amount(60000)]), rng.choice([None, 1, 16, 17, 25, 40, 0])]),
        "set_category_limits": (3, lambda: [{category(): rng.choice([None, 0.0, amount(4000)]) for _ in range(3)}]),
        "set_budget_alerts": (.5, lambda: [rng.random() < .75]),
        "ensure_month": (2, lambda: [month()]),
        "save_bill": (3, lambda: [month(), name(), amount(), account(), rng.choice(["Monthly", "Cyclic"]),
                                  rng.choice([0, 1, 15, 30, 90]),
                                  rng.choice(["", "2026-11-20", "2026-12-31", "2026-02-30", "soon"]),
                                  rng.choice([None, pick("fixed_spends", 0)])]),
        "set_bill_status": (10, lambda: [pick("fixed_spends"), month(), rng.choice(finance.BILL_STATUSES)]),
        "delete_bill": (.7, lambda: [pick("fixed_spends")]),
        "save_saving": (4, lambda: [month(), name(), amount(), account(), rng.choice(finance.SAVING_STATUSES),
                                    rng.choice([None, pick("savings", 0)])]),
        "set_saving_status": (6, lambda: [pick("savings"), month(), rng.choice(finance.SAVING_STATUSES)]),
        "delete_saving": (.7, lambda: [pick("savings")]),
        "add_transfer": (3, lambda: [month(), account(), rng.choice([account(), "Cash"]),
                                     rng.choice([amount(), 0.0]), rng.choice(["", "note"]),
                                     rng.choice(finance.TRANSFER_STATUSES)]),
        "set_transfer_status": (6, lambda: [pick("transfers"), month(), rng.choice(finance.TRANSFER_STATUSES)]),
        "delete_transfer": (.7, lambda: [pick("transfers")]),
        "save_loan": (3, lambda: [name(), amount(20000), rng.randint(0, 4), amount(5000), account(),
                                  rng.choice([None, pick("borrowing", 0)])]),
        "set_emi_status": (12, lambda: [pick("borrowing"), month(), rng.choice(finance.EMI_STATUSES)]),
        "delete_loan": (.5, lambda: [pick("borrowing")]),
        "save_given": (3, lambda: [month(), name(), amount(), rng.choice([0.0, amount()]), rng.choice(["", "trip"]),
                                   account(), rng.choice(finance.GIVEN_STATUSES),
                                   rng.choice([None, pick("given_money", 0)])]),
        "set_given_status": (3, lambda: [pick("given_money"), month(), rng.choice(finance.GIVEN_STATUSES)]),
        "delete_given": (.5, lambda: [pick("given_money")]),
    }
    log = []

    def run(op, args):
        events.clear()
        if op == "raw":
            getattr(db, args[0]).save(dict(args[1]))
            result = None
        else:
            result = getattr(fin, op)(*[dict(a) if isinstance(a, dict) else a for a in args])
        log.append({"op": op, "args": args, "result": clean(result), "events": clean(events),
                    "balances": {w["id"]: w["balance"] for w in fin.wallets()}})
        if len(log) % 25 == 0:
            log[-1]["state"] = state()

    for record in OLD_RECORDS:
        run("raw", list(record))
    run("update_spend", ["old-2", "Imported", 40.0, "SBI", "Food"])      # no_debit: the balance stays
    run("delete_spend", ["old-2"])
    run("update_spend", ["old-1", "Books", 500.0, "Petty cash", "Education"])      # an amount kept as text
    for op in operations:                # each at least once, whatever the seed
        run(op, operations[op][1]())
    # exactly at a limit is not over it; one step further is
    run("set_budget_alerts", [True])
    run("set_category_limits", [{"Gifts": 1000.0}])
    run("add_spend", ["2026-08-01", "Gift", 1000.0, "SBI", "Gifts"])
    run("add_spend", ["2026-08-02", "Card", 0.25, "SBI", "Gifts"])
    names, weights = list(operations), [w for w, _ in operations.values()]
    while len(log) < steps:
        op = rng.choices(names, weights)[0]
        run(op, operations[op][1]())
    final = state()
    db.store.close()
    return {"steps": log, "final": final}


if __name__ == "__main__":
    output = main(int(sys.argv[1]), int(sys.argv[2]))
    sys.stdout.buffer.write(("\n@@" + json.dumps(output)).encode())
    sys.stdout.flush()
    os._exit(0)
