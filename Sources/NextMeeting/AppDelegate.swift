import AppKit
import ServiceManagement
import UserNotifications

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate, UNUserNotificationCenterDelegate {
    /// Cuánto antes de la reunión salta el aviso.
    private let notifyLead: TimeInterval = 60
    /// Hasta cuántas horas vista se muestra la próxima reunión en la barra.
    private let titleHorizon: TimeInterval = 12 * 3600
    private let maxTitleLength = 24

    private var statusItem: NSStatusItem!
    private let auth = GoogleAuth()
    private lazy var calendar = CalendarService(auth: auth)

    private var meetings: [Meeting] = []
    private var lastError: String?
    private var signingIn = false
    private var notified = Set<String>()
    private var timers: [Timer] = []

    // MARK: - Ciclo de vida

    func applicationDidFinishLaunching(_ notification: Notification) {
        try? FileManager.default.createDirectory(at: GoogleAuth.configDirectory, withIntermediateDirectories: true)

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = statusItem.button {
            let image = NSImage(systemSymbolName: "calendar", accessibilityDescription: "NextMeeting")
            image?.isTemplate = true
            button.image = image
            button.imagePosition = .imageLeading
        }
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu

        let center = UNUserNotificationCenter.current()
        center.delegate = self
        center.requestAuthorization(options: [.alert, .sound]) { _, _ in }

        timers = [
            Timer.scheduledTimer(withTimeInterval: 120, repeats: true) { [weak self] _ in
                Task { @MainActor in self?.refresh() }
            },
            Timer.scheduledTimer(withTimeInterval: 15, repeats: true) { [weak self] _ in
                Task { @MainActor in self?.tick() }
            },
        ]

        // Al despertar el Mac, actualizar en seguida
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }

        refresh()
    }

    /// Si se vuelve a abrir la app (Spotlight, Launchpad, Finder), mostrar el menú
    /// junto al ratón. Útil cuando el icono queda oculto tras el notch.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showMenuAtMouse()
        return false
    }

    private func showMenuAtMouse() {
        guard let menu = statusItem.menu else { return }
        NSApp.activate(ignoringOtherApps: true)
        menuNeedsUpdate(menu)
        menu.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
    }

    // MARK: - Datos

    private func refresh() {
        guard auth.hasCredentials, auth.isSignedIn else {
            meetings = []
            tick()
            return
        }
        Task {
            do {
                meetings = try await calendar.upcoming()
                lastError = nil
            } catch {
                lastError = error.localizedDescription
            }
            tick()
        }
    }

    /// Actualiza el texto de la barra y lanza los avisos que toquen.
    private func tick() {
        let now = Date()
        meetings.removeAll { $0.end <= now }
        statusItem.button?.attributedTitle = NSAttributedString(
            string: titleText(now: now),
            attributes: [.font: NSFont.monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)]
        )

        for m in meetings where !notified.contains(m.id + "\(m.start.timeIntervalSince1970)") {
            let until = m.start.timeIntervalSince(now)
            if until <= notifyLead && until > -60 {
                notified.insert(m.id + "\(m.start.timeIntervalSince1970)")
                postNotification(for: m, secondsUntil: until)
            }
        }
    }

    private func titleText(now: Date) -> String {
        if !auth.hasCredentials || !auth.isSignedIn { return "" }

        if let current = meetings.first(where: { $0.start <= now && $0.end > now }) {
            let next = meetings.first { $0.start > now }
            // Si la siguiente empieza en menos de 10 min, avisar de esa
            if let next, next.start.timeIntervalSince(now) <= 600 {
                return " \(short(next.title)) en \(duration(next.start.timeIntervalSince(now)))"
            }
            return " \(short(current.title)) · quedan \(duration(current.end.timeIntervalSince(now)))"
        }
        if let next = meetings.first(where: { $0.start > now }),
           next.start.timeIntervalSince(now) <= titleHorizon {
            return " \(short(next.title)) en \(duration(next.start.timeIntervalSince(now)))"
        }
        return ""
    }

    private func short(_ title: String) -> String {
        title.count > maxTitleLength ? String(title.prefix(maxTitleLength - 1)) + "…" : title
    }

    private func duration(_ seconds: TimeInterval) -> String {
        let minutes = max(0, Int((seconds / 60).rounded(.up)))
        if minutes < 60 { return "\(minutes) min" }
        let h = minutes / 60, m = minutes % 60
        return m == 0 ? "\(h) h" : "\(h) h \(m) min"
    }

    // MARK: - Menú

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()

        if !auth.hasCredentials {
            menu.addItem(disabled("Falta credentials.json"))
            menu.addItem(item("Abrir carpeta de configuración", #selector(openConfigFolder)))
            menu.addItem(item("Cómo conseguirlo…", #selector(openHelp)))
        } else if !auth.isSignedIn {
            menu.addItem(item(signingIn ? "Esperando al navegador…" : "Iniciar sesión con Google…", #selector(signIn)))
        } else {
            addMeetingItems(to: menu)
            if let lastError { menu.addItem(disabled("⚠️ \(lastError)")) }
            menu.addItem(.separator())
            menu.addItem(item("Actualizar", #selector(refreshAction), key: "r"))
        }

        menu.addItem(.separator())
        let login = item("Abrir al iniciar sesión", #selector(toggleLoginItem))
        login.state = SMAppService.mainApp.status == .enabled ? .on : .off
        menu.addItem(login)
        if auth.isSignedIn { menu.addItem(item("Cerrar sesión de Google", #selector(signOut))) }
        menu.addItem(item("Salir", #selector(quit), key: "q"))
    }

    private func addMeetingItems(to menu: NSMenu) {
        let now = Date()
        if let next = meetings.first(where: { $0.end > now && $0.joinURL != nil && $0.start.timeIntervalSince(now) < 15 * 60 }) {
            let join = item("Unirse a «\(short(next.title))»", #selector(openMeeting(_:)), key: "j")
            join.representedObject = next.joinURL
            join.image = NSImage(systemSymbolName: "video.fill", accessibilityDescription: nil)
            menu.addItem(join)
            menu.addItem(.separator())
        }

        if meetings.isEmpty {
            menu.addItem(disabled("No tienes reuniones en las próximas 24 h"))
            return
        }

        let time = DateFormatter()
        time.dateFormat = "HH:mm"
        let cal = Calendar.current
        var lastDay: Date?

        for m in meetings {
            let day = cal.startOfDay(for: m.start)
            if day != lastDay {
                if lastDay != nil { menu.addItem(.separator()) }
                let label = cal.isDateInToday(m.start) ? "Hoy" : cal.isDateInTomorrow(m.start) ? "Mañana" : "Más tarde"
                menu.addItem(disabled(label))
                lastDay = day
            }
            let entry = item("\(time.string(from: m.start))–\(time.string(from: m.end))  \(m.title)", #selector(openMeeting(_:)))
            entry.representedObject = m.joinURL ?? m.eventURL
            if m.joinURL != nil {
                entry.image = NSImage(systemSymbolName: "video", accessibilityDescription: "Videollamada")
            }
            if m.start <= now { entry.state = .on } // en curso
            menu.addItem(entry)
        }
    }

    private func item(_ title: String, _ action: Selector, key: String = "") -> NSMenuItem {
        let i = NSMenuItem(title: title, action: action, keyEquivalent: key)
        i.target = self
        return i
    }

    private func disabled(_ title: String) -> NSMenuItem {
        let i = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        i.isEnabled = false
        return i
    }

    // MARK: - Acciones

    @objc private func openMeeting(_ sender: NSMenuItem) {
        if let url = sender.representedObject as? URL { NSWorkspace.shared.open(url) }
    }

    @objc private func refreshAction() { refresh() }

    @objc private func signIn() {
        signingIn = true
        Task {
            do {
                try await auth.signIn()
                lastError = nil
            } catch is CancellationError {
            } catch {
                lastError = error.localizedDescription
                showAlert("No se pudo iniciar sesión", error.localizedDescription)
            }
            signingIn = false
            refresh()
        }
    }

    @objc private func signOut() {
        auth.signOut()
        meetings = []
        tick()
    }

    @objc private func openConfigFolder() {
        NSWorkspace.shared.open(GoogleAuth.configDirectory)
    }

    @objc private func openHelp() {
        NSWorkspace.shared.open(URL(string: "https://github.com/jantgg/next-meeting#configuración")!)
    }

    @objc private func toggleLoginItem() {
        do {
            if SMAppService.mainApp.status == .enabled {
                try SMAppService.mainApp.unregister()
            } else {
                try SMAppService.mainApp.register()
            }
        } catch {
            showAlert("No se pudo cambiar el inicio automático", error.localizedDescription)
        }
    }

    @objc private func quit() { NSApp.terminate(nil) }

    private func showAlert(_ title: String, _ text: String) {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = text
        alert.runModal()
    }

    // MARK: - Notificaciones

    private func postNotification(for m: Meeting, secondsUntil: TimeInterval) {
        let content = UNMutableNotificationContent()
        content.title = m.title
        content.body = secondsUntil > 5 ? "Empieza en \(duration(secondsUntil))" : "Empieza ahora"
        content.sound = .default
        if let url = m.joinURL ?? m.eventURL { content.userInfo = ["url": url.absoluteString] }
        let request = UNNotificationRequest(identifier: m.id, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request)
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .sound])
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        if let s = response.notification.request.content.userInfo["url"] as? String, let url = URL(string: s) {
            NSWorkspace.shared.open(url)
        }
        completionHandler()
    }
}
