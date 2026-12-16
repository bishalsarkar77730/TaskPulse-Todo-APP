// The home screen widgets for the iPhone. Not part of the Xcode project yet:
// see README.md in this folder.

import SwiftUI
import WidgetKit

@main
struct TaskPulseWidgets: WidgetBundle {
  var body: some Widget {
    TodayWidget()
    QuickAddWidget()
  }
}

// MARK: - Today

struct Item: Decodable, Identifiable {
  let id: String
  let text: String
  let time: String?
  let done: Bool
  let subtasks: Int
  let subtasksDone: Int
}

/// Days as `yyyy-MM-dd`, saved by WidgetBridge.swift. Nil when signed out.
func savedDays() -> [String: [Item]]? {
  guard let data = UserDefaults(suiteName: widgetGroup)?.data(forKey: widgetDaysKey) else { return nil }
  return try? JSONDecoder().decode([String: [Item]].self, from: data)
}

private let dayKey: DateFormatter = {
  let format = DateFormatter()
  format.locale = Locale(identifier: "en_US_POSIX")
  format.dateFormat = "yyyy-MM-dd"
  return format
}()

struct TodayEntry: TimelineEntry {
  let date: Date
  let message: String
  let items: [Item]

  init(date: Date, days: [String: [Item]]?) {
    self.date = date
    let found = days?[dayKey.string(from: date)]
    items = found ?? []
    if days == nil {
      message = "Open TaskPulse to sign in"
    } else if found == nil {
      message = "Open TaskPulse to see today"
    } else if items.isEmpty {
      message = "Nothing planned for today"
    } else {
      // Subtasks count as items, as in the app.
      let total = items.reduce(0) { $0 + 1 + $1.subtasks }
      let done = items.reduce(0) { $0 + ($1.done ? 1 : 0) + $1.subtasksDone }
      message = "\(done) of \(total) done"
    }
  }
}

struct TodayProvider: TimelineProvider {
  static let sample = [
    Item(id: "1", text: "Reply to Asha", time: nil, done: true, subtasks: 0, subtasksDone: 0),
    Item(id: "2", text: "Write the report", time: "2:00 PM", done: false, subtasks: 0, subtasksDone: 0),
    Item(id: "3", text: "Buy vegetables", time: "6:30 PM", done: false, subtasks: 0, subtasksDone: 0),
  ]

  func placeholder(in context: Context) -> TodayEntry {
    TodayEntry(date: Date(), days: [dayKey.string(from: Date()): Self.sample])
  }

  func getSnapshot(in context: Context, completion: @escaping (TodayEntry) -> Void) {
    completion(context.isPreview ? placeholder(in: context) : TodayEntry(date: Date(), days: savedDays()))
  }

  /// Now, and each midnight of the next week. The app reloads it at changes.
  func getTimeline(in context: Context, completion: @escaping (Timeline<TodayEntry>) -> Void) {
    let days = savedDays(), now = Date(), calendar = Calendar.current
    let midnights = (1...8).compactMap {
      calendar.date(byAdding: .day, value: $0, to: calendar.startOfDay(for: now))
    }
    completion(Timeline(entries: ([now] + midnights).map { TodayEntry(date: $0, days: days) }, policy: .never))
  }
}

struct TodayView: View {
  @Environment(\.widgetFamily) private var family
  let entry: TodayEntry

  private var rows: Int { family == .systemLarge ? 8 : family == .systemMedium ? 3 : 2 }

  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      Text(entry.date, format: .dateTime.weekday(.abbreviated).day().month(.abbreviated))
        .font(.headline)
      Text(entry.message).font(.footnote).foregroundColor(.secondary)
      // What is still to do first: there is no scrolling here.
      ForEach((entry.items.filter { !$0.done } + entry.items.filter(\.done)).prefix(rows)) { item in
        HStack(spacing: 6) {
          Image(systemName: item.done ? "checkmark.square.fill" : "square")
            .foregroundColor(item.done ? accent : .secondary)
            .accessibilityLabel(item.done ? "Done" : "To do")
          Text(item.text)
            .strikethrough(item.done)
            .foregroundColor(item.done ? .secondary : .primary)
            .lineLimit(1)
            .privacySensitive()
          Spacer(minLength: 4)
          if let time = item.time, family != .systemSmall {
            Text(time).foregroundColor(.secondary)
          }
        }
        .font(.subheadline)
      }
      Spacer(minLength: 0)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    .widgetSurface()
  }
}

struct TodayWidget: Widget {
  var body: some WidgetConfiguration {
    StaticConfiguration(kind: "today", provider: TodayProvider()) { TodayView(entry: $0) }
      .configurationDisplayName("Today")
      .description("Today's tasks and how many are done.")
      .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
  }
}

// MARK: - Quick add

struct QuickEntry: TimelineEntry { let date: Date }

struct QuickProvider: TimelineProvider {
  func placeholder(in context: Context) -> QuickEntry { QuickEntry(date: Date()) }
  func getSnapshot(in context: Context, completion: @escaping (QuickEntry) -> Void) {
    completion(QuickEntry(date: Date()))
  }
  func getTimeline(in context: Context, completion: @escaping (Timeline<QuickEntry>) -> Void) {
    completion(Timeline(entries: [QuickEntry(date: Date())], policy: .never))
  }
}

struct QuickAddView: View {
  private let buttons = [
    ("Task", "checkmark.circle", "add_task"),
    ("Expense", "creditcard", "add_expense"),
    ("Note", "note.text", "add_note"),
  ]

  var body: some View {
    HStack(spacing: 8) {
      ForEach(buttons, id: \.2) { label, icon, action in
        Link(destination: URL(string: "taskpulse://\(action)")!) {
          VStack(spacing: 6) {
            Image(systemName: icon).font(.title2).foregroundColor(accent)
            Text(label).font(.footnote).foregroundColor(.primary)
          }
          .frame(maxWidth: .infinity, maxHeight: .infinity)
          .background(Color(.secondarySystemFill))
          .clipShape(RoundedRectangle(cornerRadius: 12))
        }
        .accessibilityLabel("Add \(label.lowercased())")
      }
    }
    .widgetSurface()
  }
}

struct QuickAddWidget: Widget {
  var body: some WidgetConfiguration {
    StaticConfiguration(kind: "quick_add", provider: QuickProvider()) { _ in QuickAddView() }
      .configurationDisplayName("Quick add")
      .description("Add a task, an expense or a note with one tap.")
      .supportedFamilies([.systemMedium]) // small widgets can't have several links
  }
}

// MARK: - Look

private let accent = Color(red: 0xB8 / 255, green: 0x54 / 255, blue: 0x32 / 255)

extension View {
  /// iOS 17 draws the background and margins itself.
  @ViewBuilder func widgetSurface() -> some View {
    if #available(iOS 17.0, *) {
      containerBackground(Color(.systemBackground), for: .widget)
    } else {
      padding().background(Color(.systemBackground))
    }
  }
}
