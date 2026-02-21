## ADDED Requirements

### Requirement: 4 hardware timers
The timer system SHALL support 4 timers (TM0-TM3). Each timer SHALL have a 16-bit counter (TM0CNT_L), a 16-bit reload value, and a control register (TM0CNT_H). The control register SHALL specify: prescaler (1/64/256/1024 CPU cycles), count-up (cascade) mode, IRQ on overflow enable, and timer enable.

#### Scenario: Basic timer counting
- **WHEN** Timer 0 is enabled with prescaler 1 and reload value 0xFF00
- **THEN** the timer SHALL count from 0xFF00 at 16.78MHz and overflow after 256 ticks (256 CPU cycles)

#### Scenario: Timer with prescaler
- **WHEN** Timer 1 is enabled with prescaler 256
- **THEN** the timer SHALL increment once every 256 CPU cycles

### Requirement: Cascade (count-up) mode
When a timer's count-up bit is set, it SHALL increment by 1 each time the preceding timer (TM(n-1)) overflows instead of using the prescaler clock. Timer 0 SHALL NOT support cascade mode (count-up bit is ignored).

#### Scenario: Timer cascade chain
- **WHEN** Timer 0 prescaler is 1, Timer 1 is in cascade mode
- **THEN** Timer 1 SHALL increment by 1 each time Timer 0 overflows (every 65536 cycles at prescaler 1 from reload 0)

### Requirement: Timer overflow behavior
When a timer's counter overflows (wraps past 0xFFFF), it SHALL reload from the reload value. If IRQ is enabled for that timer, a timer overflow IRQ SHALL be requested. If the next timer is in cascade mode, it SHALL be incremented.

#### Scenario: Timer overflow with IRQ
- **WHEN** Timer 2 overflows and its IRQ enable bit is set
- **THEN** the timer SHALL reload its counter from the reload value AND request a Timer 2 overflow interrupt

### Requirement: Timer read behavior
Reading TM0CNT_L SHALL return the current internal counter value (not the reload value). The scheduler SHALL compute the current timer value based on the elapsed cycles since the timer was started, without updating every cycle.

#### Scenario: Read timer counter mid-count
- **WHEN** Timer 0 was started with reload 0x0000 and prescaler 1, and 100 cycles have elapsed
- **THEN** reading TM0CNT_L SHALL return 100 (0x0064)
