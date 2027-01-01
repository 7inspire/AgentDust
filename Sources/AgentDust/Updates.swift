import SwiftUI
import Sparkle

@MainActor
final class Updates: NSObject, SPUUpdaterDelegate {
    private weak var store: Store?
    private var pendingInstall: (() -> Void)?
    private lazy var controller = SPUStandardUpdaterController(
        startingUpdater: false, updaterDelegate: self, userDriverDelegate: nil)

    func start(_ store: Store) {
        guard self.store == nil, Bundle.main.bundleURL.pathExtension == "app" else { return }
        self.store = store
        controller.startUpdater()
    }

    var automatic: Bool {
        get { controller.updater.automaticallyChecksForUpdates }
        set {
            controller.updater.automaticallyChecksForUpdates = newValue
            store?.objectWillChange.send()
        }
    }

    func check() {
        guard let store, !store.moving, !store.previewing else { return }
        store.settings = false
        NSApp.activate(ignoringOtherApps: true)
        controller.checkForUpdates(nil)
    }

    func updater(_ updater: SPUUpdater, shouldPostponeRelaunchForUpdate item: SUAppcastItem,
                 untilInvokingBlock installHandler: @escaping () -> Void) -> Bool {
        guard let store, store.moving || store.previewing else { return false }
        pendingInstall = installHandler
        return true
    }

    func resumeIfSafe() {
        guard let store, !store.moving, !store.previewing, let install = pendingInstall else { return }
        pendingInstall = nil
        install()
    }
}
