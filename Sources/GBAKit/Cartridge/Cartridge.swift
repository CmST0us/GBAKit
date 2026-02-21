import Foundation

/// Handles ROM loading, header parsing, save type detection, and save memory.
///
/// Supports SRAM (32KB), Flash (64KB/128KB), and EEPROM (512B/8KB) save types.
/// The save type is auto-detected by scanning the ROM for signature strings.
final class Cartridge {

    // MARK: - Save Types

    enum SaveType {
        case none
        case sram           // 32KB
        case flash64        // 64KB
        case flash128       // 128KB (with bank switching)
        case eeprom512      // 512 bytes (6-bit addressing)
        case eeprom8k       // 8KB (14-bit addressing)
    }

    // MARK: - ROM Data

    private var rom: [UInt8]

    // MARK: - Header Info

    struct Header {
        var gameTitle: String = ""
        var gameCode: String = ""
        var makerCode: String = ""
        var headerChecksum: UInt8 = 0
    }

    private(set) var header = Header()

    // MARK: - Save State

    private(set) var saveType: SaveType = .none

    /// SRAM: 32KB byte-addressable.
    private var sram = [UInt8](repeating: 0, count: 0x8000)

    /// Flash: 64KB or 128KB, with command state machine.
    private var flash = [UInt8](repeating: 0xFF, count: 0x20000) // 128KB max
    private var flashState: FlashState = .ready
    private var flashIDMode = false
    private var flashBank: Int = 0
    private var flashSize: Int = 0x10000 // default 64KB

    // Flash chip IDs (Sanyo 128KB by default)
    private var flashManufacturerID: UInt8 = 0x62  // Sanyo
    private var flashDeviceID: UInt8 = 0x13        // 128KB

    /// EEPROM: 512B or 8KB, serial protocol.
    private var eeprom = [UInt8](repeating: 0xFF, count: 0x2000) // 8KB max
    private var eepromSize: Int = 512
    private var eepromBitsReceived: Int = 0
    private var eepromBitsBuffer: UInt64 = 0
    private var eepromState: EEPROMState = .idle
    private var eepromReadBuffer: UInt64 = 0
    private var eepromReadBitsRemaining: Int = 0
    private var eepromAddress: Int = 0

    // MARK: - Flash State Machine

    enum FlashState {
        case ready
        case cmd1       // 0xAA written to 0x5555
        case cmd2       // 0x55 written to 0x2AAA
        case erase      // 0x80 sent, waiting for sector erase
        case erase1     // 0xAA written during erase sequence
        case erase2     // 0x55 written during erase sequence
        case write      // single byte program mode
        case bankSwitch // waiting for bank number
    }

    // MARK: - EEPROM State Machine

    enum EEPROMState {
        case idle
        case readAddress
        case readData
        case writeAddress
        case writeData
    }

    // MARK: - Init

    init(rom: [UInt8]) {
        self.rom = rom
        if rom.count >= 0xC0 {
            parseHeader()
        }
        detectSaveType()
    }

    // MARK: - Header Parsing

    private func parseHeader() {
        // Game title: 12 bytes at offset 0xA0
        header.gameTitle = extractASCII(offset: 0xA0, length: 12)

        // Game code: 4 bytes at offset 0xAC
        header.gameCode = extractASCII(offset: 0xAC, length: 4)

        // Maker code: 2 bytes at offset 0xB0
        header.makerCode = extractASCII(offset: 0xB0, length: 2)

        // Header checksum: byte at offset 0xBD
        header.headerChecksum = rom[0xBD]
    }

    private func extractASCII(offset: Int, length: Int) -> String {
        guard offset + length <= rom.count else { return "" }
        let bytes = rom[offset..<(offset + length)]
        return String(bytes.map { Character(UnicodeScalar($0)) }).trimmingCharacters(in: .controlCharacters)
    }

    // MARK: - Save Type Detection

    private func detectSaveType() {
        let signatures: [(String, SaveType)] = [
            ("EEPROM_V",   .eeprom512),
            ("SRAM_V",     .sram),
            ("FLASH1M_V",  .flash128),
            ("FLASH512_V", .flash64),
            ("FLASH_V",    .flash64),
        ]

        for (sig, type) in signatures {
            if containsString(sig) {
                saveType = type
                configureSaveType(type)
                return
            }
        }

        saveType = .none
    }

    private func containsString(_ target: String) -> Bool {
        let targetBytes = Array(target.utf8)
        guard rom.count >= targetBytes.count else { return false }
        // Scan ROM in 4-byte aligned steps for efficiency
        for i in stride(from: 0, to: rom.count - targetBytes.count, by: 4) {
            if rom[i] == targetBytes[0] {
                var match = true
                for j in 1..<targetBytes.count {
                    if i + j >= rom.count || rom[i + j] != targetBytes[j] {
                        match = false
                        break
                    }
                }
                if match { return true }
            }
        }
        return false
    }

    private func configureSaveType(_ type: SaveType) {
        switch type {
        case .flash128:
            flashSize = 0x20000
            flashManufacturerID = 0x62 // Sanyo
            flashDeviceID = 0x13
        case .flash64:
            flashSize = 0x10000
            flashManufacturerID = 0xC2 // Macronix
            flashDeviceID = 0x09
        case .eeprom8k:
            eepromSize = 0x2000
        case .eeprom512:
            eepromSize = 512
        default:
            break
        }
    }

    // MARK: - ROM Access

    func readROM8(_ address: UInt32) -> UInt8 {
        let offset = Int(address & 0x01FFFFFF)
        guard offset < rom.count else { return 0 }
        return rom[offset]
    }

    func readROM16(_ address: UInt32) -> UInt16 {
        let offset = Int(address & 0x01FFFFFE)
        guard offset + 1 < rom.count else {
            // EEPROM check: accesses at the end of ROM space
            if saveType == .eeprom512 || saveType == .eeprom8k {
                return readEEPROM()
            }
            return 0
        }
        return UInt16(rom[offset]) | (UInt16(rom[offset + 1]) << 8)
    }

    func readROM32(_ address: UInt32) -> UInt32 {
        let offset = Int(address & 0x01FFFFFC)
        guard offset + 3 < rom.count else { return 0 }
        return UInt32(rom[offset])
             | (UInt32(rom[offset + 1]) << 8)
             | (UInt32(rom[offset + 2]) << 16)
             | (UInt32(rom[offset + 3]) << 24)
    }

    // MARK: - Save Access (0x0E000000)

    func readSave8(_ address: UInt32) -> UInt8 {
        switch saveType {
        case .sram:
            return sram[Int(address & 0x7FFF)]
        case .flash64, .flash128:
            return readFlash8(address)
        default:
            return 0
        }
    }

    func writeSave8(_ address: UInt32, _ value: UInt8) {
        switch saveType {
        case .sram:
            sram[Int(address & 0x7FFF)] = value
        case .flash64, .flash128:
            writeFlash8(address, value)
        default:
            break
        }
    }

    // MARK: - Flash Memory

    private func readFlash8(_ address: UInt32) -> UInt8 {
        let offset = Int(address & 0xFFFF)

        if flashIDMode {
            if offset == 0 { return flashManufacturerID }
            if offset == 1 { return flashDeviceID }
            return 0
        }

        let fullOffset = flashBank * 0x10000 + offset
        guard fullOffset < flash.count else { return 0 }
        return flash[fullOffset]
    }

    private func writeFlash8(_ address: UInt32, _ value: UInt8) {
        let offset = Int(address & 0xFFFF)

        switch flashState {
        case .ready:
            if offset == 0x5555 && value == 0xAA {
                flashState = .cmd1
            }
        case .cmd1:
            if offset == 0x2AAA && value == 0x55 {
                flashState = .cmd2
            } else {
                flashState = .ready
            }
        case .cmd2:
            if offset == 0x5555 {
                switch value {
                case 0x90: // Enter ID mode
                    flashIDMode = true
                    flashState = .ready
                case 0xF0: // Terminate ID mode
                    flashIDMode = false
                    flashState = .ready
                case 0x80: // Erase command
                    flashState = .erase
                case 0xA0: // Byte program
                    flashState = .write
                case 0xB0: // Bank switch (128KB only)
                    if flashSize > 0x10000 {
                        flashState = .bankSwitch
                    } else {
                        flashState = .ready
                    }
                default:
                    flashState = .ready
                }
            } else {
                flashState = .ready
            }
        case .erase:
            if offset == 0x5555 && value == 0xAA {
                flashState = .erase1
            } else {
                flashState = .ready
            }
        case .erase1:
            if offset == 0x2AAA && value == 0x55 {
                flashState = .erase2
            } else {
                flashState = .ready
            }
        case .erase2:
            if offset == 0x5555 && value == 0x10 {
                // Full chip erase
                flash.withUnsafeMutableBufferPointer { $0.update(repeating: 0xFF) }
                flashState = .ready
            } else if value == 0x30 {
                // Sector erase: 4KB sector
                let sectorBase = flashBank * 0x10000 + (offset & 0xF000)
                for i in 0..<0x1000 {
                    let addr = sectorBase + i
                    if addr < flash.count {
                        flash[addr] = 0xFF
                    }
                }
                flashState = .ready
            } else {
                flashState = .ready
            }
        case .write:
            // Single byte program
            let fullOffset = flashBank * 0x10000 + offset
            if fullOffset < flash.count {
                flash[fullOffset] = value
            }
            flashState = .ready
        case .bankSwitch:
            if offset == 0 {
                flashBank = Int(value & 1)
            }
            flashState = .ready
        }
    }

    // MARK: - EEPROM

    /// Write bit to EEPROM (via DMA, 16-bit write where bit 0 is data).
    func writeEEPROM(_ value: UInt16) {
        let bit = value & 1

        switch eepromState {
        case .idle:
            eepromBitsReceived = 1
            eepromBitsBuffer = UInt64(bit)
            if bit == 1 {
                // First bit is always 1, next bit determines read(1) or write(0)
                eepromState = .readAddress
            }
        case .readAddress:
            eepromBitsBuffer = (eepromBitsBuffer << 1) | UInt64(bit)
            eepromBitsReceived += 1

            if eepromBitsReceived == 2 {
                // Second bit: 1=read, 0=write
                if eepromBitsBuffer & 1 == 1 {
                    eepromState = .readAddress
                } else {
                    eepromState = .writeAddress
                }
                eepromBitsBuffer = 0
                eepromBitsReceived = 0
            } else {
                let addrBits = eepromSize > 512 ? 14 : 6
                if eepromBitsReceived == addrBits + 2 {
                    // Address complete
                    eepromAddress = Int(eepromBitsBuffer >> 0) & ((1 << addrBits) - 1)

                    // Load 64 bits for read
                    let byteAddr = eepromAddress * 8
                    eepromReadBuffer = 0
                    for i in 0..<8 {
                        let addr = byteAddr + i
                        let byte = addr < eepromSize ? eeprom[addr] : 0xFF
                        eepromReadBuffer |= UInt64(byte) << (56 - i * 8)
                    }
                    eepromReadBitsRemaining = 68 // 4 dummy + 64 data
                    eepromState = .readData
                    eepromBitsReceived = 0
                }
            }
        case .writeAddress:
            eepromBitsBuffer = (eepromBitsBuffer << 1) | UInt64(bit)
            eepromBitsReceived += 1

            let addrBits = eepromSize > 512 ? 14 : 6
            if eepromBitsReceived == addrBits {
                eepromAddress = Int(eepromBitsBuffer) & ((1 << addrBits) - 1)
                eepromBitsBuffer = 0
                eepromBitsReceived = 0
                eepromState = .writeData
            }
        case .writeData:
            eepromBitsBuffer = (eepromBitsBuffer << 1) | UInt64(bit)
            eepromBitsReceived += 1

            if eepromBitsReceived == 64 {
                // Write 8 bytes to EEPROM
                let byteAddr = eepromAddress * 8
                for i in 0..<8 {
                    let byte = UInt8((eepromBitsBuffer >> (56 - i * 8)) & 0xFF)
                    let addr = byteAddr + i
                    if addr < eepromSize {
                        eeprom[addr] = byte
                    }
                }
                eepromBitsReceived = 0
                eepromState = .idle
            }
        case .readData:
            // Writes during read are ignored
            break
        }
    }

    /// Read bit from EEPROM (returns 1 bit in bit 0 of UInt16).
    func readEEPROM() -> UInt16 {
        guard eepromState == .readData else { return 1 }

        if eepromReadBitsRemaining > 64 {
            // Dummy bits (first 4)
            eepromReadBitsRemaining -= 1
            return 0
        }

        if eepromReadBitsRemaining > 0 {
            eepromReadBitsRemaining -= 1
            let bit = (eepromReadBuffer >> eepromReadBitsRemaining) & 1
            if eepromReadBitsRemaining == 0 {
                eepromState = .idle
            }
            return UInt16(bit)
        }

        eepromState = .idle
        return 1
    }

    // MARK: - Save Data Export/Import

    func exportSaveData() -> [UInt8] {
        switch saveType {
        case .sram:
            return sram
        case .flash64:
            return Array(flash[0..<0x10000])
        case .flash128:
            return flash
        case .eeprom512:
            return Array(eeprom[0..<512])
        case .eeprom8k:
            return eeprom
        case .none:
            return []
        }
    }

    func importSaveData(_ data: [UInt8]) {
        switch saveType {
        case .sram:
            let count = min(data.count, sram.count)
            sram.replaceSubrange(0..<count, with: data[0..<count])
        case .flash64:
            let count = min(data.count, 0x10000)
            flash.replaceSubrange(0..<count, with: data[0..<count])
        case .flash128:
            let count = min(data.count, flash.count)
            flash.replaceSubrange(0..<count, with: data[0..<count])
        case .eeprom512:
            let count = min(data.count, 512)
            eeprom.replaceSubrange(0..<count, with: data[0..<count])
        case .eeprom8k:
            let count = min(data.count, eeprom.count)
            eeprom.replaceSubrange(0..<count, with: data[0..<count])
        case .none:
            break
        }
    }

    // MARK: - Save State

    func encodeState(_ enc: inout SaveStateEncoder) {
        // Flash
        enc.write(flash)
        enc.write(UInt8(flashStateOrdinal(flashState)))
        enc.write(flashIDMode)
        enc.write(flashBank)
        // EEPROM
        enc.write(eeprom)
        enc.write(eepromBitsReceived)
        enc.write(eepromBitsBuffer)
        enc.write(UInt8(eepromStateOrdinal(eepromState)))
        enc.write(eepromReadBuffer)
        enc.write(eepromReadBitsRemaining)
        enc.write(eepromAddress)
        // SRAM
        enc.write(sram)
    }

    func decodeState(_ dec: inout SaveStateDecoder) throws {
        flash = try dec.readBytes(0x20000)
        flashState = flashStateFromOrdinal(Int(try dec.readUInt8()))
        flashIDMode = try dec.readBool()
        flashBank = try dec.readInt()
        eeprom = try dec.readBytes(0x2000)
        eepromBitsReceived = try dec.readInt()
        eepromBitsBuffer = try dec.readUInt64()
        eepromState = eepromStateFromOrdinal(Int(try dec.readUInt8()))
        eepromReadBuffer = try dec.readUInt64()
        eepromReadBitsRemaining = try dec.readInt()
        eepromAddress = try dec.readInt()
        sram = try dec.readBytes(0x8000)
    }

    private func flashStateOrdinal(_ s: FlashState) -> Int {
        switch s {
        case .ready: return 0; case .cmd1: return 1; case .cmd2: return 2
        case .erase: return 3; case .erase1: return 4; case .erase2: return 5
        case .write: return 6; case .bankSwitch: return 7
        }
    }

    private func flashStateFromOrdinal(_ n: Int) -> FlashState {
        switch n {
        case 1: return .cmd1; case 2: return .cmd2; case 3: return .erase
        case 4: return .erase1; case 5: return .erase2; case 6: return .write
        case 7: return .bankSwitch; default: return .ready
        }
    }

    private func eepromStateOrdinal(_ s: EEPROMState) -> Int {
        switch s {
        case .idle: return 0; case .readAddress: return 1
        case .readData: return 2; case .writeAddress: return 3
        case .writeData: return 4
        }
    }

    private func eepromStateFromOrdinal(_ n: Int) -> EEPROMState {
        switch n {
        case 1: return .readAddress; case 2: return .readData
        case 3: return .writeAddress; case 4: return .writeData
        default: return .idle
        }
    }
}
