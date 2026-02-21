// MARK: - ARM Data Processing

extension ARM7TDMI {

    /// Data Processing with register operand (bit[25]=0, bit[4]=0: immediate shift)
    static func armDataProcessingReg(_ cpu: ARM7TDMI, _ opcode: UInt32) {
        let shift = cpu.decodeRegisterOperand2(opcode)
        cpu.executeDataProcessing(opcode, operand2: shift.value, shiftCarry: shift.carry)
    }

    /// Data Processing with register-shifted register operand (bit[4]=1)
    static func armDataProcessingRegShift(_ cpu: ARM7TDMI, _ opcode: UInt32) {
        let shift = cpu.decodeRegisterOperand2(opcode)
        cpu.executeDataProcessing(opcode, operand2: shift.value, shiftCarry: shift.carry)
    }

    /// Data Processing with immediate operand (bit[25]=1)
    static func armDataProcessingImm(_ cpu: ARM7TDMI, _ opcode: UInt32) {
        let shift = cpu.decodeImmediateOperand2(opcode)
        cpu.executeDataProcessing(opcode, operand2: shift.value, shiftCarry: shift.carry)
    }

    /// Core data processing execution.
    private func executeDataProcessing(_ opcode: UInt32, operand2: UInt32, shiftCarry: Bool) {
        let op = (opcode >> 21) & 0xF
        let setFlags = (opcode >> 20) & 1 != 0
        let rn = Int((opcode >> 16) & 0xF)
        let rd = Int((opcode >> 12) & 0xF)
        let rnVal = rn == 15 ? regs.pc : regs[rn]

        var result: UInt32 = 0
        var writeResult = true

        switch op {
        case 0x0: // AND
            result = rnVal & operand2
            if setFlags { setNZ(result); regs.cpsr.c = shiftCarry }

        case 0x1: // EOR
            result = rnVal ^ operand2
            if setFlags { setNZ(result); regs.cpsr.c = shiftCarry }

        case 0x2: // SUB
            result = rnVal &- operand2
            if setFlags { _ = subWithFlags(rnVal, operand2) }

        case 0x3: // RSB
            result = operand2 &- rnVal
            if setFlags { _ = subWithFlags(operand2, rnVal) }

        case 0x4: // ADD
            result = rnVal &+ operand2
            if setFlags { _ = addWithFlags(rnVal, operand2) }

        case 0x5: // ADC
            let c: UInt32 = regs.cpsr.c ? 1 : 0
            result = rnVal &+ operand2 &+ c
            if setFlags { _ = addWithFlags(rnVal, operand2, carry: regs.cpsr.c) }

        case 0x6: // SBC
            let c: UInt32 = regs.cpsr.c ? 0 : 1
            result = rnVal &- operand2 &- c
            if setFlags { _ = subWithFlags(rnVal, operand2, carry: regs.cpsr.c) }

        case 0x7: // RSC
            let c: UInt32 = regs.cpsr.c ? 0 : 1
            result = operand2 &- rnVal &- c
            if setFlags { _ = subWithFlags(operand2, rnVal, carry: regs.cpsr.c) }

        case 0x8: // TST
            result = rnVal & operand2
            if setFlags { setNZ(result); regs.cpsr.c = shiftCarry }
            writeResult = false

        case 0x9: // TEQ
            result = rnVal ^ operand2
            if setFlags { setNZ(result); regs.cpsr.c = shiftCarry }
            writeResult = false

        case 0xA: // CMP
            if setFlags { result = subWithFlags(rnVal, operand2) }
            writeResult = false

        case 0xB: // CMN
            if setFlags { result = addWithFlags(rnVal, operand2) }
            writeResult = false

        case 0xC: // ORR
            result = rnVal | operand2
            if setFlags { setNZ(result); regs.cpsr.c = shiftCarry }

        case 0xD: // MOV
            result = operand2
            if setFlags { setNZ(result); regs.cpsr.c = shiftCarry }

        case 0xE: // BIC
            result = rnVal & ~operand2
            if setFlags { setNZ(result); regs.cpsr.c = shiftCarry }

        case 0xF: // MVN
            result = ~operand2
            if setFlags { setNZ(result); regs.cpsr.c = shiftCarry }

        default: break
        }

        if writeResult {
            regs[rd] = result
            if rd == 15 {
                if setFlags {
                    // MOVS PC, ... restores CPSR from SPSR
                    let spsr = regs.readSPSR()
                    let newMode = CPUMode(bits: UInt8(spsr & 0x1F)) ?? .system
                    regs.switchMode(to: newMode)
                    regs.cpsr.rawValue = spsr
                }
                flushPipeline()
            }
        }
    }
}

// MARK: - Multiply

extension ARM7TDMI {

    static func armMultiply(_ cpu: ARM7TDMI, _ opcode: UInt32) {
        let rd = Int((opcode >> 16) & 0xF)
        let rn = Int((opcode >> 12) & 0xF)
        let rs = Int((opcode >> 8) & 0xF)
        let rm = Int(opcode & 0xF)
        let accumulate = (opcode >> 21) & 1 != 0
        let setFlags = (opcode >> 20) & 1 != 0

        var result = cpu.regs[rm] &* cpu.regs[rs]
        if accumulate {
            result &+= cpu.regs[rn]
        }

        cpu.regs[rd] = result
        if setFlags {
            cpu.setNZ(result)
            // C is destroyed (unpredictable), V unaffected
        }
    }

    static func armMultiplyLong(_ cpu: ARM7TDMI, _ opcode: UInt32) {
        let rdHi = Int((opcode >> 16) & 0xF)
        let rdLo = Int((opcode >> 12) & 0xF)
        let rs = Int((opcode >> 8) & 0xF)
        let rm = Int(opcode & 0xF)
        let isSigned = (opcode >> 22) & 1 != 0
        let accumulate = (opcode >> 21) & 1 != 0
        let setFlags = (opcode >> 20) & 1 != 0

        var result: UInt64
        if isSigned {
            result = UInt64(bitPattern: Int64(Int32(bitPattern: cpu.regs[rm])) * Int64(Int32(bitPattern: cpu.regs[rs])))
        } else {
            result = UInt64(cpu.regs[rm]) * UInt64(cpu.regs[rs])
        }

        if accumulate {
            let existing = UInt64(cpu.regs[rdHi]) << 32 | UInt64(cpu.regs[rdLo])
            result &+= existing
        }

        cpu.regs[rdLo] = UInt32(truncatingIfNeeded: result)
        cpu.regs[rdHi] = UInt32(truncatingIfNeeded: result >> 32)

        if setFlags {
            cpu.regs.cpsr.n = cpu.regs[rdHi] & 0x80000000 != 0
            cpu.regs.cpsr.z = result == 0
        }
    }
}

// MARK: - Single Data Transfer (LDR/STR)

extension ARM7TDMI {

    static func armSingleTransferImm(_ cpu: ARM7TDMI, _ opcode: UInt32) {
        let offset = opcode & 0xFFF
        cpu.executeSingleTransfer(opcode, offset: offset)
    }

    static func armSingleTransferReg(_ cpu: ARM7TDMI, _ opcode: UInt32) {
        let rm = Int(opcode & 0xF)
        let shiftType = ShiftType(rawValue: UInt8((opcode >> 5) & 3))!
        let shiftAmount = UInt8((opcode >> 7) & 0x1F)
        let shifted = cpu.barrelShiftImmediate(value: cpu.regs[rm], type: shiftType, amount: shiftAmount)
        cpu.executeSingleTransfer(opcode, offset: shifted.value)
    }

    private func executeSingleTransfer(_ opcode: UInt32, offset: UInt32) {
        let rn = Int((opcode >> 16) & 0xF)
        let rd = Int((opcode >> 12) & 0xF)
        let isLoad = (opcode >> 20) & 1 != 0
        let writeBack = (opcode >> 21) & 1 != 0
        let isByte = (opcode >> 22) & 1 != 0
        let addOffset = (opcode >> 23) & 1 != 0
        let preIndex = (opcode >> 24) & 1 != 0

        var base = rn == 15 ? regs.pc : regs[rn]
        let offsetVal = addOffset ? offset : offset.twosComplement

        var address = preIndex ? base &+ offsetVal : base

        if isLoad {
            if isByte {
                regs[rd] = UInt32(bus.read8(address))
            } else {
                regs[rd] = bus.read32(address)
            }
            if rd == 15 { flushPipeline() }
            cyclesToAdd += 1 // internal cycle
        } else {
            let value = rd == 15 ? regs.pc &+ 4 : regs[rd]
            if isByte {
                bus.write8(address, UInt8(truncatingIfNeeded: value))
            } else {
                bus.write32(address, value)
            }
        }

        // Post-index always writes back; pre-index only if W bit set
        if !preIndex {
            address = base &+ offsetVal
            regs[rn] = address
        } else if writeBack {
            regs[rn] = address
        }
    }
}

// MARK: - Halfword / Signed Transfer

extension ARM7TDMI {

    static func armHalfwordTransferReg(_ cpu: ARM7TDMI, _ opcode: UInt32) {
        let rm = Int(opcode & 0xF)
        cpu.executeHalfwordTransfer(opcode, offset: cpu.regs[rm])
    }

    static func armHalfwordTransferImm(_ cpu: ARM7TDMI, _ opcode: UInt32) {
        let lo = opcode & 0xF
        let hi = (opcode >> 8) & 0xF
        let offset = (hi << 4) | lo
        cpu.executeHalfwordTransfer(opcode, offset: offset)
    }

    private func executeHalfwordTransfer(_ opcode: UInt32, offset: UInt32) {
        let rn = Int((opcode >> 16) & 0xF)
        let rd = Int((opcode >> 12) & 0xF)
        let isLoad = (opcode >> 20) & 1 != 0
        let writeBack = (opcode >> 21) & 1 != 0
        let addOffset = (opcode >> 23) & 1 != 0
        let preIndex = (opcode >> 24) & 1 != 0
        let sh = (opcode >> 5) & 3

        let base = rn == 15 ? regs.pc : regs[rn]
        let offsetVal = addOffset ? offset : offset.twosComplement
        var address = preIndex ? base &+ offsetVal : base

        if isLoad {
            switch sh {
            case 1: // LDRH
                regs[rd] = UInt32(bus.read16(address))
            case 2: // LDRSB
                let val = bus.read8(address)
                regs[rd] = UInt32(bitPattern: Int32(Int8(bitPattern: val)))
            case 3: // LDRSH
                let val = bus.read16(address)
                regs[rd] = UInt32(bitPattern: Int32(Int16(bitPattern: val)))
            default: break
            }
            if rd == 15 { flushPipeline() }
            cyclesToAdd += 1
        } else {
            // STRH (sh == 1)
            let value = rd == 15 ? regs.pc &+ 4 : regs[rd]
            bus.write16(address, UInt16(truncatingIfNeeded: value))
        }

        if !preIndex {
            address = base &+ offsetVal
            regs[rn] = address
        } else if writeBack {
            regs[rn] = address
        }
    }
}

// MARK: - Block Data Transfer (LDM/STM)

extension ARM7TDMI {

    static func armBlockTransfer(_ cpu: ARM7TDMI, _ opcode: UInt32) {
        let rn = Int((opcode >> 16) & 0xF)
        let isLoad = (opcode >> 20) & 1 != 0
        let writeBack = (opcode >> 21) & 1 != 0
        let sBit = (opcode >> 22) & 1 != 0
        let addOffset = (opcode >> 23) & 1 != 0
        let preIndex = (opcode >> 24) & 1 != 0
        let regList = opcode & 0xFFFF

        var base = cpu.regs[rn]
        let regCount = UInt32(regList.nonzeroBitCount)

        // Calculate start address based on addressing mode
        var address: UInt32
        if addOffset {
            address = preIndex ? base &+ 4 : base
        } else {
            address = preIndex ? base &- regCount &* 4 : base &- regCount &* 4 &+ 4
        }

        let useUserBank = sBit && (!isLoad || regList & (1 << 15) == 0)
        let oldMode = cpu.regs.cpsr.mode
        if useUserBank { cpu.regs.switchMode(to: .user) }

        // Transfer registers
        for i in 0..<16 {
            guard regList & (1 << i) != 0 else { continue }

            if isLoad {
                cpu.regs[i] = cpu.bus.read32(address)
            } else {
                let val = i == 15 ? cpu.regs.pc &+ 4 : cpu.regs[i]
                cpu.bus.write32(address, val)
            }
            address &+= 4
        }

        if useUserBank { cpu.regs.switchMode(to: oldMode) }

        // Write-back
        if writeBack && (!isLoad || regList & (1 << rn) == 0) {
            if addOffset {
                cpu.regs[rn] = base &+ regCount &* 4
            } else {
                cpu.regs[rn] = base &- regCount &* 4
            }
        }

        // If S-bit and loading PC, restore CPSR from SPSR
        if isLoad && regList & (1 << 15) != 0 {
            if sBit {
                let spsr = cpu.regs.readSPSR()
                let newMode = CPUMode(bits: UInt8(spsr & 0x1F)) ?? .system
                cpu.regs.switchMode(to: newMode)
                cpu.regs.cpsr.rawValue = spsr
            }
            cpu.flushPipeline()
        }
    }
}

// MARK: - Branch

extension ARM7TDMI {

    static func armBranch(_ cpu: ARM7TDMI, _ opcode: UInt32) {
        let link = (opcode >> 24) & 1 != 0
        var offset = opcode & 0x00FFFFFF
        // Sign-extend 24-bit offset
        if offset & 0x800000 != 0 {
            offset |= 0xFF000000
        }
        let signedOffset = Int32(bitPattern: offset) << 2

        if link {
            cpu.regs.lr = cpu.regs.pc &- 4
        }

        cpu.regs.pc = UInt32(bitPattern: Int32(bitPattern: cpu.regs.pc) &+ signedOffset)
        cpu.flushPipeline()
    }

    static func armBX(_ cpu: ARM7TDMI, _ opcode: UInt32) {
        let rm = Int(opcode & 0xF)
        let target = cpu.regs[rm]

        cpu.regs.cpsr.t = target & 1 != 0
        cpu.regs.pc = target & ~1
        cpu.flushPipeline()
    }
}

// MARK: - PSR Transfer

extension ARM7TDMI {

    static func armMRS(_ cpu: ARM7TDMI, _ opcode: UInt32) {
        let rd = Int((opcode >> 12) & 0xF)
        let useSPSR = (opcode >> 22) & 1 != 0

        if useSPSR {
            cpu.regs[rd] = cpu.regs.readSPSR()
        } else {
            cpu.regs[rd] = cpu.regs.cpsr.rawValue
        }
    }

    static func armMSRReg(_ cpu: ARM7TDMI, _ opcode: UInt32) {
        let rm = Int(opcode & 0xF)
        let value = cpu.regs[rm]
        cpu.writePSR(opcode, value: value)
    }

    static func armMSRImm(_ cpu: ARM7TDMI, _ opcode: UInt32) {
        let shift = cpu.decodeImmediateOperand2(opcode)
        cpu.writePSR(opcode, value: shift.value)
    }

    private func writePSR(_ opcode: UInt32, value: UInt32) {
        let useSPSR = (opcode >> 22) & 1 != 0
        let fieldMask = (opcode >> 16) & 0xF

        var mask: UInt32 = 0
        if fieldMask & 1 != 0 { mask |= 0x000000FF } // control
        if fieldMask & 2 != 0 { mask |= 0x0000FF00 } // extension
        if fieldMask & 4 != 0 { mask |= 0x00FF0000 } // status
        if fieldMask & 8 != 0 { mask |= 0xFF000000 } // flags

        // In user mode, can only write flags
        if regs.cpsr.mode == .user { mask &= 0xFF000000 }

        if useSPSR {
            let old = regs.readSPSR()
            regs.writeSPSR((old & ~mask) | (value & mask))
        } else {
            let old = regs.cpsr.rawValue
            let newVal = (old & ~mask) | (value & mask)
            let newMode = CPUMode(bits: UInt8(newVal & 0x1F)) ?? .system
            if newMode != regs.cpsr.mode {
                regs.switchMode(to: newMode)
            }
            regs.cpsr.rawValue = newVal
        }
    }
}

// MARK: - Swap

extension ARM7TDMI {

    static func armSwap(_ cpu: ARM7TDMI, _ opcode: UInt32) {
        let rn = Int((opcode >> 16) & 0xF)
        let rd = Int((opcode >> 12) & 0xF)
        let rm = Int(opcode & 0xF)
        let isByte = (opcode >> 22) & 1 != 0

        let address = cpu.regs[rn]
        if isByte {
            let temp = cpu.bus.read8(address)
            cpu.bus.write8(address, UInt8(truncatingIfNeeded: cpu.regs[rm]))
            cpu.regs[rd] = UInt32(temp)
        } else {
            let temp = cpu.bus.read32(address)
            cpu.bus.write32(address, cpu.regs[rm])
            cpu.regs[rd] = temp
        }
    }
}

// MARK: - SWI

extension ARM7TDMI {

    static func armSWI(_ cpu: ARM7TDMI, _ opcode: UInt32) {
        let comment = (opcode >> 16) & 0xFF
        cpu.handleSWI(comment: comment)
    }
}

// MARK: - Helpers

private extension UInt32 {
    var twosComplement: UInt32 {
        ~self &+ 1
    }
}
