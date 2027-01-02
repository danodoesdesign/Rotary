import struct BarKit.SoundChoiceRow
import RotaryCore
import SwiftUI

struct RadioSoundPicker: View {
    let model: RotaryModel

    var body: some View {
        SoundChoiceRow(
            RadioSound.allCases,
            selection: Binding(get: { model.tingRadioSound }, set: model.setTingRadioSound),
            title: { $0.name }, start: "Squeeze", end: "Let go",
            previewStart: { model.hear(.squeeze, as: model.tingRadioSound) },
            previewEnd: { model.hear(.letGo, as: model.tingRadioSound) })
    }
}

#Preview {
    RadioSoundPicker(model: .preview(.tingConnected))
        .frame(width: 292)
        .padding()
}
