import Foundation
import NotchCore
import os

/// The battery of an iPhone that trusts this Mac, over a cable or Wi-Fi, and of the Apple Watch paired with it.
/// It goes the way Finder does, through Apple's MobileDevice library, and reads nothing but the battery.
@MainActor
@Observable
final class PhoneLink {
    struct Reading: Equatable { var phone: Device, watch: Device?, at: Date }
    /// The last one stays when the iPhone goes away, as it often sleeps.
    var last: Reading?
    /// Connected to this Mac by cable, so it is surely on a charger.
    private(set) var isByCable = false
    @ObservationIgnored var onLow: (Device) -> Void = { _ in }
    /// The cable went in.
    @ObservationIgnored var onPlug: (Device) -> Void = { _ in }
    @ObservationIgnored private var tellsPlug = false
    @ObservationIgnored private var following: Task<Void, Never>?
    private nonisolated static let log = Logger(subsystem: "local.notchhub", category: "phone")

    /// On a charger as far as is known. By Wi-Fi an old answer says little.
    var isPluggedIn: Bool { isByCable || last.map { $0.phone.isPluggedIn && Date.now.timeIntervalSince($0.at) < 900 } == true }
    @ObservationIgnored private var warned: Set<String> = []
    @ObservationIgnored private var here: [Phone] = []
    @ObservationIgnored private var isReading = false
    /// Something changed during a reading, so that one may be out of date.
    @ObservationIgnored private var isStale = false
    @ObservationIgnored private var isAskingWatch = false
    @ObservationIgnored private var askedWatchAt = Date.distantPast
    @ObservationIgnored private var watchAt = Date.distantPast
    @ObservationIgnored private var triedAt = Date.distantPast
    @ObservationIgnored private var timer: Timer?
    private nonisolated static let queue = DispatchQueue(label: "local.notchhub.phone", qos: .userInitiated)
    /// Its own, since a Watch that is away takes five seconds to say so.
    private nonisolated static let watchQueue = DispatchQueue(label: "local.notchhub.watch", qos: .utility)

    /// One way to an iPhone. The same iPhone can be there by cable and by Wi-Fi.
    private struct Phone: @unchecked Sendable { let device: AnyObject, isCable: Bool }

    /// Open lines to the iPhone's service for its Watch. Each takes one question.
    private struct WatchLines: @unchecked Sendable { let id: String, level: UnsafeMutableRawPointer, charging: UnsafeMutableRawPointer }

    func watch() {
        guard timer == nil, let library = Library.shared else { return }
        let me = Unmanaged.passUnretained(self).toOpaque() // lives as long as the app
        var token: UnsafeMutableRawPointer?
        let error = library.subscribe({ info, me in
            guard let info, let me, let device = info.load(as: UnsafeRawPointer?.self) else { return }
            let event = info.load(fromByteOffset: MemoryLayout<UnsafeRawPointer>.size, as: UInt32.self)
            // This comes on any queue. The iPhone is held on to until the main one has it.
            let phone = Phone(device: Unmanaged<AnyObject>.fromOpaque(device).takeUnretainedValue(), isCable: false), link = Unmanaged<PhoneLink>.fromOpaque(me).takeUnretainedValue()
            DispatchQueue.main.async { link.changed(phone.device, event) }
        }, 0, 0, me, &token, ["NotificationOptionSearchForPairedDevices": true] as CFDictionary)
        guard error == 0 else { return NSLog("Cannot look for an iPhone: \(error)") }
        timer = Timer.scheduledTimer(withTimeInterval: 600, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.refresh() } }
        timer?.tolerance = 120
    }

    private func changed(_ device: AnyObject, _ event: UInt32) {
        guard let library = Library.shared else { return }
        let pointer = Unmanaged.passUnretained(device).toOpaque(), way = library.way(pointer)
        // 1 is a cable and 2 is Wi-Fi. A Watch comes by itself as 3, but only its iPhone knows its battery.
        guard way == 1 || way == 2 else { return }
        here.removeAll { CFEqual($0.device, device) && $0.isCable == (way == 1) }
        if event == 1 { here.append(Phone(device: device, isCable: way == 1)) }
        Self.log.notice("event \(event), way \(way)")
        if way == 1 {
            isByCable = here.contains(where: \.isCable)
            tellsPlug = isByCable && last != nil // not when the app starts
            last?.phone.isPluggedIn = isByCable
            if !isByCable { last?.phone.isCharging = false; last?.phone.power = nil }
        }
        // By Wi-Fi an iPhone comes and goes several times a minute as it sleeps. Asking each time would keep both awake.
        guard way == 1 else { return refresh(after: last == nil ? 15 : 300) }
        refresh(after: 0)
        // An iPhone can take a while to begin charging, and to say so.
        following?.cancel()
        following = Task {
            for wait in isByCable ? [2, 2, 2, 4, 5, 5, 10, 15, 15] : [3, 10] {
                try? await Task.sleep(for: .seconds(wait))
                if Task.isCancelled || isByCable && last?.phone.isCharging == true { return }
                refresh(after: 0)
            }
        }
    }

    func refresh(after seconds: Double = 60) {
        guard let phone = here.first(where: \.isCable) ?? here.first else { return }
        // A question by Wi-Fi costs the iPhone's battery too.
        guard Date.now.timeIntervalSince(triedAt) >= (phone.isCable || seconds < 1 ? seconds : max(seconds, 15)) else { return }
        guard !isReading else { if seconds == 0 { isStale = true }; return }
        isReading = true
        triedAt = .now
        let asksWatch = !isAskingWatch && Date.now.timeIntervalSince(askedWatchAt) >= 60
        Task {
            let (new, lines) = await withCheckedContinuation { done in Self.queue.async { done.resume(returning: Self.read(phone, asksWatch: asksWatch)) } }
            isReading = false
            if var new {
                // The question may have gone by Wi-Fi, or just before the cable.
                if isByCable { new.isPluggedIn = true }
                if new.isCharging != last?.phone.isCharging || new.isPluggedIn != last?.phone.isPluggedIn { Self.log.notice("plugged in \(new.isPluggedIn), charging \(new.isCharging)") }
                if tellsPlug { tellsPlug = false; onPlug(new) }
                last = Reading(phone: new, watch: last?.watch, at: .now)
                warn(new)
            }
            if let lines { ask(lines) }
            if isStale { isStale = false; refresh(after: 0) }
        }
    }

    private func ask(_ lines: WatchLines) {
        isAskingWatch = true
        askedWatchAt = .now
        Task {
            let watch = await withCheckedContinuation { done in Self.watchQueue.async { done.resume(returning: Self.watch(lines)) } }
            isAskingWatch = false
            if let watch {
                last?.watch = watch
                watchAt = .now
                warn(watch)
            } else if let level = last?.watch?.percent {
                // Out of reach, it keeps its last level, with the time of it.
                last?.watch = Device(name: "Apple Watch", symbol: "applewatch", isSound: false, main: level)
                last?.watch?.note = "At \(watchAt.formatted(date: Calendar.current.isDateInToday(watchAt) ? .omitted : .abbreviated, time: .shortened))"
            } else {
                last?.watch = Device(name: "Apple Watch", symbol: "applewatch", isSound: false)
                last?.watch?.note = "Off or away from your iPhone"
            }
        }
    }

    private func warn(_ device: Device) {
        guard let level = device.percent else { return }
        if level > 25 || device.isCharging || device.isPluggedIn { warned.remove(device.name) }
        else if level <= 20, warned.insert(device.name).inserted { onLow(device) }
    }

    private nonisolated static func read(_ phone: Phone, asksWatch: Bool) -> (Device?, WatchLines?) {
        guard let library = Library.shared else { return (nil, nil) }
        let device = Unmanaged.passUnretained(phone.device).toOpaque()
        guard library.connect(device) == 0 else { return (nil, nil) }
        defer { _ = library.disconnect(device) }
        guard library.isPaired(device) == 1, library.checkPairing(device) == 0, library.startSession(device) == 0 else { return (nil, nil) }
        defer { _ = library.stopSession(device) }
        func value(_ name: String, in domain: String? = nil) -> Any? { library.value(device, domain as CFString?, name as CFString)?.takeRetainedValue() }
        let battery = "com.apple.mobile.battery"
        guard let level = value("BatteryCurrentCapacity", in: battery) as? Int, (0...100).contains(level) else { return (nil, nil) }
        let kind = value("DeviceClass") as? String ?? "iPhone"
        var found = Device(name: kind, symbol: kind == "iPad" ? "ipad" : "iphone", isSound: false, main: level)
        found.isCharging = value("BatteryIsCharging", in: battery) as? Bool == true
        found.isPluggedIn = found.isCharging || value("ExternalConnected", in: battery) as? Bool == true
        let more = open("com.apple.mobile.diagnostics_relay", of: device, library).flatMap { ask($0, ["Request": "IORegistry", "EntryClass": "IOPMPowerSource"], library) }
        found.power = ((more?["Diagnostics"] as? [String: Any])?["IORegistry"] as? [String: Any]).flatMap { Power($0) }
        return (found, asksWatch ? watchLines(of: device, library) : nil)
    }

    private nonisolated static func open(_ service: String, of phone: UnsafeMutableRawPointer, _ library: Library) -> UnsafeMutableRawPointer? {
        var line: UnsafeMutableRawPointer?
        return library.startService(phone, service as CFString, nil, &line) == 0 ? line : nil
    }

    /// One question over an open line, which it closes.
    private nonisolated static func ask(_ line: UnsafeMutableRawPointer, _ question: [String: String], _ library: Library) -> [String: Any]? {
        defer { library.endService(line) }
        var answer: Unmanaged<CFTypeRef>?, form = CFPropertyListFormat.xmlFormat_v1_0
        guard library.send(line, question as CFDictionary, .xmlFormat_v1_0) == 0, library.receive(line, &answer, &form) == 0 else { return nil }
        return answer?.takeRetainedValue() as? [String: Any]
    }

    private nonisolated static let watches = "com.apple.companion_proxy"

    /// Gets everything ready while the iPhone is on the line, so the slow answers need not keep it.
    private nonisolated static func watchLines(of phone: UnsafeMutableRawPointer, _ library: Library) -> WatchLines? {
        guard let line = open(watches, of: phone, library), let id = (ask(line, ["Command": "GetDeviceRegistry"], library)?["PairedDevicesArray"] as? [String])?.first,
              let level = open(watches, of: phone, library) else { return nil }
        guard let charging = open(watches, of: phone, library) else { library.endService(level); return nil }
        return WatchLines(id: id, level: level, charging: charging)
    }

    /// The iPhone passes these on to its Watch. Nil when the Watch does not answer.
    private nonisolated static func watch(_ lines: WatchLines) -> Device? {
        guard let library = Library.shared else { return nil }
        func value(_ name: String, _ line: UnsafeMutableRawPointer) -> Any? { (ask(line, ["Command": "GetValueFromRegistry", "GetValueGizmoUDIDKey": lines.id, "GetValueKeyKey": name], library)?["RetrievedValueDictionary"] as? [String: Any])?[name] }
        guard let level = value("BatteryCurrentCapacity", lines.level) as? Int, (0...100).contains(level) else { library.endService(lines.charging); return nil }
        var found = Device(name: "Apple Watch", symbol: "applewatch", isSound: false, main: level)
        found.isCharging = value("BatteryIsCharging", lines.charging) as? Bool == true
        return found
    }
}

/// The parts of Apple's library this needs. It is not public, so without it there is just no iPhone.
private struct Library: @unchecked Sendable {
    typealias Handle = UnsafeMutableRawPointer
    typealias Simple = @convention(c) (Handle) -> Int32
    let connect: Simple, disconnect: Simple, isPaired: Simple, checkPairing: Simple, startSession: Simple, stopSession: Simple, way: Simple
    typealias Value = @convention(c) (Handle, CFString?, CFString) -> Unmanaged<CFTypeRef>?
    let value: Value
    typealias Subscribe = @convention(c) (@convention(c) (UnsafeRawPointer?, Handle?) -> Void, UInt32, UInt32, Handle?, UnsafeMutablePointer<Handle?>, CFDictionary) -> Int32
    let subscribe: Subscribe
    typealias StartService = @convention(c) (Handle, CFString, CFDictionary?, UnsafeMutablePointer<Handle?>) -> Int32
    let startService: StartService
    typealias Send = @convention(c) (Handle, CFTypeRef, CFPropertyListFormat) -> Int32
    let send: Send
    typealias Receive = @convention(c) (Handle, UnsafeMutablePointer<Unmanaged<CFTypeRef>?>, UnsafeMutablePointer<CFPropertyListFormat>) -> Int32
    let receive: Receive
    typealias EndService = @convention(c) (Handle) -> Void
    let endService: EndService

    static let shared: Library? = {
        guard let all = dlopen("/System/Library/PrivateFrameworks/MobileDevice.framework/MobileDevice", RTLD_NOW) else { NSLog("No MobileDevice library"); return nil }
        func find<T>(_ name: String, as type: T.Type) -> T? {
            guard let found = dlsym(all, name) else { NSLog("MobileDevice has no \(name)"); return nil }
            return unsafeBitCast(found, to: type)
        }
        guard let connect = find("AMDeviceConnect", as: Simple.self), let disconnect = find("AMDeviceDisconnect", as: Simple.self), let isPaired = find("AMDeviceIsPaired", as: Simple.self),
              let checkPairing = find("AMDeviceValidatePairing", as: Simple.self), let startSession = find("AMDeviceStartSession", as: Simple.self), let stopSession = find("AMDeviceStopSession", as: Simple.self),
              let way = find("AMDeviceGetInterfaceType", as: Simple.self), let value = find("AMDeviceCopyValue", as: Value.self),
              let subscribe = find("AMDeviceNotificationSubscribeWithOptions", as: Subscribe.self), let startService = find("AMDeviceSecureStartService", as: StartService.self),
              let send = find("AMDServiceConnectionSendMessage", as: Send.self), let receive = find("AMDServiceConnectionReceiveMessage", as: Receive.self),
              let endService = find("AMDServiceConnectionInvalidate", as: EndService.self) else { return nil }
        return Library(connect: connect, disconnect: disconnect, isPaired: isPaired, checkPairing: checkPairing, startSession: startSession, stopSession: stopSession, way: way, value: value, subscribe: subscribe, startService: startService, send: send, receive: receive, endService: endService)
    }()
}
