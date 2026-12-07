// TEMPORARY PROBE for issue #265 (see open-front-probe.sh). Not for main.
// probe-order: prints one line, "order " and the owners of the on-screen windows at layer 0, front to back, joined with
// " > ", each with its bounds as [x,y wxh]. Windows smaller than 100 by 100 points are left out. It reads owner names
// and bounds only, never a window's title. "order none" when there is no such window, "order unreadable" when the list
// cannot be read. Always exits 0.
//
// Apple, CGWindowListOption.optionOnScreenOnly: "List all windows that are currently onscreen. Windows are returned
// in order from front to back."
import CoreGraphics
import Foundation

guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
        as? [[String: Any]] else {
    print("order unreadable")
    exit(0)
}

var parts: [String] = []
for info in list {
    guard (info[kCGWindowLayer as String] as? Int) == 0,
          let boundsInfo = info[kCGWindowBounds as String] as? NSDictionary,
          let bounds = CGRect(dictionaryRepresentation: boundsInfo as CFDictionary),
          bounds.width >= 100, bounds.height >= 100 else { continue }
    let owner = info[kCGWindowOwnerName as String] as? String ?? "?"
    parts.append("\(owner) [\(Int(bounds.origin.x)),\(Int(bounds.origin.y)) \(Int(bounds.width))x\(Int(bounds.height))]")
}
print(parts.isEmpty ? "order none" : "order " + parts.joined(separator: " > "))
exit(0)
