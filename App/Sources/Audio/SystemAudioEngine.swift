import AudioToolbox
import CoreAudio
import Foundation
import OpenSquigCore

/// System-wide EQ using a Core Audio process tap (macOS 14.2+).
///
/// 1. A global stereo tap captures every other app's output and mutes it.
/// 2. A private aggregate device combines that tap (input) with the chosen
///    output device (output), with drift compensation.
/// 3. An IO proc on the aggregate runs the `AudioPipeline` (EQ, preamp,
///    volume, tone generator) and writes the result to the output device.
///
/// The first start triggers macOS's "System Audio Recording" permission prompt.
final class SystemAudioEngine {
    static let aggregateUIDPrefix = "dev.opensquig.aggregate"

    private(set) var isRunning = false
    private(set) var sampleRate: Double = 48000

    let pipeline = AudioPipeline(config: RenderConfig(preset: EQPreset(), sampleRate: 48000))

    private var tapID = AudioObjectID(kAudioObjectUnknown)
    private var aggregateID = AudioObjectID(kAudioObjectUnknown)
    private var procID: AudioDeviceIOProcID?
    private let queue = DispatchQueue(label: "dev.opensquig.audio", qos: .userInteractive)
    private let scratch = Scratch(capacity: 16384)

    deinit { stop() }

    func start(outputDevice: AudioDevice) throws {
        stop()
        do {
            try createTap()
            try createAggregate(outputUID: outputDevice.uid)
            sampleRate = AudioDevices.nominalSampleRate(aggregateID) ?? 48000
            try startIO()
            isRunning = true
        } catch {
            stop()
            throw error
        }
    }

    func stop() {
        if let procID {
            AudioDeviceStop(aggregateID, procID)
            AudioDeviceDestroyIOProcID(aggregateID, procID)
        }
        procID = nil
        if aggregateID != kAudioObjectUnknown { AudioHardwareDestroyAggregateDevice(aggregateID) }
        aggregateID = AudioObjectID(kAudioObjectUnknown)
        if tapID != kAudioObjectUnknown { AudioHardwareDestroyProcessTap(tapID) }
        tapID = AudioObjectID(kAudioObjectUnknown)
        isRunning = false
    }

    // MARK: - Setup

    private var tapUUID = UUID()

    private func createTap() throws {
        // Exclude ourselves so our own output (and tone generator) isn't fed back in.
        let excluded = AudioDevices.processObject(pid: getpid()).map { [$0] } ?? []
        let description = CATapDescription(stereoGlobalTapButExcludeProcesses: excluded)
        tapUUID = UUID()
        description.uuid = tapUUID
        description.name = "OpenSquig"
        description.isPrivate = true
        description.muteBehavior = .mutedWhenTapped
        try check(AudioHardwareCreateProcessTap(description, &tapID), "Create system audio tap")
    }

    private func createAggregate(outputUID: String) throws {
        let description: [String: Any] = [
            kAudioAggregateDeviceNameKey: "OpenSquig",
            kAudioAggregateDeviceUIDKey: "\(Self.aggregateUIDPrefix).\(UUID().uuidString)",
            kAudioAggregateDeviceMainSubDeviceKey: outputUID,
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceIsStackedKey: false,
            kAudioAggregateDeviceTapAutoStartKey: true,
            kAudioAggregateDeviceSubDeviceListKey: [
                [kAudioSubDeviceUIDKey: outputUID],
            ],
            kAudioAggregateDeviceTapListKey: [
                [
                    kAudioSubTapDriftCompensationKey: true,
                    kAudioSubTapUIDKey: tapUUID.uuidString,
                ],
            ],
        ]
        try check(
            AudioHardwareCreateAggregateDevice(description as CFDictionary, &aggregateID),
            "Create aggregate device")
    }

    private func startIO() throws {
        let pipeline = self.pipeline
        let scratch = self.scratch
        try check(
            AudioDeviceCreateIOProcIDWithBlock(&procID, aggregateID, queue) { _, input, _, output, _ in
                SystemAudioEngine.process(input: input, output: output, pipeline: pipeline, scratch: scratch)
            },
            "Create IO proc")
        try check(AudioDeviceStart(aggregateID, procID), "Start audio device")
    }

    // MARK: - Render (audio thread)

    final class Scratch {
        let capacity: Int
        let left: UnsafeMutablePointer<Float>
        let right: UnsafeMutablePointer<Float>
        init(capacity: Int) {
            self.capacity = capacity
            left = .allocate(capacity: capacity)
            right = .allocate(capacity: capacity)
        }
        deinit { left.deallocate(); right.deallocate() }
    }

    /// Assumes Float32 samples (the HAL's canonical IO proc format); handles
    /// interleaved and non-interleaved buffers. Channels 1 and 2 are L and R.
    private static func process(
        input: UnsafePointer<AudioBufferList>, output: UnsafeMutablePointer<AudioBufferList>,
        pipeline: AudioPipeline, scratch: Scratch
    ) {
        let outList = UnsafeMutableAudioBufferListPointer(output)
        guard let first = outList.first, first.mNumberChannels > 0 else { return }
        let frames = min(Int(first.mDataByteSize) / (4 * Int(first.mNumberChannels)), scratch.capacity)
        guard frames > 0 else { return }

        scratch.left.initialize(repeating: 0, count: frames)
        scratch.right.initialize(repeating: 0, count: frames)

        // Gather tap input.
        let inList = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: input))
        var channel = 0
        for buffer in inList {
            guard let data = buffer.mData?.assumingMemoryBound(to: Float.self) else { continue }
            let nch = Int(buffer.mNumberChannels)
            guard nch > 0 else { continue }
            let available = min(frames, Int(buffer.mDataByteSize) / (4 * nch))
            for c in 0..<nch where channel + c < 2 {
                let dest = channel + c == 0 ? scratch.left : scratch.right
                for n in 0..<available { dest[n] = data[n * nch + c] }
            }
            channel += nch
            if channel >= 2 { break }
        }
        if channel == 1 { scratch.right.update(from: scratch.left, count: frames) }

        pipeline.render(left: scratch.left, right: scratch.right, frames: frames)

        // Scatter to the output device; channels beyond L/R are silenced.
        channel = 0
        for buffer in outList {
            guard let data = buffer.mData?.assumingMemoryBound(to: Float.self) else { continue }
            let nch = Int(buffer.mNumberChannels)
            guard nch > 0 else { continue }
            let available = min(frames, Int(buffer.mDataByteSize) / (4 * nch))
            for c in 0..<nch {
                let src: UnsafeMutablePointer<Float>? = channel + c == 0 ? scratch.left : (channel + c == 1 ? scratch.right : nil)
                for n in 0..<available { data[n * nch + c] = src?[n] ?? 0 }
            }
            channel += nch
        }
    }
}
