import SwiftUI

/// `@State` replacement. The Command Line Tools ship without the SwiftUI macro plugin,
/// so `@State` cannot be expanded there; this wrapper builds on `@StateObject` instead.
final class LocalBox<T>: ObservableObject {
    @Published var value: T
    init(_ value: T) { self.value = value }
}

@propertyWrapper
struct Local<T>: DynamicProperty {
    @StateObject private var box: LocalBox<T>

    init(wrappedValue: T) {
        _box = StateObject(wrappedValue: LocalBox(wrappedValue))
    }

    var wrappedValue: T {
        get { box.value }
        nonmutating set { box.value = newValue }
    }

    var projectedValue: Binding<T> {
        let box = box
        return Binding(get: { box.value }, set: { box.value = $0 })
    }
}
