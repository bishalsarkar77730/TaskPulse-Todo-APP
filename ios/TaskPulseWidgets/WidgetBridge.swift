// Belongs to the app (Runner), not to the widgets. The other side is
// lib/services/home_widgets.dart.

import Flutter
import WidgetKit

final class WidgetBridge {
  static let shared = WidgetBridge()

  private static let actions: Set<String> = ["add_task", "add_expense", "add_note", "work_mode"]
  private var channel: FlutterMethodChannel?
  private var waiting: String?

  func connect(_ messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(name: "taskpulse/widgets", binaryMessenger: messenger)
    channel.setMethodCallHandler { [weak self] call, result in self?.handle(call, result) }
    self.channel = channel
  }

  /// A link from the Quick add widget. False if it is something else.
  @discardableResult
  func open(_ url: URL) -> Bool {
    guard url.scheme == "taskpulse", let action = url.host, Self.actions.contains(action) else { return false }
    waiting = action
    channel?.invokeMethod("launch", arguments: nil)
    return true
  }

  private func handle(_ call: FlutterMethodCall, _ result: FlutterResult) {
    let store = UserDefaults(suiteName: widgetGroup)
    switch call.method {
    case "save":
      guard let days = call.arguments as? [String: Any], JSONSerialization.isValidJSONObject(days),
        let data = try? JSONSerialization.data(withJSONObject: days)
      else { return result(FlutterError(code: "invalid", message: nil, details: nil)) }
      store?.set(data, forKey: widgetDaysKey)
      WidgetCenter.shared.reloadTimelines(ofKind: "today")
      result(nil)
    case "clear":
      store?.removeObject(forKey: widgetDaysKey)
      WidgetCenter.shared.reloadTimelines(ofKind: "today")
      result(nil)
    case "ticks":
      result([Any]())  // tasks can't be ticked on this widget
    case "takeLaunchAction":
      result(waiting)
      waiting = nil
    default:
      result(FlutterMethodNotImplemented)
    }
  }
}
