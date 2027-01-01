import Darwin
import Foundation

struct ArchiveReference: Equatable, Sendable {
    let path:String
    let proof:Evidence
}

/// Only consider a single extracted member next to a retained installer.
/// Never write the archive contents to disk or run any project code.
extension Candidate {
    public var retainedArchive:String? { archive?.path }

    static func archiveFor(_ path:String, root:Root) -> String? {
        guard root.source == "Antigravity",root.path.hasSuffix("/.gemini/antigravity"),
              path.hasPrefix(root.path+"/scratch/") else { return nil }
        let folder = (path as NSString).deletingLastPathComponent as NSString
        let name = (path as NSString).lastPathComponent
        guard folder.lastPathComponent == "cab",name.hasSuffix(".dat"),
              name.first?.isLetter == true,
              name.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || "._-".contains($0)) }) else { return nil }
        let archive = folder.deletingLastPathComponent+"/installer.cab"
        guard Identity.at(archive,file:true) != nil else { return nil }
        return archive
    }

    func compareArchive() throws -> ArchiveReference {
        guard let cab = Self.archiveFor(path,root:root), matchesRule(),
              (cab as NSString).resolvingSymlinksInPath == cab,
              (path as NSString).resolvingSymlinksInPath == path else { throw CheckFailure("缺少独立安装包") }
        let before = try Self.stamp(cab)
        guard Date().timeIntervalSince1970 - Double(before.latest) >= 86400 else { throw CheckFailure("安装包最近有改动") }
        let source = try Self.readOnly(cab)
        let copy = try Self.readOnly(path)
        defer { try? source.close(); try? copy.close() }
        guard try source.read(upToCount:4) == Data("MSCF".utf8) else { throw CheckFailure("安装包格式未识别") }
        try source.seek(toOffset:0)
        let pipe = Pipe(), task = Process()
        task.executableURL = URL(fileURLWithPath:"/usr/bin/tar")
        task.arguments = ["-xOf","-","--",name]
        task.environment = ["PATH":"/usr/bin:/bin","LC_ALL":"C"]
        task.standardInput = source
        task.standardOutput = pipe
        task.standardError = FileHandle.nullDevice
        try task.run()
        let timeout = DispatchWorkItem { if task.isRunning { task.terminate() } }
        DispatchQueue.global().asyncAfter(deadline:.now()+60,execute:timeout)
        defer {
            timeout.cancel()
            try? pipe.fileHandleForReading.close()
            if task.isRunning { task.terminate() }
            task.waitUntilExit()
        }
        var compared = 0
        while true {
            try Task.checkCancellation()
            guard let data = try pipe.fileHandleForReading.read(upToCount:256*1024), !data.isEmpty else { break }
            guard try copy.read(upToCount:data.count) == data else { throw CheckFailure("安装包中同名文件内容不同") }
            compared += data.count
        }
        task.waitUntilExit()
        guard compared > 0,task.terminationReason == .exit,task.terminationStatus == 0,
              (try copy.read(upToCount:1))?.isEmpty != false,try Self.stamp(cab) == before,
              try Scanner.verify(self) == proof,Identity.at((path as NSString).deletingLastPathComponent) == parent
        else { throw CheckFailure("解包文件无法完整核对，已保留") }
        return ArchiveReference(path:cab,proof:before)
    }

    static func stamp(_ path:String) throws -> Evidence {
        var info = stat()
        guard lstat(path,&info) == 0,info.st_mode & S_IFMT == S_IFREG,
              info.st_nlink == 1,info.st_size > 0 else { throw CheckFailure("文件已变化或有链接") }
        var proof = Evidence()
        proof.include(info,name:(path as NSString).lastPathComponent)
        return proof
    }
    fileprivate static func readOnly(_ path:String) throws -> FileHandle {
        let fd = open(path,O_CLOEXEC | O_NOFOLLOW | O_RDONLY | O_NONBLOCK)
        var info = stat()
        guard fd >= 0, fstat(fd,&info) == 0, info.st_mode & S_IFMT == S_IFREG,
              info.st_nlink == 1,info.st_size > 0,Identity.at(path,file:true) == Identity(info) else {
            if fd >= 0 { close(fd) }
            throw CheckFailure("无法读取普通文件")
        }
        return FileHandle(fileDescriptor:fd,closeOnDealloc:true)
    }
}

enum PythonCache {
    static func environment(_ path:String) -> String? {
        guard let prefix = path.range(of:"/.venv/lib/",options:.backwards),
              path.hasSuffix("/__pycache__") else { return nil }
        let env = String(path[..<prefix.lowerBound])+"/.venv"
        let parts = path[prefix.upperBound...].split(separator:"/")
        guard parts.count >= 3,parts[0].hasPrefix("python3."),parts[0].count > 8,
              parts[0].dropFirst(8).allSatisfy({ $0.isNumber }),parts[1] == "site-packages",
              Identity.at(env+"/pyvenv.cfg",file:true) != nil else { return nil }
        return env
    }

    static func validated(_ path:String) -> Bool {
        guard let env = environment(path),
              let files = try? FileManager.default.contentsOfDirectory(atPath:path), !files.isEmpty else { return false }
        var parent = (path as NSString).deletingLastPathComponent
        while parent.hasPrefix(env) {
            var info = stat()
            if lstat(parent+"/.git",&info) == 0 || errno != ENOENT { return false }
            parent = (parent as NSString).deletingLastPathComponent
        }
        let base = (path as NSString).deletingLastPathComponent
        guard let python = path.dropFirst(env.count+5).split(separator:"/").first else { return false }
        let tag = "cpython-" + python.dropFirst(6).filter { $0 != "." }
        return files.allSatisfy { file in
            let parts = file.split(separator:".",omittingEmptySubsequences:false)
            guard parts.count == 3 || (parts.count == 4 && ["opt-1","opt-2"].contains(parts[2])),
                  parts.last == "pyc", !parts[0].isEmpty, parts[1] == tag,
                  Identity.at(base+"/"+parts[0]+".py",file:true) != nil,
                  let handle = try? Candidate.readOnly(path+"/"+file) else { return false }
            defer { try? handle.close() }
            // CPython 3.7+ magic suffix and PEP 552 flags, followed by code.
            guard let header = try? handle.read(upToCount:17), header.count == 17 else { return false }
            return header[2] == 13 && header[3] == 10 && [0,1,3].contains(header[4])
                && header[5...7].allSatisfy { $0 == 0 }
        }
    }
}
