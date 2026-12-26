package app.medium.companion

import org.junit.Assert.*
import org.junit.Assume.assumeTrue
import org.junit.Test
import java.io.File

class SteamTest {
    @Test fun messagesComeBackAsTheyWent() {
        val g = Got(Put().num(1, -5L).put(2, "Grüße").fix64(3, Long.MIN_VALUE + 7).fix32(4, -2).put(5, Put().num(1, 300)).put(5, Put().num(1, 301)).num(6, 1).num(6, 200).put(7, byteArrayOf(1, 0xC8.toByte(), 1)).done())
        assertEquals(-5L, g.num(1)); assertEquals("Grüße", g.text(2)); assertEquals(Long.MIN_VALUE + 7, g.num(3)); assertEquals(-2, g.int(4)); assertEquals(listOf(300, 301), g.all(5).map { it.int(1) }); assertEquals(listOf(1L, 200L), g.nums(6)); assertEquals(listOf(1L, 200L), g.nums(7)); assertFalse(g.has(8))
    }
    @Test fun sumLikeSteams() { fun slow(d: ByteArray): Int { var a = 0L; var b = 0L; for (x in d) { a = (a + (x.toInt() and 0xFF)) % 65521; b = (b + a) % 65521 }; return ((b shl 16) or a).toInt() }
        for (n in listOf(0, 1, 5, 65521, 70000, 1 shl 20)) { val d = ByteArray(n) { (it * 31 + it / 7).toByte() }; assertEquals("$n", slow(d), Depot.sum(d)) } }
    private val sample = """"appinfo" { "appid" "7" "common" { "name" "Big \"Game\"" } "config" { "launch" { "0" { "executable" "mac.app" "config" { "oslist" "macos" } } "1" { "executable" "bin\\Game.exe" "arguments" "-x 1" "type" "default" "config" { "oslist" "windows" } } "2" { "executable" "Editor.exe" "type" "editor" } } }
        "depots" { "10" { "config" { "oslist" "windows" "osarch" "64" } "manifests" { "public" { "gid" "18446744073709551615" "size" "1000" } } } "11" { "config" { "oslist" "windows" "osarch" "32" } "manifests" { "public" { "gid" "3" "size" "900" } } } "12" { "config" { "oslist" "linux" } "manifests" { "public" "4" } } "13" { "manifests" { "public" "5" } }
        "14" { "config" { "language" "german" } "manifests" { "public" { "gid" "6" "size" "5" } } } "15" { "config" { "language" "french" } "manifests" { "public" "7" } } "16" { "dlcappid" "99" "manifests" { "public" "8" } } "228989" { "sharedinstall" "1" "depotfromapp" "228980" "manifests" { "public" "9" } } "branches" { "public" { "buildid" "1" } } } }"""
    @Test fun picksWhatWindowsNeeds() {
        val p = Depot.plan(7, Vdf.read(sample), "german")!!
        assertEquals("Big \"Game\"", p.name); assertEquals(listOf(10, 13, 14, 16), p.parts.map { it.depot }); assertEquals(-1L, p.parts[0].manifest); assertEquals("bin/Game.exe", p.exe); assertEquals("-x 1", p.args); assertTrue(p.parts.last().dlc)
        assertEquals(listOf(10, 13, 16), Depot.plan(7, Vdf.read(sample), "english")!!.parts.map { it.depot })
    }
    @Test fun passwordIsLockedWithSteamsKey() {
        val k = java.security.KeyPairGenerator.getInstance("RSA").apply { initialize(2048) }.genKeyPair(); val p = k.public as java.security.interfaces.RSAPublicKey
        val b = java.util.Base64.getDecoder().decode(Login.lock("pä ss", p.modulus.toString(16), p.publicExponent.toString(16)))
        assertEquals("pä ss", String(javax.crypto.Cipher.getInstance("RSA/ECB/PKCS1Padding").run { init(javax.crypto.Cipher.DECRYPT_MODE, k.private); doFinal(b) }))
    }
    /** The real Steam says no to a name nobody has: then our question was understood. Only when wanted: MEDIUM_STEAM_LOGIN=1. */
    @Test fun realNo() {
        assumeTrue(System.getenv("MEDIUM_STEAM_LOGIN") != null)
        try { Cm().connect().use { Login.begin(it, "medium_test_nobody_4711", "not a password", "Medium (test)") }; fail("signed in?") } catch (e: SteamNo) { println("steam says ${e.code}"); assertEquals(5, e.code) }
    }
    /** Asks the real Steam, without an account. Only when wanted: MEDIUM_STEAM_TEST=<folder>. */
    @Test fun realDownload() {
        val to = System.getenv("MEDIUM_STEAM_TEST"); assumeTrue(to != null); val root = File(to!!, "game")
        Cm().connect().use { cm ->
            cm.signIn(null, null); val v = cm.info(listOf(1007)).getValue(1007); val p = Depot.plan(1007, v, "english")!!; println("plan ${p.name} ${p.parts} ${p.exe}")
            var t = System.nanoTime(); val f = Depot.fetch(cm, p, root, { false }, {}, { _, _ -> }); println("first ${(System.nanoTime() - t) / 1000000} ms, ${f.size} files, ${f.sumOf { it.second }} bytes")
            t = System.nanoTime(); Depot.fetch(cm, p, root, { false }, {}, { _, _ -> }); println("again ${(System.nanoTime() - t) / 1000000} ms")
            val big = File(root, f.maxBy { it.second }.first); java.io.RandomAccessFile(big, "rw").use { it.seek(100); it.write(ByteArray(50)) }; val before = big.readBytes(); File(root.path + ".have").delete(); big.setLastModified(1)
            Depot.fetch(cm, p, root, { false }, {}, { _, _ -> }); assertFalse("repaired", before.contentEquals(big.readBytes())); for ((n, s) in f) assertEquals(n, s, File(root, n).length())
        }
    }
}
