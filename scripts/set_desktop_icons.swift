// Draws custom icons and applies them to folders and aliases, on the Desktop by default.
// Data: icon-style/items.json (symbol, palette and shape per item) and presets.json (colors).
// Specification: icon-style/estilo.md
// Only icons change (NSWorkspace.setIcon). Nothing is moved, renamed or deleted, and the earlier
// custom icon of every item is saved first so that --restore can bring it back.
// Run with --help for the options.
import AppKit
import CryptoKit
import Foundation

let usage = """
Draws custom icons for folders and aliases and applies them.

Usage: set_desktop_icons.swift [folder] [options]

  folder              Folder that holds the items (default: ~/Desktop)

What to do (default: apply the icons)
  --preview <path>    Render without applying. A path ending in .png gets one sheet with every
                      icon; any other path is a folder that gets one PNG per icon
  --dry-run           Say what would change, without changing it
  --restore           Bring back the icons that the items of this folder had before
  --list              Print the names and kinds of the items in the folder, as JSON
  --help              Show this help

Options
  --items <file>      Items file to use (default: icon-style/items.json)
  --presets <file>    Extra palettes, added to icon-style/presets.json
  --only <name>       Only this item. Can be repeated
  --originals         Work on the original folders that the aliases point to, without the badge.
                      They can be anywhere on the disk. --originales does the same
  --fetch-glyphs      Download missing symbols from the official Phosphor repository
  --all               With --restore: every item changed so far, in any folder
  --force             With --preview: replace existing files. With --restore: also restore items
                      whose icon was changed again by something else

Saved icons and downloaded symbols are kept in
~/Library/Application Support/vhs-desktop-icons (or in $DESKTOP_ICONS_DATA).
"""

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data("Error: \(message)\n".utf8))
    exit(2)
}

// MARK: - Options

let fm = FileManager.default
let env = ProcessInfo.processInfo.environment
let home = env["HOME"].flatMap { $0.hasPrefix("/") ? $0 : nil } ?? NSHomeDirectory()

func absolute(_ path: String) -> String {
    let expanded = path == "~" ? home : path.hasPrefix("~/") ? home + path.dropFirst(1) : path
    return URL(fileURLWithPath: expanded).standardizedFileURL.path
}

struct Options {
    var folder: String?, items: String?, presets: String?, preview: String?
    var only: [String] = []
    var dryRun = false, restore = false, list = false, originals = false
    var fetch = false, all = false, force = false
}

func parseOptions() -> Options {
    var o = Options()
    var args = Array(CommandLine.arguments.dropFirst())
    if args.contains("--help") || args.contains("-h") { print(usage); exit(0) }
    func value(_ flag: String) -> String {
        guard let v = args.first, !v.isEmpty, !v.hasPrefix("--") else { fail("\(flag) needs a value. See --help.") }
        args.removeFirst()
        return v
    }
    while !args.isEmpty {
        let a = args.removeFirst()
        switch a {
        case "--items": o.items = absolute(value(a))
        case "--presets": o.presets = absolute(value(a))
        case "--preview": o.preview = absolute(value(a))
        case "--only": o.only.append(value(a))
        case "--dry-run": o.dryRun = true
        case "--restore": o.restore = true
        case "--list": o.list = true
        case "--originals", "--originales": o.originals = true
        case "--fetch-glyphs": o.fetch = true
        case "--all": o.all = true
        case "--force": o.force = true
        default:
            if a.hasPrefix("-") { fail("unknown option \(a). Nothing was changed. See --help.") }
            if a.isEmpty { fail("the folder is empty text. Nothing was changed.") }
            if o.folder != nil { fail("only one folder is allowed; put quotes around paths with spaces.") }
            o.folder = absolute(a)
        }
    }
    if [o.preview != nil, o.restore, o.list].filter({ $0 }).count > 1 {
        fail("use only one of --preview, --restore and --list.")
    }
    if o.all && (!o.restore || o.folder != nil || o.originals) {
        fail("--all only goes with --restore, without a folder or --originals.")
    }
    return o
}

let options = parseOptions()
guard #available(macOS 14.0, *) else { fail("macOS 14 or later is needed. Nothing was changed.") }

let kit = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().path
let dataDir = env["DESKTOP_ICONS_DATA"].flatMap { $0.isEmpty ? nil : absolute($0) }
    ?? home + "/Library/Application Support/vhs-desktop-icons"
let glyphDirs = [kit + "/assets/icons/phosphor-duotone/", dataDir + "/glyphs/"]
let desktop = options.folder ?? home + "/Desktop"

// MARK: - Input files

func matches(_ s: String, _ pattern: String) -> Bool {
    s.range(of: "\\A(?:\(pattern))\\z", options: .regularExpression) != nil
}

func readJSON(_ path: String) -> Any {
    guard let data = fm.contents(atPath: path) else { fail("cannot read \(path). Nothing was changed.") }
    do { return try JSONSerialization.jsonObject(with: data) } catch {
        let detail = (error as NSError).userInfo[NSDebugDescriptionErrorKey] as? String ?? error.localizedDescription
        fail("\(path) is not valid JSON. \(detail) Nothing was changed.")
    }
}

func readPresets(_ path: String) -> [String: [String: String]] {
    guard let raw = readJSON(path) as? [String: [String: String]] else {
        fail("\(path) must be an object of palettes, each with top, bottom, glow and bar.")
    }
    return raw.reduce(into: [:]) { result, entry in
        result[entry.key] = ["top", "bottom", "glow", "bar"].reduce(into: [:]) { colors, field in
            var color = entry.value[field] ?? ""
            if color.hasPrefix("#") { color.removeFirst() }
            guard matches(color, "[0-9A-Fa-f]{6}") else {
                fail("palette \"\(entry.key)\" in \(path) needs \"\(field)\" as six hex digits, like 0096C7.")
            }
            colors[field] = color
        }
    }
}

struct Item {
    let name: String, glyph: String, preset: String, shape: String
    let alias: Bool?     // nil: look at the item itself
}

// A name is one item directly inside the folder: anything that could lead elsewhere is rejected.
func isSafeName(_ name: String) -> Bool {
    !name.isEmpty && name != "." && name != ".." && !name.contains("/")
        && !name.unicodeScalars.contains { $0.value < 32 || $0.value == 127 }
}

func readItems(_ path: String, presets: [String: [String: String]]) -> [Item] {
    guard let raw = readJSON(path) as? [[String: Any]] else { fail("\(path) must be a list of items.") }
    var seen = Set<String>()
    return raw.enumerated().map { index, entry in
        func text(_ key: String) -> String {
            guard let v = entry[key] as? String, !v.isEmpty else {
                fail("item \(index + 1) in \(path) needs \"\(key)\" as text.")
            }
            return v
        }
        let name = text("name")
        guard isSafeName(name) else {
            fail("item \(index + 1) in \(path) has a name that is not allowed: \(name.debugDescription). "
                + "Use the name of one item in the folder, without \"/\". Nothing was changed.")
        }
        guard seen.insert(name).inserted else { fail("\"\(name)\" appears twice in \(path).") }
        let glyph = text("glyph"), preset = text("preset")
        guard matches(glyph, "[a-z0-9]+(?:-[a-z0-9]+)*") else {
            fail("symbol \(glyph.debugDescription) for \"\(name)\" is not a Phosphor name. "
                + "Use lowercase letters, digits and hyphens, like \"book-open\".")
        }
        guard presets[preset] != nil else {
            fail("unknown palette \"\(preset)\" for \"\(name)\". Available: \(presets.keys.sorted().joined(separator: ", ")).")
        }
        let shape = entry["shape"] as? String ?? "folder"
        guard ["folder", "squircle"].contains(shape) else {
            fail("unknown shape \"\(shape)\" for \"\(name)\". Use folder or squircle.")
        }
        var alias: Bool?
        switch entry["alias"] {
        case nil: break
        case let b as Bool: alias = b
        case let s as String where s == "true" || s == "false": alias = s == "true"
        default: fail("\"alias\" for \"\(name)\" must be \"true\" or \"false\".")
        }
        return Item(name: name, glyph: glyph, preset: preset, shape: shape, alias: alias)
    }
}

// MARK: - Symbols

func glyphPath(_ name: String) -> String? {
    glyphDirs.map { $0 + name + ".svg" }.first { fm.fileExists(atPath: $0) }
}

func createDirectory(_ path: String) {
    do { try fm.createDirectory(atPath: path, withIntermediateDirectories: true) } catch {
        fail("cannot create \(path). \(error.localizedDescription)")
    }
}

// Downloads one symbol from the official Phosphor repository into the user's data folder.
func fetchGlyph(_ name: String) {
    let url = URL(string: "https://raw.githubusercontent.com/phosphor-icons/core/main/assets/duotone/\(name)-duotone.svg")!
    final class Reply: @unchecked Sendable { var data: Data?; var status = 0; var error: Error? }
    let reply = Reply(), done = DispatchSemaphore(value: 0)
    URLSession.shared.dataTask(with: URLRequest(url: url, timeoutInterval: 20)) { data, response, error in
        reply.data = data; reply.error = error
        reply.status = (response as? HTTPURLResponse)?.statusCode ?? 0
        done.signal()
    }.resume()
    done.wait()
    if let error = reply.error { fail("cannot download the symbol \"\(name)\". \(error.localizedDescription)") }
    if reply.status == 404 { fail("Phosphor has no symbol called \"\(name)\". Search for one at https://phosphoricons.com") }
    guard reply.status == 200, let data = reply.data, data.count < 200_000,
          let svg = String(data: data, encoding: .utf8), svg.hasPrefix("<svg"),
          !["<script", "<!", "href", "<image", "<foreignObject"].contains(where: svg.contains),
          NSImage(data: data) != nil else {
        fail("the download for \"\(name)\" is not a usable symbol (HTTP \(reply.status)). It was not saved.")
    }
    createDirectory(glyphDirs[1])
    let file = glyphDirs[1] + name + ".svg"
    do { try data.write(to: URL(fileURLWithPath: file), options: .atomic) } catch {
        fail("cannot save \(file). \(error.localizedDescription)")
    }
    print("DOWNLOADED  \(name)  from \(url.absoluteString)")
}

// Every symbol is checked before the first icon changes.
func prepareGlyphs(_ items: [Item]) {
    let missing = Set(items.map(\.glyph)).filter { glyphPath($0) == nil }.sorted()
    if missing.isEmpty { return }
    guard options.fetch else {
        fail("missing symbols: \(missing.joined(separator: ", ")). Nothing was changed. "
            + "Add --fetch-glyphs to download them from the official Phosphor repository.")
    }
    for name in missing {
        if options.dryRun { print("WOULD DOWNLOAD  \(name)") } else { fetchGlyph(name) }
    }
}

// Loads a Phosphor SVG and paints it white (currentColor -> white).
func loadGlyph(_ name: String) -> NSImage? {
    guard let path = glyphPath(name), let svg = try? String(contentsOfFile: path, encoding: .utf8) else { return nil }
    return NSImage(data: Data(svg.replacingOccurrences(of: "currentColor", with: "#FFFFFF").utf8))
}

// MARK: - Drawing

let n: CGFloat = 4.2   // superellipse exponent: continuous corners, close to the macOS ones

func hex(_ h: String) -> NSColor {
    var v: UInt64 = 0
    Scanner(string: h).scanHexInt64(&v)
    return NSColor(red: CGFloat((v >> 16) & 0xFF) / 255,
                   green: CGFloat((v >> 8) & 0xFF) / 255,
                   blue: CGFloat(v & 0xFF) / 255, alpha: 1)
}

// Signed power, for the superellipse
func sp(_ v: CGFloat, _ e: CGFloat) -> CGFloat { (v < 0 ? -1 : 1) * pow(abs(v), e) }

// Adds a superellipse corner arc to the path (radius R, center cx,cy, angles t0 to t1)
func arc(_ p: NSBezierPath, _ cx: CGFloat, _ cy: CGFloat, _ R: CGFloat, _ t0: CGFloat, _ t1: CGFloat) {
    let steps = 32
    for i in 0...steps {
        let t = t0 + (t1 - t0) * CGFloat(i) / CGFloat(steps)
        let x = cx + R * sp(cos(t), 2 / n), y = cy + R * sp(sin(t), 2 / n)
        if i == 0 && p.elementCount == 0 { p.move(to: NSPoint(x: x, y: y)) } else { p.line(to: NSPoint(x: x, y: y)) }
    }
}

// Elliptical corner arc (horizontal radius rx, vertical ry) with the same superellipse curve
func arcE(_ p: NSBezierPath, _ cx: CGFloat, _ cy: CGFloat, _ rx: CGFloat, _ ry: CGFloat, _ t0: CGFloat, _ t1: CGFloat) {
    let steps = 32
    for i in 0...steps {
        let t = t0 + (t1 - t0) * CGFloat(i) / CGFloat(steps)
        p.line(to: NSPoint(x: cx + rx * sp(cos(t), 2 / n), y: cy + ry * sp(sin(t), 2 / n)))
    }
}

// Squircle outline of a rectangle, with 110 px corners
func squircle(_ r: NSRect) -> NSBezierPath {
    let p = NSBezierPath(); let R: CGFloat = 110
    arc(p, r.maxX - R, r.maxY - R, R, 0, .pi / 2)
    arc(p, r.minX + R, r.maxY - R, R, .pi / 2, .pi)
    arc(p, r.minX + R, r.minY + R, R, .pi, 3 * .pi / 2)
    arc(p, r.maxX - R, r.minY + R, R, 3 * .pi / 2, 2 * .pi)
    p.close()
    return p
}

// Folder: rounded body (90 px corners) with a 172 x 40 px tab at the top left
func folderShape() -> NSBezierPath {
    let minX: CGFloat = 28, maxX: CGFloat = 484, minY: CGFloat = 28, maxY: CGFloat = 368
    // Tab corners are elliptical (60 x 30); the concave join between tab and body is 40 x 10
    let R: CGFloat = 90, tabTop: CGFloat = 408, x0: CGFloat = minX, x1: CGFloat = 200
    let Rx: CGFloat = 60, Ry: CGFloat = 30, Fx: CGFloat = 40, Fy: CGFloat = 10
    let p = NSBezierPath()
    p.move(to: NSPoint(x: maxX - R, y: minY))
    arc(p, maxX - R, minY + R, R, 3 * .pi / 2, 2 * .pi)          // bottom right corner
    arc(p, maxX - R, maxY - R, R, 0, .pi / 2)                    // top right corner
    p.line(to: NSPoint(x: x1 + Fx, y: maxY))                     // top edge up to the tab
    arcE(p, x1 + Fx, maxY + Fy, Fx, Fy, 3 * .pi / 2, .pi)        // concave join
    p.line(to: NSPoint(x: x1, y: tabTop - Ry))                   // right side of the tab
    arcE(p, x1 - Rx, tabTop - Ry, Rx, Ry, 0, .pi / 2)            // tab, top right corner
    p.line(to: NSPoint(x: x0 + Rx, y: tabTop))
    arcE(p, x0 + Rx, tabTop - Ry, Rx, Ry, .pi / 2, .pi)          // tab, top left corner
    p.line(to: NSPoint(x: x0, y: minY + R))
    arc(p, minX + R, minY + R, R, .pi, 3 * .pi / 2)              // bottom left corner
    p.close()
    return p
}

@available(macOS 14.0, *)
func makeIcon(glyph: String, p: [String: String], shape: String, alias: Bool) -> NSImage? {
    let size = NSSize(width: 512, height: 512)
    let img = NSImage(size: size)
    img.lockFocus()
    defer { img.unlockFocus() }

    let top = hex(p["top"]!), bottom = hex(p["bottom"]!)
    let glow = hex(p["glow"]!), bar = hex(p["bar"]!)

    let isFolder = shape == "folder"
    let outline = isFolder ? folderShape() : squircle(NSRect(origin: .zero, size: size).insetBy(dx: 28, dy: 28))
    // Rim: a 6 px stroke clipped to the outline, so 3 px show inside
    let rim = NSBezierPath(cgPath: outline.cgPath.copy(strokingWithWidth: 6, lineCap: .round,
                                                       lineJoin: .round, miterLimit: 10))

    // Background: top color to bottom color
    NSGradient(starting: top, ending: bottom)?.draw(in: outline, angle: -90)

    // Glass effect: soft radial glow plus a translucent layer over the upper half
    NSGraphicsContext.saveGraphicsState()
    outline.addClip()
    NSGradient(starting: glow.withAlphaComponent(0.25), ending: glow.withAlphaComponent(0))?
        .draw(fromCenter: NSPoint(x: 150, y: 440), radius: 0,
              toCenter: NSPoint(x: 150, y: 440), radius: 380, options: [])
    NSGradient(starting: NSColor(white: 1, alpha: 0.18), ending: NSColor(white: 1, alpha: 0))?
        .draw(in: NSRect(x: 28, y: 230, width: 456, height: isFolder ? 240 : 254), angle: -90)   // squircle top: y 484
    NSGraphicsContext.restoreGraphicsState()

    // Rim reflection: bright at the top, slightly darker at the bottom
    NSGraphicsContext.saveGraphicsState()
    outline.addClip()
    rim.addClip()
    NSGradient(starting: NSColor(white: 1, alpha: 0.55), ending: NSColor(white: 1, alpha: 0.05))?
        .draw(in: NSRect(x: 0, y: 0, width: 512, height: 512), angle: -90)
    NSGradient(starting: NSColor(white: 0, alpha: 0), ending: NSColor(white: 0, alpha: 0.30))?
        .draw(in: NSRect(x: 0, y: 0, width: 512, height: 512), angle: -90)
    NSGraphicsContext.restoreGraphicsState()

    // Phosphor symbol in white with a soft shadow, centered on the body
    guard let g = loadGlyph(glyph) else { return nil }
    let glyphRect = isFolder ? NSRect(x: 141, y: 83, width: 230, height: 230)
                             : NSRect(x: 126, y: 140, width: 260, height: 260)
    NSGraphicsContext.saveGraphicsState()
    let shadow = NSShadow()
    shadow.shadowColor = NSColor(white: 0, alpha: 0.35)
    shadow.shadowOffset = NSSize(width: 0, height: -6)
    shadow.shadowBlurRadius = 14
    shadow.set()
    g.draw(in: glyphRect, from: .zero, operation: .sourceOver, fraction: 0.96)
    NSGraphicsContext.restoreGraphicsState()

    // Color bar at the bottom
    bar.setFill()
    let barY: CGFloat = isFolder ? 46 : 88
    NSBezierPath(roundedRect: NSRect(x: 216, y: barY, width: 80, height: 6), xRadius: 3, yRadius: 3).fill()

    // Alias badge in the lower left corner, where macOS puts its own
    if alias {
        // White circle, slightly outside the folder body
        let c = NSPoint(x: 56, y: 56)
        let badge = NSBezierPath(ovalIn: NSRect(x: c.x - 48, y: c.y - 48, width: 96, height: 96))
        NSGraphicsContext.saveGraphicsState()
        let badgeShadow = NSShadow()
        badgeShadow.shadowColor = NSColor(white: 0, alpha: 0.30)
        badgeShadow.shadowOffset = NSSize(width: 0, height: -4)
        badgeShadow.shadowBlurRadius = 12
        badgeShadow.set()
        NSColor.white.setFill()
        badge.fill()
        NSGraphicsContext.restoreGraphicsState()
        // Arrow pointing up and to the right
        let arrow = NSBezierPath()
        arrow.move(to: NSPoint(x: c.x - 22, y: c.y - 22))
        arrow.line(to: NSPoint(x: c.x + 20, y: c.y + 20))
        arrow.move(to: NSPoint(x: c.x + 20, y: c.y + 2))
        arrow.line(to: NSPoint(x: c.x + 20, y: c.y + 20))
        arrow.line(to: NSPoint(x: c.x + 2, y: c.y + 20))
        arrow.lineWidth = 9
        arrow.lineCapStyle = .round
        arrow.lineJoinStyle = .round
        NSColor(red: 0.12, green: 0.16, blue: 0.22, alpha: 1).setStroke()
        arrow.stroke()
    }
    return img
}

// MARK: - What the items are

enum Kind: String { case folder, alias, package, symlink, file }

func kind(of path: String) -> Kind? {
    let url = URL(fileURLWithPath: path)
    guard let v = try? url.resourceValues(forKeys: [.isSymbolicLinkKey, .isAliasFileKey, .isDirectoryKey, .isPackageKey])
    else { return nil }
    if v.isSymbolicLink == true { return .symlink }
    if v.isAliasFile == true { return .alias }
    if v.isPackage == true { return .package }
    return v.isDirectory == true ? .folder : .file
}

// Resolves an alias to the path of its original
func resolveAlias(_ aliasPath: String) -> String? {
    guard let url = try? URL(resolvingAliasFileAt: URL(fileURLWithPath: aliasPath),
                             options: [.withoutUI, .withoutMounting]) else { return nil }
    return url.path
}

func contents(of folder: String) -> [String] {
    var isDirectory: ObjCBool = false
    guard fm.fileExists(atPath: folder, isDirectory: &isDirectory), isDirectory.boolValue else {
        fail("there is no folder at \(folder). Nothing was changed.")
    }
    do { return try fm.contentsOfDirectory(atPath: folder) } catch {
        fail("cannot look inside \(folder). If macOS blocked it, allow your terminal in "
            + "System Settings > Privacy & Security > Files and Folders.")
    }
}

// MARK: - Saved icons

// A custom icon lives in the resource fork: of the file itself, or of an "Icon\r" file in a folder.
let forkName = "com.apple.ResourceFork"

func readAttribute(_ path: String, _ name: String) -> Data? {
    let size = getxattr(path, name, nil, 0, 0, XATTR_NOFOLLOW)
    guard size > 0 else { return nil }
    var data = Data(count: size)
    let read = data.withUnsafeMutableBytes { getxattr(path, name, $0.baseAddress, size, 0, XATTR_NOFOLLOW) }
    return read == size ? data : nil
}

func writeAttribute(_ path: String, _ name: String, _ data: Data) -> Bool {
    data.withUnsafeBytes { setxattr(path, name, $0.baseAddress, data.count, 0, XATTR_NOFOLLOW) } == 0
}

func hasCustomIcon(_ path: String) -> Bool {
    guard let info = readAttribute(path, "com.apple.FinderInfo"), info.count >= 10 else { return false }
    return info[8] & 0x04 != 0   // kHasCustomIcon
}

func iconFork(_ path: String) -> Data? {
    guard hasCustomIcon(path) else { return nil }
    return readAttribute(kind(of: path) == .folder ? path + "/Icon\r" : path, forkName)
}

func digest(_ data: Data?) -> String {
    data.map { SHA256.hash(data: $0).map { String(format: "%02x", $0) }.joined() } ?? ""
}

func inode(_ path: String) -> UInt64? {
    var s = stat()
    return lstat(path, &s) == 0 ? UInt64(s.st_ino) : nil
}

struct Saved: Codable {
    var path: String        // the item that was changed
    var folder: String      // the folder the run worked on
    var originals: Bool
    var inode: UInt64       // finds the item again after a rename
    var icon: String?       // file with the earlier icon; nil if it had the system one
    var applied: String     // digest of the icon this script applied
}

let savedDir = dataDir + "/backups"
let savedIndex = savedDir + "/index.json"

func loadSaved() -> [Saved] {
    guard fm.fileExists(atPath: savedIndex) else { return [] }
    guard let data = fm.contents(atPath: savedIndex), let list = try? JSONDecoder().decode([Saved].self, from: data) else {
        fail("the list of saved icons is damaged: \(savedIndex). Nothing was changed.")
    }
    return list
}

func store(_ list: [Saved]) {
    createDirectory(savedDir)
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    do { try encoder.encode(list).write(to: URL(fileURLWithPath: savedIndex), options: .atomic) } catch {
        fail("cannot save the list of earlier icons in \(savedDir). \(error.localizedDescription)")
    }
}

// Saves the earlier icon of an item, unless the saved one is still the right one. Returns its position.
func save(_ path: String, in list: inout [Saved]) -> Int? {
    guard let id = inode(path) else { return nil }
    let current = iconFork(path)
    if current == nil && hasCustomIcon(path) { return nil }
    let isOurs = { (s: Saved) in !s.applied.isEmpty && s.applied == digest(current) }
    let index = list.firstIndex { $0.inode == id } ?? list.firstIndex { $0.path == path && isOurs($0) }
    if let i = index, current == nil || list[i].applied.isEmpty || isOurs(list[i]) {
        list[i].path = path; list[i].inode = id; list[i].applied = ""
        store(list)
        return i
    }
    // New item, or the user set another icon since the last run: that one is now the earlier icon.
    var entry = Saved(path: path, folder: desktop, originals: options.originals, inode: id, icon: nil, applied: "")
    if let current {
        let file = UUID().uuidString + ".rsrc"
        createDirectory(savedDir)
        do { try current.write(to: URL(fileURLWithPath: savedDir + "/" + file), options: .atomic) } catch { return nil }
        entry.icon = file
    }
    var position = list.count
    var replaced: String?
    if let i = index { replaced = list[i].icon; list[i] = entry; position = i } else { list.append(entry) }
    store(list)
    if let replaced { try? fm.removeItem(atPath: savedDir + "/" + replaced) }
    return position
}

// Finds the icon inside a resource fork: "icns", its length, and the image itself.
func image(inFork fork: Data) -> NSImage? {
    let magic = Data("icns".utf8)
    var from = fork.startIndex
    while let r = fork.range(of: magic, in: from..<fork.endIndex) {
        from = r.upperBound
        guard r.upperBound + 4 <= fork.endIndex else { return nil }
        let length = fork[r.upperBound..<r.upperBound + 4].reduce(0) { $0 << 8 | Int($1) }
        if length > 8, r.lowerBound + length <= fork.endIndex,
           let image = NSImage(data: Data(fork[r.lowerBound..<r.lowerBound + length])) { return image }
    }
    return nil
}

// The item a saved icon belongs to: same path, or same folder after a rename.
func locate(_ s: Saved) -> String? {
    if inode(s.path) == s.inode { return s.path }
    let parent = (s.path as NSString).deletingLastPathComponent
    let names = (try? fm.contentsOfDirectory(atPath: parent)) ?? []
    if let name = names.first(where: { inode(parent + "/" + $0) == s.inode }) { return parent + "/" + name }
    // Same place but a new file, as after a sync: only if it still carries the icon applied here
    return !s.applied.isEmpty && digest(iconFork(s.path)) == s.applied ? s.path : nil
}

func putBack(_ s: Saved, at path: String) -> Bool {
    guard let file = s.icon else { return NSWorkspace.shared.setIcon(nil, forFile: path, options: []) }
    guard let fork = fm.contents(atPath: savedDir + "/" + file), let earlier = image(inFork: fork),
          NSWorkspace.shared.setIcon(earlier, forFile: path, options: []) else { return false }
    // macOS encodes the icon again; write the saved bytes so that it is exactly the earlier one
    let target = kind(of: path) == .folder ? path + "/Icon\r" : path
    _ = writeAttribute(target, forkName, fork)
    return hasCustomIcon(path)
}

// MARK: - Actions

func runList() -> Never {
    let list: [[String: Any]] = contents(of: desktop).filter { !$0.hasPrefix(".") && $0 != "Icon\r" }.sorted().compactMap {
        let path = desktop + "/" + $0
        guard let k = kind(of: path) else { return nil }
        return ["name": $0, "kind": k.rawValue, "customIcon": hasCustomIcon(path)]
    }
    let data = try! JSONSerialization.data(withJSONObject: list, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
    print(String(decoding: data, as: UTF8.self))
    exit(0)
}

func runRestore() -> Never {
    var saved = loadSaved()
    let chosen = saved.filter { s in
        (options.all || (s.folder == desktop && s.originals == options.originals))
            && (options.only.isEmpty || options.only.contains((s.path as NSString).lastPathComponent))
    }
    var restored = 0, missing = 0, problems = 0
    for s in chosen {
        guard let path = locate(s) else {
            print("NOT FOUND  \(s.path)  (its saved icon is kept)"); missing += 1; continue
        }
        if !options.force, !s.applied.isEmpty, hasCustomIcon(path), digest(iconFork(path)) != s.applied {
            print("CHANGED SINCE  \(path)  (left as it is; add --force to restore it anyway)"); problems += 1; continue
        }
        let what = s.icon == nil ? "system icon" : "earlier custom icon"
        if options.dryRun { print("WOULD RESTORE  \(path)  (\(what))"); restored += 1; continue }
        guard putBack(s, at: path) else {
            print("FAILED  \(path)  (its saved icon is kept)"); problems += 1; continue
        }
        saved.removeAll { $0.path == s.path && $0.inode == s.inode }
        store(saved)
        if let file = s.icon { try? fm.removeItem(atPath: savedDir + "/" + file) }
        print("RESTORED  \(path)  (\(what))"); restored += 1
    }
    print(chosen.isEmpty ? "Nothing to restore here."
        : "\(options.dryRun ? "Icons to restore" : "Icons restored"): \(restored) of \(chosen.count)")
    let others = saved.filter { s in !chosen.contains { $0.path == s.path } }.count
    if others > 0 { print("Saved icons for \(others) more item(s) are kept. See them with --restore --all --dry-run.") }
    exit(problems > 0 ? 1 : 0)
}

func png(_ image: NSImage) -> Data? {
    let size = image.size
    guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width), pixelsHigh: Int(size.height),
                                     bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                     colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return nil }
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    NSGraphicsContext.current?.imageInterpolation = .high
    image.draw(in: NSRect(origin: .zero, size: size))
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])
}

func writePreview(_ image: NSImage, to path: String) {
    if fm.fileExists(atPath: path) && !options.force {
        fail("\(path) already exists. Choose another name, or add --force to replace it.")
    }
    guard let data = png(image) else { fail("cannot render \(path).") }
    do { try data.write(to: URL(fileURLWithPath: path), options: .atomic) } catch {
        fail("cannot write \(path). \(error.localizedDescription)")
    }
    print("PREVIEW  \(path)")
}

func sheet(_ icons: [(Item, NSImage)]) -> NSImage {
    let columns = min(4, icons.count), rows = (icons.count + columns - 1) / columns
    let cell = NSSize(width: 260, height: 270), margin: CGFloat = 30
    let size = NSSize(width: CGFloat(columns) * cell.width + 2 * margin, height: CGFloat(rows) * cell.height + 2 * margin)
    let center = NSMutableParagraphStyle()
    center.alignment = .center
    center.lineBreakMode = .byTruncatingMiddle
    func label(_ text: String, _ font: NSFont, _ gray: CGFloat, _ rect: NSRect) {
        (text as NSString).draw(in: rect, withAttributes: [
            .font: font, .foregroundColor: NSColor(white: gray, alpha: 1), .paragraphStyle: center])
    }
    let result = NSImage(size: size)
    result.lockFocus()
    defer { result.unlockFocus() }
    NSColor(white: 0.93, alpha: 1).setFill()
    NSRect(origin: .zero, size: size).fill()
    for (i, entry) in icons.enumerated() {
        let x = margin + CGFloat(i % columns) * cell.width
        let y = size.height - margin - CGFloat(i / columns + 1) * cell.height
        entry.1.draw(in: NSRect(x: x + 40, y: y + 74, width: 180, height: 180))
        label(entry.0.name, .systemFont(ofSize: 18, weight: .semibold), 0.1, NSRect(x: x + 8, y: y + 42, width: 244, height: 25))
        label("\(entry.0.glyph) · \(entry.0.preset)", .systemFont(ofSize: 13), 0.32, NSRect(x: x + 8, y: y + 20, width: 244, height: 19))
    }
    return result
}

if options.list { runList() }
if options.restore { runRestore() }

let presets = readPresets(kit + "/icon-style/presets.json")
    .merging(options.presets.map(readPresets) ?? [:]) { _, custom in custom }
let itemsFile = options.items ?? kit + "/icon-style/items.json"
var items = readItems(itemsFile, presets: presets)
for name in options.only where !items.contains(where: { $0.name == name }) {
    fail("\"\(name)\" is not in \(itemsFile). Nothing was changed.")
}
if !options.only.isEmpty { items = items.filter { options.only.contains($0.name) } }
if items.isEmpty { fail("there are no items in \(itemsFile).") }

func badge(_ item: Item) -> Bool {
    !options.originals && (item.alias ?? (kind(of: desktop + "/" + item.name) == .alias))
}

func draw(_ item: Item) -> NSImage {
    guard #available(macOS 14.0, *) else { fail("macOS 14 or later is needed.") }
    guard let icon = makeIcon(glyph: item.glyph, p: presets[item.preset]!, shape: item.shape, alias: badge(item)) else {
        fail("cannot draw the symbol \"\(item.glyph)\" for \"\(item.name)\". Its SVG may be damaged.")
    }
    return icon
}

if let preview = options.preview {
    if options.dryRun { fail("--preview never changes icons, so --dry-run is not needed.") }
    prepareGlyphs(items)
    let icons = items.map { ($0, draw($0)) }
    if preview.lowercased().hasSuffix(".png") {
        createDirectory((preview as NSString).deletingLastPathComponent)
        writePreview(sheet(icons), to: preview)
    } else {
        createDirectory(preview)
        for (item, icon) in icons { writePreview(icon, to: preview + "/" + item.name + ".png") }
    }
    print("No icon was changed.")
    exit(0)
}

// Decide what each item is before changing anything.
_ = contents(of: desktop)
var skipped = 0
func skip(_ item: Item, _ reason: String) { print("SKIPPED  \(item.name)  (\(reason))"); skipped += 1 }

var targets: [(item: Item, path: String)] = []
for item in items {
    var path = desktop + "/" + item.name
    guard var what = kind(of: path) else { skip(item, "not found in \(desktop)"); continue }
    if options.originals {
        if item.alias == false { continue }
        guard what == .alias else {
            if item.alias == true { skip(item, "not an alias") }
            continue
        }
        guard let target = resolveAlias(path), let targetKind = kind(of: target) else {
            skip(item, "its original cannot be found"); continue
        }
        guard targetKind == .folder else { skip(item, "its original is not a folder: \(target)"); continue }
        path = target; what = targetKind
    }
    if what == .symlink { skip(item, "symbolic link; its icon would change something outside this folder"); continue }
    if what == .package { skip(item, "apps and packages are left alone"); continue }
    targets.append((item, path))
}
if options.originals && !targets.isEmpty {
    print("Original folders that \(options.dryRun ? "would change" : "will change"):")
    for t in targets { print("  \(t.item.name)  ->  \(t.path)") }
}
prepareGlyphs(targets.map(\.item))

var saved = options.dryRun ? [] : loadSaved()
var ok = 0
for (item, path) in targets {
    let summary = "\(item.name)  <-  \(item.glyph) (\(item.preset), \(item.shape))"
    if options.dryRun {
        print("WOULD APPLY  \(summary)\(hasCustomIcon(path) ? "  replaces a custom icon, which is saved first" : "")")
        ok += 1; continue
    }
    let icon = draw(item)
    guard let index = save(path, in: &saved) else {
        print("FAILED  \(item.name)  (its current icon could not be saved, so it was not changed)"); continue
    }
    guard NSWorkspace.shared.setIcon(icon, forFile: path, options: []) else {
        print("FAILED  \(item.name)  (macOS did not set the icon; check that you can write to it)"); continue
    }
    saved[index].applied = digest(iconFork(path))
    store(saved)
    print("OK  \(summary)"); ok += 1
}
print("\(options.dryRun ? "Icons to apply" : "Icons applied"): \(ok) of \(targets.count + skipped)")
if ok > 0 && !options.dryRun { print("To undo, run it again with the same folder and --restore\(options.originals ? " --originals" : "").") }
exit(ok == targets.count && skipped == 0 ? 0 : 1)
