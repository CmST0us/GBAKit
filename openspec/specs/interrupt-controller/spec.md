## ADDED Requirements

### Requirement: Interrupt registers
The interrupt controller SHALL maintain three registers: IE (Interrupt Enable, 0x04000200), IF (Interrupt Request Flags, 0x04000202), and IME (Interrupt Master Enable, 0x04000208). An interrupt SHALL be pending when IME is enabled AND (IE & IF) is non-zero AND CPSR.I is clear.

#### Scenario: Interrupt pending check
- **WHEN** IME=1, IE bit 0 (VBlank) is set, IF bit 0 is set, and CPSR.I is clear
- **THEN** the interrupt controller SHALL signal a pending IRQ to the CPU

#### Scenario: Interrupt masked
- **WHEN** IME=1 but CPSR.I is set (IRQ disabled in CPU)
- **THEN** no IRQ SHALL be taken even if IE & IF is non-zero

### Requirement: Interrupt acknowledge
Writing a 1 to a bit in IF SHALL clear (acknowledge) that interrupt flag. Writing 0 SHALL have no effect. This is a write-1-to-clear semantic.

#### Scenario: Acknowledge VBlank interrupt
- **WHEN** IF has bit 0 set (VBlank pending) and a write of 0x0001 is made to IF
- **THEN** bit 0 of IF SHALL be cleared; other bits SHALL be unchanged

### Requirement: Interrupt sources
The following interrupt sources SHALL be supported with their corresponding IF bit positions: VBlank (0), HBlank (1), VCounter Match (2), Timer 0-3 Overflow (3-6), Serial (7), DMA 0-3 (8-11), Keypad (12), Game Pak (13).

#### Scenario: Timer overflow sets IF
- **WHEN** Timer 0 overflows and Timer 0 IRQ is enabled in Timer control
- **THEN** bit 3 of IF SHALL be set

#### Scenario: HBlank interrupt
- **WHEN** HBlank occurs and HBlank IRQ is enabled in DISPSTAT
- **THEN** bit 1 of IF SHALL be set

### Requirement: HALT and STOP
Writing to HALTCNT SHALL put the CPU into low-power mode. In HALT mode, the CPU SHALL stop executing until an enabled interrupt occurs. In STOP mode, all hardware SHALL stop until specific interrupts (keypad, Game Pak) occur.

#### Scenario: HALT until interrupt
- **WHEN** the CPU executes HALT (via BIOS call or HALTCNT write)
- **THEN** the CPU SHALL stop executing and the scheduler SHALL fast-forward to the next event that triggers a pending interrupt
