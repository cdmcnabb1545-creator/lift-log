import Foundation

public struct Pt: Hashable, Sendable {
    public var x, y: Double
    public init(_ x: Double, _ y: Double) { self.x = x; self.y = y }
    static func + (a: Pt, b: Pt) -> Pt { Pt(a.x + b.x, a.y + b.y) }
    static func - (a: Pt, b: Pt) -> Pt { Pt(a.x - b.x, a.y - b.y) }
    static func * (a: Pt, k: Double) -> Pt { Pt(a.x * k, a.y * k) }
    var length: Double { (x * x + y * y).squareRoot() }
    static func mix(_ a: Pt, _ b: Pt, _ t: Double) -> Pt { a + (b - a) * t }
}

/// What a shape is, so each platform can pick its own color. `edge` is the background color, used to set an arm apart from the body.
public enum Paint: Hashable, Sendable { case body, far, primary, secondary, prop, load, cable, floor, edge }

public enum Shape2D: Hashable, Sendable {
    case line(Pt, Pt, width: Double, Paint)
    case circle(Pt, Double, Paint)
}

/// A closed smooth outline through its points.
public struct Blob: Hashable, Sendable {
    public let points: [Pt]
    init(_ p: [(Double, Double)]) { points = p.map { Pt($0.0, $0.1) } }
    init(points: [Pt]) { self.points = points }
    var mirrored: Blob { Blob(points: points.map { Pt(200 - $0.x, $0.y) }) }

    /// Cubic curves (Catmull-Rom) as (control 1, control 2, end). Begin at `points[0]`.
    public var curves: [(Pt, Pt, Pt)] {
        let n = points.count
        return (0..<n).map { i in
            let a = points[(i + n - 1) % n], b = points[i], c = points[(i + 1) % n], d = points[(i + 2) % n]
            return (b + (c - a) * (1.0 / 6), c - (d - b) * (1.0 / 6), c)
        }
    }
}

public enum BodyMap {
    public static let width = 200.0, height = 430.0
    public struct Region: Hashable, Sendable, Identifiable {
        public let id: String
        public let muscle: Muscle
        public let blob: Blob
    }

    private static func pair(_ m: Muscle, _ side: String, _ i: Int, _ p: [(Double, Double)]) -> [Region] {
        let b = Blob(p)
        return [Region(id: "\(side)\(m.rawValue)\(i)L", muscle: m, blob: b), Region(id: "\(side)\(m.rawValue)\(i)R", muscle: m, blob: b.mirrored)]
    }

    /// Skin, drawn under the muscles. Same for front and back.
    public static let outline: [Blob] = {
        let half = [
            Blob([(100, 62), (86, 66), (66, 74), (52, 86), (56, 110), (64, 140), (69, 172), (64, 200), (62, 222), (100, 232)]),
            Blob([(60, 76), (46, 86), (39, 108), (35, 138), (28, 168), (21, 200), (17, 216), (24, 226), (32, 218), (35, 200), (46, 172), (54, 142), (62, 112), (68, 88)]),
            Blob([(63, 212), (58, 240), (61, 282), (67, 312), (63, 340), (67, 376), (71, 400), (62, 414), (82, 416), (86, 398), (89, 360), (91, 326), (94, 290), (99, 240), (100, 218)]),
        ]
        return [Blob([(100, 10), (87, 15), (82, 32), (87, 50), (100, 60), (113, 50), (118, 32), (113, 15)]),
                Blob([(90, 48), (89, 62), (84, 72), (116, 72), (111, 62), (110, 48)])] + half + half.map(\.mirrored)
    }()

    private static let sideDelt: [(Double, Double)] = [(53, 82), (45, 91), (41, 102), (43, 112), (48, 107), (50, 94)]
    private static let forearm: [(Double, Double)] = [(40, 151), (33, 161), (27, 182), (25, 200), (32, 200), (41, 178), (48, 157), (47, 150)]

    public static let front: [Region] =
        pair(.traps, "f", 0, [(88, 63), (74, 71), (66, 76), (82, 78), (94, 77)])
        + pair(.sideDelts, "f", 0, sideDelt)
        + pair(.frontDelts, "f", 0, [(64, 78), (56, 82), (53, 94), (51, 107), (60, 97), (67, 84)])
        + pair(.upperChest, "f", 0, [(98, 82), (82, 80), (70, 85), (63, 96), (80, 94), (98, 96)])
        + pair(.chest, "f", 0, [(98, 98), (80, 96), (63, 99), (64, 109), (70, 116), (83, 120), (98, 115)])
        + pair(.biceps, "f", 0, [(51, 111), (43, 118), (39, 134), (42, 147), (49, 144), (56, 128), (57, 114)])
        + pair(.forearms, "f", 0, forearm)
        + pair(.abs, "f", 0, [(98, 120), (86, 122), (84, 145), (85, 175), (91, 200), (98, 208)])
        + pair(.obliques, "f", 0, [(81, 123), (69, 119), (68, 140), (73, 168), (68, 192), (82, 196), (81, 160)])
        + pair(.abductors, "f", 0, [(69, 196), (64, 206), (62, 222), (64, 232), (70, 212), (75, 201)])
        + pair(.quads, "f", 0, [(71, 214), (63, 238), (63, 268), (69, 296), (76, 280), (77, 245), (76, 220)])
        + pair(.quads, "f", 1, [(80, 224), (80, 250), (78, 282), (77, 302), (87, 302), (91, 282), (90, 254), (86, 234)])
        + pair(.adductors, "f", 0, [(97, 218), (86, 219), (91, 238), (94, 262), (95, 280), (98, 256), (99, 236)])
        + pair(.calves, "f", 0, [(69, 324), (66, 344), (69, 372), (74, 384), (75, 350), (74, 330)])
        + pair(.calves, "f", 1, [(86, 326), (81, 344), (80, 370), (83, 380), (87, 356), (89, 338)])

    public static let back: [Region] =
        pair(.traps, "b", 0, [(98, 58), (91, 64), (70, 75), (82, 86), (92, 108), (98, 132)])
        + pair(.sideDelts, "b", 0, sideDelt)
        + pair(.rearDelts, "b", 0, [(66, 78), (57, 82), (54, 94), (52, 106), (64, 98), (75, 88)])
        + pair(.upperBack, "b", 0, [(78, 91), (67, 100), (64, 109), (78, 116), (92, 126), (89, 107)])
        + pair(.lats, "b", 0, [(63, 112), (65, 136), (75, 159), (90, 166), (97, 150), (93, 130), (78, 119)])
        + pair(.triceps, "b", 0, [(50, 110), (42, 120), (39, 136), (43, 149), (51, 144), (57, 126), (58, 110)])
        + pair(.forearms, "b", 0, forearm)
        + pair(.lowerBack, "b", 0, [(98, 158), (90, 170), (79, 167), (79, 182), (86, 194), (98, 200)])
        + pair(.abductors, "b", 0, [(74, 180), (66, 192), (63, 208), (69, 203), (81, 196), (78, 186)])
        + pair(.glutes, "b", 0, [(97, 206), (84, 200), (69, 205), (64, 221), (69, 238), (84, 243), (97, 234)])
        + pair(.hamstrings, "b", 0, [(68, 244), (63, 266), (68, 298), (75, 304), (78, 278), (79, 248)])
        + pair(.hamstrings, "b", 1, [(83, 249), (82, 278), (80, 304), (88, 300), (93, 272), (95, 246)])
        + pair(.calves, "b", 0, [(71, 317), (65, 336), (68, 360), (76, 370), (78, 344), (77, 322)])
        + pair(.calves, "b", 1, [(82, 320), (81, 346), (82, 368), (88, 356), (91, 336), (88, 320)])
}

// MARK: - Exercise demos

/// A limb, either as a point to reach or as two bone angles. Angles: 0 is straight down, 90 is forward.
enum Limb: Sendable {
    case at(Pt)
    case fromRoot(Pt)
    case fromHip(Pt)
    case bones(Double, Double)
}

struct Pose: Sendable {
    var hip: Pt
    /// 0 upright, positive leaning forward, -90 flat on the back.
    var torso: Double
    var arm: Limb
    var leg: Limb
    var farArm: Limb?
    var farLeg: Limb?
    var shrug = 0.0
}

enum Joint: Sendable { case hand, hip, neck, foot }

enum Prop: Sendable {
    case barbell(Joint, radius: Double)
    case dumbbell(Joint)
    case cable(from: Pt)
    case wheel
    case sled
    case fixed(Pt, Pt, Double)
}

public struct Demo: Sendable {
    enum View: Sendable { case side, front }
    var view = View.side
    var poses: [Pose]
    var props: [Prop] = []
    /// Which way elbows and knees fold.
    var elbow = 1.0, knee = 1.0
    var torsoScale = 1.0
    /// Runs through the poses in a circle instead of back and forth.
    var loops = false
    public var seconds = 2.8

    /// Drawing area: x from 0 to 200, y from `top` to `top + 210`.
    public static let width = 200.0, height = 210.0, top = -20.0
    static let upperArm = 27.0, forearm = 27.0, thigh = 40.0, shin = 40.0, trunk = 52.0

    /// Shapes in back-to-front order. `phase` runs 0 to 1 and repeats.
    public func frame(phase: Double, primary: Muscle, secondary: [Muscle] = []) -> [Shape2D] {
        let p = phase - phase.rounded(.down)
        let skeletons: Skeleton
        if loops {
            let f = p * Double(poses.count), i = Int(f) % poses.count
            skeletons = blend(poses[i], poses[(i + 1) % poses.count], f - f.rounded(.down))
        } else {
            // Rest briefly at both ends, ease in between.
            let tri = p < 0.5 ? p * 2 : 2 - p * 2
            let c = min(max((tri - 0.08) / 0.84, 0), 1), e = c * c * (3 - 2 * c)
            let f = e * Double(poses.count - 1), i = min(Int(f), max(poses.count - 2, 0))
            skeletons = poses.count == 1 ? blend(poses[0], poses[0], 0) : blend(poses[i], poses[i + 1], f - Double(i))
        }
        return draw(skeletons, primary, Set(secondary))
    }

    struct Skeleton { var hip, neck, head, root, elbow, hand, knee, foot: Pt; var far: (Pt, Pt)?; var farLeg: (Pt, Pt)? }

    private func blend(_ a: Pose, _ b: Pose, _ t: Double) -> Skeleton {
        func mix(_ x: Double, _ y: Double) -> Double { x + (y - x) * t }
        func dir(_ deg: Double) -> Pt { Pt(sin(deg * .pi / 180), cos(deg * .pi / 180)) }
        let hip = Pt.mix(a.hip, b.hip, t), up = dir(mix(a.torso, b.torso))
        let trunkDir = Pt(up.x, -up.y)
        let neck = hip + trunkDir * (Self.trunk * torsoScale)
        let head = neck + trunkDir * (torsoScale < 1 ? 8 : 17)
        let front = view == .front
        let shoulder = neck + Pt(front ? 17 : 0, (front ? 5 : 0) - mix(a.shrug, b.shrug))
        let hipJoint = hip + Pt(front ? 8 : 0, 0)

        func solve(_ la: Limb, _ lb: Limb, _ root: Pt, _ l1: Double, _ l2: Double, _ bend: Double) -> (Pt, Pt) {
            if case .bones(let u1, let v1) = la, case .bones(let u2, let v2) = lb {
                let mid = root + dir(mix(u1, u2)) * l1
                return (mid, mid + dir(mix(v1, v2)) * l2)
            }
            func point(_ l: Limb) -> Pt {
                switch l {
                case .at(let p): p
                case .fromRoot(let o): root + o
                case .fromHip(let o): hip + o
                case .bones(let u, let v): root + dir(u) * l1 + dir(v) * l2
                }
            }
            return Self.reach(root, Pt.mix(point(la), point(lb), t), l1, l2, bend)
        }
        let (el, ha) = solve(a.arm, b.arm, shoulder, Self.upperArm, Self.forearm, elbow)
        let (kn, fo) = solve(a.leg, b.leg, hipJoint, Self.thigh, Self.shin, -knee)
        var s = Skeleton(hip: hip, neck: neck, head: head, root: shoulder, elbow: el, hand: ha, knee: kn, foot: fo)
        if let x = a.farArm, let y = b.farArm { s.far = solve(x, y, shoulder, Self.upperArm, Self.forearm, elbow) }
        if let x = a.farLeg, let y = b.farLeg { s.farLeg = solve(x, y, hipJoint, Self.thigh, Self.shin, -knee) }
        return s
    }

    /// Two-bone reach. Bones keep their length; an unreachable target is approached as far as they allow.
    static func reach(_ root: Pt, _ target: Pt, _ l1: Double, _ l2: Double, _ bend: Double) -> (Pt, Pt) {
        let v = target - root, d = min(max(v.length, abs(l1 - l2) + 0.5), l1 + l2 - 0.01)
        let u = v.length < 1e-6 ? Pt(0, 1) : v * (1 / v.length)
        let along = (l1 * l1 - l2 * l2 + d * d) / (2 * d), off = max(0, l1 * l1 - along * along).squareRoot()
        return (root + u * along + Pt(-u.y, u.x) * (off * bend), root + u * d)
    }

    private func draw(_ s: Skeleton, _ primary: Muscle, _ secondary: Set<Muscle>) -> [Shape2D] {
        var out: [Shape2D] = [.line(Pt(12, 183), Pt(188, 183), width: 2, .floor)]
        let front = view == .front
        func flip(_ p: Pt) -> Pt { Pt(2 * s.hip.x - p.x, p.y) }
        func tint(_ m: Muscle) -> Paint? { m == primary ? .primary : secondary.contains(m) ? .secondary : nil }
        /// A stripe along one side of a limb. Side +1 is the front of the body.
        func stripe(_ m: Muscle, _ a: Pt, _ b: Pt, _ from: Double, _ to: Double, _ side: Double, _ w: Double) {
            guard let paint = tint(m) else { return }
            let d = b - a, n = Pt(d.y, -d.x) * (1 / max(d.length, 1e-6)) * (front ? 0 : side)
            out.append(.line(Pt.mix(a, b, from) + n, Pt.mix(a, b, to) + n, width: w, paint))
        }
        func foot(_ knee: Pt, _ ankle: Pt, _ paint: Paint) {
            if front { out.append(.line(ankle, ankle + Pt(ankle.x < s.hip.x ? -4 : 4, 3), width: 8, paint)); return }
            let d = (ankle - knee) * (1 / max((ankle - knee).length, 1e-6))
            // Flat on the ground when near it, otherwise square to the shin.
            let toe = ankle.y > 160 ? Pt(12, min(3, 180 - ankle.y)) : Pt(d.y * 11, -d.x * 11)
            out.append(.line(ankle, ankle + toe, width: 7, paint))
        }
        func limbs(_ mirror: Bool) {
            let f = mirror ? flip : { $0 }
            let hip = f(s.hip + Pt(front ? 8 : 0, 0)), knee = f(s.knee), ankle = f(s.foot)
            out += [.line(hip, knee, width: 15, .body), .line(knee, ankle, width: 11, .body)]
            foot(knee, ankle, .body)
            stripe(.quads, hip, knee, 0.15, 0.85, 3.5, 7)
            stripe(.hamstrings, hip, knee, 0.2, 0.85, -3.5, 7)
            stripe(.adductors, hip + Pt(front ? (mirror ? 4 : -4) : 0, 0), knee, 0.1, 0.65, 0, 6)
            stripe(.abductors, hip + Pt(front ? (mirror ? -4 : 4) : 0, 0), knee, front ? 0.05 : -0.12, front ? 0.45 : 0.22, 0, 7)
            stripe(.calves, knee, ankle, 0.12, 0.6, -2.5, 6)
        }
        func arms(_ mirror: Bool) {
            let f = mirror ? flip : { $0 }
            let r = f(s.root), e = f(s.elbow), h = f(s.hand)
            out += [.line(r, e, width: 14, .edge), .line(e, h, width: 12, .edge), .line(r, e, width: 11, .body), .line(e, h, width: 9, .body)]
            stripe(.biceps, r, e, 0.3, 0.9, 2.5, 5.5)
            stripe(.triceps, r, e, 0.25, 0.9, -2.5, 5.5)
            stripe(.forearms, e, h, 0.1, 0.65, 0, 5)
            if let paint = [Muscle.frontDelts, .sideDelts, .rearDelts].compactMap(tint).first(where: { $0 == .primary })
                ?? [Muscle.frontDelts, .sideDelts, .rearDelts].compactMap(tint).first { out.append(.circle(r, 6.5, paint)) }
        }
        func joint(_ j: Joint) -> Pt { switch j { case .hand: s.hand; case .hip: s.hip; case .neck: s.neck; case .foot: s.foot } }

        for case .fixed(let a, let b, let w) in props { out.append(.line(a, b, width: w, .prop)) }
        for case .cable(let from) in props {
            out.append(.line(from, s.hand, width: 1.6, .cable))
            if front { out.append(.line(flip(from), flip(s.hand), width: 1.6, .cable)) }
        }
        if let (e, h) = s.far { out += [.line(s.root, e, width: 11, .far), .line(e, h, width: 9, .far)] }
        if let (k, a) = s.farLeg { out += [.line(s.hip, k, width: 15, .far), .line(k, a, width: 11, .far)]; foot(k, a, .far) }

        if front { limbs(true) }
        limbs(false)
        if front {
            let l = flip(s.root), r = s.root
            for i in 0...4 {
                let t = Double(i) / 4
                out.append(.line(Pt.mix(l, r, t), Pt.mix(s.hip + Pt(-9, 0), s.hip + Pt(9, 0), t), width: 13, .body))
            }
        } else {
            out.append(.line(s.neck, s.hip, width: 21, .body))
        }
        out.append(.line(s.neck, s.head, width: 9, .body))
        out.append(.circle(s.head, 11, .body))
        if front {
            for f in [flip, { $0 }] as [(Pt) -> Pt] {
                if let p = tint(.chest) { out.append(.line(f(s.neck + Pt(4, 16)), f(s.neck + Pt(13, 16)), width: 9, p)) }
                if let p = tint(.upperChest) { out.append(.line(f(s.neck + Pt(4, 8)), f(s.neck + Pt(13, 8)), width: 7, p)) }
                if let p = tint(.lats) { out.append(.line(f(s.neck + Pt(12, 20 * torsoScale)), f(s.neck + Pt(6, 38 * torsoScale)), width: 10, p)) }
                if let p = tint(.upperBack) { out.append(.line(f(s.neck + Pt(4, 10 * torsoScale)), f(s.neck + Pt(11, 12 * torsoScale)), width: 9, p)) }
                if let p = tint(.obliques) { out.append(.line(f(s.neck + Pt(11, 28)), f(s.neck + Pt(9, 44)), width: 5, p)) }
                if let p = tint(.traps) { out.append(.line(f(s.neck + Pt(1, -1)), f(s.root + Pt(-5, -4)), width: 6, p)) }
            }
            if let p = tint(.abs) { out.append(.line(s.neck + Pt(0, 28), s.hip + Pt(0, -4), width: 11, p)) }
        } else {
            stripe(.lats, s.neck, s.hip, 0.36, 0.64, -5.5, 9)
            stripe(.upperBack, s.neck, s.hip, 0.14, 0.34, -5.5, 9)
            stripe(.lowerBack, s.neck, s.hip, 0.68, 0.92, -5.5, 8)
            stripe(.traps, s.neck, s.hip, -0.05, 0.14, -4.5, 8)
            stripe(.chest, s.neck, s.hip, 0.22, 0.42, 5.5, 9)
            stripe(.upperChest, s.neck, s.hip, 0.06, 0.2, 5.5, 8)
            stripe(.abs, s.neck, s.hip, 0.54, 0.92, 5.5, 8)
            stripe(.obliques, s.neck, s.hip, 0.56, 0.88, 0.5, 6)
            stripe(.glutes, s.neck, s.hip, 1.0, 1.08, -5, 12)
        }

        for prop in props {
            switch prop {
            case .barbell(let j, let r):
                let c = joint(j)
                if front {
                    out += [.line(Pt(2 * s.hip.x - c.x - 34, c.y), Pt(c.x + 34, c.y), width: 3.5, .load)]
                    for x in [c.x + 28, 2 * s.hip.x - c.x - 28] { out.append(.line(Pt(x, c.y - r), Pt(x, c.y + r), width: 6, .load)) }
                } else {
                    out += [.circle(c, r, .load), .circle(c, 3, .prop)]
                }
            case .sled:
                let d = s.foot - s.hip, n = Pt(-d.y, d.x) * (1 / max(d.length, 1e-6)), c = s.foot + d * (6 / max(d.length, 1e-6))
                out.append(.line(c + n * 22, c - n * 22, width: 7, .load))
            case .wheel:
                out += [.circle(s.hand, 10, .load), .circle(s.hand, 3, .prop)]
            default: break
            }
        }
        if front { arms(true) }
        arms(false)
        for case .dumbbell(let j) in props {
            for c in front ? [joint(j), flip(joint(j))] : [joint(j)] {
                out += [.line(c + Pt(-8, 0), c + Pt(8, 0), width: 3.5, .load),
                        .line(c + Pt(-8, -4.5), c + Pt(-8, 4.5), width: 5, .load), .line(c + Pt(8, -4.5), c + Pt(8, 4.5), width: 5, .load)]
            }
        }
        return out
    }
}

public enum Demos {
    private static let ankle = Pt(96, 174)
    private static func pose(_ hx: Double, _ hy: Double, _ torso: Double, arm: Limb, leg: Limb = .at(ankle), farArm: Limb? = nil, farLeg: Limb? = nil, shrug: Double = 0) -> Pose {
        Pose(hip: Pt(hx, hy), torso: torso, arm: arm, leg: leg, farArm: farArm, farLeg: farLeg, shrug: shrug)
    }
    private static func at(_ x: Double, _ y: Double) -> Limb { .at(Pt(x, y)) }
    private static let bench: [Prop] = [.fixed(Pt(38, 139), Pt(112, 139), 7), .fixed(Pt(52, 142), Pt(52, 181), 4), .fixed(Pt(102, 142), Pt(102, 181), 4)]
    private static let incline: [Prop] = [.fixed(Pt(52, 98), Pt(98, 148), 7), .fixed(Pt(98, 150), Pt(122, 150), 7), .fixed(Pt(104, 152), Pt(104, 181), 4), .fixed(Pt(70, 122), Pt(62, 181), 4)]
    private static let seat: [Prop] = [.fixed(Pt(70, 142), Pt(104, 142), 7), .fixed(Pt(86, 145), Pt(86, 181), 4)]

    static let all: [String: Demo] = {
        var d: [String: Demo] = [:]
        let squatDown = at(97, 174)
        d["squat"] = Demo(poses: [pose(96, 94.5, 6, arm: .fromRoot(Pt(7, 8))), pose(70, 140, 38, arm: .fromRoot(Pt(7, 8)), leg: squatDown)],
                          props: [.barbell(.neck, radius: 17)], elbow: 1)
        d["front-squat"] = Demo(poses: [pose(96, 94.5, 2, arm: .fromRoot(Pt(13, 0))), pose(74, 142, 22, arm: .fromRoot(Pt(13, 0)), leg: squatDown)],
                                props: [.barbell(.hand, radius: 17)], elbow: 1)
        d["leg-press"] = Demo(poses: [pose(66, 150, -48, arm: .fromHip(Pt(6, -4)), leg: at(122, 96)), pose(66, 150, -48, arm: .fromHip(Pt(6, -4)), leg: at(94, 116))],
                              props: [.fixed(Pt(18, 114), Pt(62, 160), 8), .fixed(Pt(62, 160), Pt(84, 160), 8), .fixed(Pt(48, 162), Pt(48, 181), 4), .sled])
        d["leg-ext"] = Demo(poses: [pose(80, 128, -8, arm: .fromHip(Pt(4, 4)), leg: .bones(88, -8)), pose(80, 128, -8, arm: .fromHip(Pt(4, 4)), leg: .bones(88, 86))],
                            props: seat + [.fixed(Pt(56, 80), Pt(64, 138), 6)])
        d["seated-curl"] = Demo(poses: [pose(80, 128, -8, arm: .fromHip(Pt(4, 4)), leg: .bones(88, 82)), pose(80, 128, -8, arm: .fromHip(Pt(4, 4)), leg: .bones(88, -22))],
                                props: seat + [.fixed(Pt(56, 80), Pt(64, 138), 6)])
        d["leg-curl"] = Demo(poses: [pose(96, 122, 90, arm: .bones(20, 60), leg: .bones(-90, -90)), pose(96, 122, 90, arm: .bones(20, 60), leg: .bones(-90, -195))],
                             props: [.fixed(Pt(62, 136), Pt(158, 136), 7), .fixed(Pt(76, 139), Pt(76, 181), 4), .fixed(Pt(140, 139), Pt(140, 181), 4)])
        let split = [pose(92, 104, 6, arm: .bones(0, 6), leg: at(116, 174), farLeg: at(52, 140)), pose(92, 136, 14, arm: .bones(0, 6), leg: at(116, 174), farLeg: at(52, 140))]
        d["bulgarian"] = Demo(poses: split, props: [.dumbbell(.hand), .fixed(Pt(30, 150), Pt(62, 150), 7), .fixed(Pt(46, 153), Pt(46, 181), 4)])
        d["lunge"] = Demo(poses: [pose(90, 102, 2, arm: .bones(0, 6), leg: at(118, 174), farLeg: at(54, 168)), pose(90, 136, 6, arm: .bones(0, 6), leg: at(118, 174), farLeg: at(54, 172))],
                          props: [.dumbbell(.hand)])
        d["deadlift"] = Demo(poses: [pose(66, 128, 62, arm: at(104, 158)), pose(96, 94.5, 0, arm: at(102, 99))], props: [.barbell(.hand, radius: 20)])
        d["rdl"] = Demo(poses: [pose(96, 94.5, 0, arm: at(102, 99)), pose(72, 104, 76, arm: at(106, 142))], props: [.barbell(.hand, radius: 17)])
        d["hip-thrust"] = Demo(poses: [pose(97, 150, -58, arm: .fromHip(Pt(-4, -10)), leg: at(140, 174)), pose(104, 122, -92, arm: .fromHip(Pt(-4, -10)), leg: at(140, 174))],
                               props: [.fixed(Pt(30, 134), Pt(60, 134), 8), .fixed(Pt(44, 138), Pt(44, 181), 5), .barbell(.hip, radius: 17)])
        d["calf-raise"] = Demo(poses: [pose(96, 94.5, 0, arm: .fromRoot(Pt(10, 6))), pose(98, 84, 0, arm: .fromRoot(Pt(10, 6)), leg: at(99, 163))],
                               props: [.fixed(Pt(130, 30), Pt(130, 181), 5), .fixed(Pt(130, 46), Pt(100, 46), 6)])
        let flat = { (h: Pt) in pose(108, 124, -91, arm: .at(h), leg: at(142, 174)) }
        d["bench"] = Demo(poses: [flat(Pt(58, 72)), flat(Pt(66, 110))], props: bench + [.barbell(.hand, radius: 17)], elbow: 1)
        d["db-bench"] = Demo(poses: [flat(Pt(58, 72)), flat(Pt(62, 112))], props: bench + [.dumbbell(.hand)], elbow: 1)
        d["cgbp"] = d["bench"]
        let inc = { (h: Pt) in pose(104, 138, -47, arm: .at(h), leg: at(146, 174)) }
        d["incline-bench"] = Demo(poses: [inc(Pt(72, 50)), inc(Pt(82, 94))], props: incline + [.barbell(.hand, radius: 17)], elbow: 1)
        d["incline-db"] = Demo(poses: [inc(Pt(72, 50)), inc(Pt(80, 94))], props: incline + [.dumbbell(.hand)], elbow: 1)
        d["skullcrusher"] = Demo(poses: [pose(108, 124, -91, arm: .bones(184, 180), leg: at(142, 174)), pose(108, 124, -91, arm: .bones(190, 292), leg: at(142, 174))],
                                 props: bench + [.barbell(.hand, radius: 12)])
        let stand: Limb = .bones(5, 2)
        d["chest-fly"] = Demo(view: .front, poses: [pose(100, 95, 0, arm: .bones(82, 100), leg: stand), pose(100, 95, 0, arm: .bones(35, -80), leg: stand)],
                              props: [.cable(from: Pt(186, 40)), .fixed(Pt(188, 24), Pt(188, 181), 5), .fixed(Pt(12, 24), Pt(12, 181), 5)])
        d["dip"] = Demo(poses: [pose(94, 90, 6, arm: at(102, 92), leg: .bones(-8, -70)), pose(88, 112, 26, arm: at(102, 92), leg: .bones(-8, -70))],
                        props: [.fixed(Pt(84, 96), Pt(126, 96), 5), .fixed(Pt(120, 98), Pt(120, 181), 5)], elbow: 1)
        d["pushup"] = Demo(poses: [pose(106.5, 141, 68.6, arm: at(154, 175), leg: at(32, 170)), pose(111, 160, 83, arm: at(154, 175), leg: at(32, 170))], elbow: 1)
        d["ohp"] = Demo(view: .front, poses: [pose(100, 95, 0, arm: .bones(40, 175), leg: stand), pose(100, 95, 0, arm: .bones(155, 172), leg: stand)],
                        props: [.barbell(.hand, radius: 12)])
        d["db-shoulder"] = Demo(poses: [pose(88, 130, -4, arm: at(100, 66), leg: at(126, 174)), pose(88, 130, -4, arm: at(88, 26), leg: at(126, 174))],
                                props: seat + [.fixed(Pt(72, 74), Pt(76, 138), 6), .dumbbell(.hand)], elbow: 1)
        d["lat-raise"] = Demo(view: .front, poses: [pose(100, 95, 0, arm: .bones(8, 6), leg: stand), pose(100, 95, 0, arm: .bones(88, 80), leg: stand)], props: [.dumbbell(.hand)])
        d["rear-delt"] = Demo(view: .front, poses: [pose(100, 95, 0, arm: .bones(4, -4), leg: stand), pose(100, 95, 0, arm: .bones(94, 84), leg: stand)], props: [.dumbbell(.hand)], torsoScale: 0.42)
        d["face-pull"] = Demo(poses: [pose(88, 94.5, -4, arm: at(136, 44), leg: at(92, 174)), pose(86, 95, -6, arm: at(100, 30), leg: at(92, 174))],
                              props: [.cable(from: Pt(180, 40)), .fixed(Pt(182, 24), Pt(182, 181), 5)], elbow: 1)
        let bar: Prop = .fixed(Pt(30, -6), Pt(170, -6), 5)
        d["pullup"] = Demo(view: .front, poses: [pose(100, 94, 0, arm: at(140, -6), leg: .bones(4, -4)), pose(100, 62, 0, arm: at(140, -6), leg: .bones(4, -4))], props: [bar], elbow: 1)
        d["chinup"] = Demo(view: .front, poses: [pose(100, 96, 0, arm: at(122, -6), leg: .bones(4, -4)), pose(100, 62, 0, arm: at(122, -6), leg: .bones(4, -4))], props: [bar], elbow: 1)
        d["hanging-raise"] = Demo(poses: [pose(100, 99, 0, arm: at(100, -6), leg: .bones(2, -12)), pose(97, 98, -8, arm: at(100, -6), leg: .bones(92, 78))], props: [.fixed(Pt(76, -6), Pt(124, -6), 5)])
        d["lat-pulldown"] = Demo(poses: [pose(88, 130, -6, arm: at(96, 26), leg: at(124, 174)), pose(88, 130, -14, arm: at(92, 78), leg: at(124, 174))],
                                 props: seat + [.cable(from: Pt(100, 6)), .fixed(Pt(98, 118), Pt(126, 118), 7)], elbow: 1)
        d["barbell-row"] = Demo(poses: [pose(72, 104, 62, arm: at(114, 132)), pose(72, 104, 60, arm: at(98, 108))], props: [.barbell(.hand, radius: 17)], elbow: 1)
        d["tbar-row"] = Demo(poses: [pose(72, 104, 56, arm: at(114, 126)), pose(72, 104, 54, arm: at(98, 104))], props: [.barbell(.hand, radius: 15)], elbow: 1)
        d["db-row"] = Demo(poses: [pose(70, 104, 72, arm: at(116, 140), leg: at(76, 174), farArm: at(130, 134)), pose(70, 104, 70, arm: at(94, 108), leg: at(76, 174), farArm: at(130, 134))],
                           props: [.fixed(Pt(98, 142), Pt(166, 142), 7), .fixed(Pt(110, 145), Pt(110, 181), 4), .fixed(Pt(154, 145), Pt(154, 181), 4), .dumbbell(.hand)], elbow: 1)
        d["cable-row"] = Demo(poses: [pose(68, 140, 10, arm: at(126, 104), leg: at(138, 156)), pose(68, 140, -8, arm: at(82, 116), leg: at(138, 156))],
                              props: [.fixed(Pt(50, 152), Pt(96, 152), 7), .fixed(Pt(72, 155), Pt(72, 181), 4), .fixed(Pt(152, 132), Pt(146, 176), 6), .cable(from: Pt(182, 118)), .fixed(Pt(184, 60), Pt(184, 181), 5)], elbow: 1)
        d["row-erg"] = Demo(poses: [pose(104, 148, 22, arm: at(172, 108), leg: at(146, 158)), pose(72, 148, -4, arm: at(126, 112), leg: at(146, 158)), pose(68, 148, -22, arm: at(68, 118), leg: at(146, 158))],
                            props: [.fixed(Pt(30, 164), Pt(170, 164), 5), .fixed(Pt(158, 138), Pt(148, 172), 6), .cable(from: Pt(182, 124)), .fixed(Pt(184, 110), Pt(184, 181), 7)], elbow: 1, seconds: 2.4)
        d["shrug"] = Demo(view: .front, poses: [pose(100, 95, 0, arm: .bones(10, 2), leg: stand), pose(100, 95, 0, arm: .bones(10, 2), leg: stand, shrug: 9)], props: [.dumbbell(.hand)])
        let curl = [pose(96, 94.5, 0, arm: .bones(-2, 10)), pose(96, 94.5, -2, arm: .bones(6, 142))]
        d["curl"] = Demo(poses: curl, props: [.barbell(.hand, radius: 12)])
        d["db-curl"] = Demo(poses: curl, props: [.dumbbell(.hand)])
        d["hammer-curl"] = d["db-curl"]
        d["preacher"] = Demo(poses: [pose(76, 130, 14, arm: .bones(48, 56), leg: at(110, 174)), pose(76, 130, 14, arm: .bones(48, 160), leg: at(110, 174))],
                             props: [.fixed(Pt(60, 142), Pt(94, 142), 7), .fixed(Pt(76, 145), Pt(76, 181), 4), .fixed(Pt(98, 96), Pt(120, 116), 7), .fixed(Pt(112, 112), Pt(112, 181), 4), .barbell(.hand, radius: 11)])
        d["pushdown"] = Demo(poses: [pose(90, 94.5, 8, arm: .bones(0, 118), leg: at(92, 174)), pose(90, 94.5, 8, arm: .bones(-2, 8), leg: at(92, 174))],
                             props: [.cable(from: Pt(128, 12)), .fixed(Pt(128, 12), Pt(170, 12), 5), .fixed(Pt(170, 12), Pt(170, 181), 5)])
        d["oh-ext"] = Demo(poses: [pose(96, 94.5, 8, arm: .bones(168, 316), leg: at(98, 174)), pose(96, 94.5, 8, arm: .bones(166, 172), leg: at(98, 174))],
                           props: [.cable(from: Pt(30, 160)), .fixed(Pt(28, 24), Pt(28, 181), 5)])
        d["plank"] = Demo(poses: [pose(114.5, 156.5, 79, arm: .bones(0, 90), leg: at(36, 170)), pose(114.5, 154.5, 80, arm: .bones(0, 90), leg: at(36, 170))], seconds: 4)
        d["cable-crunch"] = Demo(poses: [pose(84, 140, 8, arm: .fromRoot(Pt(12, -10)), leg: .bones(8, -88)), pose(82, 141, 74, arm: .fromRoot(Pt(12, 6)), leg: .bones(10, -88))],
                                 props: [.cable(from: Pt(140, 12)), .fixed(Pt(140, 12), Pt(172, 12), 5), .fixed(Pt(172, 12), Pt(172, 181), 5)], elbow: 1)
        d["ab-wheel"] = Demo(poses: [pose(64, 138, 64, arm: at(110, 170), leg: .bones(-8, -90)), pose(86, 148, 84, arm: at(176, 170), leg: .bones(-48, -92))], props: [.wheel])
        d["run"] = Demo(poses: [pose(98, 94, 10, arm: .bones(-50, 40), leg: .bones(42, -18), farArm: .bones(40, 130), farLeg: .bones(-28, -70)),
                                pose(98, 97, 10, arm: .bones(0, 85), leg: .bones(4, 0), farArm: .bones(0, 85), farLeg: .bones(16, -88)),
                                pose(98, 94, 10, arm: .bones(40, 130), leg: .bones(-28, -70), farArm: .bones(-50, 40), farLeg: .bones(42, -18)),
                                pose(98, 97, 10, arm: .bones(0, 85), leg: .bones(16, -88), farArm: .bones(0, 85), farLeg: .bones(4, 0))], loops: true, seconds: 0.9)
        d["bike"] = Demo(poses: (0..<16).map { i in
            let a = Double(i) / 16 * 2 * .pi, r = 15.0
            return pose(78, 92, 42, arm: at(150, 84), leg: at(98 + r * cos(a), 152 + r * sin(a)), farLeg: at(98 - r * cos(a), 152 - r * sin(a)))
        }, props: [.fixed(Pt(64, 102), Pt(90, 102), 7), .fixed(Pt(78, 104), Pt(98, 152), 5), .fixed(Pt(98, 152), Pt(142, 118), 5), .fixed(Pt(142, 118), Pt(150, 86), 5), .fixed(Pt(98, 152), Pt(98, 181), 5), .fixed(Pt(66, 181), Pt(146, 181), 5), .fixed(Pt(142, 118), Pt(140, 181), 5)],
                         loops: true, seconds: 1.4)
        // More chest and shoulders
        d["decline-bench"] = Demo(poses: [pose(114, 112, -106, arm: at(64, 74), leg: at(150, 152)), pose(114, 112, -106, arm: at(72, 110), leg: at(150, 152))],
                                  props: [.fixed(Pt(38, 146), Pt(118, 126), 7), .fixed(Pt(54, 146), Pt(54, 181), 4), .fixed(Pt(108, 132), Pt(108, 181), 4), .fixed(Pt(134, 150), Pt(134, 181), 4), .fixed(Pt(130, 146), Pt(142, 146), 7), .barbell(.hand, radius: 17)], elbow: 1)
        let backrest: Prop = .fixed(Pt(56, 74), Pt(66, 138), 6)
        d["machine-press"] = Demo(poses: [pose(80, 130, -8, arm: at(92, 96), leg: at(120, 174)), pose(80, 130, -8, arm: at(125, 88), leg: at(120, 174))],
                                  props: seat + [backrest, .fixed(Pt(150, 40), Pt(150, 181), 5), .barbell(.hand, radius: 6)], elbow: 1)
        d["pec-deck"] = Demo(view: .front, poses: d["chest-fly"]!.poses, props: [.fixed(Pt(100, 20), Pt(100, 90), 12)])
        d["reverse-pec-deck"] = Demo(view: .front, poses: d["chest-fly"]!.poses.reversed())
        d["low-fly"] = Demo(view: .front, poses: [pose(100, 95, 0, arm: .bones(40, 34), leg: stand), pose(100, 95, 0, arm: .bones(108, 235), leg: stand)],
                            props: [.cable(from: Pt(186, 168)), .fixed(Pt(188, 24), Pt(188, 181), 5), .fixed(Pt(12, 24), Pt(12, 181), 5)])
        d["pullover"] = Demo(poses: [pose(108, 124, -91, arm: .bones(184, 180), leg: at(142, 174)), pose(108, 124, -91, arm: .bones(250, 262), leg: at(142, 174))], props: bench + [.dumbbell(.hand)])
        d["arnold"] = d["db-shoulder"]
        d["machine-shoulder"] = Demo(poses: d["db-shoulder"]!.poses, props: seat + [backrest, .barbell(.hand, radius: 6)], elbow: 1)
        d["front-raise"] = Demo(poses: [pose(96, 94.5, 0, arm: .bones(4, 8)), pose(96, 94.5, -2, arm: .bones(88, 90))], props: [.dumbbell(.hand)])
        d["cable-lat-raise"] = Demo(view: .front, poses: d["lat-raise"]!.poses, props: [.cable(from: Pt(112, 178))])
        d["upright-row"] = Demo(view: .front, poses: [pose(100, 95, 0, arm: .bones(6, -10), leg: stand), pose(100, 95, 0, arm: .bones(102, -52), leg: stand)], props: [.barbell(.hand, radius: 12)])

        // More back
        d["pendlay-row"] = Demo(poses: [pose(70, 108, 74, arm: at(118, 146)), pose(70, 108, 74, arm: at(100, 114))], props: [.barbell(.hand, radius: 17)], elbow: 1)
        d["chest-row"] = Demo(poses: [pose(66, 124, 52, arm: at(112, 144), leg: at(48, 174)), pose(66, 124, 52, arm: at(94, 114), leg: at(48, 174))],
                              props: [.fixed(Pt(76, 134), Pt(118, 102), 7), .fixed(Pt(100, 118), Pt(128, 181), 4), .dumbbell(.hand)], elbow: 1)
        d["straight-arm"] = Demo(poses: [pose(84, 95, 18, arm: .bones(116, 112), leg: at(90, 174)), pose(86, 95, 12, arm: .bones(16, 12), leg: at(90, 174))],
                                 props: [.cable(from: Pt(172, 12)), .fixed(Pt(174, 8), Pt(174, 181), 5)])
        d["machine-row"] = Demo(poses: [pose(76, 130, 4, arm: at(130, 94), leg: at(118, 174)), pose(76, 130, 0, arm: at(94, 100), leg: at(118, 174))],
                                props: seat + [.fixed(Pt(98, 86), Pt(98, 118), 7), .fixed(Pt(98, 118), Pt(98, 181), 4), .fixed(Pt(156, 50), Pt(156, 181), 5), .cable(from: Pt(154, 92)), .barbell(.hand, radius: 5)], elbow: 1)
        d["inverted-row"] = Demo(poses: [pose(97.7, 138.5, -66.5, arm: at(54, 64), leg: at(171, 170)), pose(110.4, 117.9, -49.3, arm: at(54, 64), leg: at(171, 170))],
                                 props: [.fixed(Pt(54, 64), Pt(54, 181), 5), .fixed(Pt(42, 64), Pt(66, 64), 5)], elbow: 1)
        d["back-ext"] = Demo(poses: [pose(112, 108, 138, arm: .fromRoot(Pt(-14, 6)), leg: at(56, 164)), pose(112, 108, 46, arm: .fromRoot(Pt(6, 18)), leg: at(56, 164))],
                             props: [.fixed(Pt(92, 140), Pt(116, 124), 9), .fixed(Pt(106, 134), Pt(116, 181), 5), .fixed(Pt(42, 158), Pt(60, 178), 6)], elbow: 1)
        d["rack-pull"] = Demo(poses: [pose(76, 108, 48, arm: at(106, 126)), pose(96, 94.5, 0, arm: at(102, 99))], props: [.fixed(Pt(92, 148), Pt(122, 148), 5), .fixed(Pt(120, 150), Pt(120, 181), 5), .barbell(.hand, radius: 18)])
        d["close-pulldown"] = d["lat-pulldown"]
        d["assisted-pullup"] = d["pullup"]
        d["barbell-shrug"] = Demo(view: .front, poses: d["shrug"]!.poses, props: [.barbell(.hand, radius: 14)])
        // Named steps with full types, because the short form is too slow for the compiler to type-check.
        func step(hipY: Double, near: (Double, Double), far: (Double, Double)) -> Pose {
            pose(98, hipY, 3, arm: .bones(0, 4), leg: .bones(near.0, near.1), farArm: .bones(0, 4), farLeg: .bones(far.0, far.1))
        }
        let stride: [Pose] = [
            step(hipY: 97, near: (24, 6), far: (-20, -36)), step(hipY: 95, near: (4, 0), far: (14, -34)),
            step(hipY: 97, near: (-20, -36), far: (24, 6)), step(hipY: 95, near: (14, -34), far: (4, 0)),
        ]
        d["farmers-walk"] = Demo(poses: stride, props: [.dumbbell(.hand)], loops: true, seconds: 1.5)
        d["walk"] = Demo(poses: stride.enumerated().map { i, p in
            var p = p
            let swing = [-24.0, 0, 24, 0][i]
            p.arm = .bones(swing, swing + 16); p.farArm = .bones(-swing, -swing + 16)
            return p
        }, loops: true, seconds: 1.3)

        // More arms
        d["incline-curl"] = Demo(poses: [pose(104, 138, -47, arm: .bones(-4, 4), leg: at(146, 174)), pose(104, 138, -47, arm: .bones(2, 138), leg: at(146, 174))], props: incline + [.dumbbell(.hand)])
        d["ez-curl"] = d["curl"]
        d["reverse-curl"] = d["curl"]
        d["cable-curl"] = Demo(poses: curl, props: [.cable(from: Pt(150, 176)), .fixed(Pt(154, 24), Pt(154, 181), 5)])
        d["concentration-curl"] = Demo(poses: [pose(74, 134, 42, arm: .bones(4, 8), leg: at(116, 174)), pose(74, 134, 42, arm: .bones(4, 132), leg: at(116, 174))],
                                       props: [.fixed(Pt(56, 146), Pt(92, 146), 7), .fixed(Pt(74, 149), Pt(74, 181), 4), .dumbbell(.hand)])
        d["db-oh-ext"] = Demo(poses: d["oh-ext"]!.poses, props: [.dumbbell(.hand)])
        d["kickback"] = Demo(poses: [pose(72, 104, 62, arm: .bones(-66, 6)), pose(72, 104, 62, arm: .bones(-66, -72))], props: [.dumbbell(.hand)])
        d["bench-dip"] = Demo(poses: [pose(86, 116, -8, arm: at(64, 116), leg: at(146, 166)), pose(90, 146, -8, arm: at(64, 116), leg: at(146, 166))],
                              props: [.fixed(Pt(34, 122), Pt(70, 122), 7), .fixed(Pt(44, 125), Pt(44, 181), 4), .fixed(Pt(62, 125), Pt(62, 181), 4)], elbow: 1)
        d["diamond-pushup"] = d["pushup"]

        // More core
        let floorLeg = at(140, 173)
        d["crunch"] = Demo(poses: [pose(102, 169, -90, arm: .fromRoot(Pt(6, -16)), leg: floorLeg), pose(102, 169, -58, arm: .fromRoot(Pt(4, -18)), leg: floorLeg)])
        d["lying-raise"] = Demo(poses: [pose(92, 169, -90, arm: .bones(90, 90), leg: .bones(92, 92)), pose(92, 169, -90, arm: .bones(90, 90), leg: .bones(168, 172))])
        d["russian-twist"] = Demo(poses: [pose(84, 164, -34, arm: at(96, 126), leg: at(148, 148)), pose(84, 164, -34, arm: at(94, 156), leg: at(148, 148))], props: [.dumbbell(.hand)], elbow: 1)
        d["bicycle-crunch"] = Demo(poses: [pose(92, 167, -58, arm: .fromRoot(Pt(4, -18)), leg: .bones(152, 62), farLeg: .bones(100, 98)),
                                           pose(92, 167, -58, arm: .fromRoot(Pt(4, -18)), leg: .bones(100, 98), farLeg: .bones(152, 62))], seconds: 2)
        d["mountain-climber"] = Demo(poses: [pose(106.5, 139, 68.6, arm: at(154, 175), leg: at(118, 166), farLeg: at(32, 170)),
                                             pose(106.5, 139, 68.6, arm: at(154, 175), leg: at(32, 170), farLeg: at(118, 166))], elbow: 1, seconds: 1.2)

        // More legs
        d["goblet-squat"] = Demo(poses: d["front-squat"]!.poses, props: [.dumbbell(.hand)], elbow: 1)
        d["hack-squat"] = Demo(poses: [pose(88, 100, -18, arm: .fromRoot(Pt(8, 4)), leg: at(112, 172)), pose(72, 140, -18, arm: .fromRoot(Pt(8, 4)), leg: at(112, 172))],
                               props: [.fixed(Pt(30, 20), Pt(74, 181), 5), .fixed(Pt(100, 181), Pt(134, 174), 6)], elbow: 1)
        d["step-up"] = Demo(poses: [pose(92, 99, 14, arm: .bones(0, 6), leg: at(122, 134), farLeg: at(84, 174)), pose(116, 57, 2, arm: .bones(0, 6), leg: at(122, 134), farLeg: at(112, 134))],
                            props: [.fixed(Pt(104, 145), Pt(152, 145), 7), .fixed(Pt(110, 148), Pt(110, 181), 5), .fixed(Pt(146, 148), Pt(146, 181), 5), .dumbbell(.hand)])
        d["sumo-deadlift"] = Demo(poses: [pose(74, 130, 54, arm: at(106, 152)), pose(96, 94.5, 0, arm: at(102, 99))], props: [.barbell(.hand, radius: 20)])
        d["good-morning"] = Demo(poses: [pose(96, 94.5, 2, arm: .fromRoot(Pt(7, 8))), pose(72, 104, 74, arm: .fromRoot(Pt(7, 8)))], props: [.barbell(.neck, radius: 17)], elbow: 1)
        d["single-leg-rdl"] = Demo(poses: [pose(96, 95, 0, arm: .bones(4, 6), farLeg: .bones(-2, -6)), pose(86, 98, 78, arm: .bones(-2, 2), farLeg: .bones(-80, -84))], props: [.dumbbell(.hand)])
        d["nordic-curl"] = Demo(poses: [pose(70, 137, 0, arm: .fromRoot(Pt(12, 22)), leg: .bones(0, -90)), pose(102.8, 154, 55, arm: .fromRoot(Pt(20, 20)), leg: .bones(-55, -90))],
                                props: [.fixed(Pt(28, 166), Pt(44, 166), 7), .fixed(Pt(26, 166), Pt(26, 181), 4)], elbow: 1)
        d["glute-bridge"] = Demo(poses: [pose(100, 169, -90, arm: .bones(90, 90), leg: at(138, 173)), pose(95, 141, -114, arm: .bones(86, 82), leg: at(138, 173))])
        d["pull-through"] = Demo(poses: [pose(72, 104, 70, arm: at(86, 126)), pose(96, 94.5, 0, arm: at(102, 98))], props: [.cable(from: Pt(20, 164)), .fixed(Pt(18, 24), Pt(18, 181), 5)])
        d["glute-kickback"] = Demo(poses: [pose(90, 95, 18, arm: at(140, 74), leg: .bones(14, -4), farLeg: at(92, 174)), pose(90, 95, 26, arm: at(140, 74), leg: .bones(-42, -44), farLeg: at(92, 174))],
                                   props: [.fixed(Pt(142, 60), Pt(142, 181), 5), .fixed(Pt(130, 74), Pt(142, 74), 5)], elbow: 1)
        let wide = pose(100, 98, 0, arm: .bones(26, -62), leg: .bones(58, 4)), narrow = pose(100, 98, 0, arm: .bones(26, -62), leg: .bones(12, 0))
        let hipSeat: [Prop] = [.fixed(Pt(76, 107), Pt(124, 107), 10), .fixed(Pt(100, 107), Pt(100, 181), 6), .fixed(Pt(100, 26), Pt(100, 98), 26)]
        d["hip-adduction"] = Demo(view: .front, poses: [wide, narrow], props: hipSeat)
        d["hip-abduction"] = Demo(view: .front, poses: [narrow, wide], props: hipSeat)
        d["seated-calf"] = Demo(poses: [pose(76, 130, 4, arm: at(108, 120), leg: at(114, 173)), pose(76, 130, 4, arm: at(108, 112), leg: at(115, 162))],
                                props: [.fixed(Pt(58, 142), Pt(92, 142), 7), .fixed(Pt(74, 145), Pt(74, 181), 4), .fixed(Pt(144, 110), Pt(144, 181), 5), .fixed(Pt(144, 110), Pt(110, 114), 6)], elbow: 1)
        return d
    }()

    /// Nil for exercises the user made up.
    public static func demo(for exerciseId: String) -> Demo? { all[exerciseId] }
}
