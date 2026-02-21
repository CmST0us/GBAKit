// MARK: - Thumb Instructions

extension ARM7TDMI {

    // MARK: Format 1: Move Shifted Register

    static func thumbShiftImm(_ cpu: ARM7TDMI, _ opcode: UInt16) {
        let rd = Int(opcode & 7)
        let rs = Int((opcode >> 3) & 7)
        let amount = UInt8((opcode >> 6) & 0x1F)
        let op = (opcode >> 11) & 3

        let shiftType = ShiftType(rawValue: UInt8(op))!
        let result = cpu.barrelShiftImmediate(value: cpu.regs[rs], type: shiftType, amount: amount)

        cpu.regs[rd] = result.value
        cpu.setNZ(result.value)
        cpu.regs.cpsr.c = result.carry
    }

    // MARK: Format 2: Add/Subtract

    static func thumbAddSub(_ cpu: ARM7TDMI, _ opcode: UInt16) {
        let rd = Int(opcode & 7)
        let rs = Int((opcode >> 3) & 7)
        let isImm = (opcode >> 10) & 1 != 0
        let isSub = (opcode >> 9) & 1 != 0

        let operand: UInt32
        if isImm {
            operand = UInt32((opcode >> 6) & 7)
        } else {
            operand = cpu.regs[Int((opcode >> 6) & 7)]
        }

        if isSub {
            cpu.regs[rd] = cpu.subWithFlags(cpu.regs[rs], operand)
        } else {
            cpu.regs[rd] = cpu.addWithFlags(cpu.regs[rs], operand)
        }
    }

    // MARK: Format 3: MOV/CMP/ADD/SUB Immediate

    static func thumbImmOp(_ cpu: ARM7TDMI, _ opcode: UInt16) {
        let rd = Int((opcode >> 8) & 7)
        let imm = UInt32(opcode & 0xFF)
        let op = (opcode >> 11) & 3

        switch op {
        case 0: // MOV
            cpu.regs[rd] = imm
            cpu.setNZ(imm)
        case 1: // CMP
            _ = cpu.subWithFlags(cpu.regs[rd], imm)
        case 2: // ADD
            cpu.regs[rd] = cpu.addWithFlags(cpu.regs[rd], imm)
        case 3: // SUB
            cpu.regs[rd] = cpu.subWithFlags(cpu.regs[rd], imm)
        default: break
        }
    }

    // MARK: Format 4: ALU Operations

    static func thumbALU(_ cpu: ARM7TDMI, _ opcode: UInt16) {
        let rd = Int(opcode & 7)
        let rs = Int((opcode >> 3) & 7)
        let op = (opcode >> 6) & 0xF

        let a = cpu.regs[rd]
        let b = cpu.regs[rs]

        switch op {
        case 0x0: // AND
            cpu.regs[rd] = a & b; cpu.setNZ(cpu.regs[rd])
        case 0x1: // EOR
            cpu.regs[rd] = a ^ b; cpu.setNZ(cpu.regs[rd])
        case 0x2: // LSL
            let result = cpu.barrelShiftRegister(value: a, type: .lsl, amount: UInt8(b & 0xFF))
            cpu.regs[rd] = result.value; cpu.setNZ(result.value); cpu.regs.cpsr.c = result.carry
        case 0x3: // LSR
            let result = cpu.barrelShiftRegister(value: a, type: .lsr, amount: UInt8(b & 0xFF))
            cpu.regs[rd] = result.value; cpu.setNZ(result.value); cpu.regs.cpsr.c = result.carry
        case 0x4: // ASR
            let result = cpu.barrelShiftRegister(value: a, type: .asr, amount: UInt8(b & 0xFF))
            cpu.regs[rd] = result.value; cpu.setNZ(result.value); cpu.regs.cpsr.c = result.carry
        case 0x5: // ADC
            cpu.regs[rd] = cpu.addWithFlags(a, b, carry: cpu.regs.cpsr.c)
        case 0x6: // SBC
            cpu.regs[rd] = cpu.subWithFlags(a, b, carry: cpu.regs.cpsr.c)
        case 0x7: // ROR
            let result = cpu.barrelShiftRegister(value: a, type: .ror, amount: UInt8(b & 0xFF))
            cpu.regs[rd] = result.value; cpu.setNZ(result.value); cpu.regs.cpsr.c = result.carry
        case 0x8: // TST
            cpu.setNZ(a & b)
        case 0x9: // NEG
            cpu.regs[rd] = cpu.subWithFlags(0, b)
        case 0xA: // CMP
            _ = cpu.subWithFlags(a, b)
        case 0xB: // CMN
            _ = cpu.addWithFlags(a, b)
        case 0xC: // ORR
            cpu.regs[rd] = a | b; cpu.setNZ(cpu.regs[rd])
        case 0xD: // MUL
            cpu.regs[rd] = a &* b; cpu.setNZ(cpu.regs[rd])
        case 0xE: // BIC
            cpu.regs[rd] = a & ~b; cpu.setNZ(cpu.regs[rd])
        case 0xF: // MVN
            cpu.regs[rd] = ~b; cpu.setNZ(cpu.regs[rd])
        default: break
        }
    }

    // MARK: Format 5: Hi Register / BX

    static func thumbHiRegBX(_ cpu: ARM7TDMI, _ opcode: UInt16) {
        let op = (opcode >> 8) & 3
        let h1 = (opcode >> 7) & 1
        let h2 = (opcode >> 6) & 1
        let rs = Int(((opcode >> 3) & 7) | (h2 << 3))
        let rd = Int((opcode & 7) | (h1 << 3))

        let rsVal = rs == 15 ? cpu.regs.pc : cpu.regs[rs]

        switch op {
        case 0: // ADD
            cpu.regs[rd] = cpu.regs[rd] &+ rsVal
            if rd == 15 { cpu.flushPipeline() }
        case 1: // CMP
            _ = cpu.subWithFlags(cpu.regs[rd], rsVal)
        case 2: // MOV
            cpu.regs[rd] = rsVal
            if rd == 15 { cpu.flushPipeline() }
        case 3: // BX
            cpu.regs.cpsr.t = rsVal & 1 != 0
            cpu.regs.pc = rsVal & ~1
            cpu.flushPipeline()
        default: break
        }
    }

    // MARK: Format 6: PC-Relative Load

    static func thumbPCLoad(_ cpu: ARM7TDMI, _ opcode: UInt16) {
        let rd = Int((opcode >> 8) & 7)
        let offset = UInt32(opcode & 0xFF) << 2
        let address = (cpu.regs.pc & ~2) &+ offset
        cpu.regs[rd] = cpu.bus.read32(address)
        cpu.cyclesToAdd += 1
    }

    // MARK: Format 7: Load/Store with Register Offset

    static func thumbLoadStoreReg(_ cpu: ARM7TDMI, _ opcode: UInt16) {
        let rd = Int(opcode & 7)
        let rb = Int((opcode >> 3) & 7)
        let ro = Int((opcode >> 6) & 7)
        let isLoad = (opcode >> 11) & 1 != 0
        let isByte = (opcode >> 10) & 1 != 0

        let address = cpu.regs[rb] &+ cpu.regs[ro]
        if isLoad {
            if isByte {
                cpu.regs[rd] = UInt32(cpu.bus.read8(address))
            } else {
                cpu.regs[rd] = cpu.bus.read32(address)
            }
            cpu.cyclesToAdd += 1
        } else {
            if isByte {
                cpu.bus.write8(address, UInt8(truncatingIfNeeded: cpu.regs[rd]))
            } else {
                cpu.bus.write32(address, cpu.regs[rd])
            }
        }
    }

    // MARK: Format 8: Load/Store Sign-Extended

    static func thumbLoadStoreSignExt(_ cpu: ARM7TDMI, _ opcode: UInt16) {
        let rd = Int(opcode & 7)
        let rb = Int((opcode >> 3) & 7)
        let ro = Int((opcode >> 6) & 7)
        let op = (opcode >> 10) & 3

        let address = cpu.regs[rb] &+ cpu.regs[ro]
        switch op {
        case 0: // STRH
            cpu.bus.write16(address, UInt16(truncatingIfNeeded: cpu.regs[rd]))
        case 1: // LDSB
            let val = cpu.bus.read8(address)
            cpu.regs[rd] = UInt32(bitPattern: Int32(Int8(bitPattern: val)))
            cpu.cyclesToAdd += 1
        case 2: // LDRH
            cpu.regs[rd] = UInt32(cpu.bus.read16(address))
            cpu.cyclesToAdd += 1
        case 3: // LDSH
            let val = cpu.bus.read16(address)
            cpu.regs[rd] = UInt32(bitPattern: Int32(Int16(bitPattern: val)))
            cpu.cyclesToAdd += 1
        default: break
        }
    }

    // MARK: Format 9: Load/Store with Immediate Offset

    static func thumbLoadStoreImm(_ cpu: ARM7TDMI, _ opcode: UInt16) {
        let rd = Int(opcode & 7)
        let rb = Int((opcode >> 3) & 7)
        let offset = UInt32((opcode >> 6) & 0x1F)
        let isLoad = (opcode >> 11) & 1 != 0
        let isByte = (opcode >> 12) & 1 != 0

        let address = cpu.regs[rb] &+ (isByte ? offset : offset << 2)
        if isLoad {
            if isByte {
                cpu.regs[rd] = UInt32(cpu.bus.read8(address))
            } else {
                cpu.regs[rd] = cpu.bus.read32(address)
            }
            cpu.cyclesToAdd += 1
        } else {
            if isByte {
                cpu.bus.write8(address, UInt8(truncatingIfNeeded: cpu.regs[rd]))
            } else {
                cpu.bus.write32(address, cpu.regs[rd])
            }
        }
    }

    // MARK: Format 10: Load/Store Halfword

    static func thumbLoadStoreHalf(_ cpu: ARM7TDMI, _ opcode: UInt16) {
        let rd = Int(opcode & 7)
        let rb = Int((opcode >> 3) & 7)
        let offset = UInt32((opcode >> 6) & 0x1F) << 1
        let isLoad = (opcode >> 11) & 1 != 0

        let address = cpu.regs[rb] &+ offset
        if isLoad {
            cpu.regs[rd] = UInt32(cpu.bus.read16(address))
            cpu.cyclesToAdd += 1
        } else {
            cpu.bus.write16(address, UInt16(truncatingIfNeeded: cpu.regs[rd]))
        }
    }

    // MARK: Format 11: SP-Relative Load/Store

    static func thumbSPRelLoadStore(_ cpu: ARM7TDMI, _ opcode: UInt16) {
        let rd = Int((opcode >> 8) & 7)
        let offset = UInt32(opcode & 0xFF) << 2
        let isLoad = (opcode >> 11) & 1 != 0

        let address = cpu.regs.sp &+ offset
        if isLoad {
            cpu.regs[rd] = cpu.bus.read32(address)
            cpu.cyclesToAdd += 1
        } else {
            cpu.bus.write32(address, cpu.regs[rd])
        }
    }

    // MARK: Format 12: Load Address

    static func thumbLoadAddress(_ cpu: ARM7TDMI, _ opcode: UInt16) {
        let rd = Int((opcode >> 8) & 7)
        let offset = UInt32(opcode & 0xFF) << 2
        let useSP = (opcode >> 11) & 1 != 0

        if useSP {
            cpu.regs[rd] = cpu.regs.sp &+ offset
        } else {
            cpu.regs[rd] = (cpu.regs.pc & ~2) &+ offset
        }
    }

    // MARK: Format 13: Add Offset to SP

    static func thumbAddSPOffset(_ cpu: ARM7TDMI, _ opcode: UInt16) {
        let offset = UInt32(opcode & 0x7F) << 2
        let isNegative = (opcode >> 7) & 1 != 0

        if isNegative {
            cpu.regs.sp &-= offset
        } else {
            cpu.regs.sp &+= offset
        }
    }

    // MARK: Format 14: Push/Pop Registers

    static func thumbPushPop(_ cpu: ARM7TDMI, _ opcode: UInt16) {
        let isLoad = (opcode >> 11) & 1 != 0
        let pclr = (opcode >> 8) & 1 != 0
        let regList = opcode & 0xFF

        if isLoad {
            // POP
            var sp = cpu.regs.sp
            for i in 0..<8 {
                if regList & (1 << i) != 0 {
                    cpu.regs[i] = cpu.bus.read32(sp)
                    sp &+= 4
                }
            }
            if pclr {
                cpu.regs.pc = cpu.bus.read32(sp)
                sp &+= 4
                cpu.flushPipeline()
            }
            cpu.regs.sp = sp
            cpu.cyclesToAdd += 1
        } else {
            // PUSH
            var sp = cpu.regs.sp
            // Count registers to push
            var count: UInt32 = 0
            for i in 0..<8 { if regList & (1 << i) != 0 { count += 1 } }
            if pclr { count += 1 }

            sp &-= count &* 4
            cpu.regs.sp = sp

            var addr = sp
            for i in 0..<8 {
                if regList & (1 << i) != 0 {
                    cpu.bus.write32(addr, cpu.regs[i])
                    addr &+= 4
                }
            }
            if pclr {
                cpu.bus.write32(addr, cpu.regs.lr)
            }
        }
    }

    // MARK: Format 15: Multiple Load/Store

    static func thumbMultipleLoadStore(_ cpu: ARM7TDMI, _ opcode: UInt16) {
        let rb = Int((opcode >> 8) & 7)
        let isLoad = (opcode >> 11) & 1 != 0
        let regList = opcode & 0xFF

        var address = cpu.regs[rb]

        if regList == 0 {
            // Empty register list: transfer PC and add 0x40
            if isLoad {
                cpu.regs.pc = cpu.bus.read32(address)
                cpu.flushPipeline()
            } else {
                cpu.bus.write32(address, cpu.regs.pc &+ 2)
            }
            cpu.regs[rb] = address &+ 0x40
            return
        }

        for i in 0..<8 {
            if regList & (1 << i) != 0 {
                if isLoad {
                    cpu.regs[i] = cpu.bus.read32(address)
                } else {
                    cpu.bus.write32(address, cpu.regs[i])
                }
                address &+= 4
            }
        }

        // Write-back (for STMIA: always; for LDMIA: only if Rb not in list)
        if !isLoad || regList & (1 << rb) == 0 {
            cpu.regs[rb] = address
        }
    }

    // MARK: Format 16: Conditional Branch

    static func thumbCondBranch(_ cpu: ARM7TDMI, _ opcode: UInt16) {
        let cond = UInt8((opcode >> 8) & 0xF)
        guard cpu.checkCondition(cond) else { return }

        var offset = UInt32(opcode & 0xFF)
        if offset & 0x80 != 0 { offset |= 0xFFFFFF00 } // sign-extend
        let signedOffset = Int32(bitPattern: offset) << 1

        cpu.regs.pc = UInt32(bitPattern: Int32(bitPattern: cpu.regs.pc) &+ signedOffset)
        cpu.flushPipeline()
    }

    // MARK: Format 17: SWI

    static func thumbSWI(_ cpu: ARM7TDMI, _ opcode: UInt16) {
        let comment = UInt32(opcode & 0xFF)
        cpu.handleSWI(comment: comment)
    }

    // MARK: Format 18: Unconditional Branch

    static func thumbBranch(_ cpu: ARM7TDMI, _ opcode: UInt16) {
        var offset = UInt32(opcode & 0x7FF)
        if offset & 0x400 != 0 { offset |= 0xFFFFF800 } // sign-extend
        let signedOffset = Int32(bitPattern: offset) << 1

        cpu.regs.pc = UInt32(bitPattern: Int32(bitPattern: cpu.regs.pc) &+ signedOffset)
        cpu.flushPipeline()
    }

    // MARK: Format 19: Long Branch with Link

    static func thumbLongBranchSetup(_ cpu: ARM7TDMI, _ opcode: UInt16) {
        var offset = UInt32(opcode & 0x7FF)
        if offset & 0x400 != 0 { offset |= 0xFFFFF800 }
        cpu.regs.lr = cpu.regs.pc &+ (offset << 12)
    }

    static func thumbLongBranchExec(_ cpu: ARM7TDMI, _ opcode: UInt16) {
        let offset = UInt32(opcode & 0x7FF) << 1
        let temp = cpu.regs.pc &- 2
        cpu.regs.pc = cpu.regs.lr &+ offset
        cpu.regs.lr = temp | 1
        cpu.flushPipeline()
    }
}
