package app.medium.companion

import org.junit.Assert.*
import org.junit.Test
import java.io.ByteArrayInputStream
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.IOException

class HereTest {
    @Test fun findsTheGame() {
        val m = 5L shl 20
        assertEquals("Hero.exe", Programs.best(listOf("Hero.exe" to m, "UnityCrashHandler64.exe" to m, "Hero_Data/a.assets" to 9 * m, "unins000.exe" to 3 * m), "Some Hero"))
        assertEquals("Hero/Binaries/Win64/Hero-Win64-Shipping.exe", Programs.best(listOf("Boot.exe" to 200_000L, "Hero/Binaries/Win64/Hero-Win64-Shipping.exe" to 90 * m, "Engine/Extras/Redist/en-us/UEPrereqSetup_x64.exe" to 40 * m), "The Game"))
        assertEquals("bin/portal.exe", Programs.best(listOf("bin/portal.exe" to m, "bin/tool.exe" to 2 * m), "Portal"))
        assertNull(Programs.best(listOf("readme.txt" to 5L, "setup.exe" to m), "X"))
    }

    @Test fun cutsArguments() = assertEquals(listOf("-a", "b c", "", "-d=x y"), Here.words("  -a \"b c\" \"\" -d=\"x y\" "))

    @Test fun staysInTheFolder() {
        val root = File(System.getProperty("java.io.tmpdir"), "here-test")
        assertEquals(File(root, "a/b.txt").canonicalPath, Here.inside(root, "a\\b.txt").path)
        for (bad in listOf("../x", "a/../../x", "..\\x", "")) assertThrows(IOException::class.java) { Here.inside(root, bad) }
    }

    private fun tar(name: String, d: ByteArray): ByteArray { val h = ByteArray(512); name.toByteArray().copyInto(h); "%011o".format(d.size).toByteArray().copyInto(h, 124); h[156] = '0'.code.toByte()
        return ByteArrayOutputStream().apply { write(h); write(d); write(ByteArray((512 - d.size % 512) % 512)) }.toByteArray() }

    @Test fun unpacks() {
        val to = java.nio.file.Files.createTempDirectory("tar").toFile()
        try {
            val big = ByteArray(200_000).also { it[0] = 1; it[150_000] = 7 }
            Tar.unpack(ByteArrayInputStream(tar("a/one.txt", "hello".toByteArray()) + tar("big", big) + tar("none", ByteArray(0)) + ByteArray(1024)), to)
            assertEquals("hello", File(to, "a/one.txt").readText()); assertArrayEquals(big, File(to, "big").readBytes()); assertEquals(0L, File(to, "none").length())
            assertThrows(IOException::class.java) { Tar.unpack(ByteArrayInputStream(tar("../evil", ByteArray(1))), to) }
        } finally { to.deleteRecursively() }
    }
}
