import Testing
@testable import GBAKit

@Suite("ARM7TDMI CPU")
struct CPUTests {

    private func makeCPU() -> ARM7TDMI {
        let bus = Bus()
        bus.io = IORegisters()
        bus.cartridge = Cartridge(rom: [])
        let scheduler = Scheduler()
        let cpu = ARM7TDMI(bus: bus, scheduler: scheduler)
        cpu.interrupts = InterruptController()
        // Start in ARM mode at IWRAM
        cpu.regs.cpsr.t = false
        cpu.regs.cpsr.mode = .system
        return cpu
    }

    /// Write a 32-bit ARM instruction to IWRAM and execute it.
    private func executeARM(_ cpu: ARM7TDMI, _ opcode: UInt32, at address: UInt32 = 0x03000000) {
        cpu.bus.write32(address, opcode)
        cpu.invalidatePipeline()
        cpu.regs.pc = address + 8 // ARM: PC = instruction + 8
        cpu.regs.cpsr.t = false
        cpu.step()
    }

    /// Write a 16-bit Thumb instruction to IWRAM and execute it.
    private func executeThumb(_ cpu: ARM7TDMI, _ opcode: UInt16, at address: UInt32 = 0x03000000) {
        cpu.bus.write16(address, opcode)
        cpu.invalidatePipeline()
        cpu.regs.pc = address + 4 // Thumb: PC = instruction + 4
        cpu.regs.cpsr.t = true
        cpu.step()
    }

    // MARK: - ARM Condition Check

    @Test("Condition check: EQ when Z set")
    func conditionEQ() {
        let cpu = makeCPU()
        cpu.regs.cpsr.z = true
        #expect(cpu.checkCondition(0x0) == true)  // EQ
        #expect(cpu.checkCondition(0x1) == false) // NE
    }

    @Test("Condition check: HI when C set and Z clear")
    func conditionHI() {
        let cpu = makeCPU()
        cpu.regs.cpsr.c = true
        cpu.regs.cpsr.z = false
        #expect(cpu.checkCondition(0x8) == true)  // HI
    }

    // MARK: - ARM Data Processing

    @Test("ARM MOV R0, #42")
    func armMov() {
        let cpu = makeCPU()
        // MOV R0, #42  → cond=AL(0xE), op=MOV(0xD), S=0, Rd=0, imm=42
        // 1110 00 1 1101 0 0000 0000 0000 00101010
        let opcode: UInt32 = 0xE3A0002A
        executeARM(cpu, opcode)
        #expect(cpu.regs[0] == 42)
    }

    @Test("ARM ADD R2, R0, R1")
    func armAddReg() {
        let cpu = makeCPU()
        cpu.regs[0] = 10
        cpu.regs[1] = 20
        // ADD R2, R0, R1 → 0xE0802001
        let opcode: UInt32 = 0xE0802001
        executeARM(cpu, opcode)
        #expect(cpu.regs[2] == 30)
    }

    @Test("ARM ADDS sets flags")
    func armAddsFlags() {
        let cpu = makeCPU()
        cpu.regs[0] = 0xFFFFFFFF
        cpu.regs[1] = 1
        // ADDS R2, R0, R1 → 0xE0902001
        let opcode: UInt32 = 0xE0902001
        executeARM(cpu, opcode)
        #expect(cpu.regs[2] == 0)
        #expect(cpu.regs.cpsr.z == true)
        #expect(cpu.regs.cpsr.c == true)
    }

    @Test("ARM SUB R0, R1, #5")
    func armSubImm() {
        let cpu = makeCPU()
        cpu.regs[1] = 100
        // SUBS R0, R1, #5 → 0xE2510005
        let opcode: UInt32 = 0xE2510005
        executeARM(cpu, opcode)
        #expect(cpu.regs[0] == 95)
    }

    @Test("ARM CMP sets flags without write")
    func armCmp() {
        let cpu = makeCPU()
        cpu.regs[0] = 42
        // CMP R0, #42 → 0xE350002A
        let opcode: UInt32 = 0xE350002A
        executeARM(cpu, opcode)
        #expect(cpu.regs.cpsr.z == true)
        #expect(cpu.regs[0] == 42) // unchanged
    }

    @Test("ARM AND, ORR, EOR, BIC")
    func armLogical() {
        let cpu = makeCPU()
        cpu.regs[0] = 0xFF00FF00
        cpu.regs[1] = 0x0F0F0F0F

        // AND R2, R0, R1 → 0xE0002001
        executeARM(cpu, 0xE0002001)
        #expect(cpu.regs[2] == 0x0F000F00)

        // ORR R3, R0, R1 → 0xE1803001
        executeARM(cpu, 0xE1803001)
        #expect(cpu.regs[3] == 0xFF0FFF0F)

        // EOR R4, R0, R1 → 0xE0204001
        executeARM(cpu, 0xE0204001)
        #expect(cpu.regs[4] == 0xF00FF00F)

        // BIC R5, R0, R1 → 0xE1C05001
        executeARM(cpu, 0xE1C05001)
        #expect(cpu.regs[5] == 0xF000F000)
    }

    // MARK: - ARM Multiply

    @Test("ARM MUL R0, R1, R2")
    func armMul() {
        let cpu = makeCPU()
        cpu.regs[1] = 6
        cpu.regs[2] = 7
        // MUL R0, R1, R2 → 0xE0000291
        executeARM(cpu, 0xE0000291)
        #expect(cpu.regs[0] == 42)
    }

    // MARK: - ARM LDR/STR

    @Test("ARM LDR/STR round-trip")
    func armLdrStr() {
        let cpu = makeCPU()
        cpu.regs[0] = 0xDEADBEEF
        cpu.regs[1] = 0x03001000

        // STR R0, [R1] → 0xE5810000
        executeARM(cpu, 0xE5810000)
        #expect(cpu.bus.read32(0x03001000) == 0xDEADBEEF)

        // LDR R2, [R1] → 0xE5912000
        executeARM(cpu, 0xE5912000)
        #expect(cpu.regs[2] == 0xDEADBEEF)
    }

    // MARK: - ARM Branch

    @Test("ARM B (forward)")
    func armBranch() {
        let cpu = makeCPU()
        // B with offset 2 words: branch target = PC + (2 << 2) = PC + 8
        // In ARM mode, at execution time PC = instruction address + 8
        // So target = (0x03000000 + 8) + 8 = 0x03000010
        // After flushPipeline: stored PC = target + 8 (ARM pipeline ahead)
        let pc: UInt32 = 0x03000000
        executeARM(cpu, 0xEA000002, at: pc)
        // After step: regs.pc was advanced by +4 in stepARM (to 0x0300000C),
        // then branch sets pc = regs.pc + offset(8), then flushPipeline adds 8
        // regs.pc at branch execute = 0x0300000C (the post-increment value)
        // offset = 2 << 2 = 8
        // new pc = 0x0300000C + 8 = 0x03000014
        // flushPipeline: pc &= ~3, pc += 8 = 0x0300001C
        #expect(cpu.regs.pc == 0x0300001C)
    }

    @Test("ARM BX switches to Thumb")
    func armBX() {
        let cpu = makeCPU()
        cpu.regs[0] = 0x03000001 // bit0=1 → Thumb mode
        // BX R0 → 0xE12FFF10
        executeARM(cpu, 0xE12FFF10)
        #expect(cpu.regs.cpsr.t == true)
    }

    // MARK: - Barrel Shifter

    @Test("Barrel shifter LSL")
    func barrelShiftLSL() {
        let cpu = makeCPU()
        let result = cpu.barrelShiftImmediate(value: 1, type: .lsl, amount: 4)
        #expect(result.value == 16)
    }

    @Test("Barrel shifter ROR#0 = RRX")
    func barrelShiftRRX() {
        let cpu = makeCPU()
        cpu.regs.cpsr.c = true
        let result = cpu.barrelShiftImmediate(value: 0x00000001, type: .ror, amount: 0)
        #expect(result.value == 0x80000000) // carry (1) inserted at bit 31
        #expect(result.carry == true)       // old bit 0
    }

    @Test("Barrel shifter LSR#0 = LSR#32")
    func barrelShiftLSR32() {
        let cpu = makeCPU()
        let result = cpu.barrelShiftImmediate(value: 0x80000000, type: .lsr, amount: 0)
        #expect(result.value == 0)
        #expect(result.carry == true) // bit 31
    }

    // MARK: - Thumb Instructions

    @Test("Thumb MOV R0, #100")
    func thumbMov() {
        let cpu = makeCPU()
        // MOV R0, #100 → 0010 0_000 01100100 = 0x2064
        executeThumb(cpu, 0x2064)
        #expect(cpu.regs[0] == 100)
    }

    @Test("Thumb ADD R0, R0, #3")
    func thumbAddImm() {
        let cpu = makeCPU()
        cpu.regs[0] = 10
        // ADD R0, R0, #3 → format 2: 0001110 011 000 000 = 0x1CC0
        executeThumb(cpu, 0x1CC0)
        #expect(cpu.regs[0] == 13)
    }

    @Test("Thumb PUSH/POP round-trip")
    func thumbPushPop() {
        let cpu = makeCPU()
        cpu.regs.sp = 0x03007F00
        cpu.regs[0] = 0xAAAA
        cpu.regs[1] = 0xBBBB

        // PUSH {R0, R1} → 1011 0100 00000011 = 0xB403
        executeThumb(cpu, 0xB403)
        #expect(cpu.regs.sp == 0x03007EF8)

        cpu.regs[0] = 0
        cpu.regs[1] = 0

        // POP {R0, R1} → 1011 1100 00000011 = 0xBC03
        executeThumb(cpu, 0xBC03)
        #expect(cpu.regs[0] == 0xAAAA)
        #expect(cpu.regs[1] == 0xBBBB)
    }

    @Test("Thumb LSL Rd, Rs, #imm")
    func thumbLSL() {
        let cpu = makeCPU()
        cpu.regs[1] = 1
        // LSL R0, R1, #4 → 0000 0 00100 001 000 = 0x0108
        executeThumb(cpu, 0x0108)
        #expect(cpu.regs[0] == 16)
    }

    // MARK: - Exception Handling

    @Test("IRQ exception saves state correctly")
    func irqException() {
        let cpu = makeCPU()
        cpu.regs.pc = 0x03000008  // pretend we're at 0x03000000 (PC+8)
        cpu.regs.cpsr.mode = .system
        let savedCPSR = cpu.regs.cpsr.rawValue

        cpu.handleIRQ()

        #expect(cpu.regs.cpsr.mode == .irq)
        #expect(cpu.regs.cpsr.i == true)
        #expect(cpu.regs.cpsr.t == false)
        #expect(cpu.regs.readSPSR() == savedCPSR)
        // PC should be at IRQ vector + 8 (pipeline)
        #expect(cpu.regs.pc == 0x00000018 + 8)
    }
}
