import Testing
@testable import GBAKit

@Suite("Interrupt Controller")
struct InterruptTests {

    private func makeController() -> InterruptController {
        InterruptController()
    }

    // MARK: - Basic Register Access

    @Test("IE/IME register write and read")
    func ieImeRegisters() {
        let ic = makeController()
        ic.writeIE(0x3FFF)
        #expect(ic.ie == 0x3FFF)

        ic.writeIME(0xFFFF)
        #expect(ic.ime == 1) // only bit 0 used

        ic.writeIME(0)
        #expect(ic.ime == 0)
    }

    // MARK: - Interrupt Request

    @Test("Request interrupt sets IF bit")
    func requestSetsIF() {
        let ic = makeController()
        ic.requestInterrupt(InterruptController.vBlank)
        #expect(ic.interruptFlags == 0x0001)

        ic.requestInterrupt(InterruptController.hBlank)
        #expect(ic.interruptFlags == 0x0003)
    }

    @Test("Multiple interrupt sources accumulate")
    func multipleInterruptSources() {
        let ic = makeController()
        ic.requestInterrupt(InterruptController.timer0)
        ic.requestInterrupt(InterruptController.timer1)
        ic.requestInterrupt(InterruptController.dma0)
        #expect(ic.interruptFlags == 0x0118) // bits 3,4,8
    }

    // MARK: - Acknowledge (Write-1-to-Clear)

    @Test("Acknowledge clears specific IF bits")
    func acknowledgeIF() {
        let ic = makeController()
        ic.requestInterrupt(InterruptController.vBlank)
        ic.requestInterrupt(InterruptController.hBlank)
        #expect(ic.interruptFlags == 0x0003)

        ic.acknowledgeIF(0x0001) // clear VBlank only
        #expect(ic.interruptFlags == 0x0002) // HBlank remains
    }

    @Test("Acknowledge with 0 does not clear anything")
    func acknowledgeZero() {
        let ic = makeController()
        ic.requestInterrupt(InterruptController.vBlank)
        ic.acknowledgeIF(0)
        #expect(ic.interruptFlags == 0x0001)
    }

    @Test("Acknowledge all bits clears IF")
    func acknowledgeAll() {
        let ic = makeController()
        ic.requestInterrupt(0x3FFF)
        ic.acknowledgeIF(0x3FFF)
        #expect(ic.interruptFlags == 0)
    }

    // MARK: - Pending Check

    @Test("Interrupt pending when IME=1 and IE & IF != 0")
    func pendingCheck() {
        let ic = makeController()
        ic.writeIME(1)
        ic.writeIE(InterruptController.vBlank)
        ic.requestInterrupt(InterruptController.vBlank)
        #expect(ic.hasPendingInterrupt() == true)
    }

    @Test("Not pending when IME=0")
    func notPendingIMEOff() {
        let ic = makeController()
        ic.writeIME(0)
        ic.writeIE(InterruptController.vBlank)
        ic.requestInterrupt(InterruptController.vBlank)
        #expect(ic.hasPendingInterrupt() == false)
    }

    @Test("Not pending when IE does not match IF")
    func notPendingIEMismatch() {
        let ic = makeController()
        ic.writeIME(1)
        ic.writeIE(InterruptController.hBlank)     // enable HBlank
        ic.requestInterrupt(InterruptController.vBlank) // but VBlank fires
        #expect(ic.hasPendingInterrupt() == false)
    }

    // MARK: - HALT

    @Test("HALT sets halted flag")
    func haltSetsFlag() {
        let ic = makeController()
        ic.requestHalt()
        #expect(ic.halted == true)
    }

    @Test("HALT wakes on enabled interrupt")
    func haltWakesOnInterrupt() {
        let ic = makeController()
        ic.writeIE(InterruptController.vBlank)
        ic.requestHalt()
        #expect(ic.halted == true)

        ic.requestInterrupt(InterruptController.vBlank)
        #expect(ic.halted == false) // woke up
    }

    @Test("HALT does NOT wake on disabled interrupt")
    func haltDoesNotWakeOnDisabled() {
        let ic = makeController()
        ic.writeIE(0) // nothing enabled
        ic.requestHalt()

        ic.requestInterrupt(InterruptController.vBlank)
        #expect(ic.halted == true) // still halted
    }

    @Test("clearHalt resets halted flag")
    func clearHaltResetsFlag() {
        let ic = makeController()
        ic.requestHalt()
        ic.clearHalt()
        #expect(ic.halted == false)
    }

    // MARK: - Interrupt Source Helpers

    @Test("Timer interrupt bit helper returns correct bits")
    func timerBitHelper() {
        #expect(InterruptController.timer(0) == InterruptController.timer0)
        #expect(InterruptController.timer(1) == InterruptController.timer1)
        #expect(InterruptController.timer(2) == InterruptController.timer2)
        #expect(InterruptController.timer(3) == InterruptController.timer3)
    }

    @Test("DMA interrupt bit helper returns correct bits")
    func dmaBitHelper() {
        #expect(InterruptController.dma(0) == InterruptController.dma0)
        #expect(InterruptController.dma(1) == InterruptController.dma1)
        #expect(InterruptController.dma(2) == InterruptController.dma2)
        #expect(InterruptController.dma(3) == InterruptController.dma3)
    }
}
