import AppKit
import ServiceManagement

/// 로그인 시 자동 실행 (시스템 설정 > 일반 > 로그인 항목에 표시됨)
@MainActor
enum LoginItem {
    private static let setupKey = "didSetupLoginItem"

    static var isEnabled: Bool { SMAppService.mainApp.status == .enabled }

    /// 처음 실행할 때 한 번만 켠다. 사용자가 나중에 끄면 그 선택을 존중한다.
    static func enableOnFirstLaunch() {
        let defaults = UserDefaults.standard
        guard !defaults.bool(forKey: setupKey) else { return }
        defaults.set(true, forKey: setupKey)
        set(true)
    }

    static func set(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() }
            else { try SMAppService.mainApp.unregister() }
        } catch {
            NSLog("왕감자: 로그인 항목 %@ 실패: %@", on ? "등록" : "해제", error.localizedDescription)
        }
        // 시스템 설정에서 승인이 필요한 경우 해당 화면을 열어 준다
        if on && SMAppService.mainApp.status == .requiresApproval {
            SMAppService.openSystemSettingsLoginItems()
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var pet: Pet!
    private var statusItem: NSStatusItem!
    private var schedule: TodaySchedule!

    func applicationDidFinishLaunching(_ notification: Notification) {
        pet = Pet()
        pet.contextMenu = { [unowned self] in self.makeMenu() }
        schedule = TodaySchedule(pet: pet)

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.button?.image = Self.menuBarIcon()
        statusItem.button?.toolTip = "왕감자"
        statusItem.menu = makeMenu()

        pet.start()
        LoginItem.enableOnFirstLaunch()
        schedule.showIfFirstLaunchSinceBoot()
    }

    private func makeMenu() -> NSMenu {
        let menu = NSMenu()
        menu.delegate = self
        menu.addItem(withTitle: "주식검색", action: #selector(searchStock), keyEquivalent: "").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: feedTitle, action: #selector(feedPet), keyEquivalent: "").target = self
        menu.addItem(withTitle: "오늘 일정 보기", action: #selector(showSchedule), keyEquivalent: "").target = self
        menu.addItem(withTitle: "왕감자 부르기", action: #selector(callPet), keyEquivalent: "").target = self
        let pause = menu.addItem(withTitle: pet.paused ? "다시 걷게 하기" : "가만히 있게 하기",
                                 action: #selector(togglePause), keyEquivalent: "")
        pause.target = self
        menu.addItem(.separator())
        let login = menu.addItem(withTitle: "로그인 시 자동 실행", action: #selector(toggleLoginItem),
                                 keyEquivalent: "")
        login.target = self
        login.state = LoginItem.isEnabled ? .on : .off
        menu.addItem(.separator())
        menu.addItem(withTitle: "왕감자 종료", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        return menu
    }

    private var feedTitle: String { pet.isHungry ? "밥 주기 — 배고파해요!" : "밥 주기" }

    @objc private func feedPet() { pet.feed() }
    @objc private func callPet() { pet.dropIn() }
    @objc private func showSchedule() { schedule.show() }
    @objc private func togglePause() { pet.paused.toggle() }
    @objc private func toggleLoginItem() { LoginItem.set(!LoginItem.isEnabled) }

    /// 종목명을 입력받아 네이버 증권 검색 결과를 크롬 새 탭으로 연다.
    @objc private func searchStock() {
        NSApp.activate(ignoringOtherApps: true)   // 메뉴 막대 전용 앱이라 입력창에 포커스를 주려면 필요

        let alert = NSAlert()
        alert.messageText = "주식검색(한국,미국)"
        alert.icon = Self.stockIcon()
        alert.informativeText = "검색할 종목명을 입력하세요."
        alert.addButton(withTitle: "검색")
        alert.addButton(withTitle: "취소")
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 240, height: 24))
        field.placeholderString = "예: 삼성전자"
        alert.accessoryView = field
        alert.window.initialFirstResponder = field

        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let query = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return }

        // 한글은 alphanumerics 에 포함되므로 ASCII 만 허용해 직접 지정한다
        let allowed = CharacterSet(charactersIn:
            "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        guard let encoded = query.addingPercentEncoding(withAllowedCharacters: allowed),
              let url = URL(string: "https://m.stock.naver.com/search?q=\(encoded)") else { return }
        openInChrome(url)
    }

    private func openInChrome(_ url: URL) {
        let ws = NSWorkspace.shared
        guard let chrome = ws.urlForApplication(withBundleIdentifier: "com.google.Chrome") else {
            ws.open(url)   // 크롬이 없으면 기본 브라우저로
            return
        }
        let config = NSWorkspace.OpenConfiguration()
        config.activates = true
        ws.open([url], withApplicationAt: chrome, configuration: config)
    }

    /// 주식검색 창 아이콘: 빨간 둥근 사각형 위에 흰색 상승 차트
    private static func stockIcon() -> NSImage {
        let size = NSSize(width: 128, height: 128)
        return NSImage(size: size, flipped: false) { rect in
            let bg = NSBezierPath(roundedRect: rect.insetBy(dx: 8, dy: 8), xRadius: 26, yRadius: 26)
            NSGradient(starting: NSColor(srgbRed: 1, green: 0.38, blue: 0.35, alpha: 1),
                       ending: NSColor(srgbRed: 0.86, green: 0.13, blue: 0.2, alpha: 1))?
                .draw(in: bg, angle: -90)

            let config = NSImage.SymbolConfiguration(pointSize: 56, weight: .semibold)
                .applying(.init(paletteColors: [.white]))
            if let chart = NSImage(systemSymbolName: "chart.line.uptrend.xyaxis",
                                   accessibilityDescription: "주식")?
                .withSymbolConfiguration(config) {
                let s = chart.size
                chart.draw(in: NSRect(x: rect.midX - s.width / 2, y: rect.midY - s.height / 2,
                                      width: s.width, height: s.height))
            }
            return true
        }
    }

    /// 메뉴 막대에 들어갈 작은 왕감자 아이콘
    private static func menuBarIcon() -> NSImage {
        let img = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { _ in
            NSColor(srgbRed: 0.85, green: 0.68, blue: 0.43, alpha: 1).setFill()   // 감자 색
            NSBezierPath(ovalIn: NSRect(x: 1.5, y: 2, width: 15, height: 13)).fill()
            NSColor(srgbRed: 0.23, green: 0.13, blue: 0.09, alpha: 1).setFill()
            NSBezierPath(ovalIn: NSRect(x: 5.5, y: 7, width: 2.2, height: 3.2)).fill()
            NSBezierPath(ovalIn: NSRect(x: 10.3, y: 7, width: 2.2, height: 3.2)).fill()
            return true
        }
        img.isTemplate = false
        return img
    }
}

extension AppDelegate: NSMenuDelegate {
    // 메뉴를 열 때마다 "멈추기/걷기" 문구를 현재 상태에 맞춤
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.items.first { $0.action == #selector(feedPet) }?.title = feedTitle
        menu.items.first { $0.action == #selector(togglePause) }?.title =
            pet.paused ? "다시 걷게 하기" : "가만히 있게 하기"
        menu.items.first { $0.action == #selector(toggleLoginItem) }?.state =
            LoginItem.isEnabled ? .on : .off
    }
}

MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.accessory)   // Dock 아이콘 없이 메뉴 막대에만
    app.run()
}
