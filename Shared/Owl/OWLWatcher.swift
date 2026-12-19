// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit
import UserNotifications

/// Privacy protection engine entry point for the status bar monitor
/// (the original monitor called `[[Owl2Manager sharedManager] startOwlProtect]` at launch).
///
/// `start()` loads switches and the allow list from the shared database, starts the
/// camera / microphone / speaker / screen / automation watchers that are switched on and
/// delivers the notifications. It also answers the main app's notification-permission
/// query, since notifications come from this process.
///
/// If the host installs its own `UNUserNotificationCenter` delegate after `start()`, it
/// should forward responses with `OWLWatcher.shared.handle(response:completionHandler:)`
/// and presentation with `OWLWatcher.shared.presentationOptions(for:)`.
@MainActor
final class OWLWatcher: NSObject {
    static let shared = OWLWatcher()

    private(set) var isRunning = false

    private override init() {
        super.init()
    }

    func start() {
        KXMain { [self] in
            guard !isRunning else { return }
            isRunning = true
            OWLManager.shared.startOwlProtect()
            DistributedNotificationCenter.default().addObserver(
                self, selector: #selector(answerNotificationAuthQuery(_:)),
                name: Notification.Name(OWLDistributed.queryNotificationAuth), object: nil)
        }
    }

    func stop() {
        KXMain { [self] in
            guard isRunning else { return }
            isRunning = false
            DistributedNotificationCenter.default().removeObserver(
                self, name: Notification.Name(OWLDistributed.queryNotificationAuth), object: nil)
            OWLManager.shared.stopOwlProtect()
        }
    }

    @objc private func answerNotificationAuthQuery(_ notification: Notification) {
        OWLUserNotificationCenter.shared.isAuthorized { authorized in
            KXSharedDefaults.post(OWLDistributed.notificationAuthReply, userInfo: ["authorized": authorized])
        }
    }

    /// Presentation options for an Owl notification, or nil if it isn't one.
    nonisolated func presentationOptions(for notification: UNNotification) -> UNNotificationPresentationOptions? {
        OWLUserNotificationCenter.shared.presentationOptions(for: notification)
    }

    /// Handles a response to an Owl notification; returns false if it isn't one.
    @discardableResult
    nonisolated func handle(response: UNNotificationResponse, completionHandler: @escaping () -> Void) -> Bool {
        OWLUserNotificationCenter.shared.handle(response: response, completionHandler: completionHandler)
    }
}
