import CoreServices
import Foundation

/// FSEvents 覆盖整个目录树（包括新建子目录和原地改写文件），无需为每个文件打开描述符。
final class FileTreeWatcher {
    private final class Handler {
        let notify: @MainActor () -> Void
        init(_ notify: @escaping @MainActor () -> Void) { self.notify = notify }
    }
    private var stream: FSEventStreamRef?

    @MainActor
    func watch(_ roots: [URL], changed: @escaping @MainActor () -> Void) {
        stop()
        guard !roots.isEmpty else { return }
        let handler = Handler(changed)
        var context = FSEventStreamContext(
            version: 0, info: Unmanaged.passUnretained(handler).toOpaque(),
            retain: { pointer in
                guard let pointer else { return nil }
                _ = Unmanaged<Handler>.fromOpaque(pointer).retain()
                return pointer
            },
            release: { pointer in
                if let pointer { Unmanaged<Handler>.fromOpaque(pointer).release() }
            }, copyDescription: nil
        )
        let flags = kFSEventStreamCreateFlagFileEvents | kFSEventStreamCreateFlagWatchRoot | kFSEventStreamCreateFlagIgnoreSelf
        let created = withExtendedLifetime(handler) {
            FSEventStreamCreate(nil, { _, info, _, _, _, _ in
                guard let info else { return }
                let callback = Unmanaged<Handler>.fromOpaque(info).takeUnretainedValue().notify
                Task { @MainActor in callback() }
            }, &context, roots.map(\.path) as CFArray, FSEventStreamEventId(kFSEventStreamEventIdSinceNow),
            0.5, FSEventStreamCreateFlags(flags))
        }
        guard let created else { return }
        FSEventStreamSetDispatchQueue(created, .main)
        if FSEventStreamStart(created) {
            stream = created
        } else {
            FSEventStreamInvalidate(created)
            FSEventStreamRelease(created)
        }
    }

    func stop() {
        guard let stream else { return }
        FSEventStreamStop(stream)
        FSEventStreamInvalidate(stream)
        FSEventStreamRelease(stream)
        self.stream = nil
    }

    deinit { stop() }
}
