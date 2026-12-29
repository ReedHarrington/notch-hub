import Foundation

/// Something connected to this Mac over Bluetooth, and how full it is.
public struct Device: Equatable, Sendable {
    public var name: String, symbol: String
    /// AirPods and other headphones.
    public var isSound: Bool
    public var left: Int?, right: Int?, main: Int?, box: Int?
    public var isCharging = false
    /// On a charger, though it may be full or not have begun yet.
    public var isPluggedIn = false
    public var power: Power?
    /// Shown in place of the levels of the parts.
    public var note: String?
    public init(name: String, symbol: String, isSound: Bool = true, left: Int? = nil, right: Int? = nil, main: Int? = nil, box: Int? = nil) { self.name = name; self.symbol = symbol; self.isSound = isSound; self.left = left; self.right = right; self.main = main; self.box = box }

    /// The emptier side, since that one ends the music.
    public var percent: Int? { [left, right].compactMap(\.self).min() ?? main }

    /// Such as "Left 80%, right 90%, case 45%". Empty when there is only one level.
    public var detail: String {
        if let note { return note }
        if isCharging { return ["Charging" + (power?.charge.map { " at \(Power.watts($0))" } ?? ""), power?.minutes.map { "full in \(Power.time($0))" }].compactMap(\.self).joined(separator: ", ") }
        if isPluggedIn { return percent == 100 ? "Full" : "Plugged in" }
        if let use = power?.use { return "Using \(Power.watts(use))" }
        let words = [("left", left), ("right", right), ("case", box)].compactMap { name, level in level.map { "\(name) \($0)%" } }.joined(separator: ", ")
        return words.prefix(1).uppercased() + words.dropFirst()
    }

    /// Reads what `system_profiler SPBluetoothDataType -json` says about the connected devices. Nil when it cannot be read.
    public static func connected(in data: Data) -> [Device]? {
        guard let all = try? JSONSerialization.jsonObject(with: data) as? [String: Any], let parts = all["SPBluetoothDataType"] as? [[String: Any]] else { return nil }
        let devices = parts.flatMap { $0["device_connected"] as? [[String: Any]] ?? [] }.flatMap { $0.map { ($0.key, $0.value) } }
        return devices.compactMap { name, device in
            guard let device = device as? [String: Any] else { return nil }
            func level(_ name: String) -> Int? { (device["device_batteryLevel" + name] as? String).flatMap { Int($0.filter(\.isNumber)) }.flatMap { (0...100).contains($0) ? $0 : nil } }
            let kind = (device["device_minorType"] as? String ?? "").lowercased()
            let left = level("Left"), right = level("Right"), isSound = left != nil || right != nil || kind.contains("head")
            let symbol = isSound ? symbol(device["device_productID"] as? String, isApple: device["device_vendorID"] as? String == "0x004C")
                : kind.contains("keyboard") ? "keyboard" : kind.contains("trackpad") ? "rectangle.and.hand.point.up.left" : kind.contains("mouse") ? "computermouse" : kind.contains("game") ? "gamecontroller" : kind.contains("phone") ? "iphone" : "dot.radiowaves.left.and.right"
            let found = Device(name: name, symbol: symbol, isSound: isSound, left: left, right: right, main: level("Main"), box: level("Case"))
            return found.percent == nil ? nil : found
        }
    }

    static func symbol(_ product: String?, isApple: Bool) -> String {
        guard isApple, let product else { return "headphones" }
        return switch product.uppercased() {
        case "0X2002", "0X200F", "0X2013", "0X2019", "0X201B": "airpods"
        case "0X200E", "0X2014", "0X2024", "0X2027": "airpodspro"
        case "0X200A", "0X201F": "airpodsmax"
        default: "headphones"
        }
    }
}
