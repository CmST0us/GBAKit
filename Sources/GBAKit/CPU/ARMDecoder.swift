// MARK: - ARM Instruction LUT

extension ARM7TDMI {

    /// Build the ARM instruction lookup table (4096 entries).
    ///
    /// Index = opcode[27:20] << 4 | opcode[7:4]
    ///
    /// Index bit mapping:
    ///   Index bit: 11 10  9  8  7  6  5  4 |  3  2  1  0
    ///   Opcode:    27 26 25 24 23 22 21 20 |  7  6  5  4
    ///
    /// Fill order: generic patterns first, specific overrides last.
    func buildARMLUT() {
        armLUT = [ARMHandler](repeating: ARM7TDMI.armUndefined, count: 4096)

        // === Generic patterns ===

        // Data Processing — Register, Immediate shift: bits[27:25]=000, bit[4]=0
        fillARM(mask: 0xE01, pattern: 0x000, handler: ARM7TDMI.armDataProcessingReg)

        // Data Processing — Register, Register shift: bits[27:25]=000, bit[7]=0, bit[4]=1
        fillARM(mask: 0xE09, pattern: 0x001, handler: ARM7TDMI.armDataProcessingRegShift)

        // Data Processing — Immediate: bits[27:25]=001
        fillARM(mask: 0xE00, pattern: 0x200, handler: ARM7TDMI.armDataProcessingImm)

        // Single Data Transfer — Immediate offset: bits[27:25]=010
        fillARM(mask: 0xE00, pattern: 0x400, handler: ARM7TDMI.armSingleTransferImm)

        // Single Data Transfer — Register offset: bits[27:25]=011, bit[4]=0
        fillARM(mask: 0xE01, pattern: 0x600, handler: ARM7TDMI.armSingleTransferReg)

        // Block Data Transfer (LDM/STM): bits[27:25]=100
        fillARM(mask: 0xE00, pattern: 0x800, handler: ARM7TDMI.armBlockTransfer)

        // Branch / Branch with Link: bits[27:25]=101
        fillARM(mask: 0xE00, pattern: 0xA00, handler: ARM7TDMI.armBranch)

        // Software Interrupt: bits[27:24]=1111
        fillARM(mask: 0xF00, pattern: 0xF00, handler: ARM7TDMI.armSWI)

        // === Specific overrides (fill last to take priority) ===

        // Halfword Transfer — Register: bits[27:25]=000, bit[22]=0, bit[7]=1, bit[4]=1
        fillARM(mask: 0xE49, pattern: 0x009, handler: ARM7TDMI.armHalfwordTransferReg)

        // Halfword Transfer — Immediate: bits[27:25]=000, bit[22]=1, bit[7]=1, bit[4]=1
        fillARM(mask: 0xE49, pattern: 0x049, handler: ARM7TDMI.armHalfwordTransferImm)

        // Multiply: bits[27:22]=000000, bits[7:4]=1001
        fillARM(mask: 0xFCF, pattern: 0x009, handler: ARM7TDMI.armMultiply)

        // Multiply Long: bits[27:23]=00001, bits[7:4]=1001
        fillARM(mask: 0xF8F, pattern: 0x089, handler: ARM7TDMI.armMultiplyLong)

        // Single Data Swap: bits[27:23]=00010, bits[21:20]=00, bits[7:4]=1001
        fillARM(mask: 0xFBF, pattern: 0x109, handler: ARM7TDMI.armSwap)

        // Branch and Exchange: bits[27:20]=00010010, bits[7:4]=0001
        fillARM(mask: 0xFFF, pattern: 0x121, handler: ARM7TDMI.armBX)

        // MRS: bits[27:23]=00010, bits[21:20]=x0, bits[7:4]=0000
        fillARM(mask: 0xFBF, pattern: 0x100, handler: ARM7TDMI.armMRS)

        // MSR (register): bits[27:23]=00010, bit[21]=1, bit[20]=0, bits[7:4]=0000
        fillARM(mask: 0xFBF, pattern: 0x120, handler: ARM7TDMI.armMSRReg)

        // MSR (immediate): bits[27:25]=001, bits[24:23]=10, bit[21]=1, bit[20]=0
        fillARM(mask: 0xFB0, pattern: 0x320, handler: ARM7TDMI.armMSRImm)
    }

    private func fillARM(mask: UInt16, pattern: UInt16, handler: @escaping ARMHandler) {
        for i in 0..<4096 {
            if UInt16(i) & mask == pattern {
                armLUT[i] = handler
            }
        }
    }

    // MARK: - Undefined

    static func armUndefined(_ cpu: ARM7TDMI, _ opcode: UInt32) {
        cpu.handleUndefined()
    }
}
