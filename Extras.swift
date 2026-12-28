import SwiftUI
import AppKit
import UniformTypeIdentifiers

let categories = [("模糊拼音","waveform"),("输入模式","character.bubble"),("选词与联想","text.line.first.and.arrowtriangle.forward"),("按键习惯","keyboard"),("应用偏好","macwindow"),("快捷输入","clock"),("常用短语","quote.bubble"),("候选外观","textformat.size"),("主题配色","paintpalette"),("备份与恢复","clock.arrow.circlepath"),("雾凇拼音","snowflake"),("扩展中心","puzzlepiece.extension"),("实用工具","square.grid.2x2.fill")]
let appList = [("终端","com.apple.Terminal"),("VS Code","com.microsoft.VSCode"),("Xcode","com.apple.dt.Xcode"),("Safari","com.apple.Safari"),("备忘录","com.apple.Notes"),("微信","com.tencent.xinWeChat"),("Spotlight","com.apple.Spotlight")]
extension Model {
    func fuzzyOn(_ pair:Pair)->Bool {draft[pair.key]=="true"}
    var activeSounds:[Pair] {sounds.filter{fuzzyOn($0)}}
    func enable(_ pair:Pair,_ flag:Bool){draft[pair.key] = flag ? "true":nil}
    func clearPatch(_ k:String){draft.removeValue(forKey:k)}
    func mode(_ k:String,_ fallback:String)->String {draft[k] ?? (store.edits[k] == nil ? store.compiled[k] : nil) ?? fallback}
    func insertPhrase(_ value:String,_ code:String)throws {
        let text = value.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !text.isEmpty, !text.hasPrefix("#"),text.rangeOfCharacter(from:.controlCharacters)==nil,
              code.range(of:"^[a-z]{1,40}$",options:.regularExpression) != nil else {throw Issue("请填写单行短语和小写字母组成的缩写。")}
        var raw = draft[phraseKey] ?? ""
        guard !raw.isEmpty else {throw Issue("未找到雾凇短语表，未写入。")}
        guard !raw.split(separator:"\n").contains(where:{$0.hasPrefix(text+"\t"+code+"\t") || $0 == text+"\t"+code}) else {throw Issue("短语和缩写已存在。")}
        if !raw.hasSuffix("\n"){raw += "\n"}
        draft[phraseKey] = raw+text+"\t"+code+"\t100\n"
    }
}
struct Extras:View {
    @ObservedObject var m:Model
    let tab:Int
    @State var code = ""
    @State var phrase = ""
    @State var apps = appList
    @State var restore = false
    func note(_ text:String)->some View {Text(text).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true).lineSpacing(3)}
    func label(_ text:String)->some View {Text(text).font(.headline).padding(.top,5)}
    func toggle(_ label:String,_ key:String,_ fallback:Bool = false)->some View {
        Toggle(label,isOn:Binding(get:{m.get(key,String(fallback))=="true"},set:{m.set(key,String($0))})).toggleStyle(.switch).controlSize(.small).frame(height:36)
    }
    func select(_ label:String,_ key:String,_ options:[(String,String)],_ fallback:String = "",clearable:Bool=false)->some View {
        HStack {
            Text(label)
            Spacer()
            Picker(label,selection:Binding(get:{clearable ? (m.draft[key] ?? fallback):m.get(key,fallback)},set:{v in
                if clearable {m.draft[key] = v.isEmpty ? nil:v} else {m.set(key,v)}
            })) {
                ForEach(options,id:\.1){o in Text(o.0).tag(o.1)}
            }.labelsHidden().frame(width:151)
        }.frame(height:37)
    }
    func number(_ label:String,_ key:String,_ range:ClosedRange<Int>)->some View {
        HStack {
            Text(label);Spacer()
            Text("\(m.number(key))").monospacedDigit()
            Stepper(label,value:Binding(get:{m.number(key)},set:{m.set(key,String($0))}),in:range).labelsHidden()
        }.frame(height:37)
    }
    var sound:some View {
        Group {
            HStack {
                Text("已开启 \(m.activeSounds.count) / \(sounds.count) 组").foregroundStyle(.secondary)
                Spacer()
                Button("全部关闭"){for p in sounds {m.enable(p,false)}}.disabled(m.activeSounds.isEmpty)
            }
            ForEach(soundGroups.indices,id:\.self){j in
                label(soundGroups[j].0)
                Card {
                    ForEach(soundGroups[j].1,id:\.key){p in
                        let locked = m.store.compiled[p.key]=="true" && m.store.edits[p.key]==nil
                        HStack {
                            Text(p.name).font(.system(size:14,weight:.medium,design:.rounded)).frame(width:96,alignment:.leading)
                            Text(p.example).foregroundStyle(.secondary)
                            Spacer()
                            if locked {Text("方案自带").font(.caption)}
                            else {Toggle(p.name,isOn:Binding(get:{m.fuzzyOn(p)},set:{m.enable(p,$0)})).toggleStyle(.switch).labelsHidden().controlSize(.small)}
                        }.frame(height:37)
                    }
                }
            }
        }
    }
    var modes:some View {
        let choices = [("输入语言","中文","英文"),("标点","中文标点","英文标点"),("汉字","简体","繁体"),("表情符号","关闭","开启"),("字符宽度","半角","全角"),("辅码查词","正常","单字优先")]
        return Group {
            note("设定重新载入雾凇时的初始状态。选「跟随方案」可取消面板的指定。")
            Card {
                ForEach(choices.indices,id:\.self){i in
                    select(choices[i].0,"switches/@\(i)/reset",[("跟随方案",""),(choices[i].1,"0"),(choices[i].2,"1")],"",clearable:true)
                }
            }
            label("繁体转换")
            Card {
                select("地区偏好","traditionalize/opencc_config",[("通用繁体","s2t.json"),("香港繁体","s2hk.json"),("台湾正体","s2tw.json"),("台湾用词","s2twp.json")])
                select("显示原文","traditionalize/tips",[("不显示","none"),("仅单字","char"),("全部","all")])
            }
            note("临时切换可在打字时按 Control + ` 或 F4 打开方案选单。")
        }
    }
    var words:some View {
        Group {
            label("拼音与词频")
            Card {
                toggle("长词自动补全","translator/enable_word_completion")
                toggle("用户词典与学习","translator/enable_user_dict",true)
                toggle("上下文建议","translator/contextual_suggestions")
                number("优先显示的长词数","long_word_filter/count",1...6)
                number("长词起始位置","long_word_filter/idx",1...9)
                number("同音候选上限","translator/max_homophones",1...30)
            }
            note("关闭用户词典不会清除已有记录。上下文建议依赖本地语言模型。")
            label("中英混输")
            Card {
                select("英文候选后移","reduce_english_filter/mode",[("仅指定词","custom"),("所有英文","all"),("不后移","none")])
                number("后移位置","reduce_english_filter/idx",1...9)
                toggle("中英混合词补全","cn_en/enable_completion")
                toggle("英文用户词典","melt_eng/enable_user_dict")
            }
        }
    }
    var application:some View {
        Group {
            note("指定切换到某个应用时使用的输入语言。可从 Mac 上挑选更多应用。")
            Card {
                ForEach(allApps,id:\.1){app in
                    select(app.0,"app_options/"+app.1+"/ascii_mode",[("跟随原设置",""),("中文","false"),("英文","true")],"",clearable:true)
                }
            }
            Button("添加应用…"){
                let panel=NSOpenPanel()
                panel.directoryURL=URL(fileURLWithPath:"/Applications")
                panel.allowedContentTypes=[.application]
                if panel.runModal() == .OK, let url=panel.url, let id=Bundle(url:url)?.bundleIdentifier,
                   id.range(of:"^[a-zA-Z0-9_.-]+$",options:.regularExpression) != nil, !allApps.contains(where:{$0.1==id}) {
                    apps.append((url.deletingPathExtension().lastPathComponent,id))
                }
            }
            note("新添加的应用在指定中文或英文并应用后保存。")
        }
    }
    var allApps:[(String,String)]{
        var result=apps
        for k in Set(m.draft.keys).union(m.store.edits.keys).sorted() where k.hasPrefix("app_options/") && k.split(separator:"/").count==3{
            let id=String(k.split(separator:"/")[1])
            if !result.contains(where:{$0.1==id}) {result.append((NSWorkspace.shared.urlForApplication(withBundleIdentifier:id)?.deletingPathExtension().lastPathComponent ?? id,id))}
        }
        return result
    }
    var shortcuts:some View {
        Group {
            note("在中文模式下输入右侧的字母就能找到对应内容。修改时请使用不重复的小写字母。")
            Card {
                ForEach(triggers,id:\.1){entry in
                    HStack {
                        Text(entry.0);Spacer()
                        TextField(entry.0,text:m.bind(entry.1)).textFieldStyle(.roundedBorder).frame(width:115)
                    }.frame(height:36)
                }
            }
        }
    }
    var phrasePanel:some View {
        Group {
            note("例如缩写填 xiexie，短语填谢谢你。点「加入列表」后，记得点右下角「应用」。")
            Card {
                TextField("缩写，例如 xiexie",text:$code).textFieldStyle(.roundedBorder).padding(.top,8)
                TextField("要输入的完整短语",text:$phrase).textFieldStyle(.roundedBorder).padding(.vertical,8)
                HStack {
                    Spacer()
                    Button("加入列表"){do{try m.insertPhrase(phrase,code);phrase="";code=""}catch{m.error=error.localizedDescription}}
                    .disabled(phrase.isEmpty || code.isEmpty)
                }.padding(.bottom,8)
                Divider()
                toggle("未打完缩写时也提示","custom_phrase/enable_completion")
            }
            label("已收录的短语")
            note("面板只写入本机文件。备份会包含修改前后的短语表，请勿存放密码。")
            Card {
                let rows=(m.draft[phraseKey] ?? "").components(separatedBy:"\n")
                ForEach(rows.indices.reversed(),id:\.self){i in
                    let fields=rows[i].components(separatedBy:"\t")
                    if !rows[i].hasPrefix("#") && fields.count>=2 {
                        HStack {
                            Text(fields[1]).font(.system(.callout,design:.monospaced)).foregroundStyle(.secondary).frame(width:68,alignment:.leading)
                            Text(fields[0]).lineLimit(2)
                            Spacer()
                            Button {var list=rows;list.remove(at:i);m.draft[phraseKey]=list.joined(separator:"\n")} label:{Image(systemName:"minus.circle")}.buttonStyle(.plain).help("移出列表，应用后生效")
                        }.frame(minHeight:33)
                    }
                }
            }
        }
    }
    var body:some View {
        Group {
            switch tab {
            case 0:sound
            case 1:modes
            case 2:words
            case 4:application
            case 5:shortcuts
            case 6:phrasePanel
            default:
                note("每次应用前自动备份。恢复会回到上一次应用前的状态，请先处理未保存的修改。")
                Card {
                    if let file=m.store.last,let date=(try? file.resourceValues(forKeys:[.creationDateKey]))?.creationDate {
                        Text("最近备份   "+date.formatted()).padding(.vertical,12)
                    } else {Text("新版还没有备份").padding(.vertical,12)}
                    HStack {
                        Button("恢复上次设置…"){restore=true}.disabled(m.changed)
                        Button("打开备份文件夹"){NSWorkspace.shared.open(archiveDir)}
                    }.disabled(m.store.last==nil).padding(.bottom,12)
                }
                .alert("恢复上次设置？",isPresented:$restore){Button("取消",role:.cancel){};Button("恢复"){m.save(restore:true)}}
                Button("打开鼠须管配置文件夹"){NSWorkspace.shared.open(rimeDir)}
                note("与设置 2 共用备份。早期版本的备份仍在原来的文件夹中。")
            }
        }
    }
}
struct Guide:View {
    @ObservedObject var m:Model
    @State var text = ""
    var body:some View {
        VStack(alignment:.leading,spacing:17){
            Label("试试模糊拼音",systemImage:"keyboard").font(.title3.weight(.semibold))
            let first=m.activeSounds.first ?? sounds[0]
            let example=first.example.components(separatedBy:" → ")
            VStack(alignment:.leading,spacing:16){
                Text(first.name).font(.headline).foregroundStyle(teal)
                HStack(spacing:15){
                    Text(example[0]).font(.system(size:25,weight:.medium,design:.rounded))
                    Image(systemName:"arrow.right").foregroundStyle(.secondary)
                    Text(example[1]).font(.system(size:26,weight:.medium)).padding(10).background(teal.opacity(0.15),in:RoundedRectangle(cornerRadius:10))
                }
                Text("开启后，输入 "+example[0]+" 也可以找到“"+example[1]+"”。原来的拼法仍然可用。").lineSpacing(4).fixedSize(horizontal:false,vertical:true)
            }.frame(maxWidth:.infinity,alignment:.leading).padding(18).background(Color(nsColor:.controlBackgroundColor),in:RoundedRectangle(cornerRadius:15))
            Text("只勾选容易混淆的几组，可以减少无关候选。示例仅说明规则。").foregroundStyle(.secondary).lineSpacing(4).fixedSize(horizontal:false,vertical:true)
            Divider()
            Text("打字测试").font(.headline)
            TextField("应用后，切到雾凇拼音试打",text:$text).textFieldStyle(.roundedBorder).controlSize(.large)
            Text("测试框使用当前输入法。未应用的修改不会生效。").font(.callout).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
            Spacer()
        }.padding(20).background(LinearGradient(colors:[teal.opacity(0.13),teal.opacity(0.04)],startPoint:.topLeading,endPoint:.bottomTrailing),in:RoundedRectangle(cornerRadius:20))
    }
}
