import SwiftUI
import AppKit

/// 快捷键录制控件：点击后进入录制状态，按下新的组合键即回调。
struct HotKeyRecorderView: View {
    let title: String
    let binding: HotKeyBinding
    let onChange: (HotKeyBinding) -> Void

    @State private var isRecording = false
    @State private var monitor: Any?
    @State private var recordingID = UUID()
    private static let startedRecording = Notification.Name("DeskGlow.StartedRecordingShortcut")

    var body: some View {
        HStack(spacing: 10) {
            Text(title)
                .font(.system(size: 12.5))
            Spacer(minLength: 10)
            Button {
                toggleRecording()
            } label: {
                HStack(spacing: 4) {
                    if isRecording {
                        Text(L10n.t("请按下新的快捷键…"))
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(Color.accentColor)
                    } else {
                        ForEach(Array(binding.symbols.enumerated()), id: \.offset) { _, key in
                            KeyCap(text: key)
                        }
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .frame(minWidth: 96, alignment: .center)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(isRecording ? Color.accentColor.opacity(0.10) : Color.primary.opacity(0.05))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(
                            isRecording ? Color.accentColor.opacity(0.55) : Color.primary.opacity(0.10),
                            lineWidth: isRecording ? 1.5 : 0.5
                        )
                )
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("\(title)：\(isRecording ? L10n.t("正在录制") : binding.symbols.joined())"))
            .accessibilityHint(Text(isRecording ? L10n.t("按下新的快捷键，Esc 取消") : L10n.t("点击录制新的快捷键")))
            .accessibilityAddTraits(isRecording ? [.isButton, .isSelected] : [.isButton])
            .help(isRecording ? L10n.t("按下新的快捷键，Esc 取消") : L10n.t("点击录制新的快捷键"))
        }
        .onReceive(NotificationCenter.default.publisher(for: Self.startedRecording)) { notification in
            if let id = notification.object as? UUID, id != recordingID { stopRecording() }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)) { _ in
            if isRecording { stopRecording() }
        }
        .onDisappear { stopRecording() }
    }

    private func toggleRecording() {
        if isRecording {
            stopRecording()
        } else {
            startRecording()
        }
    }

    private func startRecording() {
        stopRecording()
        NotificationCenter.default.post(name: Self.startedRecording, object: recordingID)
        isRecording = true
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown]) { event in
            // Esc 取消录制
            if event.keyCode == 53 && event.modifierFlags.intersection([.command, .option, .control, .shift]).isEmpty {
                stopRecording()
                return nil
            }
            guard let newBinding = HotKeyBinding.from(event: event) else {
                return nil
            }
            stopRecording()
            onChange(newBinding)
            return nil
        }
    }

    private func stopRecording() {
        isRecording = false
        if let monitor {
            NSEvent.removeMonitor(monitor)
            self.monitor = nil
        }
    }
}
