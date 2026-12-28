import Foundation
import CryptoKit

struct Lexicon:Identifiable {
    let id:String,title:String,category:String,keywords:String
    var wiki:Bool{id=="web-slang" || id=="zhwiktionary"}
    var source:String{wiki ? "felixonmars/fcitx5-pinyin-zhwiki":"thunlp/THUOCL"}
    var name:String{"palette_net_"+id.lowercased().replacingOccurrences(of:"-",with:"_")}
    var file:String{name+".dict.yaml"}
    var key:String{"#net/"+id}
    var marker:String{"# SquirrelPalette online 1 "+id+" "}
    var remoteName:String{"THUOCL_"+id+".txt"}
    init(_ id:String,_ title:String,_ category:String,_ keywords:String){self.id=id;self.title=title;self.category=category;self.keywords=keywords}
}
let market=[
    Lexicon("IT","计算机与 IT","专业","编程 软件 算法 技术"),
    Lexicon("medical","医学","专业","健康 临床 疾病"),
    Lexicon("web-slang","网络流行语","生活","网络热词 梗"),
    Lexicon("chengyu","成语","人文","语文 四字"),
    Lexicon("caijing","财经","专业","经济 金融"),
    Lexicon("law","法律","专业","司法 法学"),
    Lexicon("food","饮食","生活","美食 菜谱"),
    Lexicon("animal","动物","生活","自然 生物"),
    Lexicon("diming","地名","人文","城市 地理"),
    Lexicon("lishimingren","历史名人","人文","人物"),
    Lexicon("poem","古诗词","人文","文学"),
    Lexicon("car","汽车","生活","出行"),
    Lexicon("zhwiktionary","维基词典 · 中文","人文","词典 维基")
]
let networkFiles=market.map{$0.file}
struct RemotePack {
    let url:URL, revision:String, size:Int
}
struct PackPreview:Identifiable {
    let item:Lexicon, raw:String, count:Int, skipped:Int, duplicates:Int, sample:[String]
    var id:String{item.id}
}
func sha256Text(_ data:Data)->String{SHA256.hash(data:data).map{String(format:"%02x",$0)}.joined()}
func remoteData(_ url:URL,limit:Int,raw:Bool=false) async throws->Data {
    var request=URLRequest(url:url,cachePolicy:.reloadIgnoringLocalCacheData,timeoutInterval:35)
    request.setValue("SquirrelPalette/5.1",forHTTPHeaderField:"User-Agent")
    if raw {request.setValue("application/vnd.github.raw+json",forHTTPHeaderField:"Accept")}
    for attempt in 0...1 {
        do{
            let (tmp,res)=try await URLSession.shared.download(for:request)
            defer{try? fm.removeItem(at:tmp)}
            guard let http=res as? HTTPURLResponse,let host=http.url?.host,http.url?.scheme=="https",
                  ["github.com","api.github.com","release-assets.githubusercontent.com","objects.githubusercontent.com","raw.githubusercontent.com"].contains(host) else{throw Issue("下载来源不匹配。")}
            guard http.statusCode==200 else{throw Issue([403,429].contains(http.statusCode) ? "GitHub 暂时限制请求，请稍后再试。":"GitHub 返回 \(http.statusCode)，请重新检查更新。")}
            guard let n=try tmp.resourceValues(forKeys:[.fileSizeKey]).fileSize,n>0,n<=limit else{throw Issue("文件为空或超过预期大小。")}
            return try Data(contentsOf:tmp)
        } catch let e as URLError where attempt==0 && e.code != .cancelled {try await Task.sleep(for:.milliseconds(500))}
    }
    throw Issue("下载失败，请重试。")
}
func catalog(_ wiki:Bool) async throws->[String:RemotePack] {
    let path=wiki ? "felixonmars/fcitx5-pinyin-zhwiki/releases/latest":"thunlp/THUOCL/contents/data"
    let data=try await remoteData(URL(string:"https://api.github.com/repos/"+path)!,limit:1_000_000)
    let obj=try JSONSerialization.jsonObject(with:data)
    let source:Any? = wiki ? (obj as? [String:Any])?["assets"]:obj
    let list=source as? [[String:Any]] ?? []
    var result=[String:RemotePack]()
    for item in market where item.wiki==wiki {
        for row in list {
            guard let name=row["name"] as? String,let size=row["size"] as? Int,size>0,size<=12_000_000 else{continue}
            if wiki {
                guard name.hasPrefix(item.id+"-"),name.hasSuffix(".dict.yaml"),
                      let link=row["browser_download_url"] as? String,link.hasPrefix("https://github.com/"+item.source+"/releases/download/"),let url=URL(string:link),
                      let digest=row["digest"] as? String,digest.range(of:"^sha256:[0-9a-f]{64}$",options:.regularExpression) != nil else{continue}
                result[item.id]=RemotePack(url:url,revision:String(digest.dropFirst(7)),size:size)
            }else if name==item.remoteName,let hash=row["sha"] as? String,hash.range(of:"^[0-9a-f]{40}$",options:.regularExpression) != nil{
                result[item.id]=RemotePack(url:URL(string:"https://raw.githubusercontent.com/"+item.source+"/master/data/"+name)!,revision:hash,size:size)
            }
        }
    }
    guard !result.isEmpty else{throw Issue("暂未找到兼容的词包。")}
    return result
}
func supportedCharacters(_ dir:URL)->Set<Character>? {
    let raw=(try? String(contentsOf:dir.appendingPathComponent(iceDictionary),encoding:.utf8)) ?? ""
    var chars=Set<Character>()
    for id in ["8105","41448"] where rawTable(raw,id)==true {
        guard let text=try? String(contentsOf:dir.appendingPathComponent("cn_dicts/"+id+".dict.yaml"),encoding:.utf8) else{continue}
        for line in text.split(whereSeparator:{$0.isNewline}) {
            let parts=line.split(separator:"\t",maxSplits:1)
            if parts.count==2 && parts[0].count==1,let c=parts[0].first {chars.insert(c)}
        }
    }
    return chars.count>1000 ? chars:nil
}
func fetchPack(_ item:Lexicon,_ remote:RemotePack,dir:URL) async throws->PackPreview{
    let data:Data
    do {data=try await remoteData(remote.url,limit:remote.size)}
    catch {
        guard !item.wiki,!Task.isCancelled else{throw error}
        let api=URL(string:"https://api.github.com/repos/"+item.source+"/contents/data/"+item.remoteName)!
        data=try await remoteData(api,limit:remote.size,raw:true)
    }
    let actual=item.wiki ? sha256Text(data):Insecure.SHA1.hash(data:Data("blob \(data.count)\u{0}".utf8)+data).map{String(format:"%02x",$0)}.joined()
    guard remote.size==data.count,actual==remote.revision else{throw Issue("文件与 GitHub 发布信息不一致，请重新检查更新。")}
    return try convertPack(item,data,actual,characters:item.wiki ? nil:supportedCharacters(dir))
}
func convertPack(_ item:Lexicon,_ data:Data,_ rev:String,characters:Set<Character>?=nil)throws->PackPreview{
    guard let text=String(data:data,encoding:.utf8) else{throw Issue("词库编码不支持。")}
    var seen=Set<String>(),sample=[String](),body="",skipped=0,duplicates=0,inside = !item.wiki
    for row in text.split(whereSeparator:{$0.isNewline}){
        if !inside {inside=row=="...";continue}
        let parts=row.split(separator:"\t",omittingEmptySubsequences:false)
        guard parts.count==2 else{skipped+=1;continue}
        let word=parts[0].trimmingCharacters(in:.whitespaces)
        guard !word.isEmpty,word.count<=64,word.unicodeScalars.allSatisfy({(0x3400...0x4dbf).contains($0.value) || (0x4e00...0x9fff).contains($0.value)}) else{skipped+=1;continue}
        let field=parts[1].trimmingCharacters(in:.whitespaces)
        let code:String,weight:Int
        if item.wiki{
            guard field.count<=384,field.utf8.allSatisfy({$0==32 || (97...122).contains($0)}),field.split(separator:" ").count==word.count else{skipped+=1;continue}
            code=field;weight=65
        }else{
            guard characters.map({word.allSatisfy($0.contains)}) ?? true,let n=Int(field),n>=0 else{skipped+=1;continue}
            code="";weight=10+Int(log10(Double(n)+1)*12)
        }
        let key=word+"\t"+code
        guard seen.insert(key).inserted else{duplicates+=1;continue}
        if sample.count<16{sample.append(word)}
        body+=key+"\t"+String(weight)+"\n"
    }
    guard seen.count>0 else{throw Issue("没有可用的中文词条。")}
    let yaml="# https://github.com/"+item.source+"\n---\nname: "+item.name+"\nversion: \""+String(rev.prefix(12))+"\"\nsort: by_weight\n...\n"+body
    let output=item.marker+rev+" "+String(seen.count)+" "+sha256Text(Data(yaml.utf8))+"\n"+yaml
    return PackPreview(item:item,raw:output,count:seen.count,skipped:skipped,duplicates:duplicates,sample:sample)
}
func packInfo(_ item:Lexicon,_ text:String,verify:Bool=false)->(rev:String,count:String)?{
    guard text.hasPrefix(item.marker),let end=text.firstIndex(of:"\n") else{return nil}
    let fields=text[..<end].dropFirst(item.marker.count).split(separator:" ")
    guard fields.count==3,Int(fields[1]) != nil else{return nil}
    if verify && sha256Text(Data(text[text.index(after:end)...].utf8)) != fields[2]{return nil}
    return (String(fields[0]),String(fields[1]))
}
func applyMarket(_ values:Fields,_ old:Fields,_ next:inout Fields)throws{
    for item in market {
        guard let raw=values[item.key],raw != (old[item.file] ?? "") else{continue}
        if let existing=old[item.file],packInfo(item,existing,verify:true)==nil{throw Issue(item.title+" 词库已被外部编辑，未覆盖。")}
        var lines=(next[iceDictionary] ?? "").components(separatedBy:"\n")
        let start="  - "+item.name+"  # Palette "
        guard let a=lines.firstIndex(of:"import_tables:"),let b=lines.firstIndex(of:"..."),a<b,
              lines.indices.allSatisfy({!lines[$0].contains(item.name) || ($0>a && $0<b && lines[$0].hasPrefix(start))}) else{throw Issue("发现手动词库引用，未改动 "+item.name)}
        lines.removeAll{$0.hasPrefix(start)}
        if raw.isEmpty {next[item.file]=nil}
        else{
            guard let info=packInfo(item,raw,verify:true) else{throw Issue("词库校验失败。")}
            lines.insert(start+String(info.rev.prefix(12)),at:lines.firstIndex(of:"...")!)
            next[item.file]=raw
        }
        next[iceDictionary]=lines.joined(separator:"\n")
    }
}

// Known upstream versions for first use, even when the GitHub API is rate limited.
let bundledCatalog:[String:RemotePack]=[
    "IT":RemotePack(url:URL(string:"https://raw.githubusercontent.com/thunlp/THUOCL/a30ce79d895d01ab5132a5c74c29703ff7efb4cc/data/THUOCL_IT.txt")!,revision:"0209242c6f47eec97301656ce6fd8b8a091a4a8f",size:308187),
    "animal":RemotePack(url:URL(string:"https://raw.githubusercontent.com/thunlp/THUOCL/a30ce79d895d01ab5132a5c74c29703ff7efb4cc/data/THUOCL_animal.txt")!,revision:"f46cabb011bb3c06f0af5be6622c306da0021d5f",size:320553),
    "caijing":RemotePack(url:URL(string:"https://raw.githubusercontent.com/thunlp/THUOCL/a30ce79d895d01ab5132a5c74c29703ff7efb4cc/data/THUOCL_caijing.txt")!,revision:"9dbd206ef6f740cdbe5015675c22298973878037",size:62296),
    "car":RemotePack(url:URL(string:"https://raw.githubusercontent.com/thunlp/THUOCL/a30ce79d895d01ab5132a5c74c29703ff7efb4cc/data/THUOCL_car.txt")!,revision:"72b4340083038d6d86b88951b557291a2913a787",size:32492),
    "chengyu":RemotePack(url:URL(string:"https://raw.githubusercontent.com/thunlp/THUOCL/a30ce79d895d01ab5132a5c74c29703ff7efb4cc/data/THUOCL_chengyu.txt")!,revision:"44d91b3349753dc7f43b53e8cf64cda790c9ea22",size:166549),
    "diming":RemotePack(url:URL(string:"https://raw.githubusercontent.com/thunlp/THUOCL/a30ce79d895d01ab5132a5c74c29703ff7efb4cc/data/THUOCL_diming.txt")!,revision:"c854976734d6fd81d7370ddd2e59f0591671ccab",size:640673),
    "food":RemotePack(url:URL(string:"https://raw.githubusercontent.com/thunlp/THUOCL/a30ce79d895d01ab5132a5c74c29703ff7efb4cc/data/THUOCL_food.txt")!,revision:"2551f910c56a0f3bb62366824371b191b45bf859",size:144749),
    "law":RemotePack(url:URL(string:"https://raw.githubusercontent.com/thunlp/THUOCL/a30ce79d895d01ab5132a5c74c29703ff7efb4cc/data/THUOCL_law.txt")!,revision:"a18fa182de8257e919eb1094aa4c0064621c343e",size:277745),
    "lishimingren":RemotePack(url:URL(string:"https://raw.githubusercontent.com/thunlp/THUOCL/a30ce79d895d01ab5132a5c74c29703ff7efb4cc/data/THUOCL_lishimingren.txt")!,revision:"abeb572f40406edd2ece2e81a5442a2f0ee48784",size:163136),
    "medical":RemotePack(url:URL(string:"https://raw.githubusercontent.com/thunlp/THUOCL/a30ce79d895d01ab5132a5c74c29703ff7efb4cc/data/THUOCL_medical.txt")!,revision:"5995f4143c9e6943a5b6d073261299049874666d",size:308805),
    "poem":RemotePack(url:URL(string:"https://raw.githubusercontent.com/thunlp/THUOCL/a30ce79d895d01ab5132a5c74c29703ff7efb4cc/data/THUOCL_poem.txt")!,revision:"bc15cec44ccfab0fc342e954dc8dfe1bfa40815d",size:294695),
    "web-slang":RemotePack(url:URL(string:"https://github.com/felixonmars/fcitx5-pinyin-zhwiki/releases/download/0.3.1/web-slang-20261018.dict.yaml")!,revision:"ca606427524e49ef67c2acf288677a0a43dcb67b3845e509039bc12dc15f0205",size:9092),
    "zhwiktionary":RemotePack(url:URL(string:"https://github.com/felixonmars/fcitx5-pinyin-zhwiki/releases/download/0.3.1/zhwiktionary-20261018.dict.yaml")!,revision:"c4df44a7e132e2964ca12a40cb2182b57373a5caaf1c494535a7fcfbb01d2f3d",size:6030024),
]
