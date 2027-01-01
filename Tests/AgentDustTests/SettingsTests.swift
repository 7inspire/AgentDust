import XCTest
import DiskCore
@testable import AgentDust

final class SettingsTests:XCTestCase {
    let zh = AppLanguage.chinese.words
    let en = AppLanguage.english.words

    func testSettingsAndNavigation() {
        XCTAssertEqual(PreferenceTab.allCases.map { $0.label(zh) },["通用","外观","扫描范围","关于"])
        XCTAssertEqual(PreferenceTab.allCases.map { $0.label(en) },["General","Appearance","Scan folders","About"])
        XCTAssertEqual(Appearance.allCases.map { $0.label(en) },["System","Light","Dark"])
        XCTAssertEqual(en(Page.cleanup.title),"Smart Cleanup")
        XCTAssertEqual(en(Root.custom),"Custom folders")
        XCTAssertEqual(zh(Root.custom),"自选项目")
        XCTAssertEqual(en("Codex"),"Codex")
        XCTAssertEqual(zh("中文","English"),"中文")
        XCTAssertEqual(en("中文","English"),"English")
    }

    func testCoreTranslationCoverage() throws {
        let folder = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("Sources/DiskCore")
        let fragments:Set<String> = ["退出 "," 后重新扫描，再检查文件占用","请先退出 "," 并重新扫描"]
        let regex = try NSRegularExpression(pattern:#""([^"\n]*\p{Han}[^"\n]*)""#)
        var count = 0
        for file in try FileManager.default.contentsOfDirectory(at:folder,includingPropertiesForKeys:nil) where file.pathExtension == "swift" {
            let contents = try String(contentsOf:file,encoding:.utf8) as NSString
            for match in regex.matches(in:contents as String,range:NSRange(location:0,length:contents.length)) {
                let label = contents.substring(with:match.range(at:1))
                if fragments.contains(label) { continue }
                XCTAssertNotEqual(en(label),label,"Missing translation for "+label)
                XCTAssertEqual(zh(label),label)
                count += 1
            }
        }
        XCTAssertGreaterThan(count,70)
        XCTAssertEqual(en("退出 ChatGPT / Codex 后重新扫描，再检查文件占用"),"Quit ChatGPT / Codex and rescan to check for open files.")
        XCTAssertEqual(en("请先退出 Antigravity 并重新扫描"),"Quit Antigravity and rescan.")
    }
}
