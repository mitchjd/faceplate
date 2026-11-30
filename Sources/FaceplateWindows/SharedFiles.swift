import Foundation
import FaceplateCore
import FaceplateWin32

/// Importing and exporting `FaceplateFile`s: Windows' open and save dialogs around FaceplateCore's rules.
enum SharedFiles {
    static func importFile(into deck: DeckController) {
        var path = [CChar](repeating: 0, count: 1024)
        guard fp_open_file_dialog("Import Themes", &path, Int32(path.count)) != 0 else { return }
        let url = URL(fileURLWithPath: String(cString: path))
        do {
            let file = try FaceplateFile.parse(Data(contentsOf: url))
            var result = ImportResult()
            deck.update { result = $0.importing(file) }
            fp_inform("Imported \(url.lastPathComponent)", result.message)
        } catch let error as FaceplateFile.ParseError {
            fp_alert("Couldn't import \(url.lastPathComponent)", error.description)
        } catch {
            fp_alert("Couldn't open \(url.lastPathComponent)", "\(error)")
        }
    }

    static func export(from deck: DeckController) {
        var path = [CChar](repeating: 0, count: 1024)
        guard fp_save_file_dialog("Export Theme", deck.config.exportFileName, &path, Int32(path.count)) != 0 else { return }
        do {
            try deck.config.exportFile.encoded().write(to: URL(fileURLWithPath: String(cString: path)), options: .atomic)
        } catch {
            fp_alert("Couldn't export the theme", "\(error)")
        }
    }
}
