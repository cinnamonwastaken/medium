using static Medium.Text;

namespace Medium;

public enum ShopStep { Shop, Cart, Payment, Done }

/// <summary>Where a visit to Steam's shop stands, read from the page's address alone: Medium never looks into the page and changes nothing in it.
/// The same rules stand in launcher/Sources/Medium/Model/ShopStep.swift.</summary>
public static class ShopSteps
{
    public static string Title(this ShopStep s) => s switch { ShopStep.Shop => "Shop", ShopStep.Cart => L("Warenkorb", "Cart"), ShopStep.Payment => L("Bezahlen", "Payment"), _ => L("Fertig", "Done") };

    /// <summary>A window that a page opened, as PayPal does: a purchase never steps back because of it.</summary>
    public static ShopStep Above(string? address, ShopStep was) => (ShopStep)Math.Max((int)was, (int)At(address, was));

    /// <summary>`was`: the step before. Signing in and help belong to whatever they interrupt, PayPal and banks to the payment.</summary>
    public static ShopStep At(string? address, ShopStep was)
    {
        if (was == ShopStep.Done || !Uri.TryCreate(address, UriKind.Absolute, out var u) || u.Host == "") return was;
        var host = u.Host.ToLowerInvariant(); var first = u.AbsolutePath.Split('/', StringSplitOptions.RemoveEmptyEntries).FirstOrDefault() ?? "";
        return host switch
        {
            "store.steampowered.com" => first == "cart" ? ShopStep.Cart : first is "login" or "join" ? was : ShopStep.Shop,
            "checkout.steampowered.com" => ShopStep.Payment,
            "steamcommunity.com" => ShopStep.Shop,
            _ when host.EndsWith(".steampowered.com", StringComparison.Ordinal) => was,
            _ => was == ShopStep.Shop ? ShopStep.Shop : ShopStep.Payment
        };
    }
}
