import SwiftUI
import AppKit

extension Model {
    var current:String {store.edits[schemeKey] ?? store.compiled[schemeKey] ?? ""}
    var inherited:Fields {
        var fields = Fields()
        for k in ["font_point","font_face","candidate_list_layout","inline_preedit","line_spacing","label_font_point"] {
            let path = prefix+current+"/"+k
            if let v = draft[path] ?? store.compiled[path] ?? store.compiled["style/"+k],
               v.range(of:"^[a-zA-Z0-9_.-]*$",options:.regularExpression) != nil {fields[k]=v}
        }
        return fields
    }
    func builtin(_ k:String)->String? {
        guard let skin=indexByID[theme] else{return nil}
        return skin.values[k] ?? inherited[k]
    }
    var themeOnly:Bool {
        let a = draft.filter{$0.key != schemeKey && $0.key != schemeKey+"_dark"}
        let b = store.edits.filter{$0.key != schemeKey && $0.key != schemeKey+"_dark"}
        return a==b
    }
    func choose(_ id:String){
        set(schemeKey,id)
        set(schemeKey+"_dark",id)
        badges = draft[prefix+id+"/candidate_format"] != nil
    }
    func fastSwitch(_ id:String){
        guard themeOnly else {error="还有其他未保存的设置。请先应用或放弃修改，再单独切换主题。";return}
        if theme != id {choose(id)}
        if changed {save(restore:false)}
    }
    func displayColor(_ id:String,_ i:Int)->Color {
        func value(_ key:String)->String? {
            let path=prefix+id+"/"+key
            return draft[path] ?? store.compiled[path] ?? indexByID[id]?.values[key]
        }
        let key=palette[i].1
        if id=="native" && value(key)==nil {return [Color(nsColor:.controlBackgroundColor),.primary,.accentColor,.white,.secondary,.white][i]}
        let alt = [nil,"text_color","hilited_back_color","hilited_text_color","candidate_text_color","hilited_candidate_text_color"][i]
        return decodeColor(value(key) ?? alt.flatMap{value($0)} ?? palette[i].2)
    }
}
struct SkinTile:View {
    @ObservedObject var m:Model
    let id:String
    var info:Skin? {indexByID[id]}
    var isActive:Bool {m.current==id}
    var chosen:Bool {m.theme==id}
    func color(_ i:Int)->Color {m.displayColor(id,i)}
    var body:some View {
        VStack(alignment:.leading,spacing:9) {
            Button {m.choose(id)} label:{
                HStack(spacing:8) {
                    Text(info?.mark ?? "◈").font(.system(size:25)).frame(width:34)
                    VStack(alignment:.leading,spacing:3){
                        Text(m.name(id)).font(.system(size:14,weight:.semibold)).lineLimit(1)
                        Text(info?.src ?? "本机主题").font(.system(size:11)).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer(minLength:0)
                    if chosen {Image(systemName:"checkmark.circle.fill").foregroundStyle(teal)}
                }.frame(height:35).contentShape(Rectangle())
            }.buttonStyle(.plain)
            Button {m.choose(id)} label:{
                HStack(spacing:8){
                    HStack(spacing:4) {
                        Text("1").foregroundStyle(color(5)).font(.system(size:11))
                        Text("晴天").foregroundStyle(color(3))
                    }.padding(.horizontal,8).padding(.vertical,6).background(color(2),in:RoundedRectangle(cornerRadius:6))
                    Text("2").foregroundStyle(color(4)).font(.system(size:11))
                    Text("青天").foregroundStyle(color(1))
                    Text("3").foregroundStyle(color(4)).font(.system(size:11))
                    Text("青田").foregroundStyle(color(1))
                }.font(.system(size:14)).lineLimit(1).minimumScaleFactor(0.7)
                    .frame(maxWidth:.infinity).frame(height:47).background(color(0),in:RoundedRectangle(cornerRadius:9))
                    .overlay(RoundedRectangle(cornerRadius:9).stroke(Color.gray.opacity(0.14))).contentShape(Rectangle())
            }.buttonStyle(.plain).help("预览"+m.name(id))
            HStack {
                if let link=info?.url,let url=URL(string:link){Link("来源 ↗",destination:url).font(.caption).foregroundStyle(.secondary)}
                Spacer()
                if isActive {
                    Button("正在使用"){m.choose(id)}.buttonStyle(.plain).foregroundStyle(teal).font(.callout.weight(.medium))
                } else {
                    Button("一键切换"){m.fastSwitch(id)}.controlSize(.small).buttonStyle(.borderedProminent).disabled(!m.themeOnly)
                        .help(m.themeOnly ? "立即切换，浅色与深色模式使用同一主题":"请先保存或放弃其他设置")
                }
            }.frame(height:22)
        }.padding(12).background(Color(nsColor:.controlBackgroundColor),in:RoundedRectangle(cornerRadius:15))
            .overlay(RoundedRectangle(cornerRadius:15).stroke(chosen ? teal:.primary.opacity(0.08),lineWidth:chosen ? 2:1))
    }
}
struct Gallery:View {
    @ObservedObject var m:Model
    @State var group="卡通"
    @State var details=false
    var list:[String] {
        if group=="本机" {return m.store.themes.filter{indexByID[$0]==nil}}
        return skins.filter{$0.group==group}.map{$0.id}
    }
    var body:some View {
        VStack(alignment:.leading,spacing:13){
            HStack{
                Text("主题配色").font(.system(size:20,weight:.semibold))
                Spacer()
                Picker("分类",selection:$group) {
                    ForEach(["卡通","柔和","鼠须管","本机"],id:\.self){s in Text(s).tag(s)}
                }.labelsHidden().pickerStyle(.segmented).frame(width:322)
                Button("调色"){details=true}
            }
            HStack(spacing:15){
                VStack(alignment:.leading,spacing:5){
                    Text(m.current==m.theme ? "正在使用":"正在预览").font(.caption).foregroundStyle(.secondary)
                    Text(m.name(m.theme)).font(.headline).lineLimit(1)
                }.frame(width:117,alignment:.leading)
                ScrollView([.horizontal,.vertical]){
                    Demo(m:m).candidates
                }.frame(maxWidth:.infinity).frame(height:88)
                if indexByID[m.theme] != nil {
                    Toggle("图标序号",isOn:$m.badges).toggleStyle(.switch).controlSize(.small).help("给每个候选序号加上此主题的小图标，点击应用后生效")
                }
            }.padding(.horizontal,16).background(teal.opacity(0.09),in:RoundedRectangle(cornerRadius:14))
            HStack {
                Text("点卡片预览，点「一键切换」立即应用到浅色和深色模式。").font(.callout).foregroundStyle(.secondary)
                Spacer()
                Button("配色来源与许可"){if let url=Bundle.main.url(forResource:"Credits",withExtension:"txt"){NSWorkspace.shared.open(url)}}.buttonStyle(.link).font(.callout)
            }
            ScrollView {
                LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:12),count:3),spacing:12) {
                    ForEach(list,id:\.self){id in SkinTile(m:m,id:id)}
                }.padding(3).padding(.trailing,6)
            }.id(group)
        }.sheet(isPresented:$details){
            VStack(alignment:.leading,spacing:12) {
                Text(m.name(m.theme)+" · 调整配色").font(.title3.weight(.medium))
                ForEach(0..<palette.count,id:\.self){i in
                    HStack{
                        Text(palette[i].0);Spacer()
                        ColorPicker(palette[i].0,selection:Binding(get:{m.color(i)},set:{m.set(palette[i].1,encodeColor($0))}),supportsOpacity:false).labelsHidden()
                    }
                }
                Button("完成"){details=false}.keyboardShortcut(.defaultAction)
            }.padding(25).frame(width:320)
        }
    }
}
