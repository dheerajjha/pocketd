import PocketdKit
import SwiftUI

extension BrainDesign {
    var light: Color { Color(hue: hue, saturation: motif == .orbit ? 0.25 : 0.72, brightness: 1) }
    var tint: Color { Color(hue: hue, saturation: 0.45, brightness: 1) }
    var shadow: Color { Color(hue: (hue + (hue < 0.2 ? 0.94 : 0.06)).truncatingRemainder(dividingBy: 1),
                              saturation: 0.95, brightness: 0.77) }
}

/// Miniatures cut from coloured glass, drawn at the final display scale. The
/// outline, internal negative space and highlights survive at sidebar size.
struct BrainPortrait: View {
    let id: String
    var size: CGFloat = 48
    var progress: Double?
    @Environment(\.accessibilityReduceMotion) private var reduced

    private var art: BrainDesign { BrainDesign(id) }

    var body: some View {
        ZStack {
            Circle().fill(RadialGradient(colors: [art.light.opacity(0.48), art.shadow.opacity(0.24), .obsidian],
                                         center: UnitPoint(x: 0.32, y: 0.04), startRadius: 0, endRadius: size * 0.9))
                .background(Color.obsidian, in: Circle())
            Canvas { context, frame in
                var ctx = context
                ctx.scaleBy(x: frame.width / 100, y: frame.height / 100)
                art.paint(in: ctx)
            }.clipShape(Circle())
            Circle().strokeBorder(LinearGradient(colors: [art.tint.opacity(0.9), .white.opacity(0.12), art.light.opacity(0.35)],
                                                  startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: max(0.8, size / 110))
            if let progress {
                Circle().stroke(Color.current.opacity(0.2), lineWidth: 3).padding(-5)
                Circle().trim(from: 0, to: min(1, max(0, progress)))
                    .stroke(AngularGradient(colors: [.current, art.light, .white, .current], center: .center),
                            style: StrokeStyle(lineWidth: size > 70 ? 4 : 3, lineCap: .round))
                    .rotationEffect(.degrees(-90)).padding(-5)
                    .animation(reduced ? nil : .spring(duration: 0.4), value: progress)
                if progress > 0, size > 70 {
                    Circle().fill(.white).frame(width: 7, height: 7).shadow(color: .current, radius: 4)
                        .offset(y: -size / 2 - 5).rotationEffect(.degrees(360 * min(1, progress)))
                        .animation(reduced ? nil : .spring(duration: 0.4), value: progress)
                }
            }
        }
        .frame(width: size, height: size).environment(\.layoutDirection, .leftToRight).accessibilityHidden(true)
    }
}

private extension BrainDesign {
    func paint(in ctx: GraphicsContext) {
        typealias Point = (CGFloat, CGFloat)
        let ink: Color = .obsidian
        func face(_ points: [Point], _ a: Color, _ b: Color) {
            var shape = Path()
            for (i, p) in points.enumerated() {
                let pt = CGPoint(x: p.0, y: p.1)
                if i == 0 { shape.move(to: pt) } else { shape.addLine(to: pt) }
            }
            shape.closeSubpath()
            let box = shape.boundingRect
            ctx.fill(shape, with: .linearGradient(Gradient(colors: [a, b]), startPoint: box.origin,
                                                  endPoint: CGPoint(x: box.maxX, y: box.maxY)))
            ctx.stroke(shape, with: .color(.white.opacity(0.18)), lineWidth: 0.48)
        }
        func disc(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat, _ a: Color, _ b: Color) {
            let shape = Path(ellipseIn: CGRect(x: x-r, y: y-r, width: r*2, height: r*2))
            ctx.fill(shape, with: .radialGradient(Gradient(colors: [a, b]), center: .init(x: x-r*0.32, y: y-r*0.5),
                                                  startRadius: 0, endRadius: r*1.4))
        }
        func star(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat) {
            let a = r * 0.23
            face([(x,y-r),(x+a,y-a),(x+r,y),(x+a,y+a),(x,y+r),(x-a,y+a),(x-r,y),(x-a,y-a)], .white, tint)
        }
        func polar(_ radius: CGFloat, _ phase: CGFloat) -> Point {
            (50 + radius * cos(phase * .pi * 2), 50 + radius * sin(phase * .pi * 2))
        }
        switch motif {
        case .sail:
            // A paper dart, with the reverse side of the fold just visible.
            face([(12,47),(82,19),(36,56)], .white, light)
            face([(36,56),(82,19),(46,62),(39,78)], shadow, light)
            face([(39,78),(46,59),(56,64)], light, tint)
            face([(44,57),(82,19),(67,78)], .white, light)
            face([(44,57),(67,78),(60,64)], light, shadow)
        case .comet:
            face([(20,61),(39,34),(46,34),(27,61)], tint, shadow)
            face([(26,72),(38,53),(43,53),(32,72)], light, shadow)
            face([(56,18),(79,18),(58,44),(76,44),(35,86),(48,55),(33,55)], .white, light)
            face([(58,44),(76,44),(35,86)], tint, shadow)
            face([(33,55),(58,44),(48,55)], light, shadow)
        case .lens:
            for i in 0..<7 {
                let f = CGFloat(i) / 7
                face([polar(36,f),polar(36,f+0.133),polar(14,f+0.313),polar(14,f+0.18)], i < 4 ? light : .white, shadow)
            }
            disc(50,50,12,.white,light)
            disc(53,52,7,shadow,ink)
            disc(57,45,3,.white,tint)
        case .crystal:
            let crown: Point = (50,15), left: Point = (13,43), right: Point = (87,43), foot: Point = (50,85)
            face([left,(32,21),crown,(35,43)], tint, shadow)
            face([crown,(67,21),right,(65,43)], .white, shadow)
            face([crown,(65,43),(35,43)], .white, light)
            face([left,(35,43),foot], light, shadow)
            face([(65,43),right,foot], tint, shadow)
            face([(35,43),(50,55),foot], .white, light)
            face([(50,55),(65,43),foot], light, shadow)
            face([(35,43),(65,43),(50,55)], .white, tint)
            star(73,29,11)
        case .pages, .cube:
            for i in (0..<3).reversed() {
                let y: CGFloat = 33 + CGFloat(i) * 15
                let fill = i == 0 ? tint : i == 1 ? light : shadow
                if motif == .cube {
                    face([(19,y),(50,y+17),(50,y+29),(19,y+12)], light, shadow)
                    face([(50,y+17),(81,y),(81,y+12),(50,y+29)], shadow, ink)
                }
                face([(16,y),(50,y-17),(84,y),(50,y+17)], i == 0 ? .white : tint, fill)
                face([(16,y),(50,y+17),(84,y),(50,y+21)], light, shadow)
            }
            if motif == .pages { star(77,29,12) }
        case .feather:
            face([(23,73),(27,48),(49,22),(76,16),(73,39),(59,41),(70,45),(51,64)], .white, light)
            face([(23,73),(76,16),(73,39),(59,41),(70,45),(51,64)], light, shadow)
            face([(18,81),(55,40),(24,81)], .white, tint)
            face([(48,70),(63,67),(79,70),(79,74),(46,74)], tint, shadow)
        case .peaks:
            disc(65,36,17,.white,.orange)
            face([(8,66),(38,29),(73,72),(22,77)], tint, shadow)
            face([(38,29),(53,46),(34,42),(23,49)], .white, light)
            face([(38,77),(67,47),(90,71),(60,82)], .white, light)
            face([(67,47),(68,75),(90,71)], light, shadow)
        case .orbit:
            for i in 0..<3 {
                var layer = ctx
                layer.translateBy(x: 50, y: 50)
                layer.rotate(by: .degrees(20 + 60 * Double(i)))
                let ring = Path(ellipseIn: CGRect(x: -36, y: -15, width: 72, height: 30))
                layer.stroke(ring, with: .linearGradient(Gradient(colors: [.white, .current, .indigo]),
                                                         startPoint: .init(x: -20,y: -12), endPoint: .init(x: 30,y: 20)), lineWidth: 4.6)
            }
            star(50,50,12)
        case .cloud:
            disc(32,55,18,.white,shadow)
            disc(48,43,23,tint,shadow)
            disc(69,54,16,.white,shadow)
            face([(30,52),(70,52),(70,73),(30,73)], tint, shadow)
            star(50,47,17)
        case .prism:
            let blades = Int(4 + (seed / 97) % 6)
            let centre = CGFloat(6 + seed % 15)
            let twist = CGFloat((seed / 3) % 99) / 620
            for i in 0..<blades {
                let t = CGFloat(i) / CGFloat(blades)
                let b = t + 0.84 / CGFloat(blades)
                face([polar(centre,t),polar(36,t+twist),polar(33,b+twist),polar(centre,b)], i.isMultiple(of: 2) ? .white : light, shadow)
            }
            disc(50,50,centre*0.48,.white,light)
        }
    }
}

extension ModelRecord {
    var specialty: String {
        switch id {
        case "smollm2-360m": mac("Small and quick. Best for short replies.")
        case "smolvlm-500m": mac("A quick look at a photo.")
        case "gemma-3-4b-vision": mac("Takes a closer look at photos.")
        case "gemma-4-e2b": mac("Patient with long questions and plans.")
        case "llama-3.2-1b": mac("Keeps summaries short and simple.")
        case "llama-3.2-3b": mac("Turns rough notes into messages.")
        case "qwen3-1.7b": mac("An everyday helper for writing and planning.")
        case "qwen3-4b": mac("Thinks through code and complex plans.")
        default: dayAccess().label
        }
    }
}
