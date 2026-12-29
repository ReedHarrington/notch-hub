import SwiftUI

/// SwiftUI's `State`, under a name of our own. Since the macOS 27 SDK, `@State` is a macro, and the part that expands it
/// comes only with Xcode. This name always means the type, so Apple's Command Line Tools are enough to build the app.
typealias ViewState<Value> = SwiftUI.State<Value>
