## ADDED Requirements

### Requirement: Key state register
The keypad SHALL maintain the KEYINPUT register (0x04000130) with 10 bits corresponding to: A (0), B (1), Select (2), Start (3), Right (4), Left (5), Up (6), Down (7), R (8), L (9). Each bit SHALL be 0 when the button is pressed and 1 when released (active-low). Bits 10-15 SHALL always read as 0.

#### Scenario: Read key state
- **WHEN** button A is pressed and button B is released
- **THEN** reading KEYINPUT SHALL return a value with bit 0 = 0 (A pressed) and bit 1 = 1 (B released)

### Requirement: Keypad interrupt
The KEYCNT register (0x04000132) SHALL control keypad interrupts. Bits 0-9 specify which buttons to monitor. Bit 14 enables the keypad IRQ. Bit 15 selects the condition: 0 = logical OR (any selected button), 1 = logical AND (all selected buttons). When the condition is met, a keypad IRQ (IF bit 12) SHALL be requested.

#### Scenario: Keypad IRQ on any button
- **WHEN** KEYCNT has IRQ enabled, OR mode, and buttons A and B selected
- **THEN** pressing either A or B SHALL trigger a keypad interrupt

#### Scenario: Keypad IRQ on all buttons
- **WHEN** KEYCNT has IRQ enabled, AND mode, and buttons Start and Select selected
- **THEN** a keypad interrupt SHALL only trigger when both Start and Select are pressed simultaneously

### Requirement: External key input API
The GBAKit public API SHALL provide a method to set individual key states: `setKeyState(_ key: GBAKey, pressed: Bool)`. The GBAKey enum SHALL include all 10 GBA buttons. Key state changes SHALL immediately update the internal KEYINPUT register.

#### Scenario: Set key via API
- **WHEN** the frontend calls setKeyState(.a, pressed: true)
- **THEN** KEYINPUT bit 0 SHALL be cleared (0 = pressed) and the keypad interrupt condition SHALL be re-evaluated
