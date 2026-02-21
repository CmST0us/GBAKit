import Testing
@testable import GBAKit

@Suite("Keypad Input")
struct KeypadTests {

    private func makeKeypad() -> (Keypad, InterruptController) {
        let interrupts = InterruptController()
        let keypad = Keypad()
        keypad.interrupts = interrupts
        return (keypad, interrupts)
    }

    @Test("KEYINPUT default all released (0x03FF)")
    func defaultState() {
        let (keypad, _) = makeKeypad()
        #expect(keypad.readKEYINPUT() == 0x03FF)
    }

    @Test("Pressing A clears bit 0")
    func pressA() {
        let (keypad, _) = makeKeypad()
        keypad.setKeyState(.a, pressed: true)
        #expect(keypad.readKEYINPUT() == 0x03FE)
    }

    @Test("Releasing A sets bit 0")
    func releaseA() {
        let (keypad, _) = makeKeypad()
        keypad.setKeyState(.a, pressed: true)
        keypad.setKeyState(.a, pressed: false)
        #expect(keypad.readKEYINPUT() == 0x03FF)
    }

    @Test("Multiple buttons pressed simultaneously")
    func multipleButtons() {
        let (keypad, _) = makeKeypad()
        keypad.setKeyState(.a, pressed: true)
        keypad.setKeyState(.b, pressed: true)
        keypad.setKeyState(.start, pressed: true)
        // bits 0,1,3 clear → 0x03FF & ~0x000B = 0x03F4
        #expect(keypad.readKEYINPUT() == 0x03F4)
    }

    // MARK: - Keypad IRQ (OR mode)

    @Test("OR mode IRQ fires when any selected key pressed")
    func orModeIRQ() {
        let (keypad, interrupts) = makeKeypad()
        // Enable IRQ, OR mode, select A and B
        keypad.writeKEYCNT(0x4003) // IRQ enable + keys A,B
        keypad.setKeyState(.a, pressed: true)
        #expect(interrupts.interruptFlags & InterruptController.keypad != 0)
    }

    @Test("OR mode IRQ does not fire if unselected key pressed")
    func orModeNoIRQ() {
        let (keypad, interrupts) = makeKeypad()
        keypad.writeKEYCNT(0x4001) // IRQ enable + key A only
        keypad.setKeyState(.b, pressed: true) // B not selected
        #expect(interrupts.interruptFlags & InterruptController.keypad == 0)
    }

    // MARK: - Keypad IRQ (AND mode)

    @Test("AND mode IRQ fires only when all selected keys pressed")
    func andModeIRQ() {
        let (keypad, interrupts) = makeKeypad()
        // Enable IRQ, AND mode, select A + B
        keypad.writeKEYCNT(0xC003) // bit 15=AND, bit 14=IRQ, bits 0-1=A,B

        keypad.setKeyState(.a, pressed: true)
        #expect(interrupts.interruptFlags & InterruptController.keypad == 0) // only A

        keypad.setKeyState(.b, pressed: true)
        #expect(interrupts.interruptFlags & InterruptController.keypad != 0) // both
    }

    @Test("KEYCNT register read/write")
    func keycntReadWrite() {
        let (keypad, _) = makeKeypad()
        keypad.writeKEYCNT(0xC00F)
        #expect(keypad.readKEYCNT() == 0xC00F)
    }
}
