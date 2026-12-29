import NotchCore
import SwiftUI

/// How long this Mac lasts, and how full everything else is.
struct BatteryView: View {
    let hub: Hub

    var body: some View {
        HStack(spacing: 18) {
            mac.frame(width: 210).frame(maxHeight: .infinity)
            Divider().overlay(.white.opacity(0.12))
            devices.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .task {
            while !Task.isCancelled {
                if hub.isOpen { hub.battery.refresh(); hub.devices.refresh(all: true); hub.phone.refresh(after: 5) }
                try? await Task.sleep(for: .seconds(5))
            }
        }
    }

    /// Green while charging, yellow when low.
    private func color(_ percent: Int?, isCharging: Bool) -> Color { isCharging ? .green : (percent ?? 100) <= 20 ? .yellow : .white }

    private func bar(_ percent: Int, _ color: Color) -> some View {
        GeometryReader { area in
            Capsule().fill(color.opacity(0.2))
            Capsule().fill(color).frame(width: area.size.width * Double(percent) / 100)
        }
    }

    private var mac: some View {
        let battery = hub.battery, percent = battery.percent ?? 0, power = battery.power
        let color = color(percent, isCharging: battery.isPluggedIn)
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                Text("\(percent)%").font(.system(size: 32, weight: .semibold).monospacedDigit()).foregroundStyle(color).fixedSize()
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 4) {
                        Text("This Mac").font(.system(size: 12, weight: .semibold))
                        if battery.isPluggedIn { Image(systemName: "bolt.fill").font(.system(size: 10)).foregroundStyle(.green) }
                    }
                    Text(battery.words).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(2)
                }
            }
            .frame(height: 38)
            bar(percent, color).frame(height: 6).padding(.top, 4)
            Spacer(minLength: 8)
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 6) {
                GridRow {
                    fact("Using now", power?.use.map(Power.watts))
                    fact("Charger", power?.charger.map { "\($0) W" } ?? (battery.isPluggedIn ? nil : "Not plugged in"))
                }
                GridRow {
                    fact("Battery health", (battery.health ?? power?.health).map { "\($0)%" })
                    fact("Charge cycles", power?.cycles.map { $0.formatted() })
                }
                GridRow {
                    if let charge = power?.charge { fact("Charging at", Power.watts(charge)) } else { fact("Charge left", power?.charged.map { "\($0.formatted()) mAh" }) }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func fact(_ name: String, _ value: String?) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(name).font(.system(size: 10)).foregroundStyle(.secondary)
            Text(value ?? "–").font(.system(size: 12, weight: .semibold).monospacedDigit())
        }
        .lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private var devices: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Other devices").font(.system(size: 12, weight: .semibold)).foregroundStyle(.secondary)
            ScrollView {
                VStack(spacing: 6) {
                    if let last = hub.phone.last {
                        // It answers only while it is awake and near.
                        let isOld = !hub.phone.isByCable && Date.now.timeIntervalSince(last.at) > 120, at = "At \(last.at.formatted(date: Calendar.current.isDateInToday(last.at) ? .omitted : .abbreviated, time: .shortened))"
                        row(last.phone, isOld ? at : last.phone.detail, isCharging: last.phone.isPluggedIn && !isOld)
                        if let watch = last.watch { row(watch, isOld && watch.note == nil ? at : watch.detail, isCharging: watch.isCharging && !isOld) }
                    } else if let (percent, date) = hub.phoneLevel {
                        row(Device(name: "iPhone", symbol: "iphone", isSound: false, main: percent), Calendar.current.isDateInToday(date) ? "At \(date.formatted(date: .omitted, time: .shortened))" : date.formatted(.dateTime.weekday().month().day().hour().minute()))
                    } else {
                        row(Device(name: "iPhone", symbol: "iphone", isSound: false), "Connect it with a cable once and tap Trust")
                    }
                    ForEach(Array(hub.devices.all.enumerated()), id: \.offset) { _, device in row(device, device.detail) }
                }
                .padding(.trailing, 8)
            }
        }
    }

    private func row(_ device: Device, _ detail: String, isCharging: Bool = false) -> some View {
        let color = color(device.percent, isCharging: isCharging)
        // The iPhone's own Settings may round its health differently.
        let more = [device.power?.health.map { "Health about \($0)%" }, device.power?.cycles.map { "\($0.formatted()) cycles" }].compactMap(\.self).joined(separator: ", ")
        return HStack(spacing: 10) {
            Image(systemName: device.symbol).font(.system(size: 15)).frame(width: 22)
            VStack(alignment: .leading, spacing: 1) {
                Text(device.name).font(.system(size: 12, weight: .medium))
                if !detail.isEmpty { Text(detail).font(.system(size: 10)).foregroundStyle(isCharging ? AnyShapeStyle(.green) : AnyShapeStyle(.secondary)) }
                if !more.isEmpty { Text(more).font(.system(size: 10)).foregroundStyle(.secondary) }
            }
            .lineLimit(1)
            Spacer(minLength: 4)
            VStack(alignment: .trailing, spacing: 3) {
                HStack(spacing: 3) {
                    if isCharging { Image(systemName: "bolt.fill").font(.system(size: 9)) }
                    Text(device.percent.map { "\($0)%" } ?? "–").font(.system(size: 13, weight: .semibold).monospacedDigit())
                }
                .foregroundStyle(color)
                if let percent = device.percent { bar(percent, color).frame(width: 44, height: 4) }
            }
        }
        .frame(minHeight: 32)
        .accessibilityElement(children: .combine)
    }
}
