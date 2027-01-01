import XCTest
@testable import DiskCore

final class CleanupTests: XCTestCase {
    let fm = FileManager.default
    let base = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(UUID().uuidString)
    var root: Root { Root(base.path,Root.custom) }
    let old = Date(timeIntervalSinceNow:-86400*20)
    override func setUpWithError() throws { try fm.createDirectory(at:base,withIntermediateDirectories:true) }
    override func tearDownWithError() throws { try fm.removeItem(at:base) }

    func put(_ path:String, _ text:String = "temporary data") throws {
        let url = base.appendingPathComponent(path)
        try fm.createDirectory(at:url.deletingLastPathComponent(),withIntermediateDirectories:true)
        try Data(text.utf8).write(to:url)
    }
    func age(_ dir:String) throws {
        let url = base.appendingPathComponent(dir)
        for case let item as URL in fm.enumerator(at:url,includingPropertiesForKeys:nil)! {
            try fm.setAttributes([.modificationDate:old],ofItemAtPath:item.path)
        }
        try fm.setAttributes([.modificationDate:old],ofItemAtPath:url.path)
    }
    func seed() throws {
        try put("package.json"); try put("package-lock.json")
        try put("node_modules/test/module.js"); try age("node_modules")
    }
    func candidate() throws -> Candidate { try XCTUnwrap(Cleanup.analyze([root]).items.first) }
    func move(_ item:Candidate) throws -> Receipt {
        try Cleanup.move(item,signer:{ _ in true },activeCheck:{ _ in }) { source in
            let dest = base.appendingPathComponent("test-bin")
            try fm.moveItem(at:source,to:dest)
            return dest.path
        }
    }
    func git(_ args:String...) throws {
        let p = Process()
        p.executableURL = URL(fileURLWithPath:"/usr/bin/git")
        p.arguments = ["-C",base.path,"-c","user.name=Test","-c","user.email=test@example.invalid","-c","core.hooksPath=/dev/null"] + args
        p.environment = ["HOME":base.path,"GIT_CONFIG_GLOBAL":"/dev/null","GIT_CONFIG_NOSYSTEM":"1","PATH":"/usr/bin:/bin"]
        try p.run(); p.waitUntilExit()
        XCTAssertEqual(p.terminationStatus,0)
    }
    func testPreviewAndRestore() throws {
        try seed()
        let a = try candidate()
        XCTAssertNil(a.reason)
        XCTAssertEqual(a.kind,.dependencies)
        XCTAssertTrue(fm.fileExists(atPath:a.path))
        let record = try move(a)
        XCTAssertFalse(fm.fileExists(atPath:a.path))
        let decoded = try JSONDecoder().decode(Receipt.self,from:JSONEncoder().encode(record))
        try Cleanup.restore(decoded)
        XCTAssertTrue(fm.fileExists(atPath:a.path+"/test/module.js"))
        XCTAssertThrowsError(try Cleanup.restore(decoded))
    }
    func testNeverOverwrite() throws {
        try seed()
        let record = try move(candidate())
        try put("node_modules/keep")
        XCTAssertThrowsError(try Cleanup.restore(record))
        XCTAssertTrue(fm.fileExists(atPath:record.path+"/keep"))
        XCTAssertTrue(fm.fileExists(atPath:record.destination!))
    }
    func testModifiedAndReplaced() throws {
        try seed()
        let a = try candidate()
        try put("node_modules/test/module.js","different")
        XCTAssertThrowsError(try move(a))
        XCTAssertNotNil(try candidate().reason)
        try fm.moveItem(atPath:a.path,toPath:base.path+"/old")
        try fm.createSymbolicLink(atPath:a.path,withDestinationPath:base.path+"/old")
        XCTAssertThrowsError(try move(a))
        XCTAssertTrue(try Cleanup.analyze([root]).items.isEmpty)
    }
    func testRulesAndNestedProtection() throws {
        try put("foo/node_modules/data")
        try put("bar/target/data")
        try put("bar/Cargo.toml")
        try put("build/data")
        try put("dist/app")
        try put("sessions/data")
        XCTAssertTrue(try Cleanup.analyze([root]).items.isEmpty)
        try put("bar/target/CACHEDIR.TAG")
        try age("bar/target")
        XCTAssertNil(try candidate().reason)
        try put("bar/target/foo/.git/index"); try age("bar/target")
        XCTAssertNotNil(try candidate().reason)
    }
    func testActiveCheckFailure() throws {
        try seed()
        let a = try candidate()
        XCTAssertThrowsError(try Cleanup.move(a,activeCheck:{ _ in throw CheckFailure("busy") }) { _ in XCTFail(); return nil })
        XCTAssertTrue(fm.fileExists(atPath:a.path))
    }
    func testGit() throws {
        try seed()
        try git("init","-q")
        XCTAssertNotNil(try candidate().reason)
        try put(".gitignore","node_modules/\n")
        try git("add",".")
        try git("commit","-qm","init")
        XCTAssertNil(try candidate().reason)
        let a = try candidate()
        try put("new.swift")
        XCTAssertNotNil(try candidate().reason)
        XCTAssertThrowsError(try move(a))
        try git("add","-f","node_modules/test/module.js")
        XCTAssertEqual(try candidate().reason,"包含 Git 跟踪文件")
    }
    func testLinkedTree() throws {
        try git("init","-q")
        try put("source.swift")
        try git("add",".")
        try git("commit","-qm","initial")
        try git("worktree","add","--detach","-q","linked")
        try age("linked")
        let a = try candidate()
        XCTAssertEqual(a.kind,.worktree)
        XCTAssertGreaterThanOrEqual(a.days,14)
        XCTAssertNotNil(a.reason)
        XCTAssertThrowsError(try move(a))
    }
    func testActualTrashAndBusyDirectory() throws {
        guard ProcessInfo.processInfo.environment["AGENTDISK_TRASH_CHECK"] != nil else { throw XCTSkip("Explicit macOS Trash integration test") }
        try seed()
        let a = try candidate()
        let handle = try FileHandle(forReadingFrom:base.appendingPathComponent("node_modules/test/module.js"))
        XCTAssertThrowsError(try Cleanup.checkUsage(a.path))
        try handle.close()
        try Cleanup.checkUsage(a.path)
        let receipt = try Cleanup.trash(a)
        XCTAssertFalse(fm.fileExists(atPath:a.path))
        try Cleanup.restore(receipt)
        XCTAssertTrue(fm.fileExists(atPath:a.path+"/test/module.js"))
    }
    func testAppCacheScopeAndOwner() throws {
        let app = "Library/Application Support/Codex"
        let codex = Root(base.path+"/"+app,"Codex")
        try put(app+"/Default/Partitions/main/Cache/Cache_Data/index")
        try put(app+"/Code Cache/js/a")
        try put(app+"/GPUCache/data_0")
        try put(app+"/GPUCache/index")
        try put(app+"/Service Worker/CacheStorage/info")
        try put(app+"/Default/IndexedDB/data")
        try put(app+"/Arbitrary/Cache/Cache_Data/index")
        try put(app+"/Default/Cache/custom.txt")
        let busy = try Cleanup.analyze([codex],owners:Owners(commands:"/Applications/ChatGPT.app/Contents/MacOS/ChatGPT"))
        XCTAssertEqual(busy.items.count,4)
        XCTAssertEqual(busy.items.filter(\.waitingForExit).count,3)
        XCTAssertTrue(busy.items.allSatisfy { $0.reason != nil })
        let free = try Cleanup.analyze([codex],owners:Owners(commands:"/bin/ps"))
        XCTAssertEqual(free.items.filter(\.canBulkSelect).count,3)
        XCTAssertEqual(free.total,try DiskCore.Scanner.scan([codex]).total)
        let unknown = try Cleanup.analyze([codex],owners:Owners(commands:nil))
        XCTAssertFalse(unknown.items.contains(where:\.canBulkSelect))
        XCTAssertTrue(try Cleanup.analyze([root]).items.isEmpty)
    }
    func testOldCLI() throws {
        let dir = ".local/share/claude/versions/"
        let root = Root(base.path+"/.local/share/claude","Claude Code")
        for name in ["2.1.9","2.1.10","2.1.11","2.1.10.bak"] {
            try put(dir+name)
            try fm.setAttributes([.posixPermissions:0o755],ofItemAtPath:base.path+"/"+dir+name)
        }
        try put(dir+"2.1.7","")
        try age(dir)
        let entry = base.appendingPathComponent(".local/bin/claude")
        try fm.createDirectory(at:entry.deletingLastPathComponent(),withIntermediateDirectories:true)
        func link(_ version:String) throws {
            try fm.createSymbolicLink(at:entry,withDestinationURL:base.appendingPathComponent(dir+version))
        }
        try link("2.1.10")
        let missing = try Cleanup.analyze([root],owners:Owners(commands:nil),signer:{ _ in true })
        XCTAssertTrue(missing.items.allSatisfy { $0.reason != nil })
        for name in ["2.1.9","2.1.10","2.1.11"] {
            try fm.setAttributes([.modificationDate:Date(timeIntervalSinceNow:-86400*60)],ofItemAtPath:base.path+"/"+dir+name)
        }
        let unsigned = try Cleanup.analyze([root],owners:Owners(commands:nil),signer:{ _ in false })
        XCTAssertTrue(unsigned.items.allSatisfy { $0.reason != nil })
        let found = try Cleanup.analyze([root],owners:Owners(commands:nil),signer:{ _ in true })
        XCTAssertEqual(found.items.filter { $0.reason == nil }.map(\.name),["2.1.9"])
        XCTAssertFalse(found.items.contains(where:\.canBulkSelect))
        let old = try XCTUnwrap(found.items.first)
        try fm.removeItem(at:entry)
        XCTAssertThrowsError(try move(old))
        try link("2.1.9")
        XCTAssertThrowsError(try move(old))
        try fm.removeItem(at:entry)
        try link("2.1.10")
        let receipt = try move(old)
        try Cleanup.restore(receipt)
        XCTAssertTrue(fm.isExecutableFile(atPath:old.path))
    }
    func testCatalogAndBackups() throws {
        try put(".codex/cache/remote_plugin_catalog/1234567890123456.json")
        try put(".codex/cache/codex_app_directory/custom.json")
        try put(".codex/cache/unrelated/db")
        try put(".gemini/antigravity/scratch/raw-backup/file")
        try put(".gemini/antigravity-ide/browser_recordings/video")
        let review = try Cleanup.analyze(Root.defaults(home:base.path),owners:Owners(commands:"/bin/ps"))
        XCTAssertEqual(review.items.count,4)
        XCTAssertEqual(review.items.filter(\.canBulkSelect).map(\.name),["remote_plugin_catalog"])
        for item in review.items where item.kind.informational { XCTAssertThrowsError(try move(item)) }
    }
    func testLocalInventory() throws {
        guard ProcessInfo.processInfo.environment["AGENTDISK_CHECK"] != nil else { throw XCTSkip() }
        let result = try Cleanup.analyze(Root.defaults())
        print("Review:",result.items.count,"items, skipped",result.skipped,"total",result.total,"large",result.largeFiles.count)
        print("Owners",Owners.current().running as Any)
        print("Now",result.items.filter {$0.reason == nil}.reduce(0){$0+$1.bytes}, "Later",result.items.filter(\.waitingForExit).reduce(0){$0+$1.bytes})
        for item in result.items {
            print(item.source,item.kind.rawValue,item.bytes,item.days,item.reason ?? "eligible")
        }
    }
}
