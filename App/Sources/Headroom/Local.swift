import SwiftUI

/// SwiftUI view state without the @State macro. On macOS 27 the macro's
/// compiler plugin ships with Xcode but not with the Command Line Tools, so
/// this wraps State directly and the app builds with `swift build` alone.
@propertyWrapper
struct Local<Value>: DynamicProperty {
    private var storage: State<Value>

    init(wrappedValue: Value) {
        storage = State(initialValue: wrappedValue)
    }

    var wrappedValue: Value {
        get { storage.wrappedValue }
        nonmutating set { storage.wrappedValue = newValue }
    }

    var projectedValue: Binding<Value> { storage.projectedValue }
}
