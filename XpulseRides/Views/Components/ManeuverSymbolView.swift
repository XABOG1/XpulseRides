import SwiftUI

/// High-contrast vector maneuver icons modeled after the Hero Xpulse / RideGuide symbol glossary.
struct ManeuverSymbolView: View {
    let maneuver: ManeuverType
    var color: Color = .white
    var size: CGFloat = 28

    var body: some View {
        Group {
            switch maneuver {
            case .arrive:
                Image(systemName: "flag.checkered")
                    .font(.system(size: size * 0.85, weight: .bold))
                    .foregroundStyle(color)
            case .depart:
                Image(systemName: "location.north.circle.fill")
                    .font(.system(size: size * 0.85, weight: .bold))
                    .foregroundStyle(color)
            case .reroute:
                VStack(spacing: 1) {
                    Image(systemName: "arrow.triangle.2.circlepath")
                        .font(.system(size: size * 0.52, weight: .bold))
                    Text("Reroute")
                        .font(.system(size: max(7, size * 0.23), weight: .heavy))
                        .minimumScaleFactor(0.7)
                        .lineLimit(1)
                }
                .foregroundStyle(color)
            case .straight:
                straightArrow
            case .keepLeft:
                Image(systemName: "arrow.left")
                    .font(.system(size: size * 0.82, weight: .bold))
                    .foregroundStyle(color)
            case .keepRight:
                Image(systemName: "arrow.right")
                    .font(.system(size: size * 0.82, weight: .bold))
                    .foregroundStyle(color)
            case .left:
                turnArrow(mirrored: false)
            case .right:
                turnArrow(mirrored: true)
            case .sharpLeft:
                sharpTurnArrow(mirrored: false)
            case .sharpRight:
                sharpTurnArrow(mirrored: true)
            case .slightLeft:
                slightTurnArrow(mirrored: false)
            case .slightRight:
                slightTurnArrow(mirrored: true)
            case .uTurnLeft:
                uTurnArrow(mirrored: false)
            case .uTurnRight:
                uTurnArrow(mirrored: true)
            case .uTurn:
                uTurnArrow(mirrored: false)
            case .forkLeft:
                forkArrow(mirrored: false)
            case .forkRight:
                forkArrow(mirrored: true)
            case .rampLeft:
                rampArrow(mirrored: false)
            case .rampRight:
                rampArrow(mirrored: true)
            case .merge:
                mergeArrow
            case .roundaboutLeft:
                roundaboutArrow(mirrored: false)
            case .roundaboutRight, .roundabout:
                roundaboutArrow(mirrored: true)
            }
        }
        .frame(width: size, height: size)
        .accessibilityLabel(maneuver.displayName)
    }

    private var strokeStyle: StrokeStyle {
        StrokeStyle(lineWidth: max(2.2, size * 0.12), lineCap: .round, lineJoin: .round)
    }

    private var straightArrow: some View {
        Canvas { ctx, sz in
            let w = sz.width
            let h = sz.height
            var path = Path()
            path.move(to: CGPoint(x: w * 0.5, y: h * 0.88))
            path.addLine(to: CGPoint(x: w * 0.5, y: h * 0.2))
            ctx.stroke(path, with: .color(color), style: strokeStyle)

            var head = Path()
            head.move(to: CGPoint(x: w * 0.26, y: h * 0.42))
            head.addLine(to: CGPoint(x: w * 0.5, y: h * 0.14))
            head.addLine(to: CGPoint(x: w * 0.74, y: h * 0.42))
            ctx.fill(head, with: .color(color))
        }
    }

    private func turnArrow(mirrored: Bool) -> some View {
        Canvas { ctx, sz in
            let w = sz.width
            let h = sz.height
            var path = Path()
            path.move(to: CGPoint(x: w * 0.68, y: h * 0.88))
            path.addLine(to: CGPoint(x: w * 0.68, y: h * 0.42))
            path.addQuadCurve(to: CGPoint(x: w * 0.54, y: h * 0.28), control: CGPoint(x: w * 0.68, y: h * 0.28))
            path.addLine(to: CGPoint(x: w * 0.28, y: h * 0.28))
            ctx.stroke(path, with: .color(color), style: strokeStyle)

            var head = Path()
            head.move(to: CGPoint(x: w * 0.36, y: h * 0.1))
            head.addLine(to: CGPoint(x: w * 0.12, y: h * 0.28))
            head.addLine(to: CGPoint(x: w * 0.36, y: h * 0.46))
            ctx.fill(head, with: .color(color))
        }
        .scaleEffect(x: mirrored ? -1 : 1, y: 1)
    }

    private func slightTurnArrow(mirrored: Bool) -> some View {
        Canvas { ctx, sz in
            let w = sz.width
            let h = sz.height
            var path = Path()
            path.move(to: CGPoint(x: w * 0.64, y: h * 0.88))
            path.addLine(to: CGPoint(x: w * 0.64, y: h * 0.56))
            path.addQuadCurve(to: CGPoint(x: w * 0.52, y: h * 0.36), control: CGPoint(x: w * 0.64, y: h * 0.44))
            path.addLine(to: CGPoint(x: w * 0.32, y: h * 0.2))
            ctx.stroke(path, with: .color(color), style: strokeStyle)

            var head = Path()
            head.move(to: CGPoint(x: w * 0.44, y: h * 0.1))
            head.addLine(to: CGPoint(x: w * 0.18, y: h * 0.1))
            head.addLine(to: CGPoint(x: w * 0.25, y: h * 0.35))
            ctx.fill(head, with: .color(color))
        }
        .scaleEffect(x: mirrored ? -1 : 1, y: 1)
    }

    private func sharpTurnArrow(mirrored: Bool) -> some View {
        Canvas { ctx, sz in
            let w = sz.width
            let h = sz.height
            var path = Path()
            path.move(to: CGPoint(x: w * 0.62, y: h * 0.88))
            path.addLine(to: CGPoint(x: w * 0.62, y: h * 0.26))
            path.addQuadCurve(to: CGPoint(x: w * 0.48, y: h * 0.22), control: CGPoint(x: w * 0.6, y: h * 0.12))
            path.addLine(to: CGPoint(x: w * 0.3, y: h * 0.48))
            ctx.stroke(path, with: .color(color), style: strokeStyle)

            var head = Path()
            head.move(to: CGPoint(x: w * 0.18, y: h * 0.32))
            head.addLine(to: CGPoint(x: w * 0.2, y: h * 0.62))
            head.addLine(to: CGPoint(x: w * 0.45, y: h * 0.48))
            ctx.fill(head, with: .color(color))
        }
        .scaleEffect(x: mirrored ? -1 : 1, y: 1)
    }

    private func uTurnArrow(mirrored: Bool) -> some View {
        Canvas { ctx, sz in
            let w = sz.width
            let h = sz.height
            var path = Path()
            path.move(to: CGPoint(x: w * 0.72, y: h * 0.88))
            path.addLine(to: CGPoint(x: w * 0.72, y: h * 0.38))
            path.addArc(
                center: CGPoint(x: w * 0.5, y: h * 0.38),
                radius: w * 0.22,
                startAngle: .degrees(0),
                endAngle: .degrees(180),
                clockwise: true
            )
            path.addLine(to: CGPoint(x: w * 0.28, y: h * 0.64))
            ctx.stroke(path, with: .color(color), style: strokeStyle)

            var head = Path()
            head.move(to: CGPoint(x: w * 0.12, y: h * 0.6))
            head.addLine(to: CGPoint(x: w * 0.28, y: h * 0.86))
            head.addLine(to: CGPoint(x: w * 0.44, y: h * 0.6))
            ctx.fill(head, with: .color(color))
        }
        .scaleEffect(x: mirrored ? -1 : 1, y: 1)
    }

    private func forkArrow(mirrored: Bool) -> some View {
        Canvas { ctx, sz in
            let w = sz.width
            let h = sz.height
            let faint = StrokeStyle(lineWidth: max(1.8, size * 0.095), lineCap: .round, lineJoin: .round)

            // Secondary branch
            var secondary = Path()
            secondary.move(to: CGPoint(x: w * 0.5, y: h * 0.88))
            secondary.addLine(to: CGPoint(x: w * 0.5, y: h * 0.56))
            secondary.addQuadCurve(to: CGPoint(x: w * 0.74, y: h * 0.26), control: CGPoint(x: w * 0.52, y: h * 0.38))
            ctx.stroke(secondary, with: .color(color.opacity(0.45)), style: faint)

            // Active branch (left before mirroring)
            var active = Path()
            active.move(to: CGPoint(x: w * 0.5, y: h * 0.88))
            active.addLine(to: CGPoint(x: w * 0.5, y: h * 0.56))
            active.addQuadCurve(to: CGPoint(x: w * 0.28, y: h * 0.26), control: CGPoint(x: w * 0.48, y: h * 0.38))
            ctx.stroke(active, with: .color(color), style: strokeStyle)

            var head = Path()
            head.move(to: CGPoint(x: w * 0.14, y: h * 0.34))
            head.addLine(to: CGPoint(x: w * 0.2, y: h * 0.12))
            head.addLine(to: CGPoint(x: w * 0.42, y: h * 0.22))
            ctx.fill(head, with: .color(color))
        }
        .scaleEffect(x: mirrored ? -1 : 1, y: 1)
    }

    private func rampArrow(mirrored: Bool) -> some View {
        Canvas { ctx, sz in
            let w = sz.width
            let h = sz.height
            let faint = StrokeStyle(lineWidth: max(1.8, size * 0.095), lineCap: .round, lineJoin: .round)

            // Main straight highway (faded)
            var mainRoad = Path()
            mainRoad.move(to: CGPoint(x: w * 0.62, y: h * 0.88))
            mainRoad.addLine(to: CGPoint(x: w * 0.62, y: h * 0.14))
            ctx.stroke(mainRoad, with: .color(color.opacity(0.45)), style: faint)

            // Active ramp (left before mirroring)
            var ramp = Path()
            ramp.move(to: CGPoint(x: w * 0.62, y: h * 0.88))
            ramp.addLine(to: CGPoint(x: w * 0.62, y: h * 0.58))
            ramp.addLine(to: CGPoint(x: w * 0.3, y: h * 0.22))
            ctx.stroke(ramp, with: .color(color), style: strokeStyle)

            var head = Path()
            head.move(to: CGPoint(x: w * 0.16, y: h * 0.3))
            head.addLine(to: CGPoint(x: w * 0.2, y: h * 0.1))
            head.addLine(to: CGPoint(x: w * 0.42, y: h * 0.18))
            ctx.fill(head, with: .color(color))
        }
        .scaleEffect(x: mirrored ? -1 : 1, y: 1)
    }

    private var mergeArrow: some View {
        Canvas { ctx, sz in
            let w = sz.width
            let h = sz.height
            let faint = StrokeStyle(lineWidth: max(1.8, size * 0.095), lineCap: .round, lineJoin: .round)

            var left = Path()
            left.move(to: CGPoint(x: w * 0.26, y: h * 0.86))
            left.addQuadCurve(to: CGPoint(x: w * 0.5, y: h * 0.44), control: CGPoint(x: w * 0.3, y: h * 0.6))
            ctx.stroke(left, with: .color(color.opacity(0.5)), style: faint)

            var right = Path()
            right.move(to: CGPoint(x: w * 0.74, y: h * 0.86))
            right.addQuadCurve(to: CGPoint(x: w * 0.5, y: h * 0.44), control: CGPoint(x: w * 0.7, y: h * 0.6))
            right.addLine(to: CGPoint(x: w * 0.5, y: h * 0.2))
            ctx.stroke(right, with: .color(color), style: strokeStyle)

            var head = Path()
            head.move(to: CGPoint(x: w * 0.3, y: h * 0.34))
            head.addLine(to: CGPoint(x: w * 0.5, y: h * 0.12))
            head.addLine(to: CGPoint(x: w * 0.7, y: h * 0.34))
            ctx.fill(head, with: .color(color))
        }
    }

    private func roundaboutArrow(mirrored: Bool) -> some View {
        Canvas { ctx, sz in
            let w = sz.width
            let h = sz.height
            let center = CGPoint(x: w * 0.5, y: h * 0.44)
            let radius = w * 0.24

            // Stem
            var stem = Path()
            stem.move(to: CGPoint(x: w * 0.5, y: h * 0.9))
            stem.addLine(to: CGPoint(x: w * 0.5, y: h * 0.68))
            ctx.stroke(stem, with: .color(color), style: strokeStyle)

            // Ring
            let ringRect = CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)
            ctx.stroke(Path(ellipseIn: ringRect), with: .color(color), style: strokeStyle)

            // Directional arrowhead on upper-right side of ring (mirrored for left)
            var head = Path()
            head.move(to: CGPoint(x: w * 0.64, y: h * 0.12))
            head.addLine(to: CGPoint(x: w * 0.84, y: h * 0.26))
            head.addLine(to: CGPoint(x: w * 0.64, y: h * 0.36))
            ctx.fill(head, with: .color(color))
        }
        .scaleEffect(x: mirrored ? -1 : 1, y: 1)
    }
}
