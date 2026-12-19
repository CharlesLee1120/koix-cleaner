// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit
import UserNotifications

/// One notification button (port of the actionButton / otherButton / kx_actions trio).
struct OWLNotificationAction {
    let identifier: String
    let title: String
    let options: UNNotificationActionOptions
}

/// UNUserNotificationCenter front end for Owl (port of the parts of KXUserNotificationCenter
/// that Owl2Manager+Notification uses).
///
/// It becomes the center's delegate and forwards every non-Owl notification to the delegate
/// that was installed before it, so other modules of the same process keep working. A host
/// that installs its own delegate later can forward Owl responses through
/// `handle(response:completionHandler:)` / `presentationOptions(for:)`.
/// State lives on the main thread; the system delegate callbacks hop there.
@MainActor
final class OWLUserNotificationCenter: NSObject, UNUserNotificationCenterDelegate {
    nonisolated static let shared = OWLUserNotificationCenter()

    /// Called on the main queue once a notification was added and the app is authorized
    /// (original `userNotificationCenter:didDeliverNotification:`).
    var didDeliver: ((_ identifier: String, _ userInfo: [AnyHashable: Any]) -> Void)?
    /// Called on the main queue when the user interacts with an Owl notification
    /// (original `userNotificationCenter:didActivateNotification:`; userInfo carries ACTION_ID).
    var didActivate: ((_ identifier: String, _ userInfo: [AnyHashable: Any]) -> Void)?

    // Set on the main thread before this object becomes the delegate; read by the nonisolated callbacks.
    nonisolated(unsafe) private weak var previousDelegate: UNUserNotificationCenterDelegate?
    private var registeredCategories: Set<String> = []

    // Nonisolated so `shared` can be reached from the system callbacks.
    nonisolated private override init() { super.init() }

    nonisolated private var center: UNUserNotificationCenter { UNUserNotificationCenter.current() }

    /// Installs this object as delegate (chaining the current one).
    func ensureDelegate() {
        let current = center.delegate
        if current === self { return }
        previousDelegate = current
        center.delegate = self
    }

    func requestAuthorization() {
        center.requestAuthorization(options: [.alert, .sound]) { granted, error in
            NSLog("Owl notification authorization: \(granted) \(String(describing: error))")
        }
    }

    nonisolated func isAuthorized(_ completion: @escaping @MainActor @Sendable (Bool) -> Void) {
        center.getNotificationSettings { settings in
            let ok = settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional
            DispatchQueue.main.async { completion(ok) }
        }
    }

    nonisolated static func isOwlNotification(_ userInfo: [AnyHashable: Any]) -> Bool {
        guard let key = userInfo[OWLNotificationKey.notificationKey] as? String else { return false }
        return OWLNotificationKey.all.contains(key)
    }

    /// `deliverNotification:key:`
    func deliver(identifier: String, title: String, body: String, userInfo: [String: Any],
                 key: String, actions: [OWLNotificationAction]) {
        ensureDelegate()
        var mutableInfo = userInfo
        mutableInfo[OWLNotificationKey.notificationKey] = key
        // Never mutated again; read back on the main queue once the notification is delivered.
        nonisolated(unsafe) let info = mutableInfo
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.userInfo = info
        // Titles depend on the app language, so the language is part of the category id.
        let categoryID = "owl." + (actions.isEmpty ? "none" : actions.map(\.identifier).joined(separator: "."))
            + "." + actions.map(\.title).joined(separator: "|") + "." + KXLanguage.current
        content.categoryIdentifier = categoryID
        let category = UNNotificationCategory(
            identifier: categoryID,
            actions: actions.map { UNNotificationAction(identifier: $0.identifier, title: $0.title, options: $0.options) },
            intentIdentifiers: [],
            options: .customDismissAction)
        registerCategory(category) { [weak self] in
            guard let self else { return }
            let request = UNNotificationRequest(identifier: identifier, content: content, trigger: nil)
            self.center.add(request) { error in
                guard error == nil else {
                    NSLog("Owl notification add failed: \(String(describing: error))")
                    return
                }
                self.isAuthorized { authorized in
                    if authorized { self.didDeliver?(identifier, info) }
                }
            }
        }
    }

    /// Merges with the categories other modules registered (setNotificationCategories replaces all).
    private func registerCategory(_ category: UNNotificationCategory, then: @escaping @MainActor () -> Void) {
        if registeredCategories.contains(category.identifier) {
            then()
            return
        }
        // Handed to the main queue and not touched again here.
        nonisolated(unsafe) let category = category
        nonisolated(unsafe) let then = then
        center.getNotificationCategories { [weak self] existing in
            nonisolated(unsafe) let existing = existing
            DispatchQueue.main.async {
                guard let self else { return }
                var all = existing.filter { $0.identifier != category.identifier }
                all.insert(category)
                self.center.setNotificationCategories(all)
                self.registeredCategories.insert(category.identifier)
                then()
            }
        }
    }

    func removeDelivered(identifier: String) {
        center.removeDeliveredNotifications(withIdentifiers: [identifier])
    }

    func removePending(identifier: String) {
        center.removePendingNotificationRequests(withIdentifiers: [identifier])
    }

    // MARK: Forwarding API for a host delegate

    nonisolated func presentationOptions(for notification: UNNotification) -> UNNotificationPresentationOptions? {
        guard Self.isOwlNotification(notification.request.content.userInfo) else { return nil }
        return [.banner, .list, .sound]
    }

    /// Returns false when the response is not an Owl notification.
    @discardableResult
    nonisolated func handle(response: UNNotificationResponse, completionHandler: @escaping () -> Void) -> Bool {
        let content = response.notification.request.content
        guard Self.isOwlNotification(content.userInfo) else { return false }
        var info = content.userInfo
        info[OWLNotificationKey.actionIdKey] = response.actionIdentifier
        let identifier = response.notification.request.identifier
        // Built here, then only used on the main queue.
        nonisolated(unsafe) let userInfo = info
        nonisolated(unsafe) let completionHandler = completionHandler
        DispatchQueue.main.async {
            self.didActivate?(identifier, userInfo)
            completionHandler()
        }
        return true
    }

    // MARK: UNUserNotificationCenterDelegate

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        if let options = presentationOptions(for: notification) {
            completionHandler(options)
        } else if let previous = previousDelegate,
                  previous.responds(to: #selector(UNUserNotificationCenterDelegate.userNotificationCenter(_:willPresent:withCompletionHandler:))) {
            previous.userNotificationCenter?(center, willPresent: notification, withCompletionHandler: completionHandler)
        } else {
            completionHandler([.banner, .list, .sound])
        }
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {
        if handle(response: response, completionHandler: completionHandler) { return }
        if let previous = previousDelegate,
           previous.responds(to: #selector(UNUserNotificationCenterDelegate.userNotificationCenter(_:didReceive:withCompletionHandler:))) {
            previous.userNotificationCenter?(center, didReceive: response, withCompletionHandler: completionHandler)
        } else {
            completionHandler()
        }
    }
}
