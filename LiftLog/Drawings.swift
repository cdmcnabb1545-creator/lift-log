import LiftLogCore
import SwiftUI

private extension Blob {
    var path: Path {
        Path { p in
            p.move(to: CGPoint(x: points[0].x, y: points[0].y))
            for (a, b, end) in curves {
                p.addCurve(to: CGPoint(x: end.x, y: end.y), control1: CGPoint(x: a.x, y: a.y), control2: CGPoint(x: b.x, y: b.y))
            }
            p.closeSubpath()
        }
    }
}

/// Paths built once and reused by every body map.
private enum BodyPaths {
    static let outline: Path = BodyMap.outline.reduce(into: Path()) { $0.addPath($1.path) }
    static let front = BodyMap.front.map { ($0.muscle, $0.blob.path) }
    static let back = BodyMap.back.map { ($0.muscle, $0.blob.path) }
}

/// Front and back figures. `color` returns nil for muscles that should stay plain.
struct BodyMapView: View {
    var selected: Muscle?
    let summary: String
    let color: (Muscle) -> Color?
    var onTap: ((Muscle) -> Void)?

    var body: some View {
        HStack(spacing: 12) {
            figure(BodyPaths.front)
            figure(BodyPaths.back)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Body map")
        .accessibilityValue(summary)
    }

    private func figure(_ regions: [(Muscle, Path)]) -> some View {
        GeometryReader { geo in
            let scale = min(geo.size.width / BodyMap.width, geo.size.height / BodyMap.height)
            let dx = (geo.size.width - BodyMap.width * scale) / 2
            Canvas { ctx, _ in
                ctx.translateBy(x: dx, y: 0)
                ctx.scaleBy(x: scale, y: scale)
                ctx.fill(BodyPaths.outline, with: .color(Theme.raised))
                for (muscle, path) in regions {
                    ctx.fill(path, with: .color(color(muscle) ?? Theme.paint(.far).opacity(0.35)))
                    ctx.stroke(path, with: .color(muscle == selected ? .primary : Theme.card), lineWidth: muscle == selected ? 3 : 1.4)
                }
            }
            .contentShape(Rectangle())
            .gesture(SpatialTapGesture().onEnded { tap in
                let p = CGPoint(x: (tap.location.x - dx) / scale, y: tap.location.y / scale)
                if let hit = regions.first(where: { $0.1.contains(p) }) { onTap?(hit.0) }
            }, including: onTap == nil ? .none : .all)
        }
        .aspectRatio(BodyMap.width / BodyMap.height, contentMode: .fit)
    }
}

/// The moving figure for one exercise. Holds still when Reduce Motion is on; tap to play or pause.
struct DemoView: View {
    let exercise: Exercise
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var playing: Bool?

    var body: some View {
        if let demo = Demos.demo(for: exercise.id) {
            let paused = !(playing ?? !reduceMotion)
            TimelineView(.animation(minimumInterval: 1 / 60, paused: paused)) { time in
                Canvas { ctx, size in
                    let scale = min(size.width / Demo.width, size.height / Demo.height)
                    ctx.translateBy(x: (size.width - Demo.width * scale) / 2, y: (size.height - Demo.height * scale) / 2)
                    ctx.scaleBy(x: scale, y: scale)
                    ctx.translateBy(x: 0, y: -Demo.top)
                    let t = time.date.timeIntervalSinceReferenceDate / demo.seconds
                    let phase = paused && playing == nil ? 0.5 : t - t.rounded(.down)
                    for shape in demo.frame(phase: phase, primary: exercise.muscle, secondary: exercise.secondary) {
                        switch shape {
                        case .line(let a, let b, let width, let paint):
                            let line = Path { $0.move(to: CGPoint(x: a.x, y: a.y)); $0.addLine(to: CGPoint(x: b.x, y: b.y)) }
                            ctx.stroke(line, with: .color(Theme.paint(paint)), style: StrokeStyle(lineWidth: width, lineCap: .round))
                        case .circle(let c, let r, let paint):
                            ctx.fill(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)), with: .color(Theme.paint(paint)))
                        }
                    }
                }
            }
            .aspectRatio(Demo.width / Demo.height, contentMode: .fit)
            .contentShape(Rectangle())
            .onTapGesture { playing = paused }
            .accessibilityElement()
            .accessibilityLabel("\(exercise.name) demonstration")
            .accessibilityAddTraits(.isButton)
            .accessibilityHint(paused ? "Plays the animation" : "Pauses the animation")
        }
    }
}

struct MuscleTargets: View {
    let exercise: Exercise

    var body: some View {
        VStack(spacing: 12) {
            BodyMapView(summary: "Primary \(exercise.muscle.rawValue). Secondary \(exercise.secondary.map(\.rawValue).joined(separator: ", "))") { m in
                m == exercise.muscle ? Theme.accent : exercise.secondary.contains(m) ? Theme.accentSoft : nil
            }
            .frame(maxHeight: 240)
            VStack(alignment: .leading, spacing: 6) {
                row(Theme.accent, "Primary", exercise.muscle.rawValue)
                if !exercise.secondary.isEmpty {
                    row(Theme.accentSoft, "Secondary", exercise.secondary.map(\.rawValue).joined(separator: ", "))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func row(_ color: Color, _ title: String, _ names: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Circle().fill(color).frame(width: 10, height: 10)
            Text(title).foregroundStyle(.secondary)
            Text(names)
        }
        .font(.subheadline)
        .accessibilityElement(children: .combine)
    }
}
