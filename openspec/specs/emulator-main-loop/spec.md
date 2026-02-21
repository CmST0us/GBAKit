## ADDED Requirements

### Requirement: Frame-based main loop
The system SHALL run a main loop that repeats: process SDL events → run one GBA frame → render framebuffer → delay for timing.

#### Scenario: Normal frame execution
- **WHEN** the main loop is running
- **THEN** each iteration SHALL call event processing, `gba.runFrame()`, render the framebuffer, and apply frame timing delay

### Requirement: Frame timing at ~59.73Hz
The system SHALL target a frame time of ~16.74ms (1000ms / 59.7275Hz). After each frame, the system SHALL calculate elapsed time and delay for the remainder of the frame period. If the frame took longer than the target, no delay SHALL be applied.

#### Scenario: Frame completes within budget
- **WHEN** a frame completes in 10ms
- **THEN** the system SHALL delay ~6.74ms before the next frame

#### Scenario: Frame exceeds budget
- **WHEN** a frame completes in 20ms (over budget)
- **THEN** the system SHALL proceed immediately to the next frame without delay

### Requirement: Event loop integration
The system SHALL poll all pending SDL events at the start of each frame using `SDL_PollEvent` in a loop until no events remain.

#### Scenario: Multiple events per frame
- **WHEN** multiple SDL events are queued (e.g., keydown + keyup)
- **THEN** all events SHALL be processed before running the frame

### Requirement: Graceful shutdown sequence
On exit, the system SHALL: save game data → close audio → destroy renderer → destroy window → call SDL_Quit.

#### Scenario: Ordered cleanup
- **WHEN** the main loop terminates
- **THEN** cleanup SHALL proceed in order: persist save data, close audio device, destroy SDL texture/renderer/window, call SDL_Quit
