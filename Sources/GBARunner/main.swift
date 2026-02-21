import Foundation
import CSDL2
import GBAKit

// MARK: - Argument Parsing

func printUsage() {
    let msg = """
    Usage: GBARunner <rom.gba> [options]

    Options:
      --bios <path>   Path to GBA BIOS file (optional, uses HLE if omitted)
      --scale <1-10>  Window scale factor (default: 3)
    """
    fputs(msg, stderr)
}

func parseArgs() -> (romPath: String, biosPath: String?, scale: Int) {
    let args = CommandLine.arguments
    guard args.count >= 2 else {
        printUsage()
        exit(1)
    }

    var romPath: String?
    var biosPath: String?
    var scale = 3
    var i = 1

    while i < args.count {
        switch args[i] {
        case "--bios":
            i += 1
            guard i < args.count else {
                fputs("Error: --bios requires a path argument\n", stderr)
                exit(1)
            }
            biosPath = args[i]
        case "--scale":
            i += 1
            guard i < args.count, let s = Int(args[i]), (1...10).contains(s) else {
                fputs("Error: --scale requires an integer between 1 and 10\n", stderr)
                exit(1)
            }
            scale = s
        default:
            if args[i].hasPrefix("-") {
                fputs("Error: Unknown option '\(args[i])'\n", stderr)
                printUsage()
                exit(1)
            }
            romPath = args[i]
        }
        i += 1
    }

    guard let rom = romPath else {
        printUsage()
        exit(1)
    }

    return (rom, biosPath, scale)
}

// MARK: - File Loading

func loadFile(_ path: String) -> [UInt8] {
    guard FileManager.default.fileExists(atPath: path) else {
        fputs("Error: File not found: \(path)\n", stderr)
        exit(1)
    }
    guard let data = try? Data(contentsOf: URL(fileURLWithPath: path)) else {
        fputs("Error: Could not read file: \(path)\n", stderr)
        exit(1)
    }
    return Array(data)
}

// MARK: - Main

let config = parseArgs()
print("[Main] Loading ROM: \(config.romPath)")
let romData = loadFile(config.romPath)
print("[Main] ROM loaded: \(romData.count) bytes")
let biosData = config.biosPath.map { path -> [UInt8] in
    print("[Main] Loading BIOS: \(path)")
    return loadFile(path)
}

let romName = URL(fileURLWithPath: config.romPath).deletingPathExtension().lastPathComponent
print("GBARunner — \(romName)")

print("[Main] Creating GBA instance...")
let gba = GBA(bios: biosData, rom: romData)
print("[Main] GBA created OK")

let saveManager = SaveManager(romPath: config.romPath)
saveManager.loadSaveData(gba: gba)

print("[Main] Creating Renderer (scale=\(config.scale))...")
let renderer = Renderer(title: "GBARunner — \(romName)", scale: config.scale)
print("[Main] Creating AudioOutput...")
let audio = AudioOutput(gba: gba)
audio.start()
print("[Main] Audio started. Entering main loop.")

// MARK: - Main Loop

let frameTimeNs: UInt64 = 16_742_706  // ~59.7275 Hz in nanoseconds
let freq = SDL_GetPerformanceFrequency()
var running = true
var event = SDL_Event()
var frameCount = 0

while running {
    let frameStart = SDL_GetPerformanceCounter()

    // Poll all SDL events
    while SDL_PollEvent(&event) != 0 {
        switch event.type {
        case SDL_QUIT.rawValue:
            running = false

        case SDL_KEYDOWN.rawValue, SDL_KEYUP.rawValue:
            let action = Input.handleKeyEvent(event.key, gba: gba, saveManager: saveManager)
            if action == .quit { running = false }

        default:
            break
        }
    }

    guard running else { break }

    // Run one GBA frame - measure time separately
    let cpuStart = SDL_GetPerformanceCounter()
    gba.runFrame()
    let cpuEnd = SDL_GetPerformanceCounter()
    let cpuMs = Double(cpuEnd - cpuStart) * 1000 / Double(freq)

    frameCount += 1

    // Render the framebuffer - measure time separately
    let renderStart = SDL_GetPerformanceCounter()
    renderer.render(framebuffer: gba.framebuffer)
    let renderEnd = SDL_GetPerformanceCounter()
    let renderMs = Double(renderEnd - renderStart) * 1000 / Double(freq)

    // Performance timing (always enabled)
    if frameCount == 1 || frameCount % 60 == 0 {
        let totalMs = Double(cpuEnd - cpuStart + renderEnd - renderStart) * 1000 / Double(freq)
        print("[TIME] frame \(frameCount): total=\(Int(totalMs))ms CPU=\(Int(cpuMs))ms Render=\(Int(renderMs))ms")
    }

    // Frame timing
    let loopEnd = SDL_GetPerformanceCounter()
    let elapsedNs = (loopEnd - frameStart) * 1_000_000_000 / freq
    if elapsedNs < frameTimeNs {
        let delayMs = UInt32((frameTimeNs - elapsedNs) / 1_000_000)
        if delayMs > 0 {
            SDL_Delay(delayMs)
        }
    }
}

// MARK: - Shutdown

print("[Main] Shutting down after \(frameCount) frames...")
saveManager.writeSaveData(gba: gba)
audio.destroy()
renderer.destroy()
SDL_Quit()
print("GBARunner exited.")
