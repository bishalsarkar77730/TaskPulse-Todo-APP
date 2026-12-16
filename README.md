# TaskPulse for Android and iPhone

The phone app for TaskPulse. It uses the same account and data as the desktop
software in `../soft`: tasks, money, notes, passwords, reminders, habits and goals.

There is no TaskPulse server. The phone and the computer meet in a MongoDB
database the user owns; without one, the app works on its own and keeps
everything, encrypted, on the phone.

## Using one account on both

1. Create a free database at [MongoDB Atlas](https://www.mongodb.com/docs/atlas/getting-started/).
   Under Network Access allow access from anywhere (`0.0.0.0/0`), because a
   phone's address keeps changing, and give the database user a strong password.
2. In the software: Settings > Sync & storage > Your database > Connect.
3. In the app: "I already use TaskPulse on my computer", then the same
   connection string, email and password.

It also works the other way round: start on the phone, connect the database
there, and sign in from the database on the computer.

## Development

```bash
flutter pub get
flutter run
flutter test        # includes comparisons with the software's code when ../soft is there
flutter analyze
```

`test/desktop.py` runs the software's real code for the comparisons (Python with
the packages from `../soft/requirements-dev.txt`).

Building for iPhone needs a Mac with Xcode: `flutter build ipa`. For Google Play,
create a signing key and set it up in `android/app/build.gradle.kts` first; release
builds are signed with the debug key until then.

[ARCHITECTURE.md](ARCHITECTURE.md) explains the structure, and
[../soft/SYNC.md](../soft/SYNC.md) the format both programs share.
