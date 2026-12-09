import AppKit
import QuartzCore

/// 왕감자의 두뇌: 걷기·쉬기·잠자기·점프·들려 있기 상태와 물리를 관리한다.
@MainActor
final class Pet: NSObject {
    enum Activity { case walking, idle, sleeping, airborne, held, eating }

    static let width: CGFloat = 80
    static let height: CGFloat = 130   // 위쪽 여백은 하트가 떠오르는 공간

    let window: NSPanel
    let view: PetView
    var contextMenu: (() -> NSMenu)?

    var paused = false {
        didSet { if paused && activity == .walking { enterIdle() } }
    }

    private var activity: Activity = .airborne
    private var x: CGFloat = 0          // 화면 좌표계에서 몸 중심 x
    private var y: CGFloat = 0          // 현재 화면 바닥(Dock 위)으로부터 높이
    private var vx: CGFloat = 0
    private var vy: CGFloat = 0
    private var facing: CGFloat = 1
    private var walkSpeed: CGFloat = 45
    private var walkPhase: CGFloat = 0
    private var stateTimeLeft: Double = 0

    private var t: Double = 0
    private var lastTick = CACurrentMediaTime()
    private var timer: Timer?

    private var nextBlink: Double = 2
    private var blinkLeft: Double = 0
    private var happyLeft: Double = 0
    private var look: CGFloat = 0
    private var lookTarget: CGFloat = 0
    private var nextLook: Double = 1

    // 마우스 바라보기
    private static let gazeRadius: CGFloat = 240
    private var mouseNear = false
    private var gaze = CGPoint.zero
    private var gazeTarget = CGPoint.zero
    private var hovering = false        // 마우스가 몸 위에 올라와 있으면 가만히 있는다

    // 착지할 때 출렁이는 효과
    private var wobbleAmp: CGFloat = 0
    private var wobbleStart: Double = 0

    // 밥
    private static let lastFedKey = "lastFedAt"
    private static let hungryAfter: TimeInterval = 3 * 60 * 60   // 3시간 굶으면 배고파함
    private static let eatDuration: Double = 2.6
    private var foods: [Food] = []
    private var foodTarget: Food?        // 먹으러 가는 중인 음식
    private var eatingFood: Food?
    private var eatElapsed: Double = 0

    private var lastFed: Date {
        get { UserDefaults.standard.object(forKey: Self.lastFedKey) as? Date ?? Date() }
        set { UserDefaults.standard.set(newValue, forKey: Self.lastFedKey) }
    }

    var isHungry: Bool { Date().timeIntervalSince(lastFed) > Self.hungryAfter }

    // 던지기 속도 계산용
    private var lastHoldPoint = NSPoint.zero
    private var lastHoldTime: Double = 0

    override init() {
        let rect = NSRect(x: 0, y: 0, width: Self.width, height: Self.height)
        window = NSPanel(contentRect: rect,
                         styleMask: [.borderless, .nonactivatingPanel],
                         backing: .buffered, defer: false)
        view = PetView(frame: rect)
        super.init()

        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.level = .statusBar                      // 일반 창들보다 위
        window.collectionBehavior = [.canJoinAllSpaces, .stationary,
                                     .fullScreenAuxiliary, .ignoresCycle]
        window.hidesOnDeactivate = false
        window.isMovable = false
        window.contentView = view
        view.pet = self

        // 처음 실행이면 방금 먹은 것으로 시작
        if UserDefaults.standard.object(forKey: Self.lastFedKey) == nil { lastFed = Date() }
    }

    func start() {
        dropIn()
        window.orderFrontRegardless()
        let timer = Timer(timeInterval: 1.0 / 60.0, target: self,
                          selector: #selector(tick), userInfo: nil, repeats: true)
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    /// 메인 화면 위쪽에서 뚝 떨어지며 등장
    func dropIn() {
        let vf = (NSScreen.main ?? NSScreen.screens[0]).visibleFrame
        x = CGFloat.random(in: (vf.minX + 80)...(vf.maxX - 80))
        y = min(vf.height - Self.height, 400)
        vx = 0; vy = 0
        activity = .airborne
        lastTick = CACurrentMediaTime()
    }

    // MARK: - 화면 정보

    private func screen(at px: CGFloat) -> NSScreen {
        NSScreen.screens.first { $0.frame.minX <= px && px < $0.frame.maxX }
            ?? NSScreen.main ?? NSScreen.screens[0]
    }

    // MARK: - 상태 전환

    private func enterWalk() {
        activity = .walking
        foodTarget = nil
        if Double.random(in: 0...1) < 0.4 { facing = -facing }
        walkSpeed = CGFloat.random(in: 35...60)
        stateTimeLeft = Double.random(in: 3...9)
    }

    private func enterIdle(min lo: Double = 1.5, max hi: Double = 4) {
        activity = .idle
        stateTimeLeft = Double.random(in: lo...hi)
    }

    private func enterSleep() {
        activity = .sleeping
        stateTimeLeft = Double.random(in: 10...20)
    }

    private func decideNext() {
        if paused { enterIdle(); return }
        let r = Double.random(in: 0...1)
        if r < 0.62 { enterWalk() }
        else if r < 0.72 { enterSleep() }
        else { enterIdle() }
    }

    private func land(impactSpeed: CGFloat) {
        wobbleAmp = min(0.9, impactSpeed / 900)
        wobbleStart = t
    }

    // MARK: - 밥

    /// 왕감자 근처에 음식을 하나 떨어뜨린다. 떨어지면 왕감자가 달려가서 먹는다.
    func feed() {
        let vf = screen(at: x).visibleFrame
        let lo = vf.minX + 30, hi = vf.maxX - 30
        let side: CGFloat = Bool.random() ? 1 : -1
        let dist = CGFloat.random(in: 140...320)
        var fx = x + side * dist
        if fx < lo || fx > hi { fx = x - side * dist }
        fx = min(max(fx, lo), hi)

        let food = Food(x: fx, screen: screen(at: x))
        foods.append(food)
        food.window.orderFrontRegardless()
        window.orderFrontRegardless()            // 왕감자가 음식보다 앞에 보이도록
    }

    /// 쉬거나 자거나 그냥 걷는 중이면, 바닥에 떨어진 가장 가까운 음식으로 향한다.
    private func seekFood() {
        let free = activity == .idle || activity == .sleeping
            || (activity == .walking && foodTarget == nil)
        guard free, let nearest = foods.filter(\.landed).min(by: { abs($0.x - x) < abs($1.x - x) })
        else { return }
        if activity == .sleeping { land(impactSpeed: 200) }   // 냄새 맡고 화들짝
        activity = .walking
        foodTarget = nearest
        happyLeft = 0.8
    }

    private func startEating(_ food: Food) {
        activity = .eating
        foodTarget = nil
        eatingFood = food
        eatElapsed = 0
        facing = food.x > x ? 1 : -1
        food.eaterSide = -facing
    }

    private func finishEating(_ food: Food) {
        food.remove()
        foods.removeAll { $0 === food }
        eatingFood = nil
        lastFed = Date()
        happyLeft = 2.2
        view.spawnHearts()
        enterIdle(min: 2, max: 3)
    }

    /// 먹던 도중 들어 올리거나 클릭하면 남은 음식은 그대로 두고 그만 먹는다.
    private func stopEating() {
        eatingFood = nil
        foodTarget = nil
    }

    // MARK: - 마우스 상호작용 (PetView가 호출)

    func poke() {
        guard activity != .held else { return }
        if activity == .airborne && y > 2 { return }
        stopEating()
        activity = .airborne
        vy = 430
        vx = 0
        happyLeft = 1.6
        land(impactSpeed: 300) // 뛰기 전 웅크림
    }

    /// 클릭 직후 반응: 점프 전에 몸을 움찔 웅크린다
    func crouch() {
        guard activity != .held else { return }
        land(impactSpeed: 260)
    }

    /// 더블클릭: 하트를 띄우고 잠시 멈춰서 좋아한다
    func showLove() {
        guard activity != .held else { return }
        view.spawnHearts()
        happyLeft = 2.2
        if activity == .walking || activity == .sleeping { enterIdle(min: 2, max: 3) }
    }

    func beginHold() {
        stopEating()
        activity = .held
        happyLeft = 0
        lastHoldPoint = window.frame.origin
        lastHoldTime = t
        vx = 0; vy = 0
    }

    func holdMoved(windowOrigin o: NSPoint) {
        let dt = max(t - lastHoldTime, 1.0 / 120)
        let nvx = (o.x - lastHoldPoint.x) / dt
        let nvy = (o.y - lastHoldPoint.y) / dt
        vx = vx * 0.5 + nvx * 0.5
        vy = vy * 0.5 + nvy * 0.5
        lastHoldPoint = o
        lastHoldTime = t

        x = o.x + Self.width / 2
        let ground = screen(at: x).visibleFrame.minY
        y = o.y - ground
        if abs(nvx) > 30 { facing = nvx > 0 ? 1 : -1 }
        applyToWindow()
    }

    func release() {
        guard activity == .held else { return }
        activity = .airborne
        vx = max(-1400, min(1400, vx))
        vy = max(-1400, min(1400, vy))
        // 마우스를 멈춘 뒤 놓았다면 그냥 떨어뜨림
        if t - lastHoldTime > 0.08 { vx = 0; vy = 0 }
    }

    // MARK: - 매 프레임

    @objc private func tick() {
        let now = CACurrentMediaTime()
        let dt = min(now - lastTick, 0.05)
        lastTick = now
        t += dt
        let fdt = CGFloat(dt)
        trackMouse()
        for food in foods { food.update(dt: fdt) }
        seekFood()

        let vf = screen(at: x).visibleFrame
        let minX = vf.minX + Self.width / 2 - 10
        let maxX = vf.maxX - Self.width / 2 + 10

        switch activity {
        case .walking:
            if hovering && foodTarget == nil { enterIdle(); break }
            if let target = foodTarget {
                // 음식을 향해 신나게 종종걸음
                let dx = target.x - x
                // 몸 반폭(26) + 음식이 살짝 겹칠 만큼 떨어져 서야 베어 문 자국이 보인다
                if abs(dx) <= 34 { startEating(target); break }
                facing = dx > 0 ? 1 : -1
                walkSpeed = 85
            }
            x += walkSpeed * facing * fdt
            walkPhase += fdt * walkSpeed * 0.2
            if x <= minX { x = minX; facing = 1 }
            if x >= maxX { x = maxX; facing = -1 }
            if foodTarget == nil {
                stateTimeLeft -= dt
                if stateTimeLeft <= 0 { enterIdle() }
            }

        case .eating:
            guard let food = eatingFood else { enterIdle(); break }
            eatElapsed += dt
            food.bites = min(Food.totalBites,
                             Int(eatElapsed / (Self.eatDuration / Double(Food.totalBites))))
            if eatElapsed >= Self.eatDuration { finishEating(food) }

        case .idle:
            if !hovering { stateTimeLeft -= dt }
            nextLook -= dt
            if nextLook <= 0 && !mouseNear {
                lookTarget = CGFloat.random(in: -1...1)
                if Double.random(in: 0...1) < 0.3 { facing = -facing }
                nextLook = Double.random(in: 0.8...2)
            }
            if stateTimeLeft <= 0 { decideNext() }

        case .sleeping:
            stateTimeLeft -= dt
            if stateTimeLeft <= 0 { enterIdle(min: 1, max: 2) }

        case .airborne:
            vy -= 1500 * fdt
            x += vx * fdt
            y += vy * fdt
            if vx != 0 { facing = vx > 0 ? 1 : -1 }
            if x < minX { x = minX; vx = -vx * 0.5 }
            if x > maxX { x = maxX; vx = -vx * 0.5 }
            let ceiling = vf.height - Self.height
            if y > ceiling { y = ceiling; vy = min(vy, 0) }
            if y <= 0 {
                y = 0
                land(impactSpeed: abs(vy))
                if vy < -380 {
                    vy = -vy * 0.35          // 통통 튀기
                    vx *= 0.6
                } else {
                    vy = 0; vx = 0
                    enterIdle(min: 0.8, max: 2)
                }
            }

        case .held:
            break
        }

        // 눈 깜빡임
        if blinkLeft > 0 { blinkLeft -= dt }
        nextBlink -= dt
        if nextBlink <= 0 {
            blinkLeft = 0.13
            nextBlink = Double.random(in: 2...5.5)
        }
        if happyLeft > 0 { happyLeft -= dt }
        if mouseNear { lookTarget = gazeTarget.x }
        else if activity != .idle { lookTarget = 0 }
        let ease = min(1, fdt * 8)
        look += (lookTarget - look) * ease
        gaze.x += (gazeTarget.x - gaze.x) * ease
        gaze.y += (gazeTarget.y - gaze.y) * ease

        applyToWindow()
        updateView(fdt: fdt)
    }

    /// 마우스가 가까이 있으면 그쪽을 향한 시선(단위 벡터 크기 이하)을 정한다.
    private func trackMouse() {
        let mouse = NSEvent.mouseLocation
        let f = window.frame
        let dx = mouse.x - f.midX
        let dy = mouse.y - (f.minY + 30)          // 대략 눈 높이
        let dist = hypot(dx, dy)

        // 몸통(창 아래쪽, 하트가 뜨는 위 여백 제외) 위에 마우스가 있는지
        let body = NSRect(x: f.minX + 8, y: f.minY, width: f.width - 16, height: 64)
        hovering = body.contains(mouse)

        mouseNear = activity != .sleeping && activity != .eating && dist < Self.gazeRadius
        guard mouseNear else { gazeTarget = .zero; return }

        // 바로 앞(눈 근처)에서는 시선을 조금만 움직여 사시가 되지 않게 함
        let strength = min(1, dist / 40) / max(dist, 1)
        gazeTarget = CGPoint(x: dx * strength, y: dy * strength)

        // 쉬고 있을 때는 몸도 마우스 쪽으로 돌림
        if activity == .idle && abs(dx) > 25 { facing = dx > 0 ? 1 : -1 }
    }

    private func applyToWindow() {
        let ground = screen(at: x).visibleFrame.minY
        window.setFrameOrigin(NSPoint(x: (x - Self.width / 2).rounded(),
                                      y: (ground + y).rounded()))
    }

    private func updateView(fdt: CGFloat) {
        let v = view
        v.time = CGFloat(t)
        v.updateHearts(dt: fdt)
        v.facing = facing
        v.walkPhase = walkPhase
        v.stepping = activity == .walking
        v.dangling = activity == .held
        v.heightAboveGround = y
        v.look = look
        v.gaze = gaze
        v.blinking = blinkLeft > 0

        if activity == .held {
            v.expression = .surprised
        } else if activity == .sleeping {
            v.expression = .sleeping
        } else if activity == .eating {
            v.expression = .eating
        } else if happyLeft > 0 {
            v.expression = .happy
        } else {
            v.expression = .normal
        }

        // 숨쉬기 + 착지 출렁임 + 공중/들림 늘어짐
        let since = CGFloat(t - wobbleStart)
        let wobble = wobbleAmp * exp(-since * 5) * cos(since * 22)
        let breathe = sin(CGFloat(t) * (activity == .sleeping ? 1.6 : 2.6)) * 0.04
        var sq = breathe + wobble
        // 냠냠: 입이 열리고 닫히는 박자
        let chew = activity == .eating ? (1 - cos(CGFloat(eatElapsed) * 14)) / 2 : 0
        v.chew = chew
        v.hungry = isHungry && foods.isEmpty && (activity == .idle || activity == .walking)
        if activity == .eating { sq += chew * 0.07 }
        if activity == .held { sq = -0.22 + sin(CGFloat(t) * 10) * 0.03 }
        else if activity == .airborne && y > 1 { sq = max(-0.2, min(0.1, -vy / 3000)) + wobble * 0.3 }
        v.squash = sq

        v.needsDisplay = true
    }
}
