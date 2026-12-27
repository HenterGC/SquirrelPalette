import Foundation
struct Skin: Codable,Identifiable {
    let id:String, title:String, mark:String, group:String, src:String, url:String, values:Fields
}
let skins:[Skin] = {
    guard let url=Bundle.main.url(forResource:"Catalog",withExtension:"json"),
          let data=try? Data(contentsOf:url),
          let rows=try? JSONDecoder().decode([Skin].self,from:data) else{return []}
    return rows
}()
let indexByID = Dictionary(uniqueKeysWithValues:skins.map{($0.id,$0)})
func badgeFormat(_ skin:Skin)->String {skin.mark+"[label] [candidate] [comment]"}
func parseBadge(_ key:String,_ value:String)->String? {
    guard key.hasSuffix("/candidate_format"),key.hasPrefix(prefix),
          let item=indexByID[String(key.dropFirst(prefix.count).prefix(while:{$0 != "/"}))],
          value=="'"+badgeFormat(item)+"'" else{return nil}
    return badgeFormat(item)
}
func scalarValue(_ s:String)->String {
    if s.isEmpty {return "\"\""}
    if s.contains("[candidate]"){return "'"+s+"'"}
    return s
}
func materialize(_ selected:String,_ input:Fields,_ layout:Fields,_ badges:Bool)->Fields {
    guard let skin=indexByID[selected] else{return input}
    var fields=input
    let path=prefix+selected+"/"
    for (key,value) in skin.values where fields[path+key]==nil {fields[path+key]=value}
    for (key,value) in layout where fields[path+key]==nil {fields[path+key]=value}
    fields[path+"candidate_format"] = badges ? badgeFormat(skin):nil
    return fields
}
