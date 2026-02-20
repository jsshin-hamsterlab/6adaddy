import AVFoundation
import Foundation

public final class AudioRecorder {
    public enum RecorderError: Error {
        case alreadyRecording
        case notRecording
        case recorderInitFailed
    }

    private var recorder: AVAudioRecorder?
    private var currentRecordingURL: URL?

    public init() {}

    public func startRecording(maxDuration: TimeInterval) throws -> URL {
        if recorder?.isRecording == true {
            throw RecorderError.alreadyRecording
        }

        let url = try makeRecordingURL()
        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: 16_000,
            AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: 16,
            AVLinearPCMIsFloatKey: false,
            AVLinearPCMIsBigEndianKey: false,
        ]

        let recorder = try AVAudioRecorder(url: url, settings: settings)
        recorder.prepareToRecord()
        recorder.record(forDuration: maxDuration)
        self.recorder = recorder
        self.currentRecordingURL = url
        return url
    }

    public func stopRecording() throws -> URL {
        guard let recorder, recorder.isRecording, let url = currentRecordingURL else {
            throw RecorderError.notRecording
        }
        recorder.stop()
        self.recorder = nil
        self.currentRecordingURL = nil
        return url
    }

    private func makeRecordingURL() throws -> URL {
        let fileManager = FileManager.default
        let appSupport = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let directory = appSupport
            .appendingPathComponent("6adaddyFnDictation", isDirectory: true)
            .appendingPathComponent("tmp", isDirectory: true)
        try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory.appendingPathComponent(UUID().uuidString).appendingPathExtension("wav")
    }
}
