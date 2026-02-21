## ADDED Requirements

### Requirement: 4-channel DMA
The DMA controller SHALL support 4 independent channels (DMA0-DMA3) with ascending priority (DMA0 highest). Each channel SHALL have source address (SAD), destination address (DAD), word count (CNT_L), and control (CNT_H) registers. DMA SHALL support 16-bit and 32-bit transfer widths.

#### Scenario: DMA0 immediate transfer
- **WHEN** DMA0 is enabled with start timing "Immediately"
- **THEN** the DMA controller SHALL immediately transfer the specified number of words from source to destination, consuming the appropriate number of bus cycles

#### Scenario: DMA priority
- **WHEN** DMA0 and DMA1 are both triggered simultaneously
- **THEN** DMA0 SHALL execute first (higher priority)

### Requirement: DMA start timing modes
Each DMA channel SHALL support the following start timings: Immediately (0), VBlank (1), HBlank (2), and Special (3). Special timing SHALL be: DMA1/DMA2 = Sound FIFO, DMA3 = Video Capture. HBlank DMA SHALL be triggered at the start of each HBlank during VDraw only.

#### Scenario: HBlank DMA
- **WHEN** DMA3 is configured with HBlank start timing and is enabled
- **THEN** the DMA SHALL transfer the specified words at each HBlank during visible scanlines (0-159)

#### Scenario: Sound FIFO DMA
- **WHEN** DMA1 is configured with Special start timing
- **THEN** the DMA SHALL transfer 4 words (16 bytes) to the FIFO address when the sound FIFO requests data

### Requirement: DMA address control
Source and destination addresses SHALL support 4 address control modes: Increment (+2/+4), Decrement (-2/+4), Fixed, and Increment/Reload (destination only). DMA repeat mode SHALL reload the word count (and destination if Increment/Reload) after each trigger.

#### Scenario: Destination increment/reload with repeat
- **WHEN** DMA is configured with destination Increment/Reload and repeat is enabled
- **THEN** after each DMA trigger completes, the destination address SHALL be reloaded to its original value for the next trigger

### Requirement: DMA-CPU interaction
When DMA is active, the CPU SHALL be halted. DMA SHALL take over the bus and execute transfers at bus speed. After DMA completes, the CPU SHALL resume from where it was halted.

#### Scenario: CPU halt during DMA
- **WHEN** a DMA transfer is triggered during CPU execution
- **THEN** the CPU SHALL stop executing, the DMA SHALL perform all transfers, and the CPU SHALL resume after the DMA completes
