package app.medium.companion

import org.junit.Assert.assertEquals
import org.junit.Test

class ReportsTest {
    @Test fun reportsNameNobody() {
        for ((from, to) in listOf(
            "Could not find file 'C:\\Users\\Ann\\it's.txt'." to "Could not find file <text>.",
            "open failed: /data/user/0/My Game/save.dat" to "open failed: <path>",
            "GET https://example.com/a?id=5 failed" to "GET <link> failed",
            "mail ann@example.com, id 76561198000000000" to "mail <address> id <number>",
            "Index 7 out of bounds for length 3" to "Index 7 out of bounds for length 3")) assertEquals(to, Reports.clean(from))
        assertEquals(null, Reports.clean(null)); assertEquals(300, Reports.clean("a b ".repeat(200))!!.length)
    }
}
