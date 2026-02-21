## ADDED Requirements

### Requirement: SDL2 window creation
The system SHALL create an SDL2 window with title displaying the ROM name and dimensions of 240×N × 160×N pixels, where N is the integer scale factor (default 3).

#### Scenario: Default window creation
- **WHEN** the emulator starts with a ROM file and no `--scale` argument
- **THEN** the window SHALL be created at 720×480 pixels (3× scale) with the ROM filename in the title

#### Scenario: Custom scale factor
- **WHEN** the emulator starts with `--scale 4`
- **THEN** the window SHALL be created at 960×640 pixels (4× scale)

### Requirement: SDL2 renderer and texture setup
The system SHALL create an SDL2 hardware-accelerated renderer and a streaming texture of 240×160 pixels with `SDL_PIXELFORMAT_ABGR8888` format for direct framebuffer copy.

#### Scenario: Renderer initialization
- **WHEN** the window is created
- **THEN** an SDL renderer with `SDL_RENDERER_ACCELERATED | SDL_RENDERER_PRESENTVSYNC` flags SHALL be created, and a 240×160 streaming texture SHALL be allocated

### Requirement: Framebuffer rendering per frame
The system SHALL copy the GBA framebuffer to the SDL texture and present it to the window each frame.

#### Scenario: Frame display
- **WHEN** `gba.runFrame()` completes
- **THEN** the system SHALL call `SDL_UpdateTexture` with the framebuffer data, `SDL_RenderCopy` to scale the texture to the window, and `SDL_RenderPresent` to display the frame

### Requirement: Pixel format compatibility
The framebuffer data from GBAKit (`[UInt32]` RGBA8888) SHALL be directly compatible with the SDL texture format without per-pixel conversion.

#### Scenario: Zero-copy pixel transfer
- **WHEN** framebuffer data is copied to the texture
- **THEN** the SDL texture format (`SDL_PIXELFORMAT_ABGR8888` on little-endian) SHALL match the GBAKit byte layout, requiring only a memcpy

### Requirement: Clean shutdown
The system SHALL destroy the SDL texture, renderer, and window on exit, and call `SDL_Quit`.

#### Scenario: Normal exit
- **WHEN** the user closes the window or presses the quit key
- **THEN** all SDL rendering resources SHALL be destroyed in reverse creation order before process exit
