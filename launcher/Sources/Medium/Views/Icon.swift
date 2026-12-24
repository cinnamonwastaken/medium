import SwiftUI

/// Medium's icons: Phosphor (MIT, Resources/Icons), drawn in lines; only play, stop and what is switched on are filled. Files carry the name of the SF symbol they stand
/// for; a name without a file falls back to that symbol.
@MainActor enum Icons {
    private static var known: [String: NSImage] = [:]
    private static var missing: Set<String> = []

    static func image(_ name: String) -> NSImage? {
        if let hit = known[name] { return hit }
        guard !missing.contains(name) else { return nil }
        guard let url = Bundle.main.resourceURL?.appending(path: "Icons/\(name).svg"), let i = NSImage(contentsOf: url) else {
            missing.insert(name)
            return nil
        }
        i.isTemplate = true
        known[name] = i
        return i
    }

    /// For AppKit's menus.
    static func menuImage(_ name: String) -> NSImage? {
        guard let i = image(name)?.copy() as? NSImage else { return NSImage(systemSymbolName: name, accessibilityDescription: nil) }
        i.size = NSSize(width: 16, height: 16)
        return i
    }
}

/// As large as the text around it, in its colour.
struct Icon: View {
    var name: String
    @Environment(\.font) private var font
    @Environment(\.fontResolutionContext) private var context
    init(_ name: String) { self.name = name }

    var body: some View {
        if let i = Icons.image(name) {
            let size = (font ?? .body).resolve(in: context).pointSize * 1.22
            Image(nsImage: i).resizable().interpolation(.high).frame(width: size, height: size)
                .alignmentGuide(.firstTextBaseline) { $0[.bottom] - size * 0.2 }
                .alignmentGuide(.lastTextBaseline) { $0[.bottom] - size * 0.2 }
        } else {
            Image(systemName: name)
        }
    }
}

extension Label where Title == Text, Icon == Medium.Icon {
    @_disfavoredOverload init(_ title: String, icon: String) { self.init { Text(title) } icon: { Medium.Icon(icon) } }
    init(_ title: LocalizedStringKey, icon: String) { self.init { Text(title) } icon: { Medium.Icon(icon) } }
}

extension Button where Label == SwiftUI.Label<Text, Icon> {
    @_disfavoredOverload init(_ title: String, icon: String, action: @escaping @MainActor () -> Void) { self.init(action: action) { SwiftUI.Label(title, icon: icon) } }
    init(_ title: LocalizedStringKey, icon: String, action: @escaping @MainActor () -> Void) { self.init(action: action) { SwiftUI.Label(title, icon: icon) } }
}
