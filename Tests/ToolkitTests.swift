import Foundation

@main struct ToolkitTests {
    static func main() throws {
        let root=fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at:root,withIntermediateDirectories:false)
        defer { try? fm.removeItem(at:root) }
        var store=Store(dir:root,backups:root.appendingPathComponent("history"))
        let all=try parseWords(packs.map{$0.2.replacingOccurrences(of:" ",with:"\n")}.joined(separator:"\n"))
        precondition(all.count==82 && mergedWords(all,[])==all)
        let csv=try parseWords("词条,拼音,权重\r\n测试,ce shi,2\n测试,ce shi,10")
        precondition(mergedWords(csv,[]).map{$0.weight}==[10])
        precondition((try? parseWords("错误,cuo,2"))==nil)
        precondition((try? parseWords("x\tinvalid\n"))==nil)
        let raw=encodedWords(all)
        let index="import_tables:\n  - cn_dicts/base\n...\n"
        let added=try updateIndex(index,raw)
        let removed=try updateIndex(added,encodedWords([]))
        precondition(added.contains("  - palette_words") && removed==index)
        precondition((try? updateIndex("bad",raw))==nil)
        let item=market[0]
        let pack=try convertPack(item,Data("算法\t50\n算法\t20\n#test\t2\n".utf8),"test")
        precondition(pack.count==1 && pack.duplicates==1 && pack.skipped==1)
        var installed=[iceDictionary:index]
        try applyMarket([item.key:pack.raw],installed,&installed)
        precondition(installed[iceDictionary]!.contains(item.name))
        var removedPack=installed
        try applyMarket([item.key:""],installed,&removedPack)
        precondition(removedPack==[iceDictionary:index])
        installed[item.file]! += "external"
        precondition((try? applyMarket([item.key:""],installed,&removedPack))==nil)
        let binding="    - {accept: Tab, send: Right, when: composing}\n"
        precondition(keyConflicts(binding+binding).1==["Tab"])
        let first=[wordFile:raw,iceDictionary:added]
        try store.write(first)
        let start=store.last!
        store.original=try store.read()
        var second=first
        second[appearanceFile]=try render("",["app_options/com.example.Editor/ascii_punct":"true"])
        try store.write(second)
        store.original=try store.read()
        let past=try store.previous(start)
        precondition(past.isEmpty)
        try "external".write(to:root.appendingPathComponent(appearanceFile),atomically:true,encoding:.utf8)
        precondition((try? store.write(past))==nil)
        store.original=try store.read()
        precondition((try? store.previous(start))==nil)
        print("PASS · packs, CSV, index, market, key bindings, history, external changes")
    }
}
