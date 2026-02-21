// MARK: - GBA Constants

/// GBA CPU clock speed: 16.78 MHz (2^24 cycles per second)
public let cpuClockSpeed: UInt32 = 16_777_216

/// Screen dimensions
public let screenWidth: Int = 240
public let screenHeight: Int = 160

/// Cycles per scanline: 1232 (960 HDraw + 272 HBlank)
let cyclesPerScanline: UInt32 = 1232

/// HDraw cycles within a scanline
let cyclesHDraw: UInt32 = 960

/// HBlank cycles within a scanline
let cyclesHBlank: UInt32 = 272

/// Total scanlines per frame: 228 (160 visible + 68 VBlank)
let scanlinesPerFrame: UInt32 = 228

/// Visible scanlines
let scanlinesVisible: UInt32 = 160

/// VBlank scanlines
let scanlinesVBlank: UInt32 = 68

/// Total cycles per frame
let cyclesPerFrame: UInt32 = 280_896

// MARK: - Memory Region Sizes

let biosSize: Int     = 0x4000     // 16 KB
let ewramSize: Int    = 0x40000    // 256 KB
let iwramSize: Int    = 0x8000     // 32 KB
let paletteSize: Int  = 0x400      // 1 KB
let vramSize: Int     = 0x18000    // 96 KB
let oamSize: Int      = 0x400      // 1 KB

// MARK: - GBA Key

/// Represents the 10 GBA buttons.
public enum GBAKey: UInt8, CaseIterable, Sendable {
    case a      = 0
    case b      = 1
    case select = 2
    case start  = 3
    case right  = 4
    case left   = 5
    case up     = 6
    case down   = 7
    case r      = 8
    case l      = 9
}
