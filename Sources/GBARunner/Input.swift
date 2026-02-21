import CSDL2
import GBAKit

/// Keyboard-to-GBA button mapping and SDL event handling.
enum Input {

    /// Map an SDL scancode to a GBA button (if applicable).
    static func gbaKey(for scancode: SDL_Scancode) -> GBAKey? {
        switch scancode {
        case SDL_SCANCODE_Z:         return .a
        case SDL_SCANCODE_X:         return .b
        case SDL_SCANCODE_A:         return .l
        case SDL_SCANCODE_S:         return .r
        case SDL_SCANCODE_RETURN:    return .start
        case SDL_SCANCODE_BACKSPACE: return .select
        case SDL_SCANCODE_UP:        return .up
        case SDL_SCANCODE_DOWN:      return .down
        case SDL_SCANCODE_LEFT:      return .left
        case SDL_SCANCODE_RIGHT:     return .right
        default:                     return nil
        }
    }

    /// Process an SDL keyboard event. Returns a special action if applicable.
    @discardableResult
    static func handleKeyEvent(_ event: SDL_KeyboardEvent, gba: GBA, saveManager: SaveManager) -> Action {
        // Ignore key repeats
        guard event.repeat == 0 else { return .none }

        let pressed = (event.type == SDL_KEYDOWN.rawValue)
        let scancode = event.keysym.scancode

        // Check for special keys
        if pressed {
            switch scancode {
            case SDL_SCANCODE_ESCAPE:
                return .quit
            case SDL_SCANCODE_F5:
                saveManager.saveState(gba: gba)
                return .none
            case SDL_SCANCODE_F8:
                saveManager.loadState(gba: gba)
                return .none
            default:
                break
            }
        }

        // Map to GBA button
        if let key = gbaKey(for: scancode) {
            gba.setKeyState(key, pressed: pressed)
        }

        return .none
    }

    enum Action {
        case none
        case quit
    }
}
