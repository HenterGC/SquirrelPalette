import Foundation
import CryptoKit

let wordFile="palette_words.dict.yaml", wordKey="#paletteWords"
let extraFiles=[phrases,iceDictionary,wordFile]
let wordHeader="# SquirrelPalette 5\n---\nname: palette_words\nversion: \"1.0\"\nsort: by_weight\n...\n"
let packs=[
    ("计算机","cpu","哈希冲突 二分查找 前缀和 单调栈 拓扑排序 线段树 并查集 状态压缩 时间复杂度 空间复杂度 邻接表 滑动窗口 动态规划 双指针 快速幂 深度优先搜索"),
    ("人工智能","brain","反向传播 梯度下降 卷积神经网络 过拟合 欠拟合 交叉熵损失 注意力机制 随机森林 学习率 特征提取 自监督学习 语义分割 向量数据库 大语言模型 训练集 验证集"),
    ("高等数学","function","分部积分法 洛必达法则 等价无穷小 隐函数求导 莱布尼茨公式 泰勒展开 拉格朗日中值定理 变上限积分 定积分 微分方程 偏导数 间断点 收敛半径 极限存在"),
    ("医学影像","waveform.path.ecg","磁共振成像 病灶分割 影像组学 超声成像 图像配准 多模态融合 肺结节 组织切片 断层扫描 放射科 体素 影像重建"),
    ("网络用语","bubble.left.and.bubble.right","松弛感 情绪价值 显眼包 电子榨菜 氛围感 破防了 班味 已读乱回 搭子 接地气 赛博朋克 脑洞大开"),
    ("游戏","gamecontroller","开放世界 冷却时间 技能连招 物理伤害 暴击率 暴击伤害 攻击速度 匹配机制 排位赛 天赋树 关卡设计 资源采集")
]
struct Entry:Equatable {
    let word:String, code:String, weight:Int
    var id:String {word+"\t"+code}
    var line:String {id+"\t"+String(weight)}
}
func parseWords(_ text:String)throws->[Entry] {
    guard text.utf8.count<=4_000_000 else{throw Issue("请分批导入，每批最多 4 MB。")}
    var words=[Entry]()
    for (i,line) in text.replacingOccurrences(of:"\u{feff}",with:"").components(separatedBy:.newlines).enumerated(){
        let row=line.trimmingCharacters(in:.whitespaces)
        if row.isEmpty || row.hasPrefix("#"){continue}
        let a=row.components(separatedBy:CharacterSet(charactersIn:",\t")).map{$0.trimmingCharacters(in:.whitespaces)}
        if words.isEmpty && ["词条","词语","word"].contains(a[0]) && a.count>1 && ["拼音","pinyin"].contains(a[1]) {continue}
        let code=a.count>1 ? a[1].lowercased() : ""
        guard a.count<=3,a[0].count<=64,a[0].range(of:"^[\\p{Han}]+$",options:.regularExpression) != nil,
              code.isEmpty || (code.range(of:"^[a-z]+( [a-z]+)*$",options:.regularExpression) != nil && code.split(separator:" ").count==a[0].count),
              let n=Int(a.count==3 ? a[2]:"100"), (1...999999).contains(n)
        else {throw Issue("第 \(i+1) 行格式有误。使用纯汉字，或「词条,分音节拼音,权重」，例如 机器学习,ji qi xue xi,100。")}
        words.append(Entry(word:a[0],code:code,weight:n))
    }
    return words
}
func encodedWords(_ words:[Entry])->String {wordHeader+words.map{$0.line+"\n"}.joined()}
func readWords(_ raw:String)throws->[Entry] {
    if raw.isEmpty{return []}
    guard raw.hasPrefix(wordHeader) else{throw Issue("发现同名外部词库，已停止编辑。")}
    let items=try parseWords(String(raw.dropFirst(wordHeader.count)))
    guard encodedWords(items)==raw else{throw Issue("词库有自定义内容，已保留原样。")}
    return items
}
func mergedWords(_ old:[Entry],_ new:[Entry])->[Entry]{
    var result=[Entry](),index=[String:Int]()
    for item in old+new {
        if let i=index[item.id] {if item.weight>result[i].weight{result[i]=item}}
        else {index[item.id]=result.count;result.append(item)}
    }
    return result
}
func updateIndex(_ raw:String,_ content:String)throws->String{
    var rows=raw.components(separatedBy:"\n")
    let ref="  - palette_words  # Palette "
    guard let a=rows.firstIndex(of:"import_tables:"),let b=rows.firstIndex(of:"..."),a<b,
          rows.indices.allSatisfy({ !rows[$0].contains("palette_words") || ($0>a && $0<b && rows[$0].hasPrefix(ref)) }) else {throw Issue("雾凇词库索引有自定义内容，未改动。")}
    let items=try readWords(content)
    rows.removeAll{$0.hasPrefix(ref)}
    if !items.isEmpty {
        let digest=SHA256.hash(data:Data(content.utf8)).prefix(8).map{String(format:"%02x",$0)}.joined()
        rows.insert(ref+digest,at:rows.firstIndex(of:"...")!)
    }
    return rows.joined(separator:"\n")
}

let quiz=[("南","nan","lan","n_l"),("蓝","lan","nan","n_l"),("中","zhong","zong","z_zh"),("早","zao","zhao","z_zh"),("吃","chi","ci","c_ch"),("草","cao","chao","c_ch"),("山","shan","san","s_sh"),("四","si","shi","s_sh"),("新","xin","xing","in_ing"),("星","xing","xin","in_ing"),("风","feng","fen","en_eng"),("门","men","meng","en_eng"),("房","fang","fan","an_ang"),("三","san","sang","an_ang"),("湖","hu","fu","f_h"),("福","fu","hu","f_h"),("单","dan","dna","an"),("人","ren","rne","en"),("亲","qin","qni","in"),("先","xian","xain","ian")]
func quizResult(_ answers:[String])->(Int,Fields){
    var correct=0, rules=Fields()
    for (q,s) in zip(quiz,answers) {
        let v=s.lowercased().trimmingCharacters(in:.whitespacesAndNewlines)
        if v==q.1 {correct+=1}
        if v==q.2 {rules[(q.3.contains("_") ? "fuzzy/":"extra/")+q.3]="true"}
    }
    return (correct,rules)
}

func fieldsIn(_ files:Fields)->Fields {
    var all=Fields()
    for file in [appearanceFile,inputFile,ice] {
        guard let (body,ext)=try? separateExtension(files[file] ?? "") else{continue}
        all.merge(ext){_,v in v}
        if let (_,part)=try? managed(body){all.merge(part){_,v in v}}
    }
    return all
}
func differences(_ old:Fields,_ new:Fields)->[String] {
    let a=fieldsIn(old),b=fieldsIn(new)
    let titles=[pageKey:"每页候选数",schemeKey:"浅色主题","style/color_scheme_dark":"深色主题","xI/predict":"下一词预测","xI/count":"预测候选数","style/font_point":"字体大小","xI/pin":"置顶词","xI/hide":"隐藏词","xI/lower":"降序词"]
    var lines=[String]()
    for key in Set(a.keys).union(b.keys).sorted() where a[key] != b[key] {
        var title=titles[key] ?? sounds.first{$0.key==key}.map{"模糊音 "+$0.name} ?? key
        if let fix=correctionGroups.first(where:{"extra/"+$0.0==key}) {title="纠错 "+fix.1}
        if key.hasPrefix("app_options/") {
            let parts=key.split(separator:"/")
            let labels=["ascii_mode":"英文模式","ascii_punct":"英文标点","full_shape":"全角","emoji":"表情","traditionalization":"繁体","prediction":"预测"]
            if parts.count==3 {title=String(parts[1])+" · "+(labels[String(parts[2])] ?? String(parts[2]))}
        }
        func show(_ v:String?)->String{
            guard let v else{return "默认"}
            if key=="xI/predict" || v=="true" || v=="false" {return ["true","1"].contains(v) ? "开":"关"}
            return String(v.prefix(46))
        }
        lines.append(title+"   "+show(a[key])+" → "+show(b[key]))
    }
    for file in configFiles where old[file] != new[file] {
        if file==wordFile || file==phrases {
            func count(_ s:String?)->Int{(s ?? "").split(separator:"\n").filter{!$0.hasPrefix("#") && $0.contains("\t")}.count}
            lines.append((file==wordFile ? "扩展词库":"常用短语")+"   \(count(old[file])) → \(count(new[file])) 条")
        } else {lines.append("改动文件   "+file)}
    }
    return lines
}
extension Store {
    var history:[URL] {((try? fm.contentsOfDirectory(at:backups,includingPropertiesForKeys:nil)) ?? []).filter{$0.pathExtension=="json"}.sorted{$0.lastPathComponent>$1.lastPathComponent}}
    func previous(_ url:URL)throws->Fields{
        var state=original
        for item in history {
            let snap=try JSONDecoder().decode(Snapshot.self,from:Data(contentsOf:item))
            for k in configFiles {
                if extraFiles.contains(k) && snap.before[k]==nil && snap.after[k]==nil {continue}
                guard state[k]==snap.after[k] else{throw Issue("历史和当前文件不连续（"+k+"），无法安全回退。请检查外部修改。")}
                state[k]=snap.before[k]
            }
            if item==url{return state}
        }
        throw Issue("备份已移动，请刷新。")
    }
}

struct Finding {
    let label:String, detail:String, ok:Bool
}
let squirrelPath=[fm.homeDirectoryForCurrentUser.path+"/Library","/Library"].map{$0+"/Input Methods/Squirrel.app/Contents/MacOS/Squirrel"}
func diagnose(_ store:Store)->[Finding] {
    let dir=store.dir
    func exists(_ path:String)->Bool{fm.fileExists(atPath:dir.appendingPathComponent(path).path)}
    func content(_ path:String)->String{(try? String(contentsOf:dir.appendingPathComponent(path),encoding:.utf8)) ?? ""}
    var rows=[Finding]()
    func check(_ name:String,_ ok:Bool,_ good:String,_ bad:String){rows.append(Finding(label:name,detail:ok ? good:bad,ok:ok))}
    check("鼠须管",squirrelPath.contains(where:fm.isExecutableFile),"找到应用程序","请先安装鼠须管")
    check("雾凇拼音",exists("rime_ice.schema.yaml") && exists(iceDictionary),"找到方案和词库索引","请按引导安装雾凇拼音")
    check("部署结果",["squirrel.yaml","default.yaml","rime_ice.schema.yaml","rime_ice.table.bin"].allSatisfy{exists("build/"+$0)},"找到编译文件","在输入法菜单选择「重新部署」")
    let schema=content("build/rime_ice.schema.yaml")
    let live=scalars(schema)
    if let name=live["grammar/language"],!name.isEmpty {
        check("语法模型",namesIn(dir,".gram").contains(name),name+" · 文件存在，加载状态请在雾凇拼音中检测","缺少 "+name+".gram，请补回模型或停用")
    }
    let prediction=schema.contains("    - predictor\n")
    if prediction || store.edits["xI/predict"]=="1" {
        check("预测库",dbOK(dir.appendingPathComponent("predict.db")),"官方文件校验通过","预测库缺失或版本不同。仅可补齐缺失文件")
        check("预测组件",prediction && schema.contains("    - predict_translator\n"),"已编入方案","请检查扩展中心并重新部署")
    }
    let lua=Set(schema.components(separatedBy:"\n").compactMap{line -> String? in
        guard line.contains("lua_"),let r=line.range(of:"@*") else{return nil}
        return String(line[r.upperBound...].prefix{$0.isLetter || $0.isNumber || $0=="_"})
    })
    let missing=lua.filter{!exists("lua/"+$0+".lua") && !exists("lua/"+$0+"/init.lua")}
    check("Lua 模块",missing.isEmpty && !lua.isEmpty,"已找到 \(lua.count) 个模块文件","请检查方案文件 "+missing.sorted().joined(separator:"、"))
    let refs=content(iceDictionary).components(separatedBy:"\n").compactMap{line -> String? in
        let row=line.prefix{$0 != "#"}.split(whereSeparator:{$0.isWhitespace})
        guard row.count==2,row[0]=="-" else{return nil}
        return String(row[1])+".dict.yaml"
    }
    let lost=refs.filter{!exists($0)}
    check("词库引用",lost.isEmpty && !refs.isEmpty,"已找到 \(refs.count) 份词库","检查雾凇词库索引 "+lost.joined(separator:"、"))
    let (found,clashes)=keyConflicts(schema)
    if found>0 {check("快捷键",clashes.isEmpty,"已检查 \(found) 组同条件按键","同一条件下重复绑定 "+clashes.joined(separator:"、"))}
    let codes=triggers.compactMap{live[$0.1]}.filter{!$0.isEmpty}
    let repeated=Dictionary(grouping:codes,by:{$0}).filter{$0.value.count>1}.keys.sorted()
    check("快捷输入",repeated.isEmpty && !codes.isEmpty,"\(codes.count) 个缩写未见重复","请检查日期等缩写 "+repeated.joined(separator:"、"))
    if let raw=store.original[wordFile] {
        if let words=try? readWords(raw){
            let n=words.count-mergedWords(words,[]).count
            check("扩展词库",n==0,"\(words.count) 条，无重复","有 \(n) 条重复，可在词库中心清理")
        }else{check("扩展词库",false,"","格式不兼容，已停止自动编辑")}
    }
    return rows
}

func keyConflicts(_ schema:String)->(Int,[String]){
    var seen=Set<String>(), clashes=Set<String>()
    for row in schema.components(separatedBy:"\n") where row.contains("accept:") && row.contains("when:") {
        func value(_ field:String)->String?{
            guard let range=row.range(of:field+": ") else{return nil}
            return row[range.upperBound...].prefix{$0 != "," && $0 != "}"}.trimmingCharacters(in:CharacterSet(charactersIn:" \"'"))
        }
        guard let key=value("accept"),let when=value("when") else{continue}
        if !seen.insert(when+" / "+key).inserted{clashes.insert(key)}
    }
    return (seen.count,clashes.sorted())
}
