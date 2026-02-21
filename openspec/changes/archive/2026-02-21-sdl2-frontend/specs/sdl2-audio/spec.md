## ADDED Requirements

### Requirement: SDL2 audio device initialization
The system SHALL open an SDL2 audio device with 32768Hz sample rate, S16 format, 2 channels (stereo), and a buffer size of 1024 samples.

#### Scenario: Audio device opened
- **WHEN** the emulator initializes
- **THEN** an SDL2 audio device SHALL be opened with the specified parameters and unpaused for playback

### Requirement: Audio callback fills buffer from GBA APU
The audio callback SHALL read samples from `gba.readAudioSamples(maxCount:)` and fill the SDL audio buffer. If insufficient samples are available, the remaining buffer SHALL be filled with silence (zero).

#### Scenario: Sufficient samples available
- **WHEN** the audio callback is invoked and the APU has enough samples
- **THEN** the callback SHALL copy the requested number of interleaved stereo samples to the output buffer

#### Scenario: Insufficient samples (underrun)
- **WHEN** the audio callback is invoked but the APU has fewer samples than requested
- **THEN** available samples SHALL be copied and the remaining buffer SHALL be zero-filled

### Requirement: Thread-safe audio access
The audio callback runs on a separate SDL audio thread. Access to the GBA APU ring buffer SHALL be thread-safe without using locks (the ring buffer's atomic read/write positions provide this).

#### Scenario: Concurrent audio and emulation
- **WHEN** the main thread runs `gba.runFrame()` while the audio callback reads samples
- **THEN** no data races or crashes SHALL occur

### Requirement: Audio cleanup
The system SHALL close the audio device on exit.

#### Scenario: Audio shutdown
- **WHEN** the emulator exits
- **THEN** the SDL audio device SHALL be paused and closed before `SDL_Quit`
