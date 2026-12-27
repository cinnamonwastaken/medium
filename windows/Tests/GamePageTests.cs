namespace Medium.Tests;

public class GamePageTests
{
    /// <summary>On the Mac the disc of a game without pictures lay over the first letter of its name.</summary>
    [Fact] public void A_disc_never_reaches_the_name_beside_it()
    {
        const double wide = GamePage.CaseHeight * 2 / 3;
        for (var p = 0.0; p <= 1; p += 0.005) Assert.InRange(Sheet.Reaches(wide, Handover.PageSlide, p), 0, GamePage.WordsAt - 4);
        Assert.InRange(Sheet.Reaches(wide, Handover.PageSlide, 1), wide + 60, GamePage.WordsAt - 40);   // it does look out, and at rest there is air
    }

    /// <summary>Every letter as wide as six tenths of its height.</summary>
    private static double Wide(string s, double size) => s.Length * size * 0.6;
    [Fact] public void A_name_gets_smaller_before_it_is_cut()
    {
        Assert.Equal(40, GamePage.TitleSize("Robolo", 600, 1, Wide));
        Assert.Equal(52.8, GamePage.TitleSize("Robolo", 600, 1.32, Wide), 3);
        const string adventures = "The Extraordinarily Long Adventures of Bartholomew and the Clockwork Lighthouse";
        Assert.Equal(30, GamePage.TitleSize(adventures, 716, 1, Wide));
        var narrow = GamePage.TitleSize(adventures, 446, 1.32, Wide); Assert.InRange(narrow, 18, 30);
        // A word that is wider than its line would break in the middle.
        const string one = "Donaudampfschifffahrtsgesellschaft"; Assert.True(Wide(one, GamePage.TitleSize(one, 446, 1, Wide)) <= 446);
        Assert.Equal(18, GamePage.TitleSize(new string('x', 400), 446, 1, Wide));   // some have to be cut, and it always ends
    }
}
