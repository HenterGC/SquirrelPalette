import SwiftUI
import AppKit
import Carbon

let installBackups=archiveDir.deletingLastPathComponent().appendingPathComponent("InstallBackups")
func inputAdded()->Bool{
    guard let list=TISCreateInputSourceList(nil,false)?.takeRetainedValue() as? [TISInputSource] else{return false}
    return list.contains{input in
        guard let value=TISGetInputSourceProperty(input,kTISPropertyBundleID) else{return false}
        return (Unmanaged<CFString>.fromOpaque(value).takeUnretainedValue() as String)=="im.rime.inputmethod.Squirrel"
    }
}
func newPackage() async throws->(URL,String)?{
    let item=try await OfficialAsset.latest(.client)
    if !newerClient(item){return nil}
    let dir=fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try prepareFolder(dir)
    let file=dir.appendingPathComponent("Squirrel.pkg")
    do{
        try await item.download(to:file)
        try runSetupTool("/usr/sbin/pkgutil",["--check-signature",file.path])
        return(file,item.version)
    }catch{try? fm.removeItem(at:dir);throw error}
}
struct UpdateLine {
    let detail:String
    var update=false
}
func checkComponent(_ kind:Component,dir:URL) async ->UpdateLine{
    do{
        let asset=try await OfficialAsset.latest(kind)
        let date=asset.version
        switch kind{
        case .client:
            guard let local=installedVersion() else{return UpdateLine(detail:"待安装 · "+date)}
            return newerClient(asset) ? UpdateLine(detail:local+" → "+date,update:true):UpdateLine(detail:local+" · 无新版")
        case .icePack:
            guard hasIce(dir) else{return UpdateLine(detail:"待安装 · "+date)}
            let saved=receipt(dir)
            if saved.release.isEmpty {
                let src=try await remoteData(URL(string:"https://raw.githubusercontent.com/iDvel/rime-ice/main/rime_ice.schema.yaml")!,limit:2_000_000)
                func version(_ s:String)->String?{
                    s.components(separatedBy:"\n").first{$0.hasPrefix("  version:")}?.split(separator:" ",omittingEmptySubsequences:true).dropFirst().first.map{String($0).trimmingCharacters(in:CharacterSet(charactersIn:"'\""))}
                }
                let local=try String(contentsOf:dir.appendingPathComponent("rime_ice.schema.yaml"),encoding:.utf8)
                if let v=version(local),let next=version(String(decoding:src,as:UTF8.self)){
                    return UpdateLine(detail:v==next ? "手动安装 · 方案版本一致":v+" → "+next,update:v.compare(next,options:.numeric) == .orderedAscending)
                }
                return UpdateLine(detail:"手动安装 · 上游 "+date)
            }
            return saved.release==asset.digest ? UpdateLine(detail:date+" · 已是最新"):UpdateLine(detail:"新发布 · "+date,update:true)
        case .model:
            let local=dir.appendingPathComponent(gramFile)
            guard fm.fileExists(atPath:local.path) else{return UpdateLine(detail:"可选 · "+date)}
            let hash=try fileHash(local)
            return hash==asset.digest ? UpdateLine(detail:"LTS · 已是最新"):UpdateLine(detail:"文件不同 · LTS "+date,update:true)
        }
    }catch{return UpdateLine(detail:"检查失败 · "+error.localizedDescription)}
}
@MainActor final class SetupState:ObservableObject {
    @Published var results=[Component:UpdateLine]()
    @Published var checking=false
    @Published var message=""
    @Published var done=false
    @Published var enabled=inputAdded()
    @Published var options=SetupOptions()
    @Published var preset=1
    @Published var showAssistant=false
    @Published var pending=""
    var package:URL?
    init(){
        UserDefaults.standard.register(defaults:["setupAlerts":true])
        if let data=UserDefaults.standard.data(forKey:"pendingSetupOptions"),let saved=try? JSONDecoder().decode(SetupOptions.self,from:data){
            options=saved;showAssistant=true
            message="已恢复上次选择，完成系统安装后点「开始安装」继续。"
        }
    }
    var updates:Int {results.values.filter{$0.update}.count}
    func check(_ dir:URL,auto:Bool=false){
        enabled=inputAdded()
        let defaults=UserDefaults.standard
        if auto && (!defaults.bool(forKey:"setupAlerts") || Date().timeIntervalSince1970-defaults.double(forKey:"lastSetupCheck")<86400){return}
        guard !checking else{return}
        checking=true
        Task {
            for kind in Component.allCases {
                results[kind]=await checkComponent(kind,dir:dir)
            }
            checking=false
            if !results.values.contains(where:{$0.detail.contains("检查失败")}){
                defaults.set(Date().timeIntervalSince1970,forKey:"lastSetupCheck")
                defaults.set(results.filter{$0.value.update}.keys.map{$0.rawValue},forKey:"pendingSetupUpdates")
            }
        }
    }
    func restoreNotice(){
        if UserDefaults.standard.bool(forKey:"setupAlerts"){
            for key in UserDefaults.standard.stringArray(forKey:"pendingSetupUpdates") ?? [] {
                if let kind=Component(rawValue:key){results[kind]=UpdateLine(detail:"上次发现更新，请重新检查",update:true)}
            }
        }
    }
    func start(_ m:Model){
        guard !m.changed && !m.busy else{return}
        m.busy=true;done=false
        Task {
            defer{m.busy=false;enabled=inputAdded()}
            do{
                if !pending.isEmpty {
                    guard let version=installedVersion(),version.compare(pending,options:.numeric) != .orderedAscending else{throw Issue("还没检测到新版鼠须管。请完成系统安装后再点继续。")}
                    if let package {try? fm.removeItem(at:package.deletingLastPathComponent())}
                    package=nil;pending="";options.updateClient=false
                }
                if clientPath()==nil || options.updateClient {
                    message="正在查询并验证最新鼠须管安装包…";m.status=message
                    if let (url,v)=try await newPackage(){
                        guard NSWorkspace.shared.open(url) else{try? fm.removeItem(at:url.deletingLastPathComponent());throw Issue("无法打开系统安装器。")}
                        package=url;pending=v
                        UserDefaults.standard.set(try? JSONEncoder().encode(options),forKey:"pendingSetupOptions")
                        message="请完成系统安装器的操作，然后回到这里继续。如需注销，重新打开助手即可。"
                        m.status="等待系统安装器完成"
                        return
                    }
                }
                guard let exe=clientPath() else{throw Issue("没有找到鼠须管，请重新检测。")}
                UserDefaults.standard.removeObject(forKey:"pendingSetupOptions")
                let dir=m.store.dir
                let backup=try await prepareEnvironment(dir,options,installBackups,exe){[weak self] status in
                    self?.message=status;m.status=status
                }
                message="配置已就位，正在请求鼠须管重新部署…";m.status=message
                let task=Process();task.executableURL=URL(fileURLWithPath:exe);task.arguments=["--reload"]
                let start=Date()
                try task.run()
                var ready=false
                for _ in 0..<120 {
                    try await Task.sleep(for:.milliseconds(750))
                    let schema=dir.appendingPathComponent("build/rime_ice.schema.yaml")
                    let table=dir.appendingPathComponent("build/rime_ice.table.bin")
                    guard fm.fileExists(atPath:table.path),fm.fileExists(atPath:dir.appendingPathComponent("build/squirrel.yaml").path),
                          let stamp=try? schema.resourceValues(forKeys:[.contentModificationDateKey]).contentModificationDate,
                          (backup==nil || stamp>=start.addingTimeInterval(-1)),
                          let text=try? String(contentsOf:schema,encoding:.utf8),
                          text.contains("schema_id: rime_ice"),(!options.model || text.contains("wanxiang-lts-zh-hans")),
                          (!options.prediction || text.contains("    - predictor\n")) else{continue}
                    ready=true;break
                }
                m.refresh();done=m.ready && ready
                message=done ? "部署检查通过。请切换到鼠须管试打。":"配置已写入，尚未确认部署。添加鼠须管后在输入法菜单点「重新部署」，再点「重新检查」。"
                m.status=message;results.removeAll();options.updateIce=false;options.updateClient=false
                UserDefaults.standard.removeObject(forKey:"pendingSetupUpdates")
                if UserDefaults.standard.bool(forKey:"setupAlerts"){check(dir)}
            }catch{
                message=error.localizedDescription
                m.status="安装未完成";m.error=message
            }
        }
    }
}
struct SetupView:View{
    @ObservedObject var m:Model
    @ObservedObject var assistant:SetupState
    @AppStorage("setupAlerts") var alerts=true
    @State var trial=""
    @State var confirm=false
    @State var theme=""
    @State var layout=""
    @State var count=0
    @State var fuzzy=Set<String>()
    func note(_ text:String)->some View {Text(text).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true).lineSpacing(3)}
    func block<V:View>(_ title:String,@ViewBuilder _ content:()->V)->some View {
        Card{VStack(alignment:.leading,spacing:10){Text(title).font(.headline).foregroundStyle(teal);content()}.padding(.vertical,10).frame(maxWidth:.infinity,alignment:.leading)}
    }
    var body:some View {
        VStack(alignment:.leading,spacing:12){
            block("1   检查安装环境"){
                ForEach(Component.allCases,id:\.self){kind in
                    HStack{
                        let found=kind == .client ? clientPath() != nil:kind == .icePack ? hasIce(m.store.dir):fm.fileExists(atPath:m.store.dir.appendingPathComponent(gramFile).path)
                        Image(systemName:found ? "checkmark.circle.fill":"circle").foregroundStyle(found ? teal:.secondary)
                        Link(kind.rawValue,destination:URL(string:"https://github.com/"+kind.repo+"/releases")!)
                        Spacer()
                        let status=assistant.results[kind]
                        Text(status?.detail ?? (found ? (kind == .client ? installedVersion() ?? "已检测到":"已检测到"):"未安装")).foregroundStyle(status?.update==true ? Color.orange:.secondary).lineLimit(2)
                    }
                }
                HStack{
                    Button(assistant.checking ? "检查中…":"检查最新版本"){assistant.check(m.store.dir)}.disabled(assistant.checking)
                    Toggle("每天首次打开时检查更新并提示",isOn:$alerts)
                        .onChange(of:alerts){_,on in if on {assistant.check(m.store.dir)}else{UserDefaults.standard.removeObject(forKey:"pendingSetupUpdates")}}
                    Spacer()
                    if fm.fileExists(atPath:installBackups.path){Button("安装备份"){NSWorkspace.shared.open(installBackups)}}
                }
                note("检查时连接 GitHub，不上传个人设置。更新须手动确认。雾凇采用官方持续发布包，手动安装的雾凇只比对方案版本。")
            }
            block("2   自动安装与更新"){
                Picker("",selection:$assistant.preset){
                    Text("轻量 · 基础拼音").tag(0);Text("推荐 · 加万象").tag(1);Text("完整 · 加预测与词库").tag(2)
                }.labelsHidden().pickerStyle(.segmented)
                .onChange(of:assistant.preset){_,p in
                    assistant.options.model=p>0;assistant.options.prediction=p==2
                    assistant.options.packs=p==2 ? ["IT","medical","chengyu"]:[]
                }
                HStack{
                    Toggle("万象 LTS 模型（约 384 MB）",isOn:$assistant.options.model)
                    Toggle("下一词预测",isOn:$assistant.options.prediction)
                }
                DisclosureGroup("选装专业词库（已选 \(assistant.options.packs.count) 个）"){
                    LazyVGrid(columns:[GridItem(.adaptive(minimum:155),alignment:.leading)]){
                        ForEach(market){item in Toggle(item.title,isOn:Binding(get:{assistant.options.packs.contains(item.id)},set:{if $0{assistant.options.packs.insert(item.id)}else{assistant.options.packs.remove(item.id)}}))}
                    }.padding(.top,8)
                }
                HStack{
                    if clientPath() != nil {Toggle("更新鼠须管",isOn:$assistant.options.updateClient)}
                    if hasIce(m.store.dir){Toggle("更新雾凇方案",isOn:$assistant.options.updateIce)}
                }
                note("自动补齐鼠须管和雾凇，选中的组件按最新发布安装。未选项目保持原样。同名自定义配置冲突时停止，不会清空原目录。")
                HStack{
                    Button(assistant.pending.isEmpty ? "开始安装…":"已完成系统安装，继续"){confirm=true}
                        .buttonStyle(.borderedProminent).controlSize(.large).disabled(m.changed || assistant.checking)
                    if m.changed {note("请先应用或放弃草稿。")}
                    if !assistant.message.isEmpty {note(assistant.message)}
                }
            }
            block("3   添加输入法并试打"){
                HStack{
                    Button("打开键盘设置"){NSWorkspace.shared.open(URL(string:"x-apple.systempreferences:com.apple.Keyboard-Settings.extension")!)}
                    Button("我已添加，重新检测"){assistant.enabled=inputAdded();m.refresh()}.disabled(m.changed)
                    Text(assistant.enabled ? "已检测到输入源":"尚未检测到输入源").foregroundStyle(.secondary)
                }
                note("系统设置 → 键盘 → 输入法 → 编辑 → ＋ → 简体中文 → 鼠须管。切换到鼠须管，按 F4 选择雾凇拼音。")
                TextField("试打 nihao，看看能否选到「你好」",text:$trial).textFieldStyle(.roundedBorder)
            }
            if m.ready {personal}
        }.alert("开始安装所选组件？",isPresented:$confirm){
            Button("取消",role:.cancel){}
            Button("继续"){assistant.start(m)}
        } message:{Text("从官方发布页下载并校验，在本机备份需要替换的文件，再写入 ~/Library/Rime 并请求重新部署。系统安装授权由你完成。")}
    }
    var personal:some View {
        block("4   个性化设置"){
            HStack{
                Picker("配色",selection:$theme){Text("保留").tag("");ForEach(skins){skin in Text(skin.title).tag(skin.id)}}
                Picker("排列",selection:$layout){Text("保留").tag("");Text("横排").tag("linear");Text("竖排").tag("stacked")}
                Picker("候选数",selection:$count){Text("保留").tag(0);ForEach(3...9,id:\.self){Text(String($0)).tag($0)}}
            }
            DisclosureGroup("手动添加模糊音"){
                LazyVGrid(columns:[GridItem(.adaptive(minimum:100),alignment:.leading)]){
                    ForEach(sounds,id:\.key){pair in Toggle(pair.name,isOn:Binding(get:{fuzzy.contains(pair.key) || m.fuzzyOn(pair)},set:{if $0{fuzzy.insert(pair.key)}else{fuzzy.remove(pair.key)}})).disabled(m.fuzzyOn(pair))}
                }
            }
            Button("加入草稿，再点底部「应用」"){
                if !theme.isEmpty {m.choose(theme)}
                if !layout.isEmpty {m.set("candidate_list_layout",layout)}
                if count>0 {m.set(pageKey,String(count))}
                for pair in sounds where fuzzy.contains(pair.key){m.enable(pair,true)}
                fuzzy.removeAll()
            }
        }
    }
}
