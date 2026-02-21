import CSDL2
import GBAKit

/// SDL2 audio output for GBA emulator.
///
/// Uses a callback-driven audio device at 32768Hz stereo S16.
/// The GBA instance is accessed from the audio thread via an
/// unmanaged pointer — the caller must ensure the GBA outlives this object.
final class AudioOutput {
    private var deviceID: SDL_AudioDeviceID = 0
    private let gbaPtr: Unmanaged<GBA>

    init(gba: GBA) {
        self.gbaPtr = Unmanaged.passUnretained(gba)

        print("[Audio] SDL_InitSubSystem(AUDIO)...")
        guard SDL_InitSubSystem(SDL_INIT_AUDIO) == 0 else {
            fatalError("SDL_Init(AUDIO) failed: \(String(cString: SDL_GetError()))")
        }
        print("[Audio] Audio subsystem OK")

        var desired = SDL_AudioSpec()
        desired.freq = 32768
        desired.format = SDL_AudioFormat(AUDIO_S16LSB)
        desired.channels = 2
        desired.samples = 1024
        desired.callback = audioCallback
        desired.userdata = UnsafeMutableRawPointer(gbaPtr.toOpaque())

        var obtained = SDL_AudioSpec()
        print("[Audio] SDL_OpenAudioDevice...")
        deviceID = SDL_OpenAudioDevice(nil, 0, &desired, &obtained, 0)
        guard deviceID > 0 else {
            fatalError("SDL_OpenAudioDevice failed: \(String(cString: SDL_GetError()))")
        }
        print("[Audio] Audio device \(deviceID) opened OK — freq=\(obtained.freq) ch=\(obtained.channels) samples=\(obtained.samples)")
    }

    /// Unpause the audio device to start playback.
    func start() {
        SDL_PauseAudioDevice(deviceID, 0)
    }

    /// Pause and close the audio device.
    func destroy() {
        SDL_PauseAudioDevice(deviceID, 1)
        SDL_CloseAudioDevice(deviceID)
    }
}

/// SDL2 audio callback — fills the buffer with samples from the GBA APU.
private func audioCallback(
    userdata: UnsafeMutableRawPointer?,
    stream: UnsafeMutablePointer<UInt8>?,
    len: Int32
) {
    guard let userdata, let stream else { return }

    let gba = Unmanaged<GBA>.fromOpaque(userdata).takeUnretainedValue()
    let sampleCount = Int(len) / 2  // S16 = 2 bytes per sample
    let samples = gba.readAudioSamples(maxCount: sampleCount)

    // Copy available samples
    samples.withUnsafeBufferPointer { buf in
        _ = memcpy(stream, buf.baseAddress, buf.count * 2)
    }

    // Zero-fill remainder on underrun
    if samples.count < sampleCount {
        let filled = samples.count * 2
        memset(stream + filled, 0, Int(len) - filled)
    }
}
