## 1. SDL2 System Module

- [x] 1.1 Create `Sources/CSDL2/` directory with `module.modulemap` and `sdl2.h` shim header, mapping system-installed SDL2 headers for Swift import
- [x] 1.2 Update `Package.swift` to add `CSDL2` systemLibrary target (with `pkgConfig: "sdl2"`) and `GBARunner` executableTarget depending on `GBAKit` and `CSDL2`
- [x] 1.3 Verify `import CSDL2` compiles successfully with `swift build`

## 2. Renderer (SDL2 Window + Texture)

- [x] 2.1 Create `Sources/GBARunner/Renderer.swift` — initialize SDL2 video, create window (240×scale × 160×scale), create accelerated renderer with VSync, create 240×160 streaming texture (`SDL_PIXELFORMAT_ABGR8888`)
- [x] 2.2 Implement `render(framebuffer:)` method — `SDL_UpdateTexture` with framebuffer data, `SDL_RenderClear`, `SDL_RenderCopy` (scale to window), `SDL_RenderPresent`
- [x] 2.3 Implement `destroy()` method — destroy texture, renderer, window in reverse order

## 3. Audio Output

- [x] 3.1 Create `Sources/GBARunner/Audio.swift` — open SDL2 audio device (32768Hz, S16, stereo, 1024-sample buffer) with callback
- [x] 3.2 Implement audio callback — read samples from GBA APU via `readAudioSamples(maxCount:)`, zero-fill on underrun
- [x] 3.3 Implement `start()` (unpause device) and `destroy()` (pause + close device) methods

## 4. Input Handling

- [x] 4.1 Create `Sources/GBARunner/Input.swift` — define keyboard-to-GBA button mapping (Z=A, X=B, A=L, S=R, Return=Start, Backspace=Select, arrow keys=DPAD)
- [x] 4.2 Implement `handleKeyEvent(event:gba:)` — process SDL_KEYDOWN/SDL_KEYUP, ignore repeats, call `gba.setKeyState`
- [x] 4.3 Implement save state hotkeys — F5 saves state to file, F8 loads state from file

## 5. Save Manager

- [x] 5.1 Create `Sources/GBARunner/SaveManager.swift` — derive `.sav` and `.savestate` file paths from ROM path
- [x] 5.2 Implement `loadSaveData(gba:)` — read `.sav` file if exists, call `gba.importSaveData`
- [x] 5.3 Implement `writeSaveData(gba:)` — call `gba.exportSaveData`, write to `.sav` file
- [x] 5.4 Implement `saveState(gba:)` and `loadState(gba:)` — write/read `.savestate` file

## 6. Main Loop & CLI

- [x] 6.1 Create `Sources/GBARunner/main.swift` — parse command-line arguments (ROM path, optional `--bios`, optional `--scale`), print usage on error
- [x] 6.2 Implement ROM and optional BIOS file loading, create `GBA` instance, load save data if exists
- [x] 6.3 Implement main loop — poll SDL events → handle input → `gba.runFrame()` → render → frame timing delay (~16.74ms target)
- [x] 6.4 Implement graceful shutdown — save game data → close audio → destroy renderer → `SDL_Quit`

## 7. Build Verification

- [x] 7.1 Verify `swift build` compiles GBARunner without errors
- [x] 7.2 Verify GBARunner launches, creates window, and exits cleanly with a test ROM
