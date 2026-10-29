import SwiftUI
import AppKit
import CameraShutterCore

// MARK: - Design tokens
enum CS {
    static let bg = Color(red: 0.957, green: 0.961, blue: 0.973)
    static let surface = Color.white
    static let surfaceHi = Color(red: 0.980, green: 0.982, blue: 0.988)
    static let inset = Color(red: 0.941, green: 0.947, blue: 0.965)
    static let track = Color.black.opacity(0.07)
    static let soft = Color.black.opacity(0.05)
    static let stroke = Color.black.opacity(0.08)
    static let text = Color(red: 0.11, green: 0.12, blue: 0.16)
    static let textDim = Color(red: 0.42, green: 0.44, blue: 0.51)
    static let accent = Color(red: 0.90, green: 0.26, blue: 0.17)
    static let good = Color(red: 0.12, green: 0.64, blue: 0.39)
    static let warn = Color(red: 0.91, green: 0.54, blue: 0.05)
    static let bad = Color(red: 0.85, green: 0.23, blue: 0.18)
    
    /// Logo colours as the brands use them on light backgrounds
    /// (hex values from Simple Icons data and the bundled Commons wordmarks).
    static func brand(_ b: CameraBrand) -> Color {
        switch b {
        case .canon: return Color(red: 0.749, green: 0.098, blue: 0.125)      // #BF1920
        case .nikon: return Color(red: 0.11, green: 0.11, blue: 0.10)         // black; the yellow #FFE100 has no contrast on white
        case .sony: return Color(red: 0.0, green: 0.0, blue: 0.0)             // black (brand colour is white)
        case .fujifilm: return Color(red: 0.984, green: 0.0, blue: 0.125)     // #FB0020
        case .pentax: return Color(red: 0.937, green: 0.071, blue: 0.039)     // #EF120A
        case .ricoh: return Color(red: 0.843, green: 0.024, blue: 0.231)      // #D7063B
        default: return Color(red: 0.23, green: 0.43, blue: 0.88)
        }
    }
    
    static func wear(_ p: Double) -> Color {
        p < 0.35 ? good : (p < 0.70 ? warn : bad)
    }
}

// MARK: - Custom vector icons (no SF Symbols)
enum CSIcon {
    case iris, camera, history, photo, download, search, close, copy, check
    case chevron, terminal, usb, trash, export, play, chart
}

/// Geometry comes from Lucide (see OSSIcons.swift); stroked with round caps.
struct CSIconShape: Shape {
    let icon: CSIcon
    func path(in rect: CGRect) -> Path { lucidePath(icon, in: rect) }
}

struct CSIconView: View {
    let icon: CSIcon
    var size: CGFloat = 14
    var color: Color = CS.textDim
    /// Stroke width on Lucide's 24-unit grid.
    var weight: CGFloat = 2
    
    var body: some View {
        CSIconShape(icon: icon)
            .stroke(color, style: StrokeStyle(lineWidth: weight * size / 24, lineCap: .round, lineJoin: .round))
            .frame(width: size, height: size)
    }
}

// MARK: - Brand marks
enum BrandLogo { case canon, nikon, sony, fujifilm, pentax, ricoh }

extension CameraBrand {
    var logo: BrandLogo? {
        switch self {
        case .canon: return .canon
        case .nikon: return .nikon
        case .sony: return .sony
        case .fujifilm: return .fujifilm
        case .pentax: return .pentax
        case .ricoh: return .ricoh
        default: return nil
        }
    }
}

struct BrandLogoShape: Shape {
    let logo: BrandLogo
    func path(in rect: CGRect) -> Path { brandLogoPath(logo, in: rect) }
}

/// Real brand wordmark from the bundled sources; a neutral camera glyph for unknown brands.
struct CSBrandMark: View {
    let brand: CameraBrand
    var height: CGFloat = 20
    
    var body: some View {
        if let logo = brand.logo {
            let box = height * 3
            if brand == .nikon {
                // Nikon's usual presentation: black wordmark on its yellow (#FFE100).
                ZStack {
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .fill(Color(red: 1.0, green: 0.882, blue: 0.0))
                        .frame(width: box * 1.0, height: height * 1.35)
                    BrandLogoShape(logo: logo)
                        .fill(Color.black)
                        .frame(width: box * 0.86, height: box * 0.86)
                }
                .frame(width: box * 1.0, height: height * 1.35)
                .frame(height: height)
            } else {
                BrandLogoShape(logo: logo)
                    .fill(CS.brand(brand))
                    .frame(width: box, height: box)
                    .frame(width: box, height: height)
            }
        } else {
            CSIconView(icon: .camera, size: height + 2, color: CS.textDim)
                .frame(width: height * 3, height: height, alignment: .leading)
        }
    }
}

// MARK: - Components
struct CSCard: ViewModifier {
    var padding: CGFloat = 16
    var radius: CGFloat = 14
    func body(content: Content) -> some View {
        content
            .padding(padding)
            .background(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .fill(LinearGradient(colors: [CS.surfaceHi, CS.surface], startPoint: .top, endPoint: .bottom))
                    .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).stroke(CS.stroke, lineWidth: 1))
                    .shadow(color: Color.black.opacity(0.05), radius: 8, x: 0, y: 2)
            )
    }
}

extension View {
    func csCard(padding: CGFloat = 16, radius: CGFloat = 14) -> some View {
        modifier(CSCard(padding: padding, radius: radius))
    }
}

struct CSButtonStyle: ButtonStyle {
    enum Kind { case primary, secondary, ghost, danger }
    var kind: Kind = .secondary
    var tint: Color = CS.accent
    @Environment(\.isEnabled) private var enabled
    
    func makeBody(configuration: Configuration) -> some View {
        let pressed = configuration.isPressed
        configuration.label
            .font(.system(size: 14, weight: .semibold))
            .foregroundColor(foreground)
            .padding(.horizontal, 13)
            .padding(.vertical, 7)
            .background(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(background.opacity(pressed ? 0.75 : 1))
                    .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).stroke(border, lineWidth: 1))
            )
            .opacity(enabled ? 1 : 0.4)
            .scaleEffect(pressed ? 0.98 : 1)
            .contentShape(Rectangle())
    }
    
    private var foreground: Color {
        switch kind {
        case .primary: return .white
        case .danger: return CS.bad
        default: return CS.text
        }
    }
    private var background: Color {
        switch kind {
        case .primary: return tint
        case .secondary: return CS.surfaceHi
        case .ghost: return .clear
        case .danger: return CS.bad.opacity(0.12)
        }
    }
    private var border: Color {
        switch kind {
        case .primary: return Color.black.opacity(0.08)
        case .danger: return CS.bad.opacity(0.3)
        case .ghost: return .clear
        default: return CS.stroke
        }
    }
}

struct CSIconButton: View {
    let icon: CSIcon
    var size: CGFloat = 13
    var color: Color = CS.textDim
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            CSIconView(icon: icon, size: size, color: color)
                .frame(width: 26, height: 26)
                .background(Circle().fill(CS.soft))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
    }
}

/// Plain coloured label (no capsule, no dot).
struct CSChip: View {
    let text: String
    var color: Color = CS.textDim
    var body: some View {
        Text(text)
            .font(.system(size: 13, weight: .bold))
            .foregroundColor(color)
    }
}

struct CSSearchField: View {
    let placeholder: String
    @Binding var text: String
    
    var body: some View {
        HStack(spacing: 8) {
            CSIconView(icon: .search, size: 13)
            ZStack(alignment: .leading) {
                if text.isEmpty {
                    Text(placeholder).font(.system(size: 14)).foregroundColor(CS.textDim.opacity(0.7))
                }
                TextField("", text: $text)
                    .textFieldStyle(.plain)
                    .font(.system(size: 14))
                    .foregroundColor(CS.text)
            }
            if !text.isEmpty {
                Button(action: { text = "" }) { CSIconView(icon: .close, size: 11).frame(width: 26, height: 26).contentShape(Rectangle()) }
                    .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(CS.surface)
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(CS.stroke, lineWidth: 1))
        )
    }
}

struct CSSegmented<T: Hashable>: View {
    let items: [(T, String)]
    @Binding var selection: T
    
    var body: some View {
        HStack(spacing: 2) {
            ForEach(items.indices, id: \.self) { i in
                let item = items[i]
                Button(action: { selection = item.0 }) {
                    Text(item.1)
                        .font(.system(size: 13, weight: selection == item.0 ? .bold : .medium))
                        .foregroundColor(selection == item.0 ? CS.text : CS.textDim)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .fill(selection == item.0 ? CS.surface : .clear)
                                .shadow(color: selection == item.0 ? Color.black.opacity(0.10) : .clear, radius: 3, y: 1)
                        )
                        .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(CS.track))
    }
}

struct CSRingGauge: View {
    let fraction: Double
    let color: Color
    var size: CGFloat = 96
    var line: CGFloat = 10
    
    var body: some View {
        ZStack {
            Circle().stroke(CS.track, lineWidth: line)
            Circle()
                .trim(from: 0, to: CGFloat(max(0.012, min(fraction, 1))))
                .stroke(
                    AngularGradient(colors: [color.opacity(0.55), color], center: .center, startAngle: .degrees(0), endAngle: .degrees(360 * max(fraction, 0.05))),
                    style: StrokeStyle(lineWidth: line, lineCap: .round)
                )
                .rotationEffect(.degrees(-90))
                
            VStack(spacing: 0) {
                Text("\(Int((fraction * 100).rounded()))%")
                    .font(.system(size: size * 0.21, weight: .bold, design: .rounded))
                    .foregroundColor(CS.text)
                Text("已耗損").font(.system(size: 11)).foregroundColor(CS.textDim)
            }
        }
        .frame(width: size, height: size)
    }
}

struct CSBar: View {
    let fraction: Double
    let color: Color
    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(CS.track)
                Capsule()
                    .fill(LinearGradient(colors: [color.opacity(0.6), color], startPoint: .leading, endPoint: .trailing))
                    .frame(width: max(6, geo.size.width * CGFloat(min(max(fraction, 0), 1))))
            }
        }
        .frame(height: 7)
    }
}

struct CSSparkline: View {
    let values: [Double]
    let color: Color
    
    var body: some View {
        GeometryReader { geo in
            let lo = values.min() ?? 0
            let hi = max(values.max() ?? 1, lo + 1)
            let pts: [CGPoint] = values.enumerated().map { i, v in
                let x = values.count > 1 ? geo.size.width * CGFloat(i) / CGFloat(values.count - 1) : geo.size.width / 2
                let y = geo.size.height - 6 - (geo.size.height - 12) * CGFloat((v - lo) / (hi - lo))
                return CGPoint(x: x, y: y)
            }
            ZStack {
                Path { p in
                    guard let first = pts.first else { return }
                    p.move(to: CGPoint(x: first.x, y: geo.size.height)); p.addLine(to: first)
                    pts.dropFirst().forEach { p.addLine(to: $0) }
                    if let last = pts.last { p.addLine(to: CGPoint(x: last.x, y: geo.size.height)) }
                }
                .fill(LinearGradient(colors: [color.opacity(0.28), color.opacity(0)], startPoint: .top, endPoint: .bottom))
                Path { p in
                    guard let first = pts.first else { return }
                    p.move(to: first); pts.dropFirst().forEach { p.addLine(to: $0) }
                }
                .stroke(color, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                ForEach(pts.indices, id: \.self) { i in
                    Circle().fill(color).frame(width: 6, height: 6).position(pts[i])
                }
            }
        }
    }
}

// MARK: - Window chrome
struct CSWindowConfigurator: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        let v = NSView()
        DispatchQueue.main.async {
            guard let w = v.window else { return }
            w.titlebarAppearsTransparent = true
            w.titleVisibility = .hidden
            w.isMovableByWindowBackground = true
            w.backgroundColor = NSColor(red: 0.957, green: 0.961, blue: 0.973, alpha: 1)
            w.appearance = NSAppearance(named: .aqua)
        }
        return v
    }
    func updateNSView(_ nsView: NSView, context: Context) {}
}
