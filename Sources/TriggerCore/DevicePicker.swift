import Foundation

public enum Transport: Equatable, Sendable {
    case builtIn, usb, wired, bluetooth, continuity, virtual, network, unknown

    public init(coreAudio code: UInt32) {
        switch code {
        case fourCC("bltn"): self = .builtIn
        case fourCC("usb "): self = .usb
        case fourCC("thun"), fourCC("1394"), fourCC("pci "), fourCC("hdmi"),
             fourCC("dprt"), fourCC("eavb"):
            self = .wired
        case fourCC("blue"), fourCC("blea"): self = .bluetooth
        case fourCC("ccwd"), fourCC("ccwl"): self = .continuity
        case fourCC("virt"), fourCC("grup"), fourCC("fgrp"): self = .virtual
        case fourCC("airp"), fourCC("rscr"), fourCC("rstr"): self = .network
        default: self = .unknown
        }
    }
}

public func fourCC(_ s: String) -> UInt32 {
    s.utf8.reduce(0) { ($0 << 8) | UInt32($1) }
}

public struct DeviceInfo: Equatable, Sendable {
    public let id: UInt32
    public let name: String
    public let transport: Transport
    public let inputChannels: Int

    public init(id: UInt32, name: String, transport: Transport, inputChannels: Int) {
        self.id = id
        self.name = name
        self.transport = transport
        self.inputChannels = inputChannels
    }
}

/// Picks the mic to listen on. Bluetooth is never used: holding a Bluetooth headset's mic
/// open drops its audio to call quality. iPhone (Continuity) and virtual devices are skipped too.
public enum DevicePicker {
    static let preference: [Transport] = [.builtIn, .usb, .wired]

    /// `builtInUsable` is false when the laptop lid is closed (the built-in mic is cut off).
    public static func pick(_ devices: [DeviceInfo], builtInUsable: Bool = true) -> DeviceInfo? {
        for transport in preference {
            if transport == .builtIn && !builtInUsable { continue }
            if let device = devices.first(where: { $0.transport == transport && $0.inputChannels > 0 }) {
                return device
            }
        }
        return nil
    }
}
