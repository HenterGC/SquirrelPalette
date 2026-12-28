import SwiftUI

struct MarketView:View {
    @ObservedObject var m:Model
    @State private var query=""
    @State private var category="全部"
    @State private var versions=bundledCatalog
    @State private var checked=Set<String>()
    @State private var loading=""
    @State private var note="按需从 GitHub 下载。只保留兼容的中文词条，预览后再决定是否安装。"
    @State private var preview:PackPreview?
    @State private var removing:Lexicon?
    var items:[Lexicon] {
        market.filter{p in
            let installed = !(m.draft[p.key] ?? "").isEmpty
            let match=category=="全部" || category==p.category || (category=="已安装" && installed)
            return match && (query.isEmpty || (p.title+p.keywords+p.source+p.id).localizedCaseInsensitiveContains(query))
        }
    }
    func refresh(){
        loading="check"
        Task {
            defer{loading=""}
            var n=0,fail=[String]()
            for wiki in [false,true] {
                do{
                    let rows=try await catalog(wiki)
                    versions.merge(rows){_,new in new}
                    checked.formUnion(rows.keys)
                    n+=rows.count
                }catch{fail.append((wiki ? "肥猫":"清华")+"暂不可用")}
            }
            note="已检查 \(n) 个词包。"+(fail.isEmpty ? "有新版时可在卡片上更新。":fail.joined(separator:"、")+"，仍可使用内置清单。")
        }
    }
    func download(_ item:Lexicon){
        guard let version=versions[item.id] else{return}
        loading=item.id
        Task {
            defer{loading=""}
            do{preview=try await fetchPack(item,version,dir:m.store.dir)}
            catch{m.error=item.title+"下载失败。"+error.localizedDescription+" 请检查网络后重试。"}
        }
    }
    func tile(_ item:Lexicon)->some View{
        let saved=m.store.edits[item.key] ?? ""
        let current=m.draft[item.key] ?? ""
        let changed=saved != current
        let info=packInfo(item,current)
        let version=versions[item.id]
        let available=checked.contains(item.id) && info?.rev != version?.revision
        let size=ByteCountFormatter.string(fromByteCount:Int64(version?.size ?? 0),countStyle:.file)
        return Card{
            VStack(alignment:.leading,spacing:9){
                HStack{
                    Image(systemName:item.wiki ? "globe.asia.australia.fill":"books.vertical.fill").foregroundStyle(teal)
                    Text(item.title).font(.headline)
                    Spacer()
                    Text(item.category).font(.caption).foregroundStyle(.secondary)
                }
                HStack{
                    Link(item.wiki ? "肥猫词库 ↗":"清华 THUOCL ↗",destination:URL(string:"https://github.com/"+item.source)!)
                    Text(info.map{$0.count+" 条"} ?? size).foregroundStyle(.secondary)
                }.font(.callout)
                HStack{
                    if changed {
                        Text(current.isEmpty ? "待卸载":saved.isEmpty ? "待安装":"待更新").foregroundStyle(.orange)
                        Spacer()
                        Button("撤销"){m.draft[item.key]=saved}
                    }else if !current.isEmpty && info==nil {
                        Text("同名文件已存在，已保护").foregroundStyle(.orange)
                    }else if loading==item.id {
                        ProgressView().controlSize(.small);Text("正在下载与校验…")
                    }else if current.isEmpty {
                        Button("下载预览"){download(item)}.buttonStyle(.borderedProminent)
                    }else{
                        if available {Button("预览更新"){download(item)}}
                        else {Label(checked.contains(item.id) ? "已是最新":"已安装",systemImage:"checkmark.circle").foregroundStyle(teal)}
                        Spacer()
                        Button("卸载…"){removing=item}
                    }
                }.frame(height:26).disabled(!loading.isEmpty)
            }.padding(.vertical,8).frame(maxWidth:.infinity,alignment:.leading)
        }
    }
    var body:some View{
        VStack(alignment:.leading,spacing:12){
            HStack{
                TextField("搜索词库或领域",text:$query).textFieldStyle(.roundedBorder).frame(maxWidth:230)
                Picker("",selection:$category){
                    ForEach(["全部","专业","人文","生活","已安装"],id:\.self){Text($0)}
                }.pickerStyle(.segmented).labelsHidden()
                Button(loading=="check" ? "正在检查…":"检查更新"){refresh()}.disabled(!loading.isEmpty)
            }
            Text(note).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
            if items.isEmpty {Text("没有匹配的词库").padding()}
            LazyVGrid(columns:[GridItem(.adaptive(minimum:230),spacing:12)],spacing:12){
                ForEach(items){p in tile(p)}
            }
            Text("安装、更新、卸载均需点击底部「应用」。每个词包独立存放，操作前自动备份。").font(.callout).foregroundStyle(.secondary)
        }
        .sheet(item:$preview){p in
            VStack(alignment:.leading,spacing:18){
                Text(p.item.title).font(.title2.bold())
                Text("可用 \(p.count) 条    跳过 \(p.skipped) 条    包内重复 \(p.duplicates) 条")
                Text(p.sample.joined(separator:"   ")).lineSpacing(7).padding().frame(maxWidth:.infinity,alignment:.leading).background(teal.opacity(0.08),in:RoundedRectangle(cornerRadius:12))
                Text("只收录纯汉字和兼容拼音。跳过字母、标点及不兼容格式。无拼音的词条会参考本机雾凇字表筛选。应用后重新部署，常用词顺序可能变化。").foregroundStyle(.secondary)
                Link("来源及使用说明 · "+p.item.source,destination:URL(string:"https://github.com/"+p.item.source)!)
                HStack{Spacer();Button("取消"){preview=nil}.keyboardShortcut(.cancelAction)
                    Button("加入草稿"){m.draft[p.item.key]=p.raw;preview=nil}.buttonStyle(.borderedProminent)
                }
            }.padding(26).frame(width:490).fixedSize(horizontal:false,vertical:true)
        }
        .alert("卸载所选词库？",isPresented:Binding(get:{removing != nil},set:{if !$0{removing=nil}}),presenting:removing){p in
            Button("取消",role:.cancel){}
            Button("加入卸载草稿",role:.destructive){m.draft[p.key]=""}
        }message:{p in Text("点击应用后移除「"+p.title+"」的词库文件和索引。其他词库不受影响。")}
    }
}
