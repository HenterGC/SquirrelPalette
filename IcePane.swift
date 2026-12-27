import SwiftUI
import AppKit

struct IcePane:View {
    @ObservedObject var m:Model
    @State private var page=1
    @State private var check="检测中"
    @State private var newVersion=""
    @State private var testInput=""
    @State private var loading=false
    @State private var probe=0
    var disk:URL {m.store.dir}
    var maps:[String]{namesIn(disk,".gram")}
    var chosen:String {m.get("profile/language")}
    var active:String {m.store.compiled["grammar/language"] ?? ""}
    var ready:Bool {m.get("profile/editable")=="true"}
    var on:Bool {m.get("profile/enabled")=="true"}
    var tables:[String]{m.store.compiled.keys.filter{$0.hasPrefix("table/")}.map{String($0.dropFirst(6))}.sorted()}
    var built:[String]{namesIn(disk,".schema.yaml")}
    func caption(_ s:String)->some View {
        Text(s).font(.callout).foregroundStyle(.secondary).lineSpacing(3).fixedSize(horizontal:false,vertical:true)
    }
    func section(_ text:String,_ icon:String)->some View {
        Label(text,systemImage:icon).font(.headline).padding(.top,3)
    }
    func row(_ name:String,_ hint:String="",_ flag:Binding<Bool>)->some View {
        HStack(spacing:8){
            VStack(alignment:.leading,spacing:3){
                Text(name)
                if !hint.isEmpty{caption(hint)}
            }
            Spacer()
            Toggle(name,isOn:flag).labelsHidden().toggleStyle(.switch).controlSize(.small)
        }.padding(.vertical,hint.isEmpty ? 8:10)
    }
    func flag(_ key:String,_ value:Bool=false)->Binding<Bool> {
        Binding(get:{m.get(key,String(value))=="true"},set:{m.set(key,String($0))})
    }
    func opt(_ key:String)->Binding<Bool>{
        Binding(get:{m.draft[key]=="true" || (m.store.edits[key]==nil && m.store.compiled[key]=="true")},set:{m.draft[key]=$0 ? "true":nil})
    }
    func builtIn(_ indices:Range<Int>)->Binding<Bool> {
        Binding(get:{indices.allSatisfy{m.draft[algebraPath+String($0)]==nil}},set:{on in
            for i in indices {m.draft[algebraPath+String(i)] = on ? nil:blankRule}
        })
    }
    var rulesSafe:Bool {
        initialRules.indices.allSatisfy{i in
            let k=algebraPath+String(i)
            return m.store.compiled[k]==initialRules[i] || m.store.edits[k]==blankRule
        }
    }
    func step(_ name:String,_ k:String,_ range:ClosedRange<Int>)->some View {
        HStack {
            Text(name);Spacer()
            Text(m.get(k,"—")).monospacedDigit()
            Stepper(name,value:Binding(get:{m.number(k)},set:{m.set(k,String($0))}),in:range).labelsHidden()
        }.frame(height:36)
    }
    var spelling:some View {
        HStack(alignment:.top,spacing:20){
            VStack(alignment:.leading,spacing:10){
                section("输入方案","keyboard")
                Card {
                    HStack {Text("雾凇全拼");Spacer();Label("保留",systemImage:"checkmark").foregroundStyle(teal)}.frame(height:38)
                    ForEach(doubleLayouts,id:\.0){pair in
                        Divider()
                        row(pair.1+"双拼",built.contains(pair.0) ? "":"未找到方案文件",flag("layout/"+pair.0)).disabled(!built.contains(pair.0))
                    }
                }
                caption("勾选后加入方案选单。应用后在输入时按 Control + ` 或 F4，再选择双拼。全拼会保留。")
                section("全拼规则","textformat.abc")
                Card {
                    row("超级简拼","用 nh 输入「你好」",builtIn(0..<6))
                    Divider()
                    row("兼容 u 和 v","允许用 v 代替部分音节中的 u",builtIn(6..<10))
                }.disabled(!rulesSafe)
                if !rulesSafe {caption("本机规则顺序有变化，已停用这两个开关。")}
            }.frame(maxWidth:.infinity)
            VStack(alignment:.leading,spacing:10){
                section("纠错与提示","checkmark.bubble")
                Card {
                    row("引擎拼写纠错","对拼写偏差尝试额外匹配",flag("translator/enable_correction"))
                    Divider()
                    row("显示候选拼音","保留雾凇纠错模块提供的注音",flag("translator/keep_comments"))
                }
                section("补充拼写规则","arrow.left.arrow.right")
                Card {
                    ForEach(correctionGroups,id:\.0){g in
                        let k="extra/"+g.0
                        row(g.1,"",opt(k)).disabled(m.store.edits[k]==nil && m.store.compiled[k]=="true")
                    }
                }
                caption("箭头左边是误打的字母，右边是目标拼音。附加规则可能干扰简拼混输，建议只开启常用的几组。")
                TextField("应用后可在这里试打",text:$testInput).textFieldStyle(.roundedBorder).controlSize(.large)
            }.frame(maxWidth:.infinity)
        }
    }
    var language:some View {
        HStack(alignment:.top,spacing:20) {
            VStack(alignment:.leading,spacing:11) {
                section(chosen.hasPrefix("wanxiang") ? "万象语法模型 · 本地" : "本地语法模型","internaldrive")
                Card {
                    row("启用语法模型","帮助判断连续输入时的词语搭配",flag("profile/enabled")).disabled(!ready)
                    Divider()
                    if !chosen.isEmpty {
                        HStack {
                            Text("模型文件")
                            Spacer()
                            if maps.contains(chosen) {
                                Picker("模型",selection:m.bind("profile/language")){
                                    ForEach(maps,id:\.self){Text($0).tag($0)}
                                }.labelsHidden().frame(width:215).disabled(!ready)
                            } else {Text(chosen).foregroundStyle(.secondary)}
                        }.frame(height:40)
                        HStack{Text("文件大小");Spacer();Text(iceFileSize(disk.appendingPathComponent(chosen+".gram"))).foregroundStyle(.secondary)}.frame(height:33)
                        Divider()
                    }
                    HStack{
                        Text("进程检测")
                        Spacer()
                        Text(check).foregroundStyle(check=="已打开模型文件" ? teal:Color.secondary)
                        Button {probe+=1}label:{Image(systemName:"arrow.clockwise")}.help("重新检测鼠须管进程")
                    }.frame(height:40)
                }
                if !ready {caption("尚未找到可管理的雾凇模型配置。不会自动下载模型。")}
                caption("进程检测只检查鼠须管是否打开当前已部署的模型文件。切换输入法后可再检测一次。")
                section("候选建议","text.bubble")
                Card {
                    row("上下文建议","按已有输入上下文调整候选",flag("translator/contextual_suggestions"))
                    Divider()
                    step("同音候选上限","translator/max_homophones",1...30)
                }
                caption("语法模型帮助连续拼音选词。上下文建议可单独开关，不保证上屏后自动弹出下一个词。")
            }.frame(maxWidth:.infinity)
            VStack(alignment:.leading,spacing:11){
                section("搭配参数","slider.horizontal.3")
                Card {
                    ForEach(grammarControls,id:\.0){item in
                        step(item.1,"profile/"+item.0,item.2)
                        if item.0 != "rear_penalty"{Divider()}
                    }
                }.disabled(!ready || !on)
                caption("前两项限定参与评分的搭配长度。后四项是评分调整值，数值越负，对应情况扣分越多。建议先保留原值。")
                if m.number("profile/collocation_min_length")>m.number("profile/collocation_max_length"){
                    Text("最短长度不能超过最长长度。").foregroundStyle(.orange)
                }
                Button("撤销未应用的模型参数修改"){for p in grammarControls{m.draft.removeValue(forKey:"profile/"+p.0)}}
                Spacer(minLength:3)
                HStack{Image(systemName:"lock.shield");Text("模型保存在本机，关闭不会删除文件。")}.font(.callout).foregroundStyle(.secondary)
            }.frame(maxWidth:.infinity)
        }
    }
    var vocabulary:some View {
        HStack(alignment:.top,spacing:20){
            VStack(alignment:.leading,spacing:11){
                section("中文词库","books.vertical")
                Card {
                    if tables.isEmpty {Text("未发现本地词库").padding(.vertical,12)}
                    ForEach(tables,id:\.self){id in
                        row(knownTables[id] ?? id,id+".dict.yaml  ·  "+iceFileSize(disk.appendingPathComponent("cn_dicts/"+id+".dict.yaml")),flag("table/"+id)).disabled(["8105","base"].contains(id))
                        if id != tables.last {Divider()}
                    }
                }
                caption("保留常用字表和基础词库。开关只改变词库引用，不删除文件。重新编译较大的词库可能需要一些时间。")
                Button("打开本地词库目录"){NSWorkspace.shared.open(disk.appendingPathComponent("cn_dicts"))}
                caption("将可信的雾凇格式 .dict.yaml 文件放入该目录后，点顶部刷新，再启用。文件名请使用英文、数字或下划线。")
            }.frame(maxWidth:.infinity)
            VStack(alignment:.leading,spacing:11){
                section("自动补全","text.cursor")
                Card {
                    row("拼音补全","匹配未打完的拼音",flag("translator/enable_completion",true))
                    Divider()
                    row("长词补全","匹配较长的词条",flag("translator/enable_word_completion",true))
                    Divider()
                    row("英文单词补全","适用于雾凇英文词库",flag("melt_eng/enable_completion",true))
                    Divider()
                    row("中英混合词补全","例如含英文字母的技术名词",flag("cn_en/enable_completion",true))
                }
                section("候选排序","list.number")
                Card {
                    row("用户词典与学习","关掉后仍保留已积累的记录",flag("translator/enable_user_dict",true))
                    Divider()
                    step("优先显示的长词数","long_word_filter/count",1...6)
                    step("长词起始位置","long_word_filter/idx",1...9)
                }
                caption("可在左侧「选词与联想」继续设置英文位置和用户词典。")
            }.frame(maxWidth:.infinity)
        }
    }
    var special:some View {
        HStack(alignment:.top,spacing:20) {
            VStack(alignment:.leading,spacing:10){
                section("特殊输入","character.cursor.ibeam")
                Card {
                    ForEach(toolsList,id:\.0){item in
                        let key="recognizer/patterns/"+item.0
                        row(item.1,item.2+"  →  "+item.3,Binding(get:{m.draft[key]==nil && (m.store.compiled[key] != "^$" || m.store.edits[key]=="^$")},set:{m.draft[key]=$0 ? nil:"^$"})).disabled(m.store.compiled[key]==nil || (m.store.compiled[key]=="^$" && m.store.edits[key]==nil))
                        if item.0 != "punct" {Divider()}
                    }
                }
                caption("示例对应雾凇全拼的默认前缀，注意大小写。关闭某项后，面板会停用该前缀的匹配规则。")
            }.frame(maxWidth:.infinity)
            VStack(alignment:.leading,spacing:10){
                section("符号速查","function")
                Card {
                    ForEach([("vsx","数学","∑   ∫   ∞   √"),("vxl","希腊字母","α   β   γ   δ"),("vjt","箭头","←   ↑   →   ↓"),("vfh","常用符号","©   ®   ™")],id:\.0){i in
                        HStack{Text(i.0).monospaced().foregroundStyle(teal).frame(width:45,alignment:.leading);Text(i.1);Spacer();Text(i.2)}.frame(height:40)
                    }
                }
                section("试一试","keyboard")
                Card {
                    row("显示计算器前缀","保留算式开头的 cC",flag("calculator/show_prefix"))
                    TextField("切到中文后试打 cC12+34",text:$testInput).textFieldStyle(.roundedBorder).controlSize(.large).padding(.bottom,10)
                }
                caption("使用当前输入法测试。面板不会保存测试框里的文字。")
            }.frame(maxWidth:.infinity)
        }
    }
    func probeModel()async {
        guard !active.isEmpty,maps.contains(active) else {check=active.isEmpty ? "未启用":"文件缺失";return}
        let path=disk.appendingPathComponent(active+".gram").path
        let opened=await Task.detached {
            let p=Process();p.executableURL=URL(fileURLWithPath:"/usr/sbin/lsof");p.arguments=["-nP","-a","-c","Squirrel","-Fp",path]
            p.standardOutput=FileHandle.nullDevice;p.standardError=FileHandle.nullDevice
            do {try p.run();p.waitUntilExit();return p.terminationStatus==0} catch{return false}
        }.value
        if !Task.isCancelled {check=opened ? "已打开模型文件":"暂未检测到"}
    }
    func checkVersion() async {
        loading=true;defer{loading=false}
        do {
            let url=URL(string:"https://raw.githubusercontent.com/iDvel/rime-ice/main/rime_ice.schema.yaml")!
            let session=URLSession(configuration:.ephemeral)
            defer{session.invalidateAndCancel()}
            let (data,response)=try await session.data(for:URLRequest(url:url,timeoutInterval:12))
            guard (response as? HTTPURLResponse)?.statusCode==200,data.count<500000,let s=String(data:data,encoding:.utf8),
                  let line=s.components(separatedBy:"\n").first(where:{$0.hasPrefix("  version:")}),
                  let r=line.range(of:"[0-9]{4}-[0-9]{2}-[0-9]{2}",options:.regularExpression) else {throw Issue("无法识别版本")}
            let v=String(line[r])
            newVersion = v==m.get("profile/version") ? "与上游版本号一致":"上游 "+v
        } catch {newVersion="查询失败，可重试"}
    }
    var body:some View{
        VStack(alignment:.leading,spacing:14){
            HStack(spacing:13){
                Image(systemName:"snowflake").font(.system(size:27,weight:.medium)).foregroundStyle(teal)
                VStack(alignment:.leading,spacing:4){
                    Text("雾凇拼音").font(.title2.weight(.semibold))
                    Text("全拼方案  ·  "+m.get("profile/version","版本未知")+(active.hasPrefix("wanxiang") ? "  ·  万象语法模型":"")).font(.callout).foregroundStyle(.secondary)
                }
                Spacer()
                Text(newVersion).font(.callout).foregroundStyle(.secondary)
                Button(loading ? "查询中…":"检查版本"){Task{await checkVersion()}}.disabled(loading).help("联网查询 GitHub 上的雾凇全拼版本号，不下载或替换本地配置")
                Link("项目主页 ↗",destination:URL(string:"https://github.com/iDvel/rime-ice")!)
            }.padding(15).background(teal.opacity(0.10),in:RoundedRectangle(cornerRadius:15))
            Picker("雾凇设置",selection:$page){
                Text("方案与纠错").tag(0);Text("语法模型").tag(1);Text("词库与补全").tag(2);Text("特殊输入").tag(3)
            }.labelsHidden().pickerStyle(.segmented).controlSize(.large)
            ScrollView {
                Group {switch page {case 0:spelling;case 1:language;case 2:vocabulary;default:special}}
                    .padding(.trailing,9).padding(.bottom,15)
            }.id(page)
        }.task(id:active+String(probe)+String(m.busy)){if !m.busy {await probeModel()}}
    }
}
