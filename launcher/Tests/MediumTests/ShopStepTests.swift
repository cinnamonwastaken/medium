import Foundation
import Testing
@testable import Medium

@Test(arguments: [
    ("https://store.steampowered.com/app/620/", ShopStep.shop, ShopStep.shop), ("https://store.steampowered.com/cart/", .shop, .cart), ("https://store.steampowered.com/login/?redir=cart", .cart, .cart),
    ("https://checkout.steampowered.com/checkout/?purchasetype=self", .cart, .payment), ("https://checkout.steampowered.com/login/?checkout=1", .cart, .payment), ("https://www.paypal.com/checkoutnow", .payment, .payment),
    ("https://bank.example/3ds", .payment, .payment), ("https://help.steampowered.com/", .payment, .payment), ("https://studio.example/", .shop, .shop), ("https://store.steampowered.com/", .payment, .shop),
    ("https://store.steampowered.com.evil.example/cart", .shop, .shop), ("https://store.steampowered.com/", .done, .done)
])
func shopStepsComeFromTheAddress(_ address: String, _ was: ShopStep, _ now: ShopStep) { #expect(ShopStep.at(URL(string: address), was: was) == now) }
