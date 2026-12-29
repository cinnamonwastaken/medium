using System.Text.Json.Nodes;
using SkiaSharp;

namespace Medium.Tests;

/// <summary>The same made-up answers stand in launcher/Tests/MediumTests/CoverSearchTests.swift.</summary>
public class CoverSearchTests
{
    private const string Wiki = """{"query": {"pages": [{"index": 2, "title": "Minecraft Legends", "description": "2023 video game", "thumbnail": {"source": "https://upload.wikimedia.org/a.png", "width": 300, "height": 450}}, {"index": 1, "title": "Minecraft", "description": "2011 video game"}, {"index": 3, "title": "Steve (Minecraft)", "description": "Video game character", "thumbnail": {"source": "https://upload.wikimedia.org/b.png", "width": 300}}, {"index": 4, "title": "Minecraft Dungeons (game)", "description": "Video game", "thumbnail": {"source": "https://wikimedia.org.evil.example/c.png", "width": 300}}, {"index": 5, "title": "Sand", "description": "Material", "thumbnail": {"source": "https://upload.wikimedia.org/d.png", "width": 300}}]}}""";
    private const string Files = """{"query": {"pages": [{"title": "File:Commons-logo.svg", "imageinfo": [{"mime": "image/svg+xml", "thumburl": "https://upload.wikimedia.org/commons.png"}]}, {"title": "File:Minecraft logo.svg", "imageinfo": [{"mime": "image/svg+xml", "thumburl": "https://upload.wikimedia.org/logo.png"}]}, {"title": "File:Minecraft cover.ogg", "imageinfo": [{"mime": "audio/ogg", "thumburl": "https://upload.wikimedia.org/x.png"}]}]}}""";

    [Fact] public void Names_that_fit()
    {
        Assert.Equal(1, CoverSearch.Likeness("Baldur's Gate", "baldurs gate")); Assert.Equal(1, CoverSearch.Likeness("The Witcher", "Witcher")); Assert.Equal(1, CoverSearch.Likeness("Pokémon", "pokemon"));
        Assert.Equal(0, CoverSearch.Likeness("Portal", "Hades")); Assert.Equal(0, CoverSearch.Likeness("", "Hades"));
        FoundCover F(string t) => new(t, "Steam", t.Length, null);
        Assert.Equal(["Portal", "Portal Reloaded"], CoverSearch.Rank([F("Portal Reloaded"), F("Sand"), F("Portal"), F("Portal")], "Portal").Select(f => f.Title));
    }
    [Fact] public void Only_games_and_only_Wikimedia()
    {
        var (found, bare) = CoverSearch.Parse(JsonNode.Parse(Wiki));
        Assert.Equal(["Minecraft Legends"], found.Select(f => f.Title)); Assert.Equal(["Minecraft", "Minecraft Dungeons (game)"], bare);
        Assert.Equal(["https://upload.wikimedia.org/logo.png"], CoverSearch.ParseFiles(JsonNode.Parse(Files), "Minecraft").Select(f => f.Picture));
        Assert.Empty(CoverSearch.Parse(null).Found);
    }
    [Fact] public void Every_picture_fits_the_case()
    {
        static SKBitmap Of(int w, int h) { var b = new SKBitmap(w, h); b.Erase(new SKColor(128, 128, 128)); return b; }
        var upright = CoverSearch.Upright(Of(400, 600)); Assert.Equal((400, 600), (upright.Width, upright.Height));
        var wide = CoverSearch.Upright(Of(600, 200)); Assert.Equal((600, 900), (wide.Width, wide.Height));
    }
}
