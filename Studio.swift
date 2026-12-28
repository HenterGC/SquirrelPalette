import SwiftUI
import UniformTypeIdentifiers

let profileKeys=[("输入语言","ascii_mode","英文","中文"),("标点","ascii_punct","英文","中文"),("字符宽度","full_shape","全角","半角"),("表情","emoji","开启","关闭"),("繁体","traditionalization","开启","关闭"),("下一词预测","prediction","开启","关闭")]
let appModes=[("编程",["true","true","false","false","false","false"]),("聊天",["false","false","false","true","false","true"]),("写作",["false","false","false","false","false","false"])]
struct Studio:View {
    @ObservedObject var m:Model
    @State var page=0
    @State var answers=Array(repeating:"",count:quiz.count)
    @State var entries=[Entry]()
    @State var incoming=[Entry]()
    @State var threshold=10
    @State var message=""
    @State var apps=appList+[("Word","com.microsoft.Word")]
    @State var app=appList[0].1
    @State var report=[Finding]()
    @State var dates=[URL]()
    @State var chosen:URL?
    @State var changes=[String]()
    @State var canUndo=false
    @State var confirm=false
    @State var clean=false
    @State var repair=false
    let tabs=["安装引导","拼音测试","词库中心","输入法体检","应用场景","配置历史"]
    func hint(_ s:String)->some View {Text(s).foregroundStyle(.secondary).font(.callout).fixedSize(horizontal:false,vertical:true).lineSpacing(3)}
    func group<V:View>(_ title:String,_ symbol:String,@ViewBuilder _ body:()->V)->some View{
        Card {VStack(alignment:.leading,spacing:10){
            Label(title,systemImage:symbol).font(.headline).foregroundStyle(teal)
            body()
        }.padding(.vertical,10).frame(maxWidth:.infinity,alignment:.leading)}
    }
    func link(_ s:String,_ url:String)->some View {Link(destination:URL(string:url)!){Label(s,systemImage:"arrow.up.right.square")}}
    func update(){
        report=diagnose(m.store)
        dates=m.store.history
        if page==2 {loadEntries()}
        if page==5 {review(dates.first)}
        if !m.ready && page != 3 {page=0}
        for key in m.draft.keys where key.hasPrefix("app_options/"){
            let p=key.split(separator:"/")
            if p.count==3 && !apps.contains(where:{$0.1==p[1]}) {let id=String(p[1]);apps.append((NSWorkspace.shared.urlForApplication(withBundleIdentifier:id)?.deletingPathExtension().lastPathComponent ?? id,id))}
        }
    }
    var body:some View{
        VStack(alignment:.leading,spacing:14){
            HStack{
                Text(tabs[page]).font(.title2.bold())
                Spacer()
                Button("重新检查"){m.refresh();update()}.disabled(m.changed)
            }
            Picker("",selection:$page){
                ForEach(tabs.indices,id:\.self){i in Text(tabs[i]).tag(i)}
            }.labelsHidden().pickerStyle(.segmented)
            ScrollView{
                VStack(alignment:.leading,spacing:12){
                    if !m.ready && page != 0 && page != 3 {
                        Text("配置尚未就绪，请完成安装后再使用。")
                        Button("返回安装引导"){page=0}
                    }else{
                        switch page {
                        case 0:onboarding
                        case 1:test
                        case 2:words
                        case 3:health
                        case 4:profiles
                        default:history
                        }
                    }
                }.frame(maxWidth:.infinity,alignment:.leading).padding(.trailing,10).padding(.bottom,15)
            }.id(page)
        }.frame(maxWidth:.infinity,alignment:.leading)
        .onAppear{if m.ready && squirrelPath.contains(where:fm.isExecutableFile) {page=3};update()}
        .onChange(of:page){_,p in if p==2 {loadEntries()};if p==5 {review(dates.first)}}
        .onChange(of:m.status){_,_ in update()}
        .onChange(of:m.store.original){_,_ in update()}
        .onChange(of:m.busy){_,b in if !b {update()}}
        .onChange(of:m.draft[wordKey]){_,_ in if page==2{loadEntries()}}
        .alert("回到所选时间之前？",isPresented:$confirm){
            Button("取消",role:.cancel){}
            Button("恢复"){if let url=chosen {m.save(restore:true,historyURL:url)}}
        } message:{Text("将覆盖预览中列出的配置文件。当前状态会先备份，外部修改会阻止回退。")}
        .alert("移除低权重词条？",isPresented:$clean){
            Button("取消",role:.cancel){}
            Button("从草稿移除",role:.destructive){stage(entries.filter{$0.weight>threshold})}
        } message:{Text("仅移除扩展词库中权重不超过 \(threshold) 的 \(lowCount) 条。点应用才写入。")}
        .alert("补齐面板扩展？",isPresented:$repair){
            Button("取消",role:.cancel){}
            Button("补齐"){do{try installAssets(m.store.edits,dir:m.store.dir);update();m.status="已检查扩展文件，请重新部署"}catch{m.error=error.localizedDescription}}
        }message:{Text("仅复制已启用功能缺少的面板脚本和预测库，不会覆盖同名文件。")}
    }
    func step<V:View>(_ i:Int,_ title:String,_ body:String,@ViewBuilder _ actions:()->V)->some View{
        let ok=report.indices.contains(i) && report[i].ok
        return group("\(i+1)   "+title+(ok ? "   ·   已检测到":""),ok ? "checkmark.circle.fill":"circle"){
            hint(body)
            HStack(spacing:16){actions()}
        }
    }
    var onboarding:some View{
        Group{
            if m.ready {Label("当前配置可读取，已安装的步骤可以跳过。",systemImage:"checkmark.seal.fill")}
            else{hint("鼠须管负责打字，雾凇提供拼音方案。这个面板负责调整它们。\n当前检查结果  "+m.status)}
            step(0,"安装鼠须管","打开官网，选择 macOS 鼠须管并运行安装包。按安装器提示注销或重启。进入系统设置 → 键盘 → 输入法 → 编辑，点 ＋，在简体中文里添加鼠须管。切换到鼠须管并试打一次。"){
                link("官方下载","https://rime.im/download/")
                Button("打开键盘设置"){NSWorkspace.shared.open(URL(string:"x-apple.systempreferences:com.apple.Keyboard-Settings.extension")!)}
            }
            step(1,"添加雾凇拼音","打开项目页，点 Code → Download ZIP 并解压。首次安装时，将包含 rime_ice.schema.yaml 的那一层中的文件和子目录放进配置目录，别套一层文件夹。已有配置请先完整备份，遇到同名文件先取消，按官方说明合并。"){
                link("雾凇项目与说明","https://github.com/iDvel/rime-ice#安装")
                Button("打开配置目录"){NSWorkspace.shared.open(m.store.dir)}.disabled(!fm.fileExists(atPath:m.store.dir.path))
                Text("~/Library/Rime").textSelection(.enabled).foregroundStyle(.secondary)
            }
            step(2,"重新部署并验证","在菜单栏切到鼠须管，点输入法图标 → 重新部署。完成后按 F4 选择雾凇拼音，试打 nihao，再点右上角「重新检查」。"){
                Button("查看体检结果"){page=3}
                Button("开始拼音测试"){page=1}.disabled(!m.ready)
            }
            group("按需添加联想功能","sparkles"){
                hint("先确保普通拼音能用。上屏后接词可在「扩展中心 → 下一词预测」开启，需鼠须管包含预测插件和面板自带的预测库。万象语法模型用于整句选词，如需使用，选与雾凇兼容的简体模型，解压后将 .gram 文件放在 ~/Library/Rime，按模型说明配置 grammar 并重新部署。在「雾凇拼音 → 语法模型」检查。")
                link("万象模型发布页","https://github.com/amzxyz/RIME-LMDG/releases")
            }
        }
    }
    var test:some View{
        let result=quizResult(answers)
        let filled=answers.filter{!$0.isEmpty}.count
        let names=sounds.filter{result.1[$0.key] != nil}.map{$0.name}+correctionGroups.filter{result.1["extra/"+$0.0] != nil}.map{$0.1}
        return Group{
            group("按平时习惯输入拼音   ·   \(filled) / 20","keyboard"){
                hint("切到英文，填写每个字的无声调拼音。只分析下面的输入，不记录其他应用的按键。可只填一部分。")
                LazyVGrid(columns:Array(repeating:GridItem(.flexible()),count:4),spacing:10){
                    ForEach(quiz.indices,id:\.self){i in
                        HStack{
                            Text(quiz[i].0).font(.title3)
                            TextField("拼音",text:$answers[i]).textFieldStyle(.roundedBorder)
                        }
                    }
                }
            }
            group("建议   ·   \(result.0) 项匹配标准拼音","lightbulb"){
                Text(names.isEmpty ? "暂未发现对应的混淆或字母颠倒模式":names.joined(separator:"    ")).font(.headline)
                hint("根据本次输入匹配 8 组模糊音与 4 种字母颠倒。偶尔打错也可能触发建议，未识别的拼写不自动处理。")
                HStack{
                    Button("将建议加入草稿"){m.draft.merge(result.1){_,v in v}}.disabled(result.1.allSatisfy{m.draft[$0.key]==$0.value})
                    Button("重新测试"){answers=Array(repeating:"",count:quiz.count)}
                }
                ForEach(quiz.indices,id:\.self){i in
                    let v=answers[i].lowercased().trimmingCharacters(in:.whitespaces)
                    if !v.isEmpty && v != quiz[i].1 {hint(quiz[i].0+"    "+v+" → "+quiz[i].1+(v==quiz[i].2 ? "    已匹配规则":"    请核对拼写"))}
                }
            }
        }
    }
    func loadEntries(){
        do{entries=try readWords(m.draft[wordKey] ?? "");message=""}
        catch{message=error.localizedDescription;entries=[]}
    }
    func stage(_ next:[Entry]){
        let raw=encodedWords(next)
        guard raw.utf8.count<=4_000_000 else{m.error="扩展词库总大小超过 4 MB";return}
        entries=next;m.draft[wordKey]=raw;incoming=[]
    }
    func browse(){
        let p=NSOpenPanel();p.allowedContentTypes=[.plainText,.commaSeparatedText,.tabSeparatedText]
        guard p.runModal() == .OK,let file=p.url else{return}
        do{
            guard (try file.resourceValues(forKeys:[.fileSizeKey]).fileSize ?? 0)<=4_000_000 else{throw Issue("请选择 4 MB 以内的文件。")}
            incoming=try parseWords(String(contentsOf:file,encoding:.utf8))
            if incoming.isEmpty{throw Issue("未读取到词条。")}
        }catch{m.error=error.localizedDescription}
    }
    var lowCount:Int {entries.filter{$0.weight<=threshold}.count}
    var words:some View{
        let ids=Set(entries.map{$0.id})
        let merged=mergedWords(entries,incoming)
        return Group{
            if !message.isEmpty {Text(message).foregroundStyle(.orange)}
            else {
                group("离线小词包   ·   扩展词库共 \(entries.count) 条","books.vertical"){
                    hint("内置精选示例，可一键补齐缺少的词。按「词条 + 拼音」合并，重复时保留较高权重。点击底部应用后部署。")
                    LazyVGrid(columns:[GridItem(.flexible()),GridItem(.flexible())],spacing:12){
                        ForEach(packs,id:\.0){pack in
                            let list=pack.2.split(separator:" ").map{Entry(word:String($0),code:"",weight:100)}
                            let count=list.filter{!ids.contains($0.id)}.count
                            HStack{
                                VStack(alignment:.leading,spacing:4){
                                    Label(pack.0+" · \(list.count)",systemImage:pack.1).font(.headline)
                                    hint(list.prefix(2).map{$0.word}.joined(separator:"、"))
                                }
                                Spacer()
                                Button(count==0 ? "已加入":"加入 \(count) 条"){stage(mergedWords(entries,list))}.disabled(count==0 || !incoming.isEmpty)
                            }.padding(10).background(teal.opacity(0.06),in:RoundedRectangle(cornerRadius:9)).help(pack.2)
                        }
                    }
                }
                group("导入与清理","square.and.arrow.down"){
                    hint("UTF-8 的 TXT 或 CSV，一行一个中文词，或写成「机器学习,ji qi xue xi,100」。支持制表符，不支持带引号字段。空拼音由雾凇推导。")
                    if incoming.isEmpty {
                        HStack{
                            Button("选择文件…"){browse()}
                            Button("合并重复项 · \(entries.count-merged.count)"){stage(merged)}.disabled(merged.count==entries.count)
                            Spacer()
                            Stepper("权重 ≤ \(threshold)",value:$threshold,in:1...1000)
                            Button("清理 \(lowCount) 条…"){clean=true}.disabled(lowCount==0)
                        }
                        hint("仅处理扩展词库。权重来自导入值，不代表实际使用次数。不会清理个人学习记录。")
                    }else{
                        Text("读取 \(incoming.count) 条，合并后净增 \(merged.count-entries.count) 条")
                        hint(incoming.prefix(12).map{$0.word}.joined(separator:"、"))
                        HStack{Button("合并到草稿"){stage(merged)};Button("取消导入"){incoming=[]}}
                    }
                }
            }
        }
    }
    var health:some View{
        Group{
            group("本机检查   ·   \(report.filter{$0.ok}.count) / \(report.count) 项通过","stethoscope"){
                ForEach(report.indices,id:\.self){i in
                    let row=report[i]
                    HStack{
                        Image(systemName:row.ok ? "checkmark.circle.fill":"exclamationmark.triangle.fill").foregroundStyle(row.ok ? teal:.orange)
                        Text(row.label).frame(width:96,alignment:.leading)
                        hint(row.detail)
                        Spacer()
                    }.padding(.vertical,3)
                    if i<report.count-1 {Divider()}
                }
                if !m.ready {Text(m.status).foregroundStyle(.orange)}
            }
            HStack{
                Button("查看安装引导"){page=0}
                Button("补齐面板扩展文件…"){repair=true}.disabled(!m.ready || m.changed || (!needsFilter(m.store.edits) && !modules4.contains{m.store.edits["xI/off/"+$0.1]=="1"}))
                Button("打开配置目录"){NSWorkspace.shared.open(m.store.dir)}.disabled(!fm.fileExists(atPath:m.store.dir.path))
            }
            hint("检查磁盘文件和已部署配置，不执行第三方 Lua。文件存在不代表运行成功。修改后请重新部署，再点右上角「重新检查」。")
        }
    }
    func chooseApp(){
        let panel=NSOpenPanel();panel.allowedContentTypes=[.application];panel.directoryURL=URL(fileURLWithPath:"/Applications")
        if panel.runModal() == .OK,let url=panel.url,let id=Bundle(url:url)?.bundleIdentifier,id.range(of:"^[a-zA-Z0-9_.-]+$",options:.regularExpression) != nil{
            if !apps.contains(where:{$0.1==id}) {apps.append((url.deletingPathExtension().lastPathComponent,id))}
            app=id
        }
    }
    var profiles:some View{
        let path="app_options/"+app+"/"
        let canPredict=m.draft["xI/predict"]=="1"
        return Group{
            group("切换到应用时","macwindow"){
                HStack{
                    Picker("应用",selection:$app){ForEach(apps,id:\.1){a in Text(a.0).tag(a.1)}}.frame(width:265)
                    Button("添加应用…"){chooseApp()}
                    Spacer()
                    hint(app)
                }
                HStack{
                    ForEach(appModes,id:\.0){mode in
                        Button(mode.0+"预设"){
                            for (i,k) in profileKeys.enumerated() where k.1 != "prediction" || canPredict {m.draft[path+k.1]=mode.1[i]}
                        }
                    }
                    Button("清除本应用规则"){for k in profileKeys{m.draft.removeValue(forKey:path+k.1)}}
                }
            }
            group("场景规则","slider.horizontal.3"){
                ForEach(profileKeys,id:\.1){k in
                    HStack{
                        Text(k.0);Spacer()
                        Picker("",selection:Binding(get:{m.draft[path+k.1] ?? ""},set:{m.draft[path+k.1]=$0.isEmpty ? nil:$0})){
                            Text("跟随原设置").tag("");Text(k.2).tag("true");Text(k.3).tag("false")
                        }.labelsHidden().pickerStyle(.segmented).frame(width:305).disabled(k.1=="prediction" && !canPredict)
                    }
                }
                hint("应用后切换到其他窗口再切回。预测需先在扩展中心开启。跟随原设置表示不强制切换，可能沿用上一窗口状态。词库和纠错规则仍由全局方案决定。")
            }
        }
    }
    func review(_ url:URL?){
        chosen=url;canUndo=false;changes=[]
        guard let url else{return}
        do{
            let past=try m.store.previous(url)
            changes=differences(m.store.original,past)
            canUndo = !changes.isEmpty
        }catch{changes=[error.localizedDescription]}
    }
    func dateLabel(_ url:URL)->String{
        guard let n=Double(url.lastPathComponent.prefix(13)) else{return url.lastPathComponent}
        return Date(timeIntervalSince1970:n/1000).formatted(date:.numeric,time:.standard)
    }
    var history:some View{
        Group{
            group("配置时间线   ·   \(dates.count) 份备份","clock.arrow.circlepath"){
                if dates.isEmpty{hint("每次应用修改前自动创建备份。第一次修改后即可在这里回退。")}
                else{
                    Picker("回到这次修改之前",selection:Binding(get:{chosen},set:{review($0)})){
                        ForEach(dates,id:\.self){url in Text(dateLabel(url)).tag(Optional(url))}
                    }
                    hint("下面显示从当前状态回退后的变化。回退会同时撤销此后的修改。仅恢复面板管理的配置和词条，保留已安装的模型和脚本。")
                    HStack{
                        Button("恢复到此版本…"){confirm=true}.disabled(!canUndo || m.changed)
                        Button("打开备份目录"){NSWorkspace.shared.open(m.store.backups)}
                    }
                }
            }
            if !dates.isEmpty{
                group("回退预览","arrow.left.arrow.right"){
                    if changes.isEmpty{hint("和当前配置相同。")}
                    ForEach(changes.indices,id:\.self){i in Text(changes[i]).textSelection(.enabled)}
                }
            }
        }
    }
}
