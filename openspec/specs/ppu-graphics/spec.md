## ADDED Requirements

### Requirement: Scanline-based rendering
The PPU SHALL render one scanline (240 pixels) at the end of each HBlank period. The visible area is 240×160 pixels. The PPU SHALL cycle through 228 scanlines per frame: 160 visible scanlines (VDraw) followed by 68 VBlank scanlines. Each scanline is 1232 cycles (960 HDraw + 272 HBlank). One frame is 280896 CPU cycles.

#### Scenario: Frame timing
- **WHEN** the PPU processes a complete frame
- **THEN** it SHALL take exactly 280896 CPU cycles (228 scanlines × 1232 cycles)

#### Scenario: VBlank start
- **WHEN** the PPU completes scanline 159
- **THEN** the DISPSTAT VBlank flag SHALL be set, and a VBlank event SHALL be scheduled

### Requirement: Background mode 0 (Tile, 4 layers)
In Mode 0, the PPU SHALL render up to 4 text background layers (BG0-BG3). Each background SHALL support 256-color and 16-color palettes, horizontal/vertical scroll offsets, 4 screen sizes (256×256, 512×256, 256×512, 512×512), and per-layer priority.

#### Scenario: Mode 0 basic rendering
- **WHEN** DISPCNT mode is 0 and BG0 is enabled
- **THEN** the PPU SHALL render BG0 tiles from the configured tilemap base and character base, applying the scroll offset from BG0HOFS/BG0VOFS

#### Scenario: Layer priority
- **WHEN** multiple backgrounds are enabled with different priorities
- **THEN** lower priority number (higher priority) backgrounds SHALL be rendered on top

### Requirement: Background mode 1 (Tile, 2 text + 1 affine)
In Mode 1, the PPU SHALL render BG0 and BG1 as text backgrounds and BG2 as an affine (rotation/scaling) background. BG3 SHALL NOT be available.

#### Scenario: Mode 1 affine background
- **WHEN** DISPCNT mode is 1 and BG2 is enabled
- **THEN** BG2 SHALL be rendered using affine transformation parameters (PA, PB, PC, PD, reference point X/Y)

### Requirement: Background mode 2 (Tile, 2 affine layers)
In Mode 2, the PPU SHALL render BG2 and BG3 as affine backgrounds. BG0 and BG1 SHALL NOT be available.

#### Scenario: Mode 2 dual affine
- **WHEN** DISPCNT mode is 2 and both BG2 and BG3 are enabled
- **THEN** both SHALL be rendered with independent affine transformation parameters

### Requirement: Background modes 3, 4, 5 (Bitmap)
In Mode 3, the PPU SHALL render a single 240×160 direct-color (15-bit) bitmap from VRAM. In Mode 4, the PPU SHALL render a 240×160 8-bit paletted bitmap with page flipping (two frames at 0x06000000 and 0x0600A000). In Mode 5, the PPU SHALL render a 160×128 direct-color bitmap with page flipping.

#### Scenario: Mode 3 bitmap rendering
- **WHEN** DISPCNT mode is 3
- **THEN** each pixel SHALL be read as a 16-bit value from VRAM at offset (y * 240 + x) * 2, with bits[14:0] as BGR555 color

#### Scenario: Mode 4 page flipping
- **WHEN** DISPCNT mode is 4 and display frame bit is 1
- **THEN** the PPU SHALL read palette indices from VRAM page 2 (base 0x0600A000)

### Requirement: Sprite (OBJ) rendering
The PPU SHALL support up to 128 sprites defined in OAM (Object Attribute Memory). Sprites SHALL support sizes from 8×8 to 64×64, 16-color and 256-color palettes, horizontal/vertical flip, semi-transparent mode, OBJ window mode, and per-sprite priority relative to backgrounds.

#### Scenario: Basic sprite rendering
- **WHEN** a sprite is enabled and within the current scanline
- **THEN** the PPU SHALL render the sprite pixels using tile data from OBJ character base, respecting the sprite's position, size, palette, and flip settings

#### Scenario: Affine sprite
- **WHEN** a sprite has the rotation/scaling flag set in OAM attribute 0
- **THEN** the PPU SHALL apply affine transformation using the referenced rotation parameter group (PA, PB, PC, PD)

### Requirement: Window effects
The PPU SHALL support 2 rectangular windows (WIN0, WIN1), an OBJ window, and an outside window. Each window SHALL independently control which backgrounds and sprites are visible within its region.

#### Scenario: Window 0 masking
- **WHEN** WIN0 is enabled with defined bounds and BG1 is disabled inside WIN0
- **THEN** BG1 pixels SHALL NOT be rendered within the WIN0 rectangular region

### Requirement: Color blending effects
The PPU SHALL support alpha blending (configurable first/second target layers with EVA/EVB coefficients), brightness increase (fade to white), and brightness decrease (fade to black) as controlled by BLDCNT and BLDALPHA/BLDY registers.

#### Scenario: Alpha blending
- **WHEN** BLDCNT is set to alpha blend mode with BG0 as first target and BG1 as second target
- **THEN** pixels where BG0 overlaps BG1 SHALL be blended: result = min(31, (BG0 * EVA + BG1 * EVB) >> 4) per RGB channel

### Requirement: Mosaic effect
The PPU SHALL support mosaic effect for backgrounds and sprites independently. The mosaic size (horizontal and vertical stretch) SHALL be controlled by the MOSAIC register.

#### Scenario: BG mosaic
- **WHEN** BG0 has mosaic enabled with horizontal size 4 and vertical size 4
- **THEN** each 4×4 pixel block SHALL display the color of the top-left pixel in that block

### Requirement: DISPSTAT and VCOUNT
The PPU SHALL maintain DISPSTAT register (VBlank flag, HBlank flag, VCounter flag, VBlank IRQ enable, HBlank IRQ enable, VCounter IRQ enable, VCount setting) and VCOUNT register (current scanline 0-227). Flags SHALL be updated at the correct cycle within each scanline.

#### Scenario: VCounter match
- **WHEN** VCOUNT equals the VCount setting in DISPSTAT and VCounter IRQ is enabled
- **THEN** the VCounter flag SHALL be set and a VCounter IRQ SHALL be requested
