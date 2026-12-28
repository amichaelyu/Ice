import CoreGraphics
import Foundation
import Testing
@testable import IceMacOS27Core

/// Random inputs against the rules the core code promises to keep.
///
/// Repeatable: a failure names its seed. `ICE_FUZZ_SEED` picks the first seed and
/// `ICE_FUZZ_ITERATIONS` how many are tried.
@Suite("Fuzz27")
struct Fuzz27Tests {
    struct Random: RandomNumberGenerator {
        var state: UInt64

        mutating func next() -> UInt64 { // SplitMix64
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }

        mutating func int(_ range: ClosedRange<Int>) -> Int { Int.random(in: range, using: &self) }
        mutating func bool() -> Bool { Bool.random(using: &self) }
        mutating func chance(_ percent: Int) -> Bool { int(1...100) <= percent }

        /// Mostly plausible coordinates, sometimes ones no sane application would report.
        mutating func coordinate(hostile: Bool = true) -> CGFloat {
            if hostile, chance(8) {
                return [CGFloat.nan, .infinity, -.infinity, 1e300, -1e300, .greatestFiniteMagnitude, 0, -0.0, .leastNonzeroMagnitude]
                    .randomElement(using: &self)!
            }
            return CGFloat(int(-4000...4000)) / (bool() ? 1 : 2)
        }

        mutating func rect(hostile: Bool = true) -> CGRect {
            if hostile, chance(3) {
                return [CGRect.null, .infinite, .zero].randomElement(using: &self)!
            }
            let size = CGFloat(int(0...120))
            return CGRect(
                x: coordinate(hostile: hostile), y: CGFloat(int(-50...50)),
                width: hostile && chance(8) ? coordinate() : size, height: CGFloat(int(0...40))
            )
        }

        mutating func rects(hostile: Bool = true, max: Int = 8) -> [CGRect] {
            (0..<int(0...max)).map { _ in rect(hostile: hostile) }
        }

        mutating func bundles(_ percent: Int = 50) -> Set<String> {
            Set(Fuzz27Tests.bundles.filter { _ in chance(percent) })
        }

        mutating func section() -> MacOS27Section { MacOS27Section.allCases.randomElement(using: &self)! }

        mutating func pixels(_ width: Int, _ height: Int) -> [UInt8] {
            let flat = UInt8(int(0...255))
            let style = int(0...3)
            return (0..<(width * height * 4)).map { _ in
                switch style {
                case 0: UInt8(int(0...255))
                case 1: flat
                case 2: chance(20) ? 255 : flat
                default: bool() ? 0 : 255
                }
            }
        }
    }

    static let bundles = (0..<8).map { "com.example.app\($0)" }

    static func fuzz(_ iterations: Int, _ body: (inout Random, UInt64) throws -> Void) rethrows {
        let environment = ProcessInfo.processInfo.environment
        let first = environment["ICE_FUZZ_SEED"].flatMap(UInt64.init) ?? 1
        let count = environment["ICE_FUZZ_ITERATIONS"].flatMap(Int.init) ?? iterations
        for seed in first..<(first + UInt64(count)) {
            var random = Random(state: seed)
            try body(&random, seed)
        }
    }

    // MARK: Switches

    static func list(_ states: [String: Bool], _ random: inout Random) -> [Any] {
        var array = [Any]()
        for (bundleID, isAllowed) in states.sorted(by: { $0.key < $1.key }) {
            if random.chance(15) { // Entries Ice must pass back untouched.
                let odd: [Any] = [["adhocBinary": ["_0": ["relative": "file:///x"]]], ["isAllowed": true]]
                array += random.bool() ? odd : ["junk", 7]
            }
            let key: [String: Any] = ["bundle": ["_0": bundleID]]
            array += [key, ["location": key, "menuItemLocations": [key], "isAllowed": isAllowed] as [String: Any]]
        }
        if random.chance(10) {
            array.append("unpaired")
        }
        return array
    }

    @Test("Switch changes reach exactly what was asked, and change nothing else")
    func switchChanges() {
        Self.fuzz(2000) { random, seed in
            let states = Dictionary(uniqueKeysWithValues: random.bundles(70).map { ($0, random.bool()) })
            let (recorded, concealed, managed) = (random.bundles(30), random.bundles(40), random.bundles(40))
            let array = Self.list(states, &random)
            let before = TrackedApplications27.allowedStates(in: array)
            #expect(before == states, "seed \(seed)")
            func changes(_ states: [String: Bool]) -> TrackedApplications27.Changes {
                TrackedApplications27.changes(states: states, recorded: recorded, concealed: concealed, managed: managed)
            }
            let wanted = changes(before)
            let off = TrackedApplications27.settingAllowed(false, for: wanted.disallow, in: array)
            let on = TrackedApplications27.settingAllowed(true, for: wanted.allow, in: off.array)
            #expect(off.changed == wanted.disallow && on.changed == wanted.allow, "seed \(seed)")
            let after = TrackedApplications27.allowedStates(in: on.array)
            for (bundleID, was) in states {
                let expected = concealed.contains(bundleID) ? false : recorded.union(managed).contains(bundleID) ? true : was
                #expect(after[bundleID] == expected, "seed \(seed) \(bundleID)")
            }
            #expect(after.count == states.count && on.array.count == array.count, "seed \(seed)")
            #expect(changes(after).isEmpty, "seed \(seed): not settled after one pass")
        }
    }

    @Test("Damaged lists are survived")
    func damagedLists() throws {
        try Self.fuzz(1500) { random, seed in
            let states = Dictionary(uniqueKeysWithValues: random.bundles(70).map { ($0, random.bool()) })
            let array = Self.list(states, &random)
            var data = try TrackedApplications27.encode(array)
            let intact = try #require(TrackedApplications27.decode(data))
            #expect((intact as NSArray).isEqual(to: array), "seed \(seed)")
            for _ in 0..<random.int(1...6) {
                data[random.int(0...(data.count - 1))] = UInt8(random.int(0...255))
            }
            if random.chance(20) {
                data = data.prefix(random.int(0...data.count))
            }
            if let decoded = TrackedApplications27.decode(data) {
                _ = TrackedApplications27.settingAllowed(random.bool(), for: Set(Self.bundles), in: decoded)
            }
        }
    }

    /// MenuBarAgent, the user and Ice all change the bar at random; once they stop, the switches
    /// must settle on what Ice wants. Mirrors how `Concealer27` puts the pieces together.
    @Test("The switches always settle after outside changes")
    func switchesSettle() {
        Self.fuzz(1000) { random, seed in
            var layout = Dictionary(uniqueKeysWithValues: Self.bundles.map { ($0, random.section()) })
            var states = Dictionary(uniqueKeysWithValues: random.bundles(70).map { ($0, true) })
            var recorded = Set<String>()
            var pacer = WritePacer27<Set<String>>(minimumSpacing: 0.7)
            var limiter = CorrectionLimiter27(limit: 10, interval: 60)
            var reveal = RevealState27.allHidden
            var (now, checkAt, writes) = (0.0, Double?.none, [Double]())
            var managed: Set<String> { SectionLayout27.bundles(in: [.hidden, .alwaysHidden], layout: layout) }
            var concealed: Set<String> {
                ConcealmentPlanner27.effectivelyConcealed(sets: ConcealmentPlanner27.concealedSets(layout: layout, state: reveal))
            }
            func changes(_ target: Set<String>) -> TrackedApplications27.Changes {
                TrackedApplications27.changes(states: states, recorded: recorded, concealed: target, managed: managed)
            }
            func apply(_ target: Set<String>) {
                let wanted = changes(target)
                for bundleID in wanted.disallow { states[bundleID] = false }
                for bundleID in wanted.allow { states[bundleID] = true }
                recorded = wanted.disallow.union(wanted.alreadyOff)
                pacer.didApply(target, wrote: !wanted.isEmpty, at: now)
                if !wanted.isEmpty {
                    writes.append(now)
                    checkAt = now + 0.1
                }
            }
            func request(isCorrection: Bool = false) {
                if case .writeNow = pacer.request(concealed, at: now, isCorrection: isCorrection) { apply(concealed) }
            }
            func tick(_ step: Double) {
                now += step
                if let due = pacer.takeDue(at: now) { apply(due) }
                if let at = checkAt, now >= at {
                    checkAt = nil
                    guard pacer.pending == nil else {
                        checkAt = now + 0.1
                        return
                    }
                    guard !changes(concealed).isEmpty else { return }
                    if let retryAt = limiter.take(at: now) {
                        checkAt = max(retryAt, now + 0.8)
                    } else {
                        request(isCorrection: true)
                    }
                }
            }
            request()
            for _ in 0..<60 {
                switch random.int(0...4) {
                case 0:
                    reveal = [.allHidden, .hiddenRevealed, .allRevealed].randomElement(using: &random)!
                    request()
                case 1:
                    layout[Self.bundles.randomElement(using: &random)!] = random.section()
                    request()
                    checkAt = now + 0.1
                case 2, 3: // MenuBarAgent resets a switch, or starts tracking an application.
                    states[Self.bundles.randomElement(using: &random)!] = random.chance(80)
                    checkAt = now + 0.1
                default: break
                }
                tick(Double(random.int(1...30)) / 20)
            }
            for _ in 0..<200 { tick(0.5) }
            #expect(changes(concealed).isEmpty, "seed \(seed)")
            #expect(zip(writes, writes.dropFirst()).allSatisfy { $1 - $0 >= 0.7 - 1e-9 }, "seed \(seed): writes too close")
        }
    }

    @Test("The limiter never allows more than its limit in any stretch")
    func limiter() {
        Self.fuzz(500) { random, seed in
            var limiter = CorrectionLimiter27(limit: random.int(1...5), interval: Double(random.int(1...20)))
            var (now, taken) = (0.0, [Double]())
            for _ in 0..<100 {
                now += Double(random.int(0...30)) / 10
                if let retryAt = limiter.take(at: now) {
                    #expect(retryAt > now, "seed \(seed)")
                } else {
                    taken.append(now)
                }
                #expect(taken.filter { now < $0 + limiter.interval }.count <= limiter.limit, "seed \(seed)")
            }
        }
    }

    // MARK: Layout and Geometry

    @Test("Layouts and concealed sets agree with each other")
    func layouts() {
        Self.fuzz(2000) { random, seed in
            let layout = Dictionary(uniqueKeysWithValues: random.bundles(80).map { ($0, random.section()) })
            let shown = random.bundles(20)
            func concealed(_ state: RevealState27) -> Set<String> {
                ConcealmentPlanner27.effectivelyConcealed(
                    sets: ConcealmentPlanner27.concealedSets(layout: layout, state: state, temporarilyShown: shown)
                )
            }
            #expect(concealed(.allRevealed).isEmpty, "seed \(seed)")
            #expect(concealed(.hiddenRevealed).isSubset(of: concealed(.allHidden)), "seed \(seed)")
            #expect(concealed(.allHidden).isDisjoint(with: shown), "seed \(seed)")
            #expect(concealed(.hiddenRevealed).allSatisfy { layout[$0] == .alwaysHidden }, "seed \(seed)")
            #expect(concealed(.allHidden).allSatisfy { layout[$0] != .visible }, "seed \(seed)")
            let positions = Dictionary(uniqueKeysWithValues: random.bundles().map { id in
                (id, (0..<random.int(0...4)).map { _ in random.coordinate() })
            })
            _ = SectionLayout27.seededLayout(
                preferredPositions: positions, hiddenDivider: random.coordinate(),
                alwaysHiddenDivider: random.bool() ? random.coordinate() : nil
            )
        }
    }

    @Test("Drops never move an item to the section it is in, nor without the hidden section shown")
    func drops() {
        Self.fuzz(5000) { random, seed in
            let runs = DropSection27.Runs(visible: random.rects(), hidden: random.rects(), alwaysHidden: random.rects())
            let current = random.section()
            let (dropped, picked) = (random.rect(), random.bool() ? random.rect() : nil)
            let revealed = random.bool()
            let result = DropSection27.section(dropped: dropped, picked: picked, runs: runs, current: current, hiddenRevealed: revealed)
            #expect(result != current, "seed \(seed)")
            #expect(revealed || result == nil, "seed \(seed)")
            _ = DropSection27.nearest(to: CGPoint(x: random.coordinate(), y: 0), in: runs.visible)
            _ = DropSection27.judgedFrame(dropped, overflowButton: picked)
        }
    }

    @Test("Geometry from other applications never crashes, and areas stay on their display")
    func geometry() {
        Self.fuzz(5000) { random, seed in
            let display = CGRect(x: CGFloat(random.int(-4000...4000)), y: 0, width: CGFloat(random.int(1...4000)), height: 1000)
            let point = CGPoint(x: random.coordinate(), y: random.coordinate())
            let frames = random.rects()
            let items = frames.map { ItemHitTest27.Item(frame: $0, ownerPID: pid_t(random.int(1...4)), isOnScreen: random.bool()) }
            let edge = random.bool() ? random.coordinate() : nil
            if ItemHitTest27.isInsideItemsArea(
                point: point, displayBounds: display, items: items, concealedPIDs: [1], systemFrames: random.rects(), rememberedLeftEdge: edge
            ) {
                #expect(display.minX...display.maxX ~= point.x, "seed \(seed)")
            }
            _ = ItemHitTest27.isInsideItem(point: point, items: items, concealedPIDs: [1], systemFrames: frames)
            _ = ClockBridgeZone27.shouldBridge(click: point, systemItemFrames: frames, isConcealing: true)
            let area = ApplicationMenuArea27.area(
                menuFrame: random.rect(), ownerDisplay: display, display: display, barHeight: 30,
                itemsLeftEdge: edge, rememberedReach: random.bool() ? random.coordinate() : nil
            )
            #expect(area.minX == display.minX && area.width >= 0 && area.width <= display.width, "seed \(seed): \(area)")
            let indicator = CaptureIndicator27.frame(barFrame: display, leftEdgeOfItems: edge, width: 20, gap: 4)
            #expect(indicator.minX >= display.minX, "seed \(seed): \(indicator)")
            _ = FocusIndicator27.frame(
                barFrame: display, leftEdgeOfItems: edge, captureIndicatorFrame: random.rect(), width: 20, gap: 4
            )
            let notch = StuckOverflow27.notchSpan(
                displayBounds: display, leftAreaWidth: random.coordinate(), rightAreaWidth: random.coordinate()
            )
            _ = StuckOverflow27.isStuck(visibleItemFrames: frames, chevronFrame: nil, notchSpan: notch)
            for frame in frames {
                _ = ItemDrawing27.isDrawn(itemFrame: frame, activeDisplayBounds: display, chevronFrame: random.rect())
                if let checked = FrameSanity27.checked(frame) {
                    _ = Int(checked.minX) + Int(checked.maxX) + Int(checked.width)
                }
                if let crop = ItemImages27.cropRect(itemFrame: frame, stripFrame: display, scale: 2) {
                    #expect(crop.minX >= 0 && crop.minY >= 0 && crop.maxX.isFinite, "seed \(seed): \(frame) \(crop)")
                }
            }
        }
    }

    @Test("An item placed between two others gets a position between theirs")
    func order() {
        Self.fuzz(5000) { random, seed in
            let (a, b) = (Double(random.int(0...2000)) / 2, Double(random.int(0...2000)) / 2)
            if a > b, let position = ItemOrder27.position(left: a, right: b) {
                #expect(position < a && position > b, "seed \(seed): \(b) < \(position) < \(a)")
            }
            // Nothing is right of 0: MenuBarAgent has not been seen to save a negative position.
            if a > 0, let position = ItemOrder27.position(left: a, right: nil) {
                #expect(position < a, "seed \(seed): \(position) is not right of \(a)")
            }
            if let position = ItemOrder27.position(left: nil, right: b) {
                #expect(position > b, "seed \(seed)")
            }
        }
    }

    // MARK: Pixels and Data

    @Test("Image rules survive any tile and keep its size")
    func images() {
        Self.fuzz(150) { random, seed in
            let (width, height) = (random.int(0...24), random.int(0...16))
            let pixels = random.pixels(width, height)
            let background = ItemImages27.backgroundColor(pixels: pixels, width: width, height: height)
            let tone: ItemImages27.GlyphTone? = [.light, .dark, nil].randomElement(using: &random)!
            let cut = ItemImages27.removingBackground(pixels: pixels, width: width, height: height, background: background, tone: tone)
            let marks = ItemImages27.droppingFaintMarks(pixels: cut, width: width, height: height)
            let cleared = ItemImages27.clearingFaintAlpha(pixels: pixels)
            let tinted = ItemImages27.tinted(pixels: marks, colour: (1, 2, 3))
            #expect([cut, marks, cleared, tinted].allSatisfy { $0.count == pixels.count }, "seed \(seed)")
            #expect(ItemImages27.clearingFaintAlpha(pixels: cleared) == cleared, "seed \(seed)")
            #expect(ItemImages27.droppingFaintMarks(pixels: marks, width: width, height: height) == marks, "seed \(seed)")
            if let columns = ItemImages27.glyphColumns(pixels: marks, width: width, height: height) {
                #expect(columns.lowerBound >= 0 && columns.upperBound < width, "seed \(seed)")
            }
            _ = ItemImages27.isMonochrome(pixels: pixels)
            _ = ItemImages27.isFaded(pixels: marks, width: width, height: height)
            _ = ItemImages27.keepsTheBar(pixels: marks, width: width, height: height)
            _ = ItemImages27.toneVotes(pixels: pixels, width: width, height: height)
        }
    }

    @Test("A damaged Focus database is survived")
    func focus() throws {
        let assertions = Data(#"{"data":[{"storeAssertionRecords":[{"assertionDetails":{"assertionDetailsModeIdentifier":"m"},"assertionStartDateTimestamp":5}]}]}"#.utf8)
        let modes = Data(#"{"data":[{"modeConfigurations":{"m":{"mode":{"name":"Work","symbolImageName":"x","tintColorName":"y"}}}}]}"#.utf8)
        #expect(FocusIndicator27.activeMode(assertions: assertions, modeConfigurations: modes)?.name == "Work")
        Self.fuzz(3000) { random, seed in
            func damaged(_ data: Data) -> Data {
                var data = data
                for _ in 0..<random.int(0...3) {
                    data[random.int(0...(data.count - 1))] = [0x5B, 0x5D, 0x7B, 0x7D, 0x22, 0x30, 0x6E, 0xFF].randomElement(using: &random)!
                }
                return data
            }
            if let mode = FocusIndicator27.activeMode(assertions: damaged(assertions), modeConfigurations: damaged(modes)) {
                #expect(!mode.name.isEmpty && !mode.symbolName.isEmpty && !mode.identifier.isEmpty, "seed \(seed)")
            }
        }
    }
}
