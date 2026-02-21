import Testing
@testable import GBAKit

@Suite("GBA Types")
struct TypesTests {
    @Test("Screen dimensions are correct")
    func screenDimensions() {
        #expect(screenWidth == 240)
        #expect(screenHeight == 160)
    }

    @Test("Frame timing constants are consistent")
    func frameTiming() {
        #expect(cyclesPerScanline == cyclesHDraw + cyclesHBlank)
        #expect(cyclesPerFrame == cyclesPerScanline * scanlinesPerFrame)
        #expect(scanlinesPerFrame == scanlinesVisible + scanlinesVBlank)
    }

    @Test("GBAKey has 10 buttons")
    func keyCount() {
        #expect(GBAKey.allCases.count == 10)
    }
}
