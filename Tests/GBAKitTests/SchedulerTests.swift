import Testing
@testable import GBAKit

@Suite("Scheduler")
struct SchedulerTests {
    @Test("Events fire at correct cycle")
    func eventFiresAtCorrectCycle() {
        let scheduler = Scheduler()
        var fired = false
        scheduler.setHandler(for: .ppuHBlank) { _ in fired = true }
        scheduler.schedule(.ppuHBlank, at: 100)

        scheduler.advance(cycles: 99)
        scheduler.processEvents()
        #expect(!fired)

        scheduler.advance(cycles: 1)
        scheduler.processEvents()
        #expect(fired)
    }

    @Test("Events fire in order by cycle")
    func eventOrdering() {
        let scheduler = Scheduler()
        var order: [EventType] = []

        scheduler.setHandler(for: .timer0Overflow) { _ in order.append(.timer0Overflow) }
        scheduler.setHandler(for: .ppuHBlank) { _ in order.append(.ppuHBlank) }

        scheduler.schedule(.timer0Overflow, at: 200)
        scheduler.schedule(.ppuHBlank, at: 100)

        scheduler.advance(cycles: 200)
        scheduler.processEvents()

        #expect(order == [.ppuHBlank, .timer0Overflow])
    }

    @Test("Cancel removes event")
    func cancelEvent() {
        let scheduler = Scheduler()
        var fired = false
        scheduler.setHandler(for: .ppuVBlank) { _ in fired = true }

        scheduler.schedule(.ppuVBlank, at: 50)
        #expect(scheduler.isScheduled(.ppuVBlank))

        scheduler.cancel(.ppuVBlank)
        #expect(!scheduler.isScheduled(.ppuVBlank))

        scheduler.advance(cycles: 100)
        scheduler.processEvents()
        #expect(!fired)
    }

    @Test("Reschedule updates event cycle")
    func rescheduleEvent() {
        let scheduler = Scheduler()
        var fireCount = 0
        scheduler.setHandler(for: .apuSample) { _ in fireCount += 1 }

        scheduler.schedule(.apuSample, at: 50)
        scheduler.reschedule(.apuSample, at: 150)

        scheduler.advance(cycles: 100)
        scheduler.processEvents()
        #expect(fireCount == 0)

        scheduler.advance(cycles: 50)
        scheduler.processEvents()
        #expect(fireCount == 1)
    }

    @Test("Schedule after adds relative cycles")
    func scheduleAfter() {
        let scheduler = Scheduler()
        scheduler.advance(cycles: 1000)
        scheduler.schedule(.dma, after: 50)

        #expect(scheduler.scheduledCycle(for: .dma) == 1050)
    }

    @Test("Cycles to next event returns correct distance")
    func cyclesToNextEvent() {
        let scheduler = Scheduler()
        scheduler.setHandler(for: .ppuHBlank) { _ in }
        scheduler.schedule(.ppuHBlank, at: 200)

        scheduler.advance(cycles: 50)
        #expect(scheduler.cyclesToNextEvent() == 150)
    }

    @Test("Handler can reschedule itself (recurring event)")
    func recurringEvent() {
        let scheduler = Scheduler()
        var fireCount = 0

        scheduler.setHandler(for: .ppuHBlankEnd) { sched in
            fireCount += 1
            if fireCount < 3 {
                sched.schedule(.ppuHBlankEnd, after: 100)
            }
        }

        scheduler.schedule(.ppuHBlankEnd, at: 100)

        // Fire 1 at cycle 100
        scheduler.advance(cycles: 100)
        scheduler.processEvents()
        #expect(fireCount == 1)

        // Fire 2 at cycle 200
        scheduler.advance(cycles: 100)
        scheduler.processEvents()
        #expect(fireCount == 2)

        // Fire 3 at cycle 300
        scheduler.advance(cycles: 100)
        scheduler.processEvents()
        #expect(fireCount == 3)

        // No more (handler stopped scheduling)
        scheduler.advance(cycles: 100)
        scheduler.processEvents()
        #expect(fireCount == 3)
    }
}
