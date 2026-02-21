## ADDED Requirements

### Requirement: ROM file argument
The system SHALL accept a positional command-line argument specifying the path to a GBA ROM file (`.gba`). If no ROM path is provided, the system SHALL print usage information and exit with code 1.

#### Scenario: Valid ROM path
- **WHEN** the user runs `GBARunner game.gba`
- **THEN** the ROM file SHALL be loaded and emulation SHALL start

#### Scenario: Missing ROM argument
- **WHEN** the user runs `GBARunner` with no arguments
- **THEN** usage information SHALL be printed to stderr and the process SHALL exit with code 1

#### Scenario: ROM file not found
- **WHEN** the user specifies a ROM path that does not exist
- **THEN** an error message SHALL be printed and the process SHALL exit with code 1

### Requirement: Optional BIOS file
The system SHALL accept an optional `--bios <path>` argument to load a GBA BIOS file. If not provided, GBAKit's HLE BIOS SHALL be used.

#### Scenario: BIOS provided
- **WHEN** the user runs `GBARunner game.gba --bios bios.bin`
- **THEN** the BIOS file SHALL be loaded and passed to `GBA(bios:rom:)`

#### Scenario: No BIOS (default HLE)
- **WHEN** the user runs `GBARunner game.gba` without `--bios`
- **THEN** `GBA(rom:)` SHALL be called with `bios: nil` to use HLE mode

### Requirement: Optional scale factor
The system SHALL accept an optional `--scale <N>` argument (integer, 1-10) to set the window scale. Default is 3.

#### Scenario: Custom scale
- **WHEN** the user runs `GBARunner game.gba --scale 5`
- **THEN** the window SHALL be created at 1200×800 pixels

#### Scenario: Invalid scale
- **WHEN** the user provides `--scale 0` or `--scale 99`
- **THEN** an error message SHALL be printed and the process SHALL exit with code 1

### Requirement: Save data persistence
The system SHALL automatically load `.sav` file (same directory, same base name as ROM) on startup if it exists, and save on exit.

#### Scenario: Save file exists on startup
- **WHEN** the ROM is `game.gba` and `game.sav` exists in the same directory
- **THEN** `gba.importSaveData()` SHALL be called with the save file contents at startup

#### Scenario: Save on exit
- **WHEN** the emulator exits normally
- **THEN** `gba.exportSaveData()` SHALL be called and the result SHALL be written to `game.sav`

### Requirement: Save state file management
Save state files SHALL use the naming convention `<rom-basename>.savestate` in the same directory as the ROM.

#### Scenario: Save state file path
- **WHEN** the ROM path is `/path/to/game.gba`
- **THEN** the save state file SHALL be `/path/to/game.savestate`
