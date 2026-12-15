//
//  NetworkMonitor.swift
//  OsmAnd Maps
//
//  Copyright © 2026 OsmAnd. All rights reserved.
//

import Foundation
import Network

@objc enum NetworkReachabilityStatus: Int {
    case unknown = -1
    case notReachable = 0
    case reachableViaWWAN = 1
    case reachableViaWiFi = 2
}

// Network path monitor shared by the whole app (Network.framework, NWPathMonitor).
// Like the reachability it replaces, it tells whether a network path exists, not whether
// the Internet or a given server is reachable: requests still have to handle their own errors.
@objcMembers
final class NetworkMonitor: NSObject {

    static let shared = NetworkMonitor()

    private let monitor = NWPathMonitor()
    private let queue = DispatchQueue(label: "net.osmand.networkMonitor", qos: .utility)
    private let lock = NSLock()
    private var currentStatus: NetworkReachabilityStatus = .unknown
    // Main queue only.
    private var changeHandler: ((NetworkReachabilityStatus) -> Void)?
    private var deliveredStatus: NetworkReachabilityStatus = .unknown

    private override init() {
        super.init()
        monitor.pathUpdateHandler = { [weak self] path in
            self?.update(with: path)
        }
        monitor.start(queue: queue)
    }

    var status: NetworkReachabilityStatus {
        lock.lock()
        defer { lock.unlock() }
        return currentStatus
    }

    var isReachable: Bool {
        isReachableViaWWAN || isReachableViaWiFi
    }

    var isReachableViaWWAN: Bool {
        status == .reachableViaWWAN
    }

    var isReachableViaWiFi: Bool {
        status == .reachableViaWiFi
    }

    // The handler is called on the main queue: once with the current status as soon as it is known,
    // then on every status change.
    func setStatusChangeHandler(_ handler: ((NetworkReachabilityStatus) -> Void)?) {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.changeHandler = handler
            let current = self.status
            guard current != .unknown else { return }
            self.deliveredStatus = current
            handler?(current)
        }
    }

    private func update(with path: NWPath) {
        let newStatus = Self.status(of: path)
        lock.lock()
        let changed = newStatus != currentStatus
        currentStatus = newStatus
        lock.unlock()
        guard changed else { return }
        DispatchQueue.main.async { [weak self] in
            self?.deliver(newStatus)
        }
    }

    // Main queue only.
    private func deliver(_ status: NetworkReachabilityStatus) {
        guard status != deliveredStatus else { return }
        deliveredStatus = status
        changeHandler?(status)
    }

    private static func status(of path: NWPath) -> NetworkReachabilityStatus {
        guard path.status == .satisfied else { return .notReachable }
        // Cellular, and Wi-Fi or USB tethered to a phone's Personal Hotspot (an expensive path), count as WWAN,
        // so "Wi-Fi only" downloads do not use mobile data. Any other interface counts as Wi-Fi.
        return path.isExpensive || path.usesInterfaceType(.cellular) ? .reachableViaWWAN : .reachableViaWiFi
    }
}
