import AppKit

/// 왕감자 머리 위에 떠서 왕감자를 따라다니는 말풍선.
/// 내용이 왕감자 창보다 크므로 별도의 투명 패널로 띄우고, 매 프레임 왕감자 창 위치에 맞춘다.
@MainActor
final class SpeechBubble: NSObject {
    static let tailHeight: CGFloat = 12
    static let padding: CGFloat = 14
    /// 왕감자 창 바닥에서 머리 꼭대기까지 (PetView: 바닥 6 + 몸 42 + 여유)
    private static let headOffset: CGFloat = 54

    private let panel: NSPanel
    private let background: BubbleBackground
    private weak var anchor: NSWindow?
    private var timer: Timer?
    var onClose: (() -> Void)?

    init(content: NSView, anchor: NSWindow) {
        self.anchor = anchor
        content.layoutSubtreeIfNeeded()
        let fit = content.fittingSize
        let p = Self.padding
        let size = NSSize(width: fit.width + p * 2, height: fit.height + p * 2 + Self.tailHeight)

        panel = NSPanel(contentRect: NSRect(origin: .zero, size: size),
                        styleMask: [.borderless, .nonactivatingPanel],
                        backing: .buffered, defer: false)
        background = BubbleBackground(frame: NSRect(origin: .zero, size: size))
        super.init()

        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = anchor.level
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        panel.hidesOnDeactivate = false
        panel.appearance = NSAppearance(named: .aqua)   // 크림색 풍선 위에서 글자가 잘 보이도록 항상 밝은 모양
        panel.contentView = background
        background.onClick = { [weak self] in self?.close() }

        content.frame = NSRect(x: p, y: p + Self.tailHeight, width: fit.width, height: fit.height)
        background.addSubview(content)
    }

    func show() {
        follow()
        panel.alphaValue = 0
        panel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.25
            panel.animator().alphaValue = 1
        }
        let timer = Timer(timeInterval: 1.0 / 60.0, target: self, selector: #selector(follow),
                          userInfo: nil, repeats: true)
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func close() {
        guard timer != nil else { return }
        timer?.invalidate()
        timer = nil
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.18
            panel.animator().alphaValue = 0
        }, completionHandler: { [panel] in
            MainActor.assumeIsolated { panel.orderOut(nil) }
        })
        onClose?()
    }

    /// 왕감자 머리 위로 위치를 맞추고, 화면 밖으로 나가면 풍선만 안쪽으로 밀어 꼬리는 계속 왕감자를 가리키게 한다.
    @objc private func follow() {
        guard let anchor else { close(); return }
        let pet = anchor.frame
        let size = panel.frame.size
        let vf = (anchor.screen ?? NSScreen.main ?? NSScreen.screens[0]).visibleFrame

        var x = pet.midX - size.width / 2
        x = min(max(x, vf.minX + 6), vf.maxX - size.width - 6).rounded()
        let y = min(pet.minY + Self.headOffset, vf.maxY - size.height).rounded()
        panel.setFrameOrigin(NSPoint(x: x, y: y))

        let tail = pet.midX - x
        if abs(tail - background.tailX) > 0.5 {
            background.tailX = tail
            background.needsDisplay = true
        }
    }
}

/// 둥근 사각형 + 아래쪽 꼬리 모양의 말풍선 배경. 빈 곳을 누르면 닫힌다.
private final class BubbleBackground: NSView {
    var tailX: CGFloat = 0
    var onClick: (() -> Void)?

    private static let fill = NSColor(srgbRed: 1.0, green: 0.98, blue: 0.94, alpha: 0.98)
    private static let edge = NSColor(srgbRed: 0.93, green: 0.62, blue: 0.35, alpha: 1)

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) { onClick?() }

    override func draw(_ dirtyRect: NSRect) {
        let th = SpeechBubble.tailHeight
        let body = NSRect(x: 1, y: th, width: bounds.width - 2, height: bounds.height - th - 1)
        let r: CGFloat = 14
        let tx = min(max(tailX, body.minX + r + 8), body.maxX - r - 8)

        // 풍선 몸통과 꼬리를 한 붓으로 그려 이음선이 없게 한다
        let path = NSBezierPath()
        path.move(to: NSPoint(x: tx + 8, y: body.minY))
        path.line(to: NSPoint(x: body.maxX - r, y: body.minY))
        path.appendArc(withCenter: NSPoint(x: body.maxX - r, y: body.minY + r), radius: r,
                       startAngle: 270, endAngle: 360)
        path.line(to: NSPoint(x: body.maxX, y: body.maxY - r))
        path.appendArc(withCenter: NSPoint(x: body.maxX - r, y: body.maxY - r), radius: r,
                       startAngle: 0, endAngle: 90)
        path.line(to: NSPoint(x: body.minX + r, y: body.maxY))
        path.appendArc(withCenter: NSPoint(x: body.minX + r, y: body.maxY - r), radius: r,
                       startAngle: 90, endAngle: 180)
        path.line(to: NSPoint(x: body.minX, y: body.minY + r))
        path.appendArc(withCenter: NSPoint(x: body.minX + r, y: body.minY + r), radius: r,
                       startAngle: 180, endAngle: 270)
        path.line(to: NSPoint(x: tx - 8, y: body.minY))
        path.curve(to: NSPoint(x: tx, y: 1),
                   controlPoint1: NSPoint(x: tx - 3, y: body.minY - 3),
                   controlPoint2: NSPoint(x: tx - 1, y: 5))
        path.curve(to: NSPoint(x: tx + 8, y: body.minY),
                   controlPoint1: NSPoint(x: tx + 1, y: 5),
                   controlPoint2: NSPoint(x: tx + 3, y: body.minY - 3))
        path.close()

        Self.fill.setFill()
        path.fill()
        Self.edge.setStroke()
        path.lineWidth = 1.5
        path.stroke()
    }
}
