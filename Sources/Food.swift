import AppKit

/// 화면에 떨어진 음식 하나. 자기만의 작은 투명 창을 가진다.
@MainActor
final class Food {
    enum Kind: CaseIterable { case riceBall, strawberry, cookie }

    static let size: CGFloat = 32
    static let totalBites = 3

    let kind: Kind
    let window: NSPanel
    private let view: FoodView
    private let ground: CGFloat          // 떨어진 화면의 바닥(Dock 위) y
    private(set) var x: CGFloat
    private var y: CGFloat               // 바닥으로부터 높이
    private var vy: CGFloat = 0
    private(set) var landed = false

    var bites = 0 {
        didSet { view.bites = bites; view.needsDisplay = true }
    }

    /// 왕감자가 어느 쪽에서 먹는지 (-1 왼쪽, 1 오른쪽). 베어 문 자국이 그쪽에 생긴다.
    var eaterSide: CGFloat = 1 {
        didSet { view.eaterSide = eaterSide }
    }

    init(x: CGFloat, screen: NSScreen) {
        kind = Kind.allCases.randomElement()!
        self.x = x
        let vf = screen.visibleFrame
        ground = vf.minY
        y = vf.height - Self.size        // 화면 위쪽에서 떨어진다

        let rect = NSRect(x: 0, y: 0, width: Self.size, height: Self.size)
        window = NSPanel(contentRect: rect, styleMask: [.borderless, .nonactivatingPanel],
                         backing: .buffered, defer: false)
        view = FoodView(frame: rect)
        view.kind = kind
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.level = .statusBar
        window.ignoresMouseEvents = true
        window.collectionBehavior = [.canJoinAllSpaces, .stationary,
                                     .fullScreenAuxiliary, .ignoresCycle]
        window.hidesOnDeactivate = false
        window.contentView = view
        place()
    }

    func update(dt: CGFloat) {
        guard !landed else { return }
        vy -= 1500 * dt
        y += vy * dt
        if y <= 0 {
            y = 0
            if vy < -300 { vy = -vy * 0.3 }    // 톡 한 번 튀기
            else { vy = 0; landed = true }
        }
        place()
    }

    func remove() { window.orderOut(nil) }

    private func place() {
        window.setFrameOrigin(NSPoint(x: (x - Self.size / 2).rounded(),
                                      y: (ground + y).rounded()))
    }

    // MARK: - 그리기 (생각 풍선에서도 재사용)

    private static func rgb(_ hex: UInt32) -> NSColor {
        NSColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
                green: CGFloat((hex >> 8) & 0xFF) / 255,
                blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }

    /// 바닥 가운데가 `base`인 크기 약 24×24 음식을 그린다.
    static func draw(_ kind: Kind, base b: NSPoint, scale s: CGFloat = 1) {
        func pt(_ dx: CGFloat, _ dy: CGFloat) -> NSPoint { NSPoint(x: b.x + dx * s, y: b.y + dy * s) }

        switch kind {
        case .riceBall:
            let p = NSBezierPath()
            let top = pt(0, 22), left = pt(-12, 1), right = pt(12, 1)
            p.move(to: pt(0, 1))
            p.appendArc(from: right, to: top, radius: 5 * s)
            p.appendArc(from: top, to: left, radius: 6 * s)
            p.appendArc(from: left, to: right, radius: 5 * s)
            p.close()
            rgb(0xFFFDF6).setFill(); p.fill()
            rgb(0xCFC6B2).setStroke(); p.lineWidth = 1; p.stroke()
            let nori = NSBezierPath(roundedRect: NSRect(x: b.x - 5 * s, y: b.y + 1 * s,
                                                         width: 10 * s, height: 9 * s),
                                    xRadius: 1.5 * s, yRadius: 1.5 * s)
            rgb(0x26332A).setFill(); nori.fill()

        case .strawberry:
            let p = NSBezierPath()
            p.move(to: pt(0, 1))
            p.curve(to: pt(-10, 15), controlPoint1: pt(-6, 3), controlPoint2: pt(-11, 9))
            p.curve(to: pt(10, 15), controlPoint1: pt(-8, 21), controlPoint2: pt(8, 21))
            p.curve(to: pt(0, 1), controlPoint1: pt(11, 9), controlPoint2: pt(6, 3))
            p.close()
            rgb(0xFF4B4B).setFill(); p.fill()
            rgb(0xD12F3A).setStroke(); p.lineWidth = 1; p.stroke()
            rgb(0xFFE08A).setFill()
            for (dx, dy) in [(-5.0, 12.0), (0, 14), (5, 12), (-3, 7), (3, 7), (0, 4)] as [(CGFloat, CGFloat)] {
                NSBezierPath(ovalIn: NSRect(x: b.x + (dx - 0.9) * s, y: b.y + (dy - 1.2) * s,
                                            width: 1.8 * s, height: 2.4 * s)).fill()
            }
            rgb(0x3FAE4A).setFill()
            for dx in [-4.0, 0, 4] as [CGFloat] {
                NSBezierPath(ovalIn: NSRect(x: b.x + (dx - 3) * s, y: b.y + 16 * s,
                                            width: 6 * s, height: 4.5 * s)).fill()
            }

        case .cookie:
            let p = NSBezierPath(ovalIn: NSRect(x: b.x - 12 * s, y: b.y + 1 * s, width: 24 * s, height: 20 * s))
            rgb(0xDDA35E).setFill(); p.fill()
            rgb(0xB57A3A).setStroke(); p.lineWidth = 1; p.stroke()
            rgb(0x5A3420).setFill()
            for (dx, dy) in [(-5.0, 13.0), (4, 15), (-1, 8), (6, 7), (-7, 6)] as [(CGFloat, CGFloat)] {
                NSBezierPath(ovalIn: NSRect(x: b.x + (dx - 1.6) * s, y: b.y + (dy - 1.4) * s,
                                            width: 3.2 * s, height: 2.8 * s)).fill()
            }
        }
    }
}

final class FoodView: NSView {
    var kind: Food.Kind = .riceBall
    var bites = 0
    var eaterSide: CGFloat = 1

    override var isOpaque: Bool { false }

    override func draw(_ dirtyRect: NSRect) {
        let cx = bounds.midX
        NSColor(white: 0, alpha: 0.18).setFill()
        NSBezierPath(ovalIn: NSRect(x: cx - 11, y: 0.5, width: 22, height: 4)).fill()
        Food.draw(kind, base: NSPoint(x: cx, y: 2))

        // 베어 문 자국: 먹는 쪽 가장자리부터 점점 깊게 파낸다
        guard bites > 0, let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.saveGState()
        ctx.setBlendMode(.clear)
        for i in 0..<bites {
            let bx = cx + eaterSide * (12 - CGFloat(i) * 6)
            let by: CGFloat = 15 - CGFloat(i) * 2
            let r: CGFloat = 6 + CGFloat(i) * 1.5
            ctx.fillEllipse(in: CGRect(x: bx - r, y: by - r, width: r * 2, height: r * 2))
        }
        ctx.restoreGState()
    }
}
