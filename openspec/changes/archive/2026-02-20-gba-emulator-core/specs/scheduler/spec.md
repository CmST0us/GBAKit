## ADDED Requirements

### Requirement: Event-driven scheduling
The Scheduler SHALL maintain a sorted event queue ordered by target cycle. The CPU SHALL execute instructions freely until the next event's target cycle is reached, at which point the event handler SHALL be invoked. The scheduler SHALL track the current cycle count as a UInt64.

#### Scenario: CPU runs to next event
- **WHEN** the current cycle is 1000 and the next event is at cycle 1232
- **THEN** the CPU SHALL execute instructions consuming up to 232 cycles before the scheduler fires the event

#### Scenario: Event fires at exact cycle
- **WHEN** the current cycle reaches or exceeds an event's target cycle
- **THEN** the event handler SHALL be invoked with the scheduler's current cycle

### Requirement: Event types
The Scheduler SHALL support the following event types: PPU HBlank, PPU HBlank End (start of next scanline), PPU VBlank, Timer 0-3 overflow, DMA transfers, and APU sample generation. Each event type SHALL have a unique identifier.

#### Scenario: PPU scanline events
- **WHEN** a frame begins
- **THEN** the scheduler SHALL have PPU HBlank events scheduled every 1232 cycles (960 HDraw + 272 HBlank)

#### Scenario: Timer overflow event
- **WHEN** Timer 0 is enabled with a prescaler and initial value
- **THEN** the scheduler SHALL calculate the overflow cycle and schedule a timer overflow event

### Requirement: Event scheduling and cancellation
The Scheduler SHALL provide methods to schedule a new event at a specific cycle, reschedule an existing event to a new cycle, and cancel a pending event. Scheduling SHALL maintain sorted order. Duplicate event types SHALL replace the existing event.

#### Scenario: Schedule new event
- **WHEN** a PPU HBlank event is scheduled for cycle 960
- **THEN** the event SHALL be inserted into the queue at the correct sorted position

#### Scenario: Cancel event
- **WHEN** a Timer overflow event is cancelled (e.g., timer disabled)
- **THEN** the event SHALL be removed from the queue and not fire

### Requirement: Cycle accounting
The Scheduler SHALL accurately track cycles consumed by CPU instruction execution, memory access wait states, and internal cycles. The CPU SHALL report cycles consumed after each instruction to the scheduler.

#### Scenario: Instruction cycle tracking
- **WHEN** the CPU executes an LDR instruction with 1 S-cycle and 1 N-cycle and 1 I-cycle
- **THEN** the scheduler's current cycle SHALL advance by the total number of cycles (considering wait states)
