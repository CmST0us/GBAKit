## ADDED Requirements

### Requirement: PSG channel 1 - Square wave with sweep
Channel 1 SHALL generate a square wave with frequency sweep. Registers: NR10 (sweep), NR11 (duty/length), NR12 (envelope), NR13/NR14 (frequency/control). Duty cycle options: 12.5%, 25%, 50%, 75%. Sweep SHALL adjust frequency up or down at configurable intervals.

#### Scenario: Channel 1 tone generation
- **WHEN** channel 1 is triggered with duty 50%, frequency 1024, and envelope starting at volume 15 with decrease
- **THEN** the channel SHALL output a 50% duty square wave at the corresponding frequency, with volume decreasing over time per envelope settings

#### Scenario: Sweep overflow
- **WHEN** the sweep calculation causes the frequency to exceed 2047
- **THEN** the channel SHALL be disabled

### Requirement: PSG channel 2 - Square wave
Channel 2 SHALL generate a square wave identical to channel 1 but without sweep functionality. Registers: NR21 (duty/length), NR22 (envelope), NR23/NR24 (frequency/control).

#### Scenario: Channel 2 tone generation
- **WHEN** channel 2 is triggered with duty 25% and frequency 512
- **THEN** the channel SHALL output a 25% duty square wave at the corresponding frequency

### Requirement: PSG channel 3 - Wave
Channel 3 SHALL play samples from a 32-entry 4-bit wave RAM (16 bytes at 0x04000090-0x0400009F). The channel SHALL support two banks (32 or 64 samples), selectable sample rate via frequency register, and volume levels of 0%, 25%, 50%, 75%, 100%.

#### Scenario: Wave channel playback
- **WHEN** channel 3 is triggered with wave RAM containing a sine wave pattern
- **THEN** the channel SHALL output samples sequentially from the wave RAM at the configured frequency

#### Scenario: Wave RAM bank switching
- **WHEN** the dimension bit is set for 64-sample mode
- **THEN** both wave RAM banks (32 samples each) SHALL be used in sequence

### Requirement: PSG channel 4 - Noise
Channel 4 SHALL generate pseudo-random noise using a linear feedback shift register (LFSR). The LFSR SHALL support 15-bit and 7-bit modes. Registers: NR41 (length), NR42 (envelope), NR43 (polynomial counter), NR44 (control).

#### Scenario: 15-bit noise generation
- **WHEN** channel 4 is triggered with 15-bit LFSR mode
- **THEN** the channel SHALL generate noise using XOR of bits 0 and 1, with the result fed back to bit 14

#### Scenario: 7-bit noise generation
- **WHEN** channel 4 is triggered with 7-bit LFSR mode
- **THEN** the channel SHALL additionally feed the XOR result to bit 6, producing a more regular/metallic sound

### Requirement: DirectSound channels A and B
Two DirectSound channels (FIFO A, FIFO B) SHALL play 8-bit signed PCM samples from 32-byte FIFOs. DMA SHALL refill the FIFO when it drops to 16 bytes. Each channel SHALL be assignable to left/right outputs, and the volume SHALL be selectable as 50% or 100%. The sample rate is derived from Timer 0 or Timer 1 overflow.

#### Scenario: FIFO A playback via Timer 0
- **WHEN** DirectSound A is configured with Timer 0 as its sample rate timer
- **THEN** each Timer 0 overflow SHALL cause the next sample to be read from FIFO A and sent to the DAC

#### Scenario: FIFO refill via DMA
- **WHEN** FIFO A has 16 or fewer bytes remaining
- **THEN** a DMA request SHALL be issued to refill the FIFO with 16 bytes (4 words)

### Requirement: Audio mixing and output
The APU SHALL mix all 6 channels (4 PSG + 2 DirectSound) into a stereo output. PSG channels SHALL be individually assignable to left/right speakers via SOUNDCNT_L. Master volume for PSG (0-7) and DirectSound output ratio SHALL be configurable via SOUNDCNT_H. The final mixed output SHALL be provided as 16-bit signed PCM samples.

#### Scenario: Stereo mixing
- **WHEN** channel 1 is assigned to left only and DirectSound A is assigned to right only
- **THEN** the left output SHALL contain channel 1 but not DirectSound A, and the right output SHALL contain DirectSound A but not channel 1

### Requirement: Audio sample buffer
The APU SHALL generate audio samples at a configurable rate (default 32768Hz) into a ring buffer. The public API SHALL provide a method to read available samples from the buffer.

#### Scenario: Sample buffer read
- **WHEN** the frontend requests audio samples
- **THEN** the APU SHALL return the available stereo samples from the ring buffer and advance the read pointer
