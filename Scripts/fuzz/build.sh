#!/bin/bash
# Builds a scratch copy of Ice that fuzzes itself, with its own bundle identifier and settings.
# Every fake is put in by an exact match, so the build stops if the code it replaces has changed.
# Usage: Scripts/fuzz/build.sh, then Scripts/fuzz/run.sh
set -eo pipefail
cd "$(dirname "$0")/../.."
export ICE_FUZZ_DIR="${ICE_FUZZ_DIR:-${TMPDIR:-/tmp}/ice-fuzz}"
SRC="$ICE_FUZZ_DIR/src"
mkdir -p "$SRC"
rsync -a --delete --exclude .git --exclude .jj --exclude .build --exclude dist --exclude .codegraph ./ "$SRC/"
cp Scripts/fuzz/main.swift "$SRC/Ice/main.swift"
cp MenuBarItemService/SourcePIDCache.swift "$SRC/Ice/"
python3 - "$SRC/" <<'P'
import sys
D=sys.argv[1]
def sub(p,*prs):
    s=open(D+p).read()
    for a,b in prs:
        assert a in s,(p,a[:70]); s=s.replace(a,b)
    open(D+p,'w').write(s)
M='Ice/MenuBar/MacOS27/'
sub('Ice.xcodeproj/project.pbxproj',('PRODUCT_BUNDLE_IDENTIFIER = com.jordanbaird.Ice;','PRODUCT_BUNDLE_IDENTIFIER = com.example.IceFuzz;'))
sub('Ice/Main/IceApp.swift',('@main\n',''))
for f in ['Ice/Utilities/Defaults.swift','Ice/MenuBar/ControlItem/ControlItem.swift']: sub(f,('UserDefaults.standard','fuzzDefaults'))
sub('Ice/MenuBar/ControlItem/ControlItem.swift',('        statusItem.isVisible\n    }','        true\n    }'))
s=open(D+M+'GroupPreferences27.swift').read()
a=s.index('    /// The value stored for the given key'); s=s[:a]+'''    static var fuzzStore = [String: Any]()
    static var fuzzWrites = 0
    static var fuzzFailWrites = false
    static let fuzzDirectory: String = { let d = NSTemporaryDirectory() + "icefuzz-\\(getpid())"; try! FileManager.default.createDirectory(atPath: d, withIntermediateDirectories: true); return d }()
    func value(forKey key: String) -> Any? { Self.fuzzStore[key] }
    func set(_ value: Any, forKey key: String) -> Bool { if Self.fuzzFailWrites { return false }; Self.fuzzWrites += 1; Self.outside(value, key); return true }
    static func outside(_ value: Any, _ key: String) { fuzzStore[key] = value; try! Data([1]).write(to: URL(fileURLWithPath: fuzzDirectory + "/p.plist"), options: .atomic) }
}
'''
s=s.replace('self.directory = container + "/Library/Preferences"','self.directory = Self.fuzzDirectory'); assert 'Self.fuzzDirectory' in s
s=s.replace('import Foundation','import Foundation\nimport Darwin'); open(D+M+'GroupPreferences27.swift','w').write(s)
sub(M+'MenuBarAssessmentAssertion27.swift',('        classes != nil\n','        false\n'),('    func activate(allowedBundleIDs: [String]) async throws -> ConcealmentToken27 {','    func activate(allowedBundleIDs: [String]) async throws -> ConcealmentToken27 {\n        if true { throw Failure.unavailable }'))
sub(M+'Concealer27.swift',('minimumSpacing: 0.7','minimumSpacing: 0.07'),('switchCheckDelay = 0.1','switchCheckDelay = 0.01'),('switchRetryDelay = 0.8','switchRetryDelay = 0.08'),('limit: 10, interval: 60','limit: 10, interval: 1'),('    private func scheduleRescan(after task: Task<Void, Never>? = nil) {','    private func scheduleRescan(after task: Task<Void, Never>? = nil) {\n        if true { return }'))
sub('Ice/MenuBar/MenuBarItems/MenuBarItemManager.swift',('private(set) var itemCache','var itemCache'))
sub('Ice/MenuBar/Appearance/MenuBarOverlayPanel.swift',('    private func show() {','    private func show() {\n        if true { return }'),('private(set) var applicationMenuFrame','var applicationMenuFrame'),('private(set) var desktopWallpaper','var desktopWallpaper'))
def app(p,t): open(D+p,'a').write(t)
app('Ice/MenuBar/IceBar/IceBar.swift','''
@MainActor func fuzzIceBarView(_ a: AppState, _ s: NSScreen, _ n: MenuBarSection.Name) -> NSView { IceBarHostingView(appState: a, colorManager: IceBarColorManager(), screen: s, section: n) }
''')
app('Ice/Events/HIDEventManager.swift','''
extension HIDEventManager { func fuzzHover(_ a: AppState, _ s: NSScreen, _ l: MouseLocation) { handleShowOnHover(appState: a, screen: s, at: l) } }
''')
app('Ice/MenuBar/Appearance/Notch/NotchWallpaperRenderer.swift','''
extension NotchWallpaperRenderer.Request { init(fuzz u: URL?, _ w: Int, _ h: Int, _ b: CGFloat, _ r: CGFloat) { original = u; width = w; height = h; barHeight = b; cornerRadius = r; fillColor = .black; fileName = "x" } }
''')
app(M+'ItemImageStore27.swift','''
@available(macOS 27.0, *) extension ItemImageStore27 { nonisolated static func fuzz(_ photo: CGImage, _ rects: [CGRect], _ cut: Bool, _ scale: CGFloat) -> [CGImage] {
  process(rects.enumerated().map { Tile(key: "k\\($0.offset)", rect: $0.element, existing: nil, existingCutFromBar: false) }, from: photo, scale: scale, cutFromBar: cut, colour: (255, 255, 255), logger: Logger(category: "fuzz")).map(\\.image) } }
''')
app('Ice/Hotkeys/HotkeyRegistry.swift','''
func RegisterEventHotKey(_ c: UInt32, _ m: UInt32, _ i: EventHotKeyID, _ t: EventTargetRef?, _ o: OptionBits, _ r: UnsafeMutablePointer<EventHotKeyRef?>) -> OSStatus { r.pointee = OpaquePointer(bitPattern: 1); return noErr }
func UnregisterEventHotKey(_ r: EventHotKeyRef?) -> OSStatus { noErr }
''')
P
cd "$SRC"
if ! xcodebuild -project Ice.xcodeproj -scheme Ice -configuration Debug -derivedDataPath "$ICE_FUZZ_DIR/dd" \
    CODE_SIGNING_ALLOWED=NO COMPILER_INDEX_STORE_ENABLE=NO build > "$ICE_FUZZ_DIR/build.log" 2>&1; then
    grep -E "^/.*error:" "$ICE_FUZZ_DIR/build.log" | sort -u
    exit 1
fi
echo "Built in $ICE_FUZZ_DIR"
