// Builds Resources/AppIcon.icns from the master artwork Resources/AppIcon-1024.png
// (1024×1024 PNG, transparent background, 824×824 icon body centred on the canvas).
// To change the icon: replace Resources/AppIcon-1024.png, then run this script and scripts/build-app.sh.
// Usage: swift scripts/make-icon.swift   (run from the repo root)
import Foundation

let fm = FileManager.default
let master = "Resources/AppIcon-1024.png"
guard fm.fileExists(atPath: master) else { fatalError("\(master) not found — run from the repo root") }

let iconset = URL(fileURLWithPath: fm.temporaryDirectory.path).appendingPathComponent("AppIcon.iconset")
try? fm.removeItem(at: iconset)
try fm.createDirectory(at: iconset, withIntermediateDirectories: true)

@discardableResult
func run(_ tool: String, _ args: [String]) throws -> Int32 {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: tool)
    p.arguments = args
    p.standardOutput = FileHandle.nullDevice
    try p.run(); p.waitUntilExit()
    return p.terminationStatus
}

for base in [16, 32, 128, 256, 512] {
    for (scale, suffix) in [(1, ""), (2, "@2x")] {
        let px = base * scale
        let out = iconset.appendingPathComponent("icon_\(base)x\(base)\(suffix).png").path
        try run("/usr/bin/sips", ["-z", "\(px)", "\(px)", master, "--out", out])
    }
}

let status = try run("/usr/bin/iconutil", ["-c", "icns", iconset.path, "-o", "Resources/AppIcon.icns"])
print(status == 0 ? "Resources/AppIcon.icns written" : "iconutil failed")
