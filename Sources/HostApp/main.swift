import Cocoa

// The host app only exists to carry the Quick Look extension and the .mod file type.
let app = NSApplication.shared
app.setActivationPolicy(.regular)
app.activate(ignoringOtherApps: true)
let alert = NSAlert()
alert.messageText = "Notebook & Dynare Quick Look is installed"
alert.informativeText = """
Select a Jupyter notebook, a Dynare or IRIS model, an EViews or SPSS file, or a code or text file (.py, .R, .m, .js, .tex, …) in Finder and press Space.

If previews don't appear, check System Settings → Privacy & Security → Extensions → Quick Look.
"""
alert.addButton(withTitle: "OK")
alert.runModal()
