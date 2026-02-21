import Testing
@testable import GBAKit

@Suite("Cartridge")
struct CartridgeTests {

    /// Create a minimal ROM with a valid header area.
    private func makeROM(title: String = "TESTGAME", gameCode: String = "ATST",
                         makerCode: String = "01", extra: [UInt8] = []) -> [UInt8] {
        var rom = [UInt8](repeating: 0, count: 0xC0)
        // Game title at 0xA0 (12 bytes)
        for (i, c) in title.utf8.prefix(12).enumerated() {
            rom[0xA0 + i] = c
        }
        // Game code at 0xAC (4 bytes)
        for (i, c) in gameCode.utf8.prefix(4).enumerated() {
            rom[0xAC + i] = c
        }
        // Maker code at 0xB0 (2 bytes)
        for (i, c) in makerCode.utf8.prefix(2).enumerated() {
            rom[0xB0 + i] = c
        }
        // Header checksum at 0xBD
        rom[0xBD] = 0x42

        rom.append(contentsOf: extra)
        return rom
    }

    // MARK: - Header Parsing

    @Test("Parse game title from ROM header")
    func parseTitle() {
        let cart = Cartridge(rom: makeROM(title: "POKEMON RUBY"))
        #expect(cart.header.gameTitle == "POKEMON RUBY")
    }

    @Test("Parse game code from ROM header")
    func parseGameCode() {
        let cart = Cartridge(rom: makeROM(gameCode: "AXVE"))
        #expect(cart.header.gameCode == "AXVE")
    }

    @Test("Parse maker code from ROM header")
    func parseMakerCode() {
        let cart = Cartridge(rom: makeROM(makerCode: "01"))
        #expect(cart.header.makerCode == "01")
    }

    @Test("Header checksum read correctly")
    func headerChecksum() {
        let cart = Cartridge(rom: makeROM())
        #expect(cart.header.headerChecksum == 0x42)
    }

    // MARK: - Save Type Detection

    @Test("Detect SRAM from ROM content")
    func detectSRAM() {
        let sigBytes = Array("SRAM_Vnnn".utf8)
        let cart = Cartridge(rom: makeROM(extra: sigBytes))
        #expect(cart.saveType == .sram)
    }

    @Test("Detect Flash 64KB from ROM content")
    func detectFlash64() {
        let sigBytes = Array("FLASH_V123".utf8)
        let cart = Cartridge(rom: makeROM(extra: sigBytes))
        #expect(cart.saveType == .flash64)
    }

    @Test("Detect Flash 128KB from ROM content")
    func detectFlash128() {
        let sigBytes = Array("FLASH1M_V103".utf8)
        let cart = Cartridge(rom: makeROM(extra: sigBytes))
        #expect(cart.saveType == .flash128)
    }

    @Test("Detect EEPROM from ROM content")
    func detectEEPROM() {
        let sigBytes = Array("EEPROM_V124".utf8)
        let cart = Cartridge(rom: makeROM(extra: sigBytes))
        #expect(cart.saveType == .eeprom512)
    }

    @Test("No save type when no signature present")
    func noSaveType() {
        let cart = Cartridge(rom: makeROM())
        #expect(cart.saveType == .none)
    }

    // MARK: - ROM Access

    @Test("Read ROM bytes at various offsets")
    func romRead() {
        var rom = makeROM()
        rom.append(contentsOf: [0xDE, 0xAD, 0xBE, 0xEF])
        let cart = Cartridge(rom: rom)
        let offset = UInt32(0x08000000) + UInt32(rom.count - 4)
        #expect(cart.readROM8(offset) == 0xDE)
        #expect(cart.readROM16(offset) == 0xADDE)
        #expect(cart.readROM32(offset) == 0xEFBEADDE)
    }

    // MARK: - SRAM

    @Test("SRAM byte read/write round-trip")
    func sramReadWrite() {
        let sigBytes = Array("SRAM_V111".utf8)
        let cart = Cartridge(rom: makeROM(extra: sigBytes))
        cart.writeSave8(0x0E000100, 0x42)
        #expect(cart.readSave8(0x0E000100) == 0x42)
    }

    // MARK: - Flash

    @Test("Flash chip identification command sequence")
    func flashIdentify() {
        let sigBytes = Array("FLASH_V123".utf8)
        let cart = Cartridge(rom: makeROM(extra: sigBytes))

        // Enter ID mode
        cart.writeSave8(0x0E005555, 0xAA)
        cart.writeSave8(0x0E002AAA, 0x55)
        cart.writeSave8(0x0E005555, 0x90)

        // Read IDs
        let mfgID = cart.readSave8(0x0E000000)
        let devID = cart.readSave8(0x0E000001)
        #expect(mfgID == 0xC2) // Macronix
        #expect(devID == 0x09) // 64KB

        // Exit ID mode
        cart.writeSave8(0x0E005555, 0xAA)
        cart.writeSave8(0x0E002AAA, 0x55)
        cart.writeSave8(0x0E005555, 0xF0)

        #expect(cart.readSave8(0x0E000000) == 0xFF) // back to flash data
    }

    @Test("Flash byte program")
    func flashByteProgram() {
        let sigBytes = Array("FLASH_V123".utf8)
        let cart = Cartridge(rom: makeROM(extra: sigBytes))

        // Write byte command
        cart.writeSave8(0x0E005555, 0xAA)
        cart.writeSave8(0x0E002AAA, 0x55)
        cart.writeSave8(0x0E005555, 0xA0)
        cart.writeSave8(0x0E000042, 0x99) // write 0x99 at offset 0x42

        #expect(cart.readSave8(0x0E000042) == 0x99)
    }

    @Test("Flash sector erase")
    func flashSectorErase() {
        let sigBytes = Array("FLASH_V123".utf8)
        let cart = Cartridge(rom: makeROM(extra: sigBytes))

        // Program a byte first
        cart.writeSave8(0x0E005555, 0xAA)
        cart.writeSave8(0x0E002AAA, 0x55)
        cart.writeSave8(0x0E005555, 0xA0)
        cart.writeSave8(0x0E001000, 0xAB)
        #expect(cart.readSave8(0x0E001000) == 0xAB)

        // Erase sector at 0x1000
        cart.writeSave8(0x0E005555, 0xAA)
        cart.writeSave8(0x0E002AAA, 0x55)
        cart.writeSave8(0x0E005555, 0x80)
        cart.writeSave8(0x0E005555, 0xAA)
        cart.writeSave8(0x0E002AAA, 0x55)
        cart.writeSave8(0x0E001000, 0x30) // sector erase at 0x1000

        #expect(cart.readSave8(0x0E001000) == 0xFF) // erased
    }

    // MARK: - Save Export/Import

    @Test("Export and import SRAM save data")
    func sramExportImport() {
        let sigBytes = Array("SRAM_V111".utf8)
        let cart = Cartridge(rom: makeROM(extra: sigBytes))
        cart.writeSave8(0x0E000000, 0xAA)
        cart.writeSave8(0x0E000001, 0xBB)

        let exported = cart.exportSaveData()
        #expect(exported[0] == 0xAA)
        #expect(exported[1] == 0xBB)

        // Import into fresh cartridge
        let cart2 = Cartridge(rom: makeROM(extra: sigBytes))
        cart2.importSaveData(exported)
        #expect(cart2.readSave8(0x0E000000) == 0xAA)
        #expect(cart2.readSave8(0x0E000001) == 0xBB)
    }
}
