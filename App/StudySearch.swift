import SwiftUI

struct StudySearch: View {
    let prompt: String
    @Binding var query: String

    var body: some View {
        HStack(spacing:9) {
            Image(systemName:"magnifyingglass").foregroundStyle(Ink.secondaryText)
            TextField(prompt,text:$query).textInputAutocapitalization(.never)
                .autocorrectionDisabled().submitLabel(.search)
                .accessibilityIdentifier("search.input")
            if !query.isEmpty {
                Button { query = "" } label: {
                    Image(systemName:"xmark.circle.fill").foregroundStyle(Ink.secondaryText).frame(width:38,height:44)
                }.accessibilityLabel("清除搜索").accessibilityIdentifier("search.clear")
            }
        }.padding(.leading,14).padding(.trailing,4).frame(minHeight:46)
            .background(Ink.surface,in:RoundedRectangle(cornerRadius:14))
    }
}

struct NoMatches: View {
    @Binding var query: String

    var body: some View {
        VStack(spacing:6) {
            Text("没有匹配的结果").font(.headline).accessibilityIdentifier("search.empty")
            Button("显示全部") { query = "" }.frame(minHeight:44)
                .accessibilityIdentifier("search.reset")
        }.frame(maxWidth:.infinity).padding(.vertical,20)
    }
}
