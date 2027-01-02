import SwiftUI

extension EnvironmentValues {
    /// Set while a view is being drawn to a picture rather than a screen.
    ///
    /// An offscreen render cannot capture what Metal draws, so a view that
    /// uses it shows a still image instead when this has a value: the moment
    /// that many seconds after its last change. `PreviewRenderer` sets it;
    /// `nil`, the default, means draw live.
    @Entry public var stillTime: TimeInterval?
}
