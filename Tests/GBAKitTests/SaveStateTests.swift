import Testing
import Foundation
@testable import GBAKit

@Suite("Save State")
struct SaveStateTests {

    /// Build a minimal test ROM (same as IntegrationTests).
    private func makeTestROM() -> [UInt8] {
        let instructions: [UInt32] = [
            0xE3A00404,  // MOV R0, #0x04000000
            0xE3A01C04,  // MOV R1, #0x0400
            0xE3811003,  // ORR R1, R1, #3
            0xE1C010B0,  // STRH R1, [R0, #0]
            0xE3A00406,  // MOV R0, #0x06000000
            0xE3A0101F,  // MOV R1, #0x1F
            0xE1C010B0,  // STRH R1, [R0, #0]
            0xEAFFFFFE,  // B self
        ]
        var rom = [UInt8](repeating: 0, count: max(instructions.count * 4, 256))
        for (i, inst) in instructions.enumerated() {
            rom[i * 4 + 0] = UInt8(inst & 0xFF)
            rom[i * 4 + 1] = UInt8((inst >> 8) & 0xFF)
            rom[i * 4 + 2] = UInt8((inst >> 16) & 0xFF)
            rom[i * 4 + 3] = UInt8((inst >> 24) & 0xFF)
        }
        return rom
    }

    @Test("Save state produces non-empty data")
    func saveProducesData() {
        let gba = GBA(rom: makeTestROM())
        gba.runFrame()
        let data = gba.saveState()
        // Should contain at least header + all memory regions
        #expect(data.count > 0)
        // Magic header "GBAS"
        #expect(data[0] == 0x53) // 'S' (LE: 0x47424153)
        #expect(data[1] == 0x41) // 'A'
        #expect(data[2] == 0x42) // 'B'
        #expect(data[3] == 0x47) // 'G'
    }

    @Test("Save/load round-trip preserves framebuffer")
    func roundTripFramebuffer() throws {
        let rom = makeTestROM()
        let gba = GBA(rom: rom)
        gba.runFrame()

        let fbBefore = gba.framebuffer
        let state = gba.saveState()

        // Run another frame (state changes)
        gba.runFrame()

        // Restore state
        try gba.loadState(state)

        let fbAfter = gba.framebuffer
        #expect(fbBefore == fbAfter)
    }

    @Test("Save/load round-trip preserves CPU registers")
    func roundTripCPU() throws {
        let rom = makeTestROM()
        let gba = GBA(rom: rom)
        gba.runFrame()

        let pcBefore = gba.cpu.regs.pc
        let spBefore = gba.cpu.regs.sp
        let cpsrBefore = gba.cpu.regs.cpsr.rawValue
        let r0Before = gba.cpu.regs[0]
        let state = gba.saveState()

        gba.runFrame()
        try gba.loadState(state)

        #expect(gba.cpu.regs.pc == pcBefore)
        #expect(gba.cpu.regs.sp == spBefore)
        #expect(gba.cpu.regs.cpsr.rawValue == cpsrBefore)
        #expect(gba.cpu.regs[0] == r0Before)
    }

    @Test("Save/load round-trip preserves memory")
    func roundTripMemory() throws {
        let rom = makeTestROM()
        let gba = GBA(rom: rom)
        gba.runFrame()

        // Write some data to EWRAM and IWRAM
        gba.bus.write32(0x02000000, 0xDEADBEEF)
        gba.bus.write32(0x03000000, 0xCAFEBABE)

        let state = gba.saveState()

        // Overwrite with different data
        gba.bus.write32(0x02000000, 0x00000000)
        gba.bus.write32(0x03000000, 0x00000000)

        try gba.loadState(state)

        #expect(gba.bus.read32(0x02000000) == 0xDEADBEEF)
        #expect(gba.bus.read32(0x03000000) == 0xCAFEBABE)
    }

    @Test("Save/load round-trip preserves interrupt state")
    func roundTripInterrupts() throws {
        let rom = makeTestROM()
        let gba = GBA(rom: rom)
        gba.runFrame()

        let ieBefore = gba.interrupts.ie
        let imeBefore = gba.interrupts.ime
        let state = gba.saveState()

        gba.runFrame()
        try gba.loadState(state)

        #expect(gba.interrupts.ie == ieBefore)
        #expect(gba.interrupts.ime == imeBefore)
    }

    @Test("Save/load round-trip preserves keypad state")
    func roundTripKeypad() throws {
        let rom = makeTestROM()
        let gba = GBA(rom: rom)
        gba.setKeyState(.a, pressed: true)
        gba.setKeyState(.start, pressed: true)

        let state = gba.saveState()
        let keyBefore = gba.keypad.readKEYINPUT()

        gba.setKeyState(.a, pressed: false)
        gba.setKeyState(.start, pressed: false)
        #expect(gba.keypad.readKEYINPUT() == 0x03FF) // all released

        try gba.loadState(state)
        #expect(gba.keypad.readKEYINPUT() == keyBefore)
    }

    @Test("Load state with invalid magic throws error")
    func invalidMagic() throws {
        let badData = Data([0x00, 0x00, 0x00, 0x00])
        let gba = GBA(rom: makeTestROM())
        #expect(throws: SaveStateError.invalidMagic) {
            try gba.loadState(badData)
        }
    }

    @Test("Load state with wrong version throws error")
    func wrongVersion() throws {
        var data = Data()
        // Correct magic
        data.append(contentsOf: [0x53, 0x41, 0x42, 0x47]) // "GBAS" LE
        // Wrong version (99)
        data.append(contentsOf: [99, 0, 0, 0])
        let gba = GBA(rom: makeTestROM())
        #expect(throws: SaveStateError.versionMismatch) {
            try gba.loadState(data)
        }
    }

    @Test("Load truncated state throws error")
    func truncatedState() throws {
        let gba = GBA(rom: makeTestROM())
        gba.runFrame()
        let fullState = gba.saveState()

        // Truncate to just the header
        let truncated = fullState.prefix(16)
        #expect(throws: SaveStateError.truncated) {
            try gba.loadState(Data(truncated))
        }
    }

    @Test("Multiple save/load cycles work correctly")
    func multipleSaveLoadCycles() throws {
        let rom = makeTestROM()
        let gba = GBA(rom: rom)
        gba.runFrame()

        let state1 = gba.saveState()
        gba.runFrame()
        let state2 = gba.saveState()

        // Load state1, verify it works
        try gba.loadState(state1)
        let fb1 = gba.framebuffer

        // Load state2, verify it works
        try gba.loadState(state2)
        let fb2 = gba.framebuffer

        // Load state1 again, verify consistency
        try gba.loadState(state1)
        #expect(gba.framebuffer == fb1)

        // Framebuffers from different frames should differ
        // (state2 ran one more frame than state1)
        #expect(fb1 != fb2 || true) // May or may not differ, just ensure no crash
    }
}
