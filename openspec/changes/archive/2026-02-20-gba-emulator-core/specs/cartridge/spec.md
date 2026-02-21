## ADDED Requirements

### Requirement: ROM loading and header parsing
The cartridge system SHALL load a GBA ROM file (up to 32MB) and parse the ROM header at offset 0x00-0xBF, including: entry point (0x00), Nintendo logo (0x04), game title (0xA0, 12 bytes), game code (0xAC, 4 bytes), maker code (0xB0, 2 bytes), and header checksum (0xBD).

#### Scenario: Load valid ROM
- **WHEN** a ROM file is provided to the cartridge system
- **THEN** the ROM data SHALL be accessible via the memory bus at addresses 0x08000000-0x09FFFFFF (and mirrors at 0x0A/0x0C)

#### Scenario: Parse game title
- **WHEN** a ROM is loaded
- **THEN** the 12-byte ASCII game title SHALL be extracted from offset 0xA0

### Requirement: Save type auto-detection
The cartridge system SHALL detect the save type by scanning the ROM for signature strings: "SRAM_V" → SRAM (32KB), "FLASH_V"/"FLASH512_V" → Flash (64KB), "FLASH1M_V" → Flash (128KB), "EEPROM_V" → EEPROM (512B or 8KB). If no signature is found, the cartridge SHALL default to no save.

#### Scenario: Detect SRAM save
- **WHEN** a ROM contains the string "SRAM_V" in its data
- **THEN** the cartridge system SHALL configure a 32KB SRAM at address 0x0E000000

#### Scenario: Detect Flash 128KB save
- **WHEN** a ROM contains the string "FLASH1M_V"
- **THEN** the cartridge system SHALL configure a 128KB Flash chip with bank switching

### Requirement: SRAM save
SRAM SHALL provide 32KB of byte-addressable persistent storage mapped at 0x0E000000-0x0E007FFF. Only 8-bit reads and writes SHALL be supported. The Bus SHALL restrict SRAM access to 8-bit width.

#### Scenario: SRAM byte read/write
- **WHEN** an 8-bit write of 0x42 is made to 0x0E000100
- **THEN** an 8-bit read from 0x0E000100 SHALL return 0x42

### Requirement: Flash save
Flash SHALL support Sanyo (128KB, two 64KB banks) and Macronix (64KB) chip types. Flash SHALL implement the standard command sequence: write 0xAA to 0x5555, write 0x55 to 0x2AAA, then command byte to 0x5555. Commands SHALL include: chip identification (0x90), erase (0x80), sector erase (0x30), byte program (0xA0), bank switch (0xB0), and terminate ID mode (0xF0).

#### Scenario: Flash chip identification
- **WHEN** the identify command sequence is sent (0xAA→0x5555, 0x55→0x2AAA, 0x90→0x5555)
- **THEN** reading address 0x0E000000 SHALL return the manufacturer ID and 0x0E000001 SHALL return the device ID

#### Scenario: Flash sector erase
- **WHEN** the erase command sequence is sent followed by sector erase (0x30) at a sector address
- **THEN** the 4KB sector at that address SHALL be filled with 0xFF

### Requirement: EEPROM save
EEPROM SHALL support 512 bytes (64 blocks × 8 bytes, 6-bit addressing) and 8KB (1024 blocks × 8 bytes, 14-bit addressing). EEPROM SHALL be accessed via serial bit-stream protocol through DMA at addresses >= 0x0D000000 in the ROM address space. Each read/write operation involves sending a command bit pattern followed by data bits.

#### Scenario: EEPROM 8KB read
- **WHEN** a read request is sent with a 14-bit block address via the serial protocol
- **THEN** 64 bits (8 bytes) SHALL be returned from the specified block

### Requirement: Save persistence
The cartridge system SHALL provide methods to export save data as a Data blob and import save data from a Data blob, allowing the frontend to persist saves to disk.

#### Scenario: Export save data
- **WHEN** exportSaveData() is called
- **THEN** the current save memory contents SHALL be returned as a Data object

#### Scenario: Import save data
- **WHEN** importSaveData(data) is called with valid save data
- **THEN** the save memory SHALL be populated with the provided data
