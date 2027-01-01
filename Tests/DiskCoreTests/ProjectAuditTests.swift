import XCTest
@testable import DiskCore

extension CleanupTests {
    private var scratch:String { ".gemini/antigravity/scratch/demo" }
    private var extracted:String { scratch+"/private/cab/example.dat" }
    private var installer:String { scratch+"/private/installer.cab" }
    private var offline:Owners { Owners(commands:"/bin/ps") }

    // Single uncompressed CAB member, no external tools or user files required.
    private func seedArchive() throws {
        let name = "example.dat", payload = Data("test payload".utf8)
        try put(extracted,"test payload")
        let offset = 44+16+name.utf8.count+1
        var data = Data("MSCF".utf8)
        func u32(_ n:Int) {
            var value = UInt32(n).littleEndian
            withUnsafeBytes(of:&value) { data.append(contentsOf:$0) }
        }
        func u16(_ n:Int) {
            var value = UInt16(n).littleEndian
            withUnsafeBytes(of:&value) { data.append(contentsOf:$0) }
        }
        u32(0); u32(offset+8+payload.count); u32(0); u32(44); u32(0)
        data.append(contentsOf:[3,1]); u16(1); u16(1); u16(0); u16(0); u16(0)
        u32(offset); u16(1); u16(0)
        u32(payload.count); u32(0); u16(0); u16(0x5821); u16(0); u16(0x20)
        data.append(Data(name.utf8)); data.append(0)
        u32(0); u16(payload.count); u16(payload.count); data.append(payload)
        try data.write(to:base.appendingPathComponent(installer))
        try age(scratch)
    }

    private func archiveItem() throws -> Candidate {
        let review = try Cleanup.analyze(Root.defaults(home:base.path),owners:offline)
        XCTAssertNotNil(review.items.first { $0.kind == .projectData }?.reason)
        return try XCTUnwrap(review.items.first { $0.kind == .archiveCopy })
    }

    private func recycleArchive(_ item:Candidate) throws -> Receipt {
        try Cleanup.move(item,owners:{self.offline},activeCheck:{ _ in }) { url in
            let bin = base.appendingPathComponent("mock-trash")
            try fm.moveItem(at:url,to:bin)
            return bin.path
        }
    }

    func testArchiveManualOnlyAndRestore() throws {
        try seedArchive()
        let item = try archiveItem()
        XCTAssertNil(item.reason)
        XCTAssertFalse(item.canBulkSelect)
        XCTAssertEqual(item.retainedArchive,base.appendingPathComponent(installer).path)
        let receipt = try recycleArchive(item)
        XCTAssertTrue(fm.fileExists(atPath:try XCTUnwrap(item.retainedArchive)))
        XCTAssertFalse(fm.fileExists(atPath:item.path))
        try Cleanup.restore(receipt)
        XCTAssertEqual(try String(contentsOfFile:item.path,encoding:.utf8),"test payload")
    }

    func testArchiveReplacedOrDifferentContent() throws {
        try seedArchive()
        let item = try archiveItem()
        try put(installer,"invalid")
        try age(scratch)
        XCTAssertThrowsError(try recycleArchive(item))
        XCTAssertNotNil(try archiveItem().reason)
        try seedArchive()
        try put(extracted,"test payloae")
        try age(scratch)
        XCTAssertNotNil(try archiveItem().reason)
        try put(extracted,"test payload with extra bytes")
        try age(scratch)
        XCTAssertNotNil(try archiveItem().reason)
    }

    func testArchiveTrackedAndStaged() throws {
        try seedArchive()
        try git("init","-q")
        try git("commit","--allow-empty","-qm","initial")
        let item = try archiveItem()
        XCTAssertNil(item.reason)
        try git("add",extracted)
        XCTAssertNotNil(try archiveItem().reason)
        XCTAssertThrowsError(try recycleArchive(item))
        try git("commit","-qm","track extracted data")
        XCTAssertNotNil(try archiveItem().reason)
    }

    func testArchiveLinksAndRawBackups() throws {
        try seedArchive()
        try fm.linkItem(at:base.appendingPathComponent(installer),to:base.appendingPathComponent("linked"))
        XCTAssertNotNil(try archiveItem().reason)
        try put(scratch+"/session/raw-backup-test/read1.bin")
        try put(scratch+"/session/raw-backup-test/read2.bin")
        let result = try Cleanup.analyze(Root.defaults(home:base.path),owners:offline)
        XCTAssertTrue(result.items.allSatisfy { $0.reason != nil })
    }

    private func putBytecode(_ path:String) throws {
        try put(path)
        let header = Data([0x01,0x0e,13,10])+Data(repeating:0,count:12)+Data([0xe3])
        try header.write(to:base.appendingPathComponent(path))
    }

    func testPythonBytecodeRequiresSource() throws {
        let pkg = ".venv/lib/python3.14/site-packages/example"
        let cache = pkg+"/__pycache__"
        try put(".venv/pyvenv.cfg")
        try put(pkg+"/module.py")
        try putBytecode(cache+"/module.cpython-314.pyc")
        try age(".venv")
        let item = try candidate()
        XCTAssertEqual(item.kind,.pythonCache)
        XCTAssertNil(item.reason)
        try fm.moveItem(atPath:base.path+"/"+pkg+"/module.py",toPath:base.path+"/elsewhere")
        XCTAssertNotNil(try candidate().reason)
        XCTAssertThrowsError(try move(item))
        try put(pkg+"/module.py")
        try put(cache+"/module.cpython-314.pyc","unrelated file with .pyc extension")
        try age(".venv")
        XCTAssertNotNil(try candidate().reason)
        try putBytecode(cache+"/module.cpython-314.pyc")
        try put(cache+"/notes.txt")
        try age(".venv")
        XCTAssertNotNil(try candidate().reason)
    }

    func testPythonCacheLinksAndGit() throws {
        let pkg = ".venv/lib/python3.12/site-packages/example"
        let cache = pkg+"/__pycache__"
        try put(".venv/pyvenv.cfg")
        try put(pkg+"/module.py")
        try putBytecode(cache+"/module.cpython-312.opt-1.pyc")
        try age(".venv")
        try git("init","-q")
        XCTAssertNotNil(try candidate().reason)
        try put(".gitignore",".venv/\n")
        try git("add",".gitignore")
        try git("commit","-qm","ignore virtual environment")
        XCTAssertNil(try candidate().reason)
        try fm.createSymbolicLink(atPath:base.path+"/"+cache+"/module.cpython-312.pyc",
                                  withDestinationPath:base.path+"/"+pkg+"/module.py")
        try fm.setAttributes([.modificationDate:old],ofItemAtPath:base.path+"/"+cache)
        XCTAssertNotNil(try candidate().reason)
    }
}
