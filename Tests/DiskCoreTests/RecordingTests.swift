import Foundation
import XCTest
@testable import DiskCore

final class RecordingTests: XCTestCase {
    let base = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(UUID().uuidString)
    let fm = FileManager.default
    let offline = Owners(commands:"/bin/ps")
    let old = Date(timeIntervalSinceNow:-7*86400)
    var roots:[Root] { Root.defaults(home:base.path) }
    func dir(_ source:String, _ id:String = "session") -> URL {
        base.appendingPathComponent(".gemini/antigravity"+source+"/browser_recordings/"+id)
    }
    func seed(_ source:String, _ id:String = "session", last:UInt8 = 1) throws {
        let d = dir(source,id)
        try fm.createDirectory(at:d,withIntermediateDirectories:true)
        var data = Data(repeating:7,count:300_000)
        data.append(last)
        for name in ["1.jpg","2.jpg"] {
            let frame = d.appendingPathComponent(name)
            try data.write(to:frame)
            try fm.setAttributes([.modificationDate:old],ofItemAtPath:frame.path)
        }
        try fm.setAttributes([.modificationDate:old],ofItemAtPath:d.path)
    }
    override func setUpWithError() throws {
        for suffix in ["","-ide","-backup"] { try seed(suffix) }
    }
    override func tearDownWithError() throws { try fm.removeItem(at:base) }
    func eligible() throws -> [Candidate] {
        try Cleanup.analyze(roots,owners:offline).items.filter { $0.reason == nil }
    }
    func move(_ item:Candidate) throws -> Receipt {
        try Cleanup.move(item,owners:{self.offline},activeCheck:{ _ in }) { url in
            let dest = base.appendingPathComponent(UUID().uuidString)
            try fm.moveItem(at:url,to:dest)
            return dest.path
        }
    }
    func testManualSelectionKeepsPrimaryAndSupportsRestore() throws {
        let items = try eligible()
        XCTAssertEqual(items.count,2)
        XCTAssertTrue(items.allSatisfy { $0.kind == .recordingCopy && $0.files == 2 && !$0.canBulkSelect && $0.originalRecording == dir("").path })
        let primary = try XCTUnwrap(Cleanup.analyze(roots,owners:offline).items.first { $0.kind == .recordings })
        XCTAssertThrowsError(try move(primary))
        let one = try move(try XCTUnwrap(items.first))
        XCTAssertEqual(try eligible().count,1)
        let two = try move(try XCTUnwrap(items.last))
        XCTAssertTrue(try eligible().isEmpty)
        XCTAssertTrue(fm.fileExists(atPath:dir("").appendingPathComponent("1.jpg").path))
        try Cleanup.restore(one)
        try Cleanup.restore(two)
        XCTAssertTrue(fm.fileExists(atPath:dir("-ide").path))
        XCTAssertTrue(fm.fileExists(atPath:dir("-backup").path))
    }
    func testDifferentFinalByteAndMissingFrame() throws {
        try seed("-ide",last:2)
        try fm.removeItem(at:dir("-backup").appendingPathComponent("2.jpg"))
        try fm.setAttributes([.modificationDate:old],ofItemAtPath:dir("-backup").path)
        XCTAssertTrue(try eligible().isEmpty)
    }
    func testOriginalReplacedOrMissingDuringPreview() throws {
        let a = try XCTUnwrap(eligible().first)
        try fm.moveItem(at:dir(""),to:base.appendingPathComponent("saved"))
        XCTAssertThrowsError(try move(a))
        XCTAssertTrue(try eligible().isEmpty)
        try seed("")
        XCTAssertThrowsError(try move(a))
        XCTAssertTrue(fm.fileExists(atPath:a.path))
    }
    func testMixedSessionsAndLinks() throws {
        try seed("-backup","unique")
        try seed("-ide","unique")
        let d = dir("-ide")
        let frame = d.appendingPathComponent("1.jpg")
        try fm.removeItem(at:frame)
        try fm.createSymbolicLink(at:frame,withDestinationURL:dir("").appendingPathComponent("1.jpg"))
        try fm.setAttributes([.modificationDate:old],ofItemAtPath:d.path)
        XCTAssertEqual(try eligible().map(\.path),[dir("-backup").path])
    }
    func testBusyOrRecentRecording() throws {
        let busy = try Cleanup.analyze(roots,owners:Owners(commands:"/Applications/Antigravity.app/Contents/MacOS/Antigravity"))
        XCTAssertEqual(busy.items.filter(\.waitingForExit).count,2)
        XCTAssertTrue(busy.items.allSatisfy { $0.reason != nil })
        let a = try XCTUnwrap(eligible().first)
        try Data("edit".utf8).write(to:URL(fileURLWithPath:a.path).appendingPathComponent("1.jpg"))
        XCTAssertThrowsError(try move(a))
        try fm.setAttributes([.modificationDate:Date()],ofItemAtPath:dir("").path)
        XCTAssertTrue(try eligible().isEmpty)
    }
    func testRealTrashForTemporaryRecording() throws {
        guard ProcessInfo.processInfo.environment["AGENTDISK_TRASH_CHECK"] != nil else { throw XCTSkip() }
        let a = try XCTUnwrap(eligible().first)
        let receipt = try Cleanup.move(a,owners:{ self.offline },activeCheck:Cleanup.checkUsage) { path in
            var destination:NSURL?
            try self.fm.trashItem(at:path,resultingItemURL:&destination)
            return destination?.path
        }
        XCTAssertTrue(fm.fileExists(atPath:dir("").path))
        XCTAssertFalse(fm.fileExists(atPath:a.path))
        try Cleanup.restore(receipt)
        XCTAssertTrue(fm.fileExists(atPath:a.path))
    }
}
