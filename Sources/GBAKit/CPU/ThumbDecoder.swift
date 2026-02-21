// MARK: - Thumb Instruction LUT

extension ARM7TDMI {

    /// Build the Thumb instruction lookup table (1024 entries).
    /// Index = opcode >> 6 (top 10 bits)
    func buildThumbLUT() {
        thumbLUT = [ThumbHandler](repeating: ARM7TDMI.thumbUndefined, count: 1024)

        // Format 1: Move shifted register (LSL/LSR/ASR)
        fillThumb(mask: 0b1110_00_0000, pattern: 0b0000_00_0000, handler: ARM7TDMI.thumbShiftImm) // LSL
        fillThumb(mask: 0b1110_00_0000, pattern: 0b0000_10_0000, handler: ARM7TDMI.thumbShiftImm) // LSR
        fillThumb(mask: 0b1110_00_0000, pattern: 0b0001_00_0000, handler: ARM7TDMI.thumbShiftImm) // ASR

        // Format 2: Add/Subtract
        fillThumb(mask: 0b1111_10_0000, pattern: 0b0001_10_0000, handler: ARM7TDMI.thumbAddSub)

        // Format 3: MOV/CMP/ADD/SUB immediate
        fillThumb(mask: 0b1110_00_0000, pattern: 0b0010_00_0000, handler: ARM7TDMI.thumbImmOp)

        // Format 4: ALU operations
        fillThumb(mask: 0b1111_11_0000, pattern: 0b0100_00_0000, handler: ARM7TDMI.thumbALU)

        // Format 5: Hi register operations / BX
        fillThumb(mask: 0b1111_11_0000, pattern: 0b0100_01_0000, handler: ARM7TDMI.thumbHiRegBX)

        // Format 6: PC-relative load
        fillThumb(mask: 0b1111_10_0000, pattern: 0b0100_10_0000, handler: ARM7TDMI.thumbPCLoad)

        // Format 7: Load/Store with register offset
        fillThumb(mask: 0b1111_00_1000, pattern: 0b0101_00_0000, handler: ARM7TDMI.thumbLoadStoreReg)

        // Format 8: Load/Store sign-extended byte/halfword
        fillThumb(mask: 0b1111_00_1000, pattern: 0b0101_00_1000, handler: ARM7TDMI.thumbLoadStoreSignExt)

        // Format 9: Load/Store with immediate offset
        fillThumb(mask: 0b1110_00_0000, pattern: 0b0110_00_0000, handler: ARM7TDMI.thumbLoadStoreImm)

        // Format 10: Load/Store halfword
        fillThumb(mask: 0b1111_00_0000, pattern: 0b1000_00_0000, handler: ARM7TDMI.thumbLoadStoreHalf)

        // Format 11: SP-relative load/store
        fillThumb(mask: 0b1111_00_0000, pattern: 0b1001_00_0000, handler: ARM7TDMI.thumbSPRelLoadStore)

        // Format 12: Load address
        fillThumb(mask: 0b1111_00_0000, pattern: 0b1010_00_0000, handler: ARM7TDMI.thumbLoadAddress)

        // Format 13: Add offset to SP
        fillThumb(mask: 0b1111_1111_00, pattern: 0b1011_0000_00, handler: ARM7TDMI.thumbAddSPOffset)

        // Format 14: Push/Pop
        fillThumb(mask: 0b1111_0110_00, pattern: 0b1011_0100_00, handler: ARM7TDMI.thumbPushPop)

        // Format 15: Multiple load/store
        fillThumb(mask: 0b1111_00_0000, pattern: 0b1100_00_0000, handler: ARM7TDMI.thumbMultipleLoadStore)

        // Format 16: Conditional branch
        fillThumb(mask: 0b1111_00_0000, pattern: 0b1101_00_0000, handler: ARM7TDMI.thumbCondBranch)

        // Format 17: SWI
        fillThumb(mask: 0b1111_1111_00, pattern: 0b1101_1111_00, handler: ARM7TDMI.thumbSWI)

        // Format 18: Unconditional branch
        fillThumb(mask: 0b1111_10_0000, pattern: 0b1110_00_0000, handler: ARM7TDMI.thumbBranch)

        // Format 19: Long branch with link (setup)
        fillThumb(mask: 0b1111_10_0000, pattern: 0b1111_00_0000, handler: ARM7TDMI.thumbLongBranchSetup)

        // Format 19: Long branch with link (execute)
        fillThumb(mask: 0b1111_10_0000, pattern: 0b1111_10_0000, handler: ARM7TDMI.thumbLongBranchExec)
    }

    private func fillThumb(mask: UInt16, pattern: UInt16, handler: @escaping ThumbHandler) {
        for i in 0..<1024 {
            if UInt16(i) & mask == pattern {
                thumbLUT[i] = handler
            }
        }
    }

    static func thumbUndefined(_ cpu: ARM7TDMI, _ opcode: UInt16) {
        cpu.handleUndefined()
    }
}
