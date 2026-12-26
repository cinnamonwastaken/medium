package app.medium.companion

import org.junit.Assert.*
import org.junit.Test
import java.io.File

class RecordTest {
    private fun form(d: ByteArray) = Form(d.size.toLong(), if (d.isEmpty()) emptyList() else listOf(Bit(0, d.size, Depot.sum(d))))
    private fun placed(path: String, text: String, sure: Boolean = true) = Placed(path, 7, sure, listOf(form(text.toByteArray())))
    private fun map(vararg p: Placed) = p.associateBy { it.path.lowercase() }
    private fun folder(run: (File) -> Unit) { val d = java.nio.file.Files.createTempDirectory("record").toFile(); try { run(d) } finally { d.deleteRecursively() } }
    private fun File.put(path: String, text: String) = File(this, path).also { it.parentFile!!.mkdirs(); it.writeText(text) }

    @Test fun comesBackAsWritten() = folder { d ->
        val all = map(placed("Data/a b.pak", "one"), Placed("empty", 3, false, listOf(Form(0, emptyList()), form("x".toByteArray()))))
        val f = File(d, "list"); Record.write(f, all.values); assertEquals(all, Record.read(f))
        f.appendText("half a li"); assertTrue("damaged: nothing known", Record.read(f).isEmpty())
        assertTrue(Record.read(File(d, "none")).isEmpty())
    }

    @Test fun takesOnlyWhatSteamPutThere() = folder { d ->
        val root = File(d, "game").apply { mkdirs() }
        val dropped = root.put("Data/packs/old.pak", "old"); val changed = root.put("Data/settings.ini", "mine now"); val save = root.put("Data/saves/1.sav", "save")
        val beside = d.put("outside.txt", "old"); val alone = root.put("mods/x/gone.dll", "old")
        Record.clear(root, listOf(placed("Data/packs/old.pak", "old"), placed("Data/settings.ini", "as shipped"), placed("../outside.txt", "old"), placed("mods/x/gone.dll", "old"), placed("never/there", "old")), setOf("data"))
        assertFalse(dropped.exists()); assertFalse(File(root, "Data/packs").exists()); assertFalse(alone.exists()); assertFalse(File(root, "mods").exists())
        assertTrue(changed.exists()); assertTrue(save.exists()); assertTrue(beside.exists()); assertTrue(root.exists())
    }

    @Test fun keepsFoldersTheNewVersionHas() = folder { root ->
        root.put("Data/old", "old"); Record.clear(root, listOf(placed("Data/old", "old")), setOf("data")); assertTrue(File(root, "Data").isDirectory)
    }

    @Test fun knowsWhatIsUnchanged() {
        val a = placed("a", "1"); val old = map(a, placed("b", "1"), placed("gone", "1"))
        assertTrue(Record.same(old["a"], a)); assertFalse(Record.same(old["b"], placed("b", "2"))); assertFalse(Record.same(null, a))
        val now = map(a, placed("b", "2"), placed("c", "3"))
        val p = Record.pending(old, now, false).associateBy { it.path }
        assertEquals(a, p["a"]); assertEquals(2, p.getValue("b").forms.size); assertFalse(p.getValue("b").sure); assertFalse(p.getValue("c").sure); assertEquals(old["gone"], p["gone"])
        // A stopped run is never taken for done, and checking trusts nothing.
        assertFalse(Record.same(p["c"], now.getValue("c"))); assertTrue(Record.pending(old, now, true).none { it.path == "a" && it.sure })
    }
}
