/// PPU (Picture Processing Unit) — handles all GBA graphics rendering.
///
/// Renders one scanline at each HBlank using a priority-sorted layer compositing system.
/// Supports tile modes (0-2), bitmap modes (3-5), sprites, windows, blending, and mosaic.
final class PPU {

    // MARK: - Registers

    private(set) var dispcnt: UInt16 = 0
    private(set) var greenSwap: UInt16 = 0
    private(set) var vcount: UInt16 = 0
    private var dispstatValue: UInt16 = 0

    private var bgControl = [UInt16](repeating: 0, count: 4)
    private var bgHOFS = [UInt16](repeating: 0, count: 4)
    private var bgVOFS = [UInt16](repeating: 0, count: 4)

    /// Affine parameters: [BG2 PA, PB, PC, PD, RefX_L, RefX_H, RefY_L, RefY_H,
    ///                      BG3 PA, PB, PC, PD, RefX_L, RefX_H, RefY_L, RefY_H]
    private var bgAffine = [UInt16](repeating: 0, count: 16)

    /// Internal affine reference point accumulators (28-bit signed, fixed 8.8).
    private var bgRefX = [Int32](repeating: 0, count: 2) // BG2, BG3
    private var bgRefY = [Int32](repeating: 0, count: 2)

    private var winH = [UInt16](repeating: 0, count: 2)
    private var winV = [UInt16](repeating: 0, count: 2)
    private var winin: UInt16 = 0
    private var winout: UInt16 = 0
    private var mosaic: UInt16 = 0
    private var bldcnt: UInt16 = 0
    private var bldalpha: UInt16 = 0
    private var bldy: UInt16 = 0

    // MARK: - Framebuffer

    private var framebufferA = [UInt32](repeating: 0, count: screenWidth * screenHeight)
    private var framebufferB = [UInt32](repeating: 0, count: screenWidth * screenHeight)
    private var useBufferA = true

    /// Per-scanline layer buffers: [priority][x] → (color, isTransparent)
    /// We use a simpler approach: render each layer into a line buffer, then composite.
    private var bgLineBuffers = [[UInt16]](repeating: [UInt16](repeating: 0x8000, count: screenWidth), count: 4)
    private var objLineBuffer = [UInt16](repeating: 0x8000, count: screenWidth)
    private var objPriorityBuffer = [UInt8](repeating: 4, count: screenWidth)
    private var objIsWindow = [Bool](repeating: false, count: screenWidth)
    private var objIsSemiTransparent = [Bool](repeating: false, count: screenWidth)

    // MARK: - Sub-system References

    weak var bus: Bus?
    weak var scheduler: Scheduler?
    weak var interrupts: InterruptController?
    weak var dma: DMAController?

    // MARK: - Register Reads

    var dispstat: UInt16 { dispstatValue }

    /// The completed framebuffer for the frontend to read.
    var framebuffer: [UInt32] {
        useBufferA ? framebufferB : framebufferA
    }

    // MARK: - Register Writes

    func writeDispcnt(_ value: UInt16) {
        dispcnt = value
    }
    func writeGreenSwap(_ value: UInt16) { greenSwap = value }

    func writeDispstat(_ value: UInt16) {
        // Bits 0-2 are read-only (VBlank, HBlank, VCounter)
        dispstatValue = (dispstatValue & 0x7) | (value & ~0x7)
    }

    func readBGControl(_ reg: UInt32) -> UInt16 {
        bgControl[Int((reg - 0x008) >> 1)]
    }
    func writeBGControl(_ reg: UInt32, _ value: UInt16) {
        bgControl[Int((reg - 0x008) >> 1)] = value
    }

    func writeBGScroll(_ reg: UInt32, _ value: UInt16) {
        let offset = Int(reg - 0x010)
        let bgIndex = offset >> 2
        let isVOFS = (offset & 2) != 0
        guard bgIndex >= 0 && bgIndex < 4 else { return }
        if isVOFS {
            bgVOFS[bgIndex] = value & 0x1FF
        } else {
            bgHOFS[bgIndex] = value & 0x1FF
        }
    }

    func writeBGAffine(_ reg: UInt32, _ value: UInt16) {
        let index = Int(reg - 0x020) >> 1
        guard index >= 0 && index < bgAffine.count else { return }
        bgAffine[index] = value

        // Writing to reference point registers reloads internal accumulators
        let bgOffset = index >= 8 ? 1 : 0 // BG2=0..7, BG3=8..15
        let localIndex = index - bgOffset * 8
        if localIndex == 4 || localIndex == 5 {
            // RefX written
            bgRefX[bgOffset] = signExtend28(
                UInt32(bgAffine[bgOffset * 8 + 4]) | (UInt32(bgAffine[bgOffset * 8 + 5]) << 16)
            )
        } else if localIndex == 6 || localIndex == 7 {
            // RefY written
            bgRefY[bgOffset] = signExtend28(
                UInt32(bgAffine[bgOffset * 8 + 6]) | (UInt32(bgAffine[bgOffset * 8 + 7]) << 16)
            )
        }
    }

    func writeWindow(_ reg: UInt32, _ value: UInt16) {
        switch reg {
        case 0x040: winH[0] = value
        case 0x042: winH[1] = value
        case 0x044: winV[0] = value
        case 0x046: winV[1] = value
        default: break
        }
    }

    func readWININ() -> UInt16 { winin }
    func readWINOUT() -> UInt16 { winout }
    func readBLDCNT() -> UInt16 { bldcnt }
    func readBLDALPHA() -> UInt16 { bldalpha }

    func writeWININ(_ value: UInt16) { winin = value }
    func writeWINOUT(_ value: UInt16) { winout = value }
    func writeMOSAIC(_ value: UInt16) { mosaic = value }
    func writeBLDCNT(_ value: UInt16) { bldcnt = value }
    func writeBLDALPHA(_ value: UInt16) { bldalpha = value }
    func writeBLDY(_ value: UInt16) { bldy = value }

    // MARK: - Scanline State Machine

    /// Start of HDraw (beginning of a new scanline).
    func onHDrawStart() {
        // Update VCounter match flag
        let vcountSetting = UInt16((dispstatValue >> 8) & 0xFF)
        if vcount == vcountSetting {
            dispstatValue |= 0x4 // VCounter flag
            if dispstatValue & 0x20 != 0 { // VCounter IRQ enable
                interrupts?.requestInterrupt(InterruptController.vCounter)
            }
        } else {
            dispstatValue &= ~0x4
        }

        // Clear HBlank flag
        dispstatValue &= ~0x2

        // Schedule HBlank event
        scheduler?.schedule(.ppuHBlank, after: UInt64(cyclesHDraw))
    }

    /// Start of HBlank.
    func onHBlank() {
        // Set HBlank flag
        dispstatValue |= 0x2

        // Render scanline during visible lines
        if vcount < UInt16(scanlinesVisible) {
            renderScanline()

            // HBlank DMA
            dma?.checkHBlankDMA()
        }

        // HBlank IRQ
        if dispstatValue & 0x10 != 0 { // HBlank IRQ enable
            interrupts?.requestInterrupt(InterruptController.hBlank)
        }

        // Schedule end of HBlank → next scanline
        scheduler?.schedule(.ppuHBlankEnd, after: UInt64(cyclesHBlank))
    }

    /// End of HBlank — advance to next scanline.
    func onHBlankEnd() {
        vcount += 1

        if vcount == UInt16(scanlinesVisible) {
            // Entering VBlank
            dispstatValue |= 0x1 // VBlank flag

            if dispstatValue & 0x8 != 0 {
                interrupts?.requestInterrupt(InterruptController.vBlank)
            }

            // VBlank DMA
            dma?.checkVBlankDMA()

            // Swap framebuffers
            useBufferA.toggle()
        } else if vcount >= UInt16(scanlinesPerFrame) {
            // End of frame — wrap to scanline 0
            vcount = 0
            dispstatValue &= ~0x1 // Clear VBlank flag

            // Reload affine reference points at frame start
            reloadAffineReferencePoints()
        }

        // Start next scanline's HDraw
        onHDrawStart()
    }

    /// Register PPU event handlers with the scheduler.
    func registerHandlers() {
        guard let sched = scheduler else { return }

        sched.setHandler(for: .ppuHBlank) { [weak self] _ in
            self?.onHBlank()
        }
        sched.setHandler(for: .ppuHBlankEnd) { [weak self] _ in
            self?.onHBlankEnd()
        }
    }

    /// Start the PPU (call during system init).
    func start() {
        onHDrawStart()
    }

    // MARK: - Scanline Rendering

    private func renderScanline() {
        guard let bus = bus else { return }

        let line = Int(vcount)
        let mode = dispcnt & 7

        // Clear line buffers
        for i in 0..<4 {
            bgLineBuffers[i].withUnsafeMutableBufferPointer { buf in
                buf.update(repeating: 0x8000) // bit 15 = transparent marker
            }
        }
        objLineBuffer.withUnsafeMutableBufferPointer { buf in buf.update(repeating: 0x8000) }
        objPriorityBuffer.withUnsafeMutableBufferPointer { buf in buf.update(repeating: 4) }
        objIsWindow.withUnsafeMutableBufferPointer { buf in buf.update(repeating: false) }
        objIsSemiTransparent.withUnsafeMutableBufferPointer { buf in buf.update(repeating: false) }

        // Render sprites (common to all modes if OBJ enabled)
        if dispcnt & 0x1000 != 0 {
            renderSprites(bus: bus, line: line)
        }

        switch mode {
        case 0:
            renderMode0(bus: bus, line: line)
        case 1:
            renderMode1(bus: bus, line: line)
        case 2:
            renderMode2(bus: bus, line: line)
        case 3:
            renderMode3(bus: bus, line: line)
        case 4:
            renderMode4(bus: bus, line: line)
        case 5:
            renderMode5(bus: bus, line: line)
        default:
            break
        }

        // Composite layers and write to framebuffer
        compositeScanline(line: line, mode: mode, bus: bus)

        // Update affine reference points for next scanline
        updateAffineReferencePoints(mode: mode)
    }

    // MARK: - Bitmap Modes

    private func renderMode3(bus: Bus, line: Int) {
        // 240×160 direct color (15-bit BGR555)
        let baseOffset = line * screenWidth * 2
        for x in 0..<screenWidth {
            let color = bus.vram.load(fromByteOffset: baseOffset + x * 2, as: UInt16.self)
            bgLineBuffers[2][x] = color & 0x7FFF
        }
    }

    private func renderMode4(bus: Bus, line: Int) {
        // 240×160, 8-bit paletted, page flipping
        let page: Int = (dispcnt & 0x10) != 0 ? 0xA000 : 0
        let baseOffset = page + line * screenWidth
        for x in 0..<screenWidth {
            let paletteIndex = bus.vram.load(fromByteOffset: baseOffset + x, as: UInt8.self)
            if paletteIndex != 0 {
                let color = bus.palette.load(fromByteOffset: Int(paletteIndex) * 2, as: UInt16.self)
                bgLineBuffers[2][x] = color & 0x7FFF
            }
        }
    }

    private func renderMode5(bus: Bus, line: Int) {
        // 160×128 direct color, page flipping
        guard line < 128 else { return }
        let page: Int = (dispcnt & 0x10) != 0 ? 0xA000 : 0
        let baseOffset = page + line * 160 * 2
        for x in 0..<160 {
            let color = bus.vram.load(fromByteOffset: baseOffset + x * 2, as: UInt16.self)
            bgLineBuffers[2][x] = color & 0x7FFF
        }
    }

    // MARK: - Tile Modes

    private func renderMode0(bus: Bus, line: Int) {
        for bg in 0..<4 {
            if dispcnt & (0x100 << bg) != 0 {
                renderTextBG(bus: bus, bg: bg, line: line)
            }
        }
    }

    private func renderMode1(bus: Bus, line: Int) {
        for bg in 0..<2 {
            if dispcnt & (0x100 << bg) != 0 {
                renderTextBG(bus: bus, bg: bg, line: line)
            }
        }
        if dispcnt & 0x400 != 0 { // BG2
            renderAffineBG(bus: bus, bg: 2, line: line)
        }
    }

    private func renderMode2(bus: Bus, line: Int) {
        if dispcnt & 0x400 != 0 { // BG2
            renderAffineBG(bus: bus, bg: 2, line: line)
        }
        if dispcnt & 0x800 != 0 { // BG3
            renderAffineBG(bus: bus, bg: 3, line: line)
        }
    }

    // MARK: - Text Background Rendering

    private func renderTextBG(bus: Bus, bg: Int, line: Int) {
        let control = bgControl[bg]
        let charBase = Int((control >> 2) & 3) * 0x4000
        let screenBase = Int((control >> 8) & 0x1F) * 0x800
        let is8bpp = control & 0x80 != 0
        let screenSize = Int((control >> 14) & 3)
        let mosaicEnabled = control & 0x40 != 0

        let scrollX = Int(bgHOFS[bg])
        let scrollY = Int(bgVOFS[bg])

        var effectiveLine = line + scrollY
        if mosaicEnabled {
            let mosaicV = Int((mosaic >> 4) & 0xF) + 1
            effectiveLine = (line / mosaicV) * mosaicV + scrollY
        }

        let pixelWidth: Int
        let pixelHeight: Int
        switch screenSize {
        case 0: pixelWidth = 256; pixelHeight = 256
        case 1: pixelWidth = 512; pixelHeight = 256
        case 2: pixelWidth = 256; pixelHeight = 512
        case 3: pixelWidth = 512; pixelHeight = 512
        default: pixelWidth = 256; pixelHeight = 256
        }

        let wrappedY = effectiveLine % pixelHeight
        let tileY = wrappedY / 8
        let pixY = wrappedY % 8

        // Mosaic: handle horizontal mosaic separately
        if mosaicEnabled {
            let mosaicH = Int((mosaic) & 0xF) + 1
            for x in 0..<screenWidth {
                let effectiveX = (x / mosaicH) * mosaicH + scrollX
                let wrappedX = effectiveX % pixelWidth
                let tileX = wrappedX / 8
                let pixX = wrappedX % 8

                let screenBlockOffset = screenBlockIndex(tileX: tileX, tileY: tileY, screenSize: screenSize)
                let mapAddr = screenBase + screenBlockOffset * 2
                let mapEntry = bus.vram.load(fromByteOffset: mapAddr & 0x1FFFF, as: UInt16.self)

                let tileNum = Int(mapEntry & 0x3FF)
                let hFlip = mapEntry & 0x400 != 0
                let vFlip = mapEntry & 0x800 != 0
                let palBank = Int((mapEntry >> 12) & 0xF)

                let finalPixX = hFlip ? 7 - pixX : pixX
                let finalPixY = vFlip ? 7 - pixY : pixY

                if is8bpp {
                    let tileAddr = charBase + tileNum * 64 + finalPixY * 8 + finalPixX
                    let palIndex = Int(bus.vram.load(fromByteOffset: tileAddr & 0x1FFFF, as: UInt8.self))
                    if palIndex != 0 {
                        bgLineBuffers[bg][x] = bus.palette.load(fromByteOffset: palIndex * 2, as: UInt16.self) & 0x7FFF
                    }
                } else {
                    let tileAddr = charBase + tileNum * 32 + finalPixY * 4 + finalPixX / 2
                    let byte = bus.vram.load(fromByteOffset: tileAddr & 0x1FFFF, as: UInt8.self)
                    let palIndex = Int((finalPixX & 1) == 0 ? byte & 0xF : byte >> 4)
                    if palIndex != 0 {
                        let fullPalIndex = palBank * 16 + palIndex
                        bgLineBuffers[bg][x] = bus.palette.load(fromByteOffset: fullPalIndex * 2, as: UInt16.self) & 0x7FFF
                    }
                }
            }
            return
        }

        // Non-mosaic fast path: process tile-by-tile
        // The first tile may be partial (starting mid-tile), then full tiles, then a partial end tile
        let startPixelX = scrollX % pixelWidth
        var x = 0

        while x < screenWidth {
            let wrappedX = (startPixelX + x) % pixelWidth
            let tileX = wrappedX / 8
            let startPixX = wrappedX % 8

            // Fetch tile data once for up to 8 pixels
            let screenBlockOffset = screenBlockIndex(tileX: tileX, tileY: tileY, screenSize: screenSize)
            let mapAddr = screenBase + screenBlockOffset * 2
            let mapEntry = bus.vram.load(fromByteOffset: mapAddr & 0x1FFFF, as: UInt16.self)

            let tileNum = Int(mapEntry & 0x3FF)
            let hFlip = mapEntry & 0x400 != 0
            let vFlip = mapEntry & 0x800 != 0
            let palBank = Int((mapEntry >> 12) & 0xF)
            let finalPixY = vFlip ? 7 - pixY : pixY

            // How many pixels to draw from this tile
            let pixelsInTile = min(8 - startPixX, screenWidth - x)

            if is8bpp {
                let tileRowBase = charBase + tileNum * 64 + finalPixY * 8
                for p in 0..<pixelsInTile {
                    let pixX = startPixX + p
                    let finalPixX = hFlip ? 7 - pixX : pixX
                    let tileAddr = tileRowBase + finalPixX
                    let palIndex = Int(bus.vram.load(fromByteOffset: tileAddr & 0x1FFFF, as: UInt8.self))
                    if palIndex != 0 {
                        bgLineBuffers[bg][x + p] = bus.palette.load(fromByteOffset: palIndex * 2, as: UInt16.self) & 0x7FFF
                    }
                }
            } else {
                let tileRowBase = charBase + tileNum * 32 + finalPixY * 4
                for p in 0..<pixelsInTile {
                    let pixX = startPixX + p
                    let finalPixX = hFlip ? 7 - pixX : pixX
                    let tileAddr = tileRowBase + finalPixX / 2
                    let byte = bus.vram.load(fromByteOffset: tileAddr & 0x1FFFF, as: UInt8.self)
                    let palIndex = Int((finalPixX & 1) == 0 ? byte & 0xF : byte >> 4)
                    if palIndex != 0 {
                        let fullPalIndex = palBank * 16 + palIndex
                        bgLineBuffers[bg][x + p] = bus.palette.load(fromByteOffset: fullPalIndex * 2, as: UInt16.self) & 0x7FFF
                    }
                }
            }

            x += pixelsInTile
        }
    }

    /// Calculate the tile map entry index for a text background, handling screen blocks.
    private func screenBlockIndex(tileX: Int, tileY: Int, screenSize: Int) -> Int {
        let blockX = tileX / 32
        let blockY = tileY / 32
        let localX = tileX % 32
        let localY = tileY % 32

        var blockOffset = 0
        switch screenSize {
        case 1: // 64×32: blocks 0,1 side by side
            blockOffset = blockX
        case 2: // 32×64: blocks 0,1 stacked
            blockOffset = blockY
        case 3: // 64×64: blocks 0,1 top, 2,3 bottom
            blockOffset = blockX + blockY * 2
        default: break
        }

        return blockOffset * 1024 + localY * 32 + localX
    }

    // MARK: - Affine Background Rendering

    private func renderAffineBG(bus: Bus, bg: Int, line: Int) {
        let control = bgControl[bg]
        let charBase = Int((control >> 2) & 3) * 0x4000
        let screenBase = Int((control >> 8) & 0x1F) * 0x800
        let wrapAround = control & 0x2000 != 0
        let screenSize = Int((control >> 14) & 3)
        let mosaicEnabled = control & 0x40 != 0

        let size = 128 << screenSize // 128, 256, 512, 1024 pixels

        // Get affine parameters
        let affineBase = (bg - 2) * 8
        let pa = Int32(bitPattern: UInt32(bgAffine[affineBase]) & 0xFFFF).signExtend16()
        let pc = Int32(bitPattern: UInt32(bgAffine[affineBase + 2]) & 0xFFFF).signExtend16()

        // Use internal reference points
        let refIndex = bg - 2
        var refX = bgRefX[refIndex]
        var refY = bgRefY[refIndex]

        if mosaicEnabled {
            let mosaicV = Int((mosaic >> 4) & 0xF) + 1
            let mosaicLine = (line / mosaicV) * mosaicV
            let linesBack = line - mosaicLine
            let pb = Int32(bitPattern: UInt32(bgAffine[affineBase + 1]) & 0xFFFF).signExtend16()
            let pd = Int32(bitPattern: UInt32(bgAffine[affineBase + 3]) & 0xFFFF).signExtend16()
            refX -= Int32(linesBack) * pb
            refY -= Int32(linesBack) * pd
        }

        for x in 0..<screenWidth {
            var effectiveX = x
            if mosaicEnabled {
                let mosaicH = Int((mosaic) & 0xF) + 1
                effectiveX = (x / mosaicH) * mosaicH
            }

            let texX = Int(refX + Int32(effectiveX) * pa) >> 8
            let texY = Int(refY + Int32(effectiveX) * pc) >> 8

            var finalX = texX
            var finalY = texY

            if wrapAround {
                finalX = ((finalX % size) + size) % size
                finalY = ((finalY % size) + size) % size
            } else {
                if finalX < 0 || finalX >= size || finalY < 0 || finalY >= size {
                    continue
                }
            }

            let tileX = finalX / 8
            let tileY = finalY / 8
            let pixX = finalX % 8
            let pixY = finalY % 8
            let tilesPerRow = size / 8

            let mapAddr = screenBase + tileY * tilesPerRow + tileX
            let tileNum = Int(bus.vram.load(fromByteOffset: mapAddr & 0x1FFFF, as: UInt8.self))

            let tileAddr = charBase + tileNum * 64 + pixY * 8 + pixX
            let palIndex = Int(bus.vram.load(fromByteOffset: tileAddr & 0x1FFFF, as: UInt8.self))

            if palIndex == 0 { continue }

            let color = bus.palette.load(fromByteOffset: palIndex * 2, as: UInt16.self) & 0x7FFF
            bgLineBuffers[bg][x] = color
        }
    }

    // MARK: - Sprite Rendering

    private func renderSprites(bus: Bus, line: Int) {
        let objMapping1D = dispcnt & 0x40 != 0

        // Iterate OAM entries (128 sprites, lower index = higher priority among same-priority)
        for obj in stride(from: 127, through: 0, by: -1) {
            let oamBase = obj * 8
            let attr0 = bus.oam.load(fromByteOffset: oamBase, as: UInt16.self)
            let attr1 = bus.oam.load(fromByteOffset: oamBase + 2, as: UInt16.self)
            let attr2 = bus.oam.load(fromByteOffset: oamBase + 4, as: UInt16.self)

            let objMode = (attr0 >> 8) & 3
            if objMode == 2 { continue } // hidden/disabled

            let isAffine = attr0 & 0x100 != 0
            let isDoubleSize = isAffine && (attr0 & 0x200 != 0)
            let isSemiTransparent = objMode == 1
            let isObjWindowActual = objMode == 3

            let shape = (attr0 >> 14) & 3
            let sizeField = (attr1 >> 14) & 3
            let (spriteW, spriteH) = spriteSize(shape: Int(shape), size: Int(sizeField))

            var objY = Int(attr0 & 0xFF)
            if objY >= 160 { objY -= 256 }

            let renderH = isDoubleSize ? spriteH * 2 : spriteH
            let renderW = isDoubleSize ? spriteW * 2 : spriteW

            // Check if sprite is on this scanline
            let localY = line - objY
            if localY < 0 || localY >= renderH { continue }

            var objX = Int(attr1 & 0x1FF)
            if objX >= 240 { objX -= 512 }

            let tileNum = Int(attr2 & 0x3FF)
            let priority = Int((attr2 >> 10) & 3)
            let palBank = Int((attr2 >> 12) & 0xF)
            let is8bpp = attr0 & 0x2000 != 0

            let hFlip = !isAffine && (attr1 & 0x1000 != 0)
            let vFlip = !isAffine && (attr1 & 0x2000 != 0)

            let mosaicEnabled = attr0 & 0x1000 != 0

            if isAffine {
                let affineGroup = Int((attr1 >> 9) & 0x1F)
                renderAffineSprite(
                    bus: bus, line: line, objX: objX, objY: objY,
                    spriteW: spriteW, spriteH: spriteH, renderW: renderW, renderH: renderH,
                    tileNum: tileNum, is8bpp: is8bpp, palBank: palBank, priority: priority,
                    affineGroup: affineGroup, objMapping1D: objMapping1D,
                    isSemiTransparent: isSemiTransparent, isObjWindow: isObjWindowActual,
                    mosaicEnabled: mosaicEnabled
                )
            } else {
                renderNormalSprite(
                    bus: bus, line: line, objX: objX, objY: objY,
                    spriteW: spriteW, spriteH: spriteH,
                    tileNum: tileNum, is8bpp: is8bpp, palBank: palBank, priority: priority,
                    hFlip: hFlip, vFlip: vFlip, objMapping1D: objMapping1D,
                    isSemiTransparent: isSemiTransparent, isObjWindow: isObjWindowActual,
                    mosaicEnabled: mosaicEnabled
                )
            }
        }
    }

    private func renderNormalSprite(
        bus: Bus, line: Int, objX: Int, objY: Int,
        spriteW: Int, spriteH: Int,
        tileNum: Int, is8bpp: Bool, palBank: Int, priority: Int,
        hFlip: Bool, vFlip: Bool, objMapping1D: Bool,
        isSemiTransparent: Bool, isObjWindow: Bool, mosaicEnabled: Bool
    ) {
        var localY = line - objY
        if mosaicEnabled {
            let mosaicV = Int((mosaic >> 12) & 0xF) + 1
            localY = (localY / mosaicV) * mosaicV
        }
        if vFlip { localY = spriteH - 1 - localY }

        let tileRow = localY / 8
        let pixY = localY % 8

        let xStart = max(0, objX)
        let xEnd = min(screenWidth, objX + spriteW)
        guard xStart < xEnd else { return }
        for screenX in xStart..<xEnd {
            var localX = screenX - objX
            if mosaicEnabled {
                let mosaicH = Int((mosaic >> 8) & 0xF) + 1
                localX = (localX / mosaicH) * mosaicH
            }
            if hFlip { localX = spriteW - 1 - localX }

            let tileCol = localX / 8
            let pixX = localX % 8

            let color = fetchSpriteTilePixel(
                bus: bus, baseTile: tileNum, tileCol: tileCol, tileRow: tileRow,
                pixX: pixX, pixY: pixY, is8bpp: is8bpp, palBank: palBank,
                spriteW: spriteW, objMapping1D: objMapping1D
            )
            guard let color = color else { continue }

            if isObjWindow {
                objIsWindow[screenX] = true
            } else if priority < objPriorityBuffer[screenX] || objLineBuffer[screenX] & 0x8000 != 0 {
                objLineBuffer[screenX] = color
                objPriorityBuffer[screenX] = UInt8(priority)
                objIsSemiTransparent[screenX] = isSemiTransparent
            }
        }
    }

    private func renderAffineSprite(
        bus: Bus, line: Int, objX: Int, objY: Int,
        spriteW: Int, spriteH: Int, renderW: Int, renderH: Int,
        tileNum: Int, is8bpp: Bool, palBank: Int, priority: Int,
        affineGroup: Int, objMapping1D: Bool,
        isSemiTransparent: Bool, isObjWindow: Bool, mosaicEnabled: Bool
    ) {
        // Read affine parameters from OAM rotation data
        let paramBase = affineGroup * 32
        let pa = Int16(bitPattern: bus.oam.load(fromByteOffset: paramBase + 6, as: UInt16.self))
        let pb = Int16(bitPattern: bus.oam.load(fromByteOffset: paramBase + 14, as: UInt16.self))
        let pc = Int16(bitPattern: bus.oam.load(fromByteOffset: paramBase + 22, as: UInt16.self))
        let pd = Int16(bitPattern: bus.oam.load(fromByteOffset: paramBase + 30, as: UInt16.self))

        let halfW = renderW / 2
        let halfH = renderH / 2
        let centerX = spriteW / 2
        let centerY = spriteH / 2

        var localY = line - objY
        if mosaicEnabled {
            let mosaicV = Int((mosaic >> 12) & 0xF) + 1
            localY = (localY / mosaicV) * mosaicV
        }
        let iry = localY - halfH

        let xStart = max(0, objX)
        let xEnd = min(screenWidth, objX + renderW)
        guard xStart < xEnd else { return }
        for screenX in xStart..<xEnd {
            var localX = screenX - objX
            if mosaicEnabled {
                let mosaicH = Int((mosaic >> 8) & 0xF) + 1
                localX = (localX / mosaicH) * mosaicH
            }
            let irx = localX - halfW

            let texX = (Int(pa) * irx + Int(pb) * iry) >> 8 + centerX
            let texY = (Int(pc) * irx + Int(pd) * iry) >> 8 + centerY

            guard texX >= 0 && texX < spriteW && texY >= 0 && texY < spriteH else { continue }

            let tileCol = texX / 8
            let tileRow = texY / 8
            let pixX = texX % 8
            let pixY = texY % 8

            let color = fetchSpriteTilePixel(
                bus: bus, baseTile: tileNum, tileCol: tileCol, tileRow: tileRow,
                pixX: pixX, pixY: pixY, is8bpp: is8bpp, palBank: palBank,
                spriteW: spriteW, objMapping1D: objMapping1D
            )
            guard let color = color else { continue }

            if isObjWindow {
                objIsWindow[screenX] = true
            } else if priority < objPriorityBuffer[screenX] || objLineBuffer[screenX] & 0x8000 != 0 {
                objLineBuffer[screenX] = color
                objPriorityBuffer[screenX] = UInt8(priority)
                objIsSemiTransparent[screenX] = isSemiTransparent
            }
        }
    }

    private func fetchSpriteTilePixel(
        bus: Bus, baseTile: Int, tileCol: Int, tileRow: Int,
        pixX: Int, pixY: Int, is8bpp: Bool, palBank: Int,
        spriteW: Int, objMapping1D: Bool
    ) -> UInt16? {
        let tileIndex: Int
        if objMapping1D {
            let tilesPerRow = spriteW / 8
            tileIndex = baseTile + tileRow * tilesPerRow * (is8bpp ? 2 : 1) + tileCol * (is8bpp ? 2 : 1)
        } else {
            // 2D mapping: 32 tiles per row (16 for 8bpp since each tile is 2 tile slots)
            tileIndex = baseTile + tileRow * (is8bpp ? 16 : 32) + tileCol * (is8bpp ? 2 : 1)
        }

        let objCharBase = 0x10000 // OBJ character data starts at 0x06010000
        if is8bpp {
            let addr = objCharBase + tileIndex * 32 + pixY * 8 + pixX
            let palIndex = Int(bus.vram.load(fromByteOffset: addr & 0x1FFFF, as: UInt8.self))
            if palIndex == 0 { return nil }
            // OBJ palette is at palette offset 0x200
            return bus.palette.load(fromByteOffset: 0x200 + palIndex * 2, as: UInt16.self) & 0x7FFF
        } else {
            let addr = objCharBase + tileIndex * 32 + pixY * 4 + pixX / 2
            let byte = bus.vram.load(fromByteOffset: addr & 0x1FFFF, as: UInt8.self)
            let palIndex = Int((pixX & 1) == 0 ? byte & 0xF : byte >> 4)
            if palIndex == 0 { return nil }
            let fullIndex = 0x200 + palBank * 16 * 2 + palIndex * 2
            return bus.palette.load(fromByteOffset: fullIndex, as: UInt16.self) & 0x7FFF
        }
    }

    private func spriteSize(shape: Int, size: Int) -> (Int, Int) {
        // shape 0=square, 1=horizontal, 2=vertical
        let sizes: [[(Int, Int)]] = [
            [(8,8), (16,16), (32,32), (64,64)],     // square
            [(16,8), (32,8), (32,16), (64,32)],      // horizontal
            [(8,16), (8,32), (16,32), (32,64)],      // vertical
        ]
        guard shape < 3 && size < 4 else { return (8, 8) }
        return sizes[shape][size]
    }

    // MARK: - Layer Compositing

    private func compositeScanline(line: Int, mode: UInt16, bus: Bus) {
        let lineOffset = line * screenWidth
        let backdrop = bus.palette.load(fromByteOffset: 0, as: UInt16.self) & 0x7FFF

        let windowEnabled = dispcnt & 0xE000 != 0

        // Blend control
        let blendMode = Int((bldcnt >> 6) & 3)
        let blendTarget1 = bldcnt & 0x3F
        let blendTarget2 = (bldcnt >> 8) & 0x3F

        // Pre-sort BGs once per scanline (fixed-size, no heap allocation)
        // Each entry: (bg index, priority). Max 4 BGs.
        var sortedBGList: (Int, Int, Int, Int) = (-1, -1, -1, -1)
        var sortedBGPri: (Int, Int, Int, Int) = (0, 0, 0, 0)
        var sortedBGCount = 0

        // Determine which BGs are enabled for this mode
        let bgMask: UInt16
        switch mode {
        case 0: bgMask = 0x0F00 // BG0-3
        case 1: bgMask = 0x0700 // BG0-2
        case 2: bgMask = 0x0C00 // BG2-3
        case 3, 4, 5: bgMask = 0x0400 // BG2
        default: bgMask = 0
        }

        let enabledBGs = dispcnt & bgMask
        // Collect enabled BGs with their priorities
        for bg in 0..<4 {
            if enabledBGs & (0x100 << bg) != 0 {
                let pri = Int(bgControl[bg] & 3)
                // Insertion sort into fixed tuple (max 4 entries)
                var pos = sortedBGCount
                // Find insertion position
                while pos > 0 {
                    let prevPri: Int
                    let prevBg: Int
                    switch pos - 1 {
                    case 0: prevPri = sortedBGPri.0; prevBg = sortedBGList.0
                    case 1: prevPri = sortedBGPri.1; prevBg = sortedBGList.1
                    case 2: prevPri = sortedBGPri.2; prevBg = sortedBGList.2
                    default: prevPri = sortedBGPri.3; prevBg = sortedBGList.3
                    }
                    if prevPri < pri || (prevPri == pri && prevBg < bg) { break }
                    // Shift element at pos-1 to pos
                    switch pos {
                    case 1: sortedBGList.1 = sortedBGList.0; sortedBGPri.1 = sortedBGPri.0
                    case 2: sortedBGList.2 = sortedBGList.1; sortedBGPri.2 = sortedBGPri.1
                    case 3: sortedBGList.3 = sortedBGList.2; sortedBGPri.3 = sortedBGPri.2
                    default: break
                    }
                    pos -= 1
                }
                switch pos {
                case 0: sortedBGList.0 = bg; sortedBGPri.0 = pri
                case 1: sortedBGList.1 = bg; sortedBGPri.1 = pri
                case 2: sortedBGList.2 = bg; sortedBGPri.2 = pri
                case 3: sortedBGList.3 = bg; sortedBGPri.3 = pri
                default: break
                }
                sortedBGCount += 1
            }
        }

        // Pre-compute blend coefficients
        let eva = min(16, Int(bldalpha & 0x1F))
        let evb = min(16, Int((bldalpha >> 8) & 0x1F))
        let evy = min(16, Int(bldy & 0x1F))

        let writeToA = useBufferA

        for x in 0..<screenWidth {
            let winFlags = windowEnabled ? windowFlags(x: x, line: line) : UInt16(0x3F)

            var topColor = backdrop
            var topLayer = 5
            var secondColor = backdrop
            var secondLayer = 5

            // Check OBJ
            let objEnabled = dispcnt & 0x1000 != 0 && winFlags & 0x10 != 0
            let objColor = objLineBuffer[x]
            let objPri = Int(objPriorityBuffer[x])
            let objValid = objEnabled && objColor & 0x8000 == 0

            // Find top two layers using pre-sorted BG list
            var placed = 0
            var bgIdx = 0
            var objPlaced = false

            while placed < 2 && (bgIdx < sortedBGCount || (objValid && !objPlaced)) {
                let nextBGPri: Int
                if bgIdx < sortedBGCount {
                    switch bgIdx {
                    case 0: nextBGPri = sortedBGPri.0
                    case 1: nextBGPri = sortedBGPri.1
                    case 2: nextBGPri = sortedBGPri.2
                    default: nextBGPri = sortedBGPri.3
                    }
                } else {
                    nextBGPri = Int.max
                }
                let nextOBJPri = (objValid && !objPlaced) ? objPri : Int.max

                if nextOBJPri <= nextBGPri && !objPlaced {
                    if placed == 0 {
                        topColor = objColor; topLayer = 4
                    } else {
                        secondColor = objColor; secondLayer = 4
                    }
                    objPlaced = true
                    placed += 1
                } else if bgIdx < sortedBGCount {
                    let bg: Int
                    switch bgIdx {
                    case 0: bg = sortedBGList.0
                    case 1: bg = sortedBGList.1
                    case 2: bg = sortedBGList.2
                    default: bg = sortedBGList.3
                    }
                    bgIdx += 1
                    // Window check for this BG
                    if winFlags & (1 << bg) == 0 { continue }
                    let bgColor = bgLineBuffers[bg][x]
                    if bgColor & 0x8000 != 0 { continue }
                    if placed == 0 {
                        topColor = bgColor; topLayer = bg
                    } else {
                        secondColor = bgColor; secondLayer = bg
                    }
                    placed += 1
                } else {
                    break
                }
            }

            // Apply blending
            var finalColor = topColor
            let blendEnabled = winFlags & 0x20 != 0

            if blendEnabled {
                let topIsFirstTarget = isBlendTarget(layer: topLayer, mask: blendTarget1)
                let secondIsSecondTarget = isBlendTarget(layer: secondLayer, mask: blendTarget2)
                let forceAlpha = topLayer == 4 && objIsSemiTransparent[x] && secondIsSecondTarget

                if forceAlpha || (blendMode == 1 && topIsFirstTarget && secondIsSecondTarget) {
                    finalColor = alphaBlend(topColor, secondColor, eva: eva, evb: evb)
                } else if blendMode == 2 && topIsFirstTarget && !forceAlpha {
                    finalColor = brightnessIncrease(topColor, evy: evy)
                } else if blendMode == 3 && topIsFirstTarget && !forceAlpha {
                    finalColor = brightnessDecrease(topColor, evy: evy)
                }
            }

            let rgba = bgr555toRGBA(finalColor)
            if writeToA {
                framebufferA[lineOffset + x] = rgba
            } else {
                framebufferB[lineOffset + x] = rgba
            }
        }
    }

    @inline(__always)
    private func isBlendTarget(layer: Int, mask: UInt16) -> Bool {
        if layer < 4 {
            return mask & (1 << layer) != 0
        } else if layer == 4 {
            return mask & 0x10 != 0 // OBJ
        } else {
            return mask & 0x20 != 0 // Backdrop
        }
    }

    // MARK: - Window System

    private func windowFlags(x: Int, line: Int) -> UInt16 {
        let win0Enabled = dispcnt & 0x2000 != 0
        let win1Enabled = dispcnt & 0x4000 != 0
        let objWinEnabled = dispcnt & 0x8000 != 0

        // Check WIN0
        if win0Enabled && isInsideWindow(x: x, line: line, winH: winH[0], winV: winV[0]) {
            return winin & 0x3F
        }

        // Check WIN1
        if win1Enabled && isInsideWindow(x: x, line: line, winH: winH[1], winV: winV[1]) {
            return (winin >> 8) & 0x3F
        }

        // Check OBJ window
        if objWinEnabled && objIsWindow[x] {
            return (winout >> 8) & 0x3F
        }

        // Outside all windows
        return winout & 0x3F
    }

    private func isInsideWindow(x: Int, line: Int, winH: UInt16, winV: UInt16) -> Bool {
        let x1 = Int(winH >> 8)
        let x2 = Int(winH & 0xFF)
        let y1 = Int(winV >> 8)
        let y2 = Int(winV & 0xFF)

        let inH = x2 > x1 ? (x >= x1 && x < x2) : (x >= x1 || x < x2)
        let inV = y2 > y1 ? (line >= y1 && line < y2) : (line >= y1 || line < y2)
        return inH && inV
    }

    // MARK: - Color Operations

    /// Convert 15-bit BGR555 to 32-bit RGBA8888.
    static func bgr555toRGBA(_ color: UInt16) -> UInt32 {
        let r = UInt32(color & 0x1F) << 3
        let g = UInt32((color >> 5) & 0x1F) << 3
        let b = UInt32((color >> 10) & 0x1F) << 3
        return (r) | (g << 8) | (b << 16) | 0xFF000000
    }

    @inline(__always)
    private func bgr555toRGBA(_ color: UInt16) -> UInt32 {
        PPU.bgr555toRGBA(color)
    }

    @inline(__always)
    private func alphaBlend(_ c1: UInt16, _ c2: UInt16, eva: Int, evb: Int) -> UInt16 {
        let r1 = Int(c1 & 0x1F), g1 = Int((c1 >> 5) & 0x1F), b1 = Int((c1 >> 10) & 0x1F)
        let r2 = Int(c2 & 0x1F), g2 = Int((c2 >> 5) & 0x1F), b2 = Int((c2 >> 10) & 0x1F)
        let r = min(31, (r1 * eva + r2 * evb) >> 4)
        let g = min(31, (g1 * eva + g2 * evb) >> 4)
        let b = min(31, (b1 * eva + b2 * evb) >> 4)
        return UInt16(r) | (UInt16(g) << 5) | (UInt16(b) << 10)
    }

    @inline(__always)
    private func brightnessIncrease(_ c: UInt16, evy: Int) -> UInt16 {
        let r = Int(c & 0x1F), g = Int((c >> 5) & 0x1F), b = Int((c >> 10) & 0x1F)
        let newR = r + ((31 - r) * evy >> 4)
        let newG = g + ((31 - g) * evy >> 4)
        let newB = b + ((31 - b) * evy >> 4)
        return UInt16(newR) | (UInt16(newG) << 5) | (UInt16(newB) << 10)
    }

    @inline(__always)
    private func brightnessDecrease(_ c: UInt16, evy: Int) -> UInt16 {
        let r = Int(c & 0x1F), g = Int((c >> 5) & 0x1F), b = Int((c >> 10) & 0x1F)
        let newR = r - (r * evy >> 4)
        let newG = g - (g * evy >> 4)
        let newB = b - (b * evy >> 4)
        return UInt16(newR) | (UInt16(newG) << 5) | (UInt16(newB) << 10)
    }

    // MARK: - Affine Reference Point Helpers

    private func reloadAffineReferencePoints() {
        for i in 0..<2 {
            let base = i * 8
            bgRefX[i] = signExtend28(
                UInt32(bgAffine[base + 4]) | (UInt32(bgAffine[base + 5]) << 16)
            )
            bgRefY[i] = signExtend28(
                UInt32(bgAffine[base + 6]) | (UInt32(bgAffine[base + 7]) << 16)
            )
        }
    }

    private func updateAffineReferencePoints(mode: UInt16) {
        // After each scanline, add PB/PD to reference points
        for i in 0..<2 {
            let bg = i + 2
            guard mode <= 2 else { break }
            if dispcnt & (0x100 << bg) != 0 {
                let base = i * 8
                let pb = Int32(bitPattern: UInt32(bgAffine[base + 1]) & 0xFFFF).signExtend16()
                let pd = Int32(bitPattern: UInt32(bgAffine[base + 3]) & 0xFFFF).signExtend16()
                bgRefX[i] += pb
                bgRefY[i] += pd
            }
        }
    }

    private func signExtend28(_ value: UInt32) -> Int32 {
        let raw = Int32(bitPattern: value)
        if raw & 0x08000000 != 0 {
            return raw | Int32(bitPattern: 0xF0000000)
        }
        return raw & 0x0FFFFFFF
    }
}

// MARK: - Save State

extension PPU {
    func encodeState(_ enc: inout SaveStateEncoder) {
        enc.write(dispcnt); enc.write(greenSwap)
        enc.write(vcount); enc.write(dispstatValue)
        enc.write(bgControl); enc.write(bgHOFS); enc.write(bgVOFS)
        enc.write(bgAffine); enc.write(bgRefX); enc.write(bgRefY)
        enc.write(winH); enc.write(winV)
        enc.write(winin); enc.write(winout)
        enc.write(mosaic); enc.write(bldcnt)
        enc.write(bldalpha); enc.write(bldy)
        enc.write(framebufferA); enc.write(framebufferB)
        enc.write(useBufferA)
    }

    func decodeState(_ dec: inout SaveStateDecoder) throws {
        dispcnt = try dec.readUInt16(); greenSwap = try dec.readUInt16()
        vcount = try dec.readUInt16(); dispstatValue = try dec.readUInt16()
        bgControl = try dec.readUInt16Array(4)
        bgHOFS = try dec.readUInt16Array(4)
        bgVOFS = try dec.readUInt16Array(4)
        bgAffine = try dec.readUInt16Array(16)
        bgRefX = try dec.readInt32Array(2)
        bgRefY = try dec.readInt32Array(2)
        winH = try dec.readUInt16Array(2)
        winV = try dec.readUInt16Array(2)
        winin = try dec.readUInt16(); winout = try dec.readUInt16()
        mosaic = try dec.readUInt16(); bldcnt = try dec.readUInt16()
        bldalpha = try dec.readUInt16(); bldy = try dec.readUInt16()
        framebufferA = try dec.readUInt32Array(screenWidth * screenHeight)
        framebufferB = try dec.readUInt32Array(screenWidth * screenHeight)
        useBufferA = try dec.readBool()
    }
}

// MARK: - Int32 Sign Extension Helper

private extension Int32 {
    /// Sign-extend a 16-bit value stored in the lower 16 bits.
    func signExtend16() -> Int32 {
        let val = self & 0xFFFF
        if val & 0x8000 != 0 {
            return val | Int32(bitPattern: 0xFFFF0000)
        }
        return val
    }
}
