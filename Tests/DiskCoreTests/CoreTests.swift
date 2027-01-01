import XCTest
@testable import DiskCore

final class CoreTests: XCTestCase {
    let base = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    var root: Root { Root(base.path, "Codex") }
    let fm = FileManager.default
    override func setUpWithError() throws {
        try fm.createDirectory(at:base,withIntermediateDirectories:true)
    }
    override func tearDownWithError() throws { try fm.removeItem(at:base) }
    @discardableResult func write(_ path:String) throws -> URL {
        let url = base.appendingPathComponent(path)
        try fm.createDirectory(at:url.deletingLastPathComponent(),withIntermediateDirectories:true)
        try Data(repeating: 53,count:12001).write(to:url)
        return url
    }
    func testDedup() throws {
        let file = try write("folder/.hidden")
        try fm.linkItem(at:file,to:base.appendingPathComponent("link"))
        try fm.createSymbolicLink(at:base.appendingPathComponent("cycle"),withDestinationURL:base)
        let snap = try DiskCore.Scanner.scan([root,root])
        XCTAssertTrue(snap.complete)
        XCTAssertEqual(snap.entries.reduce(0) { $0+$1.files },1)
        var st = stat()
        XCTAssertEqual(lstat(file.path,&st),0)
        XCTAssertEqual(snap.total,st.st_blocks*512)
        XCTAssertGreaterThan(snap.total,0)
    }
    func testNestedRootsAndWorktrees() throws {
        try write("worktrees/a/node_modules/a")
        try write("worktrees/b/output")
        try write("cache/child/file")
        let snap = try DiskCore.Scanner.scan([root,Root(base.path+"/cache/child","Other")])
        XCTAssertEqual(snap.entries.count,3)
        XCTAssertEqual(Set(snap.entries.filter(\.workspace).map(\.name)),["a","b"])
        XCTAssertEqual(snap.entries.filter { $0.source == "Other" }.first?.name,"file")
        let detail = try DiskCore.Scanner.scan([root],detail:true)
        XCTAssertEqual(detail.entries.count,2)
        XCTAssertEqual(detail.total,snap.total)
    }
    func testHistory() throws {
        let file = try write("cache/file")
        var history = History()
        let one = try DiskCore.Scanner.scan([root])
        history.record(one)
        XCTAssertNil(history.baseline(day:false))
        try fm.removeItem(at:file)
        try write("logs/file")
        let two = try DiskCore.Scanner.scan([root])
        history.record(two)
        let saved = try JSONDecoder().decode(History.self,from:JSONEncoder().encode(history))
        let rows = Change.rows(two,saved.baseline(day:false))
        XCTAssertEqual(rows.count,2)
        XCTAssertEqual(rows.first(where: \.removed)?.delta,-one.total)
        XCTAssertEqual(rows.first(where: { !$0.removed })?.delta,two.total)
        history.record(try DiskCore.Scanner.scan([Root(base.path,Root.custom)]))
        XCTAssertNil(history.baseline(day:true))
    }
    func testPartialScan() throws {
        let snap = try DiskCore.Scanner.scan([Root(base.path+"/missing",Root.custom)])
        XCTAssertFalse(snap.complete)
        XCTAssertEqual(snap.skipped,1)
        var history = History()
        history.record(snap)
        history.record(snap)
        XCTAssertNil(history.baseline(day:false))
    }
    func testLocalScan() throws {
        guard ProcessInfo.processInfo.environment["AGENTDISK_CHECK"] != nil else { throw XCTSkip("Optional local scan") }
        let s = try DiskCore.Scanner.scan(Root.defaults())
        print("Scanned",s.entries.count,"items,",s.total,"bytes. Skipped:",s.skipped)
        for (name, items) in Dictionary(grouping:s.entries,by:\.source) {
            print(name,items.reduce(0){$0+$1.bytes})
        }
        XCTAssertGreaterThan(s.total,0)
    }
}
