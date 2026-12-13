// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0. If a copy of
// the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Stands in for StikJIT's Sources/ProcessInfo+TXM.swift (https://github.com/StikDebug/StikJIT), which
// reads the IORegistry through IOKit headers the iOS SDK does not have. In Crystall's JIT helper the
// answer comes from Crystall itself, which already knows whether the device has TXM.

import Foundation

/// Set by the helper from Crystall's request before StikJIT runs. nil: not known.
var crystallTXMPresent: Bool?

enum TXMPresence {
    case present
    case absent
    case unknown

    init(isPresent: Bool?) {
        guard let isPresent else {
            self = .unknown
            return
        }
        self = isPresent ? .present : .absent
    }

    var isPresent: Bool? {
        switch self {
        case .present: return true
        case .absent: return false
        case .unknown: return nil
        }
    }
}

extension ProcessInfo {
    var txmPresence: TXMPresence {
        TXMPresence(isPresent: crystallTXMPresent)
    }
}
