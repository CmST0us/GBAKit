import Testing
@testable import GBAKit

@Suite("System Integration")
struct IntegrationTests {

    /// Build a minimal GBA ROM (ARM mode) that:
    /// 1. Writes DISPCNT = 0x0403 (Mode 3, BG2 on)
    /// 2. Writes pixel 0x001F (red in BGR555) at VRAM address 0x06000000 (pixel 0,0)
    /// 3. Enters an infinite loop
    private func makeTestROM() -> [UInt8] {
        // ARM machine code (little-endian):
        let instructions: [UInt32] = [
            0xE3A00404,  // MOV R0, #0x04000000
            0xE3A01C04,  // MOV R1, #0x0400
            0xE3811003,  // ORR R1, R1, #3       → R1 = 0x0403
            0xE1C010B0,  // STRH R1, [R0, #0]    → DISPCNT = 0x0403
            0xE3A00406,  // MOV R0, #0x06000000
            0xE3A0101F,  // MOV R1, #0x1F         (red)
            0xE1C010B0,  // STRH R1, [R0, #0]    → VRAM[0] = 0x001F
            0xEAFFFFFE,  // B self                 (infinite loop)
        ]

        // Convert to byte array, pad to 256 bytes minimum
        var rom = [UInt8](repeating: 0, count: max(instructions.count * 4, 256))
        for (i, inst) in instructions.enumerated() {
            rom[i * 4 + 0] = UInt8(inst & 0xFF)
            rom[i * 4 + 1] = UInt8((inst >> 8) & 0xFF)
            rom[i * 4 + 2] = UInt8((inst >> 16) & 0xFF)
            rom[i * 4 + 3] = UInt8((inst >> 24) & 0xFF)
        }
        return rom
    }

    @Test("Boot minimal ROM to first frame without crash")
    func bootToFirstFrame() {
        let rom = makeTestROM()
        let gba = GBA(rom: rom)
        gba.runFrame()

        // Should have a valid framebuffer
        #expect(gba.framebuffer.count == screenWidth * screenHeight)
    }

    @Test("Mode 3 ROM writes red pixel at (0,0)")
    func mode3RedPixel() {
        let rom = makeTestROM()
        let gba = GBA(rom: rom)
        gba.runFrame()

        // BGR555 0x001F → red=31, green=0, blue=0
        // RGBA8888: R = 31<<3 = 0xF8, G = 0, B = 0, A = 0xFF
        let expectedRGBA: UInt32 = 0xFF0000F8
        let fb = gba.framebuffer
        #expect(fb[0] == expectedRGBA)
    }

    @Test("Keypad state propagates through GBA")
    func keypadAPI() {
        let rom = makeTestROM()
        let gba = GBA(rom: rom)
        gba.setKeyState(.a, pressed: true)
        #expect(gba.keypad.readKEYINPUT() == 0x03FE)
    }

    @Test("Audio samples available after one frame")
    func audioAfterFrame() {
        let rom = makeTestROM()
        let gba = GBA(rom: rom)
        gba.runFrame()
        // Should be able to read some audio samples (even if silence)
        let samples = gba.readAudioSamples(maxCount: 1024)
        // At 32768 Hz, one frame ≈ 560 samples, stereo = 1120 Int16 values
        #expect(samples.count > 0)
    }

    @Test("Save data export/import round-trip")
    func saveDataRoundTrip() {
        let rom = makeTestROM()
        let gba = GBA(rom: rom)
        let data = gba.exportSaveData()
        gba.importSaveData(data)
        // No crash = pass
    }
}
