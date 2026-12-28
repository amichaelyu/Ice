// Entry point of the scratch copy of Ice that `build.sh` makes, never part of the app itself.
//
// Drives the app's own code with random input, one target per process. Everything that reaches
// the system (menu bar switches, status items, hotkeys, alerts, settings) is faked by `build.sh`.
import Cocoa
import SwiftUI
let fuzzDefaults = UserDefaults(suiteName: "com.example.IceFuzz.\(getpid())")!
struct R: RandomNumberGenerator { var s: UInt64
  mutating func next() -> UInt64 { s &+= 0x9E3779B97F4A7C15; var z=s; z=(z^(z>>30)) &* 0xBF58476D1CE4E5B9; z=(z^(z>>27)) &* 0x94D049BB133111EB; return z^(z>>31) }
  mutating func i(_ r: ClosedRange<Int>) -> Int { Int.random(in:r,using:&self) }
  mutating func b() -> Bool { i(0...1)==0 }
  mutating func pick<T>(_ a: [T]) -> T { a[i(0...(a.count-1))] } }
let work = ProcessInfo.processInfo.environment["ICE_FUZZ_DIR"]!
let label = CommandLine.arguments[1], target = label.trimmingCharacters(in: .decimalDigits), stop = Date().addingTimeInterval(Double(CommandLine.arguments[2])!)
var seed = CommandLine.arguments.count>3 ? UInt64(CommandLine.arguments[3])! : 1
var n = 0, bad = [String:(Int,UInt64)]()
func fail(_ s: String) { bad[s] = ((bad[s]?.0 ?? 0)+1, bad[s]?.1 ?? seed) }
func note(_ s: String) { try? "seed \(seed): \(s)".write(toFile: work + "/last-\(label)", atomically: false, encoding: .utf8) }
extension NSAlert { @objc func fuzzModal() -> Int { 1000 } }
let enc = JSONEncoder(), dec = JSONDecoder()
let nums: [Any] = [-1, 0, 1, 2, 5, 70000, Int.max, Int.min, 0.5, 1e300, -1e300, Double.nan, Double.infinity, true, "x", "", [1], ["a":1], Data([1,2,3])]
func mutate(_ v: Any, _ r: inout R) -> Any {
  if r.i(0...5)==0 { return r.pick([NSNull(), -1, 1e300, "x", [Any](), [String:Any](), true, 7, Int.max] as [Any]) }
  if var d = v as? [String:Any], !d.isEmpty { let k = d.keys.sorted()[r.i(0...(d.count-1))]; if r.i(0...7)==0 { d[k]=nil } else { d[k]=mutate(d[k]!,&r) }; return d }
  if var a = v as? [Any], !a.isEmpty { let k=r.i(0...(a.count-1)); if r.i(0...4)==0 { a.remove(at:k) } else { a[k]=mutate(a[k],&r) }; return a }
  return v }
func mutated<T: Encodable>(_ v: T, _ r: inout R, _ times: Int) -> Data { var t = try! JSONSerialization.jsonObject(with: enc.encode(v), options: .fragmentsAllowed); for _ in 0..<times { t = mutate(t,&r) }; return try! JSONSerialization.data(withJSONObject: t, options: .fragmentsAllowed) }
func color(_ r: inout R) -> CGColor { let sp = CGColorSpace(name: r.pick([CGColorSpace.sRGB,CGColorSpace.displayP3,CGColorSpace.genericGrayGamma2_2]))!; return CGColor(colorSpace: sp, components: (0...sp.numberOfComponents).map{_ in CGFloat(r.i(0...255))/255})! }
func image(_ r: inout R, _ w: Int, _ h: Int) -> CGImage { let m=r.i(0...2); let base=UInt32(r.i(0...0xFFFFFF)); var px=(0..<w*h).map{_ -> UInt32 in m==0 ? 0xFF000000|base : m==1 ? (r.i(0...4)==0 ? 0xFFFFFFFF : 0) : (r.i(0...3)==0 ? 0xFFFFFFFF : 0xFF000000|base) }
  return CGContext(data:&px,width:w,height:h,bitsPerComponent:8,bytesPerRow:w*4,space:CGColorSpace(name:CGColorSpace.sRGB)!,bitmapInfo:CGImageAlphaInfo.premultipliedFirst.rawValue|CGBitmapInfo.byteOrder32Little.rawValue)!.makeImage()! }
@MainActor func config(_ r: inout R) -> MenuBarAppearanceConfigurationV2 { var c = MenuBarAppearanceConfigurationV2.defaultConfiguration
  c.shapeKind=r.pick(MenuBarShapeKind.allCases); c.isInset=r.b(); c.isDynamic=r.b(); func cap() -> MenuBarFullShapeInfo { .init(leadingEndCap:r.pick(MenuBarEndCap.allCases),trailingEndCap:r.pick(MenuBarEndCap.allCases)) }
  c.fullShapeInfo=cap(); c.splitShapeInfo = .init(leading:cap(),trailing:cap())
  let p = MenuBarAppearancePartialConfiguration(hasShadow:r.b(),hasBorder:r.b(),borderColor:color(&r),borderWidth:Double(r.i(0...5)),tintKind:r.pick(MenuBarTintKind.allCases),tintColor:color(&r),tintGradient:IceGradient(stops:(0..<r.i(0...4)).map{_ in .init(color:color(&r),location:CGFloat(r.i(0...10))/10)}))
  c.lightModeConfiguration=p; c.darkModeConfiguration=p; c.staticConfiguration=p; return c }
let apps = NSWorkspace.shared.runningApplications.filter { $0.bundleIdentifier != nil }
@available(macOS 27.0, *) func item(_ r: inout R, _ id: Int) -> MenuBarItem { let a = r.pick(apps); return MenuBarItem(tag: MenuBarItemTag(namespace: .string(a.bundleIdentifier!), title: r.pick(["Item-0","","🧊","a\nb",String(repeating:"x",count:500)])+"\(id)"), syntheticWindowID: CGWindowID(id)|0x80000000, ownerPID: r.i(0...9)==0 ? 99999 : a.processIdentifier, bounds: CGRect(x: r.i(-3000...3000), y: 0, width: r.i(0...300), height: r.i(0...40)), title: nil, isOnScreen: r.b()) }
@MainActor func draw(_ v: NSView, _ w: CGFloat, _ h: CGFloat) { v.frame = CGRect(x:0,y:0,width:w,height:h); v.layoutSubtreeIfNeeded(); if let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) { v.cacheDisplay(in: v.bounds, to: rep) } }
func clear() { for k in fuzzDefaults.dictionaryRepresentation().keys where fuzzDefaults.persistentDomain(forName:"com.example.IceFuzz.\(getpid())")?[k] != nil { fuzzDefaults.removeObject(forKey:k) } }
func ms(_ x: Int) async { try? await Task.sleep(for: .milliseconds(x)) }

@available(macOS 27.0, *) @MainActor func run() async {
  method_exchangeImplementations(class_getInstanceMethod(NSAlert.self,#selector(NSAlert.runModal))!, class_getInstanceMethod(NSAlert.self,#selector(NSAlert.fuzzModal))!)
  let state = AppState(), screen = NSScreen.main!
  // Concealer: one long life, checked every time it settles.
  let ids = (0..<8).map { "com.example.app\($0)" }, cc = "trackedApplications"
  func list(_ s: [String:Bool]) -> Data { try! TrackedApplications27.encode(s.sorted{$0.key<$1.key}.flatMap { k,v -> [Any] in let key:[String:Any]=["bundle":["_0":k]]; return [key,["location":key,"menuItemLocations":[key],"isAllowed":v] as [String:Any]] }) }
  func read() -> [String:Bool] { TrackedApplications27.allowedStates(in: TrackedApplications27.decode(GroupPreferences27.fuzzStore[cc] as! Data)!) }
  if target == "concealer" { GroupPreferences27.fuzzStore[cc] = list(Dictionary(uniqueKeysWithValues: ids.prefix(5).map{($0,true)})); state.settings.general.autoRehide=false; Defaults.set(true,forKey:.macOS27LayoutSeeded); state.concealer27.performSetup(with: state); await ms(50) }
  if target == "hover" { state.settings.general.autoRehide=false; state.settings.general.showOnHover=true; state.settings.advanced.showOnHoverDelay=0.005 }
  let panel = target=="overlay" ? MenuBarOverlayPanel(appState: state, owningScreen: screen) : nil
  while Date() < stop {
    var r = R(s: seed)
    switch target {
    case "concealer":
      let c = state.concealer27; var shown=[String](), holds=0, stale=GroupPreferences27.fuzzStore[cc]!, ops=[String]()
      for _ in 0..<r.i(5...30) {
        let k=r.i(0...10); ops.append("\(k)"); let id=r.pick(ids)
        switch k {
        case 0,1: state.menuBarManager.section(withName:r.pick([.hidden,.alwaysHidden]))!.toggle()
        case 2: c.setSection(r.pick(MacOS27Section.allCases), for:id)
        case 3,4: var s=read(); s[id]=r.i(0...3)>0; GroupPreferences27.outside(list(s),cc)
        case 5: stale=GroupPreferences27.fuzzStore[cc]!
        case 6: GroupPreferences27.outside(stale,cc)
        case 7: c.showTemporarily(bundleID:id); shown.append(id)
        case 8: if let x=shown.popLast() { c.endTemporaryShow(bundleID:x) }
        case 9: if holds==0 || r.b() { c.holdReveal(); holds+=1 } else { c.releaseRevealHold(); holds-=1 }
        default: GroupPreferences27.fuzzFailWrites=r.i(0...2)==0 }
        await ms(r.i(0...60)) }
      GroupPreferences27.fuzzFailWrites=false; shown.forEach{c.endTemporaryShow(bundleID:$0)}; for _ in 0..<holds { c.releaseRevealHold() }
      note(ops.joined(separator:","))
      func want() -> [String:Bool] { let off=ConcealmentPlanner27.effectivelyConcealed(sets:ConcealmentPlanner27.concealedSets(layout:c.savedLayout,state:c.currentRevealState)); return Dictionary(uniqueKeysWithValues:c.savedLayout.keys.map{($0,!off.contains($0))}) }
      func ok() -> Bool { let s=read(); return want().allSatisfy{ s[$0.key]==nil || s[$0.key]==$0.value } }
      await ms(500); if !ok() { await ms(1500); if !ok() { fail("switches never settled") } }
      let w=GroupPreferences27.fuzzWrites; await ms(250); if GroupPreferences27.fuzzWrites != w { fail("still writing after settling") }
    case "migration":
      clear(); let pos=nums
      for (i,k) in (["hasMigrated0_8_0","hasMigrated0_10_0","hasMigrated0_10_1","hasMigrated0_11_10","hasMigrated0_11_13","hasMigrated0_11_13_1"]).enumerated() where r.i(0...3)==0 { _=i; fuzzDefaults.set(r.pick([true,false,"YES",3] as [Any]),forKey:k) }
      let secs: [[String:Any]] = ["Visible","Hidden","Always Hidden"].map { ["name":$0,"controlItem":["autosaveName":"old\($0)","x":1],"hotkey":["key":4,"modifiers":3]] }
      var t: Any = secs; for _ in 0..<r.i(0...4) { t=mutate(t,&r) }; if JSONSerialization.isValidJSONObject(t) { fuzzDefaults.set(try! JSONSerialization.data(withJSONObject:t),forKey:"Sections") }
      if r.b() { fuzzDefaults.set(mutated(MenuBarAppearanceConfigurationV1.defaultConfiguration,&r,r.i(0...3)),forKey:"MenuBarAppearanceConfiguration") }
      for a in ["SItem","HItem","AHItem","IceIcon","oldHidden"] { for k in ["Preferred Position","Visible","VisibleCC"] where r.i(0...2)==0 { let v=r.pick(pos); if !(v is [Any]) && !(v is [String:Any]) { fuzzDefaults.set(v,forKey:"NSStatusItem \(k) \(a)") } } }
      note("migrate"); let s=AppState(); let m=MigrationManager(appState:s); m.migrateAll()
      for h in s.settings.hotkeys.hotkeys { if let k=h.keyCombination, UInt16(exactly:k.key.rawValue)==nil { fail("migration kept an invalid key code") } }
      let once=fuzzDefaults.persistentDomain(forName:"com.example.IceFuzz.\(getpid())") as NSDictionary?; m.migrateAll()
      if fuzzDefaults.bool(forKey:"hasMigrated0_8_0"), once != (fuzzDefaults.persistentDomain(forName:"com.example.IceFuzz.\(getpid())") as NSDictionary?) { let now=fuzzDefaults.persistentDomain(forName:"com.example.IceFuzz.\(getpid())") ?? [:]; let old=(once as? [String:Any]) ?? [:]
        let ks=Set(now.keys).union(old.keys).filter{ !((now[$0] as? NSObject)==(old[$0] as? NSObject)) }.filter{ !$0.hasPrefix("hasMigrated") }.sorted(); if !ks.isEmpty { fail("second migration changed: \(ks)") } }
    case "settings":
      clear(); var set=[String]()
      for k in ["ShowIceIcon","IceIcon","CustomIceIconIsTemplate","UseIceBar","IceBarLocation","ShowOnClick","ShowOnHover","AutoRehide","RehideStrategy","RehideInterval","ItemSpacingOffset","Hotkeys","EnableAlwaysHiddenSection","SectionDividerStyle","ShowOnHoverDelay","TempShowInterval","MacOS27HidingMethod","MacOS27Layout","MacOS27NativeDisallowed"] where r.b() { let v=r.pick(nums); fuzzDefaults.set(v,forKey:k); set.append("\(k)=\(v)") }
      if r.b() { fuzzDefaults.set(mutated(ControlItemImageSet.defaultIceIcon,&r,r.i(0...2)),forKey:"IceIcon") }
      if r.b() { fuzzDefaults.set(Dictionary(uniqueKeysWithValues:["ToggleHiddenSection","SearchMenuBarItems"].map{($0,mutated(KeyCombination(key:.a,modifiers:.command),&r,r.i(0...2)))}),forKey:"Hotkeys") }
      note(set.joined(separator:" ")); let s=AppState(); s.settings.performSetup(with:s); await ms(5)
      let g=s.settings.general,a=s.settings.advanced
      for (k,v) in [("rehideInterval",g.rehideInterval),("showOnHoverDelay",a.showOnHoverDelay),("tempShowInterval",a.tempShowInterval)] where !(v>=0 && v<=86400) { fail("\(k) accepted out of range") }
      _=s.concealer27.savedLayout; _=g.iceIcon.hidden.nsImage(for:s)
      if n%20==0 { for v: AnyView in [AnyView(GeneralSettingsPane(settings:g)),AnyView(AdvancedSettingsPane(settings:a)),AnyView(HotkeysSettingsPane(settings:s.settings.hotkeys))] { draw(NSHostingView(rootView:v.environmentObject(s)),700,600) } }
    case "items":
      let items=(0..<r.i(0...25)).map{item(&r,$0)}; note("\(items.count) items")
      Defaults.set(Dictionary(apps.compactMap{a in r.b() ? (a.bundleIdentifier!,r.i(-1...4)) : nil},uniquingKeysWith:{a,_ in a}),forKey:.macOS27Layout)
      let cache=state.concealer27.cacheFromSavedLayout(items:items,displayID:nil); let m=cache.managedItems
      if Set(m.map(\.windowID)).count != m.count { fail("item in two sections") }
      if m.count != items.filter({$0.canBeHidden && !$0.isSystemClone && !$0.isControlItem}).count { fail("item lost") }
      state.itemManager.itemCache=cache
      for s in MenuBarSection.Name.allCases { let v=LayoutBarContainer(appState:state,section:s); v.setArrangedViews(items:cache[s]); v.layoutSubtreeIfNeeded(); _=v.arrangedView(nearestTo:CGFloat(r.i(-99...999))); v.setArrangedViews(items:cache[s].shuffled(using:&r)); v.setArrangedViews(items:nil)
        if n%4==0 { state.appearanceManager.configuration=config(&r); draw(fuzzIceBarView(state,screen,s),900,40) } }
    case "overlay":
      state.appearanceManager.configuration=config(&r); note("\(state.appearanceManager.configuration.shapeKind)"); panel!.applicationMenuFrame = r.pick([nil,.zero,CGRect(x:0,y:0,width:r.i(0...3000),height:30)]); panel!.desktopWallpaper = r.b() ? image(&r,r.i(1...60),r.i(1...10)) : nil
      let w=CGFloat(r.i(1...2000)); panel!.setFrame(CGRect(x:0,y:0,width:w,height:CGFloat(r.i(1...50))),display:false); draw(panel!.contentView!,w,panel!.frame.height)
    case "wallpaper":
      let f=URL(fileURLWithPath: work + "/w.png"); let kind=r.i(0...3); if kind==0 { let rep=NSBitmapImageRep(cgImage:image(&r,r.i(1...80),r.i(1...80))); try! rep.representation(using:.png,properties:[:])!.write(to:f) } else if kind==1 { try! Data((0..<r.i(0...200)).map{_ in UInt8(r.i(0...255))}).write(to:f) }
      let (w,h)=(r.i(1...300),r.i(1...200)); note("\(w)x\(h) kind \(kind)")
      if let d=NotchWallpaperRenderer.render(.init(fuzz: kind==3 ? nil : f,w,h,CGFloat(r.i(0...250)),CGFloat(r.i(0...200)))) { if NSBitmapImageRep(data:d)?.pixelsWide != w { fail("wallpaper has wrong size") } } else { fail("wallpaper not rendered") }
    case "glyphs":
      let ph=image(&r,r.i(1...200),r.i(1...40)); note("\(ph.width)x\(ph.height)")
      for g in ItemImageStore27.fuzz(ph,(0..<r.i(0...5)).map{_ in CGRect(x:r.i(-20...200),y:r.i(-3...3),width:r.i(0...60),height:r.i(0...45))},r.b(),r.pick([1,2,3])) where g.width<1 { fail("empty glyph") }
    case "service":
      let w=WindowInfo.createWindows(option:.onScreen).randomElement(using:&r)!; let q=MenuBarItemService.Request.sourcePID(w); note("service")
      guard case .sourcePID(let back)? = try? dec.decode(MenuBarItemService.Request.self,from:enc.encode(q)), back==w else { fail("window lost in transit"); break }
      if let x=try? dec.decode(MenuBarItemService.Request.self,from:mutated(q,&r,r.i(1...4))), case .sourcePID(let win)=x { _=win.hashValue; _=win.owningApplication; if n%50==0 { _=SourcePIDCache.shared.pid(for:win) } }
      _=try? dec.decode(MenuBarItemService.Response.self,from:mutated(MenuBarItemService.Response.sourcePID(5),&r,2))
    case "hover":
      let far: [Double]=[.nan,.infinity,-1e300,1e300]; let p=CGPoint(x:r.i(0...9)==0 ? r.pick(far) : Double(r.i(-4000...4000)),y:r.i(0...9)==0 ? r.pick(far) : Double(r.i(-50...50))); note("\(p)")
      let l=HIDEventManager.MouseLocation(CGEvent(mouseEventSource:nil,mouseType:.mouseMoved,mouseCursorPosition:p,mouseButton:.left)!); let h=state.hidEventManager
      for s in NSScreen.screens { let bar=h.isMouseInsideMenuBar(appState:state,screen:s,at:l); let empty=h.isMouseInsideEmptyMenuBarSpace(appState:state,screen:s,at:l)
        if empty && !bar { fail("empty bar space outside the bar") }; if empty && (h.isMouseInsideMenuBarItem(appState:state,screen:s,at:l)||h.isMouseInsideNotch(appState:state,screen:s,at:l)) { fail("empty space over an item or notch") }; h.fuzzHover(state,s,l) }
      if n%50==0 { await ms(8) }
    default: fatalError() }
    n+=1; seed+=1; if n%25==0 { await Task.yield() }
  }
  if target=="concealer" { print("writes",GroupPreferences27.fuzzWrites) }
  print(label,"cases",n,bad.map{"\($0.key): \($0.value.0)x, first seed \($0.value.1)"}); clear(); fuzzDefaults.removePersistentDomain(forName:"com.example.IceFuzz.\(getpid())"); try? FileManager.default.removeItem(atPath:GroupPreferences27.fuzzDirectory); fflush(stdout); exit(0)
}
NSApplication.shared.setActivationPolicy(.prohibited)
if #available(macOS 27.0, *) { Task { @MainActor in await run() } }
NSApp.run()
