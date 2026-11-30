import AppKit
import FaceplateCore
import UniformTypeIdentifiers

/// Importing and exporting `FaceplateFile`s: the Mac's open and save panels around FaceplateCore's rules.
@MainActor
enum SharedFiles {
    static func importFile(into deck: DeckController) {
        let panel = NSOpenPanel()
        panel.title = "Import Themes"
        panel.message = "Choose a Faceplate file of themes, display styles or scene pictures."
        panel.allowedContentTypes = [.json]
        NSApp.activate()
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let file = try FaceplateFile.parse(Data(contentsOf: url))
            var result = ImportResult()
            deck.update { result = $0.importing(file) }
            tell("Imported \(url.lastPathComponent)", result.message, style: .informational)
        } catch let error as FaceplateFile.ParseError {
            tell("Couldn't import \(url.lastPathComponent)", error.description, style: .warning)
        } catch {
            tell("Couldn't open \(url.lastPathComponent)", error.localizedDescription, style: .warning)
        }
    }

    static func export(from deck: DeckController) {
        let panel = NSSavePanel()
        panel.title = "Export Theme"
        panel.message = "Saves the current theme, as it looks now, in a file others can import."
        panel.nameFieldStringValue = deck.config.exportFileName
        panel.allowedContentTypes = [.json]
        NSApp.activate()
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try deck.config.exportFile.encoded().write(to: url, options: .atomic)
        } catch {
            tell("Couldn't export the theme", error.localizedDescription, style: .warning)
        }
    }

    private static func tell(_ title: String, _ text: String, style: NSAlert.Style) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = text
        alert.alertStyle = style
        alert.runModal()
    }
}
