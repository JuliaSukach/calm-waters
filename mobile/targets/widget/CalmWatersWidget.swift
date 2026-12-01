import AppIntents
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
  var tick: Int = 0     // animation step: fish swim, plants sway, bubbles rise between steps
  var fed: Bool = false // just tapped "feed" (sea) or "rain" (forest)
  var feedStep: Int = 0  // 0...3 while fed: the food sinks (or rain falls) a little further each step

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

  static func entry(at date: Date, tick: Int = 0, fed: Bool = false) -> CWEntry {
    guard
      let raw = UserDefaults(suiteName: appGroup)?.string(forKey: "widget"),
      let json = raw.data(using: .utf8),
      let d = try? JSONDecoder().decode(SharedData.self, from: json),
      let start = formatter.date(from: d.start),
      let since = formatter.date(from: d.since)
    else {
      return CWEntry(date: date, streak: 0, total: 0, wins: 0, forest: false, hasData: false, tick: tick, fed: fed)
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
    return CWEntry(date: date, streak: streak, total: total, wins: d.wins, forest: d.world == "forest", hasData: true, tick: tick, fed: fed)
  }
}

// MARK: - Tap to feed the fish (aquarium) or make it rain (forest)

struct FeedIntent: AppIntent {
  static let title: LocalizedStringResource = "Feed the fish"
  static let isDiscoverable = false

  func perform() async throws -> some IntentResult {
    UserDefaults(suiteName: appGroup)?.set(Date().timeIntervalSince1970, forKey: "fedAt")
    return .result()
  }
}

// MARK: - Timeline: a new animation step every minute for the next 2 hours.
// iOS can't play continuous animation in a widget; it animates (for up to ~2 s) each time the entry changes.
// Entries inside one timeline don't use the daily reload budget, so 120 one-minute steps cost one reload per 2 hours.

private let step: TimeInterval = 60
private let steps = 120

struct Provider: TimelineProvider {
  func placeholder(in context: Context) -> CWEntry { .sample }

  func getSnapshot(in context: Context, completion: @escaping (CWEntry) -> Void) {
    let e = Calc.entry(at: Date(), tick: Int(Date().timeIntervalSince1970 / step))
    completion(context.isPreview && !e.hasData ? .sample : e)
  }

  func getTimeline(in context: Context, completion: @escaping (Timeline<CWEntry>) -> Void) {
    let now = Date()
    let fedAt = UserDefaults(suiteName: appGroup)?.double(forKey: "fedAt") ?? 0
    let fed = now.timeIntervalSince1970 - fedAt < 10
    let nowTick = Int(now.timeIntervalSince1970 / step)
    var entries: [CWEntry] = []
    if fed {
      // A tap plays a short burst: the food drops, everything moves a few times, then they swim on.
      for k in 0..<6 {
        var e = Calc.entry(at: now.addingTimeInterval(Double(k) * 2.5), tick: nowTick + 1000 + k, fed: k < 4)
        e.feedStep = k
        entries.append(e)
      }
    } else {
      entries.append(Calc.entry(at: now, tick: nowTick))
    }
    for k in 1...steps {
      let t = TimeInterval(nowTick + k) * step
      let date = Date(timeIntervalSince1970: t + 2)
      if let last = entries.last, date <= last.date { continue }
      entries.append(Calc.entry(at: date, tick: nowTick + k + 1))
    }
    // iOS may postpone the reload after the animation window (often overnight), so also schedule an entry
    // just after each of the next 7 local midnights: the day count then rolls over even without a reload.
    let animationEnd = entries.last?.date ?? now
    var midnight = Calendar.current.startOfDay(for: now)
    for _ in 0..<7 {
      guard let next = Calendar.current.date(byAdding: .day, value: 1, to: midnight) else { break }
      midnight = next
      let date = midnight.addingTimeInterval(5)
      if date <= animationEnd { continue }
      entries.append(Calc.entry(at: date, tick: Int(date.timeIntervalSince1970 / step)))
    }
    entries.sort { $0.date < $1.date }
    completion(Timeline(entries: entries, policy: .after(animationEnd)))
  }
}

// MARK: - Drawing

private let sea = Color(red: 0.07, green: 0.31, blue: 0.36)
private let foam = Color(red: 0.56, green: 0.85, blue: 0.80)
private let weed = Color(red: 0.26, green: 0.70, blue: 0.48)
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

/// A fish facing right; flip it with scaleEffect.
private struct FishShape: Shape {
  func path(in r: CGRect) -> Path {
    var p = Path()
    let bodyW = r.width * 0.68
    p.addEllipse(in: CGRect(x: r.maxX - bodyW, y: r.minY, width: bodyW, height: r.height))
    p.move(to: CGPoint(x: r.maxX - bodyW + 2, y: r.midY))
    p.addLine(to: CGPoint(x: r.minX, y: r.minY + r.height * 0.05))
    p.addLine(to: CGPoint(x: r.minX, y: r.maxY - r.height * 0.05))
    p.closeSubpath()
    return p
  }
}

private struct Fish: Identifiable {
  let id: Int
  let x: CGFloat, y: CGFloat, s: CGFloat
  let facing: CGFloat
  let color: Color
}

private struct Bubble: Identifiable {
  let id: String
  let x: CGFloat, y: CGFloat, r: CGFloat
}

private struct Tree: Identifiable {
  let id: Int
  let x: CGFloat, y: CGFloat, s: CGFloat
  let green: Color
}

/// A little aquarium or forest: one creature per binge-free day, plants for urges ridden out.
/// Each timeline step moves things a little, and WidgetKit animates between steps.
struct SceneView: View {
  let entry: CWEntry
  let maxCreatures: Int

  var body: some View {
    GeometryReader { geo in
      ZStack(alignment: .topLeading) {
        if entry.forest {
          Canvas { ctx, size in drawForestBackground(ctx, size.width, size.height) }
          forestLayer(geo.size.width, geo.size.height)
        } else {
          Canvas { ctx, size in drawSeaBackground(ctx, size.width, size.height) }
          seaLayer(geo.size.width, geo.size.height)
        }
      }
      .animation(.easeInOut(duration: 2), value: entry.tick)
      .animation(.easeInOut(duration: 1.5), value: entry.fed)
    }
  }

  // MARK: Sea

  private func drawSeaBackground(_ ctx: GraphicsContext, _ w: CGFloat, _ h: CGFloat) {
    ctx.fill(Path(CGRect(x: 0, y: 0, width: w, height: h)),
             with: .linearGradient(Gradient(colors: [Color(red: 0.25, green: 0.69, blue: 0.74), Color(red: 0.04, green: 0.27, blue: 0.32)]),
                                   startPoint: .zero, endPoint: CGPoint(x: 0, y: h)))
    for i in 0..<3 {
      var ray = Path()
      let x0 = w * CGFloat(0.15 + Double(i) * 0.3)
      ray.move(to: CGPoint(x: x0, y: 0))
      ray.addLine(to: CGPoint(x: x0 + w * 0.12, y: 0))
      ray.addLine(to: CGPoint(x: x0 + w * 0.02, y: h))
      ray.addLine(to: CGPoint(x: x0 - w * 0.08, y: h))
      ray.closeSubpath()
      ctx.fill(ray, with: .color(.white.opacity(0.05)))
    }
    var sand = Path()
    sand.move(to: CGPoint(x: 0, y: h))
    sand.addLine(to: CGPoint(x: 0, y: h - 12))
    sand.addQuadCurve(to: CGPoint(x: w, y: h - 10), control: CGPoint(x: w * 0.5, y: h - 20))
    sand.addLine(to: CGPoint(x: w, y: h))
    ctx.fill(sand, with: .color(Color(red: 0.95, green: 0.85, blue: 0.62)))
    ctx.stroke(sand, with: .color(Color(red: 0.59, green: 0.43, blue: 0.2).opacity(0.45)), lineWidth: 1.5)
    // Cartoon details, static: a coral, a rock, a shell and a little starfish on the sand.
    let outline = Color(red: 0.05, green: 0.16, blue: 0.19).opacity(0.55)
    func branch(_ x: CGFloat, _ y: CGFloat, _ a: CGFloat, _ l: CGFloat, _ d: Int, _ col: Color) {
      guard d < 3 else { return }
      let x1 = x + cos(a) * l, y1 = y + sin(a) * l
      var p = Path(); p.move(to: CGPoint(x: x, y: y)); p.addLine(to: CGPoint(x: x1, y: y1))
      ctx.stroke(p, with: .color(outline), style: StrokeStyle(lineWidth: CGFloat(5 - d) + 1.5, lineCap: .round))
      ctx.stroke(p, with: .color(col), style: StrokeStyle(lineWidth: CGFloat(5 - d), lineCap: .round))
      branch(x1, y1, a - 0.5, l * 0.7, d + 1, col); branch(x1, y1, a + 0.45, l * 0.7, d + 1, col)
    }
    branch(w * 0.62, h - 15, -.pi / 2, h * 0.09, 0, Color(red: 1, green: 0.56, blue: 0.69))
    let rock = Path(ellipseIn: CGRect(x: w * 0.8 - 16, y: h - 26, width: 32, height: 24))
    ctx.fill(rock, with: .color(Color(red: 0.53, green: 0.59, blue: 0.63))); ctx.stroke(rock, with: .color(outline), lineWidth: 1.2)
    var star = Path()
    let sc = CGPoint(x: w * 0.36, y: h - 6)
    for k in 0..<10 {
      let a = CGFloat(k) * .pi / 5 - .pi / 2, r: CGFloat = k % 2 == 0 ? 5 : 2.4
      let pt = CGPoint(x: sc.x + cos(a) * r, y: sc.y + sin(a) * r)
      if k == 0 { star.move(to: pt) } else { star.addLine(to: pt) }
    }
    star.closeSubpath()
    ctx.fill(star, with: .color(Color(red: 1, green: 0.62, blue: 0.41))); ctx.stroke(star, with: .color(outline), lineWidth: 1)
    var shell = Path()
    shell.addArc(center: CGPoint(x: w * 0.12, y: h - 4), radius: 4, startAngle: .degrees(180), endAngle: .degrees(0), clockwise: false)
    shell.closeSubpath()
    ctx.fill(shell, with: .color(Color(red: 1, green: 0.82, blue: 0.86))); ctx.stroke(shell, with: .color(outline), lineWidth: 1)
  }

  private func fishes(_ w: CGFloat, _ h: CGFloat) -> [Fish] {
    let count = min(entry.total, maxCreatures)
    let t = Double(entry.tick)
    return (0..<count).map { i in
      let n = entry.total - count + i + 1
      let s = CGFloat(n % 7 == 0 ? 8.5 : 4.5 + rnd(n, 1) * 2.5)
      let phase = rnd(n, 5) * 6.283, speed = 0.7 + rnd(n, 6) * 0.6
      let color = fishColors[Int(rnd(n, 7) * Double(fishColors.count)) % fishColors.count]
      if entry.fed {
        // Everyone gathers under the food.
        let x = w * CGFloat(0.5 + (rnd(n, 8) - 0.5) * 0.45)
        let y = h * CGFloat(0.2 + rnd(n, 9) * 0.25)
        return Fish(id: n, x: x, y: y, s: s, facing: x < w / 2 ? 1 : -1, color: color)
      }
      let baseX = s * 1.6 + CGFloat(rnd(n, 2)) * (w - s * 3.2)
      let x = min(max(baseX + CGFloat(sin(t * speed + phase)) * w * 0.18, s * 1.6), w - s * 1.6)
      let y = h * 0.12 + CGFloat(rnd(n, 3)) * h * 0.62 + CGFloat(sin(t * 0.6 + phase)) * h * 0.05
      let facing: CGFloat = cos(t * speed + phase) >= 0 ? 1 : -1
      return Fish(id: n, x: x, y: y, s: s, facing: facing, color: color)
    }
  }

  private func bubbles(_ w: CGFloat, _ h: CGFloat) -> [Bubble] {
    let stepsPerRise = 4
    return (0..<4).map { i in
      let t = entry.tick + i * 3
      let lap = t / stepsPerRise, step = t % stepsPerRise
      let x0 = w * CGFloat(i % 2 == 0 ? 0.78 : 0.28) + CGFloat(rnd(lap * 4 + i, 4) * 10 - 5)
      let y = h * (0.86 - 0.24 * CGFloat(step))
      return Bubble(id: "\(i)-\(lap)", x: x0 + CGFloat(step % 2 == 0 ? 4 : -4), y: y, r: CGFloat(3 + rnd(lap * 4 + i, 5) * 2.5))
    }
  }

  @ViewBuilder
  private func seaLayer(_ w: CGFloat, _ h: CGFloat) -> some View {
    let plants = 3 + min(entry.wins, 8)
    ForEach(0..<plants, id: \.self) { i in
      let x = w * CGFloat(i < 3 ? 0.1 + Double(i) * 0.38 : 0.05 + rnd(i + 50, 1) * 0.9)
      let ph = h * CGFloat(0.18 + rnd(i + 50, 2) * 0.22)
      Capsule()
        .fill(i < 3 ? weed.opacity(0.75) : weed)
        .frame(width: 3.5, height: ph)
        .rotationEffect(.degrees((entry.tick + i) % 2 == 0 ? 8 : -8), anchor: .bottom)
        .position(x: x, y: h - 13 - ph / 2)
    }
    // Bubbles rise in four steps; one that reaches the top fades out and a new one starts at the bottom.
    ForEach(bubbles(w, h)) { b in
      Circle()
        .stroke(.white.opacity(0.85), lineWidth: 1.5)
        .frame(width: b.r * 2, height: b.r * 2)
        .position(x: b.x, y: b.y)
        .transition(.opacity)
    }
    // Food drops in at the surface, then sinks a little further at each step.
    if entry.fed {
      ForEach(0..<8, id: \.self) { i in
        let sink = CGFloat(min(entry.feedStep, 3)) / 3
        Circle()
          .fill(Color(red: 0.96, green: 0.70, blue: 0.40))
          .frame(width: 5, height: 5)
          .position(x: w * CGFloat(0.3 + rnd(i, 11) * 0.4) + sink * CGFloat(rnd(i, 13) - 0.5) * 18,
                    y: h * CGFloat(0.05 + rnd(i, 12) * 0.08) + sink * h * 0.5)
          .transition(.opacity)
      }
    }
    ForEach(fishes(w, h)) { f in
      ZStack {
        FishShape().fill(f.color)
        FishShape().stroke(Color(red: 0.05, green: 0.16, blue: 0.19).opacity(0.55), lineWidth: 1)
        // Big friendly eye with a highlight, plus a rosy cheek.
        Circle().fill(.white).frame(width: f.s * 0.5, height: f.s * 0.5)
          .overlay(Circle().fill(Color(red: 0.06, green: 0.15, blue: 0.17)).frame(width: f.s * 0.28, height: f.s * 0.28).offset(x: f.s * 0.05))
          .overlay(Circle().fill(.white).frame(width: f.s * 0.1, height: f.s * 0.1).offset(x: f.s * 0.1, y: -f.s * 0.07))
          .offset(x: f.s * 0.6, y: -f.s * 0.12)
        Ellipse().fill(Color(red: 1, green: 0.47, blue: 0.59).opacity(0.5)).frame(width: f.s * 0.3, height: f.s * 0.18).offset(x: f.s * 0.35, y: f.s * 0.2)
      }
      .frame(width: f.s * 3, height: f.s * 1.2)
      .scaleEffect(x: f.facing, y: 1)
      .position(x: f.x, y: f.y)
    }
  }

  // MARK: Forest

  private func drawForestBackground(_ ctx: GraphicsContext, _ w: CGFloat, _ h: CGFloat) {
    let top = entry.fed ? Color(red: 0.55, green: 0.64, blue: 0.70) : Color(red: 0.56, green: 0.83, blue: 0.91)
    ctx.fill(Path(CGRect(x: 0, y: 0, width: w, height: h)),
             with: .linearGradient(Gradient(colors: [top, Color(red: 0.87, green: 0.95, blue: 0.92)]),
                                   startPoint: .zero, endPoint: CGPoint(x: 0, y: h)))
    var hill = Path()
    hill.move(to: CGPoint(x: 0, y: h))
    hill.addLine(to: CGPoint(x: 0, y: h * 0.55))
    hill.addQuadCurve(to: CGPoint(x: w, y: h * 0.5), control: CGPoint(x: w * 0.5, y: h * 0.38))
    hill.addLine(to: CGPoint(x: w, y: h))
    ctx.fill(hill, with: .color(Color(red: 0.43, green: 0.71, blue: 0.44)))
  }

  private func trees(_ w: CGFloat, _ h: CGFloat) -> [Tree] {
    let count = min(entry.total, maxCreatures)
    return (0..<count).map { i -> Tree in
      let n = entry.total - count + i + 1
      let y = h * 0.55 + CGFloat(rnd(n, 3)) * h * 0.4
      let sc: CGFloat = 0.55 + (y - h * 0.55) / (h * 0.4) * 0.6
      let s: CGFloat = (n % 7 == 0 ? 1.4 : 1.0) * sc * 9
      let green = n % 7 == 0 ? Color(red: 0.18, green: 0.42, blue: 0.31) : Color(red: 0.25 + rnd(n, 7) * 0.15, green: 0.56, blue: 0.31)
      return Tree(id: n, x: CGFloat(rnd(n, 2)) * w, y: y, s: s, green: green)
    }.sorted { $0.y < $1.y }
  }

  @ViewBuilder
  private func forestLayer(_ w: CGFloat, _ h: CGFloat) -> some View {
    ForEach(0..<2, id: \.self) { i in
      let drift = CGFloat((entry.tick + i * 5) % 8) / 8
      Capsule()
        .fill(.white.opacity(entry.fed ? 0.6 : 0.85))
        .frame(width: w * 0.28, height: h * 0.08)
        .position(x: -w * 0.1 + drift * w * 1.2, y: h * CGFloat(0.12 + Double(i) * 0.12))
    }
    if entry.fed {
      ForEach(0..<14, id: \.self) { i in
        Capsule()
          .fill(Color(red: 0.35, green: 0.55, blue: 0.85).opacity(0.7))
          .frame(width: 1.5, height: 6)
          .position(x: w * CGFloat(0.05 + rnd(i, 13) * 0.9), y: h * CGFloat(0.25 + rnd(i, 14) * 0.35))
          .transition(.move(edge: .top).combined(with: .opacity))
      }
    }
    ForEach(trees(w, h)) { t in
      VStack(spacing: -t.s * 0.3) {
        Circle().fill(t.green).frame(width: t.s * 2, height: t.s * 2)
        Rectangle().fill(Color(red: 0.48, green: 0.32, blue: 0.20)).frame(width: t.s * 0.36, height: t.s * 1.6)
      }
      .rotationEffect(.degrees((entry.tick + t.id) % 2 == 0 ? 3 : -3), anchor: .bottom)
      .scaleEffect(entry.fed ? 1.08 : 1, anchor: .bottom)
      .position(x: t.x, y: t.y - t.s * 1.7)
    }
    let flowers = min(entry.wins, 8)
    ForEach(0..<flowers, id: \.self) { i in
      Circle()
        .fill(Color(red: 1.0, green: 0.56, blue: 0.67))
        .frame(width: 6, height: 6)
        .scaleEffect((entry.tick + i) % 2 == 0 ? 1.15 : 0.85)
        .position(x: w * CGFloat(0.06 + rnd(i + 50, 1) * 0.88), y: h - 6 - CGFloat(rnd(i + 50, 2)) * 6)
    }
  }
}

/// Round "feed" (sea) or "rain" (forest) button.
private struct FeedButton: View {
  let forest: Bool
  var body: some View {
    Button(intent: FeedIntent()) {
      Image(systemName: forest ? "cloud.rain.fill" : "fish.fill")
        .font(.system(size: 13, weight: .bold))
        .foregroundStyle(.white)
        .frame(width: 30, height: 30)
        .background(Circle().fill(.black.opacity(0.28)))
    }
    .buttonStyle(.plain)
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
            .contentTransition(.numericText(value: Double(entry.streak)))
          Text(dayLabel).font(.system(size: 14, weight: .semibold)).foregroundStyle(.white)
          Text(entry.hasData ? creatures : "Open the app to start").font(.system(size: 12)).foregroundStyle(.white.opacity(0.8))
          Spacer(minLength: 0)
          HStack(spacing: 8) {
            Link(destination: URL(string: "calmwaters://urge")!) {
              Text("I have an urge")
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(Color(red: 0.14, green: 0.06, blue: 0.04))
                .padding(.horizontal, 12).padding(.vertical, 7)
                .background(Capsule().fill(Color(red: 0.94, green: 0.50, blue: 0.37)))
            }
            FeedButton(forest: entry.forest)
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
            .contentTransition(.numericText(value: Double(entry.streak)))
          Text(dayLabel).font(.system(size: 12, weight: .semibold))
          Spacer(minLength: 0)
          HStack(alignment: .bottom) {
            if entry.hasData && entry.total == 0 {
              Text(entry.forest ? "First tree\ngrows tomorrow" : "First fish\narrives tomorrow")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.white.opacity(0.9))
            }
            Spacer(minLength: 0)
            FeedButton(forest: entry.forest)
          }
          .padding(.bottom, 10)
        }
        .foregroundStyle(.white)
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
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
