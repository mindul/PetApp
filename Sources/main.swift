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
            NSLog("민들: 로그인 항목 %@ 실패: %@", on ? "등록" : "해제", error.localizedDescription)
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
        statusItem.button?.toolTip = "민들"
        statusItem.menu = makeMenu()

        pet.start()
        LoginItem.enableOnFirstLaunch()
        schedule.showIfFirstLaunchSinceBoot()
    }

    private func makeMenu() -> NSMenu {
        let menu = NSMenu()
        menu.delegate = self
        menu.addItem(withTitle: feedTitle, action: #selector(feedPet), keyEquivalent: "").target = self
        menu.addItem(withTitle: "오늘 일정 보기", action: #selector(showSchedule), keyEquivalent: "").target = self
        menu.addItem(withTitle: "민들 부르기", action: #selector(callPet), keyEquivalent: "").target = self
        let pause = menu.addItem(withTitle: pet.paused ? "다시 걷게 하기" : "가만히 있게 하기",
                                 action: #selector(togglePause), keyEquivalent: "")
        pause.target = self
        menu.addItem(.separator())
        let login = menu.addItem(withTitle: "로그인 시 자동 실행", action: #selector(toggleLoginItem),
                                 keyEquivalent: "")
        login.target = self
        login.state = LoginItem.isEnabled ? .on : .off
        menu.addItem(.separator())
        menu.addItem(withTitle: "민들 종료", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        return menu
    }

    private var feedTitle: String { pet.isHungry ? "밥 주기 — 배고파해요!" : "밥 주기" }

    @objc private func feedPet() { pet.feed() }
    @objc private func callPet() { pet.dropIn() }
    @objc private func showSchedule() { schedule.show() }
    @objc private func togglePause() { pet.paused.toggle() }
    @objc private func toggleLoginItem() { LoginItem.set(!LoginItem.isEnabled) }

    /// 메뉴 막대에 들어갈 작은 민들 아이콘
    private static func menuBarIcon() -> NSImage {
        let img = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { _ in
            NSColor(srgbRed: 1, green: 0.55, blue: 0.2, alpha: 1).setFill()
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
