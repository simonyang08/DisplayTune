import DisplayTuneCameraProtocol
import Foundation

actor CameraSampleBuffer {
    private var samples: [CameraFrameSample] = []
    private let capacity: Int

    init(capacity: Int = 180) {
        self.capacity = max(capacity, 24)
    }

    func append(_ sample: CameraFrameSample) {
        samples.append(sample)
        if samples.count > capacity {
            samples.removeFirst(samples.count - capacity)
        }
    }

    func clear() {
        samples.removeAll(keepingCapacity: true)
    }

    func samples(since date: Date) -> [CameraFrameSample] {
        samples.filter { $0.capturedAt >= date }
    }
}
