// EdgeDock — your side Dock, on every screen.
//
// macOS only shows a left/right Dock on the outermost display. EdgeDock adds a copy of
// that Dock to every other display. By default it copies the Dock of whichever Mac it
// runs on exactly: the same items (pinned apps, open apps, recent apps, folders and
// stacks, spacers, Trash), the same size, magnification, auto-hide timing, running
// indicators and launch animation, and it follows any change you make to the real Dock.

import AppKit
import SwiftUI
import ServiceManagement
import UniformTypeIdentifiers
import ScreenCaptureKit
import CoreImage
import os

// MARK: - The real Dock's preferences

/// Reads com.apple.dock fresh from disk, so changes made in System Settings show up.
enum DockPrefs {
    static let domain = "com.apple.dock" as CFString

    static func sync() { CFPreferencesAppSynchronize(domain) }
    static func value(_ key: String) -> Any? { CFPreferencesCopyAppValue(key as CFString, domain) }
    static func bool(_ key: String, _ fallback: Bool) -> Bool { (value(key) as? NSNumber)?.boolValue ?? fallback }
    static func double(_ key: String) -> Double? { (value(key) as? NSNumber)?.doubleValue }

    static var orientation: String { value("orientation") as? String ?? "bottom" }
    static var tileSize: CGFloat { CGFloat(double("tilesize") ?? 48) }
    static var trashFull: Bool { bool("trash-full", false) }

    /// Everything that changes what the dock looks like; compared to notice edits to the real Dock.
    static var signature: String {
        ["orientation", "tilesize", "magnification", "largesize", "autohide", "autohide-delay",
         "autohide-time-modifier", "show-process-indicators", "show-recents", "static-only", "launchanim",
         "persistent-apps", "persistent-others", "recent-apps", "trash-full"]
            .map { "\($0)=\(String(describing: value($0)))" }.joined(separator: "|")
    }
}

// MARK: - Settings

enum Edge: String { case left, right, bottom; var title: String { rawValue.capitalized } }

/// The look of the dock, modelled on the side Dock of each macOS era.
enum DockStyle: String, CaseIterable, Identifiable {
    case system, tahoe, bigSur, yosemite, leopard, tiger
    var id: String { rawValue }

    var title: String {
        switch self {
        case .system: return "Match this Mac (macOS \(ProcessInfo.processInfo.operatingSystemVersion.majorVersion))"
        case .tahoe: return "macOS Tahoe 26 — Liquid Glass"
        case .bigSur: return "macOS Big Sur to Sequoia (11–15)"
        case .yosemite: return "OS X Yosemite to Catalina (10.10–10.15)"
        case .leopard: return "Mac OS X Leopard to Mavericks (10.5–10.9)"
        case .tiger: return "Mac OS X Tiger and earlier (10.0–10.4)"
        }
    }

    var blurb: String {
        switch resolved {
        case .tahoe: return "Very round glass with a bright rim and a soft sheen."
        case .bigSur: return "Frosted panel with rounded corners and a hairline border."
        case .yosemite: return "Flat frosted panel with small corners."
        case .leopard: return "Smoky dark glass with glowing running lights."
        default: return "Milky white pinstriped glass with black running triangles."
        }
    }

    var resolved: DockStyle {
        guard self == .system else { return self }
        let v = ProcessInfo.processInfo.operatingSystemVersion
        if v.majorVersion >= 26 { return .tahoe }
        if v.majorVersion >= 11 { return .bigSur }
        if v.minorVersion >= 10 { return .yosemite }
        if v.minorVersion >= 5 { return .leopard }
        return .tiger
    }
}

/// EdgeDock's own settings. Only used when "Copy my Dock exactly" is off.
enum Settings {
    static let d = UserDefaults.standard
    /// The settings are read on every pointer move, and each UserDefaults lookup goes through the
    /// preferences system. Keep a snapshot in memory instead, dropped whenever a setting changes
    /// (EdgeDock's own writes, the Settings window) and re-read on the next access.
    private static var cache: [String: Any]?
    private static var watching: NSObjectProtocol?
    private static func value(_ key: String) -> Any? {
        if cache == nil {
            cache = d.dictionaryRepresentation()
            if watching == nil {
                watching = NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification,
                                                                  object: nil, queue: nil) { _ in Settings.cache = nil }
            }
        }
        return cache?[key]
    }
    static var mirror: Bool { value("mirrorDock") as? Bool ?? true }
    static var style: DockStyle { (DockStyle(rawValue: (value("dockStyle") as? String) ?? "") ?? .system).resolved }
    static var autoHide: Bool { value("autoHide") as? Bool ?? true }
    static var matchDock: Bool { value("matchDock") as? Bool ?? true }
    static var customSize: CGFloat { CGFloat(value("iconSize") as? Double ?? 48) }
    static var revealDelay: Double { value("revealDelay") as? Double ?? 0.25 }
    static var magnify: Bool { value("hoverZoom") as? Bool ?? false }
    /// How long the pointer must rest on an edge shared with another screen before the dock appears.
    static var sharedDelay: Double { value("sharedDelay") as? Double ?? 0.3 }
    /// How far (in points) the pointer must keep pushing against an outer edge before the dock appears. 0 = just touch it.
    static var pushToReveal: Double { value("pushToReveal") as? Double ?? 0 }
    /// When the dock stays visible, move windows out from under it, as macOS does for its own Dock.
    static var keepWindowsClear: Bool { value("keepWindowsClear") as? Bool ?? true }
    /// On an edge shared with another screen, stop the pointer at the edge for a moment so the dock can be revealed.
    /// "dock" follows the Dock's own speed (or EdgeDock's default); otherwise a fixed length in seconds.
    static var animation: String { (value("animation") as? String) ?? "dock" }
    /// Show the dock the moment the pointer reaches its edge: no waiting, no animation, no pause at shared edges.
    static var openInstantly: Bool { value("openInstantly") as? Bool ?? false }
    /// The EdgeDock icon in the menu bar. When hidden, open EdgeDock again (Finder, Spotlight, Alfred) for Settings.
    static var showMenuBarIcon: Bool { value("showMenuBarIcon") as? Bool ?? true }
    /// How far from the screen edge (in points) the pointer opens the dock. Capped at the dock's thickness.
    static var activationDistance: Double { value("activationDistance") as? Double ?? 2 }
    /// Drag the divider line to make the dock bigger or smaller, with the ⟷ pointer over it.
    static var resizeByDragging: Bool { value("resizeByDragging") as? Bool ?? true }
    static var catchPointer: Bool { value("catchPointer") as? Bool ?? true }
    /// Pictures of minimized windows, like the real Dock's. Off unless the user turns it on: it needs
    /// Screen Recording and briefly captures the front window right before a likely minimize.
    static var windowPictures: Bool { value("windowPictures") as? Bool ?? false }
}

/// Everything that decides how a dock is drawn and behaves, resolved once per rebuild.
struct DockConfig: Equatable {
    var edge: Edge
    var style: DockStyle
    var iconSize: CGFloat
    var magnify: Bool
    var largeSize: CGFloat
    var autoHide: Bool
    var revealDelay: Double
    var animDuration: Double
    var showIndicators: Bool
    var showRecents: Bool
    var staticOnly: Bool
    var launchAnim: Bool

    static func current() -> DockConfig {
        var c = resolve()
        if Settings.openInstantly { c.animDuration = 0; return c }
        switch Settings.animation {
        case "instant": c.animDuration = 0
        case "fast": c.animDuration = 0.12
        case "normal": c.animDuration = 0.25
        default: break
        }
        return c
    }

    private static func resolve() -> DockConfig {
        DockPrefs.sync()
        let tile = DockPrefs.tileSize
        let shared = (showIndicators: DockPrefs.bool("show-process-indicators", true),
                      showRecents: DockPrefs.bool("show-recents", true),
                      staticOnly: DockPrefs.bool("static-only", false),
                      launchAnim: DockPrefs.bool("launchanim", true))
        if Settings.mirror {
            let large = CGFloat(DockPrefs.double("largesize") ?? 128)
            return DockConfig(
                edge: Edge(rawValue: DockPrefs.orientation) ?? .left,
                style: DockStyle.system.resolved,
                iconSize: tile,
                magnify: DockPrefs.bool("magnification", false) && large > tile + 1,
                largeSize: large,
                autoHide: DockPrefs.bool("autohide", false),
                revealDelay: DockPrefs.double("autohide-delay") ?? 0.25,
                animDuration: 0.25 * (DockPrefs.double("autohide-time-modifier") ?? 1),
                showIndicators: shared.showIndicators, showRecents: shared.showRecents,
                staticOnly: shared.staticOnly, launchAnim: shared.launchAnim)
        }
        let size = Settings.matchDock ? tile : Settings.customSize
        return DockConfig(
            edge: Edge(rawValue: DockPrefs.orientation) ?? .left, style: Settings.style, iconSize: size,
            magnify: Settings.magnify, largeSize: size * 1.7,
            autoHide: Settings.autoHide, revealDelay: Settings.revealDelay, animDuration: 0.22,
            showIndicators: shared.showIndicators, showRecents: shared.showRecents,
            staticOnly: shared.staticOnly, launchAnim: shared.launchAnim)
    }
}

// MARK: - What only the Dock knows: badges and minimized windows

/// Reads (never changes) the real Dock through Accessibility, the only place macOS exposes
/// app badges and minimized windows. Without Accessibility access EdgeDock simply shows neither.
enum DockAX {
    static var trusted: Bool { AXIsProcessTrusted() }
    static func requestAccess() {
        _ = AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary)
    }

    struct Minimized { var title: String; var pid: pid_t; var window: AXUIElement }
    struct Info { var badges: [String: String] = [:]; var minimized: [Minimized] = [] }

    private static func attr(_ e: AXUIElement, _ name: String) -> AnyObject? {
        var v: AnyObject?
        return AXUIElementCopyAttributeValue(e, name as CFString, &v) == .success ? v : nil
    }

    private static var lastMinimized: (titles: [String], found: [Minimized]) = ([], [])
    static func read() -> Info {
        var info = Info()
        guard trusted, let dock = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first else { return info }
        let root = AXUIElementCreateApplication(dock.processIdentifier)
        guard let kids = attr(root, kAXChildrenAttribute) as? [AXUIElement],
              let list = kids.first(where: { attr($0, kAXRoleAttribute) as? String == "AXList" }),
              let tiles = attr(list, kAXChildrenAttribute) as? [AXUIElement] else { return info }
        var minimizedTitles: [String] = []
        for t in tiles {
            let sub = attr(t, kAXSubroleAttribute) as? String ?? ""
            if sub == "AXApplicationDockItem", let url = attr(t, "AXURL") as? URL,
               let label = attr(t, "AXStatusLabel") as? String, !label.isEmpty {
                info.badges[url.standardizedFileURL.path] = label
            } else if sub == "AXMinimizedWindowDockItem" {
                minimizedTitles.append(attr(t, kAXTitleAttribute) as? String ?? "")
            }
        }
        guard !minimizedTitles.isEmpty else { lastMinimized = ([], []); return info }
        // Asking every app for its windows is the costly part, so only do it when the Dock's list changes.
        if minimizedTitles == lastMinimized.titles { info.minimized = lastMinimized.found; return info }
        defer { lastMinimized = (minimizedTitles, info.minimized) }
        // Find each minimized window in its app, so EdgeDock knows its icon and can restore it.
        var found: [Minimized] = []
        for app in NSWorkspace.shared.runningApplications where app.activationPolicy == .regular {
            let ax = AXUIElementCreateApplication(app.processIdentifier)
            for w in attr(ax, kAXWindowsAttribute) as? [AXUIElement] ?? [] where (attr(w, kAXMinimizedAttribute) as? Bool) == true {
                found.append(Minimized(title: attr(w, kAXTitleAttribute) as? String ?? "", pid: app.processIdentifier, window: w))
            }
        }
        // Keep the Dock's order.
        for title in minimizedTitles {
            if let i = found.firstIndex(where: { $0.title == title }) { info.minimized.append(found.remove(at: i)) }
        }
        return info
    }

    struct AppWindow { var title: String; var element: AXUIElement; var minimized: Bool; var main: Bool }
    static func windows(of pid: pid_t) -> [AppWindow] {
        guard trusted else { return [] }
        let ax = AXUIElementCreateApplication(pid)
        return (attr(ax, kAXWindowsAttribute) as? [AXUIElement] ?? []).compactMap { w in
            guard (attr(w, kAXSubroleAttribute) as? String) == "AXStandardWindow" else { return nil }
            let t = attr(w, kAXTitleAttribute) as? String ?? ""
            return AppWindow(title: t.isEmpty ? "Untitled" : t, element: w,
                             minimized: (attr(w, kAXMinimizedAttribute) as? Bool) == true,
                             main: (attr(w, kAXMainAttribute) as? Bool) == true)
        }
    }

    /// Changes when a badge appears/disappears or a window is minimized/restored.
    static func signature(_ i: Info) -> String {
        i.badges.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }.joined(separator: ",") + "|" +
            i.minimized.map { "\($0.pid):\($0.title)" }.joined(separator: ",")
    }
}

// MARK: - Changing the real Dock (only when you choose a Dock action)

/// The Dock's own menu commands. Dock settings go through System Events' "dock preferences",
/// the supported scripting interface, so they apply live. Adding, removing and folder options are
/// stored in the Dock's preferences, after which the Dock reloads (like `dockutil` does).
enum DockControl {
    @discardableResult
    static func script(_ src: String) -> NSAppleEventDescriptor? {
        var err: NSDictionary?
        return NSAppleScript(source: src)?.executeAndReturnError(&err)
    }
    static func dockPrefs(_ body: String) { script("tell application \"System Events\" to tell dock preferences to \(body)") }

    // The Dock's own setters (CoreDock, in ApplicationServices). System Settings uses them too;
    // they apply instantly and need no extra permission. Falls back to System Events if missing.
    private static func sym(_ name: String) -> UnsafeMutableRawPointer? { dlsym(UnsafeMutableRawPointer(bitPattern: -2), name) }
    static func setSize(_ tile: CGFloat) {
        let v = Float((min(max(tile, 16), 128) - 16) / 112)
        if let f = sym("CoreDockSetTileSize") {
            unsafeBitCast(f, to: (@convention(c) (Float) -> Void).self)(v)
        } else { dockPrefs("set dock size to \(v)") }
    }
    static func setAutohide(_ on: Bool) {
        if let f = sym("CoreDockSetAutoHideEnabled") {
            unsafeBitCast(f, to: (@convention(c) (DarwinBoolean) -> Void).self)(DarwinBoolean(on))
        } else { dockPrefs("set autohide to \(on)") }
    }
    static func setMagnification(_ on: Bool) { dockPrefs("set magnification to \(on)") }
    // Only the values System Events knows; nothing else ever reaches the script.
    static func setEdge(_ e: String) { if ["left", "bottom", "right"].contains(e) { dockPrefs("set screen edge to \(e)") } }
    static func setMinimize(_ e: String) { if ["genie", "scale"].contains(e) { dockPrefs("set minimize effect to \(e)") } }

    /// Text made safe to put inside an AppleScript string literal: backslashes first, then quotes,
    /// so a file name can never end the string and add commands of its own.
    static func appleScriptString(_ s: String) -> String {
        s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
    }
    static func openDockSettings() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Desktop-Settings.extension")!)
    }

    static func path(of entry: [String: Any]) -> String? {
        let tile = entry["tile-data"] as? [String: Any]
        guard let s = (tile?["file-data"] as? [String: Any])?["_CFURLString"] as? String else { return nil }
        return fileURL(from: s)?.standardizedFileURL.path
    }

    private static func edit(_ key: String, _ change: (inout [[String: Any]]) -> Void) {
        DockPrefs.sync()
        // Only change a list we could actually read: writing back a list we failed to read would
        // wipe the user's Dock. Each action adds or removes one item, so a change that would empty
        // a list holding more than one is a mistake: leave the Dock as it is.
        guard let original = DockPrefs.value(key) as? [[String: Any]] else { return }
        var list = original
        change(&list)
        if list.isEmpty && original.count > 1 { return }
        CFPreferencesSetAppValue(key as CFString, list as CFArray, DockPrefs.domain)
        CFPreferencesAppSynchronize(DockPrefs.domain)
        for d in NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock") { kill(d.processIdentifier, SIGTERM) }
    }

    static func remove(_ url: URL, from key: String) {
        let p = url.standardizedFileURL.path
        edit(key) { $0.removeAll { path(of: $0) == p } }
    }

    static func keep(_ url: URL, name: String) {
        edit("persistent-apps") { list in
            list.append(["tile-type": "file-tile",
                         "tile-data": ["file-data": ["_CFURLString": url.absoluteString, "_CFURLStringType": 15],
                                       "file-label": name,
                                       "bundle-identifier": Bundle(url: url)?.bundleIdentifier ?? ""]])
        }
    }

    static func setFolder(_ url: URL, _ field: String, _ value: Int) {
        let p = url.standardizedFileURL.path
        edit("persistent-others") { list in
            for i in list.indices where path(of: list[i]) == p {
                var t = list[i]["tile-data"] as? [String: Any] ?? [:]
                t[field] = value
                list[i]["tile-data"] = t
            }
        }
    }

    static func loginItemPaths() -> Set<String> {
        guard let d = script("tell application \"System Events\" to get the path of every login item") else { return [] }
        var out: Set<String> = []
        if d.numberOfItems == 0, let s = d.stringValue { out.insert(s) }
        if d.numberOfItems > 0 { for i in 1...d.numberOfItems { if let s = d.atIndex(i)?.stringValue { out.insert(s) } } }
        return Set(out.map { URL(fileURLWithPath: $0).standardizedFileURL.path })
    }
    static func setLogin(_ url: URL, _ on: Bool) {
        let p = appleScriptString(url.path)
        if on {
            script("tell application \"System Events\" to make login item at end with properties {path:\"\(p)\", hidden:false}")
        } else {
            script("tell application \"System Events\" to delete (every login item whose path is \"\(p)\")")
        }
    }
}

// MARK: - Dock items

struct DockItem {
    enum Kind { case app, folder, file, link, trash, window, separator, spacer, smallSpacer }
    var kind: Kind
    var url: URL?
    var name: String
    var running: NSRunningApplication? = nil
    var showAsFolder = false   // directory tiles: folder icon instead of a stack
    var arrangement = 1        // directory tiles: 1 name, 2 date added, 3 modified, 4 created, 5 kind
    var badge: String? = nil   // the red number/label on an app's tile
    var window: AXUIElement? = nil   // minimized windows: the window to restore
    var windowID: CGWindowID? = nil  // minimized windows: for the snapshot taken before it was minimized
    var pinned: String? = nil  // "persistent-apps" / "persistent-others" when the item is kept in the Dock
    var showAs = 0             // directory tiles: 0 automatic, 1 fan, 2 grid, 3 list

    var isTile: Bool { ![.separator, .spacer, .smallSpacer].contains(kind) }
    static let separator = DockItem(kind: .separator, url: nil, name: "")
}

private func fileURL(from s: String) -> URL? {
    s.hasPrefix("file://") ? URL(string: s) : URL(fileURLWithPath: s)
}

private func displayName(_ url: URL) -> String {
    let n = FileManager.default.displayName(atPath: url.path)
    return n.hasSuffix(".app") ? String(n.dropLast(4)) : n
}

/// Turns one of the Dock's tile arrays (persistent-apps, persistent-others, recent-apps) into items.
func parseTiles(_ key: String) -> [DockItem] {
    let entries = DockPrefs.value(key) as? [[String: Any]] ?? []
    var items: [DockItem] = []
    for e in entries {
        let type = e["tile-type"] as? String ?? ""
        let tile = e["tile-data"] as? [String: Any] ?? [:]
        let label = tile["file-label"] as? String ?? tile["label"] as? String
        switch type {
        case "spacer-tile":
            items.append(DockItem(kind: .spacer, url: nil, name: ""))
        case "small-spacer-tile":
            items.append(DockItem(kind: .smallSpacer, url: nil, name: ""))
        case "url-tile":
            guard let u = (tile["url"] as? [String: Any])?["_CFURLString"] as? String, let url = URL(string: u) else { continue }
            items.append(DockItem(kind: .link, url: url, name: label ?? url.host ?? u))
        case "directory-tile", "file-tile":
            guard let s = (tile["file-data"] as? [String: Any])?["_CFURLString"] as? String,
                  let url = fileURL(from: s), FileManager.default.fileExists(atPath: url.path) else { continue }
            if type == "directory-tile" {
                var item = DockItem(kind: .folder, url: url, name: label ?? displayName(url))
                item.showAsFolder = (tile["displayas"] as? NSNumber)?.intValue == 1
                item.arrangement = (tile["arrangement"] as? NSNumber)?.intValue ?? 1
                item.showAs = (tile["showas"] as? NSNumber)?.intValue ?? 0
                items.append(item)
            } else {
                let isApp = url.pathExtension == "app"
                items.append(DockItem(kind: isApp ? .app : .file, url: url, name: label ?? displayName(url)))
            }
        default:
            continue
        }
    }
    if key != "recent-apps" { for i in items.indices where items[i].isTile { items[i].pinned = key } }
    return items
}

/// Builds the dock's items in the same order and sections as the real Dock.
func loadItems(_ c: DockConfig) -> [DockItem] {
    let ax = DockAX.read()
    let running = NSWorkspace.shared.runningApplications.filter {
        $0.activationPolicy == .regular && $0.bundleURL != nil && $0.processIdentifier != getpid()
    }
    func key(_ u: URL) -> String { u.standardizedFileURL.path }
    func runningApp(_ u: URL) -> NSRunningApplication? { running.first { key($0.bundleURL!) == key(u) } }
    func appItem(_ app: NSRunningApplication) -> DockItem {
        DockItem(kind: .app, url: app.bundleURL!, name: app.localizedName ?? displayName(app.bundleURL!), running: app)
    }

    let finderURL = URL(fileURLWithPath: "/System/Library/CoreServices/Finder.app")
    let finder = DockItem(kind: .app, url: finderURL, name: "Finder", running: runningApp(finderURL))
    let trash = DockItem(kind: .trash, url: URL(fileURLWithPath: NSHomeDirectory() + "/.Trash"), name: "Trash")

    var pinned = parseTiles("persistent-apps")
    for i in pinned.indices where pinned[i].kind == .app { pinned[i].running = runningApp(pinned[i].url!) }
    let pinnedKeys = Set(pinned.compactMap { $0.kind == .app ? key($0.url!) : nil } + [key(finderURL)])
    let unpinnedRunning = running
        .filter { !pinnedKeys.contains(key($0.bundleURL!)) }
        .sorted { ($0.launchDate ?? .distantPast) < ($1.launchDate ?? .distantPast) }
        .map(appItem)

    // "Show only open applications"
    if c.staticOnly {
        let open = [finder] + pinned.filter { $0.kind == .app && $0.running != nil } + unpinnedRunning
        return withBadges(open + [.separator] + minimizedItems(ax) + [trash], ax)
    }

    var items = [finder] + pinned
    if c.showRecents {
        var recents = unpinnedRunning
        var seen = pinnedKeys.union(recents.map { key($0.url!) })
        var added = 0
        for r in parseTiles("recent-apps") where r.kind == .app && added < 3 && !seen.contains(key(r.url!)) {
            recents.append(r); seen.insert(key(r.url!)); added += 1
        }
        if !recents.isEmpty { items += [.separator] + recents }
    } else {
        items += unpinnedRunning
    }
    items.append(.separator)
    items += parseTiles("persistent-others")
    items += minimizedItems(ax)
    items.append(trash)
    return withBadges(items, ax)
}

private func minimizedItems(_ ax: DockAX.Info) -> [DockItem] {
    ax.minimized.compactMap { m in
        guard let app = NSRunningApplication(processIdentifier: m.pid), let url = app.bundleURL else { return nil }
        var it = DockItem(kind: .window, url: url, name: m.title.isEmpty ? (app.localizedName ?? "") : m.title, running: app)
        it.window = m.window
        it.windowID = WindowShots.minimizedID(pid: m.pid, title: m.title)   // only when the dock is rebuilt
        if let id = it.windowID { WindowShots.keepOnDisk(id) }
        return it
    }
}

private func withBadges(_ items: [DockItem], _ ax: DockAX.Info) -> [DockItem] {
    items.map { var it = $0; if it.kind == .app, let u = it.url { it.badge = ax.badges[u.standardizedFileURL.path] }; return it }
}

// MARK: - Icons

func folderContents(_ url: URL, arrangement: Int) -> [URL] {
    let keys: [URLResourceKey] = [.addedToDirectoryDateKey, .contentModificationDateKey, .creationDateKey, .typeIdentifierKey]
    guard var list = try? FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: keys,
                                                                  options: [.skipsHiddenFiles]) else { return [] }
    func date(_ u: URL, _ k: URLResourceKey) -> Date {
        ((try? u.resourceValues(forKeys: [k]))?.allValues[k] as? Date) ?? .distantPast
    }
    switch arrangement {
    case 2: list.sort { date($0, .addedToDirectoryDateKey) > date($1, .addedToDirectoryDateKey) }
    case 3: list.sort { date($0, .contentModificationDateKey) > date($1, .contentModificationDateKey) }
    case 4: list.sort { date($0, .creationDateKey) > date($1, .creationDateKey) }
    case 5: list.sort {
        let a = (try? $0.resourceValues(forKeys: [.typeIdentifierKey]))?.typeIdentifier ?? ""
        let b = (try? $1.resourceValues(forKeys: [.typeIdentifierKey]))?.typeIdentifier ?? ""
        return a == b ? $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending : a < b
    }
    default: list.sort { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
    }
    return list
}

/// A "stack" icon like the Dock's: the first few items of the folder, fanned on top of each other.
func stackIcon(_ item: DockItem) -> NSImage {
    let top = Array(folderContents(item.url!, arrangement: item.arrangement).prefix(3))
    guard !top.isEmpty else { return NSWorkspace.shared.icon(forFile: item.url!.path) }
    return NSImage(size: NSSize(width: 256, height: 256), flipped: false) { r in
        for (i, u) in top.enumerated().reversed() {
            let inset = CGFloat(i) * 14
            let img = NSWorkspace.shared.icon(forFile: u.path)
            img.draw(in: NSRect(x: r.minX + 12 + inset * 0.4, y: r.minY + inset, width: 232 - inset, height: 232 - inset))
        }
        return true
    }
}

func image(for item: DockItem) -> NSImage? {
    switch item.kind {
    case .window:
        let appIcon = item.url.map { NSWorkspace.shared.icon(forFile: $0.path) }
        if let id = item.windowID, let shot = WindowShots.shots[id] { return minimizedTile(shot, app: appIcon) }
        return appIcon
    case .app, .file:
        // The Dock draws Finder from its own artwork, which sits a pixel smaller in the tile than
        // Finder's app icon (matched against the real Dock); read it, never change it.
        if item.url?.path == "/System/Library/CoreServices/Finder.app", let f = dockArtwork("finder") { return f }
        return item.url.map { NSWorkspace.shared.icon(forFile: $0.path) }
    case .folder: return item.showAsFolder ? NSWorkspace.shared.icon(forFile: item.url!.path) : stackIcon(item)
    case .link: return NSWorkspace.shared.icon(for: .internetShortcut)
    case .trash:
        // Likewise the Trash: the Dock's own "2" images match the real one (error 15 vs 29 for the system icon).
        // The Dock's own Trash: the "2" pictures are its grey Dark Mode ones, the plain ones white for Light.
        let dark = NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        return dockArtwork((DockPrefs.trashFull ? "trashfull" : "trashempty") + (dark ? "2" : ""))
            ?? NSImage(named: DockPrefs.trashFull ? NSImage.trashFullName : NSImage.trashEmptyName)
    default: return nil
    }
}

/// A minimized window's tile, drawn like the real Dock's (measured on Sequoia at 30 pt): the window's
/// picture fills ~94% of the tile, keeping its shape, and the app's icon sits in the bottom-right
/// corner at a third of the tile, overlapping it.
func minimizedTile(_ shot: CGImage, app: NSImage?) -> NSImage {
    NSImage(size: NSSize(width: 256, height: 256), flipped: false) { r in
        let s = r.width
        let w = CGFloat(shot.width), h = CGFloat(shot.height), k = s * 0.94 / max(w, h)
        // Centred across, sitting a little below the middle so the icon overlaps its corner (no shadow).
        let pic = NSRect(x: (s - w * k) / 2, y: (s - h * k) / 2 - s * 0.045, width: w * k, height: h * k)
        guard let c = NSGraphicsContext.current?.cgContext else { return false }
        c.interpolationQuality = .high
        c.draw(shot, in: pic)
        let b = s / 3
        app?.draw(in: NSRect(x: s - b, y: 0, width: b, height: b))
        return true
    }
}

/// Pictures of windows for minimized-window tiles. macOS drops a window's picture the moment it's
/// minimized (only the Dock keeps one), so EdgeDock has to take its own small picture just before.
/// Off by default ("Pictures of minimized windows" in Settings), and only with Screen Recording allowed.
/// When on, nothing is captured on a schedule: a picture of the front window is taken only right
/// before a likely minimize, with a pause per window between pictures:
///   - the pointer is on the window's buttons (the yellow one minimizes),
///   - a click in its title bar (a double-click can minimize) or the menu bar (Window → Minimize),
///   - ⌘ is pressed (⌘M), at most every 30 s per window.
/// Pictures are 256 px at most and kept in memory; only windows actually minimized are kept on disk.
/// Each picture is logged: `log stream --predicate 'subsystem == "io.github.dogaceroglu.edgedock"'`.
enum WindowShots {
    static var allowed: Bool { CGPreflightScreenCaptureAccess() }
    static func request() { _ = CGRequestScreenCaptureAccess() }
    private(set) static var shots: [CGWindowID: CGImage] = [:]
    private static var scWindows: [CGWindowID: AnyObject] = [:]   // SCWindow, looked up once per window
    private static var timer: Timer?
    private static var monitors: [Any] = []
    private static var activation: NSObjectProtocol?
    private static var busy = false
    private static var ticks = 0
    private static var lastPicture: [CGWindowID: Date] = [:]   // per window, for the pause between pictures
    private static var lastLook = Date.distantPast
    private static var commandDown = false
    private static var frontTitleBar = NSRect.zero   // the front window's title-bar band, screen coordinates
    private static var frontButtons = NSRect.zero    // its close / minimize / zoom buttons, a little enlarged
    private static let log = Logger(subsystem: Bundle.main.bundleIdentifier ?? "EdgeDock", category: "WindowPictures")

    /// On only when the user turned the switch on and Screen Recording is allowed.
    static var active: Bool { Settings.windowPictures && allowed }

    /// Pictures of minimized windows (only those) are also kept on disk, readable only by this user,
    /// so a window minimized before EdgeDock restarts still shows its picture (a minimized window
    /// can't be captured, so a lost picture can't be taken again). Deleted once the window is back
    /// on screen or closed.
    private static let folder: URL? = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?
        .appendingPathComponent(Bundle.main.bundleIdentifier ?? "EdgeDock").appendingPathComponent("WindowShots")
    private static var savedHash: [CGWindowID: Int] = [:]
    private static let disk = DispatchQueue(label: "WindowShots.disk", qos: .utility)

    private static func file(_ id: CGWindowID) -> URL? { folder?.appendingPathComponent("\(id).png") }

    /// Reads back pictures of windows that still exist and deletes the rest.
    private static func loadSaved() {
        guard let folder, let names = try? FileManager.default.contentsOfDirectory(atPath: folder.path) else { return }
        try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder.path)
        let alive = aliveWindows()
        for name in names {
            let url = folder.appendingPathComponent(name)
            guard let id = CGWindowID((name as NSString).deletingPathExtension), alive.contains(id),
                  let src = CGImageSourceCreateWithURL(url as CFURL, nil),
                  let img = CGImageSourceCreateImageAtIndex(src, 0, nil)
            else { try? FileManager.default.removeItem(at: url); continue }
            try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
            shots[id] = img
            savedHash[id] = 0
        }
    }

    /// Keeps a minimized window's picture on disk (once; it can't change while minimized).
    static func keepOnDisk(_ id: CGWindowID) {
        guard let img = shots[id] else { return }
        save(img, id)
    }

    private static func save(_ img: CGImage, _ id: CGWindowID) {
        guard let data = img.dataProvider?.data as Data? else { return }
        var hasher = Hasher()
        data.withUnsafeBytes { hasher.combine(bytes: $0) }
        let h = hasher.finalize()
        guard savedHash[id] != h, let folder, let url = file(id) else { return }
        savedHash[id] = h
        disk.async {
            let fm = FileManager.default
            try? fm.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            try? fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder.path)
            guard let dest = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil) else { return }
            CGImageDestinationAddImage(dest, img, nil)
            CGImageDestinationFinalize(dest)
            try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
        }
    }

    private static func aliveWindows() -> Set<CGWindowID> {
        let list = CGWindowListCopyWindowInfo([.optionAll], kCGNullWindowID) as? [[String: Any]] ?? []
        return Set(list.compactMap { $0[kCGWindowNumber as String] as? CGWindowID })
    }

    /// Starts or stops watching for minimizes to match the switch and the permission.
    static func sync() { active ? start() : stop() }

    private static func start() {
        guard timer == nil else { return }
        loadSaved()
        prune()   // right away: drop saved pictures of windows that came back while EdgeDock was off
        // Switching apps only re-reads where the front window is; it takes no picture.
        activation = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification,
                                                                       object: nil, queue: .main) { _ in look() }
        // A cheap check 4 times a second: the pointer position against the front window's buttons.
        let t = Timer(timeInterval: 0.25, repeats: true) { _ in
            if Date().timeIntervalSince(lastLook) > 1 { look() }
            if frontButtons.contains(NSEvent.mouseLocation) { snap("pointer on the window's buttons", pause: 3) }
        }
        t.tolerance = 0.05
        RunLoop.main.add(t, forMode: .common)
        timer = t
        // Clicks and ⌘ (macOS delivers these only with Accessibility allowed; without it, the pointer check alone).
        if let m = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDown, handler: { _ in
            let p = NSEvent.mouseLocation
            let menuBar = NSScreen.screens.contains { $0.frame.contains(p) && p.y > $0.frame.maxY - 26 }
            if frontTitleBar.contains(p) { snap("click in the title bar", pause: 5) }
            else if menuBar { snap("click in the menu bar", pause: 10) }
        }) { monitors.append(m) }
        if let m = NSEvent.addGlobalMonitorForEvents(matching: .flagsChanged, handler: { e in
            let down = e.modifierFlags.contains(.command)
            if down && !commandDown { snap("⌘ pressed", pause: 30) }
            commandDown = down
        }) { monitors.append(m) }
        log.notice("Pictures of minimized windows: on")
    }

    /// Stops everything and forgets every picture, in memory and on disk.
    private static func stop() {
        let wasOn = timer != nil
        timer?.invalidate(); timer = nil
        monitors.forEach { NSEvent.removeMonitor($0) }; monitors = []
        if let a = activation { NSWorkspace.shared.notificationCenter.removeObserver(a) }; activation = nil
        shots = [:]; scWindows = [:]; savedHash = [:]; lastPicture = [:]
        frontTitleBar = .zero; frontButtons = .zero
        if let folder { disk.async { try? FileManager.default.removeItem(at: folder) } }
        if wasOn { log.notice("Pictures of minimized windows: off, all pictures deleted") }
    }

    /// Re-reads where the front window is (no picture).
    private static func look() {
        lastLook = Date()
        if frontWindow() == nil { frontTitleBar = .zero; frontButtons = .zero }
    }

    /// The front window of the frontmost app, if it's an ordinary window.
    private static func frontWindow() -> CGWindowID? {
        guard let app = NSWorkspace.shared.frontmostApplication, app.processIdentifier != getpid(),
              let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]]
        else { return nil }
        let w = list.first {
            ($0[kCGWindowOwnerPID as String] as? pid_t) == app.processIdentifier && ($0[kCGWindowLayer as String] as? Int) == 0
                && ((($0[kCGWindowBounds as String] as? [String: Any])?["Width"] as? CGFloat) ?? 0) > 80
        }
        if let d = w?[kCGWindowBounds as String] as? NSDictionary, let b = CGRect(dictionaryRepresentation: d) {
            let top = NSScreen.screens.first?.frame.maxY ?? 0   // window bounds count down from the main screen's top
            frontTitleBar = NSRect(x: b.minX, y: top - b.minY - 40, width: b.width, height: 40)
            frontButtons = NSRect(x: b.minX, y: top - b.minY - 36, width: 92, height: 36)
        }
        return w?[kCGWindowNumber as String] as? CGWindowID
    }

    private static func snap(_ reason: String, pause: TimeInterval) {
        guard #available(macOS 14.0, *), !busy, active, let id = frontWindow() else { return }
        if let last = lastPicture[id], Date().timeIntervalSince(last) < pause { return }
        lastPicture[id] = Date()
        log.notice("Picture of the front window (\(id, privacy: .public)): \(reason, privacy: .public)")
        ticks += 1
        if ticks % 10 == 0 { prune() }
        busy = true
        Task {
            var win = await MainActor.run { scWindows[id] as? SCWindow }
            if win == nil,
               let content = try? await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true) {
                win = content.windows.first { $0.windowID == id }
                if let win { await MainActor.run { scWindows[id] = win } }
            }
            var image: CGImage?
            if let win {
                let c = SCStreamConfiguration()
                let k = min(1, 256 / max(win.frame.width, win.frame.height, 1))
                c.width = max(1, Int(win.frame.width * k)); c.height = max(1, Int(win.frame.height * k))
                c.showsCursor = false
                image = try? await SCScreenshotManager.captureImage(contentFilter: SCContentFilter(desktopIndependentWindow: win),
                                                                    configuration: c)
            }
            let shot = image
            await MainActor.run {
                if let shot { shots[id] = shot }
                busy = false
            }
        }
    }

    /// Forget windows that no longer exist.
    private static func prune() {
        let alive = aliveWindows()
        guard !alive.isEmpty else { return }
        let onScreen = Set((CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? [])
            .compactMap { $0[kCGWindowNumber as String] as? CGWindowID })
        // Saved pictures are only for minimized windows: drop them once a window closes or comes back.
        for id in savedHash.keys where !alive.contains(id) || onScreen.contains(id) {
            savedHash[id] = nil
            if let url = file(id) { disk.async { try? FileManager.default.removeItem(at: url) } }
        }
        shots = shots.filter { alive.contains($0.key) }
        lastPicture = lastPicture.filter { alive.contains($0.key) }
        scWindows = scWindows.filter { alive.contains($0.key) }
    }

    /// The window number of an app's minimized window with this title (window titles need Screen Recording).
    static func minimizedID(pid: pid_t, title: String) -> CGWindowID? {
        guard active, let list = CGWindowListCopyWindowInfo([.optionAll], kCGNullWindowID) as? [[String: Any]] else { return nil }
        let candidates = list.filter {
            ($0[kCGWindowOwnerPID as String] as? pid_t) == pid && ($0[kCGWindowLayer as String] as? Int) == 0
                && ($0[kCGWindowIsOnscreen as String] as? Bool) != true && ($0[kCGWindowName as String] as? String ?? "") == title
        }.compactMap { $0[kCGWindowNumber as String] as? CGWindowID }
        // Several off-screen windows can share a title; prefer one we have a picture of.
        return candidates.first { shots[$0] != nil } ?? candidates.first
    }
}

/// One of the Dock's own images (128 and 256 px), read from Dock.app.
func dockArtwork(_ name: String) -> NSImage? {
    Bundle(path: "/System/Library/CoreServices/Dock.app")?.image(forResource: name)
}

func cgImage(_ img: NSImage?, px: CGFloat) -> CGImage? {
    var r = NSRect(x: 0, y: 0, width: px, height: px)
    return img?.cgImage(forProposedRect: &r, context: nil, hints: nil)
}

// MARK: - Glass background

/// A rounded, translucent slab whose look follows the chosen macOS era.
final class GlassView: NSView {
    private let blur = NSVisualEffectView()
    private let overlay = PassThroughView()   // keeps tint and rim above the blur; AppKit reorders plain sublayers
    // Light Mode Big Sur+ glass: a quarter of slightly dimmed popover glass laid over the "light" glass.
    private let mixBox = PassThroughView()
    private let mix = NSVisualEffectView()
    private let mixDim = PassThroughView()   // a view, so AppKit keeps it above the glass it dims
    private let tint = CAGradientLayer()
    private let sheen = CAGradientLayer()
    private let stripes = CALayer()
    private let rim = CAGradientLayer()
    private let rimMask = CAShapeLayer()
    var radius: CGFloat = 20 { didSet { needsLayout = true } }
    var style: DockStyle = .tahoe { didSet { needsLayout = true } }

    /// Faint horizontal pinstripes for the Tiger-era look.
    private static let pinstripe: CGColor = {
        let img = NSImage(size: NSSize(width: 4, height: 4), flipped: false) { _ in
            NSColor(white: 1, alpha: 0.45).setFill()
            NSRect(x: 0, y: 0, width: 4, height: 2).fill()
            return true
        }
        return NSColor(patternImage: img).cgColor
    }()

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        blur.blendingMode = .behindWindow
        blur.state = .active
        addSubview(blur)
        mix.blendingMode = .behindWindow
        mix.state = .active
        mix.material = .popover
        mixBox.wantsLayer = true
        mixBox.addSubview(mix)
        mixDim.wantsLayer = true
        mixBox.addSubview(mixDim)
        mixBox.layer!.masksToBounds = true
        mixBox.alphaValue = 0.25
        mixBox.isHidden = true
        addSubview(mixBox)
        overlay.layer = CALayer()
        overlay.wantsLayer = true
        addSubview(overlay)
        for l in [tint, sheen, stripes] { l.cornerCurve = .continuous; l.masksToBounds = true; overlay.layer!.addSublayer(l) }
        rimMask.fillColor = nil
        rimMask.strokeColor = NSColor.black.cgColor
        rim.mask = rimMask
        overlay.layer!.addSublayer(rim)
        // Gradients run top → bottom (layer y grows upward on macOS).
        for g in [tint, sheen, rim] { g.startPoint = CGPoint(x: 0.5, y: 1); g.endPoint = CGPoint(x: 0.5, y: 0) }
        sheen.locations = [0, 0.35, 1]
    }
    required init?(coder: NSCoder) { fatalError() }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }   // clicks go to the dock view behind it

    override func layout() {
        super.layout()
        blur.frame = bounds
        overlay.frame = bounds
        mixBox.frame = bounds
        mix.frame = mixBox.bounds
        // Light Mode Big Sur+: the real shelf's outermost pixel is the desktop under a faint dark line,
        // with no glass in it, so the glass stops one pixel short of the edge.
        let lightEdge = style == .bigSur && effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) != .darkAqua
        let onePixel: CGFloat = 1 / (window?.backingScaleFactor ?? 2)
        blur.maskImage = GlassView.maskImage(radius: radius, inset: lightEdge ? onePixel : 0)
        mix.maskImage = blur.maskImage
        mixDim.frame = mixBox.bounds
        CATransaction.begin(); CATransaction.setDisableActions(true)
        mixBox.layer!.cornerRadius = radius
        CATransaction.commit()
        switch style {
        case .leopard: blur.material = .hudWindow; blur.appearance = NSAppearance(named: .vibrantDark)
        case .tiger: blur.material = .popover; blur.appearance = NSAppearance(named: .aqua)
        default: blur.material = .popover; blur.appearance = nil
        }
        CATransaction.begin(); CATransaction.setDisableActions(true)
        for l in [tint, sheen, stripes, rim] { l.frame = bounds }
        for l in [tint, sheen, stripes] { l.cornerRadius = radius }
        let lw: CGFloat = style == .tiger ? 1.5 : 1
        // Half a point on Retina; a whole pixel on non-Retina screens so outline and rim don't blur together.
        let onePx: CGFloat = (window?.backingScaleFactor ?? 2) < 1.5 ? 1 : 0.5
        let outline: CGFloat = [.tahoe, .bigSur, .yosemite].contains(style) ? onePx : 0
        layer!.cornerRadius = radius
        layer!.cornerCurve = .continuous
        layer!.borderWidth = outline
        rimMask.lineWidth = lw
        let r = bounds.insetBy(dx: lw / 2 + outline, dy: lw / 2 + outline)
        rimMask.path = CGPath(roundedRect: r, cornerWidth: max(min(radius - lw / 2, r.width / 2), 0),
                              cornerHeight: max(min(radius - lw / 2, r.height / 2), 0), transform: nil)
        CATransaction.commit()
        updateColors()
    }

    override func viewDidChangeEffectiveAppearance() { super.viewDidChangeEffectiveAppearance(); needsLayout = true }
    override func viewDidChangeBackingProperties() { super.viewDidChangeBackingProperties(); needsLayout = true }
    override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); updateColors() }

    private func updateColors() {
        let dark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        func w(_ a: CGFloat) -> CGColor { NSColor(white: 1, alpha: a).cgColor }
        func b(_ a: CGFloat) -> CGColor { NSColor(white: 0, alpha: a).cgColor }
        CATransaction.begin(); CATransaction.setDisableActions(true)
        stripes.backgroundColor = nil
        mixBox.isHidden = true
        // Measured from the real Dock on a Retina screen: a half-point outline at ~48% black (dark mode).
        // A half-point line covers a whole pixel on a non-Retina screen, so lighten it there to look the same.
        // Measured on a non-Retina screen too: a one-pixel line at ~22% black.
        let k: CGFloat = (window?.backingScaleFactor ?? 2) < 1.5 ? 0.46 : 1
        layer?.borderColor = dark ? b(0.48 * k) : b((style == .bigSur ? 0.13 : 0.16) * k)
        switch style {
        case .bigSur:
            // Matched pixel by pixel against the real Sequoia Dock in Dark Mode: the HUD glass plus a 3% white
            // wash gives the same see-through, slightly greyed look (popover glass came out darker and redder).
            // Light Mode, matched the same way (2 levels RMS across sky and sea): the "light" glass with a
            // quarter of popover glass dimmed 14% over it, and a rim of 17% white inside the outline.
            blur.material = dark ? .hudWindow : GlassView.lightMaterial
            mixDim.layer?.backgroundColor = b(0.14)
            mixBox.isHidden = dark
            tint.colors = dark ? [w(0.03), w(0.03)] : [w(0), w(0)]
            sheen.colors = [w(0), w(0), w(0)]
            rim.colors = dark ? [w(0.15), w(0.15), w(0.15)] : [w(0.17), w(0.17), w(0.17)]
        case .yosemite:
            tint.colors = dark ? [b(0.25), b(0.25)] : [w(0.40), w(0.40)]
            sheen.colors = [w(0), w(0), w(0)]
            rim.colors = dark ? [w(0.16), w(0.16), w(0.16)] : [b(0.16), b(0.16), b(0.16)]
        case .leopard:
            tint.colors = [b(0.62), b(0.80)]
            sheen.colors = [w(0.14), w(0.03), w(0)]
            rim.colors = [w(0.60), w(0.30), w(0.42)]
        case .tiger:
            tint.colors = [w(0.72), w(0.55)]
            sheen.colors = [w(0.55), w(0.12), w(0)]
            rim.colors = [b(0.28), b(0.22), b(0.30)]
            stripes.backgroundColor = GlassView.pinstripe
        default: // Tahoe
            tint.colors = dark ? [b(0.10), b(0.22)] : [w(0.30), w(0.12)]
            sheen.colors = dark ? [w(0.10), w(0.02), w(0)] : [w(0.35), w(0.05), w(0)]
            rim.colors = dark ? [w(0.38), w(0.10), w(0.18)] : [w(0.95), w(0.45), w(0.70)]
        }
        CATransaction.commit()
    }

    /// The original "light" glass (number 1). Deprecated by name since 10.14 but still drawn by macOS,
    /// and the closest base for the real Dock's Light Mode shelf.
    static let lightMaterial = NSVisualEffectView.Material(rawValue: 1) ?? .popover

    static func maskImage(radius r: CGFloat, inset: CGFloat = 0) -> NSImage {
        let side = r * 2 + 1
        let img = NSImage(size: NSSize(width: side, height: side), flipped: false) { rect in
            NSColor.black.setFill()
            let q = max(r - inset, 0)
            NSBezierPath(roundedRect: rect.insetBy(dx: inset, dy: inset), xRadius: q, yRadius: q).fill()
            return true
        }
        img.capInsets = NSEdgeInsets(top: r, left: r, bottom: r, right: r)
        img.resizingMode = .stretch
        return img
    }
}

/// A view that draws but never takes clicks, so they reach the dock view underneath.
final class PassThroughView: NSView {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

// MARK: - Name label

/// The name that pops up beside a hovered icon, drawn the way each macOS generation drew it.
///
/// - Big Sur to Sequoia, measured pixel by pixel from the real Sequoia Dock: a rounded rectangle of the
///   system's menu glass (6 pt corners) with a one-pixel black outline inside a faint white rim, 14 pt
///   regular text with 14 pt side padding, 28 pt tall, laid right against the dock's edge, no pointer.
/// - Yosemite to Catalina: the same kind of bubble with a small pointer toward the icon.
/// - Leopard to Mavericks: white text in a dark smoky capsule.
/// - Tiger and earlier: bare text with a soft halo and no background.
/// - Tahoe: the Sequoia layout in Liquid Glass (not yet checked against a real Tahoe Dock).
final class LabelPanel: NSPanel {
    private let field = LabelText()
    private let root = PassThroughView()
    private let effect = NSVisualEffectView()
    private let glass = GlassView()
    private let lines = PassThroughView()   // outline and rim, kept above the glass
    private let outline = CAShapeLayer()
    private let rim = CAShapeLayer()
    private let linesMask = CAShapeLayer()
    var style: DockStyle = .bigSur

    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        // No window shadow: macOS rings it with a dark hairline the real label doesn't have, and the real
        // label's own shadow is too faint to see (under 4% darker, a pixel or two).
        isOpaque = false; backgroundColor = .clear; hasShadow = false; ignoresMouseEvents = true
        level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.dockWindow)) + 1)
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        root.wantsLayer = true
        effect.material = .menu
        effect.blendingMode = .behindWindow
        effect.state = .active
        lines.layer = CALayer()
        lines.wantsLayer = true
        for l in [rim, outline] { l.fillColor = nil; lines.layer!.addSublayer(l) }
        lines.layer!.mask = linesMask
        for v in [effect, glass, lines, field] as [NSView] { root.addSubview(v) }
        contentView = root
    }

    /// `r` is the icon's side of the dock: the shelf edge, or the icon itself when magnified past it.
    func show(_ text: String, nextTo r: NSRect, edge: Edge, within bounds: NSRect) {
        let scale = NSScreen.screens.first { $0.frame == bounds }?.backingScaleFactor ?? 2
        let px = 1 / scale
        let dark = NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        let s = style

        // Text
        let font: NSFont
        switch s {
        case .leopard: font = NSFont(name: "LucidaGrande", size: 14) ?? .systemFont(ofSize: 14)
        case .tiger: font = NSFont(name: "LucidaGrande-Bold", size: 14) ?? .boldSystemFont(ofSize: 14)
        default: font = .systemFont(ofSize: 14)
        }
        let color: NSColor = s == .leopard ? .white : s == .tiger ? .black : NSColor(white: dark ? 1 : 0, alpha: dark ? 0.95 : 0.85)
        var attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color]
        if s == .tiger {
            let halo = NSShadow(); halo.shadowColor = NSColor(white: 1, alpha: 0.95); halo.shadowBlurRadius = 3; halo.shadowOffset = .zero
            attrs[.shadow] = halo
        }
        field.text = NSAttributedString(string: text, attributes: attrs)
        let halo: CGFloat = s == .tiger ? 4 : 0   // room for Tiger's glow
        field.inset = halo
        field.setFrameSize(NSSize(width: ceil(field.text.size().width) + 2 * halo, height: ceil(font.ascender - font.descender) + 2 * halo))
        let textSize = (text as NSString).size(withAttributes: [.font: font])

        // Body and pointer
        let body: NSSize
        let corner: CGFloat
        switch s {
        case .leopard: body = NSSize(width: ceil(textSize.width) + 24, height: 24); corner = 12
        case .tiger: body = NSSize(width: ceil(textSize.width) + 12, height: 26); corner = 0
        case .tahoe: body = NSSize(width: ceil(textSize.width) + 28, height: 28); corner = 14
        case .yosemite: body = NSSize(width: ceil(textSize.width) + 20, height: 24); corner = 5
        default: body = NSSize(width: ceil(textSize.width) + 28, height: 28); corner = 5   // Sequoia, measured at 1×
        }
        let arrow: CGFloat = s == .yosemite ? 6 : 0
        let size = edge == .bottom ? NSSize(width: body.width, height: body.height + arrow)
                                   : NSSize(width: body.width + arrow, height: body.height)
        var bodyRect = NSRect(origin: .zero, size: body)
        switch edge {
        case .left: bodyRect.origin.x = arrow
        case .bottom: bodyRect.origin.y = arrow
        case .right: break
        }
        let shape = LabelPanel.bubble(bodyRect, radius: corner, pointer: arrow > 0 ? edge : nil, depth: arrow)

        // Background
        let bare = s == .tiger
        let ownGlass = s == .leopard || s == .tahoe
        effect.isHidden = bare || ownGlass
        glass.isHidden = !ownGlass
        lines.isHidden = bare || ownGlass
        root.frame = NSRect(origin: .zero, size: size)
        if ownGlass {
            glass.style = s
            glass.frame = bodyRect
            glass.radius = corner
        } else if !bare {
            // Measured on the real Sequoia label: Dark Mode is menu glass inside a black outline and a white
            // rim; Light Mode is popover glass one pixel smaller, ringed only by a faint 5% dark pixel.
            let lightBigSur = style == .bigSur && !dark
            effect.material = lightBigSur ? .popover : .menu
            effect.frame = root.bounds
            effect.maskImage = NSImage(size: size, flipped: false) { _ in
                guard let c = NSGraphicsContext.current?.cgContext else { return false }
                c.addPath(shape); c.setFillColor(.black); c.fillPath()
                if lightBigSur {
                    c.setBlendMode(.clear); c.setLineWidth(2 * px); c.addPath(shape); c.strokePath()
                }
                return true
            }
            CATransaction.begin(); CATransaction.setDisableActions(true)
            lines.frame = root.bounds
            linesMask.frame = root.bounds
            linesMask.path = shape
            // Each stroke straddles the edge and the mask keeps the inside half: a one-pixel outline,
            // and the rim showing one pixel further in.
            outline.path = shape; outline.lineWidth = 2 * px
            rim.path = shape; rim.lineWidth = 4 * px
            outline.strokeColor = NSColor(white: 0, alpha: dark ? 1 : (lightBigSur ? 0.05 : 0.18)).cgColor
            rim.strokeColor = NSColor(white: 1, alpha: dark ? 0.17 : (lightBigSur ? 0 : 0.45)).cgColor
            CATransaction.commit()
        }

        // Text sits centred on the body, capitals centred top to bottom.
        let f = field.frame.size
        let ty = bodyRect.midY - font.capHeight / 2 - (field.inset - font.descender)   // baseline at capital-centre
        field.setFrameOrigin(NSPoint(x: ((bodyRect.midX - f.width / 2) * scale).rounded() / scale,
                                     y: (ty * scale).rounded() / scale))

        // Placement: Big Sur on lays the label against the shelf (overlapping its outline pixel);
        // older Docks left a gap, Yosemite's pointer reaching toward the icon.
        let gap: CGFloat
        switch s {
        case .bigSur, .tahoe: gap = -px
        case .yosemite: gap = 3
        case .tiger: gap = 4
        default: gap = 10
        }
        var o: NSPoint
        switch edge {
        case .left: o = NSPoint(x: r.maxX + gap, y: r.midY - size.height / 2)
        case .right: o = NSPoint(x: r.minX - gap - size.width, y: r.midY - size.height / 2)
        case .bottom: o = NSPoint(x: r.midX - size.width / 2, y: r.maxY + gap)
        }
        // Never spill onto a neighbouring screen.
        o.x = min(max(o.x, bounds.minX + 4), bounds.maxX - 4 - size.width)
        o.y = min(max(o.y, bounds.minY + 4), bounds.maxY - 4 - size.height)
        o = NSPoint(x: (o.x * scale).rounded() / scale, y: (o.y * scale).rounded() / scale)
        setFrame(NSRect(origin: o, size: size), display: true)
        orderFrontRegardless()
    }

    /// A rounded rectangle, optionally with a small pointer in the middle of the side facing `pointer`.
    static func bubble(_ b: NSRect, radius: CGFloat, pointer: Edge?, depth: CGFloat) -> CGPath {
        let half = depth   // the pointer is twice as wide as it is deep
        var pts: [(CGPoint, CGFloat)] = []
        let r = min(radius, b.width / 2, b.height / 2)
        // Counter-clockwise from the bottom-left corner.
        pts.append((CGPoint(x: b.minX, y: b.minY), r))
        if pointer == .bottom {
            pts += [(CGPoint(x: b.midX - half, y: b.minY), 0), (CGPoint(x: b.midX, y: b.minY - depth), 0.5), (CGPoint(x: b.midX + half, y: b.minY), 0)]
        }
        pts.append((CGPoint(x: b.maxX, y: b.minY), r))
        if pointer == .right {
            pts += [(CGPoint(x: b.maxX, y: b.midY - half), 0), (CGPoint(x: b.maxX + depth, y: b.midY), 0.5), (CGPoint(x: b.maxX, y: b.midY + half), 0)]
        }
        pts.append((CGPoint(x: b.maxX, y: b.maxY), r))
        pts.append((CGPoint(x: b.minX, y: b.maxY), r))
        if pointer == .left {
            pts += [(CGPoint(x: b.minX, y: b.midY + half), 0), (CGPoint(x: b.minX - depth, y: b.midY), 0.5), (CGPoint(x: b.minX, y: b.midY - half), 0)]
        }
        let p = CGMutablePath()
        let last = pts[pts.count - 1].0, first = pts[0].0
        p.move(to: CGPoint(x: (last.x + first.x) / 2, y: (last.y + first.y) / 2))
        for i in pts.indices {
            let (c, rad) = pts[i], n = pts[(i + 1) % pts.count].0
            if rad > 0 { p.addArc(tangent1End: c, tangent2End: n, radius: rad) } else { p.addLine(to: c) }
        }
        p.closeSubpath()
        return p
    }
}


/// Text drawn the way the Dock draws it: without AppKit's font smoothing, which thickens light text.
final class LabelText: NSView {
    var text = NSAttributedString() { didSet { needsDisplay = true } }
    var inset: CGFloat = 0
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func draw(_ dirtyRect: NSRect) {
        NSGraphicsContext.current?.cgContext.setShouldSmoothFonts(false)
        text.draw(with: bounds.insetBy(dx: inset, dy: inset), options: [.usesLineFragmentOrigin])
    }
}

// MARK: - Dock content: icons, magnification, clicks, drag and drop

/// Works for side docks and bottom docks. Internally positions run "along" the dock (first item
/// highest) and "across" it (0 at the screen edge); `rect` maps that onto the view.
final class DockContentView: NSView, NSDraggingSource {
    let items: [DockItem]
    let config: DockConfig
    weak var panel: DockPanel?
    /// Where the shelf is (or is animating to), in this view's coordinates.
    private(set) var glassTarget = NSRect.zero

    let glass = GlassView()
    private let tiles = PassThroughView()
    private var iconLayers: [CALayer?] = []
    /// Each tile's icon, and its bitmaps rendered at exactly this screen's pixel size: `small` for
    /// the resting size, `large` for full magnification (only when magnification is on).
    private var sourceImages: [NSImage?] = []
    private var smallIcons: [CGImage?] = [], largeIcons: [CGImage?] = []
    private var renderedScale: CGFloat = 0

    /// The picture handed to Core Animation for an icon shown `px` pixels wide: the icon's largest
    /// picture up to 256 px, which the layer's trilinear filter scales down on the GPU, the way the
    /// real Dock draws. Measured on LanView against the real Sequoia Dock: this matches its icons
    /// (edges included) far better than scaling them ourselves, and 256 px matches as well as 1024.
    private static func crisp(_ img: NSImage?, px: CGFloat, scale: CGFloat) -> CGImage? {
        guard let img else { return nil }
        let n = max(1, Int(px.rounded()))
        let biggest = img.representations
            .filter { $0.pixelsWide > 0 && $0.pixelsWide == $0.pixelsHigh && $0.pixelsWide <= 256 }
            .max { $0.pixelsWide < $1.pixelsWide }
        if let r = biggest, r.pixelsWide >= n {
            let one = NSImage(size: NSSize(width: r.pixelsWide, height: r.pixelsWide))
            one.addRepresentation(r)
            if let c = cgImage(one, px: CGFloat(r.pixelsWide)) { return c }
        }
        // No bitmap that big (drawn pictures, such as minimized-window tiles): draw one.
        return drawn(img, px: CGFloat(max(256, n)))
    }

    private static func drawn(_ img: NSImage?, px: CGFloat) -> CGImage? {
        guard let img else { return nil }
        let n = max(1, Int(px.rounded()))
        guard let ctx = CGContext(data: nil, width: n, height: n, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        else { return cgImage(img, px: px) }
        ctx.interpolationQuality = .high
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
        NSGraphicsContext.current?.imageInterpolation = .high
        img.draw(in: NSRect(x: 0, y: 0, width: n, height: n), from: .zero, operation: .copy, fraction: 1,
                 respectFlipped: false, hints: [.interpolation: NSImageInterpolation.high.rawValue])
        NSGraphicsContext.restoreGraphicsState()
        return ctx.makeImage()
    }

    /// Renders the icons for the screen this dock is on (1× LanView screens get 1× bitmaps,
    /// Retina screens 2×). Runs again if the dock moves to a screen with a different scale.
    private func renderIcons() {
        let scale = window?.backingScaleFactor ?? NSScreen.screens.map(\.backingScaleFactor).max() ?? 2
        guard scale != renderedScale else { return }
        renderedScale = scale
        smallIcons = sourceImages.map { DockContentView.crisp($0, px: icon * scale, scale: scale) }
        largeIcons = sourceImages.map { mag > 1 ? DockContentView.crisp($0, px: icon * mag * scale, scale: scale) : nil }
        for idx in iconLayers.indices { iconLayers[idx]?.contentsScale = scale }
        for b in badges { b?.sublayers?.forEach { $0.contentsScale = scale } }
        applyIconContents()
    }

    /// The exact-size bitmap at rest; the large one once an icon is magnified past its resting size.
    private func applyIconContents() {
        CATransaction.begin(); CATransaction.setDisableActions(true)
        for idx in iconLayers.indices {
            guard let l = iconLayers[idx], idx < smallIcons.count else { continue }
            let big = mag > 1 && max(l.bounds.width, l.bounds.height) > icon + 0.5
            let want = (big ? largeIcons[idx] : nil) ?? smallIcons[idx]
            if (l.contents as CFTypeRef?) !== want { l.contents = want }
        }
        CATransaction.commit()
    }

    /// Once the dock is in its window (or its window changes screen), render the icons for that
    /// screen and lay them out again, so they snap to its pixels; the first layout ran before there
    /// was a window to align to.
    private func fitToScreen() {
        guard window != nil else { return }
        renderIcons()
        layoutTiles(animated: false)
    }
    override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); fitToScreen() }
    override func viewDidChangeBackingProperties() { super.viewDidChangeBackingProperties(); fitToScreen() }
    private var indicators: [CALayer?] = []
    private var separators: [CALayer?] = []
    private var badges: [CALayer?] = []

    let icon: CGFloat
    let insetTop: CGFloat           // shelf end → first tile, along the dock
    let insetBottom: CGFloat        // last tile → shelf end
    let hpad: CGFloat               // shelf edge → icon, across the dock (the indicator sits in here)
    let baseWidth: CGFloat          // shelf thickness
    private let alongLength: CGFloat
    private let mag: CGFloat
    private let range: CGFloat
    private var tops: [CGFloat] = []
    private var lens: [CGFloat] = []
    private var baseLens: [CGFloat] = []
    private var collapsed: Int?      // an item dragged out of the dock: its slot closes up
    private(set) var hoverA: CGFloat?
    private(set) var hoverIndex: Int?
    private var pressed: Int?
    private var dropTarget: Int?
    private var pressPoint: NSPoint?
    private var dragged: Int?
    private var spans: [(lo: CGFloat, hi: CGFloat)] = []

    init(items: [DockItem], config: DockConfig, maxLength: CGFloat) {
        self.items = items
        self.config = config
        // Proportions measured from the real macOS Dock (32 pt tiles).
        func slot(_ it: DockItem, _ i: CGFloat) -> CGFloat {
            let g = max(2, i / 16)
            switch it.kind {
            // Big Sur on: a point tighter, measured against the real Sequoia Dock (Trash 1 px closer).
            case .separator: return i / 2 - (config.style == .bigSur ? 1.5 : 0.5)
            case .smallSpacer: return (i + g) / 2
            default: return i + g
            }
        }
        func length(_ i: CGFloat) -> CGFloat { items.reduce(0) { $0 + slot($1, i) } }
        // Shelf ends and sides, re-measured pixel by pixel against the real Sequoia Dock at 30 pt on a
        // non-Retina screen (where a point is a whole pixel): 43 pt thick, ~4.2 pt above the first icon
        // and ~3.2 pt below the last.
        // Re-checked with icons aligned pixel for pixel (Light and Dark Mode, 30 pt, measured mid-shelf):
        // the Sequoia shelf reaches a point further below the last icon.
        let big = config.style == .bigSur
        let topFor = { (i: CGFloat) in max(2.5, i * 0.138) }
        let bottomFor = { (i: CGFloat) in max(1, i * 0.107) + (big ? i / 30 : 0) }
        var i = min(max(config.iconSize, 16), 128)
        while length(i) + topFor(i) + bottomFor(i) > maxLength && i > 16 { i -= 1 }
        icon = i
        insetTop = topFor(i)
        insetBottom = bottomFor(i)
        hpad = max(6, (i * 0.2167 * 2).rounded() / 2)   // half points, so the shelf stays whole-pixel on Retina
        baseWidth = i + 2 * hpad
        mag = config.magnify ? max(config.largeSize / i, 1) : 1
        range = i * 2.4

        let extra = (mag - 1) * range
        let along = min(length(i) + insetTop + insetBottom + extra, maxLength)
        let across = baseWidth + (mag - 1) * i
        alongLength = along
        super.init(frame: config.edge == .bottom ? NSRect(x: 0, y: 0, width: along, height: across)
                                                  : NSRect(x: 0, y: 0, width: across, height: along))
        wantsLayer = true
        addSubview(glass)
        tiles.frame = bounds
        tiles.layer = CALayer()
        tiles.wantsLayer = true
        addSubview(tiles)
        glass.style = config.style

        baseLens = items.map { slot($0, i) }
        computeSlots()

        for it in items {
            sourceImages.append(it.isTile ? image(for: it) : nil)
            if it.isTile {
                let l = CALayer()
                l.contentsGravity = .resizeAspect
                l.minificationFilter = .trilinear
                tiles.layer!.addSublayer(l)
                iconLayers.append(l)
            } else { iconLayers.append(nil) }

            if it.kind == .separator {
                let s = CALayer()
                let darkMode = NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
                if config.style == .bigSur && darkMode {
                    // Measured on the real Sequoia Dock: the line brightens the glass behind it rather than
                    // laying grey on top. Plus-lighter with 28% white lands within ~6 levels of it.
                    s.backgroundColor = NSColor(white: 1, alpha: 0.28).cgColor
                    s.compositingFilter = "plusL"
                } else if config.style == .bigSur {
                    // Light Mode: it darkens the glass instead, taking off 69 / 52 / 50 levels (R / G / B).
                    // Colour found by measuring the result on screen (how plus-darker lands over the glass
                    // isn't a simple formula), checked against the real divider on LanView.
                    s.backgroundColor = NSColor(srgbRed: 0.17, green: 0.16, blue: 0.185, alpha: 0.27).cgColor
                    s.compositingFilter = "plusD"
                } else {
                    s.backgroundColor = NSColor.labelColor.withAlphaComponent(0.25).cgColor
                }
                tiles.layer!.addSublayer(s)
                separators.append(s)
            } else { separators.append(nil) }

            if let b = it.badge {
                let bl = makeBadge(b, icon: i)
                tiles.layer!.addSublayer(bl)
                badges.append(bl)
            } else { badges.append(nil) }

            if config.showIndicators, it.kind == .app, it.running != nil {
                let ind = makeIndicator()
                tiles.layer!.addSublayer(ind)
                indicators.append(ind)
            } else { indicators.append(nil) }
        }
        renderIcons()
        registerForDraggedTypes([.fileURL])
        layoutTiles(animated: false)
    }
    required init?(coder: NSCoder) { fatalError() }

    // MARK: geometry

    private func rect(a0: CGFloat, a1: CGFloat, c0: CGFloat, c1: CGFloat) -> NSRect {
        switch config.edge {
        case .left: return NSRect(x: c0, y: a0, width: c1 - c0, height: a1 - a0)
        case .right: return NSRect(x: bounds.width - c1, y: a0, width: c1 - c0, height: a1 - a0)
        case .bottom: return NSRect(x: alongLength - a1, y: c0, width: a1 - a0, height: c1 - c0)
        }
    }
    /// Big Sur on, the real Dock sits its icons a point further from the screen edge than the
    /// shelf's centre (measured on LanView in Light and Dark Mode: 8 px in on the edge side, 5 px on the other).
    var iconLift: CGFloat { config.style == .bigSur ? 1 : 0 }
    private func point(a: CGFloat, c: CGFloat) -> CGPoint { rect(a0: a, a1: a, c0: c, c1: c).origin }
    private func along(_ p: NSPoint) -> CGFloat { config.edge == .bottom ? alongLength - p.x : p.y }

    private func scale(_ a: CGFloat) -> CGFloat {
        guard let m = hoverA, mag > 1 else { return 1 }
        let u = min(abs(a - m) / range, 1)
        return 1 + (mag - 1) * (cos(.pi * u) + 1) / 2
    }
    private func warp(_ a: CGFloat) -> CGFloat {
        guard let m = hoverA, mag > 1 else { return a }
        let d = a - m, ad = abs(d), u = min(ad / range, 1)
        let grow = (mag - 1) * range / 2 * (u + sin(.pi * u) / .pi)
        return m + (d < 0 ? -1 : 1) * (ad + grow)
    }

    /// Lays the slots out from the middle, so the dock shrinks evenly from both ends when one closes up.
    private func computeSlots() {
        lens = baseLens.indices.map { $0 == collapsed ? 0 : baseLens[$0] }
        let total = lens.reduce(0, +)
        var a = alongLength / 2 + (total + insetTop + insetBottom) / 2 - insetTop
        tops = lens.map { l in defer { a -= l }; return a }
    }

    func layoutTiles(animated: Bool) {
        computeSlots()
        CATransaction.begin()
        if animated { CATransaction.setAnimationDuration(0.15) } else { CATransaction.setDisableActions(true) }
        spans = []
        for idx in items.indices {
            let hi = warp(tops[idx]), lo = warp(tops[idx] - lens[idx])
            let center = (hi + lo) / 2
            let size = icon * scale(tops[idx] - lens[idx] / 2)
            spans.append((lo, hi))
            if let l = iconLayers[idx] {
                if abs(size - icon) < 0.01, window != nil, renderedScale > 0 {
                    // At rest: exactly the bitmap's size, on whole pixels, so it lands 1:1 on the screen.
                    let side = (icon * renderedScale).rounded() / renderedScale
                    let c0 = ((hpad + iconLift) * renderedScale).rounded(.up) / renderedScale
                    let f = rect(a0: center - side / 2, a1: center + side / 2, c0: c0, c1: c0 + side)
                    l.frame = NSRect(origin: backingAlignedRect(f, options: .alignAllEdgesNearest).origin,
                                     size: NSSize(width: side, height: side))
                } else {
                    l.frame = rect(a0: center - size / 2, a1: center + size / 2, c0: hpad + iconLift, c1: hpad + iconLift + size)
                }
                if let b = badges[idx] {
                    // Top-right corner of the icon, overlapping it like the Dock's badge.
                    let s = size / icon
                    b.transform = CATransform3DMakeScale(s, s, 1)
                    // Sequoia: the badge's right edge lines up with the icon's (measured on LanView).
                    let inX: CGFloat = config.style == .bigSur ? 0.5 : 0.3
                    b.position = CGPoint(x: l.frame.maxX - b.bounds.width * s * inX, y: l.frame.maxY - b.bounds.height * s * 0.3)
                }
                l.opacity = pressed == idx ? 0.6 : 1
                l.transform = dropTarget == idx ? CATransform3DMakeScale(1.12, 1.12, 1) : CATransform3DIdentity
            }
            if let sep = separators[idx] {
                // Big Sur on: as long as an icon is wide less a pixel, crisp ends (measured on Sequoia).
                let w = config.style == .bigSur ? icon - 1 : baseWidth * 0.55, a = (center - 0.5).rounded()
                sep.frame = rect(a0: a, a1: a + 1, c0: (baseWidth - w) / 2, c1: (baseWidth + w) / 2)
            }
            if let ind = indicators[idx] {
                if config.style == .bigSur {
                    // Measured on the real Sequoia Dock: 4.5 pt in from the shelf's outer edge (about 2 pt
                    // short of the icon), centred on it, and snapped so its edges sit on whole pixels.
                    let px = window?.backingScaleFactor ?? 2
                    let p = point(a: center, c: hpad * 0.69)
                    let o = CGPoint(x: ((p.x - ind.bounds.width / 2) * px).rounded() / px,
                                    y: ((p.y - ind.bounds.height / 2) * px).rounded() / px)
                    ind.position = CGPoint(x: o.x + ind.bounds.width / 2, y: o.y + ind.bounds.height / 2)
                } else {
                    ind.position = point(a: center, c: hpad / 2)
                }
            }
        }
        if mag > 1 { applyIconContents() }
        let hi = warp(tops.first ?? 0) + insetTop
        let lo = warp((tops.last ?? 0) - (lens.last ?? 0)) - insetBottom
        let gf = rect(a0: lo, a1: hi, c0: 0, c1: baseWidth)
        glassTarget = gf
        if animated {
            NSAnimationContext.runAnimationGroup { ctx in ctx.duration = 0.15; glass.animator().frame = gf }
        } else {
            glass.frame = gf
        }
        switch config.style {
        case .tahoe: glass.radius = min(baseWidth * 0.42, 30)
        case .bigSur: glass.radius = min(baseWidth * 0.3, 18)
        case .yosemite: glass.radius = 5
        case .leopard: glass.radius = 7
        default: glass.radius = 11
        }
        CATransaction.commit()
        panel?.glassChanged(animated: animated)
    }

    /// The red badge macOS draws on an app's tile (unread counts, updates…).
    private func makeBadge(_ text: String, icon i: CGFloat) -> CALayer {
        let h = max(12, (i * 0.4).rounded())
        let big = config.style == .bigSur
        let size = h * (big ? 0.58 : 0.62)   // Sequoia: a 5 px tall "1" on a 12 px badge
        let t = CATextLayer()
        t.string = text
        t.font = NSFont.systemFont(ofSize: size, weight: .medium)
        t.fontSize = size
        t.foregroundColor = NSColor.white.cgColor
        t.alignmentMode = .center
        t.contentsScale = NSScreen.screens.map(\.backingScaleFactor).max() ?? 2
        let textW = (text as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: size, weight: .medium)]).width
        let w = max(h, textW + h * 0.5)
        let bg = CALayer()
        bg.bounds = CGRect(x: 0, y: 0, width: w, height: h)
        bg.cornerRadius = h / 2
        if big {
            // The real Sequoia badge measures 244/87/71 in Dark Mode and 247/90/75 in Light on LanView.
            // Colours drawn in the dock come out with their mid-tones lifted (measured: 64 → 91, 128 → 148),
            // so these are the values that land on those.
            let dark = NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            bg.backgroundColor = dark ? NSColor(srgbRed: 238 / 255, green: 61 / 255, blue: 50 / 255, alpha: 1).cgColor
                                      : NSColor(srgbRed: 242 / 255, green: 63 / 255, blue: 53 / 255, alpha: 1).cgColor
        } else {
            bg.backgroundColor = NSColor(calibratedRed: 1, green: 0.23, blue: 0.19, alpha: 1).cgColor
            bg.shadowOpacity = 0.25; bg.shadowRadius = 1; bg.shadowOffset = CGSize(width: 0, height: -0.5)
        }
        // Text on whole pixels (the real badge's digits are crisp), at the screen's own scale.
        let px = NSScreen.screens.map(\.backingScaleFactor).min() ?? 1
        let snap = { (v: CGFloat) in (v * px).rounded() / px }
        let lineH = size * 1.2
        t.frame = CGRect(x: snap((w - textW) / 2), y: snap((h - lineH) / 2), width: ceil(textW) + 1, height: lineH)
        bg.addSublayer(t)
        return bg
    }

    private func makeIndicator() -> CALayer {
        switch config.style {
        case .tiger:
            let s: CGFloat = 7
            let tri = CAShapeLayer()
            tri.bounds = CGRect(x: 0, y: 0, width: s, height: s)
            let p = CGMutablePath()
            switch config.edge {
            case .left: p.move(to: CGPoint(x: 1, y: 0)); p.addLine(to: CGPoint(x: s, y: s / 2)); p.addLine(to: CGPoint(x: 1, y: s))
            case .right: p.move(to: CGPoint(x: s - 1, y: 0)); p.addLine(to: CGPoint(x: 0, y: s / 2)); p.addLine(to: CGPoint(x: s - 1, y: s))
            case .bottom: p.move(to: CGPoint(x: 0, y: 1)); p.addLine(to: CGPoint(x: s, y: 1)); p.addLine(to: CGPoint(x: s / 2, y: s))
            }
            p.closeSubpath()
            tri.path = p
            tri.fillColor = NSColor(white: 0, alpha: 0.8).cgColor
            return tri
        case .leopard:
            let l = CALayer()
            l.bounds = CGRect(x: 0, y: 0, width: 5, height: 5)
            l.cornerRadius = 2.5
            l.backgroundColor = NSColor(white: 1, alpha: 0.95).cgColor
            l.shadowColor = NSColor(calibratedRed: 0.45, green: 0.8, blue: 1, alpha: 1).cgColor
            l.shadowOpacity = 1; l.shadowRadius = 3.5; l.shadowOffset = .zero
            return l
        case .bigSur:
            let l = CALayer()
            l.bounds = CGRect(x: 0, y: 0, width: 3, height: 3)
            l.cornerRadius = 1.5
            let dark = NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            // Measured on LanView: the real dot brightens the glass in Dark Mode (plus-lighter, +123 levels at
            // its centre) and darkens it in Light Mode (plus-darker, an even 127 levels off), not grey on top.
            l.backgroundColor = NSColor(white: dark ? 1 : 0, alpha: dark ? 0.48 : 0.5).cgColor
            l.compositingFilter = dark ? "plusL" : "plusD"
            return l
        default:
            let s: CGFloat = config.style == .yosemite ? 5 : 4
            let l = CALayer()
            l.bounds = CGRect(x: 0, y: 0, width: s, height: s)
            l.cornerRadius = s / 2
            l.backgroundColor = NSColor.labelColor.withAlphaComponent(0.75).cgColor
            return l
        }
    }

    private func index(at p: NSPoint) -> Int? {
        let a = along(p)
        guard let i = spans.firstIndex(where: { $0.lo <= a && a < $0.hi }), items[i].isTile else { return nil }
        return i
    }

    private func viewRect(of i: Int) -> NSRect {
        iconLayers[i]?.frame ?? rect(a0: spans[i].lo, a1: spans[i].hi, c0: 0, c1: baseWidth)
    }

    func screenRect(of i: Int) -> NSRect {
        let r = viewRect(of: i)
        return window?.convertToScreen(convert(r, to: nil)) ?? r
    }

    // MARK: pointer

    override func updateTrackingAreas() {
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .cursorUpdate, .activeAlways, .inVisibleRect],
                                       owner: self))
    }

    /// True while the divider is being dragged. Static, because each size step rebuilds the dock
    /// with a new view, and that view must keep showing the resize pointer too.
    private static var resizing = false
    /// Whether the pointer is showing the resize pointer, so leaving the divider needs a slightly
    /// bigger move than reaching it: no flicker when the pointer rests right on the area's edge.
    private var onDivider = false

    /// One place that picks the pointer, used on every move and whenever macOS asks for an update,
    /// so AppKit's own cursor updates can't swap in the arrow behind our back.
    private func updateCursor(_ p: NSPoint) {
        let divider = DockContentView.resizing
            || (Settings.resizeByDragging && dividerIndex(at: p, extra: onDivider ? 1.5 : 0) != nil)
        onDivider = divider
        (divider ? DockContentView.dividerCursor(config.edge) : NSCursor.arrow).set()
    }
    override func cursorUpdate(with e: NSEvent) { updateCursor(convert(e.locationInWindow, from: nil)) }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    private func track(_ p: NSPoint) {
        let entering = hoverA == nil
        let lo = (tops.last ?? 0) - (lens.last ?? 0), hi = tops.first ?? 0
        hoverA = min(max(along(p), lo), hi)
        layoutTiles(animated: entering && mag > 1)
        updateCursor(p)
        if DockContentView.resizing { return }
        let i = index(at: p)
        if i != hoverIndex {
            hoverIndex = i
            if let i { panel?.showLabel(items[i].name, at: screenRect(of: i)) } else { panel?.hideLabel() }
        }
    }
    private func untrack() {
        hoverA = nil; hoverIndex = nil; pressed = nil
        layoutTiles(animated: mag > 1)
        panel?.hideLabel()
        window?.invalidateShadow()
    }

    override func mouseMoved(with e: NSEvent) { track(convert(e.locationInWindow, from: nil)) }
    override func mouseEntered(with e: NSEvent) { track(convert(e.locationInWindow, from: nil)) }
    override func mouseExited(with e: NSEvent) { if panel?.menuOpen != true { untrack() } }

    /// The pointer the real Dock shows over its divider. Dock.app ships it as its own images:
    /// `resizecursor` (↕, bottom dock) and `resizecursorv` (↔, side docks). They are only read,
    /// never changed. If they're missing, fall back to the closest system pointer.
    private static var dockCursors: [Bool: NSCursor] = [:]
    static func dividerCursor(_ edge: Edge) -> NSCursor {
        let vertical = edge != .bottom
        if let c = dockCursors[vertical] { return c }
        let dir = "/System/Library/CoreServices/Dock.app/Contents/Resources/"
        let name = vertical ? "resizecursorv" : "resizecursor"
        var cursor: NSCursor
        if let one = NSImage(contentsOfFile: dir + name + ".png") {
            let img = NSImage(size: one.size)
            for file in [name + ".png", name + "@2x.png"] {
                if let rep = NSImageRep(contentsOfFile: dir + file) { rep.size = one.size; img.addRepresentation(rep) }
            }
            cursor = NSCursor(image: img, hotSpot: NSPoint(x: one.size.width / 2, y: one.size.height / 2))
        } else if #available(macOS 15, *) {
            cursor = NSCursor.frameResize(position: vertical ? .right : .top, directions: .all)
        } else {
            cursor = vertical ? .resizeLeftRight : .resizeUpDown
        }
        dockCursors[vertical] = cursor
        return cursor
    }

    /// The divider under the pointer, which resizes the dock when dragged. It is measured from the
    /// icons as they are drawn right now, so it shrinks with a smaller dock and never reaches into an
    /// icon: towards the apps it covers the gap up to the nearest app icon's edge; towards the Trash,
    /// 80% of the gap, so it leans towards the apps like the real Dock's. Across the dock it is the
    /// line's own length plus a hair. It never grows past its size on a 37 pt dock, however big the
    /// dock or its magnification gets.
    private func dividerIndex(at p: NSPoint, extra: CGFloat = 0) -> Int? {
        // Along the dock, earlier items (the apps) sit at larger `along` values.
        func range(_ f: NSRect) -> (lo: CGFloat, hi: CGFloat) {
            config.edge == .bottom ? (alongLength - f.maxX, alongLength - f.minX) : (f.minY, f.maxY)
        }
        let r = DockContentView.dividerCap
        let a = along(p), slack = min(max(1, config.iconSize / 17), r.slack)
        return separators.indices.first { i in
            guard let line = separators[i]?.frame else { return false }
            let across = config.edge == .bottom ? (p.y, line.midY, line.height) : (p.x, line.midX, line.width)
            guard abs(across.0 - across.1) <= min(across.2 / 2 + slack, r.halfAcross) + extra else { return false }
            let l = range(line)
            let appIcon = iconLayers[..<i].last { $0 != nil } ?? nil
            let trashIcon = iconLayers[(i + 1)...].first { $0 != nil } ?? nil
            let appGap = appIcon.map { max(0, range($0.frame).lo - l.hi) } ?? 2
            let trashGap = trashIcon.map { max(0, l.lo - range($0.frame).hi) } ?? 2
            // `extra` only ever widens into the gap, never into the icons beside it.
            let top = l.hi + min(appGap, r.appSide + extra)
            let bottom = l.lo - min(trashGap, min(trashGap * 0.8, r.trashSide) + extra)
            return bottom <= a && a < top
        }
    }

    /// The divider's grab area on a 37 pt dock — the most it ever gets. Same spacing as `slot` and
    /// `hpad` in init: the divider's slot is i/2 - 0.5 wide with the 1 pt line in its middle, each
    /// icon has g/2 of gap beside it, and the line is 55% of the dock's thickness.
    private static let dividerCap: (appSide: CGFloat, trashSide: CGFloat, slack: CGFloat, halfAcross: CGFloat) = {
        let i: CGFloat = 37, g = max(2, i / 16)
        let gap = (i / 2 - 0.5) / 2 - 0.5 + g / 2
        let slack = max(1, i / 17)
        let line = (i + 2 * max(6, i * 0.1875)) * 0.55
        return (gap, gap * 0.8, slack, line / 2 + slack)
    }()

    override func mouseDown(with e: NSEvent) {
        let p = convert(e.locationInWindow, from: nil)
        if Settings.resizeByDragging, dividerIndex(at: p, extra: onDivider ? 1.5 : 0) != nil { resizeLoop(e); return }
        pressed = index(at: p)
        pressPoint = p
        layoutTiles(animated: false)
    }

    /// Drag the divider like on the real Dock: away from the screen edge to make icons bigger.
    private func resizeLoop(_ start: NSEvent) {
        guard let panel, let window else { return }
        let origin = NSEvent.mouseLocation
        let startSize = icon
        var size = startSize
        panel.menuOpen = true   // keep it shown while resizing
        DockContentView.resizing = true
        let cursor = DockContentView.dividerCursor(config.edge)
        cursor.set()
        defer {
            DockContentView.resizing = false
            // Back to whatever is under the pointer now, in whichever view the dock has become.
            if let v = panel.contentView as? DockContentView, let w = v.window {
                v.updateCursor(v.convert(w.mouseLocationOutsideOfEventStream, from: nil))
            }
        }
        while let e = window.nextEvent(matching: [.leftMouseDragged, .leftMouseUp]) {
            let m = NSEvent.mouseLocation
            let d: CGFloat
            switch config.edge {
            case .left: d = m.x - origin.x
            case .right: d = origin.x - m.x
            case .bottom: d = m.y - origin.y
            }
            let n = min(max((startSize + d).rounded(), 16), 128)
            if n != size { size = n; panel.previewSize(n) }
            cursor.set()   // the rebuilt dock is a new view; keep the resize pointer throughout
            if e.type == .leftMouseUp { break }
        }
        panel.menuOpen = false
        guard size != startSize else { return }
        if Settings.mirror {
            DockControl.setSize(size)   // the real Dock resizes too, exactly like dragging its divider
        } else {
            UserDefaults.standard.set(false, forKey: "matchDock")
            UserDefaults.standard.set(Double(size), forKey: "iconSize")
        }
    }

    override func mouseDragged(with e: NSEvent) {
        let p = convert(e.locationInWindow, from: nil)
        guard let i = pressed, let start = pressPoint, hypot(p.x - start.x, p.y - start.y) > 6,
              let url = items[i].url, let l = iconLayers[i] else { return }
        pressed = nil
        dragged = i
        let item = NSDraggingItem(pasteboardWriter: url as NSURL)
        item.setDraggingFrame(l.frame, contents: image(for: items[i]))
        l.opacity = 0      // the Dock leaves an empty space where the icon was
        hoverA = nil
        panel?.hideLabel()
        panel?.menuOpen = true
        beginDraggingSession(with: [item], event: e, source: self)
    }

    func draggingSession(_ s: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        []   // the icon is only dragged out of the Dock, never copied or moved anywhere
    }

    /// Like the Dock: the space stays open while the icon is over the dock; once it's fully outside,
    /// the dock closes up around the remaining icons. Only for items that can be removed.
    func draggingSession(_ s: NSDraggingSession, movedTo p: NSPoint) {
        guard let i = dragged, items[i].pinned != nil, let w = window else { return }
        let shelf = w.convertToScreen(convert(glass.frame, to: nil))
        let outside = !shelf.insetBy(dx: -4, dy: -4).contains(p)
        let want = outside ? i : nil
        if want != collapsed { collapsed = want; layoutTiles(animated: true) }
    }

    func draggingSession(_ s: NSDraggingSession, endedAt p: NSPoint, operation: NSDragOperation) {
        panel?.menuOpen = false
        defer { dragged = nil; layoutTiles(animated: false) }
        guard let i = dragged else { return }
        let removing = collapsed == i
        if !removing { iconLayers[i]?.opacity = 1; collapsed = nil }
        // Dropped well away from the dock: remove it, with the Dock's "poof".
        guard removing, let key = items[i].pinned, let url = items[i].url else { return }
        NSAnimationEffect.poof.show(centeredAt: p, size: NSSize(width: 48, height: 48))
        DockControl.remove(url, from: key)
    }

    override func mouseUp(with e: NSEvent) {
        let i = index(at: convert(e.locationInWindow, from: nil))
        let was = pressed
        pressed = nil
        layoutTiles(animated: false)
        if let i, i == was { activate(i) }
    }

    // MARK: actions

    private func activate(_ i: Int) {
        let item = items[i]
        guard let url = item.url else { return }
        switch item.kind {
        case .app:
            let cfg = NSWorkspace.OpenConfiguration()
            cfg.activates = true
            NSWorkspace.shared.openApplication(at: url, configuration: cfg) { _, _ in }
            if item.running == nil && config.launchAnim { bounce(i) }
        case .file, .link, .trash:
            NSWorkspace.shared.open(url)
        case .window:
            if let w = item.window { AXUIElementSetAttributeValue(w, kAXMinimizedAttribute as CFString, kCFBooleanFalse) }
            item.running?.activate()
        case .folder:
            showStack(i)
        default:
            break
        }
    }

    /// The Dock's launch bounce, away from the screen edge.
    private func bounce(_ i: Int) {
        guard let l = iconLayers[i] else { return }
        let a = CAKeyframeAnimation(keyPath: config.edge == .bottom ? "transform.translation.y" : "transform.translation.x")
        let h = icon * 0.45 * (config.edge == .right ? -1 : 1)
        a.values = [0, h, 0, h * 0.6, 0, h, 0]
        a.keyTimes = [0, 0.15, 0.32, 0.45, 0.6, 0.78, 1]
        a.duration = 1.6
        a.timingFunctions = Array(repeating: CAMediaTimingFunction(name: .easeInEaseOut), count: 6)
        l.add(a, forKey: "bounce")
    }

    private func showStack(_ i: Int) {
        let item = items[i]
        let menu = NSMenu()
        let contents = folderContents(item.url!, arrangement: item.arrangement)
        for u in contents.prefix(60) {
            let mi = NSMenuItem(title: displayName(u), action: #selector(openURL(_:)), keyEquivalent: "")
            mi.target = self
            mi.representedObject = u
            let img = NSWorkspace.shared.icon(forFile: u.path)
            img.size = NSSize(width: 16, height: 16)
            mi.image = img
            menu.addItem(mi)
        }
        if contents.isEmpty { let e = NSMenuItem(title: "No items", action: nil, keyEquivalent: ""); e.isEnabled = false; menu.addItem(e) }
        menu.addItem(.separator())
        let open = NSMenuItem(title: "Open in Finder", action: #selector(openURL(_:)), keyEquivalent: "")
        open.target = self; open.representedObject = item.url
        menu.addItem(open)
        popUp(menu, at: i)
    }

    private func popUp(_ menu: NSMenu, at i: Int) {
        panel?.menuOpen = true
        panel?.hideLabel()
        let r = viewRect(of: i)
        let p: NSPoint
        switch config.edge {
        case .left: p = NSPoint(x: r.maxX + 6, y: r.maxY)
        case .right: p = NSPoint(x: r.minX - 6 - menu.size.width, y: r.maxY)
        case .bottom: p = NSPoint(x: r.midX - menu.size.width / 2, y: r.maxY + 6 + menu.size.height)
        }
        menu.popUp(positioning: nil, at: p, in: self)
        panel?.menuOpen = false
        if let w = window, !w.frame.contains(NSEvent.mouseLocation) { untrack() }
    }

    override func rightMouseDown(with e: NSEvent) {
        let p = convert(e.locationInWindow, from: nil)
        if let d = dividerIndex(at: p) { popUp(dockMenu(), at: d); return }
        guard let i = index(at: p), let url = items[i].url else { return }
        let item = items[i]
        let menu = NSMenu()
        menu.autoenablesItems = false
        @discardableResult
        func add(_ title: String, _ sel: Selector?, _ obj: Any? = nil, to m: NSMenu? = nil, on: Bool = false) -> NSMenuItem {
            let mi = NSMenuItem(title: title, action: sel, keyEquivalent: "")
            mi.target = self; mi.representedObject = obj ?? i
            mi.state = on ? .on : .off
            (m ?? menu).addItem(mi)
            return mi
        }
        func submenu(_ title: String) -> NSMenu {
            let sub = NSMenu(); sub.autoenablesItems = false
            let mi = NSMenuItem(title: title, action: nil, keyEquivalent: ""); mi.submenu = sub
            menu.addItem(mi)
            return sub
        }
        switch item.kind {
        case .app:
            if let app = item.running {
                let wins = DockAX.windows(of: app.processIdentifier)
                for w in wins {
                    let mi = add(w.title, #selector(focusWindow(_:)), [app.processIdentifier, w.element] as [Any])
                    mi.state = w.minimized ? .mixed : (w.main && app.isActive ? .on : .off)
                }
                if !wins.isEmpty { menu.addItem(.separator()) }
            }
            let opts = submenu("Options")
            add("Keep in Dock", #selector(toggleKeep(_:)), to: opts, on: item.pinned == "persistent-apps")
            let login = DockControl.loginItemPaths().contains(url.standardizedFileURL.path)
            add("Open at Login", #selector(toggleLogin(_:)), [url, !login] as [Any], to: opts, on: login)
            add("Show in Finder", #selector(reveal(_:)), url, to: opts)
            menu.addItem(.separator())
            if let app = item.running {
                add("Show All Windows", #selector(showAllWindows(_:)))
                add(app.isHidden ? "Show" : "Hide", #selector(toggleHide(_:)))
                add("Quit", #selector(quit(_:)))
                let force = add("Force Quit", #selector(forceQuit(_:)))
                force.isAlternate = true
                force.keyEquivalentModifierMask = .option
            } else {
                add("Open", #selector(openIndex(_:)))
            }
        case .folder:
            let sort = submenu("Sort by")
            for (t, v) in [("Name", 1), ("Date Added", 2), ("Date Modified", 3), ("Date Created", 4), ("Kind", 5)] {
                add(t, #selector(folderOption(_:)), [url, "arrangement", v] as [Any], to: sort, on: item.arrangement == v)
            }
            let disp = submenu("Display as")
            add("Folder", #selector(folderOption(_:)), [url, "displayas", 1] as [Any], to: disp, on: item.showAsFolder)
            add("Stack", #selector(folderOption(_:)), [url, "displayas", 0] as [Any], to: disp, on: !item.showAsFolder)
            let view = submenu("View content as")
            for (t, v) in [("Fan", 1), ("Grid", 2), ("List", 3), ("Automatic", 0)] {
                add(t, #selector(folderOption(_:)), [url, "showas", v] as [Any], to: view, on: item.showAs == v)
            }
            let opts = submenu("Options")
            add("Remove from Dock", #selector(removeItem(_:)), to: opts)
            add("Show in Finder", #selector(reveal(_:)), url, to: opts)
            menu.addItem(.separator())
            add("Open “\(item.name)”", #selector(openURL(_:)), url)
        case .file, .link:
            let opts = submenu("Options")
            add("Remove from Dock", #selector(removeItem(_:)), to: opts)
            if item.kind == .file { add("Show in Finder", #selector(reveal(_:)), url, to: opts) }
            menu.addItem(.separator())
            add("Open", #selector(openURL(_:)), url)
        case .window:
            add("Show", #selector(openIndex(_:)))
        case .trash:
            add("Open", #selector(openURL(_:)), url)
            if DockPrefs.trashFull {
                menu.addItem(.separator())
                add("Empty Trash", #selector(emptyTrash(_:)))
            }
        default: return
        }
        popUp(menu, at: i)
    }

    /// The menu of the Dock's divider: the Dock's own settings.
    private func dockMenu() -> NSMenu {
        DockPrefs.sync()
        let menu = NSMenu()
        menu.autoenablesItems = false
        func add(_ title: String, _ sel: Selector, _ obj: Any?, to m: NSMenu, on: Bool = false) {
            let mi = NSMenuItem(title: title, action: sel, keyEquivalent: "")
            mi.target = self; mi.representedObject = obj; mi.state = on ? .on : .off
            m.addItem(mi)
        }
        let hiding = DockPrefs.bool("autohide", false)
        add(hiding ? "Turn Hiding Off" : "Turn Hiding On", #selector(dockSetting(_:)), ["autohide", !hiding] as [Any], to: menu)
        let mag = DockPrefs.bool("magnification", false)
        add(mag ? "Turn Magnification Off" : "Turn Magnification On", #selector(dockSetting(_:)), ["magnification", !mag] as [Any], to: menu)
        menu.addItem(.separator())
        let pos = NSMenu(); let posItem = NSMenuItem(title: "Position on Screen", action: nil, keyEquivalent: ""); posItem.submenu = pos
        for e in ["left", "bottom", "right"] { add(e.capitalized, #selector(dockSetting(_:)), ["edge", e] as [Any], to: pos, on: DockPrefs.orientation == e) }
        menu.addItem(posItem)
        let eff = DockPrefs.value("mineffect") as? String ?? "genie"
        let min = NSMenu(); let minItem = NSMenuItem(title: "Minimize Using", action: nil, keyEquivalent: ""); minItem.submenu = min
        add("Genie Effect", #selector(dockSetting(_:)), ["minimize", "genie"] as [Any], to: min, on: eff == "genie")
        add("Scale Effect", #selector(dockSetting(_:)), ["minimize", "scale"] as [Any], to: min, on: eff == "scale")
        menu.addItem(minItem)
        menu.addItem(.separator())
        add("Dock Settings…", #selector(dockSetting(_:)), ["settings", true] as [Any], to: menu)
        return menu
    }

    @objc private func dockSetting(_ s: NSMenuItem) {
        guard let v = s.representedObject as? [Any], let k = v.first as? String else { return }
        switch k {
        case "autohide": DockControl.setAutohide(v[1] as? Bool ?? false)
        case "magnification": DockControl.setMagnification(v[1] as? Bool ?? false)
        case "edge": DockControl.setEdge(v[1] as? String ?? "left")
        case "minimize": DockControl.setMinimize(v[1] as? String ?? "genie")
        default: DockControl.openDockSettings()
        }
    }
    @objc private func focusWindow(_ s: NSMenuItem) {
        guard let v = s.representedObject as? [Any], let pid = v[0] as? pid_t else { return }
        let w = v[1] as! AXUIElement
        AXUIElementSetAttributeValue(w, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
        AXUIElementPerformAction(w, kAXRaiseAction as CFString)
        NSRunningApplication(processIdentifier: pid)?.activate(options: [])
    }
    @objc private func toggleKeep(_ s: NSMenuItem) {
        guard let i = s.representedObject as? Int, let url = items[i].url else { return }
        if items[i].pinned == "persistent-apps" { DockControl.remove(url, from: "persistent-apps") }
        else { DockControl.keep(url, name: items[i].name) }
    }
    @objc private func toggleLogin(_ s: NSMenuItem) {
        guard let v = s.representedObject as? [Any], let url = v[0] as? URL, let on = v[1] as? Bool else { return }
        DockControl.setLogin(url, on)
    }
    @objc private func removeItem(_ s: NSMenuItem) {
        guard let i = s.representedObject as? Int, let url = items[i].url, let key = items[i].pinned else { return }
        DockControl.remove(url, from: key)
    }
    @objc private func folderOption(_ s: NSMenuItem) {
        guard let v = s.representedObject as? [Any], let url = v[0] as? URL, let f = v[1] as? String, let n = v[2] as? Int else { return }
        DockControl.setFolder(url, f, n)
    }
    @objc private func showAllWindows(_ s: NSMenuItem) {
        guard let i = s.representedObject as? Int, let app = items[i].running else { return }
        app.activate(options: [])
        // App Exposé, as the Dock's "Show All Windows" does.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/System/Applications/Mission Control.app/Contents/MacOS/Mission Control")
            p.arguments = ["2"]
            try? p.run()
        }
    }
    @objc private func forceQuit(_ s: NSMenuItem) { if let i = s.representedObject as? Int { items[i].running?.forceTerminate() } }

    @objc private func openIndex(_ s: NSMenuItem) { if let i = s.representedObject as? Int { activate(i) } }
    @objc private func openURL(_ s: NSMenuItem) { if let u = s.representedObject as? URL { NSWorkspace.shared.open(u) } }
    @objc private func reveal(_ s: NSMenuItem) { if let u = s.representedObject as? URL { NSWorkspace.shared.activateFileViewerSelecting([u]) } }
    @objc private func toggleHide(_ s: NSMenuItem) {
        guard let i = s.representedObject as? Int, let app = items[i].running else { return }
        if app.isHidden { app.unhide() } else { app.hide() }
    }
    @objc private func quit(_ s: NSMenuItem) { if let i = s.representedObject as? Int { items[i].running?.terminate() } }
    @objc private func emptyTrash(_ s: NSMenuItem) {
        NSApp.activate(ignoringOtherApps: true)
        let a = NSAlert()
        a.messageText = "Are you sure you want to permanently erase the items in the Trash?"
        a.informativeText = "You can’t undo this action."
        a.addButton(withTitle: "Empty Trash")
        a.addButton(withTitle: "Cancel")
        guard a.runModal() == .alertFirstButtonReturn else { return }
        var err: NSDictionary?
        NSAppleScript(source: "tell application \"Finder\" to empty trash")?.executeAndReturnError(&err)
    }

    // MARK: drag and drop

    private func urls(_ info: NSDraggingInfo) -> [URL] {
        info.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
    }
    private func operation(for i: Int?, _ info: NSDraggingInfo) -> NSDragOperation {
        guard let i else { return [] }
        switch items[i].kind {
        case .app: return .generic
        case .trash: return .delete
        case .folder:
            let dest = items[i].url!
            let sameVolume = urls(info).allSatisfy {
                (try? $0.resourceValues(forKeys: [.volumeIdentifierKey]).volumeIdentifier as? NSObject) ==
                (try? dest.resourceValues(forKeys: [.volumeIdentifierKey]).volumeIdentifier as? NSObject)
            }
            return sameVolume && !NSEvent.modifierFlags.contains(.option) ? .move : .copy
        default: return []
        }
    }
    override func draggingEntered(_ info: NSDraggingInfo) -> NSDragOperation { draggingUpdated(info) }
    override func draggingUpdated(_ info: NSDraggingInfo) -> NSDragOperation {
        let p = convert(info.draggingLocation, from: nil)
        // An icon dragged out of a dock is only ever removed from the Dock: never opened, moved or trashed.
        if info.draggingSource is DockContentView { return [] }
        track(p)
        let i = index(at: p)
        let op = operation(for: i, info).intersection(info.draggingSourceOperationMask)
        let target = op.isEmpty ? nil : i
        if target != dropTarget { dropTarget = target; layoutTiles(animated: true) }
        return op
    }
    override func draggingExited(_ info: NSDraggingInfo?) { dropTarget = nil; untrack() }
    override func performDragOperation(_ info: NSDraggingInfo) -> Bool {
        if info.draggingSource is DockContentView { return false }
        defer { dropTarget = nil; untrack() }
        let p = convert(info.draggingLocation, from: nil)
        guard let i = index(at: p), let target = items[i].url else { return false }
        let files = urls(info)
        guard !files.isEmpty else { return false }
        switch items[i].kind {
        case .app:
            let cfg = NSWorkspace.OpenConfiguration()
            cfg.activates = true
            NSWorkspace.shared.open(files, withApplicationAt: target, configuration: cfg) { _, _ in }
        case .trash:
            NSWorkspace.shared.recycle(files) { _, _ in }
        case .folder:
            let move = operation(for: i, info) == .move
            for f in files {
                var dest = target.appendingPathComponent(f.lastPathComponent)
                var n = 2
                while FileManager.default.fileExists(atPath: dest.path) {
                    let base = f.deletingPathExtension().lastPathComponent, ext = f.pathExtension
                    dest = target.appendingPathComponent(ext.isEmpty ? "\(base) \(n)" : "\(base) \(n).\(ext)"); n += 1
                }
                if move { try? FileManager.default.moveItem(at: f, to: dest) } else { try? FileManager.default.copyItem(at: f, to: dest) }
            }
        default:
            return false
        }
        return true
    }
}

// MARK: - Screens: which screen gets which dock

enum ScreenChoice: String, CaseIterable, Identifiable {
    case auto, left, right, bottom, off
    var id: String { rawValue }
    var title: String {
        switch self {
        case .auto: return "Automatic"
        case .off: return "Off"
        default: return rawValue.capitalized
        }
    }
}

enum Screens {
    static let changed = Notification.Name("EdgeDockScreensChanged")

    /// The screen with the menu bar. It belongs to the real Dock: EdgeDock draws there only while
    /// macOS has moved the real Dock to another screen, and then only a copy on the Dock's side.
    static var main: NSScreen? { NSScreen.screens.first }

    static func displayID(_ s: NSScreen) -> CGDirectDisplayID? {
        (s.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
    }

    /// A stable key per display, so each screen remembers its own choice.
    static func key(_ s: NSScreen) -> String {
        if let id = displayID(s), let u = CGDisplayCreateUUIDFromDisplayID(id)?.takeRetainedValue() {
            return CFUUIDCreateString(nil, u) as String
        }
        return "name:" + s.localizedName
    }

    private static var stored: [String: String] { UserDefaults.standard.dictionary(forKey: "screenDocks") as? [String: String] ?? [:] }

    static func choice(for s: NSScreen) -> ScreenChoice {
        let m = stored
        // Fall back to the name: virtual displays (LanView, Sidecar…) can come back with a new ID.
        return ScreenChoice(rawValue: m[key(s)] ?? m["name:" + s.localizedName] ?? "") ?? .auto
    }

    static func setChoice(_ c: ScreenChoice, for s: NSScreen) {
        var m = stored
        m[key(s)] = c.rawValue
        m["name:" + s.localizedName] = c.rawValue
        UserDefaults.standard.set(m, forKey: "screenDocks")
    }

    /// The display that hosts the real side Dock: the one whose edge is outermost.
    static func realDockScreen() -> NSScreen? {
        let screens = NSScreen.screens
        switch DockPrefs.orientation {
        case "left": return screens.min { $0.frame.minX < $1.frame.minX }
        case "right": return screens.max { $0.frame.maxX < $1.frame.maxX }
        default: return nil
        }
    }

    /// The screen the real Dock has moved to, if it is no longer on the main screen.
    static var dockMovedTo: NSScreen? {
        guard let r = realDockScreen(), r != main else { return nil }
        return r
    }

    /// Where EdgeDock puts a dock on this screen, or nil for none.
    static func edge(for s: NSScreen) -> Edge? {
        let orient = DockPrefs.orientation
        if s == main {
            // The real Dock is on this screen: leave it alone. If macOS moved it to another screen,
            // show a copy where it used to be, unless the user switched that off.
            guard dockMovedTo != nil, choice(for: s) != .off else { return nil }
            return Edge(rawValue: orient)
        }
        let dockEdge = Edge(rawValue: orient)
        let realHere = s == realDockScreen()
        switch choice(for: s) {
        case .off:
            return nil
        case .auto:
            guard orient != "bottom", !realHere else { return nil }
            return dockEdge
        case .left, .right, .bottom:
            let e = Edge(rawValue: choice(for: s).rawValue)!
            if e == .bottom && orient == "bottom" { return nil }   // the real bottom Dock already reaches every screen
            if realHere && e == dockEdge { return nil }            // never stack on top of the real Dock
            return e
        }
    }

    /// Plain words for what happens on a screen, shown in Settings and the menu.
    static func status(for s: NSScreen) -> String {
        if s == main {
            guard let moved = dockMovedTo else { return "Main screen — your real Dock, never touched" }
            if let e = edge(for: s) { return "Copy of your Dock on the \(e.rawValue) — the real one is on “\(moved.localizedName)”" }
            return "No dock — your real Dock is on “\(moved.localizedName)”"
        }
        if let e = edge(for: s) { return "EdgeDock on the \(e.rawValue)" }
        if choice(for: s) == .off { return "No dock" }
        if s == realDockScreen() { return "Your real Dock is here" }
        if DockPrefs.orientation == "bottom" { return "Your bottom Dock already reaches this screen" }
        return "No dock"
    }

    /// True when another display touches this edge, so the pointer can cross it.
    static func sharesEdge(_ s: NSScreen, _ e: Edge) -> Bool {
        let f = s.frame
        return NSScreen.screens.contains { o in
            guard o != s else { return false }
            let g = o.frame
            switch e {
            case .left: return abs(g.maxX - f.minX) < 1 && g.maxY > f.minY && g.minY < f.maxY
            case .right: return abs(g.minX - f.maxX) < 1 && g.maxY > f.minY && g.minY < f.maxY
            case .bottom: return abs(g.maxY - f.minY) < 1 && g.maxX > f.minX && g.minX < f.maxX
            }
        }
    }

    /// Moves screens that sit beyond the main screen on the Dock's side over to the other side,
    /// so macOS puts the Dock back on the main screen. Only runs when the user clicks the button.
    static func bringDockBack() -> String? {
        guard let main else { return "No main screen." }
        let left = DockPrefs.orientation == "left"
        guard left || DockPrefs.orientation == "right" else { return nil }
        let others = NSScreen.screens.filter { $0 != main }
        let beyond = others.filter { left ? $0.frame.minX < main.frame.minX : $0.frame.maxX > main.frame.maxX }
            .sorted { left ? $0.frame.minX > $1.frame.minX : $0.frame.maxX < $1.frame.maxX }   // closest first
        guard !beyond.isEmpty else { return nil }
        let stay = others.filter { !beyond.contains($0) } + [main]
        var cursor = left ? stay.map(\.frame.maxX).max()! : stay.map(\.frame.minX).min()!
        var cfg: CGDisplayConfigRef?
        guard CGBeginDisplayConfiguration(&cfg) == .success else { return "macOS refused to change the arrangement." }
        for s in beyond {
            guard let id = displayID(s) else { continue }
            let b = CGDisplayBounds(id)
            let x = left ? cursor : cursor - b.width
            cursor = left ? cursor + b.width : cursor - b.width
            CGConfigureDisplayOrigin(cfg, id, Int32(x.rounded()), Int32(b.origin.y.rounded()))
        }
        if CGCompleteDisplayConfiguration(cfg, .permanently) != .success {
            return "macOS refused to change the arrangement. Use Displays settings instead."
        }
        return nil
    }

    static func openDisplaySettings() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Displays-Settings.extension")!)
    }
}

// MARK: - Dock panel (one per screen)

/// The soft shadow the real Dock casts on the desktop, in its own click-through window under the
/// dock so the dock's window, and how clicks reach it, stay exactly as they were.
/// Measured around the real Sequoia Dock on LanView (1×, Dark Mode): black at 17%, blurred with
/// σ ≈ 17 pt, no offset; it darkens the wallpaper ~6% right at the edge and is gone ~25 pt out.
final class ShadowPanel: NSPanel {
    static let sigma: CGFloat = 17, strength: CGFloat = 0.17
    static let margin: CGFloat = 52          // 3σ: past this the shadow is invisible
    private let shade = CALayer()
    private var cacheKey = ""

    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false; backgroundColor = .clear; hasShadow = false
        ignoresMouseEvents = true
        level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.dockWindow)))
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        isMovable = false
        let v = PassThroughView()
        v.wantsLayer = true
        contentView = v
        shade.opacity = 0
        v.layer?.addSublayer(shade)
    }

    /// Puts the shadow under `glass` (screen coordinates). The window covers `area` (kept on the
    /// dock's own screen, so nothing spills onto a neighbouring display); only the layer moves.
    func place(glass: NSRect, radius: CGFloat, vertical: Bool, area: NSRect, visible: Bool,
               duration: TimeInterval = 0, timing: CAMediaTimingFunction? = nil) {
        if frame != area { setFrame(area, display: false) }
        let scale = backingScaleFactor
        render(glass.size, radius: radius, vertical: vertical, scale: scale)
        CATransaction.begin()
        if duration > 0 {
            CATransaction.setAnimationDuration(duration)
            if let timing { CATransaction.setAnimationTimingFunction(timing) }
        } else {
            CATransaction.setDisableActions(true)
        }
        shade.frame = glass.insetBy(dx: -Self.margin, dy: -Self.margin).offsetBy(dx: -area.minX, dy: -area.minY)
        shade.opacity = visible ? 1 : 0
        CATransaction.commit()
    }

    /// Draws the shadow once per shelf width and corner; along the dock's length the middle row
    /// just stretches, so growing or magnifying the dock never redraws it.
    private func render(_ size: NSSize, radius r: CGFloat, vertical: Bool, scale: CGFloat) {
        let m = Self.margin
        let across = vertical ? size.width : size.height, long = vertical ? size.height : size.width
        let template = 2 * (r + m) + 2
        let drawnLong = long > template ? template : long
        let key = "\(across) \(drawnLong) \(r) \(scale) \(vertical)"
        guard key != cacheKey else { return }
        cacheKey = key
        let body = vertical ? NSSize(width: across, height: drawnLong) : NSSize(width: drawnLong, height: across)
        let wpx = Int(((body.width + 2 * m) * scale).rounded()), hpx = Int(((body.height + 2 * m) * scale).rounded())
        let shape = CGPath(roundedRect: CGRect(x: m * scale, y: m * scale, width: body.width * scale, height: body.height * scale),
                           cornerWidth: r * scale, cornerHeight: r * scale, transform: nil)
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        let info = CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        guard let src = CGContext(data: nil, width: wpx, height: hpx, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: info),
              let out = CGContext(data: nil, width: wpx, height: hpx, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: info)
        else { return }
        src.setFillColor(NSColor(white: 0, alpha: Self.strength).cgColor)
        src.addPath(shape); src.fillPath()
        guard let solid = src.makeImage(), let blur = CIFilter(name: "CIGaussianBlur") else { return }
        let extent = CGRect(x: 0, y: 0, width: wpx, height: hpx)
        blur.setValue(CIImage(cgImage: solid), forKey: kCIInputImageKey)
        blur.setValue(Self.sigma * scale, forKey: kCIInputRadiusKey)
        guard let blurred = blur.outputImage?.cropped(to: extent),
              let img = Self.ci.createCGImage(blurred, from: extent, format: .BGRA8, colorSpace: space) else { return }
        out.draw(img, in: extent)
        // Nothing under the shelf itself: its glass already matches the real one without it.
        out.setBlendMode(.clear)
        out.addPath(shape); out.fillPath()
        shade.contents = out.makeImage()
        shade.contentsScale = scale
        let H = CGFloat(vertical ? hpx : wpx)
        shade.contentsCenter = long > template
            ? (vertical ? CGRect(x: 0, y: 0.5 - 0.5 / H, width: 1, height: 1 / H)
                        : CGRect(x: 0.5 - 0.5 / H, y: 0, width: 1 / H, height: 1))
            : CGRect(x: 0, y: 0, width: 1, height: 1)
    }
    private static let ci = CIContext(options: [.workingColorSpace: CGColorSpace(name: CGColorSpace.sRGB)!,
                                                .cacheIntermediates: false])
}

final class DockPanel: NSPanel {
    let targetScreen: NSScreen
    let edge: Edge
    let edgeIsShared: Bool   // another display touches this edge, so the cursor can pass through it
    private(set) var config: DockConfig
    var shown = false
    var menuOpen = false
    private let label = LabelPanel()
    private let shade = ShadowPanel()
    private var content: DockContentView?
    private var shownFrame = NSRect.zero
    // The real Dock floats 4 px off the edge on a non-Retina screen, 4.5 pt on Retina;
    // 4.25 rounds to exactly that on both.
    private let gap: CGFloat = 4.25

    init(screen: NSScreen, edge: Edge, config: DockConfig) {
        targetScreen = screen
        self.edge = edge
        var c = config; c.edge = edge
        self.config = c
        edgeIsShared = Screens.sharesEdge(screen, edge)
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        // No window shadow: on non-Retina screens it draws a hard black line around the dock,
        // which the real Dock doesn't have.
        isOpaque = false; backgroundColor = .clear; hasShadow = false
        level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.dockWindow)))
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        isMovable = false
        acceptsMouseMovedEvents = true
    }

    /// Where the dock rests while hidden. On an edge shared with another screen it only tucks
    /// against the edge and fades, so it never slides onto the neighbouring screen.
    private func hiddenFrame(_ base: CGFloat) -> NSRect {
        let d = edgeIsShared ? gap : base + gap
        switch edge {
        case .left: return shownFrame.offsetBy(dx: -d, dy: 0)
        case .right: return shownFrame.offsetBy(dx: d, dy: 0)
        case .bottom: return shownFrame.offsetBy(dx: 0, dy: -d)
        }
    }

    /// Moves the shadow under the shelf as it sits with the window at `panelFrame`.
    private func placeShade(_ panelFrame: NSRect, visible: Bool, duration: TimeInterval = 0,
                            timing: CAMediaTimingFunction? = nil) {
        guard let content else { return }
        let g = content.glassTarget.offsetBy(dx: panelFrame.minX, dy: panelFrame.minY)
        let reach = ShadowPanel.margin + content.baseWidth + gap
        let area = shownFrame.insetBy(dx: -reach, dy: -reach).intersection(targetScreen.frame)
        shade.place(glass: g, radius: content.glass.radius, vertical: edge != .bottom, area: area,
                    visible: visible, duration: duration, timing: timing)
    }

    /// The shelf grew, shrank or was magnified.
    func glassChanged(animated: Bool) {
        guard shown else { return }
        placeShade(frame, visible: true, duration: animated ? 0.15 : 0)
    }

    private var sizeOverride: CGFloat?

    /// Shows the dock at a new icon size while its divider is being dragged.
    func previewSize(_ n: CGFloat) {
        sizeOverride = n
        rebuild()
    }

    func rebuild(config newConfig: DockConfig? = nil) {
        if var c = newConfig { c.edge = edge; config = c; sizeOverride = nil }
        let area = targetScreen.visibleFrame, f = targetScreen.frame
        var c = config
        if let o = sizeOverride { c.iconSize = o }
        let v = DockContentView(items: loadItems(c), config: c,
                                maxLength: (edge == .bottom ? area.width : area.height) - 8)
        v.panel = self
        let size = v.frame.size
        let origin: NSPoint
        switch edge {
        case .left: origin = NSPoint(x: f.minX + gap, y: area.midY - size.height / 2)
        case .right: origin = NSPoint(x: f.maxX - gap - size.width, y: area.midY - size.height / 2)
        case .bottom: origin = NSPoint(x: area.midX - size.width / 2, y: f.minY + gap)
        }
        // Whole pixels, so the icons inside can line up with the screen's pixels.
        let px = targetScreen.backingScaleFactor
        shownFrame = NSRect(origin: NSPoint(x: (origin.x * px).rounded() / px, y: (origin.y * px).rounded() / px), size: size)
        // Size the window first: assigning a content view resizes it to the window.
        setFrame(shown ? shownFrame : hiddenFrame(v.baseWidth), display: false)
        content = v
        contentView = v
        label.style = config.style
        if shown { invalidateShadow(); placeShade(shownFrame, visible: true) }
    }

    func show() {
        guard !shown else { return }
        shown = true
        defer { (NSApp.delegate as? Controller)?.wakeTicker() }   // an open dock needs watching to hide
        if content == nil { rebuild() }
        let duration = config.animDuration
        guard duration > 0.01 else {
            setFrame(shownFrame, display: true); alphaValue = 1; orderFrontRegardless(); invalidateShadow()
            placeShade(shownFrame, visible: true); orderShade(); return
        }
        setFrame(hiddenFrame(content!.baseWidth), display: false)
        alphaValue = 0
        placeShade(frame, visible: false)
        orderFrontRegardless()
        orderShade()
        let timing = CAMediaTimingFunction(controlPoints: 0.2, 0.9, 0.25, 1)
        placeShade(shownFrame, visible: true, duration: duration, timing: timing)
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = duration
            ctx.timingFunction = timing
            animator().setFrame(shownFrame, display: true)
            animator().alphaValue = 1
        }, completionHandler: { [weak self] in self?.invalidateShadow() })
    }

    func hide() {
        guard shown else { return }
        shown = false
        hideLabel()
        let duration = config.animDuration
        guard duration > 0.01, let content else { orderOut(nil); shade.orderOut(nil); return }
        let end = hiddenFrame(content.baseWidth)
        placeShade(end, visible: false, duration: duration,
                   timing: CAMediaTimingFunction(name: .default))
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = duration
            animator().setFrame(end, display: true)
            animator().alphaValue = 0
        }, completionHandler: { [weak self] in
            if self?.shown == false { self?.orderOut(nil); self?.shade.orderOut(nil) }
        })
    }

    func showLabel(_ text: String, at r: NSRect) {
        guard !menuOpen, let content else { return }
        let b = content.baseWidth
        let anchor: NSRect
        // The shelf's outer edge, or further out when a magnified icon (plus its usual padding) passes it.
        // The name keeps to the shelf's own spacing: the icon's extra point of lift doesn't move it.
        let p = content.hpad - content.iconLift
        switch edge {
        case .left:
            let e = max(frame.minX + b, r.maxX + p)
            anchor = NSRect(x: frame.minX, y: r.minY, width: e - frame.minX, height: r.height)
        case .right:
            let e = min(frame.maxX - b, r.minX - p)
            anchor = NSRect(x: e, y: r.minY, width: frame.maxX - e, height: r.height)
        case .bottom:
            let e = max(frame.minY + b, r.maxY + p)
            anchor = NSRect(x: r.minX, y: frame.minY, width: r.width, height: e - frame.minY)
        }
        label.show(text, nextTo: anchor, edge: edge, within: targetScreen.frame)
    }
    func hideLabel() { label.orderOut(nil) }

    /// True while the pointer is over the dock or dragging something onto it.
    func isEngaged(_ p: NSPoint) -> Bool {
        guard let content else { return false }
        let shelf = content.glass.frame.offsetBy(dx: frame.minX, dy: frame.minY)
        let reach = edge == .bottom
            ? NSRect(x: shelf.minX, y: frame.minY, width: shelf.width, height: frame.height)
            : NSRect(x: frame.minX, y: shelf.minY, width: frame.width, height: shelf.height)
        return reach.insetBy(dx: -16, dy: -16).contains(p) || menuOpen
    }

    /// The part of the screen a visible dock occupies, from the screen edge to the far side of the shelf.
    var reservedStrip: NSRect {
        let f = targetScreen.frame
        let depth = gap + (content?.baseWidth ?? 0)
        switch edge {
        case .left: return NSRect(x: f.minX, y: f.minY, width: depth, height: f.height)
        case .right: return NSRect(x: f.maxX - depth, y: f.minY, width: depth, height: f.height)
        case .bottom: return NSRect(x: f.minX, y: f.minY, width: f.width, height: depth)
        }
    }

    /// True when the pointer rests on this dock's screen edge.
    func pointerAtEdge(_ m: NSPoint) -> Bool {
        let f = targetScreen.frame
        // On an edge shared with another screen the pointer can't stop at the very edge (it slides over),
        // so resting it close to the edge counts. The delay still keeps it from popping up in passing.
        let thickness = gap + (content?.baseWidth ?? 44)
        let band = min(max(CGFloat(Settings.activationDistance), edgeIsShared ? 8 : 2), thickness)
        switch edge {
        case .left: return m.y >= f.minY && m.y <= f.maxY && m.x >= f.minX && m.x <= f.minX + band
        case .right: return m.y >= f.minY && m.y <= f.maxY && m.x <= f.maxX && m.x >= f.maxX - band - 1
        case .bottom: return m.x >= f.minX && m.x <= f.maxX && m.y >= f.minY && m.y <= f.minY + band
        }
    }

    /// Keeps the shadow directly beneath the dock.
    private func orderShade() {
        shade.orderFrontRegardless()
        shade.order(.below, relativeTo: windowNumber)
    }

    override func close() { label.close(); shade.close(); super.close() }
}

// MARK: - Settings window

struct ScreenRow: Identifiable {
    let id: String
    let name: String
    let isMain: Bool
    let choice: ScreenChoice
    let status: String
}

final class ScreenModel: ObservableObject {
    @Published var rows: [ScreenRow] = []
    @Published var dockMovedTo: String?
    @Published var arrangeError: String?
    private var tokens: [NSObjectProtocol] = []

    init() {
        reload()
        for n in [NSApplication.didChangeScreenParametersNotification, Screens.changed] {
            tokens.append(NotificationCenter.default.addObserver(forName: n, object: nil, queue: .main) { [weak self] _ in self?.reload() })
        }
    }

    func reload() {
        rows = NSScreen.screens.map {
            ScreenRow(id: Screens.key($0), name: $0.localizedName, isMain: $0 == Screens.main,
                      choice: Screens.choice(for: $0), status: Screens.status(for: $0))
        }
        dockMovedTo = Screens.dockMovedTo?.localizedName
    }

    func set(_ c: ScreenChoice, for id: String) {
        guard let s = NSScreen.screens.first(where: { Screens.key($0) == id }) else { return }
        Screens.setChoice(c, for: s)
        reload()
    }

    func bringDockBack() { arrangeError = Screens.bringDockBack(); reload() }
}

/// A setting's title with an ⓘ button; the button shows the explanation in a popover.
struct Info: View {
    let title: String, text: String
    init(_ title: String, _ text: String) { self.title = title; self.text = text }
    var body: some View {
        HStack(spacing: 4) { Text(title); InfoButton(text) }
    }
}

struct InfoButton: View {
    let text: String
    @State private var shown = false
    init(_ text: String) { self.text = text }
    var body: some View {
        Button { shown.toggle() } label: {
            Image(systemName: "info.circle").foregroundStyle(.secondary)
        }
        .buttonStyle(.borderless)
        .help(text)
        .popover(isPresented: $shown, arrowEdge: .trailing) {
            Text(text)
                .font(.callout)
                .fixedSize(horizontal: false, vertical: true)
                .frame(width: 280, alignment: .leading)
                .padding(12)
        }
    }
}

struct SettingsView: View {
    @AppStorage("mirrorDock") var mirror = true
    @AppStorage("dockStyle") var dockStyle = DockStyle.system.rawValue
    @AppStorage("matchDock") var matchDock = true
    @AppStorage("iconSize") var iconSize = 48.0
    @AppStorage("autoHide") var autoHide = true
    @AppStorage("revealDelay") var revealDelay = 0.25
    @AppStorage("hoverZoom") var magnify = false
    @AppStorage("sharedDelay") var sharedDelay = 0.3
    @AppStorage("pushToReveal") var pushToReveal = 0.0
    @AppStorage("keepWindowsClear") var keepWindowsClear = true
    @AppStorage("catchPointer") var catchPointer = true
    @AppStorage("animation") var animation = "dock"
    @AppStorage("openInstantly") var openInstantly = false
    @AppStorage("showMenuBarIcon") var showMenuBarIcon = true
    @AppStorage("activationDistance") var activationDistance = 2.0
    @AppStorage("resizeByDragging") var resizeByDragging = true
    @AppStorage("windowPictures") var windowPictures = false
    /// The dock's thickness: icon plus the padding on both sides, plus its gap from the edge.
    private var maxActivation: Double {
        let i = DockConfig.current().iconSize
        return Double((i + 2 * max(6, i * 0.1875) + 5).rounded())
    }
    @State var dockAutohide = DockPrefs.bool("autohide", false)
    @StateObject var screens = ScreenModel()
    @State var openAtLogin = SMAppService.mainApp.status == .enabled
    @State var loginError: String?
    @State var axAllowed = DockAX.trusted
    @State var shotsAllowed = WindowShots.allowed

    private func shown<T>(_ b: Binding<T>, dock: @escaping () -> T) -> Binding<T> {
        Binding(get: { mirror ? dock() : b.wrappedValue }, set: { b.wrappedValue = $0 })
    }
    private var dockDelay: Double { DockPrefs.double("autohide-delay") ?? 0.25 }
    private var dockSide: String { DockPrefs.orientation }
    private var autoTitle: String {
        dockSide == "bottom" ? "Automatic (none — Dock is at the bottom)" : "Automatic (\(dockSide.capitalized), like your Dock)"
    }

    private let screensInfo = "Pick where the dock sits on each screen. EdgeDock never changes your real Dock. It leaves your Mac’s main screen to the real Dock, except when macOS has moved the Dock to another screen: then it shows a copy there instead.\n\nAfter each change the docks show for a moment so you can see it."
    private let edgeInfo = "Pause the pointer at the edge: moving onto the next screen, the pointer stops briefly at the dock’s edge. Rest there and the dock appears; keep pushing and you carry on to the other screen.\n\nLet the pointer glide through: screen changes have no resistance. Rest the pointer just inside the edge and the dock appears."
    private let sharedDelayInfo = "On an edge next to another screen, the dock waits this long before appearing, so passing through to the other screen doesn’t pop it up."
    private var axInfo: String {
        axAllowed
            ? "EdgeDock can read your Dock’s badges and minimized windows, and list each app’s windows. It only reads them."
            : "Needs Accessibility access. If EdgeDock is already switched on there, switch it off and on again — macOS forgets it when the app is updated."
    }
    private var mirrorInfo: String {
        mirror
            ? "EdgeDock follows this Mac’s Dock settings: size, magnification, auto-hide and its timing, running-app indicators, recent apps, “show only open apps”, folders, stacks, spacers and the Trash. Change your Dock in System Settings → Desktop & Dock and EdgeDock follows within a couple of seconds.\n\nTurn this off to use EdgeDock’s own size, delay, magnification and style settings below instead. Your Dock’s items, recent apps and indicators are still copied."
            : "EdgeDock uses its own size, delay, magnification and style settings below instead of your Dock’s. Your Dock’s items, recent apps and indicators are still copied.\n\nTurn this on to follow this Mac’s Dock settings exactly."
    }
    private var autoHideInfo: String {
        "The dock hides and slides in when the pointer reaches its edge, like the real Dock."
            + (mirror ? "\n\nWith “Copy my Dock exactly” on, hiding is your Dock’s own setting, so this switch changes your real Dock too." : "")
    }

    /// Accessibility access, which badges, minimized windows and window lists need. Shown only
    /// while it's missing; once allowed there's nothing to do, so the row goes away.
    private var accessRow: some View {
        LabeledContent {
            Button("Allow…") {
                DockAX.requestAccess()
                NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
            }
        } label: {
            Info("Badges, minimized windows and window lists", axInfo)
        }
    }

    /// Screen Recording, for pictures of minimized windows. Optional, and shown only while missing.
    private var shotsRow: some View {
        LabeledContent {
            Button("Allow…") {
                WindowShots.request()
                NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!)
            }
        } label: {
            Info("Allow Screen Recording", "“Pictures of minimized windows” is on, and macOS only allows taking a picture of a window with Screen Recording access. After allowing it, quit and reopen EdgeDock. Or turn the switch off: minimized windows then show their app’s icon.")
        }
    }

    var body: some View {
        Form {
            if let moved = screens.dockMovedTo {
                Section {
                    HStack(spacing: 6) {
                        Label("Your Dock is on “\(moved)”", systemImage: "dock.rectangle")
                            .font(.headline)
                        InfoButton("macOS puts a \(dockSide) Dock on the screen furthest to the \(dockSide). “\(moved)” is arranged to the \(dockSide) of your Mac’s screen, so the real Dock went there. EdgeDock never moves or changes it; instead it shows a copy of your Dock on your Mac’s screen (see Screens below).\n\nTo have the real Dock on your Mac again, arrange that screen on the other side.")
                    }
                    HStack {
                        Button("Move Screens to the \(dockSide == "left" ? "Right" : "Left")") { screens.bringDockBack() }
                        Button("Open Displays Settings…") { Screens.openDisplaySettings() }
                    }
                    if let e = screens.arrangeError { Text(e).font(.caption).foregroundStyle(.red) }
                }
            }

            // Missing permission first, so it isn't missed; once allowed the row disappears.
            if !axAllowed || (windowPictures && !shotsAllowed) {
                Section {
                    if !axAllowed { accessRow }
                    if windowPictures && !shotsAllowed { shotsRow }
                }
            }

            // Ordered by how often each is reached for: where the docks go, whether they copy the
            // real Dock, how they appear, then size and looks, and the app's own housekeeping last.
            Section {
                ForEach(screens.rows) { row in
                    if row.isMain, screens.dockMovedTo != nil {
                        // The real Dock is away on another screen: a copy here, or nothing.
                        Picker(selection: Binding(get: { row.choice == .off ? .off : .auto }, set: { screens.set($0, for: row.id) })) {
                            Text("Copy of your Dock (\(dockSide.capitalized))").tag(ScreenChoice.auto)
                            Text("Off").tag(ScreenChoice.off)
                        } label: {
                            Text(row.name)
                            Text(row.status)
                        }
                    } else if row.isMain {
                        LabeledContent {
                            Text("Real Dock only").foregroundStyle(.secondary)
                        } label: {
                            Text(row.name)
                            Text(row.status)
                        }
                    } else {
                        Picker(selection: Binding(get: { row.choice }, set: { screens.set($0, for: row.id) })) {
                            Text(autoTitle).tag(ScreenChoice.auto)
                            Divider()
                            Text("Left").tag(ScreenChoice.left)
                            Text("Right").tag(ScreenChoice.right)
                            Text("Bottom").tag(ScreenChoice.bottom)
                            Divider()
                            Text("Off").tag(ScreenChoice.off)
                        } label: {
                            Text(row.name)
                            Text(row.status)
                        }
                    }
                }
            } header: { Info("Screens", screensInfo) }

            // The one switch that decides whether most settings below apply, so it sits above them.
            Section {
                Toggle(isOn: $mirror) { Info("Copy my Dock exactly", mirrorInfo) }
            }

            Section {
                Toggle(isOn: Binding(
                    get: { mirror ? dockAutohide : autoHide },
                    set: { v in
                        if mirror { DockControl.setAutohide(v); dockAutohide = v } else { autoHide = v }
                    })) { Info("Automatically hide and show the dock", autoHideInfo) }
                Toggle(isOn: $openInstantly) {
                    Info("Open dock instantly", "The dock appears the moment the pointer touches its edge: no delay, no animation, no pause between screens. While it’s on, the animation, delay, push and pause settings don’t apply, so they’re greyed out.")
                }
                HStack(spacing: 10) {
                    Info("Activation distance", "How far from the screen edge the pointer opens the dock. The most is the dock’s own thickness.")
                    Slider(value: $activationDistance, in: 2...maxActivation, step: 1)
                    Text("\(Int(min(activationDistance, maxActivation))) pt")
                        .monospacedDigit().foregroundStyle(.secondary).frame(width: 44, alignment: .trailing)
                }
                Group {
                    LabeledContent {
                        Picker("", selection: $animation) {
                            Text(mirror ? "Same as my Dock" : "Standard").tag("dock")
                            Divider()
                            Text("Instant").tag("instant")
                            Text("Fast").tag("fast")
                            Text("Normal").tag("normal")
                        }
                        .labelsHidden().fixedSize()
                    } label: {
                        Info("Show and hide animation", "How quickly the dock slides in and out. “Instant” shows and hides it with no slide.")
                    }
                    HStack(spacing: 10) {
                        Info("Reveal delay", "How long the pointer rests at the edge before the dock appears.\(mirror ? " With “Copy my Dock exactly” on, this is your Dock’s own delay." : "")")
                        Slider(value: shown($revealDelay) { dockDelay }, in: 0...0.8, step: 0.05)
                            .disabled(mirror)
                        Text(String(format: "%.2fs", mirror ? dockDelay : revealDelay))
                            .monospacedDigit().foregroundStyle(.secondary).frame(width: 44, alignment: .trailing)
                    }
                    HStack(spacing: 10) {
                        Info("Push to reveal", "The dock only appears after you keep pushing the pointer against the screen edge, so it doesn’t pop up while you work near it. “Touch” opens it as soon as the pointer reaches the edge.")
                        Slider(value: $pushToReveal, in: 0...150, step: 10)
                        Text(pushToReveal == 0 ? "Touch" : pushToReveal < 60 ? "Light" : pushToReveal < 110 ? "Firm" : "Hard")
                            .foregroundStyle(.secondary).frame(width: 44, alignment: .trailing)
                    }
                }
                .disabled(openInstantly)
                Toggle(isOn: $keepWindowsClear) {
                    Info("Keep windows out from under the dock", "When the dock stays visible, windows on that screen are moved out from under it, as macOS does for the Dock. Needs Accessibility access.")
                }
            } header: { Text("Showing and hiding") }

            Section {
                LabeledContent {
                    Picker("", selection: $catchPointer) {
                        Text("Pause the pointer at the edge").tag(true)
                        Text("Let the pointer glide through").tag(false)
                    }
                    .pickerStyle(.radioGroup).labelsHidden()
                } label: {
                    Info("When the dock is on an edge next to another screen", edgeInfo)
                }
                HStack(spacing: 10) {
                    Info("Delay on edges between screens", sharedDelayInfo)
                    Slider(value: $sharedDelay, in: 0.1...1.0, step: 0.05)
                    Text(String(format: "%.2fs", sharedDelay))
                        .monospacedDigit().foregroundStyle(.secondary).frame(width: 44, alignment: .trailing)
                }
            } header: { Text("Between screens") }
            .disabled(openInstantly)

            Section {
                Toggle("Match my Dock's size", isOn: shown($matchDock) { true }).disabled(mirror)
                HStack(spacing: 10) {
                    Text("Icon size")
                    Image(systemName: "app.fill").font(.system(size: 10)).foregroundStyle(.secondary)
                    Slider(value: shown($iconSize) { Double(DockPrefs.tileSize) }, in: 16...128, step: 1)
                    Image(systemName: "app.fill").font(.system(size: 18)).foregroundStyle(.secondary)
                    Text("\(Int(mirror || matchDock ? Double(DockPrefs.tileSize) : iconSize)) pt")
                        .monospacedDigit().foregroundStyle(.secondary).frame(width: 44, alignment: .trailing)
                }
                .disabled(mirror || matchDock)
                Toggle("Magnification", isOn: shown($magnify) { DockConfig.current().magnify }).disabled(mirror)
                Toggle(isOn: $resizeByDragging) {
                    Info("Resize by dragging the divider", "Shows the Dock’s resize pointer over the dock’s divider line; drag it to make the dock bigger or smaller.")
                }
            } header: { Text("Size") }

            Section {
                LabeledContent {
                    Picker("", selection: shown($dockStyle) { DockStyle.system.rawValue }) {
                        ForEach(DockStyle.allCases) { s in
                            Text(s.title).tag(s.rawValue)
                            if s == .system { Divider() }
                        }
                    }
                    .labelsHidden().fixedSize().disabled(mirror)
                } label: {
                    Info("Style", (DockStyle(rawValue: mirror ? "system" : dockStyle) ?? .system).blurb)
                }
                Toggle(isOn: Binding(get: { windowPictures }, set: { on in
                    windowPictures = on
                    if on && !WindowShots.allowed {
                        WindowShots.request()
                        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!)
                    }
                    WindowShots.sync()
                })) {
                    Info("Pictures of minimized windows", "Off: minimized windows show their app’s icon, and EdgeDock never looks at your screen.\n\nOn: like the real Dock, a minimized window shows as a small picture of itself. macOS throws a window’s picture away when it’s minimized, so EdgeDock takes one just before, only when a minimize is likely: the pointer on the window’s buttons, a click in its title bar or the menu bar, or ⌘ pressed (at most every 30 s). Only the front window, 256 px at most, kept in memory; only minimized windows keep theirs on disk (readable only by you) until they come back or close. Needs Screen Recording. Nothing leaves your Mac, and turning this off deletes every picture.")
                }
            } header: { Text("Look") }

            Section {
                Toggle(isOn: $showMenuBarIcon) {
                    Info("Show in menu bar", "When it’s hidden, open EdgeDock again (Applications, Spotlight or Alfred) to get back here.")
                }
                Toggle(isOn: Binding(get: { openAtLogin }, set: { setLogin($0) })) {
                    Info("Open at login", "Starts EdgeDock when you log in to your Mac.")
                }
                if let loginError { Text(loginError).font(.caption).foregroundStyle(.red) }
            } header: { Text("General") }
        }
        .formStyle(.grouped)
        .onReceive(Timer.publish(every: 1, on: .main, in: .common).autoconnect()) { _ in
            axAllowed = DockAX.trusted
            let s = WindowShots.allowed
            if s != shotsAllowed { shotsAllowed = s; WindowShots.sync() }
        }
        .frame(width: 460, height: min((NSScreen.main?.visibleFrame.height ?? 800) - 60, 780))
    }

    func setLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            loginError = nil
        } catch { loginError = error.localizedDescription }
        openAtLogin = SMAppService.mainApp.status == .enabled
    }
}

// MARK: - App controller

final class Controller: NSObject, NSApplicationDelegate, NSWindowDelegate {
    var panels: [DockPanel] = []
    var statusItem: NSStatusItem!
    var timer: Timer?
    var watcher: Timer?
    var settingsWindow: NSWindow?
    var edgeSince: [ObjectIdentifier: Date] = [:]
    var outsideSince: [ObjectIdentifier: Date] = [:]
    var pushed: [ObjectIdentifier: CGFloat] = [:]
    /// Docks that hid while the pointer was still in their opening zone. They don't reopen until the
    /// pointer has left that zone; otherwise sliding along the edge past the dock would make it
    /// open, close and open again in a loop.
    var waitForLeave: Set<ObjectIdentifier> = []
    var pendingDelta = CGVector.zero
    var lastMouse = NSEvent.mouseLocation
    var resisted: [ObjectIdentifier: CGFloat] = [:]
    var passUntil: [ObjectIdentifier: Date] = [:]
    var mouseMonitors: [Any] = []
    var clearTimer: Timer?
    var lastConfig = DockConfig.current()
    var lastSignature = DockPrefs.signature
    var lastAX = ""
    var lastLayout: [String] = []
    var pendingRefresh = false
    var menuBarObserver: NSKeyValueObservation?
    /// True while EdgeDock itself is showing or hiding its menu bar icon. macOS saves the icon's
    /// visibility to EdgeDock's preferences *during* that change, which posts a settings-changed
    /// notification while the old value is still visible. Without this guard EdgeDock answered by
    /// setting it again, recursively, until it crashed.
    var syncingMenuIcon = false

    /// After a change in Settings the docks show for a moment so you can see it; otherwise they hide as usual.
    var previewUntil = Date.distantPast
    var previewing: Bool { settingsWindow?.isVisible == true && Date() < previewUntil }

    /// EdgeDock is never the app in front, and macOS normally ignores pointer changes from background apps.
    /// This window-server setting (the one other dock and window tools use) lets the ⟷ pointer show over the divider.
    func allowCursorInBackground() {
        let any = UnsafeMutableRawPointer(bitPattern: -2)
        guard let conn = dlsym(any, "_CGSDefaultConnection") ?? dlsym(any, "CGSMainConnectionID"),
              let set = dlsym(any, "CGSSetConnectionProperty") else { return }
        let cid = unsafeBitCast(conn, to: (@convention(c) () -> Int32).self)()
        let setProp = unsafeBitCast(set, to: (@convention(c) (Int32, Int32, CFString, CFTypeRef) -> Int32).self)
        _ = setProp(cid, cid, "SetsCursorInBackground" as CFString, kCFBooleanTrue)
    }

    private var lastTrust: Bool?
    private func recordTrust() {
        let t = DockAX.trusted, s = WindowShots.allowed
        if s != lastShots {
            lastShots = s
            UserDefaults.standard.set("\(s ? "yes" : "no"), since \(Date())", forKey: "screenRecordingAllowed")
        }
        guard t != lastTrust else { return }
        lastTrust = t
        UserDefaults.standard.set("\(t ? "yes" : "no"), since \(Date())", forKey: "accessibilityTrusted")
    }
    private var lastShots: Bool?

    func applicationDidFinishLaunching(_ n: Notification) {
        // Record whether macOS trusts this build for Accessibility, so a missing permission can be
        // diagnosed from outside: `defaults read io.github.dogaceroglu.edgedock accessibilityTrusted`.
        recordTrust()   // then again with every Dock check (watchDock)
        WindowShots.sync()   // only if "Pictures of minimized windows" is on and Screen Recording allowed
        allowCursorInBackground()
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        // ⌘-dragging the icon out of the menu bar removes it too, like other menu bar apps.
        statusItem.behavior = .removalAllowed
        syncMenuIcon()
        // The user ⌘-dragged the icon out of the menu bar (or macOS put it back): remember that.
        menuBarObserver = statusItem.observe(\.isVisible, options: [.new]) { [weak self] item, _ in
            guard self?.syncingMenuIcon == false else { return }
            if item.isVisible != Settings.showMenuBarIcon { UserDefaults.standard.set(item.isVisible, forKey: "showMenuBarIcon") }
        }
        statusItem.button?.image = NSImage(systemSymbolName: "dock.rectangle", accessibilityDescription: "EdgeDock")
        buildPanels()

        let nc = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification,
                     NSWorkspace.didHideApplicationNotification, NSWorkspace.didUnhideApplicationNotification] {
            nc.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in self?.refreshItems() }
        }
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                               object: nil, queue: .main) { [weak self] _ in self?.buildPanels() }
        NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification,
                                               object: nil, queue: .main) { [weak self] _ in self?.settingsChanged() }
        // Light / Dark switch: the real Dock swaps its Trash artwork, divider and dots, so redraw ours.
        DistributedNotificationCenter.default().addObserver(forName: Notification.Name("AppleInterfaceThemeChangedNotification"),
                                                            object: nil, queue: .main) { [weak self] _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { self?.refreshItems() }
        }

        // Mouse movement keeps reporting deltas even when the pointer is stopped by the screen edge:
        // that's how "push to reveal" measures how hard you push. No permission is needed for this.
        let onMove: (NSEvent) -> Void = { [weak self] e in
            self?.pendingDelta.dx += e.deltaX; self?.pendingDelta.dy += e.deltaY
            self?.catchAtSharedEdge()
            self?.wakeTicker()
        }
        if let g = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged], handler: onMove) { mouseMonitors.append(g) }
        if let l = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged], handler: { onMove($0); return $0 }) { mouseMonitors.append(l) }
        updateClearTimer()
        wakeTicker()
        let w = Timer(timeInterval: 1.5, repeats: true) { [weak self] _ in self?.watchDock() }
        w.tolerance = 0.3   // lets macOS bundle this wake-up with others; nothing here is time-critical
        RunLoop.main.add(w, forMode: .common)
        watcher = w
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        openSettings(); return false
    }

    /// Which screens get a dock, and on which edge.
    func desiredLayout() -> [(NSScreen, Edge)] {
        NSScreen.screens.compactMap { s in Screens.edge(for: s).map { (s, $0) } }
    }
    func layoutKey(_ l: [(NSScreen, Edge)]) -> [String] {
        l.map { "\(Screens.key($0.0))@\($0.0.frame)=\($0.1.rawValue)" }
    }

    func buildPanels() {
        panels.forEach { $0.close() }
        panels = []
        let config = DockConfig.current()
        lastConfig = config
        let layout = desiredLayout()
        lastLayout = layoutKey(layout)
        for (s, e) in layout {
            let p = DockPanel(screen: s, edge: e, config: config)
            p.rebuild()
            panels.append(p)
        }
        rebuildMenu()
        NotificationCenter.default.post(name: Screens.changed, object: nil)
        updateClearTimer()
        wakeTicker()
    }

    func refreshItems() { panels.forEach { $0.rebuild() } }

    /// Rebuilds only what changed: new panels if the screens or edges changed, otherwise just the contents.
    func apply() {
        let config = DockConfig.current()
        if layoutKey(desiredLayout()) != lastLayout { buildPanels(); return }
        guard config != lastConfig else { return }
        lastConfig = config
        panels.forEach { $0.rebuild(config: config) }
        rebuildMenu()
    }

    func watchDock() {
        recordTrust()
        updateClearTimer()
        // Virtual screens (LanView, Sidecar…) can come and go without macOS telling apps, which would leave
        // docks attached to screens that no longer exist. Check every time and rebuild if anything moved.
        if layoutKey(desiredLayout()) != lastLayout { buildPanels() }
        DockPrefs.sync()
        let ax = DockAX.signature(DockAX.read())
        if ax != lastAX { lastAX = ax; refreshItems() }
        let sig = DockPrefs.signature
        guard sig != lastSignature else { return }
        lastSignature = sig
        if layoutKey(desiredLayout()) != lastLayout { buildPanels() }
        else { lastConfig = DockConfig.current(); panels.forEach { $0.rebuild(config: lastConfig) } }
    }

    func settingsChanged() {
        syncMenuIcon()
        if settingsWindow?.isVisible == true { previewUntil = Date().addingTimeInterval(1.5); wakeTicker() }
        guard !pendingRefresh else { return }
        pendingRefresh = true
        DispatchQueue.main.async { [self] in
            pendingRefresh = false
            apply()
        }
    }

    /// Starts the pointer check if it isn't running. Called on every pointer move and whenever a dock
    /// may need attention, so the first check happens at once: nothing reacts later than before.
    func wakeTicker() {
        guard timer == nil, !ticking else { return }   // already running, or called from inside a tick
        tick()
    }
    private var ticking = false

    func tick() {
        ticking = true
        defer {
            ticking = false
            // Keep checking only while something is in progress that can change without the pointer
            // moving: a reveal delay running, a dock open (it hides 0.3 s after you leave), a preview.
            let m = NSEvent.mouseLocation
            let needed = previewing || !edgeSince.isEmpty || !outsideSince.isEmpty || panels.contains {
                $0.config.autoHide && ($0.shown || (!waitForLeave.contains(ObjectIdentifier($0)) && $0.pointerAtEdge(m)))
            }
            if needed, timer == nil {
                let t = Timer(timeInterval: 0.03, repeats: true) { [weak self] _ in self?.tick() }
                RunLoop.main.add(t, forMode: .common)
                timer = t
            } else if !needed, let t = timer {
                t.invalidate(); timer = nil   // idle: sleep until the pointer moves
            }
        }
        let m = NSEvent.mouseLocation
        let now = Date()
        let delta = pendingDelta
        pendingDelta = .zero
        for p in panels {
            let id = ObjectIdentifier(p)
            if !p.config.autoHide || previewing { if !p.shown { p.show() }; continue }
            if !p.shown {
                if waitForLeave.contains(id) {
                    if !p.pointerAtEdge(m) { waitForLeave.remove(id) }
                    continue
                }
                if p.pointerAtEdge(m) {
                    let since = edgeSince[id] ?? now
                    edgeSince[id] = since
                    // Push to reveal: count movement into the edge (deltaY grows downward).
                    let into: CGFloat
                    switch p.edge {
                    case .left: into = -delta.dx
                    case .right: into = delta.dx
                    case .bottom: into = delta.dy
                    }
                    pushed[id] = (pushed[id] ?? 0) + max(into, 0)
                    // An edge shared with another display can't stop the pointer, so wait a moment there
                    // to tell "show the dock" apart from "move to the other screen". Pushing isn't possible there.
                    let instant = Settings.openInstantly
                    let delay = instant ? 0 : p.edgeIsShared ? max(p.config.revealDelay, Settings.sharedDelay) : p.config.revealDelay
                    let pushedEnough = instant || p.edgeIsShared || (pushed[id] ?? 0) >= CGFloat(Settings.pushToReveal)
                    if now.timeIntervalSince(since) >= delay && pushedEnough { p.show(); edgeSince[id] = nil; pushed[id] = nil }
                } else {
                    edgeSince[id] = nil
                    pushed[id] = nil
                }
            } else {
                if p.isEngaged(m) { outsideSince[id] = nil; continue }
                let since = outsideSince[id] ?? now
                outsideSince[id] = since
                if now.timeIntervalSince(since) >= 0.3 {
                    p.hide(); outsideSince[id] = nil
                    if p.pointerAtEdge(m) { waitForLeave.insert(id) }
                }
            }
        }
    }

    // MARK: catching the pointer on an edge between screens

    /// The pointer can't stop on an edge that leads to another screen, so a hidden dock there is
    /// hard to reach. When the pointer crosses such an edge, hold it at the edge: rest there and
    /// the dock appears; keep pushing (about 60 pt) and it carries on to the other screen.
    func catchAtSharedEdge() {
        let m = NSEvent.mouseLocation
        defer { lastMouse = m }
        guard Settings.catchPointer, !Settings.openInstantly, NSEvent.pressedMouseButtons == 0, let mainTop = NSScreen.screens.first?.frame.maxY else { return }
        let now = Date()
        for p in panels where p.edgeIsShared && p.config.autoHide && !p.shown && !previewing {
            let id = ObjectIdentifier(p)
            let f = p.targetScreen.frame
            let wasInside = f.insetBy(dx: -0.5, dy: -0.5).contains(lastMouse)
            var beyond: CGFloat = 0
            var hold = m
            switch p.edge {
            case .left:
                guard m.y >= f.minY, m.y < f.maxY else { continue }
                beyond = f.minX - m.x; hold = NSPoint(x: f.minX, y: m.y)
            case .right:
                guard m.y >= f.minY, m.y < f.maxY else { continue }
                beyond = m.x - (f.maxX - 1); hold = NSPoint(x: f.maxX - 1, y: m.y)
            case .bottom:
                guard m.x >= f.minX, m.x < f.maxX else { continue }
                beyond = f.minY - m.y; hold = NSPoint(x: m.x, y: f.minY)
            }
            if beyond <= 0 { if !p.pointerAtEdge(m) { resisted[id] = nil }; continue }
            guard wasInside || resisted[id] != nil else { continue }       // only when leaving this screen
            if let until = passUntil[id], now < until { continue }          // already let through
            let total = (resisted[id] ?? 0) + beyond
            if total > 60 {                                                 // pushed through: let it go
                resisted[id] = nil
                passUntil[id] = now.addingTimeInterval(1)
                continue
            }
            resisted[id] = total
            CGWarpMouseCursorPosition(CGPoint(x: hold.x, y: mainTop - hold.y - (p.edge == .bottom ? 1 : 0)))
            CGAssociateMouseAndMouseCursorPosition(1)
        }
    }

    // MARK: keeping windows clear of an always-visible dock

    /// macOS keeps windows out from under a Dock that doesn't hide. EdgeDock does the same on its own
    /// screens (never the main screen): any window that slides under a visible dock is trimmed back
    /// to the dock's edge. Needs Accessibility access; without it nothing happens.
    /// "Keep windows clear" only has work while some dock stays visible (auto-hide off), so its
    /// timer runs only then.
    func updateClearTimer() {
        let needed = Settings.keepWindowsClear && panels.contains { !$0.config.autoHide }
        if needed, clearTimer == nil {
            let c = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in self?.keepWindowsClear() }
            c.tolerance = 0.1
            RunLoop.main.add(c, forMode: .common)
            clearTimer = c
        } else if !needed, let c = clearTimer {
            c.invalidate(); clearTimer = nil
        }
    }

    func keepWindowsClear() {
        guard Settings.keepWindowsClear, DockAX.trusted else { return }
        let strips = panels.filter { !$0.config.autoHide && $0.shown }.map { ($0.targetScreen.frame, $0.edge, $0.reservedStrip) }
        guard !strips.isEmpty, let mainTop = NSScreen.screens.first?.frame.maxY else { return }
        func attr(_ e: AXUIElement, _ n: String) -> AnyObject? { var v: AnyObject?; return AXUIElementCopyAttributeValue(e, n as CFString, &v) == .success ? v : nil }
        for app in NSWorkspace.shared.runningApplications where app.activationPolicy == .regular && app.processIdentifier != getpid() {
            let ax = AXUIElementCreateApplication(app.processIdentifier)
            for w in attr(ax, kAXWindowsAttribute) as? [AXUIElement] ?? [] {
                guard (attr(w, kAXSubroleAttribute) as? String) == "AXStandardWindow",
                      (attr(w, kAXMinimizedAttribute) as? Bool) != true,
                      (attr(w, "AXFullScreen") as? Bool) != true,
                      let pv = attr(w, kAXPositionAttribute), let sv = attr(w, kAXSizeAttribute) else { continue }
                var pos = CGPoint.zero, size = CGSize.zero
                AXValueGetValue(pv as! AXValue, .cgPoint, &pos)
                AXValueGetValue(sv as! AXValue, .cgSize, &size)
                // Accessibility uses top-left coordinates; convert to AppKit's bottom-left ones.
                let r = NSRect(x: pos.x, y: mainTop - pos.y - size.height, width: size.width, height: size.height)
                for (screen, edge, strip) in strips where screen.contains(NSPoint(x: r.midX, y: r.midY)) && r.intersects(strip) {
                    var n = r
                    switch edge {
                    case .left: n.origin.x = strip.maxX; n.size.width = max(r.maxX - strip.maxX, 200)
                    case .right: n.size.width = max(strip.minX - r.minX, 200)
                    case .bottom: n.origin.y = strip.maxY; n.size.height = max(r.maxY - strip.maxY, 150)
                    }
                    guard n != r else { continue }
                    var np = CGPoint(x: n.minX, y: mainTop - n.maxY), ns = CGSize(width: n.width, height: n.height)
                    if let v = AXValueCreate(.cgSize, &ns) { AXUIElementSetAttributeValue(w, kAXSizeAttribute as CFString, v) }
                    if let v = AXValueCreate(.cgPoint, &np) { AXUIElementSetAttributeValue(w, kAXPositionAttribute as CFString, v) }
                }
            }
        }
    }

    // MARK: menu & settings

    func rebuildMenu() {
        let menu = NSMenu()
        if let moved = Screens.dockMovedTo {
            let w = NSMenuItem(title: "Your Dock is on “\(moved.localizedName)”", action: nil, keyEquivalent: "")
            w.isEnabled = false
            menu.addItem(w)
            let side = DockPrefs.orientation == "left" ? "Right" : "Left"
            let fix = NSMenuItem(title: "Move Screens to the \(side) to Bring It Back", action: #selector(bringDockBack), keyEquivalent: "")
            fix.target = self
            menu.addItem(fix)
            let ds = NSMenuItem(title: "Open Displays Settings…", action: #selector(openDisplays), keyEquivalent: "")
            ds.target = self
            menu.addItem(ds)
            menu.addItem(.separator())
        }
        for s in NSScreen.screens {
            let item = NSMenuItem(title: "\(s.localizedName) — \(Screens.status(for: s))", action: nil, keyEquivalent: "")
            if s != Screens.main || Screens.dockMovedTo != nil {
                let sub = NSMenu()
                let choices: [ScreenChoice] = s == Screens.main ? [.auto, .off] : ScreenChoice.allCases
                for c in choices {
                    let title = s == Screens.main && c == .auto ? "Copy of Your Dock" : c.title
                    let mi = NSMenuItem(title: title, action: #selector(pickScreen(_:)), keyEquivalent: "")
                    mi.target = self
                    mi.representedObject = [Screens.key(s), c.rawValue]
                    mi.state = Screens.choice(for: s) == c ? .on : .off
                    sub.addItem(mi)
                }
                item.submenu = sub
            } else {
                item.isEnabled = false
            }
            menu.addItem(item)
        }
        menu.addItem(.separator())
        let hide = NSMenuItem(title: "Remove from Menu Bar", action: #selector(removeFromMenuBar), keyEquivalent: "")
        hide.target = self
        menu.addItem(hide)
        let s = NSMenuItem(title: "Settings…", action: #selector(openSettings), keyEquivalent: ",")
        s.target = self
        menu.addItem(s)
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Quit EdgeDock", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        statusItem.menu = menu
    }

    @objc func pickScreen(_ sender: NSMenuItem) {
        guard let v = sender.representedObject as? [String], v.count == 2, let c = ScreenChoice(rawValue: v[1]),
              let s = NSScreen.screens.first(where: { Screens.key($0) == v[0] }) else { return }
        Screens.setChoice(c, for: s)
        apply()
        NotificationCenter.default.post(name: Screens.changed, object: nil)
    }

    @objc func bringDockBack() {
        if let err = Screens.bringDockBack() {
            NSApp.activate(ignoringOtherApps: true)
            let a = NSAlert(); a.messageText = err; a.runModal()
        }
    }
    @objc func openDisplays() { Screens.openDisplaySettings() }

    @objc func removeFromMenuBar() {
        NSApp.activate(ignoringOtherApps: true)
        let a = NSAlert()
        a.messageText = "Remove EdgeDock from the menu bar?"
        a.informativeText = "EdgeDock keeps running and your docks stay as they are. To get to Settings later, open EdgeDock again (from Applications, Spotlight or Alfred). You can put the icon back there."
        a.addButton(withTitle: "Remove")
        a.addButton(withTitle: "Cancel")
        guard a.runModal() == .alertFirstButtonReturn else { return }
        UserDefaults.standard.set(false, forKey: "showMenuBarIcon")
        syncMenuIcon()
    }

    /// Shows or hides the menu bar icon to match the setting, ignoring the echo of its own change.
    func syncMenuIcon() {
        guard statusItem != nil, !syncingMenuIcon, statusItem.isVisible != Settings.showMenuBarIcon else { return }
        syncingMenuIcon = true
        statusItem.isVisible = Settings.showMenuBarIcon
        syncingMenuIcon = false
    }

    @objc func openSettings() {
        if settingsWindow == nil {
            let w = NSWindow(contentViewController: NSHostingController(rootView: SettingsView()))
            w.title = "EdgeDock Settings"
            w.styleMask = [.titled, .closable]
            w.isReleasedWhenClosed = false
            w.delegate = self
            settingsWindow = w
        }
        settingsWindow!.center()
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow!.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ n: Notification) {
        DispatchQueue.main.async { [self] in
            for p in panels where p.config.autoHide { p.hide() }
        }
    }
}

let app = NSApplication.shared
let controller = Controller()
app.delegate = controller
app.setActivationPolicy(.accessory)
app.run()
