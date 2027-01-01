import Foundation
import Darwin

private struct Inode: Hashable {
    let device: dev_t
    let number: ino_t
}
private struct Size {
    var proof = Evidence()
    var bytes: Int64 = 0
    var files = 0
    mutating func add(_ child: Size) { bytes += child.bytes; files += child.files }
}

/// One instance per pass. Never opens regular files. Walks relative to directory
/// descriptors so a directory replaced with a symlink during traversal is skipped.
public enum Scanner {
    public static func scan(_ roots: [Root], detail: Bool = false,
                            progress: @escaping @Sendable (String) -> Void = { _ in }) throws -> Snapshot {
        try scan(roots, detail:detail, progress:progress, pass:Pass())
    }

    static func inventory(_ roots:[Root]) throws -> Review {
        let pass = Pass()
        pass.review = true
        let result = try scan(roots, detail:false, progress:{ _ in }, pass:pass)
        return Review(largeFiles:pass.largeFiles.sorted { $0.bytes > $1.bytes },items:pass.items,skipped:result.skipped,total:pass.total)
    }

    static func verify(_ item:Candidate) throws -> Evidence {
        if item.kind == .archiveCopy {
            guard item.matchesRule(), Identity.at(item.path,file:true) == item.identity else { throw CheckFailure("解包文件已变化") }
            return try Candidate.stamp(item.path)
        }
        if item.file {
            var s = stat()
            guard lstat(item.path,&s) == 0, Identity(s) == item.identity,
                ManagedRules.claudeFile(item.root,path:item.path,info:s) else { throw CheckFailure("版本文件已变化") }
            var proof = Evidence()
            proof.include(s,name:item.name)
            return proof
        }
        return try folderEvidence(item.path,identity:item.identity,root:item.root)
    }

    static func folderEvidence(_ path:String, identity:Identity, root:Root) throws -> Evidence {
        let pass = Pass()
        pass.review = true
        let fd = open(path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        var info = stat()
        guard fd >= 0, fstat(fd,&info) == 0, Identity(info) == identity else {
            if fd >= 0 { close(fd) }
            throw CheckFailure("路径或目录已更换")
        }
        var proof = try pass.walk(fd, path:path, root:root, level:0, split:false, detail:false, discover:false).proof
        proof.include(info,name:(path as NSString).lastPathComponent)
        guard pass.skipped == 0 else { throw CheckFailure("无法完整复查目录") }
        return proof
    }

    private static func scan(_ roots:[Root], detail:Bool, progress:@Sendable (String) -> Void, pass:Pass) throws -> Snapshot {
        var seen = Set<String>()
        let unique = roots.filter { seen.insert($0.path).inserted }
        pass.exclusions = seen
        for root in unique {
            try Task.checkCancellation()
            progress(root.source)
            let fd = open(root.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
            if fd < 0 {
                if errno != ENOENT || root.source == Root.custom || detail { pass.warn(root.path) }
                continue
            }
            let size = try pass.walk(fd, path: root.path, root: root, level: 0, split: true, detail: detail)
            pass.total += size.bytes
        }
        return Snapshot(date: Date(), roots: unique, entries: pass.entries, warnings: pass.warnings, skipped: pass.skipped)
    }
}

private final class Pass {
    var total:Int64 = 0
    var review = false
    var items: [Candidate] = []
    var largeFiles: [Entry] = []
    var exclusions = Set<String>()
    var links = Set<Inode>()
    var entries: [Entry] = []
    var warnings: [String] = []
    var skipped = 0
    var count = 0
    func warn(_ path: String) {
        skipped += 1
        if warnings.count < 15 { warnings.append(path) }
    }

    func walk(_ fd: Int32, path: String, root: Root, level: Int, split: Bool, detail: Bool, discover: Bool = true) throws -> Size {
        guard let dir = fdopendir(fd) else { close(fd); warn(path); return Size() }
        defer { closedir(dir) }
        var total = Size()
        let parent = (path as NSString).lastPathComponent
        var base = stat()
        if review && fstat(fd,&base) != 0 { warn(path); return Size() }
        var gitFile = false
        let startSkipped = skipped
        while true {
            errno = 0
            guard let item = readdir(dir) else {
                if errno != 0 { warn(path) }
                break
            }
            let length = Int(item.pointee.d_namlen)
            guard let name = withUnsafePointer(to: &item.pointee.d_name, {
                $0.withMemoryRebound(to: CChar.self, capacity: length + 1) { String(validatingUTF8: $0) }
            }) else { warn(path); continue }
            if name == "." || name == ".." { continue }
            count += 1
            if count % 256 == 0 { try Task.checkCancellation() }
            var info = stat()
            guard fstatat(fd, name, &info, AT_SYMLINK_NOFOLLOW) == 0 else {
                if review || errno != ENOENT { warn(path + "/" + name) }
                continue
            }
            let type = info.st_mode & S_IFMT
            let folder = type == S_IFDIR
            if review {
                total.proof.include(info,name:name)
                if name == ".git" && type == S_IFREG { gitFile = true }
            }
            guard folder || type == S_IFREG else { continue }
            let full = path + "/" + name
            if exclusions.contains(full) { total.proof.unsafe = true; continue }
            var size = Size()
            // Split large multi-project containers once, then keep projects intact.
            let divide = split && !detail && folder && level == 0 && root.source != Root.custom &&
                ["worktrees", "projects", "repos"].contains(name)
            if folder {
                guard level < 256 else { warn(full); continue }
                let child = openat(fd, name, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
                guard child >= 0 else {
                    if review || errno != ENOENT { warn(full) }
                    continue
                }
                let kind = review && discover ? Rule.match(path:full, name:name, parent:path, root:root) : nil
                let sessions = kind == .recordings && !root.path.hasSuffix("/.gemini/antigravity")
                let priorCount = items.count
                let enterVenv = name == ".venv" && (root.source == Root.custom || full.hasPrefix(root.path+"/scratch/"))
                let explore = review && discover && (kind == nil || kind == .projectData || sessions)
                    && (!Rule.containers.contains(name) || enterVenv)
                let before = skipped
                size = try walk(child, path: full, root: root, level: level+1, split: divide, detail: detail, discover:explore)
                if review {
                    total.proof.merge(size.proof)
                    if base.st_dev != info.st_dev { total.proof.unsafe = true }
                    if let kind, size.bytes > 0, !sessions || items.count == priorCount {
                        var proof = size.proof
                        proof.include(info,name:name)
                        let reason = before != skipped || base.st_dev != info.st_dev ? "目录未完整扫描或跨磁盘" : nil
                        items.append(Candidate(path:full,source:root.source,kind:kind,bytes:size.bytes,files:size.files,
                            reason:reason,identity:Identity(info),parent:Identity(base),proof:proof,root:root))
                    }
                }
            } else {
                if info.st_nlink > 1 && !links.insert(Inode(device: info.st_dev, number: info.st_ino)).inserted { continue }
                size = Size(bytes: info.st_blocks * 512, files: 1)
                if review && size.bytes >= 50_000_000 && root.source == "Antigravity" && full.hasPrefix(root.path+"/scratch/") {
                    largeFiles.append(Entry(path:full,source:root.source,bytes:size.bytes,files:1,directory:false,workspace:true))
                }
                if review && discover && root.source == "Antigravity" && name.hasSuffix(".dat"),
                   Candidate.archiveFor(full,root:root) != nil, info.st_nlink == 1, size.bytes > 0 {
                    var proof = Evidence()
                    proof.include(info,name:name)
                    items.append(Candidate(path:full,source:root.source,kind:.archiveCopy,bytes:size.bytes,files:1,
                        reason:nil,identity:Identity(info),parent:Identity(base),proof:proof,root:root))
                }
                if review && discover && root.source == "Claude Code" && ManagedRules.claudeFile(root,path:full,info:info) {
                    var proof = Evidence()
                    proof.include(info,name:name)
                    items.append(Candidate(path:full,source:root.source,kind:.oldCLI,bytes:size.bytes,files:1,
                        reason:nil,identity:Identity(info),parent:Identity(base),proof:proof,root:root))
                }
            }
            total.add(size)
            if !review && split && !divide && size.files > 0 {
                let workspace = root.source == Root.custom || ["worktrees","projects","repos"].contains(parent)
                entries.append(Entry(path: full, source: root.source, bytes: size.bytes, files: size.files,
                                     directory: folder, workspace: workspace))
            }
        }
        if review && discover && gitFile && isLinkedWorktree(path) {
            let parent = (path as NSString).deletingLastPathComponent
            if let identity = Identity.at(parent) {
                total.proof.include(base,name:(path as NSString).lastPathComponent)
                items.append(Candidate(path:path,source:root.source,kind:.worktree,bytes:total.bytes,files:total.files,
                    reason:skipped == startSkipped ? nil : "工作树未完整扫描", identity:Identity(base),parent:identity,
                    proof:total.proof,root:root))
            }
        }
        return total
    }
}
