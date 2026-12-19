// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit

// Status bar app "KoiX Cleaner Helper" (LSUIElement): no Dock icon, no main menu.
let app = NSApplication.shared
let helperDelegate = HelperAppDelegate()
app.delegate = helperDelegate
app.setActivationPolicy(.accessory)
app.run()
