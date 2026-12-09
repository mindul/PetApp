import AppKit

enum Expression {
    case normal, happy, surprised, sleeping, eating
}

/// 왕감자를 그리는 뷰. 상태값만 받아서 그리고, 움직임 판단은 Pet이 한다.
final class PetView: NSView {
    weak var pet: Pet?

    var facing: CGFloat = 1          // 1 = 오른쪽, -1 = 왼쪽
    var walkPhase: CGFloat = 0
    var stepping = false
    var dangling = false
    var squash: CGFloat = 0          // +면 납작, -면 길쭉
    var blinking = false
    var expression: Expression = .normal
    var look: CGFloat = 0            // -1...1, 시선
    var gaze = CGPoint.zero          // 눈동자 방향 (길이 ≤ 1), 마우스 바라볼 때 사용
    var heightAboveGround: CGFloat = 0
    var time: CGFloat = 0
    var chew: CGFloat = 0            // 0...1, 먹을 때 입 벌어진 정도
    var hungry = false               // 배고프면 주먹밥 생각 풍선

    private static func rgb(_ hex: UInt32, _ a: CGFloat = 1) -> NSColor {
        NSColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
                green: CGFloat((hex >> 8) & 0xFF) / 255,
                blue: CGFloat(hex & 0xFF) / 255,
                alpha: a)
    }

    // 감자 색: 밝은 황토 → 갈색
    private let bodyLight = rgb(0xEBCB94)
    private let bodyDark = rgb(0xC39257)
    private let outline = rgb(0x8C6235)
    private let footColor = rgb(0xA8773F)
    private let spotColor = rgb(0x8C6235, 0.55)   // 감자 눈(움푹한 점)
    private let sproutColor = rgb(0x7DB24A)
    private let ink = rgb(0x3B2216)
    private let cheek = rgb(0xFF5E7A, 0.4)

    override var isOpaque: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        let cx = bounds.midX

        // 그림자 (땅에서 멀어질수록 옅어짐)
        let shadowAlpha = max(0, 0.22 * (1 - heightAboveGround / 40))
        if shadowAlpha > 0.01 {
            NSColor(white: 0, alpha: shadowAlpha).setFill()
            NSBezierPath(ovalIn: NSRect(x: cx - 21, y: 1, width: 42, height: 6)).fill()
        }

        let bob: CGFloat = stepping ? abs(sin(walkPhase)) * 2.5 : 0
        let w: CGFloat = 52 * (1 + squash * 0.2)
        let h: CGFloat = 42 * (1 - squash * 0.2)
        let base: CGFloat = 6 + bob + (dangling ? 6 : 0)

        drawFeet(cx: cx, base: base)
        drawBody(cx: cx, base: base, w: w, h: h)
        drawFace(cx: cx, base: base, w: w, h: h)
        if expression == .sleeping { drawZzz(cx: cx, top: base + h, w: w) }
        if hungry { drawHungryBubble(cx: cx, top: base + h) }
        drawHearts()
    }

    // MARK: - 하트

    private struct Heart {
        var x: CGFloat, y: CGFloat
        var delay: CGFloat              // 순서대로 하나씩 나오도록
        var age: CGFloat = 0
        var speed: CGFloat
        var size: CGFloat
        var swayPhase: CGFloat
    }

    private static let heartLife: CGFloat = 1.5
    private var hearts: [Heart] = []

    func spawnHearts() {
        let cx = bounds.midX
        for i in 0..<5 {
            hearts.append(Heart(x: cx + CGFloat.random(in: -16...16),
                                y: 46,
                                delay: CGFloat(i) * 0.09,
                                speed: CGFloat.random(in: 34...50),
                                size: CGFloat.random(in: 9...14),
                                swayPhase: CGFloat.random(in: 0...(2 * .pi))))
        }
    }

    func updateHearts(dt: CGFloat) {
        guard !hearts.isEmpty else { return }
        for i in hearts.indices {
            if hearts[i].delay > 0 { hearts[i].delay -= dt; continue }
            hearts[i].age += dt
            hearts[i].y += hearts[i].speed * dt
        }
        hearts.removeAll { $0.age >= Self.heartLife }
    }

    private func drawHearts() {
        let fill = Self.rgb(0xFF4D6D)
        let edge = Self.rgb(0xD62850)
        for h in hearts where h.delay <= 0 {
            let p = h.age / Self.heartLife
            let alpha = p < 0.6 ? 1 : 1 - (p - 0.6) / 0.4         // 끝에서 서서히 사라짐
            let pop = min(1, h.age / 0.15)                        // 처음에 톡 커짐
            let s = h.size * (0.4 + 0.6 * pop)
            let x = h.x + sin(h.age * 5 + h.swayPhase) * 4         // 살랑살랑
            let path = Self.heartPath(center: NSPoint(x: x, y: h.y), size: s)
            fill.withAlphaComponent(alpha).setFill()
            path.fill()
            edge.withAlphaComponent(alpha).setStroke()
            path.lineWidth = 1
            path.stroke()
            NSColor(white: 1, alpha: 0.6 * alpha).setFill()
            NSBezierPath(ovalIn: NSRect(x: x - s * 0.32, y: h.y + s * 0.08,
                                        width: s * 0.18, height: s * 0.14)).fill()
        }
    }

    private static func heartPath(center c: NSPoint, size s: CGFloat) -> NSBezierPath {
        let p = NSBezierPath()
        p.move(to: NSPoint(x: c.x, y: c.y - s * 0.45))
        p.curve(to: NSPoint(x: c.x - s * 0.5, y: c.y + s * 0.15),
                controlPoint1: NSPoint(x: c.x - s * 0.15, y: c.y - s * 0.2),
                controlPoint2: NSPoint(x: c.x - s * 0.5, y: c.y - s * 0.1))
        p.curve(to: NSPoint(x: c.x, y: c.y + s * 0.3),
                controlPoint1: NSPoint(x: c.x - s * 0.5, y: c.y + s * 0.5),
                controlPoint2: NSPoint(x: c.x - s * 0.05, y: c.y + s * 0.55))
        p.curve(to: NSPoint(x: c.x + s * 0.5, y: c.y + s * 0.15),
                controlPoint1: NSPoint(x: c.x + s * 0.05, y: c.y + s * 0.55),
                controlPoint2: NSPoint(x: c.x + s * 0.5, y: c.y + s * 0.5))
        p.curve(to: NSPoint(x: c.x, y: c.y - s * 0.45),
                controlPoint1: NSPoint(x: c.x + s * 0.5, y: c.y - s * 0.1),
                controlPoint2: NSPoint(x: c.x + s * 0.15, y: c.y - s * 0.2))
        p.close()
        return p
    }

    private func drawFeet(cx: CGFloat, base: CGFloat) {
        footColor.setFill()
        let fw: CGFloat = 13, fh: CGFloat = 8
        for side in [-1.0, 1.0] as [CGFloat] {
            var fx = cx + side * 10
            var fy: CGFloat = 2
            if stepping {
                let ph = walkPhase + (side > 0 ? .pi : 0)
                fy += max(0, sin(ph)) * 4
                fx += cos(ph) * 3 * facing
            } else if dangling {
                fy = base - 5 + sin(time * 14 + side * 1.5) * 2.5
            }
            NSBezierPath(ovalIn: NSRect(x: fx - fw / 2, y: fy, width: fw, height: fh)).fill()
        }
    }

    /// 울퉁불퉁한 감자 몸통. 타원 반지름을 몇 개의 사인파로 흔들어 매끈한 곡선으로 잇는다.
    private func drawBody(cx: CGFloat, base b: CGFloat, w: CGFloat, h: CGFloat) {
        let cy = b + h / 2
        let rx = w / 2 * 1.06, ry = h / 2
        let n = 18
        let pts: [NSPoint] = (0..<n).map { i in
            let a = CGFloat(i) / CGFloat(n) * 2 * .pi
            let r = 1 + 0.045 * sin(3 * a + 0.6) + 0.03 * sin(5 * a + 1.9)
            return NSPoint(x: cx + cos(a) * rx * r, y: cy + sin(a) * ry * r)
        }
        let p = NSBezierPath()
        p.move(to: pts[0])
        for i in 0..<n {   // Catmull-Rom → 베지어
            let p0 = pts[(i + n - 1) % n], p1 = pts[i]
            let p2 = pts[(i + 1) % n], p3 = pts[(i + 2) % n]
            p.curve(to: p2,
                    controlPoint1: NSPoint(x: p1.x + (p2.x - p0.x) / 6, y: p1.y + (p2.y - p0.y) / 6),
                    controlPoint2: NSPoint(x: p2.x - (p3.x - p1.x) / 6, y: p2.y - (p3.y - p1.y) / 6))
        }
        p.close()

        drawSprout(cx: cx, top: b + h - 1)

        NSGradient(starting: bodyDark, ending: bodyLight)?.draw(in: p, angle: 90)
        outline.setStroke()
        p.lineWidth = 1.5
        p.stroke()

        // 감자 눈: 얼굴을 피해 가장자리 쪽에 작은 점들 (바라보는 방향에 따라 좌우 반전)
        spotColor.setFill()
        for (fx, fy, r) in [(-0.33, 0.2, 1.6), (0.3, 0.16, 1.3), (0.34, 0.76, 1.5),
                            (-0.12, 0.88, 1.2), (-0.4, 0.62, 1.1)] as [(CGFloat, CGFloat, CGFloat)] {
            let sx = cx + fx * w * facing, sy = b + fy * h
            NSBezierPath(ovalIn: NSRect(x: sx - r, y: sy - r * 0.8, width: r * 2, height: r * 1.6)).fill()
        }

        // 윤기
        NSColor(white: 1, alpha: 0.35).setFill()
        NSBezierPath(ovalIn: NSRect(x: cx - w * 0.3, y: b + h * 0.66,
                                    width: w * 0.17, height: h * 0.12)).fill()
    }

    /// 머리 위 작은 새싹 (살랑살랑 흔들림)
    private func drawSprout(cx: CGFloat, top: CGFloat) {
        let sway = sin(time * 2.2) * 1.5
        let base = NSPoint(x: cx + 3 * facing, y: top)
        let tip = NSPoint(x: base.x + sway, y: top + 8)
        let stem = NSBezierPath()
        stem.move(to: base)
        stem.curve(to: tip, controlPoint1: NSPoint(x: base.x, y: top + 4),
                   controlPoint2: NSPoint(x: tip.x - 1, y: top + 6))
        sproutColor.setStroke()
        stem.lineWidth = 1.8
        stem.lineCapStyle = .round
        stem.stroke()
        sproutColor.setFill()
        for side in [-1.0, 1.0] as [CGFloat] {
            let leaf = NSBezierPath()
            leaf.move(to: tip)
            leaf.curve(to: NSPoint(x: tip.x + side * 7, y: tip.y + 3),
                       controlPoint1: NSPoint(x: tip.x + side * 2, y: tip.y + 4),
                       controlPoint2: NSPoint(x: tip.x + side * 5, y: tip.y + 5))
            leaf.curve(to: tip,
                       controlPoint1: NSPoint(x: tip.x + side * 5, y: tip.y),
                       controlPoint2: NSPoint(x: tip.x + side * 2, y: tip.y - 1))
            leaf.fill()
        }
    }

    private func drawFace(cx: CGFloat, base b: CGFloat, w: CGFloat, h: CGFloat) {
        let shift = facing * w * 0.07 + look * 3
        let eyeY = b + h * 0.5
        let spacing = w * 0.19
        let closed = blinking || expression == .sleeping

        // 볼
        cheek.setFill()
        for side in [-1.0, 1.0] as [CGFloat] {
            let x = cx + shift + side * (spacing + 6)
            NSBezierPath(ovalIn: NSRect(x: x - 5, y: eyeY - 8, width: 10, height: 5)).fill()
        }

        // 눈
        for side in [-1.0, 1.0] as [CGFloat] {
            let ex = cx + shift + side * spacing
            if expression == .happy || expression == .eating {
                let p = NSBezierPath()
                p.move(to: NSPoint(x: ex - 4, y: eyeY - 2))
                p.line(to: NSPoint(x: ex, y: eyeY + 3))
                p.line(to: NSPoint(x: ex + 4, y: eyeY - 2))
                strokeInk(p, width: 2.2)
            } else if closed {
                let p = NSBezierPath()
                p.move(to: NSPoint(x: ex - 4, y: eyeY + 1))
                p.curve(to: NSPoint(x: ex + 4, y: eyeY + 1),
                        controlPoint1: NSPoint(x: ex - 2, y: eyeY - 2),
                        controlPoint2: NSPoint(x: ex + 2, y: eyeY - 2))
                strokeInk(p, width: 2)
            } else if expression == .surprised {
                NSColor.white.setFill()
                let white = NSBezierPath(ovalIn: NSRect(x: ex - 5.5, y: eyeY - 5, width: 11, height: 12))
                white.fill()
                strokeInk(white, width: 1.2)
                ink.setFill()
                NSBezierPath(ovalIn: NSRect(x: ex - 2 + gaze.x * 3, y: eyeY - 1.5 + gaze.y * 3,
                                            width: 4, height: 4)).fill()
            } else {
                ink.setFill()
                let px = ex + gaze.x * 2, py = eyeY + gaze.y * 2.5
                NSBezierPath(ovalIn: NSRect(x: px - 3.5, y: py - 4.5, width: 7, height: 10)).fill()
                NSColor.white.setFill()
                NSBezierPath(ovalIn: NSRect(x: px - 1.5 + facing * 0.8, y: py + 1.5, width: 2.8, height: 2.8)).fill()
            }
        }

        // 입
        let mx = cx + shift
        let my = eyeY - 8
        switch expression {
        case .happy:
            let p = NSBezierPath()
            p.move(to: NSPoint(x: mx - 4, y: my + 1))
            p.curve(to: NSPoint(x: mx + 4, y: my + 1),
                    controlPoint1: NSPoint(x: mx - 3, y: my - 5),
                    controlPoint2: NSPoint(x: mx + 3, y: my - 5))
            p.close()
            Self.rgb(0xB8323A).setFill()
            p.fill()
            strokeInk(p, width: 1.2)
        case .surprised:
            ink.setFill()
            NSBezierPath(ovalIn: NSRect(x: mx - 2.5, y: my - 3, width: 5, height: 6)).fill()
        case .eating:
            let open = 1.5 + chew * 5
            let mouth = NSBezierPath(ovalIn: NSRect(x: mx + facing * 2 - 3.5, y: my - open / 2 - 1,
                                                    width: 7, height: open))
            Self.rgb(0xB8323A).setFill()
            mouth.fill()
            strokeInk(mouth, width: 1.2)
        case .sleeping:
            ink.setFill()
            NSBezierPath(ovalIn: NSRect(x: mx - 1.5, y: my - 1, width: 3, height: 3)).fill()
        case .normal:
            let p = NSBezierPath()
            p.move(to: NSPoint(x: mx - 3, y: my))
            p.curve(to: NSPoint(x: mx + 3, y: my),
                    controlPoint1: NSPoint(x: mx - 2, y: my - 2.5),
                    controlPoint2: NSPoint(x: mx + 2, y: my - 2.5))
            strokeInk(p, width: 1.4)
        }
    }

    /// 배고플 때 머리 위에 뜨는 주먹밥 생각 풍선 (천천히 숨 쉬듯 깜빡임)
    private func drawHungryBubble(cx: CGFloat, top: CGFloat) {
        let alpha = 0.75 + 0.25 * sin(time * 2.5)
        let bx = cx + 18, by = top + 30
        let fill = NSColor(white: 1, alpha: 0.95 * alpha)
        let edge = NSColor(white: 0.55, alpha: alpha)
        for (dx, dy, r) in [(6.0, 4.0, 2.0), (11.0, 11.0, 3.0)] as [(CGFloat, CGFloat, CGFloat)] {
            let dot = NSBezierPath(ovalIn: NSRect(x: cx + dx - r, y: top + dy - r, width: r * 2, height: r * 2))
            fill.setFill(); dot.fill()
            edge.setStroke(); dot.lineWidth = 1; dot.stroke()
        }
        let bubble = NSBezierPath(ovalIn: NSRect(x: bx - 15, y: by - 12, width: 30, height: 24))
        fill.setFill(); bubble.fill()
        edge.setStroke(); bubble.lineWidth = 1; bubble.stroke()
        Food.draw(.riceBall, base: NSPoint(x: bx, y: by - 7), scale: 0.6)
    }

    private func drawZzz(cx: CGFloat, top: CGFloat, w: CGFloat) {
        for i in 0..<2 {
            let ph = (time * 0.5 + CGFloat(i) * 0.5).truncatingRemainder(dividingBy: 1)
            let size = 8 + ph * 5
            let attrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: size, weight: .heavy),
                .foregroundColor: Self.rgb(0x8A4A22, 1 - ph),
            ]
            ("z" as NSString).draw(at: NSPoint(x: cx + w * 0.28 + ph * 6, y: top - 4 + ph * 14),
                                   withAttributes: attrs)
        }
    }

    private func strokeInk(_ p: NSBezierPath, width: CGFloat) {
        ink.setStroke()
        p.lineWidth = width
        p.lineCapStyle = .round
        p.lineJoinStyle = .round
        p.stroke()
    }

    // MARK: - 마우스: 클릭하면 폴짝, 끌면 들어 올리기, 우클릭은 메뉴

    private var grabOffset = NSPoint.zero
    private var downPoint = NSPoint.zero
    private var dragging = false
    private var pendingPoke: DispatchWorkItem?

    override func mouseDown(with event: NSEvent) {
        guard let window else { return }
        pendingPoke?.cancel()             // 두 번째 클릭이면 예약된 점프 취소
        pendingPoke = nil
        downPoint = NSEvent.mouseLocation
        grabOffset = NSPoint(x: downPoint.x - window.frame.minX, y: downPoint.y - window.frame.minY)
        dragging = false
    }

    override func mouseDragged(with event: NSEvent) {
        let m = NSEvent.mouseLocation
        if !dragging, hypot(m.x - downPoint.x, m.y - downPoint.y) > 3 {
            dragging = true
            pet?.beginHold()
        }
        if dragging {
            pet?.holdMoved(windowOrigin: NSPoint(x: m.x - grabOffset.x, y: m.y - grabOffset.y))
        }
    }

    override func mouseUp(with event: NSEvent) {
        if dragging {
            pet?.release()
        } else if event.clickCount >= 2 {
            pet?.showLove()
        } else {
            // 바로 뛰면 더블클릭의 두 번째 클릭이 왕감자를 놓치므로,
            // 먼저 움찔하고 더블클릭 판정 시간이 지난 뒤에 점프한다
            pet?.crouch()
            let item = DispatchWorkItem { [weak self] in
                MainActor.assumeIsolated { self?.pet?.poke() }
            }
            pendingPoke = item
            DispatchQueue.main.asyncAfter(deadline: .now() + NSEvent.doubleClickInterval, execute: item)
        }
        dragging = false
    }

    override func rightMouseDown(with event: NSEvent) {
        if let menu = pet?.contextMenu?() {
            NSMenu.popUpContextMenu(menu, with: event, for: self)
        }
    }
}
