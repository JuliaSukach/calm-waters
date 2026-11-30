import SwiftUI
import WidgetKit

// Must match the App Group in app.json and src/widgetData.ts.
private let appGroup = "group.com.juliasukach.calmwaters"

// MARK: - Data shared by the app

private struct SharedData: Decodable {
  let start: String
  let since: String
  let slips: [String]
  let wins: Int
  let world: String
}

struct CWEntry: TimelineEntry {
  let date: Date
  let streak: Int   // days in the current binge-free stretch
  let total: Int    // completed binge-free days in total (one fish or tree each)
  let wins: Int     // urges ridden out (one plant or flower each)
  let forest: Bool
  let hasData: Bool

  static let sample = CWEntry(date: Date(), streak: 12, total: 23, wins: 4, forest: false, hasData: true)
}

private enum Calc {
  static let cal = Calendar.current

  static let formatter: DateFormatter = {
    let f = DateFormatter()
    f.calendar = Calendar(identifier: .gregorian)
    f.locale = Locale(identifier: "en_US_POSIX")
    f.timeZone = .current
    f.dateFormat = "yyyy-MM-dd"
    return f
  }()

  static func entry(at date: Date) -> CWEntry {
    guard
      let raw = UserDefaults(suiteName: appGroup)?.string(forKey: "widget"),
      let json = raw.data(using: .utf8),
      let d = try? JSONDecoder().decode(SharedData.self, from: json),
      let start = formatter.date(from: d.start),
      let since = formatter.date(from: d.since)
    else {
      return CWEntry(date: date, streak: 0, total: 0, wins: 0, forest: false, hasData: false)
    }
    let today = cal.startOfDay(for: date)
    let streak = max(0, cal.dateComponents([.day], from: cal.startOfDay(for: start), to: today).day ?? 0)
    let slips = Set(d.slips)
    var total = 0
    var day = cal.startOfDay(for: since)
    while day < today {
      if !slips.contains(formatter.string(from: day)) { total += 1 }
      guard let next = cal.date(byAdding: .day, value: 1, to: day) else { break }
      day = next
    }
    return CWEntry(date: date, streak: streak, total: total, wins: d.wins, forest: d.world == "forest", hasData: true)
  }
}

// MARK: - Timeline: refresh now and at each of the next midnights

struct Provider: TimelineProvider {
  func placeholder(in context: Context) -> CWEntry { .sample }

  func getSnapshot(in context: Context, completion: @escaping (CWEntry) -> Void) {
    let e = Calc.entry(at: Date())
    completion(context.isPreview && !e.hasData ? .sample : e)
  }

  func getTimeline(in context: Context, completion: @escaping (Timeline<CWEntry>) -> Void) {
    let now = Date()
    var entries = [Calc.entry(at: now)]
    var midnight = Calendar.current.startOfDay(for: now)
    for _ in 0..<7 {
      guard let next = Calendar.current.date(byAdding: .day, value: 1, to: midnight) else { break }
      midnight = next
      entries.append(Calc.entry(at: midnight.addingTimeInterval(5)))
    }
    completion(Timeline(entries: entries, policy: .atEnd))
  }
}

// MARK: - Drawing

private let sea = Color(red: 0.07, green: 0.31, blue: 0.36)
private let foam = Color(red: 0.56, green: 0.85, blue: 0.80)
private let fishColors: [Color] = [
  Color(red: 1.0, green: 0.70, blue: 0.28), Color(red: 1.0, green: 0.50, blue: 0.40),
  Color(red: 1.0, green: 0.82, blue: 0.40), Color(red: 0.31, green: 0.88, blue: 0.71),
  Color(red: 1.0, green: 0.44, blue: 0.57), Color(red: 0.60, green: 0.84, blue: 1.0),
  Color(red: 0.76, green: 0.65, blue: 1.0),
]

private func rnd(_ i: Int, _ k: Int) -> Double {
  let x = sin(Double(i) * 12.9898 + Double(k) * 78.233) * 43758.5453
  return x - floor(x)
}

/// A little aquarium or forest: one creature per binge-free day, plants for urges ridden out.
struct SceneView: View {
  let entry: CWEntry
  let maxCreatures: Int

  var body: some View {
    Canvas { ctx, size in
      let w = size.width, h = size.height
      if entry.forest {
        drawForest(ctx, w, h)
      } else {
        drawSea(ctx, w, h)
      }
    }
  }

  private func drawSea(_ ctx: GraphicsContext, _ w: CGFloat, _ h: CGFloat) {
    ctx.fill(Path(CGRect(x: 0, y: 0, width: w, height: h)),
             with: .linearGradient(Gradient(colors: [Color(red: 0.25, green: 0.69, blue: 0.74), Color(red: 0.04, green: 0.27, blue: 0.32)]),
                                   startPoint: .zero, endPoint: CGPoint(x: 0, y: h)))
    var sand = Path()
    sand.move(to: CGPoint(x: 0, y: h))
    sand.addLine(to: CGPoint(x: 0, y: h - 12))
    sand.addQuadCurve(to: CGPoint(x: w, y: h - 10), control: CGPoint(x: w * 0.5, y: h - 20))
    sand.addLine(to: CGPoint(x: w, y: h))
    ctx.fill(sand, with: .color(Color(red: 0.89, green: 0.79, blue: 0.56)))

    let plants = min(entry.wins, 8)
    for i in 0..<plants {
      let x = w * CGFloat(0.08 + rnd(i + 50, 1) * 0.84), ph = h * CGFloat(0.22 + rnd(i + 50, 2) * 0.2)
      var p = Path()
      p.move(to: CGPoint(x: x, y: h - 12))
      p.addQuadCurve(to: CGPoint(x: x + 4, y: h - 12 - ph), control: CGPoint(x: x - 8, y: h - 12 - ph * 0.5))
      ctx.stroke(p, with: .color(Color(red: 0.26, green: 0.70, blue: 0.48)), style: StrokeStyle(lineWidth: 3, lineCap: .round))
    }

    let count = min(entry.total, maxCreatures)
    for i in 0..<count {
      let n = entry.total - count + i + 1
      let big = n % 7 == 0
      let s = CGFloat(big ? 8.5 : 4.5 + rnd(n, 1) * 2.5)
      let x = s * 1.6 + CGFloat(rnd(n, 2)) * (w - s * 3.2)
      let y = h * 0.12 + CGFloat(rnd(n, 3)) * h * 0.62
      let flip: CGFloat = rnd(n, 4) > 0.5 ? 1 : -1
      let color = fishColors[Int(rnd(n, 7) * Double(fishColors.count)) % fishColors.count]
      var tail = Path()
      tail.move(to: CGPoint(x: x - flip * s * 0.7, y: y))
      tail.addLine(to: CGPoint(x: x - flip * s * 1.5, y: y - s * 0.55))
      tail.addLine(to: CGPoint(x: x - flip * s * 1.5, y: y + s * 0.55))
      tail.closeSubpath()
      ctx.fill(tail, with: .color(color))
      ctx.fill(Path(ellipseIn: CGRect(x: x - s, y: y - s * 0.6, width: s * 2, height: s * 1.2)), with: .color(color))
      ctx.fill(Path(ellipseIn: CGRect(x: x + flip * s * 0.5 - s * 0.15, y: y - s * 0.25, width: s * 0.3, height: s * 0.3)), with: .color(.white))
    }
  }

  private func drawForest(_ ctx: GraphicsContext, _ w: CGFloat, _ h: CGFloat) {
    ctx.fill(Path(CGRect(x: 0, y: 0, width: w, height: h)),
             with: .linearGradient(Gradient(colors: [Color(red: 0.56, green: 0.83, blue: 0.91), Color(red: 0.87, green: 0.95, blue: 0.92)]),
                                   startPoint: .zero, endPoint: CGPoint(x: 0, y: h)))
    var hill = Path()
    hill.move(to: CGPoint(x: 0, y: h))
    hill.addLine(to: CGPoint(x: 0, y: h * 0.55))
    hill.addQuadCurve(to: CGPoint(x: w, y: h * 0.5), control: CGPoint(x: w * 0.5, y: h * 0.38))
    hill.addLine(to: CGPoint(x: w, y: h))
    ctx.fill(hill, with: .color(Color(red: 0.43, green: 0.71, blue: 0.44)))

    let count = min(entry.total, maxCreatures)
    var trees: [(x: CGFloat, y: CGFloat, n: Int)] = []
    for i in 0..<count {
      let n = entry.total - count + i + 1
      trees.append((x: CGFloat(rnd(n, 2)) * w, y: h * 0.55 + CGFloat(rnd(n, 3)) * h * 0.4, n: n))
    }
    for t in trees.sorted(by: { $0.y < $1.y }) {
      let sc: CGFloat = 0.55 + (t.y - h * 0.55) / (h * 0.4) * 0.6
      let s: CGFloat = (t.n % 7 == 0 ? 1.4 : 1.0) * sc * 9
      ctx.fill(Path(CGRect(x: t.x - s * 0.18, y: t.y - s * 1.6, width: s * 0.36, height: s * 1.6)),
               with: .color(Color(red: 0.48, green: 0.32, blue: 0.20)))
      let green = t.n % 7 == 0 ? Color(red: 0.18, green: 0.42, blue: 0.31) : Color(red: 0.25 + rnd(t.n, 7) * 0.15, green: 0.56, blue: 0.31)
      ctx.fill(Path(ellipseIn: CGRect(x: t.x - s, y: t.y - s * 3.2, width: s * 2, height: s * 2)), with: .color(green))
    }
    let flowers = min(entry.wins, 8)
    for i in 0..<flowers {
      let x = w * CGFloat(0.06 + rnd(i + 50, 1) * 0.88), y = h - 6 - CGFloat(rnd(i + 50, 2)) * 6
      ctx.fill(Path(ellipseIn: CGRect(x: x - 3, y: y - 3, width: 6, height: 6)), with: .color(Color(red: 1.0, green: 0.56, blue: 0.67)))
    }
  }
}

// MARK: - Widget views

struct CalmWatersWidgetView: View {
  @Environment(\.widgetFamily) var family
  let entry: CWEntry

  private var dayLabel: String { entry.streak == 1 ? "day binge-free" : "days binge-free" }
  private var creatures: String {
    entry.forest ? "\(entry.total) \(entry.total == 1 ? "tree" : "trees")" : "\(entry.total) fish"
  }

  var body: some View {
    switch family {
    case .accessoryCircular:
      ZStack {
        AccessoryWidgetBackground()
        VStack(spacing: 0) {
          Text("\(entry.streak)").font(.system(size: 22, weight: .bold, design: .rounded))
          Text("days").font(.system(size: 10))
        }
      }
      .widgetURL(URL(string: "calmwaters://home"))
    case .accessoryRectangular:
      VStack(alignment: .leading, spacing: 1) {
        Text("\(entry.streak) \(dayLabel)").font(.headline)
        Text(entry.hasData ? "\(creatures) so far" : "Open Calm Waters").font(.caption)
      }
      .widgetURL(URL(string: "calmwaters://home"))
    case .systemMedium:
      HStack(spacing: 12) {
        VStack(alignment: .leading, spacing: 4) {
          Text("\(entry.streak)").font(.system(size: 46, weight: .bold, design: .rounded)).foregroundStyle(.white)
          Text(dayLabel).font(.system(size: 14, weight: .semibold)).foregroundStyle(.white)
          Text(entry.hasData ? creatures : "Open the app to start").font(.system(size: 12)).foregroundStyle(.white.opacity(0.8))
          Spacer(minLength: 0)
          Link(destination: URL(string: "calmwaters://urge")!) {
            Text("I have an urge")
              .font(.system(size: 13, weight: .bold))
              .foregroundStyle(Color(red: 0.14, green: 0.06, blue: 0.04))
              .padding(.horizontal, 12).padding(.vertical, 7)
              .background(Capsule().fill(Color(red: 0.94, green: 0.50, blue: 0.37)))
          }
        }
        SceneView(entry: entry, maxCreatures: 30)
          .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
      }
      .padding(14)
      .widgetURL(URL(string: "calmwaters://home"))
    default:
      ZStack(alignment: .topLeading) {
        SceneView(entry: entry, maxCreatures: 14)
        LinearGradient(colors: [.black.opacity(0.35), .clear], startPoint: .top, endPoint: .center)
        VStack(alignment: .leading, spacing: 0) {
          Text("\(entry.streak)").font(.system(size: 40, weight: .bold, design: .rounded))
          Text(dayLabel).font(.system(size: 12, weight: .semibold))
        }
        .foregroundStyle(.white)
        .padding(12)
      }
      .widgetURL(URL(string: "calmwaters://home"))
    }
  }
}

struct CalmWatersWidget: Widget {
  let kind = "CalmWatersWidget"

  var body: some WidgetConfiguration {
    StaticConfiguration(kind: kind, provider: Provider()) { entry in
      CalmWatersWidgetView(entry: entry)
        .containerBackground(for: .widget) { sea }
    }
    .configurationDisplayName("Calm Waters")
    .description("Your binge-free days and your growing aquarium or forest.")
    .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular, .accessoryCircular])
    .contentMarginsDisabled()
  }
}
