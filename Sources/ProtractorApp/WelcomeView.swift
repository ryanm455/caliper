import SwiftUI

struct WelcomeView: View {
    let model: AppViewModel

    var body: some View {
        HStack(spacing: 36) {
            VStack(alignment: .leading, spacing: 12) {
                draftingMark
                Text("Caliper")
                    .font(.system(size: 38, weight: .bold, design: .rounded))
                Text("Measure angles, distances and areas on images and PDFs.")
                    .font(.title3)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .lineSpacing(3)
            }
            .frame(width: 244, alignment: .leading)
            Divider().frame(height: 220)
            VStack(spacing: 8) {
                action("Open File…", "folder", "⌘O", primary: true, model.openImagePanel)
                action("Capture Region", "camera.viewfinder", "⌥⌘4", model.captureScreenRegion)
                action("Paste Image", "doc.on.clipboard", "⌘V", model.pasteImageFromClipboard)
                Divider().padding(.vertical, 6)
                action("Try Sample Blueprint", "square.stack.3d.up", "⇧⌘B", model.loadSampleBlueprint)
            }
            .frame(width: 260)
        }
        .padding(42)
        .background(Color(red: 0.135, green: 0.15, blue: 0.18), in: RoundedRectangle(cornerRadius: 24))
        .overlay(RoundedRectangle(cornerRadius: 24).stroke(.white.opacity(0.12)))
        .shadow(color: .black.opacity(0.28), radius: 24, y: 12)
        .overlay(alignment: .bottom) {
            Label("Drop an image, PDF or .caliper workspace anywhere", systemImage: "square.and.arrow.down")
                .foregroundStyle(.secondary)
                .offset(y: 44)
        }
    }

    private func action(_ title: String, _ symbol: String, _ keys: String,
                        primary: Bool = false, _ perform: @escaping () -> Void) -> some View {
        Button(action: perform) {
            HStack(spacing: 10) {
                Image(systemName: symbol).frame(width: 20)
                Text(title).fontWeight(.medium)
                Spacer()
                Text(keys).monospaced().opacity(0.78)
            }
            .padding(.horizontal, 14)
            .frame(height: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(LaunchButton(primary: primary))
    }

    private var draftingMark: some View {
        Canvas { context, _ in
            let origin = CGPoint(x: 9, y: 80)
            let end = CGPoint(x: 149, y: 80)
            let top = CGPoint(x: 79, y: 10)
            var arc = Path()
            arc.move(to: origin)
            arc.addArc(center: origin, radius: 52, startAngle: .degrees(-45), endAngle: .zero, clockwise: false)
            arc.closeSubpath()
            context.fill(arc, with: .color(.cyan.opacity(0.18)))
            context.stroke(arc, with: .color(.cyan), lineWidth: 1.5)
            var rays = Path()
            rays.move(to: top)
            rays.addLine(to: origin)
            rays.addLine(to: end)
            context.stroke(rays, with: .color(.cyan), lineWidth: 2)
            for p in [origin, top, end] {
                let node = Path(ellipseIn: CGRect(x: p.x - 4, y: p.y - 4, width: 8, height: 8))
                context.fill(node, with: .color(.black))
                context.stroke(node, with: .color(.cyan), lineWidth: 2)
            }
            context.draw(Text("45.0°").font(.system(.body, design: .monospaced).bold()).foregroundColor(.cyan),
                         at: CGPoint(x: 95, y: 46))
        }
        .frame(width: 160, height: 90)
        .accessibilityHidden(true)
    }
}

private struct LaunchButton: ButtonStyle {
    let primary: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(primary ? Color.black : .white)
            .background(primary ? Color.cyan : .white.opacity(0.085),
                        in: RoundedRectangle(cornerRadius: 10))
            .brightness(configuration.isPressed ? -0.12 : 0)
    }
}
