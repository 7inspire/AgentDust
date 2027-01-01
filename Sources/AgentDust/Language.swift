import SwiftUI
import DiskCore

enum AppLanguage:String, CaseIterable {
    case system, chinese = "zh-Hans", english = "en"
    var words:Words {
        switch self {
        case .system: return Words(english:Locale.preferredLanguages.first?.hasPrefix("zh") == false)
        case .chinese: return Words(english:false)
        case .english: return Words(english:true)
        }
    }
}

private enum WordsKey: EnvironmentKey {
    static let defaultValue = AppLanguage.system.words
}

extension EnvironmentValues {
    var words:Words {
        get { self[WordsKey.self] }
        set { self[WordsKey.self] = newValue }
    }
}

/// Localize labels at presentation time. File paths, persisted source names and
/// snapshot identifiers must stay identical when the language changes.
struct Words: Equatable {
    let english:Bool
    var locale:Locale { Locale(identifier:english ? "en" : "zh-Hans") }
    func callAsFunction(_ chinese:String,_ translation:String) -> String {
        english ? translation : chinese
    }
    func callAsFunction(_ key:String) -> String {
        guard english else { return key }
        if let value = Self.labels[key] { return value }
        if key.hasPrefix("退出 "),key.hasSuffix(" 后重新扫描，再检查文件占用") {
            return "Quit " + key.dropFirst(3).dropLast(" 后重新扫描，再检查文件占用".count) + " and rescan to check for open files."
        }
        if key.hasPrefix("请先退出 "),key.hasSuffix(" 并重新扫描") {
            return "Quit " + key.dropFirst(5).dropLast(" 并重新扫描".count) + " and rescan."
        }
        return key
    }
    func display(_ item:Candidate) -> String {
        guard item.kind == .recordingCopy else { return item.name }
        let label = item.displayName.dropLast(item.name.count+3)
        return self(String(label)) + " · " + item.name
    }
    func date(_ date:Date) -> String {
        let f = DateFormatter()
        f.locale = locale
        f.dateFormat = Calendar.current.isDateInToday(date) ? "HH:mm:ss" : self("M月d日 HH:mm","MMM d, HH:mm")
        return f.string(from:date)
    }

    // Keys from the 0.5 scanner, plus navigation and cleanup sections.
    private static let labels:[String:String] = [
        "智能清理":"Smart Cleanup",
        "存储概览":"Overview",
        "空间变化":"Changes",
        "项目目录":"Projects",
        "当前可选":"Available",
        "退出后复查":"After quitting",
        "已保护":"Protected",
        "清理记录":"History",
        "自选项目":"Custom folders",
        "无法保存本地历史记录":"Could not save scan history.",
        "项目依赖":"Dependencies",
        "构建缓存":"Build cache",
        "应用缓存":"App cache",
        "目录缓存":"Catalog cache",
        "下载缓存":"Download cache",
        "Claude 旧版":"Older Claude",
        "安装包解压件":"Extracted file",
        "Python 字节码":"Python bytecode",
        "项目数据":"Project data",
        "录屏副本":"Recording copy",
        "浏览器录屏":"Recordings",
        "工作树":"Worktree",
        "备份目录":"Backup",
        "IDE 目录":"IDE",
        "有依赖清单和锁文件，移走后需重新安装依赖":"Manifest and lockfile found. Reinstall dependencies after removal.",
        "发现构建工具标记，下次构建可能变慢":"Build cache detected. The next build may take longer.",
        "网页、代码或图形缓存，可在应用重启后重建":"Web, code or graphics cache. Rebuilt when the app restarts.",
        "组件下载包，移走后可能需要重新下载":"Component packages may need to be downloaded again.",
        "远程目录缓存，下次联网时需重新获取":"The catalog will be fetched again when online.",
        "早于当前入口指向的版本，确认无脚本固定引用后单独勾选":"Older version. Check for scripts that pin this version before selecting.",
        "与保留的 CAB 包内文件逐字节一致，使用前可能需重新解压":"Matches the retained CAB file byte for byte. Extract again before use.",
        "对应 .py 源文件均在，运行 Python 时可重新生成":"All .py sources found. Python can rebuild this cache.",
        "可能含原始备份和未提交的项目文件，只供查看":"May contain original backups or uncommitted work. View only.",
        "与主目录原件逐文件一致，需单独勾选":"Matches the original in the main folder. Select manually.",
        "保留原件或未识别的录屏，不参与清理":"Original or unrecognized recordings are protected.",
        "仅供检查，保留仓库、分支和本地文件":"Repository, branches and local files are retained.",
        "仓库使用自定义过滤器或配置未知":"Custom Git filters or unknown configuration.",
        "仓库有未提交的改动或 Git 警告":"Uncommitted changes or Git warnings.",
        "包含 Git 跟踪文件":"Contains files tracked by Git.",
        "包含仓库、敏感配置或特殊文件":"Contains a repository, sensitive settings or special files.",
        "包含无法识别的缓存文件":"Unrecognized cache files.",
        "包含链接或其他非常规文件":"Contains links or special files.",
        "原位置已有同名文件，未覆盖":"A file already exists at this path. Nothing was overwritten.",
        "原父目录已更换或不存在，请在访达中手动恢复":"Parent folder missing or replaced. Restore manually in Finder.",
        "字节码或对应源码已变化":"Bytecode or source files have changed.",
        "安装包中同名文件内容不同":"The file inside the archive has different contents.",
        "安装包已变化":"Archive changed.",
        "安装包最近有改动":"Archive recently modified.",
        "安装包格式未识别":"Unrecognized archive format.",
        "安装或变更不足 30 天":"Installed or modified less than 30 days ago.",
        "工作树未完整扫描":"Incomplete worktree scan.",
        "当前或更新版本，或入口及签名无法验证":"Current or newer version, or unverified link or signature.",
        "扫描后目录有变化，请重新分析":"Folder changed since the scan. Rescan to continue.",
        "文件属于提交历史或无法确认":"File found in commit history or status unknown.",
        "文件已变化或有链接":"File changed or linked.",
        "无法完整复查目录":"Could not fully verify the folder.",
        "无法恢复，请在访达的废纸篓中使用「放回」":"Restore failed. Use Put Back in Finder’s Trash.",
        "无法排除进程占用":"Cannot rule out open files.",
        "无法检查 Git 索引":"Could not check the Git index.",
        "无法检查文件占用":"Could not check for open files.",
        "无法确认 Git 状态":"Could not verify Git status.",
        "无法确认仓库状态":"Could not verify repository status.",
        "无法确认应用是否退出":"Could not confirm the app has quit.",
        "无法访问废纸篓中的原项目，请在访达中检查或使用「放回」":"Item unavailable in Trash. Check Finder or use Put Back.",
        "无法读取普通文件":"Could not read a regular file.",
        "未能确认全部字节码均有源文件":"Could not verify all corresponding source files.",
        "未被 Git 忽略或状态未知":"Git does not ignore this path or its status is unknown.",
        "版本文件已变化":"Version file changed.",
        "目录已受保护或识别条件已变化":"Item protected or cleanup criteria changed.",
        "目录未完整扫描或跨磁盘":"Incomplete scan or folder spans volumes.",
        "目录正在使用，请关闭相关应用":"Folder in use. Close related apps.",
        "缓存结构异常，保留原目录":"Unrecognized cache layout. Folder retained.",
        "缺少安装包验证记录":"Missing archive verification.",
        "缺少独立安装包":"No independent archive found.",
        "解包文件已变化":"Extracted file changed.",
        "解包文件无法完整核对，已保留":"Cannot fully verify the extracted file. Kept.",
        "路径或目录已更换":"Path or folder replaced.",
        "路径经过符号链接":"Path contains a symbolic link.",
        "近期工作树 · 保留全部代码":"Recent worktree. All code retained.",
        "闲置至少 14 天 · 保留整棵工作树":"Inactive for at least 14 days. Worktree retained.",
        "24 小时内有写入":"Modified within 24 hours.",
        "Claude 版本已变化":"Claude version changed.",
        "主目录中无独立原件，已保护":"No independent original in the main folder. Protected.",
        "包含非录屏文件或子目录，已保护":"Contains other files or subfolders. Protected.",
        "原件刚写入或包含特殊文件，已保护":"Original is recent or has special files. Protected.",
        "原件已变化，已跳过副本":"Original changed. Copy skipped.",
        "尚未验证原件":"Original has not been verified.",
        "录屏内容不同或无法完整读取，已保护":"Contents differ or recording is unreadable. Protected.",
        "录屏文件列表与原件不同，已保护":"File list differs from the original. Protected.",
        "录屏文件已变化或无法访问":"Recording changed or inaccessible.",
        "录屏目录不可用":"Recording folder unavailable.",
        "录屏路径发生变化":"Recording path changed.",
        "录屏路径异常，已保护":"Unexpected recording path. Protected.",
        "录屏长度或文件身份异常，已保护":"Unexpected recording size or file identity. Protected.",
        "无法检查录屏目录":"Could not verify recording folder.",
        "比对期间原件或副本有变化，已保护":"Original or copy changed during comparison. Protected.",
        "读取录屏列表失败":"Could not list recordings."
    ]
}
