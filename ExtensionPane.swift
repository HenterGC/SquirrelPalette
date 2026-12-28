import SwiftUI
import AppKit

struct ExtensionPane:View {
    @ObservedObject var m:Model
    @State var page=0
    @State var sample=""
    @State var search=""
    let editable:[String:ClosedRange<Int>]=["menu/page_size":1...9,"translator/max_homophones":1...30,"translator/spelling_hints":0...20,"reduce_english_filter/idx":1...9,"long_word_filter/count":1...6,"long_word_filter/idx":1...9,"style/spacing":0...30,"style/font_point":12...30,"style/corner_radius":0...24]
    let tabs=["下一词预测","候选管理","中英排序","按键与标点","外观","Lua 模块","高级配置"]
    func field(_ k:String,_ fallback:String="")->Binding<String>{
        Binding(get:{m.draft[k] ?? fallback},set:{m.draft[k]=$0.isEmpty ? nil:$0})
    }
    func toggle(_ title:String,_ k:String)->some View{
        Toggle(title,isOn:Binding(get:{m.draft[k]=="1"},set:{m.draft[k]=$0 ? "1":nil})).toggleStyle(.switch).frame(height:42)
    }
    func step(_ title:String,_ k:String,_ d:Int,_ max:Int)->some View{
        HStack{Text(title);Spacer();Text(field(k,String(d)).wrappedValue).monospacedDigit()
            Stepper(title,value:Binding(get:{Int(m.draft[k] ?? "") ?? d},set:{m.draft[k]=String($0)}),in:1...max).labelsHidden()
        }.frame(height:40)
    }
    func heading(_ s:String)->some View{Text(s).font(.headline).padding(.top,6)}
    func note(_ s:String)->some View{Text(s).foregroundStyle(.secondary).lineSpacing(4).fixedSize(horizontal:false,vertical:true)}
    var prediction:some View {
        let enabled=m.draft["xI/predict"]=="1"
        return HStack(alignment:.top,spacing:20){
            VStack(alignment:.leading,spacing:14){
                heading("上屏后预测下一个词")
                Card{
                    toggle("下一词预测","xI/predict")
                    Divider()
                    step("最多显示","xI/count",5,9).disabled(!enabled)
                    step("连续预测次数","xI/depth",1,5).disabled(!enabled)
                }
                note("选词后自动弹出下一组候选。数字键选词，空格接受首选，Esc 或退格收起。继续打拼音可开始新词。")
                heading("本地资源")
                Card{
                    HStack{Text("雾凇方案");Spacer();Text(m.store.compiled["live/predict"]=="true" ? "已配置预测":"未配置预测")}.padding(.vertical,10)
                    Divider()
                    HStack{Text("预测词库");Spacer();Text(fm.fileExists(atPath:m.store.dir.appendingPathComponent("predict.db").path) ? "已在本机":"应用时安装")}.padding(.vertical,10)
                }
                note("首次启用会在 Rime 目录安装官方 predict.db 和本地候选过滤脚本。关闭后保留文件，不再调用预测。万象语法模型不受影响。")
                Link("Rime 官方预测库 ↗",destination:URL(string:"https://github.com/rime/librime-predict/releases/tag/data-1.0")!)
            }.frame(maxWidth:.infinity)
            VStack(alignment:.leading,spacing:19){
                Label("输入示例",systemImage:"text.bubble").font(.headline)
                Text("安徽").font(.system(size:25,weight:.semibold))
                HStack(spacing:6){
                    ForEach(Array(["省","市场","合肥","大学","农业"].prefix(Int(m.draft["xI/count"] ?? "") ?? 5).enumerated()),id:\.offset){i,w in
                        Text("\(i+1) "+w).padding(6).background(i==3 ? teal.opacity(0.22):Color.clear,in:RoundedRectangle(cornerRadius:6))
                    }
                }.lineLimit(1).minimumScaleFactor(0.75).padding(6).background(Color(nsColor:.controlBackgroundColor),in:RoundedRectangle(cornerRadius:10))
                note("在测试配置中，上屏「安徽」后按 4 可以接上「大学」。此处是示例，实际顺序可能不同。")
                Divider()
                Text("试打").font(.headline)
                TextField("应用后试打 anhui",text:$sample).textFieldStyle(.roundedBorder).controlSize(.large)
                note("这个输入框使用当前输入法，面板不会保存测试内容。")
                Spacer()
            }.padding(20).frame(maxWidth:.infinity,minHeight:410,alignment:.topLeading).background(teal.opacity(0.08),in:RoundedRectangle(cornerRadius:16))
        }
    }
    func editor(_ title:String,_ k:String,_ hint:String)->some View{
        VStack(alignment:.leading,spacing:8){
            heading(title);note(hint)
            TextEditor(text:field(k)).font(.body).padding(6).frame(height:84).background(Color(nsColor:.textBackgroundColor),in:RoundedRectangle(cornerRadius:9))
        }
    }
    var management:some View{
        VStack(alignment:.leading,spacing:12){
            editor("置顶已有候选","xI/pin","每行一组，例如 ta 她 他 它。仅调整已有候选的顺序，新增缩写请使用「常用短语」。")
            editor("隐藏词条","xI/hide","用空格或换行分隔。匹配完整候选词，移出列表即可恢复。")
            editor("降低优先级","xI/lower","把匹配的词移到前三个正常候选之后。此操作不修改学习记录。")
            note("清空对应列表并应用即可关闭。隐藏和降序仅作用于雾凇全拼，首次使用会安装本地 Lua 过滤脚本。")
        }
    }
    var weights:some View {
        VStack(alignment:.leading,spacing:12){
            heading("各类候选的初始权重")
            note("提高权重会让这一类候选更靠前。最终排序还受到词频、用户输入和过滤规则影响。")
            Card {
                ForEach([("中文拼音","translator"),("英文单词","melt_eng"),("中英混合","cn_en"),("常用短语","custom_phrase")],id:\.1){row in
                    let k=row.1+"/initial_quality"
                    HStack{Text(row.0).frame(width:95,alignment:.leading)
                        Slider(value:Binding(get:{Double(m.get(k)) ?? 1},set:{m.set(k,String(format:"%.1f",$0))}),in:0...Double(row.1=="custom_phrase" ? 100:5),step:0.1)
                        Text(m.get(k)).monospacedDigit().frame(width:48)
                    }.frame(height:43)
                }
            }
            editor("追加英文后移名单","xI/english","使用小写英文单词，以空格或换行分隔。请配合「选词与联想」中的英文候选后移模式使用。")
            Button("撤销未应用的权重调整"){for name in ["translator","melt_eng","cn_en","custom_phrase"]{let k=name+"/initial_quality";m.draft[k]=m.store.edits[k]}}
        }
    }
    var keyboard:some View{
        HStack(alignment:.top,spacing:18){
            VStack(alignment:.leading,spacing:12){
                heading("候选与切换键")
                Card{
                    toggle("分号选第二项，单引号选第三项","xD/select")
                    ForEach(shortcuts,id:\.1){row in
                        HStack{Text(row.0);Spacer();Picker(row.0,selection:field("xD/"+row.1)){
                            Text("不增加快捷键").tag("")
                            ForEach(["e","j","k","m","u","y","g","r"],id:\.self){c in Text("Control + "+c.uppercased()).tag("Control+"+c)}
                        }.labelsHidden().frame(width:155)}.frame(height:39)
                    }
                }
                note("在原快捷键之外追加，避免与常用软件快捷键冲突。有候选时，选词键优先于标点。")
            }.frame(maxWidth:.infinity)
            VStack(alignment:.leading,spacing:12){
                heading("中文半角模式下的标点")
                Card{
                    ForEach(marks.indices,id:\.self){i in
                        let mark=marks[i]
                        HStack{Text(mark.0);Spacer();Picker(mark.0,selection:field("xI/mark"+String(i))){
                            Text("默认").tag("");Text(mark.1).tag("en");Text(mark.2).tag("zh")
                        }.labelsHidden().pickerStyle(.segmented).frame(width:200)}.frame(height:40)
                    }
                }
            }.frame(maxWidth:.infinity)
        }
    }
    var style:some View {
        VStack(alignment:.leading,spacing:13){
            heading("跟随系统外观")
            Card {
                ForEach([("浅色模式",schemeKey),("深色模式",schemeKey+"_dark")],id:\.1){item in
                    HStack{Text(item.0);Spacer()
                        Picker(item.0,selection:m.bind(item.1)){
                            ForEach(m.store.themes,id:\.self){id in Text(m.name(id)).tag(id)}
                        }.labelsHidden().frame(width:240)
                    }.frame(height:43)
                }
            }
            note("这里只列已安装的主题。新配色先在「主题配色」中应用一次。使用一键切换会重新统一两种模式。")
            heading("显示细节")
            note("主题自带的编号格式会覆盖全局格式。字号与光标选项适用于浅色模式所选主题。")
            Card {
                HStack{Text("全局编号格式");Spacer()
                    Picker("编号格式",selection:field("xS/labels")){
                        Text("跟随方案").tag("");Text("不带点").tag("circle");Text("带点").tag("dot");Text("不显示").tag("none")
                    }.labelsHidden().frame(width:160)
                }.frame(height:40)
                toggle("圆圈序号 ① ② ③（全局）","xD/circle")
                ForEach([("编号字号","label_font_point"),("注释字号","comment_font_point")],id:\.1){p in
                    HStack{Text(p.0);Spacer();Text(m.get(p.1,"跟随主题"))
                    Stepper(p.0,value:Binding(get:{Int(m.get(p.1)) ?? 14},set:{m.set(p.1,String($0))}),in:8...32).labelsHidden()}.frame(height:40)
                }
                Toggle("在光标处显示选中候选",isOn:Binding(get:{m.get("inline_candidate")=="true"},set:{m.set("inline_candidate",String($0))})).toggleStyle(.switch).frame(height:42)
            }
        }
    }
    var lua:some View {
        VStack(alignment:.leading,spacing:12){
            heading("雾凇全拼 · 过滤器")
            note("关闭后跳过对应处理，不删除脚本。恢复开关并应用即可重新使用。")
            Card {
                ForEach(modules4,id:\.1){row in
                    Toggle(row.2,isOn:Binding(get:{m.draft["xI/off/"+row.1] != "1"},set:{m.draft["xI/off/"+row.1]=$0 ? nil:"1"})).toggleStyle(.switch).frame(height:42)
                }
            }
            note("此处只支持能识别的雾凇模块，不运行外部上传的 Lua 代码。")
        }
    }
    var advanced:some View {
        VStack(alignment:.leading,spacing:12){
            heading("生效配置速查")
            note("下面列出已加载的配置。可编辑的数值会显示步进器，其他字段只读。列表和完整 YAML 请查看配置目录。")
            Button("打开配置目录"){NSWorkspace.shared.open(m.store.dir)}
            TextField("搜索配置路径，例如 grammar、font、translator",text:$search).textFieldStyle(.roundedBorder)
            LazyVStack(alignment:.leading){
                ForEach(m.store.compiled.keys.filter{!$0.hasPrefix("__") && !extKey($0) && (search.isEmpty || $0.localizedCaseInsensitiveContains(search))}.sorted(),id:\.self){k in
                    HStack{Text(k).font(.system(.callout,design:.monospaced));Spacer();if let range=editable[k] {
                        Text(m.get(k)).monospacedDigit()
                        Stepper(k,value:Binding(get:{m.number(k)},set:{m.set(k,String($0))}),in:range).labelsHidden()
                    }else{Text(m.store.compiled[k] ?? "").foregroundStyle(.secondary)}}.textSelection(.enabled).padding(.vertical,3)
                    Divider()
                }
            }
        }
    }
    var body:some View{
        VStack(alignment:.leading,spacing:15){
            Label("扩展中心",systemImage:"puzzlepiece.extension").font(.title2.weight(.semibold))
            Picker("功能",selection:$page){ForEach(tabs.indices,id:\.self){i in Text(tabs[i]).tag(i)}}.pickerStyle(.segmented).labelsHidden().controlSize(.large)
            ScrollView{
                Group{switch page{case 0:prediction;case 1:management;case 2:weights;case 3:keyboard;case 4:style;case 5:lua;default:advanced}}
                    .padding(.trailing,10).frame(maxWidth:.infinity,alignment:.leading)
            }.id(page)
        }
    }
}
