import Foundation
import GBAKit

/// Manages save data and save state files for a ROM.
struct SaveManager {
    let savePath: String
    let saveStatePath: String

    /// Create a save manager deriving file paths from the ROM path.
    init(romPath: String) {
        let url = URL(fileURLWithPath: romPath)
        let base = url.deletingPathExtension()
        savePath = base.appendingPathExtension("sav").path
        saveStatePath = base.appendingPathExtension("savestate").path
    }

    /// Load save data (.sav) into the GBA if the file exists.
    func loadSaveData(gba: GBA) {
        guard FileManager.default.fileExists(atPath: savePath),
              let data = try? Data(contentsOf: URL(fileURLWithPath: savePath)) else {
            return
        }
        gba.importSaveData(Array(data))
        print("[SaveManager] Loaded save data from \(savePath)")
    }

    /// Write save data (.sav) from the GBA to disk.
    func writeSaveData(gba: GBA) {
        let data = gba.exportSaveData()
        guard !data.isEmpty else { return }
        do {
            try Data(data).write(to: URL(fileURLWithPath: savePath))
            print("[SaveManager] Saved game data to \(savePath)")
        } catch {
            print("[SaveManager] Failed to write save data: \(error)")
        }
    }

    /// Save emulator state to .savestate file.
    func saveState(gba: GBA) {
        let data = gba.saveState()
        do {
            try data.write(to: URL(fileURLWithPath: saveStatePath))
            print("[SaveManager] State saved to \(saveStatePath)")
        } catch {
            print("[SaveManager] Failed to save state: \(error)")
        }
    }

    /// Load emulator state from .savestate file.
    func loadState(gba: GBA) {
        guard FileManager.default.fileExists(atPath: saveStatePath) else {
            print("[SaveManager] No save state found")
            return
        }
        do {
            let data = try Data(contentsOf: URL(fileURLWithPath: saveStatePath))
            try gba.loadState(data)
            print("[SaveManager] State loaded from \(saveStatePath)")
        } catch {
            print("[SaveManager] Failed to load state: \(error)")
        }
    }
}
