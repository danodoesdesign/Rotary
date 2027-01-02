import SwiftUI

/// Choose a sound and preview either end of an interaction. BarKit never
/// requests access to audio. Only an explicit preview invokes a callback.
public struct SoundChoiceRow<Sound: Hashable>: View {
    private let sounds: [Sound]
    private let title: (Sound) -> String
    @Binding private var selection: Sound
    private let start: String
    private let end: String
    private let previewStart: () -> Void
    private let previewEnd: () -> Void

    public init(
        _ sounds: [Sound], selection: Binding<Sound>, title: @escaping (Sound) -> String,
        start: String, end: String, previewStart: @escaping () -> Void, previewEnd: @escaping () -> Void
    ) {
        self.sounds = sounds
        self.title = title
        _selection = selection
        self.start = start
        self.end = end
        self.previewStart = previewStart
        self.previewEnd = previewEnd
    }

    public var body: some View {
        HStack(spacing: MenuTheme.Metrics.fieldSpacing) {
            Picker("Sound", selection: $selection) {
                ForEach(sounds, id: \.self) { sound in
                    Text(verbatim: title(sound)).tag(sound)
                }
            }
            .labelsHidden()
            .pickerStyle(.menu)
            .frame(maxWidth: .infinity, alignment: .leading)
            preview(start, previewStart)
            preview(end, previewEnd)
        }
        .controlSize(.small)
    }

    private func preview(_ label: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(label, systemImage: "play.fill")
        }
        .fixedSize()
        .help("Play \(title(selection)), \(label.lowercased())")
        .accessibilityLabel("Play \(title(selection)), \(label.lowercased())")
    }
}
