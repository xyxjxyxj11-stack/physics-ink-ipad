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
    @State private var query = ""
    @State private var includeScans = false
    @State private var scanPage: Int?
    @State private var scanAttempt = 0
    @State private var progress = DocumentSearchBatch()
    @State private var cursor = DocumentSearchBatch.Cursor()
    @State private var stopped = false
    @FocusState private var editing: Bool

    private var keyword: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var searching: Bool { !keyword.isEmpty }
    private struct Load: Hashable {
        let tab: String
        let page: Int
        let query: String
        let scan: Bool
        let attempt: Int
        let cursor: DocumentSearchBatch.Cursor
        let stopped: Bool
    }
    private var token: Load {
        Load(tab: tab.id, page: !searching && tab == .paragraphs ? document.page : 0,
             query: keyword, scan: searching ? includeScans : scanPage == document.page,
             attempt: scanAttempt, cursor: cursor, stopped: stopped)
    }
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
                Text(document.title).font(.headline).lineLimit(1).truncationMode(.middle).accessibilityLabel("PDF 浏览，"+document.title)
                Spacer()
                Text("\(document.page) / \(document.rows.count)").font(.footnote.monospacedDigit())
                    .foregroundStyle(.secondary)
                Button(action: close) { Image(systemName: "xmark").frame(width: 44, height: 44) }
                    .accessibilityLabel("收起 PDF 浏览")
            }.padding(.leading, 16).padding(.trailing, 3).padding(.top, 4)
            searchField
            if searching {
                searchProgress
            } else {
                Picker("PDF 浏览方式",selection: $tab) {
                    ForEach(DocumentTab.allCases) { Text($0.rawValue).tag($0) }
                }.pickerStyle(.segmented).padding(.horizontal, 12).padding(.vertical, 8)
            }
            Divider()
            if !searching && tab == .thumbnails {
                thumbnails
            } else if busy && entries.isEmpty {
                VStack(spacing: 10) {
                    ProgressView()
                    if !searching, scanPage != nil {
                        Text("正在本机识别").font(.footnote).foregroundStyle(.secondary)
                        Button("取消", action: stop).frame(minHeight: 44)
                    }
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if entries.isEmpty {
                empty
            } else {
                contents
            }
        }
        .foregroundStyle(Color.ink).background(Color.white).tint(Color.pine)
        .task(id: token) { await load(token) }
        .onChange(of: document.page) { _, _ in
            if !searching { chosen = nil; scanPage = nil; stopped = false }
        }
        .onChange(of: tab) { _, _ in scanPage = nil; stopped = false; editing = false }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didReceiveMemoryWarningNotification)) { _ in
            if busy { stop() }
            Task { await reader.releaseCaches() }
        }
    }

    private var searchField: some View {
        HStack(spacing: 7) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField("搜索章节和正文", text: Binding(get: { query }, set: { text in
                query = text
                includeScans = false
                scanPage = nil
                stopped = false
                cursor = .init()
            })).textFieldStyle(.plain).focused($editing).submitLabel(.search)
                .textInputAutocapitalization(.never).autocorrectionDisabled()
                .onSubmit { editing = false }
            if !query.isEmpty {
                Button {
                    query = ""
                    editing = false
                    stopped = false
                    cursor = .init()
                    includeScans = false
                } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary).frame(width: 32, height: 36)
                }.accessibilityLabel("清除搜索")
            }
        }.font(.subheadline).padding(.leading, 10).frame(minHeight: 38)
            .background(Color.mist, in: RoundedRectangle(cornerRadius: 11))
            .padding(.horizontal, 12).padding(.top, 2)
    }

    private var searchProgress: some View {
        HStack(spacing: 7) {
            if busy { ProgressView().controlSize(.small) }
            Text(stopped ? "已停止" : (busy ? "已查 \(progress.visited) / \(document.rows.count) 页" :
                (progress.next != nil ? "本批 \(entries.count) 条" : "找到 \(entries.count) 条")))
                .foregroundStyle(.secondary).lineLimit(1).monospacedDigit()
            Spacer(minLength: 2)
            if busy {
                Button("停止", action: stop).frame(minHeight: 44)
            } else if stopped {
                Button("重新搜索") { stopped = false }.frame(minHeight: 44)
            } else if cursor != .init() {
                Button("返回首批") { cursor = .init() }.frame(minHeight: 44)
            }
        }.font(.footnote).padding(.horizontal, 14).frame(minHeight: 40)
    }

    private func stop() {
        stopped = true
        busy = false
    }

    @ViewBuilder private var searchFooter: some View {
        if searching && !busy && !stopped {
            VStack(spacing: 6) {
                if let more = progress.next {
                    Button("下一批结果") { cursor = more }.frame(minHeight: 44)
                }
                if progress.withoutText > 0 && !includeScans {
                    Text("有 \(progress.withoutText) 页没有文字层")
                    Button("在本机识别扫描页并搜索") {
                        includeScans = true
                        cursor = .init()
                        editing = false
                    }.frame(minHeight: 44)
                } else if includeScans && progress.withoutText > 0 {
                    Text("\(progress.withoutText) 页未识别到文字")
                }
                if progress.skipped > 0 { Text("有 \(progress.skipped) 页无法读取，可查看原页") }
            }.font(.footnote).multilineTextAlignment(.center).foregroundStyle(.secondary)
                .tint(Color.pine).padding(.top, 6).frame(maxWidth: .infinity)
        }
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
        ScrollView {
            VStack(spacing: 8) {
                Image(systemName: searching ? "magnifyingglass" : (tab == .chapters ? "list.bullet.rectangle" : "text.alignleft"))
                    .font(.system(size: 24)).foregroundStyle(.secondary)
                Text(emptyMessage).font(.subheadline).multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                if searching {
                    searchFooter
                } else {
                    if tab == .paragraphs {
                        Button {
                            scanPage = document.page
                            scanAttempt += 1
                            stopped = false
                        } label: {
                            Label("在本机识别本页", systemImage: "text.viewfinder")
                        }.frame(minHeight: 44)
                        Text("只读本页，不修改原件").font(.footnote).foregroundStyle(.secondary)
                    }
                    Button("查看缩略图") { tab = .thumbnails }.frame(minHeight: 44).foregroundStyle(Color.pine)
                }
            }.padding(.horizontal, 16).padding(.vertical, 28).frame(maxWidth: .infinity)
        }.scrollDismissesKeyboard(.interactively)
    }
    private var emptyMessage: String {
        if let failure { return failure }
        if stopped { return "已停止" }
        if searching { return "没有匹配的章节或段落" }
        if tab == .chapters { return "这份 PDF 没有可用目录" }
        return scanPage == document.page ? "本页未识别到清晰文字" : "这一页没有可提取的正文"
    }

    private var contents: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 3) {
                if !searching && tab == .paragraphs {
                    Text("第 \(document.page) 页" + (entries.first?.scanned == true ? " · 本机识别" : ""))
                        .font(.footnote).foregroundStyle(.secondary)
                        .padding(.horizontal, 12).padding(.top, 6)
                }
                ForEach(entries) { entry in
                    row(entry)
                    if searching || tab == .paragraphs { Divider().padding(.horizontal, 10) }
                }
                searchFooter
            }.padding(8)
        }.scrollDismissesKeyboard(.interactively).id([keyword, String(cursor.group), String(cursor.entry)])
    }
    private func title(_ entry:DocumentEntry) -> Text {
        guard searching,let hit=entry.highlight else {return Text(entry.title)}
        var line=AttributedString(String(entry.title[..<hit.lowerBound]))
        var word=AttributedString(String(entry.title[hit]))
        word.foregroundColor=Color.ink
        word.backgroundColor=Color(red:1,green:0.915,blue:0.62)
        line.append(word)
        line.append(AttributedString(String(entry.title[hit.upperBound...])))
        return Text(line)
    }
    private func row(_ entry: DocumentEntry) -> some View {
        let chapter = entry.area == nil
        let active = chosen == entry.id || (chosen == nil && !searching && chapter && entry.page == document.page)
        return Button {
            editing = false
            chosen = entry.id
            select(entry.page, entry.area)
        } label: {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                VStack(alignment: .leading, spacing: 5) {
                    if searching {
                        let source = chapter ? "章节" : (entry.scanned ? "本机识别" : "正文")
                        Text("第 \(entry.page) 页 · \(source)").font(.caption).foregroundStyle(.secondary)
                    }
                    title(entry).font(chapter && entry.depth == 0 ? .subheadline.weight(.semibold) : .subheadline)
                        .multilineTextAlignment(.leading).lineLimit(chapter ? 3 : 5)
                        .padding(.leading, searching ? 0 : CGFloat(min(entry.depth,4))*10)
                }
                Spacer(minLength: 2)
                if !searching && chapter {
                    Text("\(entry.page)").font(.footnote.monospacedDigit()).foregroundStyle(.secondary)
                }
            }.padding(.horizontal, 11).padding(.vertical, 10).frame(minHeight: 44)
                .foregroundStyle(active ? Color.pine : Color.ink)
                .background(active ? Color.pine.opacity(0.09) : .clear, in: RoundedRectangle(cornerRadius: 8))
                .contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityAddTraits(active ? .isSelected : [])
    }
    @MainActor private func load(_ key: Load) async {
        guard !Task.isCancelled, !key.stopped, key == token else { return }
        entries = []
        failure = nil
        chosen = nil
        progress = .init()
        guard !key.query.isEmpty || tab != .thumbnails else { busy = false; return }
        busy = true
        do {
            if !key.query.isEmpty {
                try await Task.sleep(nanoseconds: 250_000_000)
                try await reader.search(key.query, pages: document.rows.keys.sorted(), includeScans: key.scan,
                                        from: key.cursor) { batch in
                    guard !Task.isCancelled, token == key else { return }
                    entries.append(contentsOf: batch.hits)
                    progress = batch
                }
            } else {
                let items: [DocumentEntry]
                if tab == .chapters { items = try await reader.chapters() }
                else if key.scan { items = try await reader.scan(page: key.page) }
                else { items = try await reader.paragraphs(on: key.page) }
                try Task.checkCancellation()
                guard token == key else { return }
                entries = items.filter { document.rows[$0.page] != nil }
            }
        } catch {
            guard !Task.isCancelled, token == key else { return }
            failure = error.localizedDescription
        }
        if !Task.isCancelled && token == key { busy = false }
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
