# TaskPulse phone app

Flutter, Android and iPhone. The same account and data as the desktop software
in `../soft`, shared through the user's own MongoDB database (`../soft/SYNC.md`).
Free: no plans, no ads, no analytics, no server.

```
lib/
  core/          crypto, theme, format           (no app state)
  models/        records, account, sync          (no widgets)
  controllers/   rules of each feature           (no widgets)
  services/      phone features: notifications, work mode, home screen widgets, background work
  widgets/       shared building blocks
  pages/         one folder per page
test/            runs without a phone; compares with the software's real code
```

Dependencies go one way: `pages -> controllers -> models -> core`.

## Models

`AppDatabase` (a `ChangeNotifier`) is the entry point. It notifies on every
change, made here or on another device, so pages `context.watch<AppDatabase>()`
and simply read what they need in `build`.

* `db.tasks` — `day(date)`, `saveDay(date, tasks)`, `saveDays({date: tasks})`,
  `from(date)`, `isReplicated`, `markReplicated`, `all()`
* `db.notes reminders passwords vault habits goals spends fixedSpends savings wallets
  transfers borrowing givenMoney initializedMonths` — `all()`, `get(key)`, `where({field: value})`,
  `save(record)` (adds `id`; returns the record), `delete(key)`, `deleteWhere({...})`
* `db.budget` — `load()`, `store(record)`
* `db.monthlyBills monthlySavings monthlyTransfers monthlyEmis` — `forMonth(yyyy-MM)`
  (`{ref: row}`), `forRecord(ref)`, `deleteForRecord(ref)`
* `db.isMonthInitialized(month)`, `db.markMonthInitialized(month)`
* `db.trash` — `add(type, payload, label)`, `all()`, `restore(id)`, `remove(id)`
* `db.setting(key)`, `db.setSetting(key, value)` — phone settings; `theme`, `currency`
  and `finance_budget_alerts` also follow the user to other devices
* `db.auth`, `db.sync` — see `auth.dart`, `sync.dart`. `AuthException.message` is for the user.

`all()`, `get()` and `where()` return copies you may change. With years of data prefer
`inMonth(yyyy-MM)` and `from(date)`; `views()` gives shared records for reading only,
`each()` one record at a time.

**Sync** (`sync.dart`, rules in `../soft/SYNC.md`) never downloads everything to find a
change. The keys of records that haven't been sent are kept in the setting `sync_unsent`,
written before the record itself, so `AppDatabase.write` and `erase` are the only ways to
change synced records. `sync_state` says what was compared last; `sync.forget()` makes the
next sync compare everything. Without a screen a check with no news is one query.
Tests move time with `wallClock` (`merge.dart`); `test/old_version_sync.dart` is an
older version of the app sharing the same database.

Records are `Json` (`Map<String, dynamic>`) with **exactly the desktop's field
names, values and types**; the two programs read each other's records. Keep
fields you don't know. Numbers may arrive as int or double: read with `toDouble`.

**Re-read before writing.** Another device may have changed a record while a
form was open. Fetch the current record, change only the fields the user
changed, save. Never write back a list of tasks read earlier.

## Controllers

Plain classes taking `AppDatabase`, created where needed (`TaskController(db)`);
pure rules, no widgets, ported from `../soft/taskpulse/controllers`. Only
`VaultController` has state (unlocked or not) and is a provided `ChangeNotifier`.

## Services

`AppServices` holds what works behind the pages. `AppHost` opens and closes the
encrypted store. On Android one Flutter engine (`EngineHost.kt`) serves both the
screen and background work, so the store is never open twice.

* **Work mode** (`work_mode.dart`, `Work*.kt`). Android keeps the state, because it
  must work while the app is closed; the app edits modes and shows the state. Sessions
  are shared with the software, modes and app lists stay on the phone. An iPhone lets
  no app silence others, so there the page explains Apple's Focus.
* **Ending Work mode early** goes through `endWorkMode` (`end_early_page.dart`) inside
  the app and `EndActivity.kt` outside it, never straight to `stop`. Both say the same
  things, only what is true (`stakes`), and want a button held for four seconds. In the
  first minute, and whenever the screen can't open, it stops at once. A stop from the
  computer is applied as it is. A session that reaches its end adds to `streak`.
* **Paused apps** (`AppPauser.kt`, `PausedActivity.kt`). `WorkListener` looks which app is
  in front: every second while apps are paused or a payment is open, else every five, and
  only while the screen is on, unlocked and something needs it. Nothing is drawn over
  another app: a screen of ours opens and closes again. What must always work (phone,
  emergency, text messages, settings, home, keyboard) can't be paused.
* **Note every payment** (`spending.dart`, `Spend*.kt`, `PaymentText.kt`), off by default.
  A notification of a chosen payment app, the text message app or a bank that says money
  went out opens the form, with the amount. Only the UPI PIN page seen and no such
  notification (a balance check, or a payment nobody reported): a quiet notification
  asks "Did you just pay?" and can be ignored. Opening a payment app asks nothing. Of a
  notification only amount, name and time are kept, and all of it stays on the phone.
  * `Payments` (SpendRules.kt) holds the rules: which reports are the same payment, when
    the form comes back, what switching off forgets. A payment stays open until it is
    noted or dismissed, but the form can always be left.
  * The form is native, so it is there at once. It knows names and amounts of bills, EMIs
    and savings, no balances, and only while the feature is on and somebody is signed in.
  * What was noted waits on the phone under an id made there. `SyncWorker` has
    `NoteSpending` write it down with the Money page's own operations: once, whatever is
    repeated. A bill paid or deleted meanwhile becomes a plain expense with its name.
* An expense in the category General needs a description, here and in the software.
* **Widgets** (`home_widgets.dart`, `Widget*.kt`). They can't read the encrypted store,
  so they get a copy of eight days of task names, times and states, never money or
  passwords. A tick is kept on the phone, then `SyncWorker` syncs, applies it through
  `TaskController` and sends it. A task changed later elsewhere wins.
* **Background check**. Android runs it every 15 minutes at best, and only when a synced
  account has a work mode set up.
* **iPhone widgets** are written but not part of the Xcode project yet:
  `ios/TaskPulseWidgets/README.md`.

## Pages

Each tab or screen is a `const XPage()` with its own `Scaffold` and `AppBar`.
Main tabs have a `RefreshButton`, and lists refresh when pulled down: `PageBody`
does that already, other lists go inside `PullToRefresh` (`widgets/refresh.dart`).
Use `core/theme.dart` (`context.colors`, `context.text`) and
`widgets/widgets.dart`; never a literal colour.

Look: calm and plain, like the software. Warm neutrals, one accent for the main
action and selection, hairline cards, sentence case, specific wording ("Add
expense"). No gradients, shadows, emoji, exclamation marks or marketing tone.

Phone habits: the main action is a `FloatingActionButton`; forms open with
`showFormSheet`; deleting is followed by `notify(..., action: 'Undo')` where the
item goes to Recently deleted; touch targets at least 44 px; text must survive
the phone's largest font setting and a 320 px wide screen; icon-only buttons
have tooltips. Lists that can grow long use lazy builders.
