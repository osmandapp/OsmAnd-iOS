//
//  AverageSpeedComputerService.swift
//  OsmAnd Maps
//
//  Created by Dmitry Svetlichny on 05.02.2025.
//  Copyright © 2025 OsmAnd. All rights reserved.
//

import UIKit

@objcMembers
final class AverageSpeedComputerService: NSObject {
    static let shared = AverageSpeedComputerService()
    
    private let computersLock = NSLock()
    private var computers: [String: OAAverageSpeedComputer] = [:]
    
    func getComputer(for id: String) -> OAAverageSpeedComputer? {
        computersLock.withLock {
            computers[id]
        }
    }
    
    func addComputer(for id: String) {
        computersLock.withLock {
            if !id.isEmpty && computers[id] == nil {
                computers[id] = OAAverageSpeedComputer()
            }
        }
    }
    
    func removeComputer(for id: String) {
        _ = computersLock.withLock {
            computers.removeValue(forKey: id)
        }
    }
    
    func updateLocation(_ location: CLLocation) {
        let snapshot = computersLock.withLock { Array(computers.values) }
        for computer in snapshot {
            computer.update(location)
        }
    }
    
    func resetComputer(for id: String) {
        getComputer(for: id)?.reset()
    }
}
