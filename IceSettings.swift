import Foundation

let iceDictionary = "rime_ice.dict.yaml"
let doubleLayouts = [("double_pinyin","自然码"),("double_pinyin_flypy","小鹤"),("double_pinyin_mspy","微软"),("double_pinyin_abc","智能 ABC"),("double_pinyin_jiajia","拼音加加"),("double_pinyin_sogou","搜狗"),("double_pinyin_ziguang","紫光")]
let knownTables = ["8105":"常用字表","41448":"生僻字大字表","base":"基础词库","ext":"扩展词库","tencent":"腾讯词向量","others":"其他词条"]
let grammarControls = [("collocation_min_length","最短搭配长度",1...6),("collocation_max_length","最长搭配长度",2...12),("collocation_penalty","常见搭配",-150...0),("non_collocation_penalty","未匹配搭配",-150...0),("weak_collocation_penalty","弱搭配",-200...0),("rear_penalty","句尾",-150...0)]
let correctionGroups:[(String,String,[String])] = [
    ("ia","qai → qia",["derive/([qjx])ia$/$1ai/"]),
    ("an","dna → dan",["derive/([wrtypsdfghklzcbnm])an$/$1na/"]),
    ("en","rne → ren",["derive/([wrpsdfghklzcbnm])en$/$1ne/"]),
    ("in","qni → qin",["derive/([qypjlxbnm])in$/$1ni/"]),
    ("un","qnu → qun",["derive/([qrtysdghjklzxc])un$/$1nu/"]),
    ("ian","xain → xian",["derive/([qtpdjlxbnm])ian$/$1ain/"]),
    ("legacy","uen、uei、iou 兼容",["derive/un$/uen/","derive/ui$/uei/","derive/iu$/iou/"])]
let toolsList = [("calculator","计算器","cC12+34","46"),("radical_lookup","拆字查字","uUmumu","林"),("number","金额大写","R128","壹佰贰拾捌"),("unicode","Unicode 字符","U4e2d","中"),("gregorian_to_lunar","公历转农历","N20260101","对应农历日期"),("punct","符号输入","vhelp","符号分类")]
let blankRule="erase/^$/"
let algebraPath="speller/algebra/@"
let initialRules=["erase/^hm$/","erase/^m$/","erase/^n$/","erase/^ng$/","abbrev/^([a-z]).+$/$1/","abbrev/^([zcs]h).+$/$1/","derive/^([nl])ve$/$1ue/","derive/^([jqxy])u/$1v/","derive/^([nl])ue$/$1ve/","derive/^([jqxy])v/$1u/"]
let grammarMarker="palette_saved_grammar"

func namesIn(_ dir:URL,_ suffix:String)->[String] {
    ((try? fm.contentsOfDirectory(atPath:dir.path)) ?? []).filter{$0.hasSuffix(suffix)}.map{String($0.dropLast(suffix.count))}.filter{$0.range(of:"^[A-Za-z0-9_][A-Za-z0-9_.-]*$",options:.regularExpression) != nil}.sorted()
}
func iceFileSize(_ url:URL)->String {
    guard let size=(try? url.resourceValues(forKeys:[.fileSizeKey]))?.fileSize else{return "文件缺失"}
    return ByteCountFormatter.string(fromByteCount:Int64(size),countStyle:.file)
}
func ruleList(_ text:String)->[String] {
    guard let block=text.components(separatedBy:"\n  algebra:\n").dropFirst().first else{return []}
    return block.components(separatedBy:"\n").prefix(while:{$0.hasPrefix("    - ")}).map{
        let s=String($0.dropFirst(6))
        return (try? JSONDecoder().decode(String.self,from:Data(s.utf8))) ?? s
    }
}
func rawTable(_ text:String,_ name:String)->Bool? {
    for line in text.components(separatedBy:"\n") {
        let row=String(line.prefix(while:{$0 != "#"})).trimmingCharacters(in:.whitespaces)
        if row=="- cn_dicts/"+name{return true}
        if line.hasPrefix("  # - cn_dicts/"+name),line.dropFirst(4).prefix(while:{$0 != "#"}).trimmingCharacters(in:.whitespaces)=="- cn_dicts/"+name {return false}
    }
    return nil
}
func inspectIce(_ dir:URL,_ files:Fields,_ schema:String,_ current:inout Fields) {
    let defaultText=(try? String(contentsOf:dir.appendingPathComponent("build/default.yaml"),encoding:.utf8)) ?? ""
    for (id,_) in doubleLayouts {current["layout/"+id]=String(defaultText.components(separatedBy:"\n").contains("  - schema: "+id))}
    let settings=files[ice] ?? ""
    let raw=scalars(settings)
    let saved=raw["patch/"+grammarMarker+"/language"] != nil
    current["profile/enabled"]=String(current["grammar/language"]?.isEmpty==false)
    current["profile/editable"]=String(settings.contains(saved ? "\n  "+grammarMarker+":\n":"\n  grammar:\n"))
    let block=saved ? grammarMarker:"grammar"
    for k in ["language"]+grammarControls.map({$0.0}) {
        current["profile/"+k]=raw["patch/"+block+"/"+k] ?? current["grammar/"+k]
    }
    current["profile/version"]=scalars(schema)["schema/version"]
    let rows=ruleList(schema)
    for (i,s) in rows.enumerated(){current[algebraPath+String(i)]=s}
    for (id,_,rules) in correctionGroups where rules.allSatisfy({rows.contains($0)}) {current["extra/"+id]="true"}
    let dict=files[iceDictionary] ?? ""
    for name in namesIn(dir.appendingPathComponent("cn_dicts"),".dict.yaml") {
        current["table/"+name]=String(rawTable(dict,name) ?? false)
    }
}
func editLayouts(_ input:String,_ changes:Fields,dir:URL)throws->String {
    var rows=input.components(separatedBy:"\n")
    guard let start=rows.firstIndex(of:"  schema_list:"), rows.contains("    - schema: rime_ice") else {throw Issue("方案列表采用了自定义格式，已保留原文件。")}
    for (id,_) in doubleLayouts {
        guard let flag=changes["layout/"+id] else {continue}
        let item="    - schema: "+id
        if flag=="true" {
            guard fm.fileExists(atPath:dir.appendingPathComponent(id+".schema.yaml").path) else {throw Issue("缺少双拼方案文件，请刷新。")}
            if !rows.contains(item) {
                let length=rows.dropFirst(start+1).prefix(while:{$0.hasPrefix("    - schema: ")}).count
                guard length>0 else {throw Issue("无法安全添加双拼方案。")}
                rows.insert(item,at:start+length+1)
            }
        } else if let n=rows.firstIndex(of:item){rows.remove(at:n)}
        else {throw Issue("方案列表已自定义，未能安全移除。")}
    }
    return rows.joined(separator:"\n")
}
func editTables(_ input:String,_ changes:Fields,dir:URL)throws->String {
    var rows=input.components(separatedBy:"\n")
    guard let a=rows.firstIndex(of:"import_tables:"),let b=rows.firstIndex(of:"..."),a<b else{throw Issue("词库索引格式不兼容。")}
    for key in changes.keys.sorted() {
        let name=String(key.dropFirst(6)), on=changes[key]=="true"
        guard !["8105","base"].contains(name),namesIn(dir.appendingPathComponent("cn_dicts"),".dict.yaml").contains(name) else{throw Issue("词库文件已改变，请刷新。")}
        let entry="- cn_dicts/"+name
        if let i=rows.indices.first(where:{$0>a && $0<b && rawTable(rows[$0],name) != nil}) {
            if on && rows[i].hasPrefix("  # "){rows[i]="  "+rows[i].dropFirst(4)}
            else if !on && rows[i].hasPrefix("  - "){rows[i]="  # "+rows[i].dropFirst(2)}
            else {throw Issue("词库索引有额外编辑，未写入。")}
        } else if on { rows.insert("  "+entry,at:b) }
        else {throw Issue("没有找到对应的词库行。")}
    }
    return rows.joined(separator:"\n")
}
func editProfile(_ raw:String,_ values:Fields,_ current:Fields,dir:URL)throws->String {
    let next=current.merging(values){_,new in new}
    guard next["profile/editable"]=="true",let lang=next["profile/language"],
          let minL=Int(next["profile/collocation_min_length"] ?? ""), let maxL=Int(next["profile/collocation_max_length"] ?? ""),minL<=maxL else{throw Issue("请核对模型配置，最短搭配长度不能超过最长长度。")}
    let on=next["profile/enabled"]=="true"
    if on && !namesIn(dir,".gram").contains(lang){throw Issue("找不到本地模型文件。")}
    var rows=raw.components(separatedBy:"\n")
    guard let n=rows.firstIndex(where:{$0=="  grammar:" || $0=="  "+grammarMarker+":"}) else{throw Issue("找不到可管理的模型配置。")}
    rows[n]="  "+(on ? "grammar":grammarMarker)+":"
    for (path,value) in values where path != "profile/enabled" {
        let k=String(path.dropFirst(8))
        let range=rows.indices.dropFirst(n+1).prefix(while:{rows[$0].hasPrefix("    ")})
        guard let i=range.first(where:{rows[$0].hasPrefix("    "+k+": ")}) else {throw Issue("模型参数不存在，已取消修改。")}
        let comment=rows[i].firstIndex(of:"#").map{"  "+rows[i][$0...]} ?? ""
        rows[i]="    "+k+": "+value+comment
    }
    return rows.joined(separator:"\n")
}
