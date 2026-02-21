import Foundation

/// Binary save state format for the GBA emulator.
///
/// All multi-byte values are stored in little-endian order.
/// The format: [Magic][Version][Scheduler][CPU][Bus][PPU][APU][DMA][Timers][Interrupts][Keypad][Cartridge][IO Stubs]

// MARK: - Binary Encoder

struct SaveStateEncoder {
    private(set) var data = Data()

    mutating func write(_ value: UInt8) {
        data.append(value)
    }

    mutating func write(_ value: UInt16) {
        withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) }
    }

    mutating func write(_ value: UInt32) {
        withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) }
    }

    mutating func write(_ value: UInt64) {
        withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) }
    }

    mutating func write(_ value: Int16) { write(UInt16(bitPattern: value)) }
    mutating func write(_ value: Int32) { write(UInt32(bitPattern: value)) }
    mutating func write(_ value: Int)   { write(UInt64(bitPattern: Int64(value))) }
    mutating func write(_ value: Bool)  { data.append(value ? 1 : 0) }

    mutating func write(_ array: [UInt8])  { data.append(contentsOf: array) }
    mutating func write(_ array: [UInt16]) { for v in array { write(v) } }
    mutating func write(_ array: [UInt32]) { for v in array { write(v) } }
    mutating func write(_ array: [Int32])  { for v in array { write(v) } }

    mutating func writeRawMemory(_ ptr: UnsafeMutableRawPointer, count: Int) {
        data.append(UnsafeBufferPointer(
            start: ptr.assumingMemoryBound(to: UInt8.self), count: count))
    }
}

// MARK: - Binary Decoder

struct SaveStateDecoder {
    private let data: Data
    private var offset: Int = 0

    init(_ data: Data) { self.data = data }

    var bytesRemaining: Int { data.count - offset }

    mutating func readUInt8() throws -> UInt8 {
        guard offset < data.count else { throw SaveStateError.truncated }
        let v = data[data.startIndex + offset]; offset += 1; return v
    }

    mutating func readUInt16() throws -> UInt16 {
        guard offset + 2 <= data.count else { throw SaveStateError.truncated }
        let v = data.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: offset, as: UInt16.self) }
        offset += 2; return UInt16(littleEndian: v)
    }

    mutating func readUInt32() throws -> UInt32 {
        guard offset + 4 <= data.count else { throw SaveStateError.truncated }
        let v = data.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: offset, as: UInt32.self) }
        offset += 4; return UInt32(littleEndian: v)
    }

    mutating func readUInt64() throws -> UInt64 {
        guard offset + 8 <= data.count else { throw SaveStateError.truncated }
        let v = data.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: offset, as: UInt64.self) }
        offset += 8; return UInt64(littleEndian: v)
    }

    mutating func readInt16() throws -> Int16 { Int16(bitPattern: try readUInt16()) }
    mutating func readInt32() throws -> Int32 { Int32(bitPattern: try readUInt32()) }
    mutating func readInt() throws -> Int     { Int(Int64(bitPattern: try readUInt64())) }
    mutating func readBool() throws -> Bool   { try readUInt8() != 0 }

    mutating func readBytes(_ count: Int) throws -> [UInt8] {
        guard offset + count <= data.count else { throw SaveStateError.truncated }
        let bytes = Array(data[data.startIndex + offset ..< data.startIndex + offset + count])
        offset += count; return bytes
    }

    mutating func readUInt16Array(_ count: Int) throws -> [UInt16] {
        try (0..<count).map { _ in try readUInt16() }
    }

    mutating func readUInt32Array(_ count: Int) throws -> [UInt32] {
        try (0..<count).map { _ in try readUInt32() }
    }

    mutating func readInt32Array(_ count: Int) throws -> [Int32] {
        try (0..<count).map { _ in try readInt32() }
    }

    mutating func readRawMemory(into ptr: UnsafeMutableRawPointer, count: Int) throws {
        guard offset + count <= data.count else { throw SaveStateError.truncated }
        data.withUnsafeBytes { buf in
            ptr.copyMemory(from: buf.baseAddress! + offset, byteCount: count)
        }
        offset += count
    }
}

// MARK: - Errors

public enum SaveStateError: Error {
    case truncated
    case invalidMagic
    case versionMismatch
}

// MARK: - GBA Save/Load State

private let saveStateMagic: UInt32 = 0x47424153  // "GBAS"
private let saveStateVersion: UInt32 = 1

extension GBA {
    /// Capture the complete emulator state as a binary blob.
    public func saveState() -> Data {
        var enc = SaveStateEncoder()
        enc.write(saveStateMagic)
        enc.write(saveStateVersion)

        scheduler.encodeState(&enc)
        cpu.encodeState(&enc)
        bus.encodeState(&enc)
        ppu.encodeState(&enc)
        apu.encodeState(&enc)
        dma.encodeState(&enc)
        timers.encodeState(&enc)
        interrupts.encodeState(&enc)
        keypad.encodeState(&enc)
        cartridge.encodeState(&enc)
        io.encodeState(&enc)

        return enc.data
    }

    /// Restore the emulator to a previously captured state.
    public func loadState(_ data: Data) throws {
        var dec = SaveStateDecoder(data)
        let magic = try dec.readUInt32()
        guard magic == saveStateMagic else { throw SaveStateError.invalidMagic }
        let version = try dec.readUInt32()
        guard version == saveStateVersion else { throw SaveStateError.versionMismatch }

        try scheduler.decodeState(&dec)
        try cpu.decodeState(&dec)
        try bus.decodeState(&dec)
        try ppu.decodeState(&dec)
        try apu.decodeState(&dec)
        try dma.decodeState(&dec)
        try timers.decodeState(&dec)
        try interrupts.decodeState(&dec)
        try keypad.decodeState(&dec)
        try cartridge.decodeState(&dec)
        try io.decodeState(&dec)
    }
}
