import Foundation

typealias Fields = [String:String]
struct Issue: LocalizedError {
    let message: String
    init(_ message:String) { self.message = message }
    var errorDescription:String? { message }
}
let appearanceFile = "squirrel.custom.yaml", inputFile = "default.custom.yaml"
let configFiles = [appearanceFile,inputFile,ice,phrases,iceDictionary,wordFile]+networkFiles
let pageKey = "menu/page_size", shiftKey = "ascii_composer/switch_key/Shift_"
let schemeKey = "style/color_scheme", prefix = "preset_color_schemes/"
let header = "# BEGIN SquirrelPalette v1", footer = "# END SquirrelPalette v1"
let customHeader = "patch:\n"
let fm = FileManager.default

// Read only scalar fields from librime's compiled mapping output.
func scalars(_ text:String) -> Fields {
    var result = Fields(), path = [String]()
    for raw in text.split(separator:"\n") {
        let n = raw.prefix(while: {$0 == " "}).count / 2
        guard n <= path.count else { continue }
        path = Array(path.prefix(n))
        let parts = raw.dropFirst(2*n).split(separator:":",maxSplits:1,omittingEmptySubsequences:false)
        guard parts.count == 2, parts[0].first != "-" else { continue }
        path.append(String(parts[0]))
        let value = parts[1].trimmingCharacters(in:.whitespaces)
        if !value.isEmpty { result[path.joined(separator:"/")] = (try? JSONDecoder().decode(String.self, from: Data(value.utf8))) ?? value }
    }
    return result
}
func managed(_ text:String) throws -> (String,Fields) {
    guard text.contains(header) || text.contains(footer) else { return (text,[:]) }
    let split = text.components(separatedBy:header+"\n")
    guard split.count == 2, split[1].hasSuffix(footer+"\n") else { throw Issue("自定义文件的面板区段已被外部编辑，已停止写入。") }
    var entries = Fields()
    let body = String(split[1].dropLast(footer.count+1))
    let sections = body.components(separatedBy:"  speller/algebra/+:\n")
    if sections.count > 1 {
        for pair in sounds where pair.rules.allSatisfy({body.contains("    - '"+$0+"'\n")}) {entries[pair.key]="true"}
        for (id,_,rules) in correctionGroups where rules.allSatisfy({body.contains("    - '"+$0+"'\n")}) {entries["extra/"+id]="true"}
        guard sections.count == 2, body == sections[0]+fuzzySection(entries) else {throw Issue("模糊音规则已在外部修改，停止写入。")}
    }
    for line in sections[0].split(separator:"\n") {
        let p = line.split(separator:":",maxSplits:1).map{$0.trimmingCharacters(in:.whitespaces)}
        if p.count==2, (p[0].hasPrefix(algebraPath) && p[1]==blankRule || p[0].hasPrefix("recognizer/patterns/") && p[1]=="^$"){entries[p[0]]=p[1];continue}
        if p.count==2, let badge=parseBadge(p[0],p[1]) {entries[p[0]]=badge;continue}
        guard p.count == 2, p[0].range(of:"^[a-zA-Z0-9_/@.-]+$",options:.regularExpression) != nil,
              (p[1] == "\"\"" || p[1].range(of:"^[a-zA-Z0-9_.-]+$",options:.regularExpression) != nil), entries[p[0]] == nil else { throw Issue("无法识别面板设置，已停止写入。") }
        entries[p[0]] = p[1] == "\"\"" ? "" : p[1]
    }
    return (split[0],entries)
}
func render(_ raw:String, _ edits:Fields) throws -> String {
    let (base,_) = try managed(raw)
    let body = base.isEmpty ? customHeader : base
    let lines = body.components(separatedBy:"\n").filter{!$0.trimmingCharacters(in:.whitespaces).isEmpty && !$0.trimmingCharacters(in:.whitespaces).hasPrefix("#")}
    guard lines.first == "patch:", lines.dropFirst().allSatisfy({$0.hasPrefix("  ")}), !body.contains("\r"),!body.contains("\t") else { throw Issue("现有 patch 格式不兼容，已保留原文件。") }
    if edits.isEmpty {return body}
    let simple = edits.filter{!$0.key.hasPrefix("fuzzy/") && !$0.key.hasPrefix("extra/")}
    let roots = Set(edits.keys.map{($0.hasPrefix("fuzzy/") || $0.hasPrefix("extra/")) ? "speller":String($0.split(separator:"/")[0])})
    for line in lines.dropFirst() {
        let key = line.trimmingCharacters(in:.whitespaces).prefix(while:{$0 != ":"}).trimmingCharacters(in:CharacterSet(charactersIn:" \"'"))
        if roots.contains(key) || edits.keys.contains(where:{$0 == key || $0.hasPrefix(key+"/") || key.hasPrefix($0+"/")}) || (key.hasPrefix("speller/algebra") && roots.contains("speller")) || key.hasPrefix("__") || key == "<<" { throw Issue("已有手动配置「\(key)」，为避免冲突，未写入。") }
    }
    return body + (body.hasSuffix("\n") ? "" : "\n") + header + "\n" + simple.keys.sorted().map{"  \($0): \(scalarValue(edits[$0]!))\n"}.joined() + fuzzySection(edits) + footer + "\n"
}
struct Snapshot: Codable {
    let before:Fields
    let after:Fields
}
struct Store {
    let dir:URL
    let backups:URL
    var original = Fields(), compiled = Fields(), edits = Fields()
    var themes:[String] { compiled.keys.filter{$0.hasPrefix(prefix) && $0.hasSuffix("/name")}.map{String($0.split(separator:"/")[1])}.filter{$0.range(of:"^[a-zA-Z0-9_]+$",options:.regularExpression) != nil}.sorted() }
    func read() throws -> Fields {
        var f = Fields()
        for name in configFiles {
            let url = dir.appendingPathComponent(name)
            guard (try? fm.destinationOfSymbolicLink(atPath:url.path)) == nil else { throw Issue("此配置是符号链接，为保护同步文件，已停止写入。") }
            if fm.fileExists(atPath:url.path) { f[name] = try String(contentsOf:url,encoding:.utf8) }
        }
        return f
    }
    mutating func load() throws {
        let files = try read()
        var current = Fields(), active = Fields()
        for name in ["squirrel","default"] {
            let s = try String(contentsOf:dir.appendingPathComponent("build/"+name+".yaml"),encoding:.utf8)
            current.merge(scalars(s)){old,_ in old}
            let (core,ext) = try separateExtension(files[name+".custom.yaml"] ?? "")
            active.merge(ext){_,v in v}
            let (_,values) = try managed(core)
            active.merge(values){_,new in new}
        }
        let schema = try String(contentsOf:dir.appendingPathComponent("build/rime_ice.schema.yaml"),encoding:.utf8)
        current.merge(try iceScalars(schema)){_,v in v}
        inspectIce(dir,files,schema,&current)
        let (core,ext) = try separateExtension(files[ice] ?? "")
        active.merge(ext){_,v in v}
        let (_,more) = try managed(core)
        current["live/predict"]=String(schema.contains("    - predictor\n") && schema.contains("    - predict_translator\n"))
        current["live/filter"]=String(schema.contains("lua_filter@*palette_tools"))
        active.merge(more){_,v in v}
        for item in market {active[item.key]=files[item.file] ?? ""}
        active[wordKey]=files[wordFile] ?? ""
        active[phraseKey] = files[phrases] ?? ""
        original = files; compiled = current; edits = active
        guard let selected = active[schemeKey] ?? current[schemeKey], (themes.contains(selected) || indexByID[selected] != nil),
              current[pageKey] != nil else { throw Issue("找不到生效的主题或候选设置，请先在鼠须管中重新部署。") }
    }
    func output(_ values:Fields) throws -> Fields {
        try validate(values,compiled)
        var next = original
        for name in configFiles {
            if name == wordFile || networkFiles.contains(name) {continue}
            if name == iceDictionary {
                let changes=values.filter{$0.key.hasPrefix("table/") && compiled[$0.key] != $0.value}
                if !changes.isEmpty {next[name]=try editTables(original[name] ?? "",changes,dir:dir)}
                continue
            }
            if name == phrases {
                if values[phraseKey] != edits[phraseKey], let content = values[phraseKey] {next[name] = content}
                continue
            }
            let use:(String)->Bool = {fileFor($0)==name}
            let part = values.filter{use($0.key)}
            if part != edits.filter({use($0.key)}) {
                var source = try separateExtension(original[name] ?? "").0
                var rest = part.filter{!extKey($0.key)}
                if name == inputFile {
                    let changes=part.filter{$0.key.hasPrefix("layout/")}
                    if !changes.isEmpty {source=try editLayouts(source,changes,dir:dir)}
                    rest=rest.filter{!$0.key.hasPrefix("layout/")}
                }
                if name == ice {
                    let changes=part.filter{$0.key.hasPrefix("profile/")}
                    if !changes.isEmpty {source=try editProfile(source,changes,compiled,dir:dir)}
                    rest=rest.filter{!$0.key.hasPrefix("profile/")}
                    if part.keys.contains(where:{$0.hasPrefix(algebraPath)}) {
                        let main=try String(contentsOf:dir.appendingPathComponent("rime_ice.schema.yaml"),encoding:.utf8)
                        let active=main.components(separatedBy:"\n  algebra:\n").last?.components(separatedBy:"\n").filter{$0.hasPrefix("    - ")}.map{String($0.dropFirst(6).prefix(while:{!$0.isWhitespace}))} ?? []
                        guard Array(active.prefix(initialRules.count))==initialRules else{throw Issue("当前方案的简拼规则顺序不兼容。")}
                    }
                    for key in ["translator/contextual_suggestions","translator/max_homophones"] {
                        guard let value=rest[key] else {continue}
                        let base = try managed(source).0
                        let pattern = "(?m)^  "+key+": +(true|false|[0-9]+)(?= *(#.*)?$)"
                        if let match=base.range(of:pattern,options:.regularExpression) {
                            source.replaceSubrange(match,with:"  "+key+": "+value)
                            rest.removeValue(forKey:key)
                        }
                    }
                }
                next[name] = try render(source,rest) + extensionBlock(part)
            }
        }
        if let content=values[wordKey], content != edits[wordKey] {
            next[iceDictionary]=try updateIndex(next[iceDictionary] ?? "",content)
            next[wordFile]=content
        }
        try applyMarket(values,original,&next)
        return next
    }
    var last:URL? {
        (try? fm.contentsOfDirectory(at:backups,includingPropertiesForKeys:nil))?.filter{$0.pathExtension == "json"}.sorted{$0.lastPathComponent > $1.lastPathComponent}.first
    }
    func write(_ next:Fields) throws {
        guard try read() == original else { throw Issue("配置已在别处修改，请点刷新后重试。") }
        guard original != next else {return}
        try fm.createDirectory(at:backups,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
        let include:(String)->Bool = {name in !extraFiles.contains(name) || original[name] != next[name]}
        let snap = Snapshot(before:original.filter{include($0.key)},after:next.filter{include($0.key)})
        let data = try JSONEncoder().encode(snap)
        let url = backups.appendingPathComponent("\(Int(Date().timeIntervalSince1970*1000))-\(UUID().uuidString).json")
        try data.write(to:url,options:.atomic)
        var done = [String]()
        func put(_ file:String,_ value:String?) throws {
            let dest = dir.appendingPathComponent(file)
            if let value {try value.write(to:dest,atomically:true,encoding:.utf8)}
            else {try fm.removeItem(at:dest)}
        }
        do {
            for name in configFiles where original[name] != next[name] {
                try put(name,next[name]); done.append(name)
            }
        } catch {
            for name in done {try? put(name,original[name])}
            throw Issue("写入失败，请检查备份。"+error.localizedDescription)
        }
    }
    func restore() throws {
        guard let url = last else {throw Issue("还没有备份。")}
        let snap = try JSONDecoder().decode(Snapshot.self,from:Data(contentsOf:url))
        var before = snap.before, after = snap.after
        for file in extraFiles where before[file] == nil && after[file] == nil {before[file]=original[file];after[file]=original[file]}
        guard after == original else {throw Issue("文件与最近一次保存不一致，为保护外部修改，已取消恢复。")}
        try write(before)
    }
}
