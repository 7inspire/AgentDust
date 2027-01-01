import Foundation
import Darwin

/// A session, not the entire browser_recordings parent, is the recovery unit.
/// The primary is fixed. Neither a backup nor an IDE copy can protect the other.
struct RecordingReference: Equatable, Sendable {
    let path: String
    let identity: Identity
    let proof: Evidence
}

extension Candidate {
    public var originalRecording: String? { recording?.path }

    public var displayName: String {
        guard kind == .recordingCopy else { return name }
        let label = root.path.hasSuffix("/antigravity-backup") ? "备份目录" : "IDE 目录"
        return label + " · " + name
    }

    /// Compare a flat set of media files. Unexpected files, links, unreadable
    /// entries and incomplete sessions are deliberately ineligible.
    func compareRecording() throws -> RecordingReference {
        guard kind == .recordingCopy, matchesRule(), !proof.unsafe,
              root.path.hasSuffix("/.gemini/antigravity-backup") || root.path.hasSuffix("/.gemini/antigravity-ide"),
              path == root.path + "/browser_recordings/" + name,
              (path as NSString).resolvingSymlinksInPath == path else {
            throw CheckFailure("录屏路径异常，已保护")
        }
        let main = (root.path as NSString).deletingLastPathComponent + "/antigravity/browser_recordings/" + name
        guard (main as NSString).resolvingSymlinksInPath == main,
              let originalID = Identity.at(main), originalID != identity else {
            throw CheckFailure("主目录中无独立原件，已保护")
        }
        let before = try Scanner.folderEvidence(main, identity:originalID, root:root)
        guard !before.unsafe, Date().timeIntervalSince1970 - Double(before.latest) >= 86400 else {
            throw CheckFailure("原件刚写入或包含特殊文件，已保护")
        }
        let primary = try FrameDirectory(main,identity:originalID)
        let copy = try FrameDirectory(path,identity:identity)
        let names = try primary.names()
        guard !names.isEmpty, names.count == files, try copy.names() == names else {
            throw CheckFailure("录屏文件列表与原件不同，已保护")
        }
        var a = [UInt8](repeating:0,count:128*1024)
        var b = a
        for file in names {
            try Task.checkCancellation()
            let left = try primary.openFrame(file)
            defer { close(left) }
            let right = try copy.openFrame(file)
            defer { close(right) }
            var l = stat(), r = stat()
            guard fstat(left,&l) == 0, fstat(right,&r) == 0, l.st_size == r.st_size,
                  l.st_size > 0, Identity(l) != Identity(r) else {
                throw CheckFailure("录屏长度或文件身份异常，已保护")
            }
            var remaining = l.st_size
            while remaining > 0 {
                try Task.checkCancellation()
                let n = min(a.count, Int(remaining))
                guard read(left,&a,n) == n, read(right,&b,n) == n,
                      a.withUnsafeBytes({ x in b.withUnsafeBytes { y in memcmp(x.baseAddress!,y.baseAddress!,n) == 0 } }) else {
                    throw CheckFailure("录屏内容不同或无法完整读取，已保护")
                }
                remaining -= off_t(n)
            }
        }
        guard try Scanner.folderEvidence(main,identity:originalID,root:root) == before,
              try Scanner.verify(self) == proof,
              Identity.at(main) == originalID, Identity.at(path) == identity,
              Identity.at((path as NSString).deletingLastPathComponent) == parent else {
            throw CheckFailure("比对期间原件或副本有变化，已保护")
        }
        return RecordingReference(path:main,identity:originalID,proof:before)
    }
}

private final class FrameDirectory {
    private let fd: Int32
    init(_ path:String, identity:Identity) throws {
        let handle = open(path,O_RDONLY | O_DIRECTORY | O_CLOEXEC | O_NOFOLLOW)
        var s = stat()
        guard handle >= 0, fstat(handle,&s) == 0, Identity(s) == identity else {
            if handle >= 0 { close(handle) }
            throw CheckFailure("录屏目录不可用")
        }
        fd = handle
    }
    deinit { close(fd) }

    func names() throws -> Set<String> {
        let duplicate = dup(fd)
        guard duplicate >= 0, let dir = fdopendir(duplicate) else {
            if duplicate >= 0 { close(duplicate) }
            throw CheckFailure("无法检查录屏目录")
        }
        defer { closedir(dir) }
        var result = Set<String>()
        let formats:Set<String> = ["jpg","jpeg","png","webp","mp4","mov","webm"]
        while true {
            errno = 0
            guard let entry = readdir(dir) else {
                guard errno == 0 else { throw CheckFailure("读取录屏列表失败") }
                return result
            }
            let count = Int(entry.pointee.d_namlen)
            let name = withUnsafePointer(to:&entry.pointee.d_name) {
                $0.withMemoryRebound(to:CChar.self,capacity:count+1) { String(validatingUTF8:$0) }
            }
            if name == "." || name == ".." { continue }
            guard let name, name.utf8.allSatisfy({ $0 < 128 }), !name.hasPrefix("."),
                  formats.contains((name as NSString).pathExtension.lowercased()), result.insert(name).inserted else {
                throw CheckFailure("包含非录屏文件或子目录，已保护")
            }
        }
    }

    func openFrame(_ name:String) throws -> Int32 {
        var s = stat()
        guard fstatat(fd,name,&s,AT_SYMLINK_NOFOLLOW) == 0,
              s.st_mode & S_IFMT == S_IFREG, s.st_nlink == 1 else {
            throw CheckFailure("包含链接或其他非常规文件")
        }
        let handle = openat(fd,name,O_RDONLY | O_NOFOLLOW | O_CLOEXEC | O_NONBLOCK)
        var current = stat()
        guard handle >= 0, fstat(handle,&current) == 0, Identity(current) == Identity(s),
              current.st_mode & S_IFMT == S_IFREG, current.st_nlink == 1 else {
            if handle >= 0 { close(handle) }
            throw CheckFailure("录屏文件已变化或无法访问")
        }
        return handle
    }
}
