import Foundation
import Testing
import WebKit
@testable import Medium

/// PayPal and banks open a window, fill it afterwards and answer the page that opened it.
@MainActor @Suite(.serialized) struct ShopWindowsTests {
    private func until(_ ok: () -> Bool) async { for _ in 0..<400 where !ok() { try? await Task.sleep(for: .milliseconds(20)) } }
    private func page(_ html: String) async -> ShopPage {
        let p = ShopPage(URL(string: "about:blank")!)
        try? await Task.sleep(for: .milliseconds(150))
        p.web.loadHTMLString(html, baseURL: URL(string: "https://checkout.steampowered.com/checkout/")!)
        return p
    }

    @Test func anEmptyWindowIsFilledAnswersAndCloses() async throws {
        let p = await page("""
        <title>waiting</title><script>
        onmessage = e => { document.title = 'paid ' + e.data };
        setTimeout(() => { const w = open('', 'pay'); if (!w) { document.title = 'refused'; return }
          w.document.write("<title>PayPal</title><script>setTimeout(() => { opener.postMessage('yes', '*'); setTimeout(() => close(), 300) }, 300)<\\/script>"); w.document.close() }, 50)
        </script>
        """)
        await until { p.pages.count == 2 }
        #expect(p.pages.count == 2 && p.canGoBack && p.step == .payment)
        #expect(p.web.url?.host() == "checkout.steampowered.com")   // the checkout below is still there
        await until { p.pages.count == 1 && p.web.title == "paid yes" }
        #expect(p.pages.count == 1 && p.web.title == "paid yes" && p.host == "checkout.steampowered.com" && p.step == .payment)
    }

    @Test func backClosesAWindowButNeverThePage() async throws {
        let p = await page("<script>setTimeout(() => open('about:blank'), 50)</script>")
        await until { p.pages.count == 2 }
        #expect(p.pages.count == 2)
        p.back(); #expect(p.pages.count == 1)
        p.back(); p.webViewDidClose(p.web); #expect(p.pages.count == 1)
    }

    @Test func aWindowNeverTakesThePurchaseBack() {
        #expect(ShopStep.above(URL(string: "https://store.steampowered.com/legal/"), was: .payment) == .payment)
        #expect(ShopStep.above(URL(string: "about:blank"), was: .payment) == .payment && ShopStep.above(URL(string: "https://www.paypal.com/x"), was: .cart) == .payment)
    }
}
