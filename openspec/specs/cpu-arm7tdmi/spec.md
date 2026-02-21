## ADDED Requirements

### Requirement: ARM instruction set execution
The CPU SHALL decode and execute all ARM (32-bit) instructions via a 4096-entry lookup table indexed by bits[27:20] concatenated with bits[7:4]. Supported instruction categories: Data Processing, Multiply, Multiply Long, Single Data Transfer, Halfword/Signed Data Transfer, Block Data Transfer, Single Data Swap, Branch, Branch and Exchange, PSR Transfer, Software Interrupt.

#### Scenario: ARM data processing with register operand
- **WHEN** the CPU executes an ARM data processing instruction (e.g. ADD R0, R1, R2)
- **THEN** the result SHALL be computed using the ALU operation specified by bits[24:21], the barrel shifter SHALL process the second operand, and if the S bit is set, CPSR flags SHALL be updated

#### Scenario: ARM data processing with immediate operand
- **WHEN** the CPU executes an ARM data processing instruction with immediate operand (bit[25]=1)
- **THEN** the 8-bit immediate SHALL be rotated right by (rotate_imm * 2) positions, and if S bit is set and rotate is non-zero, the carry flag SHALL be updated from bit[31] of the result

#### Scenario: ARM branch instruction
- **WHEN** the CPU executes a B/BL instruction
- **THEN** the 24-bit signed offset SHALL be sign-extended, shifted left by 2, and added to PC; if the L bit is set, the current PC SHALL be saved to LR

### Requirement: Thumb instruction set execution
The CPU SHALL decode and execute all Thumb (16-bit) instructions via a 1024-entry lookup table indexed by bits[15:6]. All 19 Thumb formats SHALL be supported.

#### Scenario: Thumb move shifted register
- **WHEN** the CPU executes a Thumb LSL/LSR/ASR Rd, Rs, #Offset instruction
- **THEN** Rs SHALL be shifted by the 5-bit immediate using the specified shift type, the result stored in Rd, and N/Z flags updated; C flag updated based on shift carry out

#### Scenario: Thumb long branch with link
- **WHEN** the CPU executes the two-instruction BL sequence (Format 19)
- **THEN** the first instruction SHALL set up the high 11 bits of the offset in LR, and the second instruction SHALL combine with the low 11 bits, save the return address in LR, and branch to the target

### Requirement: Conditional execution
Every ARM instruction SHALL be conditionally executed based on bits[31:28] of the opcode. The condition check SHALL occur before instruction dispatch. The 15 conditions (EQ, NE, CS, CC, MI, PL, VS, VC, HI, LS, GE, LT, GT, LE, AL) SHALL be evaluated against CPSR N, Z, C, V flags.

#### Scenario: Conditional instruction skipped
- **WHEN** an ARM instruction with condition NE is fetched and CPSR.Z is set (equal)
- **THEN** the instruction SHALL NOT be executed, but 1 S-cycle SHALL still be consumed

#### Scenario: Always condition
- **WHEN** an ARM instruction with condition AL (0xE) is fetched
- **THEN** the instruction SHALL always be executed regardless of flag state

### Requirement: Register file with mode banking
The CPU SHALL maintain 37 physical registers. At any time, 16 GPR (r0-r15) and CPSR are visible. When CPU mode changes, banked registers (r13/r14 for each mode, r8-r12 for FIQ) SHALL be swapped. CPSR flag bits (N, Z, C, V) SHALL be stored as individual Bool values for fast access.

#### Scenario: Mode switch to IRQ
- **WHEN** an IRQ exception is taken
- **THEN** the current r13 and r14 SHALL be saved to the current mode's bank, r13_irq and r14_irq SHALL be loaded, SPSR_irq SHALL be set to the current CPSR, and CPSR mode bits SHALL be set to IRQ mode

#### Scenario: Register access performance
- **WHEN** any instruction reads or writes a GPR
- **THEN** the access SHALL be a direct array index operation (gpr[n]) without indirection through mapping tables

### Requirement: Barrel shifter
The CPU SHALL implement a barrel shifter supporting LSL, LSR, ASR, ROR shift types with both 5-bit immediate and register-specified shift amounts. When immediate shift amount is 0: LSL#0 SHALL be no-op, LSR#0 SHALL behave as LSR#32, ASR#0 as ASR#32, ROR#0 as RRX (rotate right through carry by 1). The barrel shifter SHALL output both the shifted value and the carry flag.

#### Scenario: ROR with immediate zero (RRX)
- **WHEN** the barrel shifter processes ROR with immediate amount 0
- **THEN** it SHALL perform RRX: shift right by 1 with the old carry flag inserted at bit 31, and the carry out SHALL be the old bit 0

#### Scenario: Register-specified shift amount
- **WHEN** the shift amount comes from a register (Rs)
- **THEN** only the bottom 8 bits of Rs SHALL be used as the shift amount, and if that amount is 0, the value and carry flag SHALL be unchanged

### Requirement: 3-stage pipeline emulation
The CPU SHALL model the 3-stage pipeline (Fetch/Decode/Execute) such that PC reads return current instruction address + 8 in ARM mode and + 4 in Thumb mode. Pipeline flush SHALL occur on any branch or PC write.

#### Scenario: PC value during execution
- **WHEN** an ARM instruction reads R15 (PC)
- **THEN** the value SHALL be the address of the current instruction plus 8

#### Scenario: Pipeline flush on branch
- **WHEN** a branch instruction or direct PC write occurs
- **THEN** the pipeline SHALL be flushed, and the next instructions SHALL be fetched from the new PC value

### Requirement: Exception handling
The CPU SHALL handle exceptions in priority order: Reset > Data Abort > FIQ > IRQ > Prefetch Abort > SWI/Undefined. When an exception occurs, the CPU SHALL switch to the appropriate mode, save PC to LR (adjusted per exception type), save CPSR to SPSR, disable IRQ (and FIQ for FIQ/Reset), switch to ARM state, and jump to the exception vector.

#### Scenario: IRQ exception
- **WHEN** an IRQ is pending and CPSR.I is clear and IME is enabled
- **THEN** the CPU SHALL switch to IRQ mode, save (PC+4) to LR_irq, save CPSR to SPSR_irq, set CPSR.I, clear CPSR.T, and jump to 0x00000018

#### Scenario: SWI exception
- **WHEN** an SWI instruction is executed
- **THEN** the CPU SHALL switch to Supervisor mode, save the next instruction address to LR_svc, save CPSR to SPSR_svc, and jump to 0x00000008
