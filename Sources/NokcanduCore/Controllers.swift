import Foundation
import IOKit.hid

/// Game controllers connected to the Mac: who made them and what kind of device each is.
public enum Controllers {
    /// Controller makers whose controllers Nokcandu has pictures, labels and readers for.
    public enum Family: String, CaseIterable, Sendable {
        /// `steam2026`: the Steam Controller (2026), for its labels and picture only. It reports Valve's vendor ID, so
        /// it isn't among `allCases` (which matches vendor IDs).
        case nintendo, playstation, valve, steam2026
        public static var allCases: [Family] { [.nintendo, .playstation, .valve] }
        public var vendorID: Int { switch self { case .nintendo: 0x057E; case .playstation: 0x054C; case .valve, .steam2026: 0x28DE } }
        public var title: String { switch self { case .nintendo: "Nintendo"; case .playstation: "PlayStation"; case .valve: "Steam"; case .steam2026: "Steam Controller (2026)" } }
        /// Valve's layout (either Steam Controller): its trackpads and back grips.
        public var isSteam: Bool { self == .valve || self == .steam2026 }
        public static func of(vendorID: Int) -> Family? { allCases.first { $0.vendorID == vendorID } }
    }

    // MARK: What's plugged in

    public struct Connected: Identifiable, Hashable, Sendable {
        public var id: String { "\(vendorID):\(productID):\(location)" }
        public var name: String
        public var vendorID: Int
        public var productID: Int
        public var location: Int
        public var bluetooth: Bool
        /// It reports itself as a joystick or gamepad. The original Steam Controller presents keyboard,
        /// mouse and a Valve-specific interface instead.
        public var isGamepad: Bool
        /// Its primary usage page (1 generic desktop, 2 simulation controls).
        public var usagePage: Int = 1
        public var usage: Int = 0
        /// Original wireless dongle, not proof that any paired controller is awake.
        public var isSteamControllerReceiver: Bool { vendorID == 0x28DE && productID == 0x1142 && !bluetooth }
        public var displayName: String {
            if isSteamControllerReceiver { return "Steam Controller receiver" }
            if vendorID == 0x28de && productID == 0x1102 && !bluetooth { return "Steam Controller (2015 · USB)" }
            return name
        }
        public var family: Family? { Family.of(vendorID: vendorID) }
        public var kind: Kind { Controllers.kind(vendorID: vendorID, productID: productID, usagePage: usagePage, usage: usage) }
        public var hasMotion: Bool {
            guard !isSteamControllerReceiver else { return false }
            switch family {
            case .nintendo: return [0x2006, 0x2007, 0x2009, 0x200E, 0x2066, 0x2067, 0x2069].contains(productID)
            case .playstation: return true
            case .valve, .steam2026: return true
            case nil: return false
            }
        }
        public var ids: String { String(format: "%04X:%04X", vendorID, productID) }
    }

    public enum Kind: String, Sendable {
        case gamepad, wheel, flight, joystick
        public var title: String {
            switch self { case .gamepad: "Controller"; case .wheel: "Racing wheel or pedals"; case .flight: "Flight controls"; case .joystick: "Joystick" }
        }
        public var symbol: String {
            switch self { case .gamepad: "gamecontroller"; case .wheel: "steeringwheel"; case .flight: "airplane"; case .joystick: "arcade.stick" }
        }
    }

    /// Racing and flight gear makers (and the wheel/flight ranges of makers that also sell other things).
    static let wheelMakers: Set<Int> = [0x0EB7 /* Fanatec */, 0x346E /* Moza */, 0x3670 /* Simagic */, 0x3416 /* Cammus */, 0x16D0 /* Simucube */, 0x30B7 /* Heusinkveld */, 0x1DD2 /* Leo Bodnar */]
    static let flightMakers: Set<Int> = [0x231D /* VKB */, 0x3344 /* Virpil */, 0x294B /* Honeycomb */, 0x4098 /* WinWing */, 0x068E /* CH Products */, 0x06A3 /* Saitek */, 0x0738 /* Mad Catz */, 0x10F5 /* Turtle Beach */]
    static let logitechWheels: Set<Int> = [0xC294, 0xC295, 0xC298, 0xC299, 0xC29A, 0xC29B, 0xC24F, 0xC260, 0xC261, 0xC262, 0xC266, 0xC267, 0xC26D, 0xC26E, 0xC268, 0xC272]
    static let logitechFlight: Set<Int> = [0xC215, 0xC21A, 0xC21C, 0xC287, 0xC286, 0x0A38, 0xC2AB, 0xC2A8, 0xC2A9]

    public static func kind(vendorID v: Int, productID p: Int, usagePage: Int, usage: Int) -> Kind {
        if wheelMakers.contains(v) { return .wheel }
        if flightMakers.contains(v) { return .flight }
        if v == 0x046D { if logitechWheels.contains(p) { return .wheel }; if logitechFlight.contains(p) { return .flight } }
        if v == 0x044F {                                    // Thrustmaster: wheels are B6xx, flight sticks/throttles/pedals the rest
            if (0xB650...0xB6FF).contains(p) && ![0xB679, 0xB687].contains(p) { return .wheel }
            return usage == kHIDUsage_GD_GamePad ? .gamepad : .flight
        }
        if usagePage == 2 { return usage == 0x02 ? .wheel : .flight }       // simulation controls: automobile / flight…
        // Nintendo, PlayStation and Steam controllers are controllers, whatever they call themselves (a Switch Pro
        // Controller reports itself as a joystick).
        if Family.of(vendorID: v) != nil { return .gamepad }
        if usage == kHIDUsage_GD_Joystick || usage == kHIDUsage_GD_MultiAxisController { return .joystick }
        return .gamepad
    }

    /// Game controllers connected to this Mac (reads their descriptions; nothing is opened).
    public static func connected() -> [Connected] {
        let manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
        let matches: [[String: Any]] = [
            [kIOHIDDeviceUsagePageKey: kHIDPage_GenericDesktop, kIOHIDDeviceUsageKey: kHIDUsage_GD_GamePad],
            [kIOHIDDeviceUsagePageKey: kHIDPage_GenericDesktop, kIOHIDDeviceUsageKey: kHIDUsage_GD_Joystick],
            [kIOHIDDeviceUsagePageKey: kHIDPage_GenericDesktop, kIOHIDDeviceUsageKey: kHIDUsage_GD_MultiAxisController],
            [kIOHIDVendorIDKey: Family.valve.vendorID],
            [kIOHIDDeviceUsagePageKey: 0x02],                                // simulation controls (some pedals, yokes, panels)
        ]
        IOHIDManagerSetDeviceMatchingMultiple(manager, matches as CFArray)
        guard let set = IOHIDManagerCopyDevices(manager) as? Set<IOHIDDevice> else { return [] }
        func int(_ d: IOHIDDevice, _ k: String) -> Int { (IOHIDDeviceGetProperty(d, k as CFString) as? NSNumber)?.intValue ?? 0 }
        func str(_ d: IOHIDDevice, _ k: String) -> String? { IOHIDDeviceGetProperty(d, k as CFString) as? String }
        var byDevice: [String: Connected] = [:]
        for d in set {
            let page = int(d, kIOHIDPrimaryUsagePageKey), usage = int(d, kIOHIDPrimaryUsageKey)
            let gamepad = page == kHIDPage_GenericDesktop && (usage == kHIDUsage_GD_GamePad || usage == kHIDUsage_GD_Joystick || usage == kHIDUsage_GD_MultiAxisController)
            let transport = str(d, kIOHIDTransportKey)?.lowercased() ?? ""
            let c = Connected(name: str(d, kIOHIDProductKey) ?? "Controller", vendorID: int(d, kIOHIDVendorIDKey), productID: int(d, kIOHIDProductIDKey),
                              location: int(d, kIOHIDLocationIDKey), bluetooth: transport.contains("bluetooth"), isGamepad: gamepad,
                              usagePage: page, usage: usage)
            // One physical controller can show several interfaces (the Steam Controller's keyboard and mouse); keep one.
            let key = "\(c.vendorID):\(c.productID):\(c.location)"
            if let existing = byDevice[key], existing.isGamepad || !c.isGamepad { continue }
            byDevice[key] = c
        }
        return byDevice.values.sorted { $0.name < $1.name }
    }

}
