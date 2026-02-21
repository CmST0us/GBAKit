import Testing
@testable import GBAKit

@Suite("Register File")
struct RegisterTests {
    @Test("Mode switch preserves banked r13/r14")
    func modeSwitchBankedSPLR() {
        var regs = RegisterFile()

        // Set up user mode SP/LR
        regs.gpr[13] = 0x03007F00
        regs.gpr[14] = 0x08000000

        // Switch to IRQ
        regs.switchMode(to: .irq)
        regs.gpr[13] = 0x03007FA0
        regs.gpr[14] = 0x08001000

        // Switch back to system (same bank as user)
        regs.switchMode(to: .system)
        #expect(regs.gpr[13] == 0x03007F00)
        #expect(regs.gpr[14] == 0x08000000)

        // Switch back to IRQ — should have IRQ's banked values
        regs.switchMode(to: .irq)
        #expect(regs.gpr[13] == 0x03007FA0)
        #expect(regs.gpr[14] == 0x08001000)
    }

    @Test("FIQ mode banks r8-r12")
    func fiqBanking() {
        var regs = RegisterFile()

        // Set user r8-r12
        for i in 8...12 { regs.gpr[i] = UInt32(i * 100) }

        // Switch to FIQ
        regs.switchMode(to: .fiq)
        // FIQ r8-r12 should be fresh (0)
        for i in 8...12 { #expect(regs.gpr[i] == 0) }

        // Set FIQ values
        for i in 8...12 { regs.gpr[i] = UInt32(i * 1000) }

        // Switch back to system
        regs.switchMode(to: .system)
        for i in 8...12 { #expect(regs.gpr[i] == UInt32(i * 100)) }

        // Back to FIQ
        regs.switchMode(to: .fiq)
        for i in 8...12 { #expect(regs.gpr[i] == UInt32(i * 1000)) }
    }

    @Test("CPSR rawValue round-trip")
    func cpsrRoundTrip() {
        var cpsr = CPSR()
        cpsr.n = true
        cpsr.z = false
        cpsr.c = true
        cpsr.v = false
        cpsr.i = true
        cpsr.f = false
        cpsr.t = true
        cpsr.mode = .irq

        let raw = cpsr.rawValue
        var restored = CPSR()
        restored.rawValue = raw

        #expect(restored.n == true)
        #expect(restored.z == false)
        #expect(restored.c == true)
        #expect(restored.v == false)
        #expect(restored.i == true)
        #expect(restored.f == false)
        #expect(restored.t == true)
        #expect(restored.mode == .irq)
    }

    @Test("CPSR rawValue bit positions match ARM spec")
    func cpsrBitPositions() {
        var cpsr = CPSR()
        cpsr.mode = .user  // 0x10
        cpsr.n = true
        #expect(cpsr.rawValue == 0x80000010)

        cpsr.n = false
        cpsr.z = true
        #expect(cpsr.rawValue == 0x40000010)

        cpsr.z = false
        cpsr.c = true
        #expect(cpsr.rawValue == 0x20000010)

        cpsr.c = false
        cpsr.v = true
        #expect(cpsr.rawValue == 0x10000010)

        cpsr.v = false
        cpsr.i = true
        #expect(cpsr.rawValue == 0x00000090)

        cpsr.i = false
        cpsr.t = true
        #expect(cpsr.rawValue == 0x00000030)
    }

    @Test("SPSR read/write per mode")
    func spsrPerMode() {
        var regs = RegisterFile()

        regs.switchMode(to: .irq)
        regs.writeSPSR(0xDEADBEEF)

        regs.switchMode(to: .supervisor)
        regs.writeSPSR(0xCAFEBABE)

        regs.switchMode(to: .irq)
        #expect(regs.readSPSR() == 0xDEADBEEF)

        regs.switchMode(to: .supervisor)
        #expect(regs.readSPSR() == 0xCAFEBABE)
    }

    @Test("CPUMode bank indices are distinct for non-user modes")
    func bankIndices() {
        let modes: [CPUMode] = [.user, .fiq, .irq, .supervisor, .abort, .undefined]
        let indices = modes.map { $0.bankIndex }
        // user(0), fiq(1), irq(2), svc(3), abt(4), und(5) — all unique
        #expect(Set(indices).count == 6)
        // system shares with user
        #expect(CPUMode.system.bankIndex == CPUMode.user.bankIndex)
    }
}
