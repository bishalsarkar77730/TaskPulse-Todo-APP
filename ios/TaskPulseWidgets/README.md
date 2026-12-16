# iPhone widgets

Today (the count and the next tasks; a tap opens the app) and Quick add (Task,
Expense, Note). The source is here, but the Xcode project doesn't use it yet,
so the app builds as before. Adding it needs a Mac with Xcode, and an Apple
developer team that can use App Groups. None of this has been compiled yet.

iOS 15 or later. There is no Work mode widget, and tasks can't be ticked on the
widget.

## 1. The target

1. Open `ios/Runner.xcworkspace`. File > New > Target > Widget Extension.
   Name it `TaskPulseWidgets`. Turn off "Include Live Activity", "Include
   Control" and "Include Configuration App Intent". Choose Cancel or Activate
   for the scheme; it doesn't matter.
2. Delete the Swift files that Xcode made. Keep its `Info.plist` and assets.
3. Add the files of this folder to the project with these targets (File
   inspector > Target Membership):

   | File | Runner | TaskPulseWidgets |
   | --- | --- | --- |
   | `TaskPulseWidgets.swift` | no | yes |
   | `WidgetShared.swift` | yes | yes |
   | `WidgetBridge.swift` | yes | no |

4. TaskPulseWidgets > General: minimum deployment iOS 15.0. Use the same
   version and build number as Runner.
5. If the build reports a cycle, move "Embed Foundation Extensions" above
   "Thin Binary" in Runner > Build Phases.

## 2. The App Group

For **both** targets: Signing & Capabilities > + Capability > App Groups, and
tick `group.io.github.bishalsarkar77730.taskpulse`. If you need another name,
change it in `WidgetShared.swift` too.

## 3. The link

In `Runner/Info.plist`:

```xml
<key>CFBundleURLTypes</key>
<array>
	<dict>
		<key>CFBundleURLName</key>
		<string>io.github.bishalsarkar77730.taskpulse</string>
		<key>CFBundleURLSchemes</key>
		<array>
			<string>taskpulse</string>
		</array>
	</dict>
</array>
<key>FlutterDeepLinkingEnabled</key>
<false/>
```

The second key keeps Flutter from treating the link as a page of its own.

## 4. The app's side

`Runner/AppDelegate.swift`, in `didInitializeImplicitFlutterEngine`:

```swift
WidgetBridge.shared.connect(engineBridge.applicationRegistrar.messenger())
```

`Runner/SceneDelegate.swift`, in the class:

```swift
override func scene(
  _ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions
) {
  super.scene(scene, willConnectTo: session, options: options)
  options.urlContexts.forEach { WidgetBridge.shared.open($0.url) }
}

override func scene(_ scene: UIScene, openURLContexts contexts: Set<UIOpenURLContext>) {
  super.scene(scene, openURLContexts: contexts)
  contexts.forEach { WidgetBridge.shared.open($0.url) }
}
```

## 5. Turn it on

The app sends nothing to the widgets unless it is built with

```
flutter build ios --dart-define=IOS_WIDGETS=true
```

## Try

* Add both widgets. Add and tick a task in the app: Today follows.
* Tap each button of Quick add, with the app closed and open.
* Sign out: Today says "Open TaskPulse to sign in".
* Leave the phone overnight: Today shows the new day.
