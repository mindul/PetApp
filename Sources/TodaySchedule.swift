import AppKit
import EventKit

/// 맥이 부팅된 뒤 왕감자가 처음 실행될 때 캘린더의 오늘 일정을 팝업으로 알려준다.
@MainActor
final class TodaySchedule {
    private let store = EKEventStore()
    private let pet: Pet
    private var bubble: SpeechBubble?
    private var pausedPet = false        // 말풍선 때문에 왕감자를 멈춰 세웠는지
    private static let bootKey = "lastAnnouncedBootTime"

    init(pet: Pet) { self.pet = pet }

    // MARK: 부팅 후 첫 실행 판별

    /// 커널이 기록한 이번 부팅 시각 (초)
    private static func bootTime() -> Double? {
        var tv = timeval()
        var size = MemoryLayout<timeval>.size
        var mib: [Int32] = [CTL_KERN, KERN_BOOTTIME]
        guard sysctl(&mib, 2, &tv, &size, nil, 0) == 0 else { return nil }
        return Double(tv.tv_sec) + Double(tv.tv_usec) / 1_000_000
    }

    /// 이번 부팅에서 아직 일정을 알려준 적이 없으면 알려준다.
    func showIfFirstLaunchSinceBoot() {
        guard let boot = Self.bootTime() else { return }
        let defaults = UserDefaults.standard
        let last = defaults.double(forKey: Self.bootKey)
        // 시계 보정으로 boottime 이 몇 초 흔들릴 수 있어 여유를 둔다
        guard abs(boot - last) > 30 else { return }
        defaults.set(boot, forKey: Self.bootKey)
        // 왕감자가 떨어져 내려와 자리 잡은 뒤에 말하게 한다
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
            MainActor.assumeIsolated { self?.show() }
        }
    }

    // MARK: 권한 + 일정 읽기

    func show() {
        requestAccess { [weak self] granted in
            guard let self else { return }
            if granted {
                self.present(events: self.todayEvents(), denied: false)
            } else {
                self.present(events: [], denied: true)
            }
        }
    }

    private func requestAccess(_ done: @escaping @MainActor @Sendable (Bool) -> Void) {
        let finish: @Sendable (Bool, Error?) -> Void = { granted, _ in
            DispatchQueue.main.async { MainActor.assumeIsolated { done(granted) } }
        }
        if #available(macOS 14.0, *) {
            store.requestFullAccessToEvents(completion: finish)
        } else {
            store.requestAccess(to: .event, completion: finish)
        }
    }

    private func todayEvents() -> [EKEvent] {
        let cal = Calendar.current
        let start = cal.startOfDay(for: Date())
        let end = cal.date(byAdding: .day, value: 1, to: start)!
        let pred = store.predicateForEvents(withStart: start, end: end, calendars: nil)
        return store.events(matching: pred).sorted {
            if $0.isAllDay != $1.isAllDay { return $0.isAllDay }   // 하루 종일 일정이 먼저
            return $0.startDate < $1.startDate
        }
    }

    // MARK: 말풍선

    private static let ink = NSColor(srgbRed: 0.23, green: 0.13, blue: 0.09, alpha: 1)
    private static let soft = NSColor(srgbRed: 0.48, green: 0.36, blue: 0.30, alpha: 1)
    private static let maxRows = 8

    private func present(events: [EKEvent], denied: Bool) {
        bubble?.close()

        let dateFmt = DateFormatter()
        dateFmt.locale = Locale(identifier: "ko_KR")
        dateFmt.dateFormat = "M월 d일 (E)"

        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 6

        let header = label("\(dateFmt.string(from: Date())) 오늘 일정이에요!", color: Self.ink)
        header.font = .boldSystemFont(ofSize: 14)
        stack.addArrangedSubview(header)

        if denied {
            stack.addArrangedSubview(label("캘린더를 볼 수 없어요 🥲\n설정에서 왕감자의 캘린더 접근을 허용해 주세요.",
                                           color: Self.soft))
        } else if events.isEmpty {
            stack.addArrangedSubview(label("오늘은 일정이 없어요. 느긋하게 놀아요! ☀️", color: Self.soft))
        } else {
            for ev in events.prefix(Self.maxRows) { stack.addArrangedSubview(row(for: ev)) }
            if events.count > Self.maxRows {
                stack.addArrangedSubview(label("… 외 \(events.count - Self.maxRows)개 더 있어요", color: Self.soft))
            }
        }

        let action = denied
            ? link("설정 열기", #selector(openPrivacySettings))
            : link("캘린더 열기", #selector(openCalendarApp))
        let buttons = NSStackView(views: [action, link("알겠어!", #selector(dismiss))])
        buttons.spacing = 14
        if let last = stack.arrangedSubviews.last { stack.setCustomSpacing(10, after: last) }
        stack.addArrangedSubview(buttons)

        // 읽는 동안 왕감자가 걸어가지 않도록 잠깐 세워 둔다
        if !pet.paused { pet.paused = true; pausedPet = true }

        let b = SpeechBubble(content: stack, anchor: pet.window)
        b.onClose = { [weak self] in
            guard let self else { return }
            if self.pausedPet { self.pet.paused = false; self.pausedPet = false }
            self.bubble = nil
        }
        bubble = b
        b.show()
    }

    private func row(for ev: EKEvent) -> NSView {
        let timeFmt = DateFormatter()
        timeFmt.locale = Locale(identifier: "ko_KR")
        timeFmt.dateFormat = "HH:mm"

        let dot = NSView()
        dot.wantsLayer = true
        dot.layer?.cornerRadius = 4
        dot.layer?.backgroundColor = (ev.calendar?.color ?? .systemOrange).cgColor
        dot.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([dot.widthAnchor.constraint(equalToConstant: 8),
                                     dot.heightAnchor.constraint(equalToConstant: 8)])

        let time = ev.isAllDay ? "하루 종일" : timeFmt.string(from: ev.startDate)
        let timeLabel = label(time, color: Self.soft)
        timeLabel.font = .monospacedDigitSystemFont(ofSize: 12, weight: .medium)
        timeLabel.translatesAutoresizingMaskIntoConstraints = false
        timeLabel.widthAnchor.constraint(equalToConstant: 56).isActive = true

        var text = ev.title ?? "(제목 없음)"
        if let loc = ev.location, !loc.isEmpty { text += " · \(loc)" }
        let title = label(text, color: Self.ink)
        title.maximumNumberOfLines = 1
        title.lineBreakMode = .byTruncatingTail
        title.translatesAutoresizingMaskIntoConstraints = false
        title.widthAnchor.constraint(lessThanOrEqualToConstant: 220).isActive = true

        let h = NSStackView(views: [dot, timeLabel, title])
        h.alignment = .centerY
        h.spacing = 6
        return h
    }

    private func label(_ s: String, color: NSColor) -> NSTextField {
        let l = NSTextField(labelWithString: s)
        l.textColor = color
        l.font = .systemFont(ofSize: 13)
        return l
    }

    /// 풍선 안에 어울리는 글자형 버튼
    private func link(_ title: String, _ action: Selector) -> NSButton {
        let b = NSButton(title: title, target: self, action: action)
        b.isBordered = false
        b.attributedTitle = NSAttributedString(string: title, attributes: [
            .font: NSFont.systemFont(ofSize: 12, weight: .semibold),
            .foregroundColor: NSColor(srgbRed: 0.88, green: 0.45, blue: 0.12, alpha: 1),
        ])
        return b
    }

    @objc private func dismiss() { bubble?.close() }

    @objc private func openCalendarApp() {
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.iCal") {
            NSWorkspace.shared.openApplication(at: url, configuration: .init())
        }
        bubble?.close()
    }

    @objc private func openPrivacySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars") {
            NSWorkspace.shared.open(url)
        }
        bubble?.close()
    }
}
