// Probe for the Migros endpoints used by the shopping basket (see docs/shopping-basket-spec.md, section 6).
// Run: mkdir -p /tmp/probe && cp App/Tools/migros_probe.swift /tmp/probe/main.swift && (cd /tmp/probe && swiftc -o probe main.swift && ./probe)
// Needs network access. The date in the product-cards body is hard-coded and should be updated.
import Foundation

let ua = "Mozilla/5.0 (iPhone; CPU iPhone OS 17_5 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.5 Mobile/15E148 Safari/604.1"
let base = "https://www.migros.ch"
let cfg = URLSessionConfiguration.default
cfg.httpCookieStorage = HTTPCookieStorage()
cfg.timeoutIntervalForRequest = 15
let session = URLSession(configuration: cfg)

func call(_ method: String, _ path: String, body: String? = nil, token: String? = nil) async -> (Int, [AnyHashable: Any], Data) {
    var req = URLRequest(url: URL(string: base + path)!)
    req.httpMethod = method
    req.setValue(ua, forHTTPHeaderField: "User-Agent")
    req.setValue("application/json, text/plain, */*", forHTTPHeaderField: "Accept")
    req.setValue("de", forHTTPHeaderField: "Accept-Language")
    req.setValue("de", forHTTPHeaderField: "Migros-Language")
    req.setValue("website-js-1308.0.0", forHTTPHeaderField: "Peer-Id")
    req.setValue("https://www.migros.ch/de", forHTTPHeaderField: "Referer")
    if let token { req.setValue(token, forHTTPHeaderField: "leshopch") }
    if let body {
        req.httpBody = body.data(using: .utf8)
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
    }
    do {
        let (data, resp) = try await session.data(for: req)
        let http = resp as! HTTPURLResponse
        return (http.statusCode, http.allHeaderFields, data)
    } catch {
        print("ERR", error)
        return (-1, [:], Data())
    }
}

let g = await call("GET", "/authentication/public/v1/api/guest?authorizationNotRequired=true")
print("guest", g.0, String(data: g.2, encoding: .utf8)?.prefix(200) ?? "")
let token = (g.1["leshopch"] as? String) ?? (g.1["Leshopch"] as? String)
print("token?", token != nil)

let a = await call("POST", "/product-display/public/v1/autocomplete", body: #"{"region":"national","searchTerm":"Brokkoli","algorithm":"DEFAULT"}"#, token: token)
print("autocomplete", a.0, String(data: a.2, encoding: .utf8)?.prefix(400) ?? "")

let ids = ((try? JSONSerialization.jsonObject(with: a.2)) as? [String: Any])?["productIds"] as? [Int] ?? []
let cardsBody = #"{"offerFilter":{"storeType":"OFFLINE","region":"national","ongoingOfferDate":"2026-11-25T00:00:00"},"productFilter":{"uids":\#(ids)}}"#
print("cards body:", cardsBody)
let c = await call("POST", "/product-display/public/v4/product-cards", body: cardsBody, token: token)
print("cards", c.0, c.2.count, "bytes")
if let arr = (try? JSONSerialization.jsonObject(with: c.2)) as? [[String: Any]] {
    print("keys of first:", (arr.first ?? [:]).keys.sorted())
    for p in arr {
        let offer = p["offer"] as? [String: Any]
        let price = (offer?["price"] as? [String: Any])?["effectiveValue"] ?? "-"
        print(p["uid"] ?? "", p["migrosId"] ?? "", p["title"] ?? "", offer?["quantity"] ?? "-", price, p["productUrls"] ?? "-", p["productAvailability"] ?? "-")
    }
}
if let s = String(data: c.2, encoding: .utf8) { try? s.write(toFile: "/tmp/cards.json", atomically: true, encoding: .utf8) }

// without peer-id / token variations
func bare(_ label: String, token: String?, peer: Bool) async {
    var req = URLRequest(url: URL(string: base + "/product-display/public/v1/autocomplete")!)
    req.httpMethod = "POST"
    req.setValue(ua, forHTTPHeaderField: "User-Agent")
    req.setValue("application/json", forHTTPHeaderField: "Content-Type")
    if peer { req.setValue("website-js-1308.0.0", forHTTPHeaderField: "Peer-Id") }
    if let token { req.setValue(token, forHTTPHeaderField: "leshopch") }
    req.httpBody = #"{"region":"national","searchTerm":"Brokkoli","algorithm":"DEFAULT"}"#.data(using: .utf8)
    let r = try? await URLSession(configuration: .ephemeral).data(for: req)
    print(label, (r?.1 as? HTTPURLResponse)?.statusCode ?? -1)
}
await bare("no token, with peer", token: nil, peer: true)
await bare("token, no peer", token: token, peer: false)
await bare("token+peer, no cookie", token: token, peer: true)
