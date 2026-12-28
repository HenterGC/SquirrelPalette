import Foundation
import CryptoKit

enum Component:String,CaseIterable,Codable {
    case client="鼠须管", icePack="雾凇拼音", model="万象简体模型"
    var repo:String{switch self{case .client:return "rime/squirrel";case .icePack:return "iDvel/rime-ice";case .model:return "amzxyz/rime-wanxiang-data"}}
    var channel:String{self == .model ? "tags/LTS":"latest"}
}
let gramFile="wanxiang-lts-zh-hans.gram"
let setupReceipt=".squirrel-palette-install.json"
struct SetupRecord:Codable {
    var release="", files=Fields(), model=""
}
func receipt(_ dir:URL)->SetupRecord {
    (try? JSONDecoder().decode(SetupRecord.self,from:Data(contentsOf:dir.appendingPathComponent(setupReceipt)))) ?? SetupRecord()
}
func clientPath()->String? {squirrelPath.first(where:fm.isExecutableFile)}
func installedVersion()->String? {
    guard let path=clientPath(),let d=NSDictionary(contentsOfFile:URL(fileURLWithPath:path).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Info.plist").path) else{return nil}
    return (d["CFBundleShortVersionString"] ?? d["CFBundleVersion"]) as? String
}
func fileHash(_ url:URL)throws->String {
    let file=try FileHandle(forReadingFrom:url)
    defer{try? file.close()}
    var h=SHA256()
    while let data=try file.read(upToCount:1024*1024),!data.isEmpty{h.update(data:data)}
    return h.finalize().map{String(format:"%02x",$0)}.joined()
}
struct OfficialAsset {
    let kind:Component,url:URL,digest:String,size:Int,version:String
    struct Release:Decodable{
        let tag_name:String,assets:[Asset],draft:Bool,prerelease:Bool
        struct Asset:Decodable {let name:String,browser_download_url:String,size:Int,digest:String?,updated_at:String}
    }
    static func parse(_ kind:Component,_ data:Data)throws->Self {
        let r=try JSONDecoder().decode(Release.self,from:data)
        let name=kind == .client ? "Squirrel-"+r.tag_name+".pkg":kind == .model ? gramFile:"full.zip"
        guard !r.draft,(!r.prerelease || kind == .model),
              let a=r.assets.first(where:{$0.name==name}),a.size>0,a.size<900_000_000,
              let hash=a.digest,hash.range(of:"^sha256:[a-f0-9]{64}$",options:.regularExpression) != nil,
              let url=URL(string:a.browser_download_url),
              a.browser_download_url.lowercased()=="https://github.com/"+kind.repo.lowercased()+"/releases/download/"+r.tag_name.lowercased()+"/"+name.lowercased()
        else{throw Issue(kind.rawValue+" 官方发布格式或校验信息不完整，已停止。")}
        return Self(kind:kind,url:url,digest:String(hash.dropFirst(7)),size:a.size,version:kind == .client ? r.tag_name:String(a.updated_at.prefix(10)))
    }
    static func latest(_ kind:Component) async throws->Self{
        let endpoint=URL(string:"https://api.github.com/repos/"+kind.repo+"/releases/"+kind.channel)!
        return try parse(kind,await remoteData(endpoint,limit:2_000_000))
    }
    func verify(_ file:URL)throws{
        guard try file.resourceValues(forKeys:[.fileSizeKey]).fileSize==size,try fileHash(file)==digest else{throw Issue(kind.rawValue+" 文件与发布校验值不一致，请重新检查更新。")}
    }
    func download(to dest:URL) async throws {
        var req=URLRequest(url:url,cachePolicy:.reloadIgnoringLocalCacheData,timeoutInterval:100)
        req.setValue("SquirrelPalette",forHTTPHeaderField:"User-Agent")
        let (tmp,response)=try await URLSession.shared.download(for:req)
        defer{try? fm.removeItem(at:tmp)}
        guard let h=response as? HTTPURLResponse,h.statusCode==200,h.url?.scheme=="https" else{throw Issue(kind.rawValue+" 下载失败，请重试。")}
        try verify(tmp)
        try fm.moveItem(at:tmp,to:dest)
    }
}
func runSetupTool(_ path:String,_ args:[String])throws{
    let p=Process()
    p.executableURL=URL(fileURLWithPath:path);p.arguments=args
    p.standardOutput=FileHandle.nullDevice;p.standardError=FileHandle.nullDevice
    try p.run();p.waitUntilExit()
    guard p.terminationStatus==0 else{throw Issue("未通过 "+p.executableURL!.lastPathComponent+" 检查，已停止安装。")}
}
struct SetupOptions:Codable {
    var model=true,prediction=false,updateIce=false,updateClient=false
    var packs=Set<String>()
}
func prepareFolder(_ path:URL)throws{
    try fm.createDirectory(at:path,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
}
func checkPath(_ dir:URL,_ name:String)throws->URL{
    var u=dir
    for part in [""]+name.components(separatedBy:"/") {
        if !part.isEmpty {u.appendPathComponent(part)}
        guard part != "..",part != ".", (try? fm.destinationOfSymbolicLink(atPath:u.path))==nil else{throw Issue("发现链接或不安全路径，未改动 "+name)}
    }
    return u
}
func installIceBlock(_ raw:String,model:Bool,prediction:Bool)throws->String{
    let (core,ext)=try separateExtension(raw)
    let (base,values)=try managed(core)
    var text=base.isEmpty ? customHeader:base
    var additional=ext
    if model {
        if text.contains("grammar") || values.keys.contains(where:{$0.hasPrefix("grammar/")}){
            guard scalars(text)["patch/grammar/language"]=="wanxiang-lts-zh-hans" else{throw Issue("已有其他模型或停用设置。请取消勾选万象，在「雾凇拼音」中管理。")}
        }else{
            if !text.hasSuffix("\n"){text+="\n"}
            text+="  grammar:\n    language: wanxiang-lts-zh-hans\n    collocation_max_length: 6\n    collocation_min_length: 2\n    collocation_penalty: -14\n    non_collocation_penalty: -6\n    weak_collocation_penalty: -100\n    rear_penalty: -18\n"
        }
    }
    if prediction {
        guard !text.contains("predictor"),!text.contains("engine/"),!text.contains("engine:"),!text.contains("switches/+") else{throw Issue("已有手动引擎设置，未加入预测。请取消预测后重试。")}
        additional["xI/predict"]="1"
    }
    return try render(text,values)+extensionBlock(additional)
}

// Prepare all files away from the active Rime directory. Only changed paths enter the transaction.
struct SetupPlan {
    let dir:URL,stage:URL,archives:URL
    var baseline=Fields(),record:SetupRecord
    init(dir:URL,stage:URL,archives:URL)throws{
        self.dir=dir;self.stage=stage;self.archives=archives
        try prepareFolder(stage)
        let f=try checkPath(dir,setupReceipt)
        if fm.fileExists(atPath:f.path){
            let bytes=try Data(contentsOf:f)
            record=try JSONDecoder().decode(SetupRecord.self,from:bytes)
            baseline[setupReceipt]=sha256Text(bytes)
        }else{record=SetupRecord();baseline[setupReceipt]="-"}
    }
    mutating func source(_ path:String)throws->URL{
        let url=try checkPath(dir,path)
        if baseline[path]==nil {baseline[path]=fm.fileExists(atPath:url.path) ? try fileHash(url):"-"}
        return url
    }
    mutating func read(_ path:String)throws->String{
        let staged=stage.appendingPathComponent(path)
        if fm.fileExists(atPath:staged.path){return try String(contentsOf:staged,encoding:.utf8)}
        let url=try source(path)
        return baseline[path]=="-" ? "":try String(contentsOf:url,encoding:.utf8)
    }
    mutating func put(_ path:String,_ text:String)throws{
        _=try source(path)
        try text.write(to:stage.appendingPathComponent(path),atomically:true,encoding:.utf8)
    }
    mutating func unpack(_ zip:URL,_ asset:OfficialAsset)throws{
        try asset.verify(zip)
        let temp=stage.deletingLastPathComponent().appendingPathComponent("archive")
        try runSetupTool("/usr/bin/ditto",["-x","-k",zip.path,temp.path])
        guard let enumerator=fm.enumerator(atPath:temp.path) else{throw Issue("雾凇解压失败。")}
        for case let path as String in enumerator {
            let src=try checkPath(temp,path)
            guard try src.resourceValues(forKeys:[.isRegularFileKey]).isRegularFile==true else{continue}
            let leaf=src.lastPathComponent
            if path.contains("/") {
                guard ["cn_dicts","en_dicts","lua","opencc"].contains(String(path.split(separator:"/")[0])),
                      ["yaml","txt","json","lua","db"].contains(src.pathExtension),
                      !["palette_tools.lua","palette_pass.lua"].contains(leaf) else{continue}
            }else{
                guard ["default.yaml","squirrel.yaml","custom_phrase.txt","symbols_caps_v.yaml","symbols_v.yaml"].contains(path) || path.hasSuffix(".schema.yaml") || path.hasSuffix(".dict.yaml") else{continue}
            }
            let local=try source(path),hash=try fileHash(src)
            // Keep the dictionary references added by this panel across upstream updates.
            if path==iceDictionary,baseline[path] != "-",baseline[path] != hash {
                let old=try String(contentsOf:local,encoding:.utf8)
                let lines=old.components(separatedBy:"\n")
                let owned=lines.filter{ $0.hasPrefix("  - palette_") && $0.contains("  # Palette ") }
                if !owned.isEmpty {
                    let clean=lines.filter{!owned.contains($0)}.joined(separator:"\n")
                    let baseHash=sha256Text(Data(clean.utf8))
                    guard baseHash==record.files[path] || baseHash==hash else{throw Issue("雾凇索引有手动修改，已保留原词库。")}
                    var rows=try String(contentsOf:src,encoding:.utf8).components(separatedBy:"\n")
                    guard let end=rows.firstIndex(of:"...") else{throw Issue("雾凇索引格式有变化。")}
                    rows.insert(contentsOf:owned,at:end)
                    try put(path,rows.joined(separator:"\n"))
                    record.files[path]=hash
                    continue
                }
            }
            if baseline[path] != "-" && baseline[path] != hash {
                if path==phrases || ["hide_words.lua","reduce_freq_words.lua","drop_words.lua"].contains(leaf){continue}
                if record.files[path] != baseline[path] {
                    if let exe=clientPath(),["default.yaml","squirrel.yaml"].contains(path),
                       fm.contentsEqual(atPath:local.path,andPath:URL(fileURLWithPath:exe).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("SharedSupport/"+path).path) {
                        // Unmodified system defaults can be replaced after backup.
                    }else{throw Issue("发现本地更改「"+path+"」，未覆盖。可保留现有雾凇并取消更新。")}
                }
            }
            let target=stage.appendingPathComponent(path)
            try prepareFolder(target.deletingLastPathComponent())
            try fm.copyItem(at:src,to:target)
            record.files[path]=hash
        }
        guard ["default.yaml","squirrel.yaml","rime_ice.schema.yaml",iceDictionary,"cn_dicts/8105.dict.yaml","lua/uuid.lua"].allSatisfy({fm.fileExists(atPath:stage.appendingPathComponent($0).path)}) else{throw Issue("雾凇文件不完整。")}
        record.release=asset.digest
        let input=try read(inputFile)
        if input.isEmpty{try put(inputFile,"patch:\n  schema_list:\n    - schema: rime_ice\n")}
        else if input.contains("schema_list") && !input.contains("schema: rime_ice") {
            guard let pos=input.range(of:"\n  schema_list:\n") else{throw Issue("原方案列表格式不兼容，未改动。")}
            var next=input;next.insert(contentsOf:"    - schema: rime_ice\n",at:pos.upperBound)
            try put(inputFile,next)
        }
    }
    mutating func configure(_ options:SetupOptions)throws{
        if options.prediction || options.model {
            let raw=try read(ice)
            try put(ice,installIceBlock(raw,model:options.model,prediction:options.prediction))
        }
        if options.prediction{
            try prepareFolder(stage.appendingPathComponent("lua"))
            for path in ["predict.db","lua/palette_tools.lua"] {
                let local=try source(path)
                if baseline[path] != "-" {try fm.copyItem(at:local,to:stage.appendingPathComponent(path))}
            }
            try installAssets(["xI/predict":"1"],dir:stage)
        }
    }
    mutating func addPack(_ pack:PackPreview)throws{
        let path=pack.item.file
        _=try source(path)
        if baseline[path] != "-" {throw Issue(pack.item.title+" 已有同名文件，请在在线词库中更新。")}
        var files=[iceDictionary:try read(iceDictionary)]
        try applyMarket([pack.item.key:pack.raw],[:],&files)
        try put(iceDictionary,files[iceDictionary]!)
        try put(path,pack.raw)
    }
    mutating func commit()throws->URL?{
        let encoder=JSONEncoder();encoder.outputFormatting=[.sortedKeys]
        if !record.release.isEmpty || !record.model.isEmpty {try encoder.encode(record).write(to:stage.appendingPathComponent(setupReceipt))}
        var changes=[String]()
        for path in baseline.keys.sorted() {
            let staged=stage.appendingPathComponent(path)
            if fm.fileExists(atPath:staged.path),try fileHash(staged) != baseline[path]{changes.append(path)}
        }
        guard !changes.isEmpty else{return nil}
        let backup=archives.appendingPathComponent(UUID().uuidString)
        try prepareFolder(backup)
        func check(_ name:String)throws->URL {
            let dest=try checkPath(dir,name)
            let now=fm.fileExists(atPath:dest.path) ? try fileHash(dest):"-"
            guard now==baseline[name] else{throw Issue(name+" 在安装期间已改变，请重试。")}
            return dest
        }
        for path in changes {
            let src=try check(path)
            if baseline[path] != "-"{
                let dst=backup.appendingPathComponent(path)
                try prepareFolder(dst.deletingLastPathComponent())
                try fm.copyItem(at:src,to:dst)
            }
        }
        try encoder.encode(baseline).write(to:backup.appendingPathComponent("before.json"))
        var written=[String]()
        do{
            for path in changes{
                let dest=try check(path)
                try prepareFolder(dest.deletingLastPathComponent())
                let from=stage.appendingPathComponent(path)
                if baseline[path]=="-" {try fm.copyItem(at:from,to:dest)}
                else {try Data(contentsOf:from,options:.mappedIfSafe).write(to:dest,options:.atomic)}
                written.append(path)
            }
        }catch{
            for path in written.reversed(){
                let dest=try checkPath(dir,path)
                guard fm.contentsEqual(atPath:dest.path,andPath:stage.appendingPathComponent(path).path) else{continue}
                if baseline[path]=="-" {try? fm.removeItem(at:dest)}
                else{try? Data(contentsOf:backup.appendingPathComponent(path)).write(to:dest,options:.atomic)}
            }
            throw Issue("写入中断，已尝试回退。备份在 "+backup.path)
        }
        return backup
    }
}

func hasIce(_ dir:URL)->Bool{
    ["rime_ice.schema.yaml",iceDictionary,"cn_dicts/8105.dict.yaml"].allSatisfy{fm.fileExists(atPath:dir.appendingPathComponent($0).path)}
}
func newerClient(_ asset:OfficialAsset)->Bool {
    guard let version=installedVersion() else{return true}
    return version.compare(asset.version,options:.numeric) == .orderedAscending
}
func preflight(_ stage:URL,_ exe:String)throws{
    let bin=URL(fileURLWithPath:exe).deletingLastPathComponent()
    let build=stage.appendingPathComponent("build")
    try prepareFolder(build)
    try runSetupTool(bin.appendingPathComponent("rime_deployer").path,["--build",stage.path,bin.deletingLastPathComponent().appendingPathComponent("SharedSupport").path,build.path])
    guard ["rime_ice.schema.yaml","rime_ice.table.bin","default.yaml"].allSatisfy({fm.fileExists(atPath:build.appendingPathComponent($0).path)}) else{throw Issue("雾凇预部署未完成，未写入。")}
}
typealias SetupStatus = @MainActor @Sendable (String)->Void
func prepareEnvironment(_ dir:URL,_ options:SetupOptions,_ archives:URL,_ exe:String,_ status:SetupStatus) async throws->URL? {
    let work=fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer{try? fm.removeItem(at:work)}
    let stage=work.appendingPathComponent("Rime")
    var plan=try SetupPlan(dir:dir,stage:stage,archives:archives)
    let fresh = !hasIce(dir)
    let plugins=URL(fileURLWithPath:exe).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Frameworks/rime-plugins")
    for (required,name) in [(true,"lua"),(options.prediction,"predict"),(options.model,"octagram")] where required {
        guard fm.fileExists(atPath:plugins.appendingPathComponent("librime-"+name+".dylib").path) else{throw Issue("当前鼠须管缺少 "+name+" 插件，请先更新鼠须管。")}
    }
    if fresh || options.updateIce {
        await status("正在查询雾凇官方发布…")
        let current=try await OfficialAsset.latest(.icePack)
        if fresh || current.digest != plan.record.release || !fm.fileExists(atPath:dir.appendingPathComponent("lua/uuid.lua").path) {
            await status("下载并校验雾凇 · "+current.version)
            let archive=work.appendingPathComponent("ice.zip")
            try await current.download(to:archive)
            try plan.unpack(archive,current)
        }
    }
    if options.model {
        await status("正在核对万象 LTS 简体模型…")
        let gram=try await OfficialAsset.latest(.model)
        _=try plan.source(gramFile)
        if plan.baseline[gramFile] != gram.digest {
            guard plan.baseline[gramFile]=="-" || plan.baseline[gramFile]==plan.record.model else{throw Issue("本地同名模型来自其他版本，已保留。取消模型选项可继续安装其他组件。")}
            await status("下载并校验万象模型 · "+ByteCountFormatter.string(fromByteCount:Int64(gram.size),countStyle:.file))
            try await gram.download(to:stage.appendingPathComponent(gramFile))
        }
        plan.record.model=gram.digest
    }
    if options.prediction && !fm.fileExists(atPath:dir.appendingPathComponent("predict.db").path) && Bundle.main.url(forResource:"predict",withExtension:"db")==nil{
        await status("下载官方预测库…")
        let db=try await remoteData(URL(string:"https://github.com/rime/librime-predict/releases/download/data-1.0/predict.db")!,limit:7529528)
        guard sha256Text(db)==dbHash else{throw Issue("预测库未通过校验。")}
        try db.write(to:stage.appendingPathComponent("predict.db"))
    }
    try plan.configure(options)
    for wiki in [false,true] {
        let selected=market.filter{$0.wiki==wiki && options.packs.contains($0.id) && !fm.fileExists(atPath:dir.appendingPathComponent($0.file).path)}
        if selected.isEmpty {continue}
        await status("查询词库最新清单…")
        let latest=try await catalog(wiki)
        for p in selected {
            guard let version=latest[p.id] else{throw Issue(p.title+" 不在最新清单中。")}
            await status("正在安装词库 · "+p.title)
            try plan.addPack(await fetchPack(p,version,dir:fresh ? stage:dir))
        }
    }
    if fresh {
        await status("正在临时目录试编译雾凇…")
        try preflight(stage,exe)
    }
    await status("备份并写入配置…")
    return try plan.commit()
}
