import SwiftUI

/// Settings → Help: what Medium does in places where people should know exactly, above all when buying.
/// The same words stand in windows/Medium/Core/Help.cs: change them together, and only to what is true.
enum HelpPart: CaseIterable {
    case buying, account, prices

    var title: String {
        switch self { case .buying: L("Beim Kaufen"); case .account: L("Anmeldung im Shop"); case .prices: L("Preise und Vorschläge") }
    }
    var answers: [(ask: String, say: String)] {
        switch self {
        case .buying: [
            (L("Von wem kaufe ich?"), L("Von Steam, also von Valve. Medium ist nicht der Verkäufer, nimmt kein Geld an und verdient nichts daran. Preis, Rechnung und Vertrag kommen von Steam.")),
            (L("Was macht Medium dabei?"), L("Medium zeigt Steams echte Seite in einem eigenen Fenster und stellt das Spiel und die Schritte daneben. Es ändert die Seite nicht, füllt nichts aus und liest nur ihre Adresse, um den Schritt zu erkennen. Beim Bezahlen fragt es Steam alle 15 Sekunden, ob das Spiel jetzt dir gehört.")),
            (L("Wer sieht meine Zahlungsdaten?"), L("Steam und der Dienst, mit dem du bezahlst, zum Beispiel PayPal oder deine Bank. Medium sieht und speichert sie nicht.")),
            (L("Wie bekomme ich mein Geld zurück?"), L("Über Steam. In der Regel erstattet Steam innerhalb von 14 Tagen, wenn du weniger als zwei Stunden gespielt hast. Es gelten Steams Regeln und deine gesetzlichen Rechte.")),
            (L("Geht es auch ohne dieses Fenster?"), L("Ja. Die Weltkugel oben im Fenster öffnet dieselbe Seite in deinem Browser."))]
        case .account: [
            (L("Warum bin ich dort schon angemeldet?"), L("Weil du dich in Medium bei Steam angemeldet hast. Medium holt dafür bei Steam eine kurzlebige Anmeldung und gibt sie nur an Steams eigene Seiten. Klappt das nicht, fragt Steam wie gewohnt nach.")),
            (L("Warum fragt PayPal wieder nach?"), L("Wie lange du angemeldet bleibst, entscheidet PayPal. Solange Medium offen ist, bleibt die Anmeldung bestehen. Danach fragt PayPal meistens neu, außer du bleibst dort angemeldet oder speicherst die Zahlungsart bei Steam.")),
            (L("Wie werde ich das wieder los?"), L("Melde dich in Medium bei Steam ab. Dann verschwindet alles, was sich das Fenster gemerkt hat."))]
        case .prices: [
            (L("Woher kommen die Preise?"), L("Steams Preise kommen von Steam. Die von Epic Games und GOG kommen von CheapShark in Dollar, Medium rechnet sie mit dem Tageskurs der EZB um und schreibt ≈ davor. Es gilt immer der Preis auf der Seite des Shops.")),
            (L("Wie entstehen die Vorschläge?"), L("Aus deinen Antworten zum Geschmack und den Spielen, die du hast. Das rechnet Medium auf deinem Gerät aus. Niemand kann für einen Platz bezahlen.")),
            (L("Verdient jemand an den Links?"), L("Links zu Angeboten anderer Shops führen über CheapShark, das dafür eine Provision bekommen kann. Medium bekommt nichts."))]
        }
    }
}

struct HelpTexts: View {
    var parts: [HelpPart] = HelpPart.allCases
    var body: some View {
        VStack(alignment: .leading, spacing: 34) {
            ForEach(parts, id: \.self) { p in
                VStack(alignment: .leading, spacing: 18) {
                    Text(p.title).font(.ui(22, .semibold)).accessibilityAddTraits(.isHeader)
                    ForEach(p.answers, id: \.ask) { a in
                        VStack(alignment: .leading, spacing: 5) {
                            Text(a.ask).font(.ui(15.5, .semibold))
                            Text(a.say).font(.ui(15)).foregroundStyle(.white.opacity(0.82)).lineSpacing(3)
                        }
                    }
                }
            }
        }
        .fixedSize(horizontal: false, vertical: true).frame(maxWidth: 620, alignment: .leading)
    }
}

/// What the question mark in the shop window opens.
struct BuyingHelp: View {
    var body: some View {
        SheetFrame(L("Wie funktioniert der Kauf?"), subtitle: L("Auch unter Einstellungen → Hilfe."), width: 580, height: 600) { HelpTexts(parts: [.buying, .account]) }
    }
}

struct HelpSettings: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 34) {
            HelpTexts()
            VStack(alignment: .leading, spacing: 16) {
                Text("Mehr Hilfe").font(.ui(22, .semibold)).accessibilityAddTraits(.isHeader)
                HStack(spacing: 10) {
                    Button("Steams Hilfe zu Käufen") { Links.open(URL(string: "https://help.steampowered.com/")!, "Steam") }
                    Button("Auf Discord fragen") { NSWorkspace.shared.open(URL(string: "https://discord.gg/5yNquwsZMH")!) }
                }
                .buttonStyle(SoftButtonStyle())
                Text("Medium ist ein unabhängiges Projekt und gehört nicht zu Valve, Epic Games, GOG, PayPal oder CheapShark.").font(.ui(13.5)).foregroundStyle(QuietStyle()).fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: 620, alignment: .leading)
        }
    }
}
