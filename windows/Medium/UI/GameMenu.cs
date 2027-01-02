using static Medium.Text;

namespace Medium;

/// <summary>What a right click on a game offers, wherever its cover stands.</summary>
public static class GameMenu
{
    public static void Show(Game g)
    {
        var lib = Library.Now; var w = MainWindow.Now; g = lib[g.Id] ?? g;
        var all = new List<(string, string, Action)>();
        if (g is { Owned: true, Installed: true }) all.Add(("play.fill", L("Spielen", "Play"), () => w.Play(g)));
        else if (g is { Owned: true, Store: Store.Steam }) all.Add(("tray.and.arrow.down", L("Installieren", "Install"), () => Launcher.Install(g)));
        if (g.Owned)
        {
            all.Add((lib.IsFavorite(g) ? "heart.fill" : "heart", lib.IsFavorite(g) ? L("Kein Favorit mehr", "Remove from Favorites") : L("Zu Favoriten hinzufügen", "Add to Favorites"), () => lib.Favorite(g)));
            all.Add((lib.StageOf(g)?.Icon() ?? "bookmark", lib.StageOf(g) is { } now ? now.Title() + " …" : StageChoice.Name + " …", () => StageChoice.Show(g)));
            all.Add(("square.stack.3d.up", L("Sammlungen …", "Collections…"), () => w.Show(new Shelving(g))));
            if (GamePage.Bare(g)) all.Add(("magnifyingglass", L("Titelbild online suchen …", "Find a Cover Online…"), () => w.Show(new Designer(g, side: Designer.Side.Front, searches: true))));
            all.Add(("wand.and.stars", L("Gestalten …", "Customize…"), () => w.Show(new Designer(g))));
            if (Directory.Exists(g.Folder)) all.Add(("folder", L("Ordner öffnen", "Open Folder"), () => Opener.Folder(g.Folder!)));
            if (g.Store != Store.Own && !Launcher.Now.Holds(g)) all.Add(("xmark.circle", L("In Medium ausblenden", "Hide in Medium"), () => lib.Hide(g)));
        }
        else if (g.SteamId is { } id)
        {
            all.Add((lib.IsWished(id) ? "heart.fill" : "heart", lib.IsWished(id) ? L("Von der Wunschliste nehmen", "Remove from Wishlist") : L("Auf die Wunschliste", "Add to Wishlist"), () => lib.Wish(id)));
            all.Add(("bag", L("Bei Steam ansehen", "View on Steam"), () => ShopWindow.Open(g)));
        }
        if (all.Count > 0) w.Show(Dialog.Menu(g.Name, all));
    }
}
