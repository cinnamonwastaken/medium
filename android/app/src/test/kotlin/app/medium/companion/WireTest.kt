package app.medium.companion

import org.junit.Assert.*
import org.junit.Test

class WireTest {
    private fun hex(d: ByteArray) = d.joinToString("") { "%02x".format(it) }
    private val secret = ByteArray(32) { it.toByte() }

    /** The same numbers as in launcher/Tests/MediumTests/PhoneTests.swift. */
    @Test fun sameKeysEverywhere() {
        val k = Wire.key(secret, ByteArray(32) { (100 + it).toByte() }, "medium c2s")
        assertEquals("0d9b76c99dac35b0044a40a2a13e7749e6ec77a3da", hex(Wire.seal("hello".toByteArray(), k, 258)))
        assertEquals("b0d8d332d42b175dba3c2326faf5a209", hex(Wire.sign(secret, "find", ByteArray(16) { it.toByte() })))
        assertEquals("hello", String(Wire.open(Wire.seal("hello".toByteArray(), k, 3), k, 3)))
        assertThrows(Exception::class.java) { Wire.open(Wire.seal("hello".toByteArray(), k, 3), k, 4) }
    }

    @Test fun padLooksLikeXInput() {
        val d = PadState(Btn.A or Btn.GUIDE, 7, 255, 1f, -1f, 0f, 2f).bytes(80)
        assertEquals("001407ff" + "ff7f0180" + "0000ff7f" + "5000", hex(d))
    }

    @Test fun onlyHomeNetworks() {
        for (h in listOf("192.168.1.5", "10.0.0.2", "172.20.1.1", "169.254.3.4")) assertTrue(h, Offer.isLocal(h))
        for (h in listOf("8.8.8.8", "172.32.0.1", "example.com", "192.168.1", "300.1.1.1", "")) assertFalse(h, Offer.isLocal(h))
    }
}
