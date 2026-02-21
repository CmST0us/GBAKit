import CSDL2

/// SDL2 window and texture renderer for displaying the GBA framebuffer.
final class Renderer {
    private let window: OpaquePointer
    private let renderer: OpaquePointer
    private let texture: OpaquePointer

    /// Create a renderer with the given window title and scale factor.
    init(title: String, scale: Int) {
        print("[Renderer] SDL_Init(VIDEO)...")
        guard SDL_Init(SDL_INIT_VIDEO) == 0 else {
            fatalError("SDL_Init failed: \(String(cString: SDL_GetError()))")
        }
        print("[Renderer] SDL_Init OK")

        let width = Int32(240 * scale)
        let height = Int32(160 * scale)

        print("[Renderer] SDL_CreateWindow \(width)x\(height)...")
        guard let win = SDL_CreateWindow(
            title,
            Int32(SDL_WINDOWPOS_CENTERED_MASK),
            Int32(SDL_WINDOWPOS_CENTERED_MASK),
            width, height,
            SDL_WINDOW_SHOWN.rawValue
        ) else {
            fatalError("SDL_CreateWindow failed: \(String(cString: SDL_GetError()))")
        }
        self.window = win
        print("[Renderer] Window created OK")

        print("[Renderer] SDL_CreateRenderer...")
        guard let ren = SDL_CreateRenderer(
            win, -1,
            SDL_RENDERER_ACCELERATED.rawValue  // no PRESENTVSYNC, using manual delay
        ) else {
            fatalError("SDL_CreateRenderer failed: \(String(cString: SDL_GetError()))")
        }
        self.renderer = ren
        print("[Renderer] Renderer created OK")

        print("[Renderer] SDL_CreateTexture...")
        guard let tex = SDL_CreateTexture(
            ren,
            SDL_PIXELFORMAT_ABGR8888.rawValue,
            Int32(SDL_TEXTUREACCESS_STREAMING.rawValue),
            240, 160
        ) else {
            fatalError("SDL_CreateTexture failed: \(String(cString: SDL_GetError()))")
        }
        self.texture = tex
        print("[Renderer] Texture created OK")
    }

    /// Render the GBA framebuffer (240×160, RGBA8888) to the window.
    func render(framebuffer: [UInt32]) {
        framebuffer.withUnsafeBufferPointer { buf in
            _ = SDL_UpdateTexture(texture, nil, buf.baseAddress, 240 * 4)
        }
        SDL_RenderClear(renderer)
        SDL_RenderCopy(renderer, texture, nil, nil)
        SDL_RenderPresent(renderer)
    }

    /// Clean up all SDL rendering resources.
    func destroy() {
        SDL_DestroyTexture(texture)
        SDL_DestroyRenderer(renderer)
        SDL_DestroyWindow(window)
    }
}
