using System.Globalization;
using System.Text.RegularExpressions;

namespace Medium;

/// <summary>The country whose prices the shop shows, and dollars in its money.</summary>
public static class PriceRegion
{
    /// <summary>Steam's own currency in each country it sells to in one the user knows; Steam bills all others in dollars.</summary>
    public static readonly IReadOnlyDictionary<string, string> Currencies =
        // Steam counts in euros here, also where people pay with something else.
        "AD AT BE BG CY CZ DE DK EE ES FI FR GR HR HU IE IS IT LI LT LU LV MC MT NL PT RO SE SI SK SM".Split(' ').Select(c => (c, "EUR"))
        .Concat("GB:GBP CH:CHF PL:PLN NO:NOK UA:UAH US:USD CA:CAD MX:MXN BR:BRL CL:CLP CO:COP PE:PEN CR:CRC UY:UYU AU:AUD NZ:NZD JP:JPY KR:KRW CN:CNY HK:HKD TW:TWD SG:SGD MY:MYR TH:THB ID:IDR PH:PHP VN:VND IN:INR KZ:KZT IL:ILS SA:SAR AE:AED QA:QAR KW:KWD ZA:ZAR TR:USD AR:USD"
            .Split(' ').Select(p => (p[..2], p[3..]))).ToDictionary(p => p.Item1, p => p.Item2);

    /// <summary>The one the user chose, or Windows'.</summary>
    public static string Country => Currencies.ContainsKey(Settings.Now.PriceCountry) ? Settings.Now.PriceCountry : Web.Country;
    public static string Currency => Currencies.GetValueOrDefault(Country, "USD");

    private static readonly Dictionary<string, string> german =
        "AD:Andorra AT:Österreich BE:Belgien BG:Bulgarien CY:Zypern CZ:Tschechien DE:Deutschland DK:Dänemark EE:Estland ES:Spanien FI:Finnland FR:Frankreich GR:Griechenland HR:Kroatien HU:Ungarn IE:Irland IS:Island IT:Italien LI:Liechtenstein LT:Litauen LU:Luxemburg LV:Lettland MC:Monaco MT:Malta NL:Niederlande PT:Portugal RO:Rumänien SE:Schweden SI:Slowenien SK:Slowakei SM:San_Marino GB:Vereinigtes_Königreich CH:Schweiz PL:Polen NO:Norwegen UA:Ukraine US:Vereinigte_Staaten CA:Kanada MX:Mexiko BR:Brasilien CL:Chile CO:Kolumbien PE:Peru CR:Costa_Rica UY:Uruguay AU:Australien NZ:Neuseeland JP:Japan KR:Südkorea CN:China HK:Hongkong TW:Taiwan SG:Singapur MY:Malaysia TH:Thailand ID:Indonesien PH:Philippinen VN:Vietnam IN:Indien KZ:Kasachstan IL:Israel SA:Saudi-Arabien AE:Vereinigte_Arabische_Emirate QA:Katar KW:Kuwait ZA:Südafrika TR:Türkei AR:Argentinien"
            .Split(' ').ToDictionary(p => p[..2], p => p[3..].Replace('_', ' '));
    /// <summary>In Medium's language. Windows knows a country only in English, in its own tongue and in the system's.</summary>
    public static string Name(string country)
    {
        if (Text.German && german.TryGetValue(country, out var name)) return name;
        try { return new RegionInfo(country).EnglishName; } catch (ArgumentException) { return country; }
    }
    public static IEnumerable<string> Choices => Currencies.Keys.OrderBy(Name, StringComparer.Create(Text.Culture, true));

    private static readonly NumberFormatInfo comma = new() { NumberDecimalSeparator = ",", NumberGroupSeparator = "." };
    /// <summary>"$9.99" as "≈ 9,34 €". Without a rate it stays dollars.</summary>
    public static string Money(double dollars) => Money(dollars, Currency, Rates.PerDollar(Currency));
    public static string Money(double dollars, string currency, double? rate)
    {
        if (currency == "USD" || rate is not { } r) return "$" + dollars.ToString("0.00", CultureInfo.InvariantCulture);
        // Written as in the country itself, like Steam's own prices beside it: not in Medium's language.
        var number = (dollars * r).ToString(currency is "JPY" or "KRW" or "IDR" or "HUF" ? "N0" : "N2", currency is "EUR" or "PLN" or "NOK" or "UAH" or "BRL" ? comma : CultureInfo.InvariantCulture);
        return "≈ " + (currency switch { "EUR" => number + "\u00a0€", "PLN" => number + "\u00a0zł", "NOK" => number + "\u00a0kr", "UAH" => number + "\u00a0₴", "BRL" => "R$\u00a0" + number, "CHF" => "CHF\u00a0" + number, "GBP" => "£" + number, "JPY" => "¥" + number, _ => number + "\u00a0" + currency });
    }
}

/// <summary>The European Central Bank's exchange rates, once a day. Nothing about the user goes along.</summary>
public static partial class Rates
{
    public sealed record Kept(DateTime Asked, Dictionary<string, double> PerEuro);
    private static readonly string file = Paths.File("rates.json");
    private static Kept? kept = Paths.Load<Kept>(file);

    public static double? PerDollar(string currency) => kept is { } k ? PerDollar(currency, k.PerEuro) : null;
    public static double? PerDollar(string currency, IReadOnlyDictionary<string, double> perEuro) =>
        !perEuro.TryGetValue("USD", out var dollar) || dollar <= 0 ? null : currency == "EUR" ? 1 / dollar : perEuro.TryGetValue(currency, out var own) ? own / dollar : null;

    /// <summary>Before prices are shown. The last rates stay when the bank does not answer.</summary>
    public static async Task Refresh()
    {
        if (PriceRegion.Currency == "USD" || kept is { } k && DateTime.UtcNow - k.Asked < TimeSpan.FromHours(12)) return;
        if (await Web.Get("https://www.ecb.europa.eu/stats/eurofxref/eurofxref-daily.xml", 6).ConfigureAwait(false) is not { } data || Parse(System.Text.Encoding.UTF8.GetString(data)) is not { } fresh) return;
        kept = new(DateTime.UtcNow, fresh);
        Paths.Save(file, kept);
    }

    [GeneratedRegex("""currency=['"]([A-Z]{3})['"]\s+rate=['"]([0-9.]+)['"]""")] private static partial Regex Line();
    public static Dictionary<string, double>? Parse(string text)
    {
        var found = new Dictionary<string, double>();
        foreach (Match m in Line().Matches(text)) if (double.TryParse(m.Groups[2].Value, NumberStyles.Float, CultureInfo.InvariantCulture, out var v) && v > 0) found[m.Groups[1].Value] = v;
        return found.ContainsKey("USD") ? found : null;
    }
}
