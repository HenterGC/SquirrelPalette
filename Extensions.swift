import Foundation
import CryptoKit

let modules4=[(2,"autocap_filter","英文自动大写"),(4,"pin_cand_filter","指定候选置顶"),(5,"long_word_filter","长词优先"),(6,"reduce_english_filter","英文后移")]
let exMark="# SquirrelPalette extensions 4 "
let dbHash="2a5a2b7c77f8f3d7c0836dfc8fd8b791ac2574d8bd93a3a2baaae1ee4861f5be"
func dbOK(_ url:URL)->Bool {
    guard let d=try? Data(contentsOf:url,options:.mappedIfSafe),d.count==7529528 else{return false}
    return SHA256.hash(data:d).map{String(format:"%02x",$0)}.joined()==dbHash
}
let marks=[("逗号",",","，"),("句号",".","。"),("问号","?","？"),("叹号","!","！"),("冒号",":","："),("分号",";","；"),("左括号","(","（"),("右括号",")","）")]
let shortcuts=[("简繁切换","traditionalization"),("中英文标点","ascii_punct"),("全角与半角","full_shape"),("表情符号","emoji")]
func extKey(_ s:String)->Bool{s.hasPrefix("xI/") || s.hasPrefix("xD/") || s.hasPrefix("xS/")}
func needsFilter(_ f:Fields)->Bool {f["xI/predict"]=="1" || ["hide","lower"].contains{!(f["xI/"+$0] ?? "").isEmpty}}
func quoted(_ s:String)throws->String {
    String(decoding:try JSONEncoder().encode(s),as:UTF8.self)
}
func quotedList(_ list:[String])throws->String {String(decoding:try JSONEncoder().encode(list),as:UTF8.self)}
func extensionBlock(_ all:Fields)throws->String {
    let f=all.filter{extKey($0.key)}
    if f.isEmpty {return ""}
    let encoder=JSONEncoder();encoder.outputFormatting=[.sortedKeys]
    var lines=[exMark+(try encoder.encode(f)).base64EncodedString()]
    func put(_ key:String,_ value:String){lines.append("  '"+key+"': "+value)}
    if f["xI/predict"]=="1"{
        put("engine/processors/@before 0","predictor")
        put("engine/translators/@before 0","predict_translator")
        put("switches/+","[{name: prediction, reset: 1, states: [关闭预测, 开启预测]}]")
        let n=max(1,min(9,Int(f["xI/count"] ?? "") ?? 5))
        put("predictor/max_candidates",String(n))
        put("palette4/limit",String(n))
        put("predictor/max_iterations",String(max(1,min(5,Int(f["xI/depth"] ?? "") ?? 1))))
    }
    for (i,name,_) in modules4 where f["xI/off/"+name]=="1" {
        put("engine/filters/@"+String(i),"lua_filter@*palette_pass")
    }
    if needsFilter(f) {
        put("engine/filters/@before 0","lua_filter@*palette_tools")
        for k in ["hide","lower"] {
            if let s=f["xI/"+k] {put("palette4/"+k,try quoted(s.split(whereSeparator:{$0.isWhitespace}).joined(separator:" ")))}
        }
    }
    if let words=f["xI/english"] {
        let list=words.lowercased().split(whereSeparator:{$0.isWhitespace}).map(String.init)
        guard list.allSatisfy({$0.range(of:"^[a-z]+$",options:.regularExpression) != nil}) else {throw Issue("英文后移名单只接受英文字母，以空格或换行分隔。")}
        if !list.isEmpty {put("reduce_english_filter/words/+",try quotedList(list))}
    }
    if let s=f["xI/pin"],!s.isEmpty {
        let rows=try s.split(separator:"\n").map{line -> String in
            let p=line.split(whereSeparator:{$0.isWhitespace})
            guard p.count>=2,p[0].range(of:"^[a-z]+$",options:.regularExpression) != nil else{throw Issue("置顶格式示例：ta 她 他 它。每行一组。")}
            return try quoted(String(p[0])+"\t"+p.dropFirst().joined(separator:" "))
        }
        if !rows.isEmpty{put("pin_cand_filter/+", "["+rows.joined(separator:",")+"]")}
    }
    for (i,item) in marks.enumerated() {
        if let v=f["xI/mark"+String(i)] {put("punctuator/half_shape/"+item.1,"{commit: "+(try quoted(v=="en" ? item.1:item.2))+"}")}
    }
    var keys=[String](),used=Set<String>()
    for (_,k) in shortcuts {
        if let key=f["xD/"+k] {
            guard key.range(of:"^Control\\+[a-z]$",options:.regularExpression) != nil,used.insert(key).inserted else{throw Issue("扩展快捷键不能重复。")}
            keys.append("{when: always, accept: "+key+", toggle: "+k+"}")
        }
    }
    if f["xD/select"]=="1" {
        for (key,num) in [("semicolon","2"),("apostrophe","3")] {
            keys.append("{when: has_menu, accept: "+key+", send: "+num+"}")
        }
    }
    if !keys.isEmpty{put("key_binder/bindings/+","["+keys.joined(separator:",")+"]")}
    if let style=f["xS/labels"] {
        let patterns=["circle":"[label] [candidate] [comment]","none":"[candidate] [comment]","dot":"[label]. [candidate] [comment]"]
        if let val=patterns[style]{put("style/candidate_format",try quoted(val))}
    }
    if f["xD/circle"]=="1"{put("menu/alternative_select_labels","[①, ②, ③, ④, ⑤, ⑥, ⑦, ⑧, ⑨, ⑩]")}
    return lines.joined(separator:"\n")+"\n"
}
func separateExtension(_ raw:String)throws->(String,Fields){
    guard let range=raw.range(of:exMark) else{return(raw,[:])}
    let section=String(raw[range.lowerBound...])
    guard let token=section.dropFirst(exMark.count).split(separator:"\n").first,
          let data=Data(base64Encoded:String(token)),
          let f=try? JSONDecoder().decode(Fields.self,from:data),
          try extensionBlock(f)==section else {throw Issue("扩展配置有外部修改，已停止保存。")}
    return (String(raw[..<range.lowerBound]),f)
}
func installAssets(_ f:Fields,dir:URL)throws {
    if f["xI/predict"]=="1" {
        let db=dir.appendingPathComponent("predict.db")
        if !fm.fileExists(atPath:db.path),let src=Bundle.main.url(forResource:"predict",withExtension:"db"),dbOK(src){
            try fm.copyItem(at:src,to:db)
        }
        guard dbOK(db) else {throw Issue("缺少官方预测库或已有不同版本，未覆盖。")}
    }
    if modules4.contains(where:{f["xI/off/"+$0.1]=="1"}) {
        let yaml=try String(contentsOf:dir.appendingPathComponent("rime_ice.schema.yaml"),encoding:.utf8)
        let filters=yaml.components(separatedBy:"\n  filters:\n").dropFirst().first?.components(separatedBy:"\n").filter{$0.hasPrefix("    - ")} ?? []
        for (i,name,_) in modules4 where f["xI/off/"+name]=="1" {
            guard filters.indices.contains(i),filters[i].hasPrefix("    - lua_filter@*"+name) else{throw Issue("过滤器顺序已改变，停止修改。")}
        }
        let dest=dir.appendingPathComponent("lua/palette_pass.lua")
        guard let src=Bundle.main.url(forResource:"palette_pass",withExtension:"lua") else{throw Issue("未找到模块脚本。")}
        if !fm.fileExists(atPath:dest.path){try fm.copyItem(at:src,to:dest)}
        guard fm.contentsEqual(atPath:dest.path,andPath:src.path) else{throw Issue("模块脚本冲突，未覆盖。")}
    }
    if needsFilter(f) {
        let dest=dir.appendingPathComponent("lua/palette_tools.lua")
        guard let src=Bundle.main.url(forResource:"palette_tools",withExtension:"lua") else {throw Issue("扩展脚本缺失。")}
        if !fm.fileExists(atPath:dest.path){try fm.copyItem(at:src,to:dest)}
        guard fm.contentsEqual(atPath:dest.path,andPath:src.path) else{throw Issue("已存在不同的同名脚本，未覆盖。")}
    }
}
