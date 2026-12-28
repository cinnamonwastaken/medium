using static Medium.Text;

namespace Medium;

/// <summary>Settings → Help: what Medium does in places where people should know exactly, above all when buying.
/// The same words stand in launcher/Sources/Medium/Views/HelpViews.swift: change them together, and only to what is true.</summary>
public static class Help
{
    public sealed record Part(string Title, (string Ask, string Say)[] Answers);
    public static Part Buying => new(L("Beim Kaufen", "Buying"),
    [
        (L("Von wem kaufe ich?", "Who am I buying from?"), L("Von Steam, also von Valve. Medium ist nicht der Verkäufer, nimmt kein Geld an und verdient nichts daran. Preis, Rechnung und Vertrag kommen von Steam.", "From Steam, which means Valve. Medium is not the seller, takes no money and earns nothing from it. Price, receipt and contract come from Steam.")),
        (L("Was macht Medium dabei?", "What does Medium do there?"), L("Medium zeigt Steams echte Seite in einem eigenen Fenster und stellt das Spiel und die Schritte daneben. Es ändert die Seite nicht, füllt nichts aus und liest nur ihre Adresse, um den Schritt zu erkennen. Beim Bezahlen fragt es Steam alle 15 Sekunden, ob das Spiel jetzt dir gehört.", "Medium shows Steam’s real page in a window of its own, with the game and the steps beside it. It does not change the page, fills nothing in and reads only its address, to tell which step you are at. While you pay, it asks Steam every 15 seconds whether the game is yours now.")),
        (L("Wer sieht meine Zahlungsdaten?", "Who sees my payment details?"), L("Steam und der Dienst, mit dem du bezahlst, zum Beispiel PayPal oder deine Bank. Medium sieht und speichert sie nicht.", "Steam and the service you pay with, such as PayPal or your bank. Medium neither sees nor stores them.")),
        (L("Wie bekomme ich mein Geld zurück?", "How do I get my money back?"), L("Über Steam. In der Regel erstattet Steam innerhalb von 14 Tagen, wenn du weniger als zwei Stunden gespielt hast. Es gelten Steams Regeln und deine gesetzlichen Rechte.", "Through Steam. Steam usually refunds within 14 days if you have played less than two hours. Steam’s rules and your legal rights apply.")),
        (L("Geht es auch ohne dieses Fenster?", "Can I do without this window?"), L("Ja. Die Weltkugel oben im Fenster öffnet dieselbe Seite in deinem Browser.", "Yes. The globe at the top of the window opens the same page in your browser.")),
    ]);
    public static Part Account => new(L("Anmeldung im Shop", "Signing in to the shop"),
    [
        (L("Warum bin ich dort schon angemeldet?", "Why am I already signed in there?"), L("Weil du dich in Medium bei Steam angemeldet hast. Medium holt dafür bei Steam eine kurzlebige Anmeldung und gibt sie nur an Steams eigene Seiten. Klappt das nicht, fragt Steam wie gewohnt nach.", "Because you signed in to Steam in Medium. Medium gets a short-lived sign-in from Steam and hands it only to Steam’s own pages. If that fails, Steam asks as usual.")),
        (L("Warum fragt PayPal wieder nach?", "Why does PayPal ask again?"), L("Wie lange du angemeldet bleibst, entscheidet PayPal. Solange Medium offen ist, bleibt die Anmeldung bestehen. Danach fragt PayPal meistens neu, außer du bleibst dort angemeldet oder speicherst die Zahlungsart bei Steam.", "PayPal decides how long you stay signed in. Medium keeps the sign-in while it is open. After that PayPal usually asks again, unless you choose to stay signed in there or save the payment method at Steam.")),
        (L("Wie werde ich das wieder los?", "How do I get rid of that?"), L("Melde dich in Medium bei Steam ab. Dann verschwindet alles, was sich das Fenster gemerkt hat.", "Sign out of Steam in Medium. Everything the window remembered then goes too.")),
    ]);
    public static Part Prices => new(L("Preise und Vorschläge", "Prices and suggestions"),
    [
        (L("Woher kommen die Preise?", "Where do the prices come from?"), L("Steams Preise kommen von Steam. Die von Epic Games und GOG kommen von CheapShark in Dollar, Medium rechnet sie mit dem Tageskurs der EZB um und schreibt ≈ davor. Es gilt immer der Preis auf der Seite des Shops.", "Steam’s prices come from Steam. Those of Epic Games and GOG come from CheapShark in dollars; Medium converts them at the ECB’s daily rate and marks them ≈. The price on the store’s own page always counts.")),
        (L("Wie entstehen die Vorschläge?", "Where do the suggestions come from?"), L("Aus deinen Antworten zum Geschmack und den Spielen, die du hast. Das rechnet Medium auf deinem Gerät aus. Niemand kann für einen Platz bezahlen.", "From your answers about your taste and the games you have. Medium works that out on your device. Nobody can pay for a place.")),
        (L("Verdient jemand an den Links?", "Does anyone earn from the links?"), L("Links zu Angeboten anderer Shops führen über CheapShark, das dafür eine Provision bekommen kann. Medium bekommt nichts.", "Links to other stores’ offers go through CheapShark, which may receive a commission. Medium receives nothing.")),
    ]);
    public static Part[] All => [Buying, Account, Prices];
}
