import SwiftUI
import UIKit

/// A document is identified by its local import UUID, not its filename.
/// Closing the drawer releases the reader, page previews and extracted text.
struct DocumentSidebar: View {
    let document: PaperDocument
    @Binding var tab: DocumentTab
    let select: (Int, CGRect?) -> Void
    let close: () -> Void
    @State private var reader: DocumentReader
    @State private var entries = [DocumentEntry]()
    @State private var busy = false
    @State private var failure: String?
    @State private var chosen: String?
    private var token: String { tab.id + (tab == .paragraphs ? String(document.page) : "") }
    init(document: PaperDocument, tab: Binding<DocumentTab>, select: @escaping (Int, CGRect?) -> Void,
         close: @escaping () -> Void) {
        self.document = document
        _tab = tab
        self.select = select
        self.close = close
        _reader = State(initialValue: DocumentReader(url: document.url))
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("PDF 浏览").font(.headline)
                Spacer()
                Text("\(document.page) / \(document.rows.count)").font(.footnote.monospacedDigit())
                    .foregroundStyle(.secondary)
                Button(action: close) { Image(systemName: "xmark").frame(width: 44, height: 44) }
                    .accessibilityLabel("收起 PDF 浏览")
            }.padding(.leading, 16).padding(.trailing, 3).padding(.top, 4)
            Picker("PDF 浏览方式",selection: $tab) {
                ForEach(DocumentTab.allCases) { Text($0.rawValue).tag($0) }
            }.pickerStyle(.segmented).padding(.horizontal, 12).padding(.vertical, 8)
            Divider()
            if tab == .thumbnails {
                thumbnails
            } else if busy {
                ProgressView().frame(maxWidth:.infinity,maxHeight:.infinity)
            } else if entries.isEmpty {
                empty
            } else {
                contents
            }
        }
        .foregroundStyle(Color.ink).background(Color.white).tint(Color.pine)
        .task(id: token) { await load() }
        .onChange(of: document.page) { _, _ in chosen=nil }
    }
    private var thumbnails: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVGrid(columns: [GridItem(.flexible(),spacing:12), GridItem(.flexible())], spacing:14) {
                    ForEach(document.rows.keys.sorted(), id:\.self) { page in
                        Button { select(page,nil) } label: {
                            VStack(spacing:6) {
                                DocumentThumbnail(reader: reader, page:page)
                                    .frame(maxWidth:.infinity).frame(height:144)
                                    .background(Color.mist, in:RoundedRectangle(cornerRadius:7))
                                    .overlay(RoundedRectangle(cornerRadius:7).strokeBorder(
                                        page == document.page ? Color.pine:Color.primary.opacity(0.08),
                                        lineWidth:page == document.page ? 2:0.6))
                                Text("\(page)").monospacedDigit().font(.footnote.weight(.medium))
                                    .foregroundStyle(page == document.page ? Color.pine:.secondary)
                            }.contentShape(Rectangle())
                        }.buttonStyle(.plain).accessibilityLabel("PDF 第 \(page) 页")
                            .accessibilityAddTraits(page == document.page ? .isSelected : []).id(page)
                    }
                }.padding(14)
            }
            .onAppear { proxy.scrollTo(document.page, anchor:.center) }
            .onChange(of:document.page) { _,page in proxy.scrollTo(page,anchor:.center) }
        }
    }
    private var empty: some View {
        VStack(spacing:12) {
            Image(systemName:tab == .chapters ? "list.bullet.rectangle":"text.alignleft")
                .font(.system(size:24)).foregroundStyle(.secondary)
            Text(failure ?? (tab == .chapters ? "这份 PDF 没有可用目录":"这一页没有可提取的正文"))
                .font(.subheadline).multilineTextAlignment(.center).fixedSize(horizontal:false,vertical:true)
            Button("查看缩略图") { tab = .thumbnails }.frame(minHeight:44).foregroundStyle(Color.pine)
        }.padding(20).frame(maxWidth:.infinity,maxHeight:.infinity)
    }
    private var contents: some View {
        ScrollView {
            LazyVStack(alignment:.leading,spacing:3) {
                if tab == .paragraphs {
                    Text("第 \(document.page) 页").font(.footnote).foregroundStyle(.secondary)
                        .padding(.horizontal,12).padding(.top,6)
                }
                ForEach(entries) { entry in
                    let active = chosen == entry.id || (chosen == nil && tab == .chapters && entry.page == document.page)
                    Button {
                        chosen = entry.id
                        select(entry.page,entry.area)
                    } label: {
                        HStack(alignment:.firstTextBaseline,spacing:10) {
                            Text(entry.title).font(tab == .chapters && entry.depth == 0 ?
                                .subheadline.weight(.semibold):.subheadline)
                                .multilineTextAlignment(.leading).lineLimit(tab == .chapters ? 3 : 5)
                                .padding(.leading,CGFloat(min(entry.depth,4))*10)
                            Spacer(minLength:2)
                            if tab == .chapters {
                                Text("\(entry.page)").font(.footnote.monospacedDigit()).foregroundStyle(.secondary)
                            }
                        }.padding(.horizontal,11).padding(.vertical,10).frame(minHeight:44)
                            .foregroundStyle(active ? Color.pine:Color.ink)
                            .background(active ? Color.pine.opacity(0.09):.clear,in:RoundedRectangle(cornerRadius:8))
                            .contentShape(Rectangle())
                    }.buttonStyle(.plain).accessibilityAddTraits(active ? .isSelected:[])
                    if tab == .paragraphs { Divider().padding(.horizontal,10) }
                }
            }.padding(8)
        }.id(token)
    }
    @MainActor private func load() async {
        entries=[];failure=nil;chosen=nil
        guard tab != .thumbnails else {busy=false;return}
        busy=true
        do {
            let items: [DocumentEntry]
            if tab == .chapters { items = try await reader.chapters() }
            else { items = try await reader.paragraphs(on:document.page) }
            try Task.checkCancellation()
            entries=items.filter { document.rows[$0.page] != nil }
        } catch {
            if Task.isCancelled {return}
            failure=error.localizedDescription
        }
        busy=false
    }
}

private struct DocumentThumbnail: View {
    let reader: DocumentReader
    let page: Int
    @State private var preview: UIImage?
    @State private var unavailable = false
    var body: some View {
        ZStack {
            if let preview {
                Image(uiImage:preview).resizable().scaledToFit().padding(4)
            } else if unavailable {
                Image(systemName:"doc").foregroundStyle(.secondary)
            } else { ProgressView().controlSize(.small) }
        }.task(id:page) {
            guard preview == nil else {return}
            do {
                let bytes=try await reader.thumbnail(on:page,width:270)
                try Task.checkCancellation()
                preview=UIImage(data:bytes)
                unavailable=preview==nil
            } catch { if !Task.isCancelled {unavailable=true} }
        }.onDisappear {preview=nil}
    }
}
