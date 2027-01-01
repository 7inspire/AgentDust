import SwiftUI
import DiskCore

extension Color {
    init(_ hex: Int) {
        self.init(red: Double(hex >> 16)/255, green: Double((hex >> 8) & 255)/255, blue: Double(hex & 255)/255)
    }
}
func adaptive(_ light:Int,_ dark:Int) -> Color {
    Color(nsColor:NSColor(name:nil) { appearance in
        let hex = appearance.bestMatch(from:[.darkAqua,.aqua]) == .darkAqua ? dark : light
        return NSColor(srgbRed:CGFloat((hex >> 16) & 255)/255,
                       green:CGFloat((hex >> 8) & 255)/255,blue:CGFloat(hex & 255)/255,alpha:1)
    })
}
let mint = adaptive(0x087358,0x6AE3BD)
let muted = adaptive(0x576373,0xA4ADBC)
let panel = adaptive(0xFFFFFF,0x202329)
let canvas = adaptive(0xF5F6F9,0x191B20)
let rail = adaptive(0xE9EDF2,0x14161B)
let buttonInk = adaptive(0xFFFFFF,0x102C24)
let line = Color.primary.opacity(0.09)
let amber = adaptive(0xA54D06,0xFFB676)

func accent(_ name: String) -> Color {
    switch name {
    case "Antigravity": return adaptive(0x385EBB,0x779BFF)
    case "Claude Code": return adaptive(0xB44923,0xFF946B)
    case "Codex": return mint
    case "OpenCode": return adaptive(0x7544A8,0xC198FC)
    case "Cursor": return adaptive(0x146E8B,0x68D2F2)
    case "Gemini CLI": return adaptive(0x90640C,0xFFC65F)
    case "T3 Code": return adaptive(0xBE3569,0xFF8DAD)
    default: return muted
    }
}

func glyph(_ name: String) -> String {
    switch name {
    case "Antigravity": return "triangle"
    case "Claude Code": return "sun.max.fill"
    case "Codex": return "terminal"
    case "OpenCode": return "square.inset.filled"
    case "Cursor": return "cube"
    case "Gemini CLI": return "sparkle"
    case "T3 Code": return "t.square"
    default: return "folder"
    }
}

func bytes(_ n: Int64) -> String {
    if n < 1000 { return "\(n) B" }
    let units = ["B","KB","MB","GB","TB","PB","EB"]
    let power = min(Int(log10(Double(n))/3), units.count-1)
    let v = Double(n)/pow(1000,Double(power))
    return String(format: v >= 100 ? "%.0f " : v >= 10 ? "%.1f " : "%.2f ", v) + units[power]
}
func deltaText(_ n: Int64) -> String {
    (n > 0 ? "+" : n < 0 ? "−" : "") + bytes(abs(n))
}
func reveal(_ path: String) {
    NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath:path)])
}

extension View {
    func card() -> some View {
        self.background(panel, in: RoundedRectangle(cornerRadius: 16))
            .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(line))
    }
}

struct SideButton: View {
    var icon: String
    var label: String
    var tint: Color?
    var selected: Bool = false
    var action: () -> Void
    @State private var hover = false
    var body: some View {
        Button(action: action) {
            HStack(spacing: 11) {
                Image(systemName: icon).font(.system(size: 14, weight: .medium)).frame(width: 18)
                    .foregroundStyle(tint ?? (selected ? mint : muted))
                Text(label).font(.system(size: 13, weight: selected ? .semibold : .medium))
                    .lineLimit(1).minimumScaleFactor(0.88)
                Spacer(minLength:0)
            }
            .padding(.horizontal,12).frame(height: 36)
            .foregroundStyle(selected ? mint : Color.primary.opacity(0.85))
            .background(selected ? mint.opacity(0.11) : Color.primary.opacity(hover ? 0.05 : 0),
                        in: RoundedRectangle(cornerRadius: 9))
            .contentShape(Rectangle())
        }.buttonStyle(.plain).onHover { hover = $0 }
    }
}

struct Sidebar: View {
    @Environment(\.words) private var tr
    @ObservedObject var store: Store
    var body: some View {
        VStack(alignment: .leading,spacing: 4) {
            HStack(spacing: 9) {
                Image(nsImage: AppArtwork.icon).resizable().frame(width: 39,height: 39)
                Text("AgentDust").font(.system(size: 21,weight: .bold, design: .rounded))
            }.padding(.leading,5).padding(.bottom,25)
            nav(.overview,"chart.pie")
            nav(.cleanup,"sparkles")
            nav(.changes,"chart.xyaxis.line")
            nav(.workspaces,"folder")
            Divider().padding(.vertical,14).padding(.horizontal,10)
            Text(tr("存储来源","Sources")).font(.system(size:11, weight:.medium)).foregroundStyle(muted).padding(.leading,12).padding(.bottom,5)
            ScrollView {
                VStack(spacing: 3) {
                    ForEach(store.groups) { g in nav(.source(g.id),glyph(g.id),accent(g.id)) }
                    SideButton(icon:"plus",label:tr("添加项目目录","Add project folder")) { store.showSettings(.folders) }
                }
            }.scrollIndicators(.never)
            if store.disk.total > 0 {
                VStack(alignment:.leading,spacing: 9) {
                    Label(tr("本机磁盘","Local disk"), systemImage: "internaldrive").font(.system(size:12,weight:.medium))
                    let used = 1-Double(store.disk.free)/Double(store.disk.total)
                    GeometryReader { geo in
                        Capsule().fill(line).overlay(alignment:.leading) {
                            Capsule().fill(used > 0.9 ? amber : mint).frame(width: geo.size.width * used)
                        }
                    }.frame(height:5)
                    Text(tr("可用 ","Free ") + bytes(store.disk.free) + " / " + bytes(store.disk.total))
                        .font(.system(size:11)).foregroundStyle(muted).monospacedDigit().minimumScaleFactor(0.8)
                }.padding(12).background(Color.primary.opacity(0.04),in: RoundedRectangle(cornerRadius: 12))
            }
            SideButton(icon:"gearshape",label:tr("设置","Settings")) { store.showSettings(.general) }.padding(.top,5)
        }.padding(.horizontal,14).padding(.top,42).padding(.bottom,15)
        .frame(width:204).background(rail)
    }
    func nav(_ page: Page, _ icon: String, _ tint: Color? = nil) -> some View {
        SideButton(icon: icon, label: tr(page.title), tint:tint, selected: store.page == page) { store.page = page }
    }
}
