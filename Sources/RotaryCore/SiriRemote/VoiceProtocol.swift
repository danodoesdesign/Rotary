// Commands and replies are single bytes. A frame is always 82 bytes including
// its leading report ID. Only one hold may be in flight until its reply.
public enum VoiceCommand: UInt8, Sendable {
    case finish = 2, cancel, microphone
    case frame = 16
}

public enum VoiceStatus: UInt8, Sendable {
    case ready, finished, cancelled, decodeFailed, inputFailed = 5
    case deviceLost = 7, tooShort, driverReady = 10
}
