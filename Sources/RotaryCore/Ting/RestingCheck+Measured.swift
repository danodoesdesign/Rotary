extension RestingCheck {
    /// What the guided test in Rotary Preview measured with a real Ting on a
    /// plain C-Media adapter, on 27 December 2026.
    ///
    /// Nine readings out of nine were right. The Ting asleep sounded like
    /// neither side, so that reads as unsure. It only fits the same model of
    /// adapter at the same input volume: with any other, Rotary waits for a
    /// squeeze.
    public static let measured = RestingCheck(
        model: "USB Audio Device:0D8C:0014", inputVolume: 0.3951, restingLevel: -83.97, separation: 7.87,
        weights: [
            -1.5985, -0.7843, 0.4038, 2.6462, 2.9399, 3.7266, 4.1337,
            4.4183, 3.9793, 1.4362, -1.0155, -0.0502, 0.0039,
        ],
        empty: [
            -101.61, -100.81, -100.21, -99.95, -98.43, -97.03, -96.62,
            -96.15, -96.25, -94.61, -103.80, -113.50, -115.80,
        ],
        pluggedIn: [
            -101.94, -100.43, -99.22, -97.80, -95.62, -93.49, -92.88,
            -92.09, -92.11, -91.48, -113.50, -114.17, -115.54,
        ],
        reach: [
            3.53, 2.89, 2.46, 2.41, 2.47, 2.60, 2.65,
            2.69, 2.78, 5.54, 12.52, 10.37, 11.40,
        ])
}
