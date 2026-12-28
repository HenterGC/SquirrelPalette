import SwiftUI
import AppKit

let teal = Color(red:0.02,green:0.51,blue:0.49)
let sample = ["你好","你号","拟好","你豪","倪昊","你耗","泥壕","霓皓","倪好"]
let home = fm.homeDirectoryForCurrentUser
let rimeDir = home.appendingPathComponent("Library/Rime")
let archiveDir = home.appendingPathComponent("Library/Application Support/SquirrelPalette/Backups2")
let themeNames = ["purity_of_form_custom":"纯粹的形式 · 雾凇","purity_of_form":"纯粹的形式","native":"跟随系统","retro_green":"绿色荧光屏","retro_orange":"琥珀色荧光屏","solarized_light":"晒经 · 日","solarized_dark":"晒经 · 月","solarized_rock":"晒经石","starcraft":"星际争霸","luna":"明月","purity_of_essence":"纯粹的本质"]
let palette = [("背景","back_color","0xFFFFFF"),("文字","candidate_text_color","0x262626"),("选中背景","hilited_candidate_back_color","0xB08B12"),("选中文字","hilited_candidate_text_color","0xFFFFFF"),("序号","label_color","0x909090"),("选中序号","hilited_candidate_label_color","0xFFFFFF")]
let actions = [("切换并输入字母","commit_code"),("切换并输入候选词","commit_text"),("切换并清空拼音","clear"),("临时输入英文","inline_ascii"),("不切换","noop"),("切到英文","set_ascii_mode"),("切到中文","unset_ascii_mode")]
func decodeColor(_ s:String) -> Color {
    let hex = s.replacingOccurrences(of:"0x",with:"")
    let v = UInt64(hex,radix:16) ?? 0
    func component(_ offset:Int)->Double {Double((v >> offset) & 255)/255}
    return Color(.sRGB,red:component(0),green:component(8),blue:component(16),opacity:hex.count>6 ? component(24) : 1)
}
func encodeColor(_ color:Color)->String {
    let c = NSColor(color).usingColorSpace(.sRGB) ?? .black
    func byte(_ x:CGFloat)->Int {Int((min(1,max(0,x))*255).rounded())}
    return String(format:"0x%02X%02X%02X",byte(c.blueComponent),byte(c.greenComponent),byte(c.redComponent))
}

@MainActor final class Model:ObservableObject {
    @Published var store = Store(dir:rimeDir,backups:archiveDir)
    @Published var draft = Fields()
    @Published var status = ""
    @Published var busy = false
    @Published var error:String?
    @Published var badges = false
    @Published var ready = false
    init(){refresh()}
    func refresh(){
        error=nil
        do {
            try store.load()
            draft = store.edits
            badges = draft[prefix+theme+"/candidate_format"] != nil
            ready = true
            status = "已读取当前设置"
        } catch { ready = false; let missing=["squirrel.yaml","default.yaml","rime_ice.schema.yaml"].filter{!fm.fileExists(atPath:store.dir.appendingPathComponent("build/"+$0).path)}
            status = missing.isEmpty ? error.localizedDescription : "暂未找到完整的部署文件，请按下面的步骤安装或重新部署。"
        }
    }
    var schemeName:String {
        if !ready {return "安装与检查"}
        guard let url = try? String(contentsOf:store.dir.appendingPathComponent("build/rime_ice.schema.yaml"),encoding:.utf8), url.contains("schema_id: rime_ice") else {return "鼠须管"}
        return "雾凇拼音"
    }
    var changed:Bool {ready && (draft != store.edits || (indexByID[theme] != nil && badges != (store.edits[prefix+theme+"/candidate_format"] != nil)))}
    func discard(){draft=store.edits;badges=draft[prefix+theme+"/candidate_format"] != nil}
    var theme:String {draft[schemeKey] ?? store.compiled[schemeKey] ?? ""}
    func name(_ key:String)->String {indexByID[key]?.title ?? themeNames[key] ?? store.compiled[prefix+key+"/name"]?.components(separatedBy:"／").first ?? key}
    func key(_ k:String)->String { k.contains("/") || ["show_notifications_when","lunar","uuid","keyboard_layout"].contains(k) ? k : prefix+theme+"/"+k }
    func base(_ k:String)->String? {
        let path = key(k)
        return store.edits[path] ?? store.compiled[path] ?? builtin(k) ?? store.compiled["style/"+k]
    }
    func get(_ k:String,_ fallback:String = "")->String {draft[key(k)] ?? base(k) ?? fallback}
    func set(_ k:String,_ value:String) {
        let path = key(k)
        draft[path] = value == base(k) ? store.edits[path] : value
    }
    func bind(_ k:String)->Binding<String>{Binding(get:{self.get(k)},set:{self.set(k,$0)})}
    func number(_ k:String)->Int{Int(get(k)) ?? 0}
    func color(_ index:Int)->Color {displayColor(theme,index)}
    func save(restore:Bool,historyURL:URL?=nil){
        do {
            let before = store.original
            let requested = materialize(theme,draft,inherited,badges)
            let pending = requested.filter{store.edits[$0.key] != $0.value}
            let start = Date()
            if restore {guard let url=historyURL ?? store.last else{throw Issue("暂无历史记录。")};let past=try store.previous(url);try installAssets(fieldsIn(past),dir:store.dir);try store.write(past)} else {let files=try store.output(requested);try installAssets(requested,dir:store.dir);try store.write(files)}
            busy = true
            status = "正在通知鼠须管重新部署…"
            let task = Process()
            let paths = [home.path+"/Library","/Library"].map{$0+"/Input Methods/Squirrel.app/Contents/MacOS/Squirrel"}
            guard let path = paths.first(where:{fm.isExecutableFile(atPath:$0)}) else {throw Issue("已写入，请在输入法菜单中选择「重新部署」。")}
            task.executableURL = URL(fileURLWithPath:path)
            task.arguments = ["--reload"]
            let after = try store.read()
            let targets = configFiles.filter{before[$0] != after[$0] && $0 != phrases}.map { file in
                let compiled = (file == iceDictionary || file == wordFile || networkFiles.contains(file)) ? "rime_ice.table.bin" : file == ice ? "rime_ice.schema.yaml" : file.replacingOccurrences(of:".custom",with:"")
                return store.dir.appendingPathComponent("build/"+compiled)
            }
            try task.run()
            Task {
                func rebuilt() -> Bool {
                    !targets.isEmpty && targets.allSatisfy { file in
                        let modified = (try? file.resourceValues(forKeys:[.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                        return modified >= start
                    }
                }
                for attempt in 0..<180 {
                    try? await Task.sleep(for:.milliseconds(500))
                    if attempt >= 3 && (targets.isEmpty || rebuilt()) {break}
                }
                let verified = rebuilt()
                refresh()
                busy = false
                if ready {
                    let checks = restore ? store.edits : pending
                    let resetOK = restore || correctionGroups.allSatisfy{requested["extra/"+$0.0] == store.compiled["extra/"+$0.0]}
                    let extOK = (store.edits["xI/predict"]=="1") == (store.compiled["live/predict"]=="true") && needsFilter(store.edits) == (store.compiled["live/filter"]=="true")
                    let match = extOK && resetOK && checks.filter{!extKey($0.key) && $0.key != wordKey && !$0.key.hasPrefix("#net/")}.allSatisfy{$0.key == phraseKey || store.compiled[$0.key] == $0.value} && (restore || sounds.allSatisfy{requested[$0.key] == store.compiled[$0.key]})
                    if after[phrases] != before[phrases] && (targets.isEmpty || (match && verified)) {status="短语已保存，已请求重新部署";return}
                    status = match && verified ? (restore ? "已恢复所选设置" : "设置已应用，备份已保存") : "已保存，请在输入法菜单中重新部署后刷新"
                }
            }
        } catch {
            if busy {refresh(); status = "已写入，请手动重新部署"; busy = false}
            self.error = error.localizedDescription
        }
    }
}

struct Card<Content:View>:View {
    @ViewBuilder let content:Content
    var body:some View {
        VStack(alignment:.leading,spacing:0){content}
            .padding(.horizontal,16).padding(.vertical,5)
            .background(Color(nsColor:.controlBackgroundColor),in:RoundedRectangle(cornerRadius:14))
            .overlay(RoundedRectangle(cornerRadius:14).stroke(Color.primary.opacity(0.08)))
    }
}
struct Demo:View {
    @ObservedObject var m:Model
    @State var index = 0
    var count:Int {max(1,min(9,m.number(pageKey)))}
    var line:Bool {m.get("candidate_list_layout") == "linear"}
    var inline:Bool {m.get("inline_preedit") == "true"}
    var size:CGFloat {CGFloat(max(10,min(32,m.number("font_point"))))}
    var layout:AnyLayout {line ? AnyLayout(HStackLayout(spacing:0)) : AnyLayout(VStackLayout(alignment:.leading,spacing:0))}
    func item(_ i:Int)->some View {
        let on = i == min(index,count-1)
        return HStack(alignment:.firstTextBaseline,spacing:7) {
            Text((m.badges ? (indexByID[m.theme]?.mark ?? "") : "") + String(i+1) + (m.badges ? "" : ".")).font(.system(size:12)).foregroundStyle(m.color(on ? 5:4))
            Text(sample[i]).font(m.get("font_face").isEmpty ? .system(size:size) : .custom(m.get("font_face").components(separatedBy:",")[0],size:size)).foregroundStyle(m.color(on ? 3:1))
            if !line {Spacer(minLength:8)}
        }
        .padding(.horizontal,10).padding(.vertical,line ? 6 : 3+CGFloat(m.number("line_spacing"))/2)
        .background(on ? m.color(2):.clear,in: RoundedRectangle(cornerRadius:CGFloat(m.number("hilited_corner_radius"))))
        .contentShape(Rectangle()).onTapGesture{index=i}
    }
    var candidates:some View {
        VStack(alignment:.leading,spacing:0) {
            if !inline {Text("ni hao").font(.system(size:size)).foregroundStyle(m.color(1)).padding(9)}
            layout {ForEach(0..<count,id:\.self){i in item(i)}}
                .frame(width:line ? nil : max(142,size*5.8))
        }
        .fixedSize().padding(5)
        .background(m.color(0),in: RoundedRectangle(cornerRadius:CGFloat(m.number("corner_radius"))))
        .overlay(RoundedRectangle(cornerRadius:CGFloat(m.number("corner_radius"))).stroke(.gray.opacity(0.13)))
        .shadow(color:.black.opacity(0.13),radius:8,y:4)
        .padding(14)
    }
    var body:some View {
        VStack(alignment:.leading,spacing:0){
            HStack {
                Label("实时预览",systemImage:"eye").font(.headline)
                Spacer()
                Text("\(count) 个候选词").font(.callout).foregroundStyle(.secondary)
            }.padding(20)
            VStack(alignment:.leading,spacing:0){
                HStack(spacing:2) {
                    Text("我想说，")
                    if inline {Text("ni hao").underline()}
                    Rectangle().fill(teal).frame(width:2,height:20)
                }.font(.system(size:18)).padding(.horizontal,24).padding(.top,23)
                GeometryReader { geo in
                    ScrollView([.horizontal,.vertical]){
                        candidates.padding(.leading, line ? 0:70)
                            .frame(minWidth:geo.size.width,minHeight:geo.size.height,alignment:.topLeading)
                    }
                }
                    .padding(.horizontal,10)
                    .frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading)
            }.background(Color(nsColor:.textBackgroundColor),in:RoundedRectangle(cornerRadius:14))
            .overlay(RoundedRectangle(cornerRadius:14).stroke(.primary.opacity(0.08)))
            .padding(.horizontal,20)
            Text("点击候选词试选 · 实际效果以输入法为准").font(.callout).foregroundStyle(.secondary).padding(20)
        }.background(LinearGradient(colors:[teal.opacity(0.12),teal.opacity(0.035)],startPoint:.topLeading,endPoint:.bottomTrailing),in:RoundedRectangle(cornerRadius:20))
    }
}
struct Panel:View {
    @StateObject var m = Model()
    @StateObject var assistant=SetupState()
    @State var tab = 12
    @State var restoring = false
    func title(_ s:String)->some View { Text(s).font(.headline).foregroundStyle(.secondary).padding(.leading,3).padding(.top,6)}
    func slider(_ label:String,_ key:String,_ range:ClosedRange<Double>)->some View {
        HStack {
            Text(label).frame(width:78,alignment:.leading)
            Slider(value:Binding(get:{Double(m.number(key))},set:{m.set(key,String(Int($0.rounded())))}),in:range){Text(label)}.labelsHidden()
            Text("\(m.number(key))").monospacedDigit().frame(width:25,alignment:.trailing)
            Stepper(label,value:Binding(get:{m.number(key)},set:{m.set(key,String($0))}),in:Int(range.lowerBound)...Int(range.upperBound)).labelsHidden()
        }.frame(height:42)
    }
    func picker(_ label:String,_ k:String,_ options:[(String,String)])->some View {
        HStack {
            Text(label)
            Spacer()
            Picker(label,selection:m.bind(k)){
                if !options.contains(where:{$0.1 == m.get(k)}) {Text("当前设置").tag(m.get(k))}
                ForEach(options,id:\.1){entry in Text(entry.0).tag(entry.1)}
            }.labelsHidden().frame(width:198)
        }.frame(height:43)
    }
    func toggleBox(_ label:String,_ k:String)->some View {
        Toggle(label,isOn:Binding(get:{m.get(k)=="true"},set:{m.set(k,String($0))})).toggleStyle(.switch).controlSize(.small).frame(height:37)
    }
    var appearance:some View {
        Group {
            title("候选框")
            Card {
                HStack {
                    Text("排列方向")
                    Spacer()
                    Picker("排列方向",selection:m.bind("candidate_list_layout")){
                        Text("横排").tag("linear")
                        Text("竖排").tag("stacked")
                    }.pickerStyle(.segmented).labelsHidden().frame(width:180)
                }.frame(height:44)
                Divider()
                slider("每页词数",pageKey,1...9)
                Divider()
                picker("字体","font_face",[("系统默认",""),("苹方","PingFangSC-Regular"),("苹方 · 中等","PingFangSC-Medium"),("宋体","STSongti-SC-Regular"),("楷体","STKaiti")])
                Divider()
                slider("字号","font_point",12...30)
            }
            title("形状与间距")
            Card {
                slider("外框圆角","corner_radius",0...24)
                Divider()
                slider("选中圆角","hilited_corner_radius",0...16)
                Divider()
                slider("竖排行距","line_spacing",0...14).disabled(m.get("candidate_list_layout") == "linear")
                slider("拼音间距","spacing",0...24)
                slider("阴影大小","shadow_size",0...16)
                slider("左右留白","border_width",-5...20)
                slider("上下留白","border_height",-5...20)
            }
            title("显示细节")
            Card {
                toggleBox("显示翻页箭头","show_paging")
                toggleBox("固定候选窗口大小","memorize_size")
                toggleBox("磨砂背景（需透明底色）","translucency")
            }
        }
    }
    var typing:some View {
        Group {
            title("中英文切换")
            Card {
                picker("左 Shift",shiftKey+"L",actions)
                Divider()
                picker("右 Shift",shiftKey+"R",actions)
            }
            Text("“输入字母”会保留正在打的拼音，例如 nihao。“输入候选词”会选中当前高亮的词。").font(.callout).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
            if m.store.compiled[upKey] != nil && m.store.compiled[downKey] != nil {
                title("有候选词时")
                Card {
                    HStack {
                        Text("上一页 / 下一页")
                        Spacer()
                        Picker("翻页按键",selection:Binding(get:{m.get(upKey)},set:{key in
                            if let pair=paging.first(where:{$0.1==key}) {m.set(upKey,key);m.set(downKey,pair.2)}
                        })) {
                            ForEach(paging,id:\.1){p in Text(p.0).tag(p.1)}
                        }.labelsHidden().frame(width:188)
                    }.frame(height:41)
                }
            }
            title("更多按键")
            Card {
                picker("左 Control","ascii_composer/switch_key/Control_L",actions)
                picker("右 Control","ascii_composer/switch_key/Control_R",actions)
                toggleBox("大写锁定保留原功能","ascii_composer/good_old_caps_lock")
                picker("键盘布局","keyboard_layout",[("上次使用","last"),("美式 ABC","default")])
            }
            title("方案选单")
            Card {
                toggleBox("折叠选项","switcher/fold_options")
                toggleBox("缩写选项名称","switcher/abbreviate_options")
            }
            title("拼音与提示")
            Card {
                picker("拼音位置","inline_preedit",[("跟随光标","true"),("放在候选框里","false")])
                Divider()
                picker("状态提示","show_notifications_when",[("适时显示","appropriate"),("始终显示","always"),("不显示","never")])
            }
        }
    }
    var body:some View {
        VStack(spacing:0){
            HStack(spacing:12){
                Image(nsImage:NSImage(named:"Palette") ?? NSApplication.shared.applicationIconImage).resizable().frame(width:52,height:52)
                VStack(alignment:.leading,spacing:4){
                    Text("鼠须管设置 5.2").font(.system(size:22,weight:.semibold))
                    Text(m.ready ? m.schemeName+"  ·  "+m.name(m.theme) : "从安装助手开始").foregroundStyle(.secondary)
                }
                Spacer()
                Button {assistant.showAssistant=true;tab=12} label:{
                    Label(assistant.updates>0 ? "有更新 · "+String(assistant.updates):"安装助手",systemImage:"arrow.down.circle")
                }.disabled(m.busy)
                Button {m.refresh()} label:{Label("刷新",systemImage:"arrow.clockwise")}.disabled(m.busy || m.changed)
                Menu {
                    Button("恢复上次设置…"){restoring = true}.disabled(m.store.last == nil || m.busy || m.changed || !m.ready)
                    Button("打开备份文件夹"){NSWorkspace.shared.open(archiveDir)}.disabled(m.store.last == nil)
                    Divider()
                    Button("打开配置文件夹"){NSWorkspace.shared.open(rimeDir)}
                } label: {Label("更多",systemImage:"ellipsis.circle")}.fixedSize()
            }.padding(.horizontal,23).padding(.vertical,14)
            Divider()
            HStack(alignment:.top,spacing:18){
                VStack(alignment:.leading,spacing:5){
                    ForEach([12,11,10,0,1,2,3,4,5,6,7,8,9],id:\.self){i in
                        Button {tab=i} label:{
                            HStack(spacing:9){
                                Image(systemName:categories[i].1).frame(width:20).foregroundStyle(i == tab ? Color.white:teal)
                                Text(categories[i].0).font(.system(size:14,weight:i==tab ? .semibold:.regular))
                                Spacer(minLength:0)
                            }.padding(.horizontal,10).frame(height:32)
                            .foregroundStyle(i==tab ? Color.white:Color.primary)
                            .background(i==tab ? teal:.clear,in:RoundedRectangle(cornerRadius:9))
                            .contentShape(Rectangle())
                        }.buttonStyle(.plain).disabled(!m.ready && i != 12)
                    }
                    Spacer(minLength:0)
                }.frame(width:147)
                Divider()
                if tab==12 || !m.ready {Studio(m:m,assistant:assistant)} else if tab==11 {ExtensionPane(m:m)} else if tab==10 {IcePane(m:m)} else if tab==8 {Gallery(m:m)} else {
                VStack(alignment:.leading,spacing:10){
                    Text(categories[tab].0).font(.system(size:19,weight:.semibold))
                    ScrollView {
                        VStack(alignment:.leading,spacing:10){
                            switch tab {
                            case 7:appearance
                            case 3:typing
                            default:Extras(m:m,tab:tab)
                            }
                        }.padding(.trailing,10).padding(.bottom,10).frame(maxWidth:.infinity,alignment:.leading)
                    }.id(tab)
                }.frame(width:381)
                if tab==0 {Guide(m:m)} else {Demo(m:m)}
                }
            }.padding(20).disabled(m.busy).onChange(of:m.ready){_,ok in if !ok{tab=12}}
            Divider()
            HStack(spacing:12){
                if m.busy {ProgressView().controlSize(.small)}
                else {Image(systemName:m.changed ? "pencil.circle.fill" : "checkmark.circle.fill").foregroundStyle(m.changed ? .orange : teal)}
                Text(m.busy ? m.status : (m.changed ? "修改尚未应用，应用前会自动备份" : (m.ready ? m.status:"请完成安装助手后重新检查"))).lineLimit(1).foregroundStyle(.secondary)
                Spacer()
                Button("放弃修改"){m.discard()}.disabled(!m.changed || m.busy)
                Button("应用"){m.save(restore:false)}.buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction).disabled(!m.changed || !m.ready || m.busy)
            }.controlSize(.large).padding(.horizontal,24).padding(.vertical,15)
        }
        .onAppear{assistant.restoreNotice();assistant.check(m.store.dir,auto:true)}
        .frame(minWidth:975,idealWidth:1100,minHeight:655,idealHeight:765)
        .background(Color(nsColor:.windowBackgroundColor)).tint(teal)
        .alert("恢复上次设置？",isPresented:$restoring){
            Button("取消",role:.cancel){}
            Button("恢复"){m.save(restore:true)}
        } message:{Text("将恢复到上次应用之前的状态。当前设置也会备份。")}
        .alert("鼠须管设置",isPresented:Binding(get:{m.error != nil},set:{_ in m.error=nil})){
            Button("好"){}
        } message:{Text(m.error ?? "")}
    }
}
class Delegate:NSObject,NSApplicationDelegate {
    func applicationShouldTerminateAfterLastWindowClosed(_ sender:NSApplication)->Bool{true}
}
@main struct Palette:App {
    @NSApplicationDelegateAdaptor(Delegate.self) var delegate
    var body:some Scene{
        Window("鼠须管设置",id:"panel") {Panel()}
            .defaultSize(width:1100,height:765).windowStyle(.hiddenTitleBar).windowResizability(.contentMinSize)
    }
}
