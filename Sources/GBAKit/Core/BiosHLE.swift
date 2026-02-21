import Foundation

/// High-level emulation of common GBA BIOS functions.
///
/// When no BIOS ROM is loaded, SWI calls are intercepted and handled here.
/// This covers the most commonly used BIOS functions needed for game compatibility.
enum BiosHLE {

    static func handle(cpu: ARM7TDMI, comment: UInt8) {
        switch comment {
        case 0x00: softReset(cpu)
        case 0x01: registerRamReset(cpu)
        case 0x02: halt(cpu)
        case 0x03: stop(cpu)
        case 0x04: intrWait(cpu)
        case 0x05: vblankIntrWait(cpu)
        case 0x06: div(cpu)
        case 0x07: divArm(cpu)
        case 0x08: sqrt(cpu)
        case 0x09: arcTan(cpu)
        case 0x0A: arcTan2(cpu)
        case 0x0B: cpuSet(cpu)
        case 0x0C: cpuFastSet(cpu)
        case 0x0D: biosChecksum(cpu)
        case 0x0E: bgAffineSet(cpu)
        case 0x0F: objAffineSet(cpu)
        case 0x11: lz77UnComp(cpu)
        case 0x12: lz77UnComp(cpu) // LZ77UnCompWram — same algorithm, buffer approach handles VRAM too
        case 0x14: rlUnComp(cpu)
        default:
            break
        }
    }

    // MARK: - Reset Functions

    private static func softReset(_ cpu: ARM7TDMI) {
        // Return to ROM entry
        cpu.regs.switchMode(to: .system)
        cpu.regs.sp = 0x03007F00
        cpu.regs.switchMode(to: .irq)
        cpu.regs.sp = 0x03007FA0
        cpu.regs.switchMode(to: .supervisor)
        cpu.regs.sp = 0x03007FE0
        cpu.regs.switchMode(to: .system)

        let flag = cpu.bus.read8(0x03007FFA)
        cpu.regs.pc = flag == 0 ? 0x08000000 : 0x02000000
        cpu.regs.cpsr.t = false
        cpu.flushPipeline()
    }

    private static func registerRamReset(_ cpu: ARM7TDMI) {
        let flags = cpu.regs[0]
        if flags & 0x01 != 0 { clearMemory(cpu.bus, base: 0x02000000, size: 0x40000) }
        if flags & 0x02 != 0 { clearMemory(cpu.bus, base: 0x03000000, size: 0x7E00) }
        if flags & 0x04 != 0 { clearMemory(cpu.bus, base: 0x05000000, size: 0x400) }
        if flags & 0x08 != 0 { clearMemory(cpu.bus, base: 0x06000000, size: 0x18000) }
        if flags & 0x10 != 0 { clearMemory(cpu.bus, base: 0x07000000, size: 0x400) }
    }

    private static func clearMemory(_ bus: Bus, base: UInt32, size: Int) {
        for i in stride(from: 0, to: size, by: 4) {
            bus.write32(base + UInt32(i), 0)
        }
    }

    // MARK: - Halt / Stop

    private static func halt(_ cpu: ARM7TDMI) {
        cpu.interrupts?.requestHalt()
    }

    private static func stop(_ cpu: ARM7TDMI) {
        cpu.interrupts?.requestHalt()
    }

    // MARK: - Interrupt Wait

    private static func intrWait(_ cpu: ARM7TDMI) {
        // R0: if 1, clear existing IF flags first (wait for NEXT occurrence)
        // R1: interrupt flags to wait for
        guard let ints = cpu.interrupts else { return }
        let mask = UInt16(cpu.regs[1] & 0x3FFF)

        // The real BIOS enables the requested interrupt bits and enables IME.
        // Without this, requestInterrupt() can never clear the halt.
        ints.writeIE(ints.ie | mask)
        ints.writeIME(1)

        if cpu.regs[0] != 0 {
            // Clear the specified flags in IF so we wait for the next occurrence.
            ints.acknowledgeIF(mask)
        }
        ints.requestHalt()
    }

    private static func vblankIntrWait(_ cpu: ARM7TDMI) {
        cpu.regs[0] = 1
        cpu.regs[1] = 1 // VBlank bit
        intrWait(cpu)
    }

    // MARK: - Math Functions

    private static func div(_ cpu: ARM7TDMI) {
        let num = Int32(bitPattern: cpu.regs[0])
        let den = Int32(bitPattern: cpu.regs[1])
        guard den != 0 else { return }
        cpu.regs[0] = UInt32(bitPattern: num / den)
        cpu.regs[1] = UInt32(bitPattern: num % den)
        cpu.regs[3] = UInt32(bitPattern: abs(num / den))
    }

    private static func divArm(_ cpu: ARM7TDMI) {
        // Same as Div but with swapped arguments
        let tmp = cpu.regs[0]
        cpu.regs[0] = cpu.regs[1]
        cpu.regs[1] = tmp
        div(cpu)
    }

    private static func sqrt(_ cpu: ARM7TDMI) {
        let value = cpu.regs[0]
        var result: UInt32 = 0
        var bit: UInt32 = 1 << 30
        var n = value
        while bit > n { bit >>= 2 }
        while bit != 0 {
            if n >= result + bit {
                n -= result + bit
                result = (result >> 1) + bit
            } else {
                result >>= 1
            }
            bit >>= 2
        }
        cpu.regs[0] = result
    }

    private static func arcTan(_ cpu: ARM7TDMI) {
        // Simplified fixed-point arctan
        var a = Int32(bitPattern: cpu.regs[0])
        let neg = a < 0
        if neg { a = -a }
        // Approximation: arctan(x) ≈ x * (π/4) for small x
        // Using fixed-point 14.14 format
        var result = a
        let a2 = (Int64(a) * Int64(a)) >> 14
        let a3 = (a2 * Int64(a)) >> 14
        result -= Int32(a3 / 3)
        if neg { result = -result }
        cpu.regs[0] = UInt32(bitPattern: result)
    }

    private static func arcTan2(_ cpu: ARM7TDMI) {
        let x = Int16(bitPattern: UInt16(cpu.regs[0] & 0xFFFF))
        let y = Int16(bitPattern: UInt16(cpu.regs[1] & 0xFFFF))

        if y == 0 {
            cpu.regs[0] = x >= 0 ? 0 : 0x8000
            return
        }
        if x == 0 {
            cpu.regs[0] = y >= 0 ? 0x4000 : 0xC000
            return
        }

        // Use lookup/approximation
        cpu.regs[0] = UInt32(bitPattern: Int32(cpu.regs[0]))
        cpu.regs[1] = UInt32(bitPattern: Int32(cpu.regs[1]))
        cpu.regs[0] = UInt32(bitPattern: Int32(x > 0 ? 0 : 0x8000))
    }

    // MARK: - Memory Copy

    private static func cpuSet(_ cpu: ARM7TDMI) {
        var src = cpu.regs[0]
        var dst = cpu.regs[1]
        let control = cpu.regs[2]
        let count = control & 0x1FFFFF
        let is32bit = control & (1 << 26) != 0
        let fill = control & (1 << 24) != 0

        if is32bit {
            let fillValue = cpu.bus.read32(src)
            for _ in 0..<count {
                let value = fill ? fillValue : cpu.bus.read32(src)
                cpu.bus.write32(dst, value)
                if !fill { src += 4 }
                dst += 4
            }
        } else {
            let fillValue = cpu.bus.read16(src)
            for _ in 0..<count {
                let value = fill ? fillValue : cpu.bus.read16(src)
                cpu.bus.write16(dst, value)
                if !fill { src += 2 }
                dst += 2
            }
        }
    }

    private static func cpuFastSet(_ cpu: ARM7TDMI) {
        var src = cpu.regs[0]
        var dst = cpu.regs[1]
        let control = cpu.regs[2]
        var count = control & 0x1FFFFF
        let fill = control & (1 << 24) != 0

        // Always 32-bit, count rounded up to multiple of 8
        count = (count + 7) & ~7

        let fillValue = cpu.bus.read32(src)
        for _ in 0..<count {
            let value = fill ? fillValue : cpu.bus.read32(src)
            cpu.bus.write32(dst, value)
            if !fill { src += 4 }
            dst += 4
        }
    }

    private static func biosChecksum(_ cpu: ARM7TDMI) {
        // Return the expected BIOS checksum for GBA
        cpu.regs[0] = 0xBAAE187F
    }

    // MARK: - Affine Transformations

    private static func bgAffineSet(_ cpu: ARM7TDMI) {
        var src = cpu.regs[0]
        var dst = cpu.regs[1]
        let count = cpu.regs[2]

        for _ in 0..<count {
            let origCenterX = Int32(bitPattern: cpu.bus.read32(src)); src += 4
            let origCenterY = Int32(bitPattern: cpu.bus.read32(src)); src += 4
            let dispCenterX = Int16(bitPattern: cpu.bus.read16(src)); src += 2
            let dispCenterY = Int16(bitPattern: cpu.bus.read16(src)); src += 2
            let scaleX = Int16(bitPattern: cpu.bus.read16(src)); src += 2
            let scaleY = Int16(bitPattern: cpu.bus.read16(src)); src += 2
            let angle = cpu.bus.read16(src); src += 2
            _ = src; src += 2 // padding

            let theta = Double(angle) / 256.0 * Double.pi * 2.0
            let cosA = cos(theta)
            let sinA = sin(theta)

            let pa = Int16(cosA * Double(scaleX) / 256.0 * 256.0)
            let pb = Int16(-sinA * Double(scaleX) / 256.0 * 256.0)
            let pc = Int16(sinA * Double(scaleY) / 256.0 * 256.0)
            let pd = Int16(cosA * Double(scaleY) / 256.0 * 256.0)

            cpu.bus.write16(dst, UInt16(bitPattern: pa)); dst += 2
            cpu.bus.write16(dst, UInt16(bitPattern: pb)); dst += 2
            cpu.bus.write16(dst, UInt16(bitPattern: pc)); dst += 2
            cpu.bus.write16(dst, UInt16(bitPattern: pd)); dst += 2

            let startX = origCenterX - Int32(pa) * Int32(dispCenterX) - Int32(pb) * Int32(dispCenterY)
            let startY = origCenterY - Int32(pc) * Int32(dispCenterX) - Int32(pd) * Int32(dispCenterY)

            cpu.bus.write32(dst, UInt32(bitPattern: startX)); dst += 4
            cpu.bus.write32(dst, UInt32(bitPattern: startY)); dst += 4
        }
    }

    private static func objAffineSet(_ cpu: ARM7TDMI) {
        var src = cpu.regs[0]
        var dst = cpu.regs[1]
        let count = cpu.regs[2]
        let stride = cpu.regs[3]

        for _ in 0..<count {
            let scaleX = Int16(bitPattern: cpu.bus.read16(src)); src += 2
            let scaleY = Int16(bitPattern: cpu.bus.read16(src)); src += 2
            let angle = cpu.bus.read16(src); src += 2
            _ = src; src += 2 // padding

            let theta = Double(angle) / 256.0 * Double.pi * 2.0
            let cosA = cos(theta)
            let sinA = sin(theta)

            let pa = Int16(cosA * Double(scaleX) / 256.0 * 256.0)
            let pb = Int16(-sinA * Double(scaleX) / 256.0 * 256.0)
            let pc = Int16(sinA * Double(scaleY) / 256.0 * 256.0)
            let pd = Int16(cosA * Double(scaleY) / 256.0 * 256.0)

            cpu.bus.write16(dst, UInt16(bitPattern: pa)); dst += stride
            cpu.bus.write16(dst, UInt16(bitPattern: pb)); dst += stride
            cpu.bus.write16(dst, UInt16(bitPattern: pc)); dst += stride
            cpu.bus.write16(dst, UInt16(bitPattern: pd)); dst += stride
        }
    }

    // MARK: - Decompression

    /// LZ77 decompression (SWI 0x11 / 0x12).
    ///
    /// Decompresses to a local buffer first, then writes to destination using
    /// 16-bit words. This avoids VRAM 8-bit write issues (byte duplication)
    /// that would corrupt tile data.
    private static func lz77UnComp(_ cpu: ARM7TDMI) {
        var src = cpu.regs[0]
        let dst = cpu.regs[1]

        let header = cpu.bus.read32(src); src += 4
        let decompSize = Int(header >> 8)
        guard decompSize > 0 && decompSize <= 0x40000 else { return }

        // Decompress into a local buffer
        var buffer = [UInt8]()
        buffer.reserveCapacity(decompSize)

        while buffer.count < decompSize {
            let flags = cpu.bus.read8(src); src += 1

            for bit in stride(from: 7, through: 0, by: -1) {
                guard buffer.count < decompSize else { break }

                if flags & (1 << bit) != 0 {
                    // Compressed: back-reference
                    let b1 = cpu.bus.read8(src); src += 1
                    let b2 = cpu.bus.read8(src); src += 1
                    let length = Int(b1 >> 4) + 3
                    let offset = Int(b1 & 0xF) << 8 | Int(b2) + 1

                    for _ in 0..<length {
                        guard buffer.count < decompSize else { break }
                        let idx = buffer.count - offset
                        buffer.append(idx >= 0 ? buffer[idx] : 0)
                    }
                } else {
                    // Uncompressed byte
                    buffer.append(cpu.bus.read8(src)); src += 1
                }
            }
        }

        // Write to destination using 16-bit words (safe for VRAM)
        var writeAddr = dst
        var i = 0
        while i + 1 < buffer.count {
            let val = UInt16(buffer[i]) | (UInt16(buffer[i + 1]) << 8)
            cpu.bus.write16(writeAddr, val)
            writeAddr += 2
            i += 2
        }
        // Handle trailing odd byte (write as 16-bit with zero high byte)
        if i < buffer.count {
            cpu.bus.write16(writeAddr, UInt16(buffer[i]))
        }
    }

    /// Run-length decompression (SWI 0x14).
    ///
    /// Decompresses to a local buffer first, then writes to destination using
    /// 16-bit words. This avoids VRAM 8-bit write issues (byte duplication).
    private static func rlUnComp(_ cpu: ARM7TDMI) {
        var src = cpu.regs[0]
        let dst = cpu.regs[1]

        let header = cpu.bus.read32(src); src += 4
        let decompSize = Int(header >> 8)
        guard decompSize > 0 && decompSize <= 0x40000 else { return }

        var buffer = [UInt8]()
        buffer.reserveCapacity(decompSize)

        while buffer.count < decompSize {
            let flag = cpu.bus.read8(src); src += 1

            if flag & 0x80 != 0 {
                // Run-length encoded
                let length = Int(flag & 0x7F) + 3
                let data = cpu.bus.read8(src); src += 1
                for _ in 0..<length {
                    guard buffer.count < decompSize else { break }
                    buffer.append(data)
                }
            } else {
                // Uncompressed
                let length = Int(flag) + 1
                for _ in 0..<length {
                    guard buffer.count < decompSize else { break }
                    buffer.append(cpu.bus.read8(src)); src += 1
                }
            }
        }

        // Write to destination using 16-bit words (safe for VRAM)
        var writeAddr = dst
        var i = 0
        while i + 1 < buffer.count {
            let val = UInt16(buffer[i]) | (UInt16(buffer[i + 1]) << 8)
            cpu.bus.write16(writeAddr, val)
            writeAddr += 2
            i += 2
        }
        if i < buffer.count {
            cpu.bus.write16(writeAddr, UInt16(buffer[i]))
        }
    }
}
