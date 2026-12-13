import SwiftUI

// Use the property wrapper explicitly. The standalone macOS 27 Command Line
// Tools include the @State macro declaration but not the SwiftUIMacros plugin.
typealias ViewState<Value> = SwiftUI.State<Value>
