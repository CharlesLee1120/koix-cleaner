// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit

let app = NSApplication.shared
let delegate = KXAppDelegate()
app.delegate = delegate
app.setActivationPolicy(.regular)
app.run()
