package app.medium.companion

import org.junit.Assert.*
import org.junit.Test
import java.io.File
import java.io.IOException
import java.io.InputStream
import java.net.URL
import java.security.MessageDigest

class UpdateTest {
    private val data = ByteArray(200_000) { (it % 251).toByte() }
    private val sum = MessageDigest.getInstance("SHA-256").digest(data).joinToString("") { "%02x".format(it) }
    private val release = Release("0.5.0", 6, data.size.toLong(), sum, "", "")
    private fun folder(run: (File) -> Unit) { val d = java.nio.file.Files.createTempDirectory("update").toFile(); try { run(d) } finally { d.deleteRecursively() } }
    private fun text(file: String = "Medium-Android.apk", size: String = "5", sha: String = sum, format: Int = 1, code: String = "6", version: String = "0.5.0") =
        """{"format":$format,"notes":{"en":"New \"things\"\nMore","de":"Neues \u00fcber"},"mac":{"version":"1.0.4","file":"Medium.dmg","size":1,"sha256":"x"},
           "android":{"version":"$version","code":$code,"file":"$file","size":$size,"sha256":"$sha"},"other":[true,null,1.5]}"""

    @Test fun readsTheReleaseFile() {
        val r = Updates.parse(text())!!
        assertEquals(Release("0.5.0", 6, 5, sum, "New \"things\"\nMore", "Neues über"), r)
    }

    @Test fun readsTheNewsAsAList() {
        val r = Updates.parse(text().dropLast(1) + ""","news":[{"icon":"flag","en":["A","One."],"de":["B","Eins."],"in":["mac","windows","android"]},{"icon":"star","en":["Mac","x"],"de":["Mac","x"],"in":["mac"]},{"icon":"../x","en":["C","y"],"de":["D","z"]},{"icon":"bolt","en":["only one"],"de":["E","z"]}]}""")!!
        assertEquals(listOf(Release.Point("flag", "A" to "One.", "B" to "Eins."), Release.Point("sparkles", "C" to "y", "D" to "z")), r.news)
        assertEquals(emptyList<Release.Point>(), Updates.parse(text())!!.news)
    }

    @Test fun refusesBadFiles() {
        for (bad in listOf("", "{", "[]", "nonsense", text().dropLast(3), text() + "x", text(format = 2), text(file = "Other.apk"), text(file = "https://evil.example/Medium-Android.apk"),
            text(size = "0"), text(size = "-1"), text(size = "${(1L shl 30) + 1}"), text(size = "\"5\""), text(sha = "abc"), text(code = "0"), text(code = "6.5"), text(version = "soon"),
            "[".repeat(5000), text() + " ".repeat(Updates.Most))) assertNull(bad.take(60), Updates.parse(bad))
    }

    @Test fun offersOnlyNewerCodes() {
        assertTrue(Updates.newer(release, 5)); assertFalse(Updates.newer(release, 6)); assertFalse(Updates.newer(release, 7))
        assertTrue(Updates.newer(release.copy(code = 10), 9))
    }

    @Test fun staysOnGithub() {
        for (good in listOf("https://github.com/a", "https://objects.githubusercontent.com/a?x=1", "https://release-assets.githubusercontent.com:443/a")) assertTrue(good, Updates.allowed(URL(good)))
        for (bad in listOf("http://github.com/a", "https://github.com.evil.example/a", "https://evilgithubusercontent.com/a", "https://example.com/a", "https://x@github.com/a", "https://github.com:8443/a")) assertFalse(bad, Updates.allowed(URL(bad)))
    }

    @Test fun looksOnceADay() {
        val now = 10 * Updates.Day
        assertTrue(Updates.due(now, 0)); assertFalse(Updates.due(now, now - 1000)); assertTrue(Updates.due(now, now - Updates.Day)); assertTrue(Updates.due(now, now + 5000))
        assertTrue(Updates.due(now, now - Updates.Hour, Updates.Hour)); assertFalse(Updates.due(now, now - 1000, Updates.Hour))
        assertTrue(Updates.asks(11, 0, 0, 0, now)); assertFalse(Updates.asks(11, 11, 0, 0, now)); assertFalse(Updates.asks(11, 0, 11, now + 1, now)); assertTrue(Updates.asks(11, 0, 11, now, now)); assertTrue(Updates.asks(12, 0, 11, now + 1, now))
    }

    private fun whole(from: Long, partial: Boolean = true) = if (partial && from > 0) Updates.Answer(206, from, data.inputStream(from.toInt(), data.size - from.toInt())) else Updates.Answer(200, -1, data.inputStream())

    @Test fun goesOnAfterABreak() = folder { d ->
        val breaking = object : InputStream() {
            var i = 0
            override fun read() = if (i < 70_000) data[i++].toInt() and 255 else throw IOException("gone")
        }
        assertThrows(IOException::class.java) { Updates.fetch(d, release, { Updates.Answer(200, -1, breaking) }, { false }, {}) }
        assertFalse(Updates.file(d, release).exists())
        var asked = -1L
        val f = Updates.fetch(d, release, { asked = it; whole(it) }, { false }, {})
        assertTrue(asked in 1..70_000); assertArrayEquals(data, f.readBytes()); assertEquals(1, d.list()!!.size)
        // Here already: not asked for again.
        assertEquals(f, Updates.fetch(d, release, { throw AssertionError() }, { false }, {}))
    }

    @Test fun startsOverWhenTheServerDoes() = folder { d ->
        File(Updates.file(d, release).path + ".part").writeText("something old")
        assertArrayEquals(data, Updates.fetch(d, release, { whole(it, partial = false) }, { false }, {}).readBytes())
    }

    @Test fun refusesAnotherFile() = folder { d ->
        val other = data.clone().also { it[5] = 99 }
        assertThrows(Updates.Wrong::class.java) { Updates.fetch(d, release, { Updates.Answer(200, -1, other.inputStream()) }, { false }, {}) }
        assertThrows(Updates.Wrong::class.java) { Updates.fetch(d, release, { Updates.Answer(200, -1, (data + data).inputStream()) }, { false }, {}) }
        assertThrows(IOException::class.java) { Updates.fetch(d, release, { Updates.Answer(404, -1, ByteArray(0).inputStream()) }, { false }, {}) }
        assertThrows(IOException::class.java) { Updates.fetch(d, release, ::whole, { true }, {}) }
        assertFalse(Updates.file(d, release).exists())
    }

    @Test fun throwsOldPackagesAway() = folder { d ->
        val wanted = Updates.file(d, release).apply { writeText("a") }
        val part = File(wanted.path + ".part").apply { writeText("a") }
        val old = Updates.file(d, release.copy(code = 5)).apply { writeText("a") }
        val stray = File(d, "stray").apply { writeText("a") }
        Updates.tidy(d, 5, release)
        assertTrue(wanted.exists()); assertTrue(part.exists()); assertFalse(old.exists()); assertFalse(stray.exists())
        Updates.tidy(d, 6, null)
        assertEquals(0, d.list()!!.size)
    }
}
