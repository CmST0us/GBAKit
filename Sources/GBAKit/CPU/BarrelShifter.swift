/// Barrel shifter shift types.
enum ShiftType: UInt8 {
    case lsl = 0 // Logical Shift Left
    case lsr = 1 // Logical Shift Right
    case asr = 2 // Arithmetic Shift Right
    case ror = 3 // Rotate Right
}

/// Result of a barrel shift operation: shifted value + carry out.
struct ShiftResult {
    var value: UInt32
    var carry: Bool
}

extension ARM7TDMI {

    // MARK: - Immediate Shift (5-bit amount encoded in instruction)

    /// Barrel shift with immediate shift amount.
    /// When amount is 0, special behaviors apply per ARM spec.
    func barrelShiftImmediate(
        value: UInt32,
        type: ShiftType,
        amount: UInt8
    ) -> ShiftResult {
        switch type {
        case .lsl:
            if amount == 0 {
                return ShiftResult(value: value, carry: regs.cpsr.c)
            }
            let carry = (value >> (32 - amount)) & 1 != 0
            return ShiftResult(value: value << amount, carry: carry)

        case .lsr:
            // LSR#0 → LSR#32
            if amount == 0 {
                return ShiftResult(value: 0, carry: value >> 31 != 0)
            }
            let carry = (value >> (amount - 1)) & 1 != 0
            return ShiftResult(value: value >> amount, carry: carry)

        case .asr:
            // ASR#0 → ASR#32
            if amount == 0 {
                let bit31 = value >> 31 != 0
                return ShiftResult(value: bit31 ? 0xFFFFFFFF : 0, carry: bit31)
            }
            let carry = (value >> (amount - 1)) & 1 != 0
            let result = UInt32(bitPattern: Int32(bitPattern: value) >> amount)
            return ShiftResult(value: result, carry: carry)

        case .ror:
            // ROR#0 → RRX (rotate right through carry by 1)
            if amount == 0 {
                let carry = value & 1 != 0
                let result = (regs.cpsr.c ? UInt32(1 << 31) : 0) | (value >> 1)
                return ShiftResult(value: result, carry: carry)
            }
            let carry = (value >> (amount - 1)) & 1 != 0
            let result = (value >> amount) | (value << (32 - amount))
            return ShiftResult(value: result, carry: carry)
        }
    }

    // MARK: - Register Shift (amount from Rs[7:0])

    /// Barrel shift with register-specified amount.
    func barrelShiftRegister(
        value: UInt32,
        type: ShiftType,
        amount: UInt8 // Bottom 8 bits of Rs
    ) -> ShiftResult {
        if amount == 0 {
            return ShiftResult(value: value, carry: regs.cpsr.c)
        }

        switch type {
        case .lsl:
            if amount < 32 {
                let carry = (value >> (32 - amount)) & 1 != 0
                return ShiftResult(value: value << amount, carry: carry)
            } else if amount == 32 {
                return ShiftResult(value: 0, carry: value & 1 != 0)
            } else {
                return ShiftResult(value: 0, carry: false)
            }

        case .lsr:
            if amount < 32 {
                let carry = (value >> (amount - 1)) & 1 != 0
                return ShiftResult(value: value >> amount, carry: carry)
            } else if amount == 32 {
                return ShiftResult(value: 0, carry: value >> 31 != 0)
            } else {
                return ShiftResult(value: 0, carry: false)
            }

        case .asr:
            if amount >= 32 {
                let bit31 = value >> 31 != 0
                return ShiftResult(value: bit31 ? 0xFFFFFFFF : 0, carry: bit31)
            }
            let carry = (value >> (amount - 1)) & 1 != 0
            let result = UInt32(bitPattern: Int32(bitPattern: value) >> amount)
            return ShiftResult(value: result, carry: carry)

        case .ror:
            let effective = amount & 31
            if effective == 0 {
                // Rotate by 32: value unchanged, carry = bit 31
                return ShiftResult(value: value, carry: value >> 31 != 0)
            }
            let carry = (value >> (effective - 1)) & 1 != 0
            let result = (value >> effective) | (value << (32 - effective))
            return ShiftResult(value: result, carry: carry)
        }
    }

    // MARK: - Operand2 Helpers

    /// Decode ARM operand2 for data processing (immediate form).
    /// 8-bit immediate rotated right by (rotate * 2).
    func decodeImmediateOperand2(_ opcode: UInt32) -> ShiftResult {
        let imm = opcode & 0xFF
        let rotate = (opcode >> 8) & 0xF
        if rotate == 0 {
            return ShiftResult(value: imm, carry: regs.cpsr.c)
        }
        let amount = rotate * 2
        let result = (imm >> amount) | (imm << (32 - amount))
        let carry = result >> 31 != 0
        return ShiftResult(value: result, carry: carry)
    }

    /// Decode ARM operand2 for data processing (register form).
    func decodeRegisterOperand2(_ opcode: UInt32) -> ShiftResult {
        let rm = Int(opcode & 0xF)
        let shiftType = ShiftType(rawValue: UInt8((opcode >> 5) & 3))!
        var rmVal = regs[rm]
        if rm == 15 { rmVal &+= 4 } // PC + 12 when used as Rm with register shift

        let bit4 = (opcode >> 4) & 1
        if bit4 == 0 {
            // Immediate shift amount
            let amount = UInt8((opcode >> 7) & 0x1F)
            if rm == 15 && amount == 0 { rmVal = regs.pc } // PC + 8 for normal case
            return barrelShiftImmediate(value: rmVal, type: shiftType, amount: amount)
        } else {
            // Register shift amount
            let rs = Int((opcode >> 8) & 0xF)
            let amount = UInt8(regs[rs] & 0xFF)
            cyclesToAdd += 1 // extra I-cycle for register shift
            return barrelShiftRegister(value: rmVal, type: shiftType, amount: amount)
        }
    }
}
