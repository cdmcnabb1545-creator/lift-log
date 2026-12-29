// swift run preview <folder>: writes demos.svg and bodymap.svg
import Foundation
import LiftLogCore

let folder = CommandLine.arguments.dropFirst().first ?? "."
func color(_ p: Paint) -> String {
    switch p {
    case .body: "#aeb7c2"; case .far: "#6d7784"; case .primary: "#ff6b1a"; case .secondary: "#ffc08a"
    case .prop: "#465262"; case .load: "#e9edf2"; case .cable: "#7d8895"; case .floor: "#2b343f"; case .edge: "#12161b"
    }
}
func svg(_ s: Shape2D) -> String {
    switch s {
    case .line(let a, let b, let w, let p):
        "<line x1='\(a.x)' y1='\(a.y)' x2='\(b.x)' y2='\(b.y)' stroke='\(color(p))' stroke-width='\(w)' stroke-linecap='round'/>"
    case .circle(let c, let r, let p): "<circle cx='\(c.x)' cy='\(c.y)' r='\(r)' fill='\(color(p))'/>"
    }
}
let phases = [0.0, 0.25, 0.5], perRow = 4
var body = "", n = 0
for ex in Seeds.exercises {
    guard let demo = Demos.demo(for: ex.id) else { print("no demo: \(ex.id)"); continue }
    let ox = (n % perRow) * 630, oy = (n / perRow) * 240
    body += "<text x='\(ox + 10)' y='\(oy + 14)' fill='#fff' font-size='14'>\(ex.name)</text>"
    for (i, p) in phases.enumerated() {
        body += "<g transform='translate(\(ox + i * 205),\(oy + 38))'>" + demo.frame(phase: p, primary: ex.muscle, secondary: ex.secondary).map(svg).joined() + "</g>"
    }
    n += 1
}
let h = (n + perRow - 1) / perRow * 240
try "<svg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 2520 \(h)' width='2520' height='\(h)'><rect width='100%' height='100%' fill='#12161b'/>\(body)</svg>"
    .write(toFile: folder + "/demos.svg", atomically: true, encoding: .utf8)

func path(_ b: Blob) -> String {
    "M\(b.points[0].x) \(b.points[0].y)" + b.curves.map { "C\($0.x) \($0.y) \($1.x) \($1.y) \($2.x) \($2.y)" }.joined() + "Z"
}
let palette = ["#ff4d3d", "#ff8c2a", "#f5c542", "#34c77b"]
var map = ""
for (i, regions) in [BodyMap.front, BodyMap.back].enumerated() {
    map += "<g transform='translate(\(i * 210),0)'>" + BodyMap.outline.map { "<path d='\(path($0))' fill='#2b343f'/>" }.joined()
    map += regions.map { r in "<path d='\(path(r.blob))' fill='\(palette[Muscle.trainable.firstIndex(of: r.muscle)! % 4])' stroke='#161b22' stroke-width='1.2'/>" }.joined() + "</g>"
}
try "<svg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 420 430' width='840' height='860'><rect width='100%' height='100%' fill='#161b22'/>\(map)</svg>"
    .write(toFile: folder + "/bodymap.svg", atomically: true, encoding: .utf8)
