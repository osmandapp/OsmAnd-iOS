//
//  Catalog.swift
//  OsmAnd Maps
//
//  Created by Codex on 20.05.2026.
//  Copyright (c) 2026 OsmAnd. All rights reserved.
//

import Foundation

final class Catalog: NSObject {
    let wid: String
    let name: String
    let catalogId: String
    let catalogDescription: String?

    override var hash: Int {
        var hasher = Hasher()
        hasher.combine(wid)
        hasher.combine(name)
        hasher.combine(catalogId)
        return hasher.finalize()
    }

    init(wid: String, name: String, catalogId: String, catalogDescription: String? = nil) {
        self.wid = wid
        self.name = name
        self.catalogId = catalogId
        self.catalogDescription = catalogDescription
        super.init()
    }

    override func isEqual(_ object: Any?) -> Bool {
        guard let other = object as? Catalog else {
            return false
        }
        return wid == other.wid && name == other.name && catalogId == other.catalogId
    }
}
