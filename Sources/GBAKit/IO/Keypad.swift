/// Handles GBA keypad input and keypad interrupts.
///
/// KEYINPUT (0x04000130): Active-low register — bit=0 means pressed.
/// KEYCNT (0x04000132): Interrupt control — selects which keys trigger IRQ
/// and whether OR (any) or AND (all) mode is used.
final class Keypad {
    /// KEYINPUT register: active-low (0 = pressed, 1 = released).
    private var keyinput: UInt16 = 0x03FF

    /// KEYCNT register: bits 0-9 = key selection, bit 14 = IRQ enable, bit 15 = AND/OR mode.
    private var keycnt: UInt16 = 0

    weak var interrupts: InterruptController?

    func readKEYINPUT() -> UInt16 { keyinput }
    func readKEYCNT() -> UInt16 { keycnt }

    func writeKEYCNT(_ value: UInt16) {
        keycnt = value
        checkKeypadIRQ()
    }

    /// Called by the frontend to set button state.
    func setKeyState(_ key: GBAKey, pressed: Bool) {
        if pressed {
            keyinput &= ~(1 << key.rawValue)
        } else {
            keyinput |= (1 << key.rawValue)
        }
        checkKeypadIRQ()
    }

    /// Check if keypad interrupt condition is met and fire IRQ if so.
    // MARK: - Save State

    func encodeState(_ enc: inout SaveStateEncoder) {
        enc.write(keyinput); enc.write(keycnt)
    }

    func decodeState(_ dec: inout SaveStateDecoder) throws {
        keyinput = try dec.readUInt16()
        keycnt = try dec.readUInt16()
    }

    private func checkKeypadIRQ() {
        guard keycnt & 0x4000 != 0 else { return } // IRQ enable

        let selectedKeys = keycnt & 0x03FF
        guard selectedKeys != 0 else { return }

        // Pressed keys (invert keyinput: 1=pressed)
        let pressedKeys = ~keyinput & 0x03FF
        let matched = pressedKeys & selectedKeys

        let isANDMode = keycnt & 0x8000 != 0

        let shouldFire: Bool
        if isANDMode {
            // AND mode: all selected keys must be pressed
            shouldFire = matched == selectedKeys
        } else {
            // OR mode: any selected key pressed
            shouldFire = matched != 0
        }

        if shouldFire {
            interrupts?.requestInterrupt(InterruptController.keypad)
        }
    }
}
