import Foundation
let ice = "rime_ice.custom.yaml", phrases = "custom_phrase.txt", phraseKey = "#phrases"
struct Pair {
    let left:String, right:String, example:String, rules:[String]
    var name:String {left+" / "+right}
    var key:String {"fuzzy/"+left+"_"+right}
    init(_ a:String,_ b:String,_ word:String,_ kind:String = "end"){
        left = a;right = b;example = word
        switch kind {
        case "h":rules=["derive/^"+b+"/"+a+"/","derive/^"+a+"([^h])/"+b+"$1/"]
        case "first":rules=["derive/^"+a+"/"+b+"/","derive/^"+b+"/"+a+"/"]
        case "exact":rules=["derive/^"+a+"$/"+b+"/","derive/^"+b+"$/"+a+"/"]
        case "an":rules=["derive/^([^iu]*)an$/$1ang/","derive/^([^iu]*)ang$/$1an/"]
        default:rules=["derive/"+a+"$/"+b+"/","derive/"+b+"$/"+a+"/"]
        }
    }
}
let soundGroups:[(String,[Pair])] = [
    ("平翘舌",[Pair("z","zh","zong → 中","h"),Pair("c","ch","ci → 吃","h"),Pair("s","sh","si → 是","h")]),
    ("其他声母",[Pair("n","l","nan → 蓝","first"),Pair("f","h","fa → 哈","first"),Pair("l","r","le → 热","first"),Pair("g","k","gai → 开","first")]),
    ("前后鼻音",[Pair("an","ang","san → 桑","an"),Pair("en","eng","fen → 风"),Pair("in","ing","jin → 京"),Pair("ian","iang","xian → 香"),Pair("uan","uang","huan → 黄")]),
    ("其他韵母",[Pair("ai","an","bai → 班"),Pair("ong","un","gong → 滚"),Pair("iong","un","xiong → 训"),Pair("ong","eng","dong → 灯")]),
    ("完整音节",[Pair("fei","hui","fei → 回","exact"),Pair("hu","fu","hu → 福","exact"),Pair("wang","huang","wang → 黄","exact")])]
let sounds = soundGroups.flatMap{$0.1}
let presets = ["ascii_mode","ascii_punct","traditionalization","emoji","full_shape","search_single_char"]
let triggers = [("日期","date_translator/date"),("时间","date_translator/time"),("星期","date_translator/week"),("中文日期","date_translator/datezh"),("英文日期","date_translator/dateen"),("日期和时间","date_translator/datetime"),("时间戳","date_translator/timestamp"),("农历","lunar"),("UUID","uuid")]
let iceRoots:Set<String> = ["grammar","calculator","recognizer","extra","profile","key_binder","fuzzy","long_word_filter","reduce_english_filter","date_translator","translator","melt_eng","cn_en","custom_phrase","traditionalize","switches","lunar","uuid","speller"]
func fileFor(_ key:String)->String {
    if key.hasPrefix("xI/"){return ice}
    if key.hasPrefix("xD/"){return inputFile}
    if key.hasPrefix("layout/"){return inputFile}
    if key.hasPrefix("table/"){return iceDictionary}
    if key.hasPrefix("#net/") {return wordFile}
    if key == wordKey {return wordFile}
    if key == phraseKey {return phrases}
    if key.hasPrefix("key_binder/") || key == pageKey || key.hasPrefix("ascii_composer/") || key.hasPrefix("switcher/") {return inputFile}
    if iceRoots.contains(String(key.prefix(while:{$0 != "/"}))) {return ice}
    return appearanceFile
}
func fuzzySection(_ edits:Fields)->String {
    let active = sounds.filter{edits[$0.key]=="true"}
    let extra = correctionGroups.filter{edits["extra/"+$0.0]=="true"}.flatMap{$0.2}
    if active.isEmpty && extra.isEmpty{return ""}
    return "  speller/algebra/+:\n"+(active.flatMap{$0.rules}+extra).map{"    - '"+$0+"'\n"}.joined()
}
func iceScalars(_ text:String)throws->Fields {
    var f = scalars(text).filter{fileFor($0.key)==ice}
    if let block = text.components(separatedBy:"\nkey_binder:\n  bindings:\n").dropFirst().first {
        let rows=block.components(separatedBy:"\n")
        for (i,op) in [(4,"Page_Up"),(5,"Page_Down")] where rows.indices.contains(i) {
            let line=rows[i]
            if line.contains("send: "+op+", when: has_menu"),line.contains("accept: ") {
                f["key_binder/bindings/@\(i)/accept"]=line.components(separatedBy:"accept: ")[1].components(separatedBy:",")[0].replacingOccurrences(of:"\"",with:"")
            }
        }
    }
    let rows = text.components(separatedBy:"\nswitches:\n").last?.components(separatedBy:"\n") ?? []
    var idx = -1
    for row in rows {
        if !row.hasPrefix(" ") {break}
        if row.hasPrefix("  - ") {idx += 1}
        if row.contains("name: ") {f["switches/@\(idx)/name"] = row.components(separatedBy:"name: ").last}
        if row.contains("reset: ") {f["switches/@\(idx)/reset"] = row.components(separatedBy:"reset: ").last}
    }
    for pair in sounds where pair.rules.allSatisfy({text.contains("\""+$0+"\"")}) {f[pair.key]="true"}
    return f
}
func validate(_ values:Fields,_ compiled:Fields)throws {
    for key in [upKey,downKey] where values[key] != nil && compiled[key] == nil {throw Issue("翻页键的位置已改变，请刷新后重试。")}
    let codes = triggers.map{values[$0.1] ?? compiled[$0.1] ?? ""}
    if triggers.contains(where:{values[$0.1] != nil}) && (Set(codes).count != codes.count || codes.contains(where:{$0.range(of:"^[a-z]{1,20}$",options:.regularExpression)==nil || ["no","on","off","yes","null","true","false"].contains($0)})) {throw Issue("快捷输入请使用不重复的 1–20 个小写字母，避开 on、off 等保留字。")}
    for (i,key) in presets.enumerated() where values["switches/@\(i)/reset"] != nil {
        guard compiled["switches/@\(i)/name"] == key else {throw Issue("雾凇选项顺序已改变，请刷新后再试。")}
    }
}

let upKey="key_binder/bindings/@4/accept",downKey="key_binder/bindings/@5/accept"
let paging=[("减号 / 等号","minus","equal"),("逗号 / 句号","comma","period"),("上翻 / 下翻键","Page_Up","Page_Down")]
