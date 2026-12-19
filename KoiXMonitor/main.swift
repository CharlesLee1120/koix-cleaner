// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit

// Status bar app "KoiXMonitor" (LSUIElement): no Dock icon, no main menu.
let app = NSApplication.shared
let monitorDelegate = MONAppDelegate()
app.delegate = monitorDelegate
app.setActivationPolicy(.accessory)
app.run()
