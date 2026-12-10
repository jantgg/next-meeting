import AppKit

MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.accessory) // sin icono en el Dock, solo barra de menús
    withExtendedLifetime(delegate) { app.run() }
}
