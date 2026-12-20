// Prints the window ID and bounds of each open Podpravka window, for `screencapture -l <id>`.
// Run: swift winid.swift
import CoreGraphics
let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as! [[String: Any]]
for w in list where (w[kCGWindowOwnerName as String] as? String) == "Podpravka" && (w[kCGWindowLayer as String] as? Int) == 0 {
  print(w[kCGWindowNumber as String]!, w[kCGWindowBounds as String]!)
}
