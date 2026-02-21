## ADDED Requirements

### Requirement: Keyboard to GBA button mapping
The system SHALL map keyboard keys to GBA buttons using the following default layout:

| Key       | GBA Button |
|-----------|------------|
| Z         | A          |
| X         | B          |
| A         | L          |
| S         | R          |
| Return    | Start      |
| Backspace | Select     |
| Up        | Up         |
| Down      | Down       |
| Left      | Left       |
| Right     | Right      |

#### Scenario: Key press mapped to GBA button
- **WHEN** the user presses the Z key
- **THEN** `gba.setKeyState(.a, pressed: true)` SHALL be called

#### Scenario: Key release mapped to GBA button
- **WHEN** the user releases the Z key
- **THEN** `gba.setKeyState(.a, pressed: false)` SHALL be called

### Requirement: SDL keyboard event processing
The system SHALL process `SDL_KEYDOWN` and `SDL_KEYUP` events each frame and update GBA key states accordingly. Key repeat events (`event.key.repeat != 0`) SHALL be ignored.

#### Scenario: Key repeat ignored
- **WHEN** a key repeat event is received (key held down)
- **THEN** the event SHALL be ignored and no additional `setKeyState` call SHALL be made

### Requirement: Save state hotkeys
The system SHALL support save state operations via keyboard shortcuts:
- F5: Save state to file
- F8: Load state from file

#### Scenario: Save state with F5
- **WHEN** the user presses F5
- **THEN** `gba.saveState()` SHALL be called and the data SHALL be written to a `.savestate` file

#### Scenario: Load state with F8
- **WHEN** the user presses F8 and a save state file exists
- **THEN** the save state data SHALL be read and `gba.loadState()` SHALL be called

### Requirement: Quit handling
The system SHALL exit cleanly when the user presses Escape or closes the window (`SDL_QUIT` event).

#### Scenario: Escape key exits
- **WHEN** the user presses Escape
- **THEN** the main loop SHALL terminate and cleanup SHALL proceed

#### Scenario: Window close exits
- **WHEN** the user clicks the window close button
- **THEN** the main loop SHALL terminate and cleanup SHALL proceed
