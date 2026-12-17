import AppKit
import SwiftUI

struct ShortcutRecorder: View {
    let title: String
    let detail: String
    @Binding var chord: HotkeyChord
    var onRecording: (Bool) -> Void

    @State private var recording = false

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(L10n.t(title))
                Text(L10n.t(detail))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button(recording ? L10n.t("Press keys…") : chord.display) {
                startRecording()
            }
            .buttonStyle(.bordered)
            .controlSize(.large)
            .frame(minWidth: 108)
        }
        .background(
            ShortcutCapture(
                isRecording: recording,
                onChord: { next in
                    chord = next
                    stopRecording()
                },
                onCancel: stopRecording
            )
        )
    }

    private func startRecording() {
        recording = true
        onRecording(true)
    }

    private func stopRecording() {
        recording = false
        onRecording(false)
    }
}

struct KeyRecorder: View {
    let title: String
    let detail: String
    @Binding var keyCode: UInt16
    var onRecording: (Bool) -> Void

    @State private var recording = false

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(L10n.t(title))
                Text(L10n.t(detail))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button(recording ? L10n.t("Press a key…") : HotkeyChord.keyName(keyCode)) {
                recording = true
                onRecording(true)
            }
            .buttonStyle(.bordered)
            .controlSize(.large)
            .frame(minWidth: 108)
        }
        .background(
            ShortcutCapture(
                isRecording: recording,
                allowBareKey: true,
                onChord: { next in
                    keyCode = next.keyCode
                    recording = false
                    onRecording(false)
                },
                onCancel: {
                    recording = false
                    onRecording(false)
                }
            )
        )
    }
}

private struct ShortcutCapture: NSViewRepresentable {
    var isRecording: Bool
    var allowBareKey: Bool = false
    var onChord: (HotkeyChord) -> Void
    var onCancel: () -> Void

    func makeNSView(context: Context) -> CaptureView {
        let view = CaptureView()
        view.allowBareKey = allowBareKey
        view.onChord = onChord
        view.onCancel = onCancel
        return view
    }

    func updateNSView(_ nsView: CaptureView, context: Context) {
        nsView.allowBareKey = allowBareKey
        nsView.onChord = onChord
        nsView.onCancel = onCancel
        nsView.setRecording(isRecording)
    }

    final class CaptureView: NSView {
        var allowBareKey = false
        var onChord: ((HotkeyChord) -> Void)?
        var onCancel: (() -> Void)?
        private var monitor: Any?

        override var acceptsFirstResponder: Bool { true }

        func setRecording(_ recording: Bool) {
            if recording {
                window?.makeFirstResponder(self)
                startMonitor()
            } else {
                stopMonitor()
            }
        }

        private func startMonitor() {
            stopMonitor()
            monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                self?.handle(event)
                return nil
            }
        }

        private func stopMonitor() {
            if let monitor {
                NSEvent.removeMonitor(monitor)
            }
            monitor = nil
        }

        private func handle(_ event: NSEvent) {
            if event.keyCode == 53 {
                onCancel?()
                return
            }
            if allowBareKey {
                onChord?(
                    HotkeyChord(
                        keyCode: event.keyCode,
                        command: false,
                        option: false,
                        control: false,
                        shift: false
                    )
                )
                return
            }
            if let chord = HotkeyChord.from(event) {
                onChord?(chord)
            } else {
                NSSound.beep()
            }
        }

        deinit { stopMonitor() }
    }
}
