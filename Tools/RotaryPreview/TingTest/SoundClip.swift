import AVFoundation

/// Writes sound to a file that anything can open.
enum SoundClip {
    enum Problem: Error {
        case nothingToWrite
    }

    /// - Parameter samples: The sound, its channels taking turns.
    static func write(_ samples: [Float], channels: Int, sampleRate: Double, to url: URL) throws {
        let frames = samples.count / max(channels, 1)
        guard frames > 0,
            let format = AVAudioFormat(
                commonFormat: .pcmFormatFloat32, sampleRate: sampleRate, channels: AVAudioChannelCount(channels),
                interleaved: false),
            let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(frames)),
            let sound = buffer.floatChannelData
        else { throw Problem.nothingToWrite }
        buffer.frameLength = AVAudioFrameCount(frames)
        for channel in 0..<channels {
            for frame in 0..<frames { sound[channel][frame] = samples[frame * channels + channel] }
        }
        // 24 bits hold everything a 16 or 24-bit adapter delivers.
        let file = try AVAudioFile(
            forWriting: url,
            settings: [
                AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: sampleRate, AVNumberOfChannelsKey: channels,
                AVLinearPCMBitDepthKey: 24, AVLinearPCMIsFloatKey: false,
            ],
            commonFormat: .pcmFormatFloat32, interleaved: false)
        try file.write(from: buffer)
        file.close()
    }
}
