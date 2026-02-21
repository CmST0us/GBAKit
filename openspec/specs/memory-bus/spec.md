## ADDED Requirements

### Requirement: Address space mapping
The Bus SHALL map the 32-bit address space to memory regions using the top 8 bits (address >> 24) as a switch dispatch: 0x00=BIOS (16KB), 0x02=EWRAM (256KB), 0x03=IWRAM (32KB), 0x04=I/O Registers, 0x05=Palette RAM (1KB), 0x06=VRAM (96KB), 0x07=OAM (1KB), 0x08-0x0D=ROM (up to 32MB), 0x0E-0x0F=SRAM. Unmapped addresses SHALL return open bus values.

#### Scenario: Read from EWRAM
- **WHEN** a read is performed at address 0x02000100
- **THEN** the Bus SHALL return the value from EWRAM at offset 0x100

#### Scenario: Read from unmapped address
- **WHEN** a read is performed at address 0x01000000 (unmapped region)
- **THEN** the Bus SHALL return an open bus value (last prefetched opcode)

### Requirement: Multi-width access
The Bus SHALL support 8-bit, 16-bit, and 32-bit read and write operations. Simple memory regions (EWRAM, IWRAM, VRAM, Palette, OAM) SHALL use UnsafeMutableRawPointer with load(fromByteOffset:as:) and storeBytes(of:toByteOffset:as:) for direct memory access.

#### Scenario: 32-bit read from IWRAM
- **WHEN** a 32-bit read is performed at aligned address 0x03000004
- **THEN** a single load(as: UInt32.self) SHALL be performed at offset 0x4 in IWRAM

#### Scenario: 8-bit write to EWRAM
- **WHEN** an 8-bit write of value 0xAB is performed at 0x02001000
- **THEN** a single byte SHALL be stored at offset 0x1000 in EWRAM

### Requirement: Alignment and rotation behavior
For 32-bit reads, the address SHALL be force-aligned to a 4-byte boundary, and the result SHALL be rotated right by (original_address & 3) * 8 bits. For 16-bit reads, the address SHALL be force-aligned to a 2-byte boundary. For 16-bit reads via LDRSH with bit0 set, the result SHALL be sign-extended from bit 7.

#### Scenario: Unaligned 32-bit read
- **WHEN** a 32-bit read is performed at address 0x03000001
- **THEN** the Bus SHALL read from 0x03000000 (aligned) and rotate right the result by 8 bits

#### Scenario: Aligned 16-bit read
- **WHEN** a 16-bit read is performed at address 0x03000002
- **THEN** the Bus SHALL read from 0x03000002 directly without rotation

### Requirement: Memory region mirroring
EWRAM SHALL mirror every 256KB (mask: 0x3FFFF). IWRAM SHALL mirror every 32KB (mask: 0x7FFF). Palette RAM SHALL mirror every 1KB (mask: 0x3FF). OAM SHALL mirror every 1KB (mask: 0x3FF). VRAM SHALL mirror within 128KB, with addresses 0x18000-0x1FFFF mapping back to 0x10000-0x17FFF.

#### Scenario: EWRAM mirror access
- **WHEN** a read is performed at address 0x02040000
- **THEN** the Bus SHALL return the value from EWRAM offset 0x00000 (mirrored)

#### Scenario: VRAM upper mirror
- **WHEN** a read is performed at address 0x06018000
- **THEN** the Bus SHALL return the value from VRAM offset 0x10000

### Requirement: BIOS read protection
The BIOS region SHALL only be readable when the CPU program counter is within the BIOS address range (0x00000000-0x00003FFF). When read from outside the BIOS, the Bus SHALL return the last successfully read BIOS value.

#### Scenario: BIOS read from within BIOS
- **WHEN** the CPU is executing code in BIOS (PC < 0x4000) and reads from BIOS address 0x00000010
- **THEN** the Bus SHALL return the actual BIOS data at that address

#### Scenario: BIOS read from outside BIOS
- **WHEN** the CPU is executing code outside BIOS (PC >= 0x4000) and reads from BIOS address 0x00000010
- **THEN** the Bus SHALL return the last successfully read BIOS value

### Requirement: I/O register dispatch
The I/O region (0x04000000-0x040003FE) SHALL dispatch reads and writes to the appropriate subsystem (PPU, APU, DMA, Timer, Interrupt, Keypad) based on the register address. Each I/O register read/write SHALL trigger the associated side effects in the target subsystem.

#### Scenario: Write to DISPCNT
- **WHEN** a 16-bit write is performed at 0x04000000 (DISPCNT)
- **THEN** the Bus SHALL forward the write to PPU, which SHALL update its display control state

#### Scenario: Read from VCOUNT
- **WHEN** a 16-bit read is performed at 0x04000006 (VCOUNT)
- **THEN** the Bus SHALL return the current scanline number from the PPU

### Requirement: Write restrictions
BIOS SHALL be read-only. ROM SHALL be read-only. OAM and Palette SHALL not support 8-bit writes (8-bit writes SHALL be duplicated across both bytes of the 16-bit unit). VRAM SHALL handle 8-bit writes by duplicating the byte to both halves of the 16-bit unit (for BG VRAM) or ignoring (for OBJ VRAM).

#### Scenario: 8-bit write to Palette RAM
- **WHEN** an 8-bit write of value 0xAB is performed at Palette address 0x05000010
- **THEN** the Bus SHALL write 0xABAB to the 16-bit unit at offset 0x10

#### Scenario: Write to BIOS region
- **WHEN** a write is performed to any BIOS address
- **THEN** the write SHALL be ignored
