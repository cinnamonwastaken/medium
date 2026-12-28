import SwiftUI

extension EnvironmentValues {
    /// A sheet with steps: Esc and the controller's B go one step back instead of closing it. The cross always closes.
    @Entry var sheetBack: (() -> Void)?
    /// A sheet with something to lose: the cross and Esc ask before it closes (`asksBeforeLeaving`).
    @Entry var sheetLeave: (() -> Void)?
}

/// Every sheet's frame: title and a close button on top, plain content, the buttons at the bottom.
/// Esc closes. With a height the content scrolls, without one the sheet is as tall as its content.
struct SheetFrame<Content: View, Footer: View>: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.sheetBack) private var back
    @Environment(\.sheetLeave) private var leave
    var title: String
    var subtitle: String?
    var width: CGFloat
    var height: CGFloat?
    /// false: there is nothing to press at the bottom right now.
    var showsFooter: Bool
    /// Something is hidden above or below: only then the content fades out there.
    var content: Content
    var footer: Footer

    init(_ title: String, subtitle: String? = nil, width: CGFloat = 480, height: CGFloat? = nil, showsFooter: Bool = true,
         @ViewBuilder content: () -> Content, @ViewBuilder footer: () -> Footer) {
        self.title = title; self.subtitle = subtitle; self.width = width; self.height = height; self.showsFooter = showsFooter
        self.content = content(); self.footer = footer()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Without a title the content begins at the top, beside the way out.
            if title.isEmpty { Color.clear.frame(height: 28) } else {
            HStack(alignment: .top, spacing: 16) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(.ui(24, .bold)).lineLimit(2).accessibilityAddTraits(.isHeader)
                    if let subtitle {
                        Text(subtitle).font(.ui(14)).foregroundStyle(QuietStyle()).fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer(minLength: 0)
                SheetCloseButton(back: back) { if let leave { leave() } else { dismiss() } }
            }
            .padding(.horizontal, 32).padding(.top, 28).padding(.bottom, 20)
            }
            if height == nil {
                rows.padding(.bottom, 24)
            } else {
                ScrollView { rows.padding(.top, 8).padding(.bottom, 32) }
                    .scrollBounceBehavior(.basedOnSize)
                    .fadesAtEnds()
                    .keyScrolls()
            }
            if Footer.self != EmptyView.self, showsFooter {
                if height == nil { SheetLine() }
                HStack(spacing: 10) { footer }
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    .padding(.horizontal, 32).padding(.vertical, 18)
            }
        }
        .font(.ui(14))
        .overlay(alignment: .topTrailing) {
            if title.isEmpty { SheetCloseButton(back: back) { if let leave { leave() } else { dismiss() } }.padding(.top, 28).padding(.trailing, 32) }
        }
        .frame(width: width, height: height)
        .fixedSize(horizontal: false, vertical: height == nil)
        .startsWithKeys(title)
        .presentationBackground { SheetSurface() }
        .preferredColorScheme(.dark)
    }

    private var rows: some View {
        VStack(alignment: .leading, spacing: 28) { content }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 32)
    }
}

/// What a sheet lies on: the colours of the art behind the window, dark enough for white text.
struct SheetSurface: View {
    @Environment(WindowBackdrop.self) private var backdrop: WindowBackdrop?
    @AppStorage(Preferences.Key.backdropStyle) private var style = BackdropStyle.picture
    @AppStorage(Preferences.Key.accent) private var accent = Accent.game
    @Environment(\.moreContrast) private var moreContrast

    var body: some View {
        ZStack {
            Color(white: 0.1)
            if style != .black, !moreContrast {
                if let image = backdrop?.image, accent == .game {
                    Color.clear.overlay { Image(nsImage: image).resizable().aspectRatio(contentMode: .fill).allowsHitTesting(false) }
                        .clipped().scaleEffect(1.4).blur(radius: 50, opaque: true).saturation(1.25)
                } else {
                    let tint = accent.color ?? backdrop?.tint ?? .indigo
                    LinearGradient(colors: [tint, tint.mix(with: .black, by: 0.55)], startPoint: .topLeading, endPoint: .bottomTrailing)
                }
                // Lighter at the top, where the light in the window comes from.
                LinearGradient(colors: [.black.opacity(0.58), .black.opacity(0.7)], startPoint: .top, endPoint: .bottom)
            }
        }
        .clipped()
        .accessibilityHidden(true)
    }
}

extension SheetFrame where Footer == EmptyView {
    init(_ title: String, subtitle: String? = nil, width: CGFloat = 480, height: CGFloat? = nil, @ViewBuilder content: () -> Content) {
        self.init(title, subtitle: subtitle, width: width, height: height, content: content) { EmptyView() }
    }
}

struct SheetCloseButton: View {
    var back: (() -> Void)?
    var action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Icon("xmark").font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.white).opacity(hovering ? 1 : 0.85)
                .frame(width: 32, height: 32).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .keyboardShortcut(back == nil ? .cancelAction : nil)
        .background { if let back { Button("", action: back).keyboardShortcut(.cancelAction).opacity(0).allowsHitTesting(false).accessibilityHidden(true) } }
        .onPointer { hovering = $0 }
        .padding(.trailing, -9)   // the cross itself lines up with the content's edge
        .accessibilityLabel("Schließen")
        .help("Schließen (Esc)")
    }
}

/// A group of rows with a plain title.
struct SheetGroup<Content: View>: View {
    var title: String
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.ui(20, .bold)).accessibilityAddTraits(.isHeader)
            SettingsCard { content }
        }
    }
}

struct SheetLine: View {
    var body: some View { Rectangle().fill(.white.opacity(0.1)).frame(height: 1).accessibilityHidden(true) }
}

/// A caption above its control, for sheets that ask for a few things.
struct SheetField<Control: View>: View {
    var title: String
    @ViewBuilder var control: Control

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.ui(15, .semibold))
            control
        }
    }
}

/// One line of text to fill in.
struct PlainTextField: View {
    var title: String
    var prompt: String = ""
    @Binding var text: String
    /// Ready for typing when the sheet opens.
    var starts = false
    @FocusState private var focused: Bool

    var body: some View {
        TextField(title, text: $text, prompt: Text(prompt))
            .textFieldStyle(.plain)
            .labelsHidden()
            .autocorrectionDisabled()
            .font(.ui(14))
            .focused($focused)
            .padding(.horizontal, 12).frame(height: 34)
            .background(.white.opacity(focused ? 0.17 : 0.08), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .animation(.smooth(duration: 0.15), value: focused)
            .contentShape(Rectangle())
            .onTapGesture { focused = true }
            .onAppear { if starts { focused = true } }
    }
}

extension View {
    /// For a scroll view: it dissolves at an end only while something goes on there, so the first and the last line stand clear.
    /// `beside`: how far its content may stick out at the sides.
    func fadesAtEnds(_ beside: CGFloat = 0) -> some View { modifier(EndFade(beside: beside)) }
}

private struct EndFade: ViewModifier {
    var beside: CGFloat
    @State private var more: (above: CGFloat, below: CGFloat) = (0, 0)

    func body(content: Content) -> some View {
        content
            .onScrollGeometryChange(for: [CGFloat].self) { g in
                // In steps, so scrolling on does not build the sheet anew.
                [g.contentOffset.y, g.contentSize.height - g.containerSize.height - g.contentOffset.y].map { min(max(($0 / 6).rounded() * 6, 0), 36) }
            } action: { _, m in more = (m[0], m[1]) }
            .mask {
                VStack(spacing: 0) {
                    LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom).frame(height: more.above)
                    Color.black
                    LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: more.below)
                }
                .padding(.horizontal, -beside)
            }
    }
}
