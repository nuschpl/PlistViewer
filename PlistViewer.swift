import Cocoa

final class PlistNode: NSObject {
    var key: String
    var value: Any
    var children: [PlistNode] = []
    weak var parent: PlistNode?
    var isDictEntry: Bool

    init(key: String, value: Any, parent: PlistNode? = nil, isDictEntry: Bool = false) {
        self.key = key
        self.value = value
        self.parent = parent
        self.isDictEntry = isDictEntry
        super.init()
        rebuildChildren()
    }

    func rebuildChildren() {
        children.removeAll()
        if let dict = value as? [String: Any] {
            for k in dict.keys.sorted() {
                if let childVal = dict[k] {
                    children.append(PlistNode(key: k, value: childVal, parent: self, isDictEntry: true))
                }
            }
        } else if let arr = value as? [Any] {
            for (i, item) in arr.enumerated() {
                children.append(PlistNode(key: "[\(i)]", value: item, parent: self, isDictEntry: false))
            }
        }
    }

    var typeName: String {
        switch value {
        case is [String: Any]:
            return "Dictionary (\(children.count))"
        case is [Any]:
            return "Array (\(children.count))"
        case is String:
            return "String"
        case let d as Data:
            return "Data (\(d.count) bytes)"
        case is Date:
            return "Date"
        case let num as NSNumber:
            return CFGetTypeID(num) == CFBooleanGetTypeID() ? "Boolean" : "Number"
        default:
            return "Unknown"
        }
    }

    var displayValue: String {
        switch value {
        case is [String: Any], is [Any]:
            return ""
        case let s as String:
            return s
        case let d as Data:
            return d.map { String(format: "%02x", $0) }.joined(separator: " ")
        case let dt as Date:
            return ISO8601DateFormatter().string(from: dt)
        case let num as NSNumber:
            if CFGetTypeID(num) == CFBooleanGetTypeID() {
                return num.boolValue ? "true" : "false"
            }
            return num.stringValue
        default:
            return "\(value)"
        }
    }

    func toPropertyList() -> Any {
        if value is [String: Any] {
            var dict: [String: Any] = [:]
            for child in children {
                dict[child.key] = child.toPropertyList()
            }
            return dict
        } else if value is [Any] {
            return children.map { $0.toPropertyList() }
        }
        return value
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSOutlineViewDataSource, NSOutlineViewDelegate {
    var window: NSWindow!
    var outline: NSOutlineView!
    var root: PlistNode?
    var fileURL: URL?
    var fileFormat: PropertyListSerialization.PropertyListFormat = .xml

    func applicationDidFinishLaunching(_ notification: Notification) {
        setupMenu()
        window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 780, height: 540),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        // Programmatically created NSWindows default to isReleasedWhenClosed = true:
        // closing the window would free it while `window` still points at it, and the
        // next load(url:) (e.g. opening a file from Finder) crashes in objc_retain.
        window.isReleasedWhenClosed = false
        window.center()
        window.title = "PlistViewer"

        let scroll = NSScrollView(frame: window.contentView!.bounds)
        scroll.autoresizingMask = [.width, .height]
        scroll.hasVerticalScroller = true

        outline = NSOutlineView(frame: scroll.bounds)
        outline.usesAlternatingRowBackgroundColors = true
        outline.rowHeight = 22

        let keyCol = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("key"))
        keyCol.title = "Key"
        keyCol.width = 260
        let typeCol = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("type"))
        typeCol.title = "Type"
        typeCol.width = 130
        let valCol = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("value"))
        valCol.title = "Value"
        valCol.width = 360

        outline.addTableColumn(keyCol)
        outline.addTableColumn(typeCol)
        outline.addTableColumn(valCol)
        outline.outlineTableColumn = keyCol
        outline.dataSource = self
        outline.delegate = self

        scroll.documentView = outline
        window.contentView?.addSubview(scroll)
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)

        if let url = fileURL {
            load(url: url)
        }
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        guard let first = urls.first else { return }
        fileURL = first
        if outline != nil && window != nil {
            DispatchQueue.main.async { [weak self] in
                self?.load(url: first)
            }
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag { window?.makeKeyAndOrderFront(nil) }
        return true
    }

    func setupMenu() {
        let mainMenu = NSMenu()
        let appItem = NSMenuItem()
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "Quit PlistViewer", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu
        mainMenu.addItem(appItem)

        let fileItem = NSMenuItem()
        let fileMenu = NSMenu(title: "File")
        fileMenu.addItem(withTitle: "Open...", action: #selector(openDocument), keyEquivalent: "o")
        fileMenu.addItem(withTitle: "Save", action: #selector(saveDocument), keyEquivalent: "s")
        fileItem.submenu = fileMenu
        mainMenu.addItem(fileItem)
        NSApp.mainMenu = mainMenu
    }

    @objc func openDocument() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        if panel.runModal() == .OK, let url = panel.url {
            load(url: url)
        }
    }

    func load(url: URL) {
        do {
            let data = try Data(contentsOf: url)
            var fmt = PropertyListSerialization.PropertyListFormat.xml
            let obj = try PropertyListSerialization.propertyList(from: data, options: [], format: &fmt)
            fileURL = url
            fileFormat = fmt

            self.root = nil
            outline.reloadData()

            let newRoot = PlistNode(key: "Root", value: obj)
            self.root = newRoot
            let fmtLabel = (fmt == .binary) ? "Binary" : "XML"
            window.title = "\(url.lastPathComponent) (\(fmtLabel))"
            outline.reloadData()
            outline.expandItem(newRoot, expandChildren: false)
            window.makeKeyAndOrderFront(nil)
        } catch {
            NSAlert(error: error).runModal()
        }
    }

    @objc func saveDocument() {
        guard let url = fileURL, let root = root else { return }
        do {
            let data = try PropertyListSerialization.data(fromPropertyList: root.toPropertyList(), format: fileFormat, options: 0)
            try data.write(to: url, options: .atomic)
        } catch {
            NSAlert(error: error).runModal()
        }
    }

    func outlineView(_ outlineView: NSOutlineView, numberOfChildrenOfItem item: Any?) -> Int {
        if item == nil {
            return root == nil ? 0 : 1
        }
        return (item as? PlistNode)?.children.count ?? 0
    }

    func outlineView(_ outlineView: NSOutlineView, child index: Int, ofItem item: Any?) -> Any {
        if item == nil, let root = root {
            return root
        }
        guard let node = item as? PlistNode, index >= 0, index < node.children.count else {
            return PlistNode(key: "", value: "")
        }
        return node.children[index]
    }

    func outlineView(_ outlineView: NSOutlineView, isItemExpandable item: Any) -> Bool {
        return !((item as? PlistNode)?.children.isEmpty ?? true)
    }

    func outlineView(_ outlineView: NSOutlineView, viewFor tableColumn: NSTableColumn?, item: Any) -> NSView? {
        guard let node = item as? PlistNode, let id = tableColumn?.identifier.rawValue else { return nil }
        let tf = NSTextField()
        tf.isBordered = false
        tf.drawsBackground = false
        tf.lineBreakMode = .byTruncatingTail
        tf.font = .monospacedSystemFont(ofSize: 12, weight: .regular)
        if id == "key" {
            tf.stringValue = node.key
            tf.isEditable = node.isDictEntry
        } else if id == "type" {
            tf.stringValue = node.typeName
            tf.textColor = .secondaryLabelColor
            tf.isEditable = false
        } else {
            tf.stringValue = node.displayValue
            tf.isEditable = node.children.isEmpty && !(node.value is Data) && !(node.value is Date)
        }
        tf.target = self
        tf.action = #selector(cellEdited(_:))
        return tf
    }

    @objc func cellEdited(_ sender: NSTextField) {
        let row = outline.row(for: sender)
        let col = outline.column(for: sender)
        guard row >= 0, let node = outline.item(atRow: row) as? PlistNode else { return }
        if col == 0, node.isDictEntry, !sender.stringValue.isEmpty {
            node.key = sender.stringValue
        } else if col == 2 {
            let text = sender.stringValue
            if let num = node.value as? NSNumber {
                if CFGetTypeID(num) == CFBooleanGetTypeID() {
                    node.value = (text.lowercased() == "true" || text == "1")
                } else if let i = Int(text) {
                    node.value = i
                } else if let d = Double(text) {
                    node.value = d
                }
            } else if node.value is String {
                node.value = text
            }
        }
        outline.reloadItem(node)
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.regular)
app.run()
