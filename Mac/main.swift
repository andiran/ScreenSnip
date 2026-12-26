import AppKit

MainActor.assumeIsolated {
    let application = NSApplication.shared
    let controller = AppController()
    application.delegate = controller
    application.setActivationPolicy(.regular)
    withExtendedLifetime(controller) { application.run() }
}
