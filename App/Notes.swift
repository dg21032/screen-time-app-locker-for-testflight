import LockCore
import PDFKit
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers
import Vision

/// Pulls the text out of PDFs, photos and text files. Everything happens on the phone.
enum NotesReader {
    enum Source { case file(URL), photo(Data) }
    /// Reading a scanned page takes about a second.
    private static let maxPages = 150

    static func text(from sources: [Source]) async throws -> String {
        var all: [String] = []
        for source in sources {
            try Task.checkCancellation()
            switch source {
            case .photo(let data): all.append(try photo(data))
            case .file(let url): all.append(try file(url))
            }
        }
        return all.joined(separator: "\n\n")
    }

    private static func file(_ url: URL) throws -> String {
        let opened = url.startAccessingSecurityScopedResource()
        defer { if opened { url.stopAccessingSecurityScopedResource() } }
        let type = UTType(filenameExtension: url.pathExtension) ?? .data
        if type.conforms(to: .pdf) {
            guard let pdf = PDFDocument(url: url), !pdf.isLocked else { throw CocoaError(.fileReadCorruptFile) }
            return try self.pdf(pdf)
        }
        if type.conforms(to: .image) { return try photo(Data(contentsOf: url)) }
        return try String(contentsOf: url, encoding: .utf8)
    }

    static func pdf(_ pdf: PDFDocument) throws -> String {
        try (0..<min(pdf.pageCount, maxPages)).compactMap { pdf.page(at: $0) }.map { page in
            try Task.checkCancellation()
            if let text = page.string, AnswerCheck.words(text).count >= 15 { return text }
            // A scan or a slide that's one big picture.
            return try autoreleasepool {
                let size = page.bounds(for: .cropBox).size, scale = 2200 / max(size.width, size.height, 1)
                let image = page.thumbnail(of: CGSize(width: size.width * scale, height: size.height * scale), for: .cropBox)
                guard let cg = image.cgImage else { return page.string ?? "" }
                let read = try recognize(VNImageRequestHandler(cgImage: cg))
                return read.isEmpty ? page.string ?? "" : read
            }
        }
        .joined(separator: "\n\n")
    }

    /// Vision reads the photo's own rotation from the data.
    static func photo(_ data: Data) throws -> String { try autoreleasepool { try recognize(VNImageRequestHandler(data: data)) } }

    private static func recognize(_ handler: VNImageRequestHandler) throws -> String {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        request.automaticallyDetectsLanguage = true
        try handler.perform([request])
        return (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n")
    }
}

/// Picks files or photos, reads them, asks for a name and saves them as notes.
struct AddNotesButton: View {
    @EnvironmentObject private var model: Model
    var title = "Add notes"
    var prominent = false
    var added: (StudyNotes) -> Void = { _ in }

    @State private var choosing = false
    @State private var files = false
    @State private var photos = false
    @State private var picked: [PhotosPickerItem] = []
    @State private var reading: Task<Void, Never>?
    @State private var text = ""
    @State private var name = ""
    @State private var naming = false
    @State private var problem: String?
    @ObservedObject private var store = Store.shared
    /// Uploads earned with an ad and not used yet.
    @AppStorage("extraUploads") private var extra = 0
    @State private var limited = false
    @State private var watching = false
    @State private var wanted: ProFeature?

    private var uploadsToday: Int { model.notes.uploads(on: Date(), calendar: .current) }
    private var canUpload: Bool { store.plan.canUpload(today: uploadsToday, extra: extra) }

    private func watchAd() {
        (watching, problem) = (true, nil)
        Task {
            do {
                if try await Ads.shared.watch() { extra += 1; choosing = true } else { problem = "The ad closed early, so it didn't count." }
            } catch { problem = "There's no ad to show right now. Try again in a bit." }
            watching = false
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if reading != nil {
                HStack(spacing: 12) {
                    ProgressView()
                    Text("Reading your notes")
                    Spacer(minLength: 0)
                    Button("Cancel") { reading?.cancel(); reading = nil }.fontWeight(.semibold).buttonStyle(Press())
                }
                .padding(.horizontal, 14).frame(minHeight: 54).field()
            } else {
                BigButton(title: watching ? "Loading an ad" : title, icon: "plus", prominent: prominent) { problem = nil; if canUpload { choosing = true } else { limited = true } }
                    .disabled(watching)
                if !store.plan.isPro {
                    let left = max(0, Plan.freeUploads - uploadsToday) + extra
                    Text(left > 0 ? "\(left) upload\(left == 1 ? "" : "s") left today" : "You've used today's \(Plan.freeUploads) uploads.").font(.footnote).foregroundStyle(Theme.dim)
                }
            }
            if let problem { Text(problem).font(.subheadline).foregroundStyle(Theme.signal) }
        }
        .confirmationDialog("You've used today's \(Plan.freeUploads) uploads", isPresented: $limited, titleVisibility: .visible) {
            if Ads.available { Button("Watch an ad for one more", action: watchAd) }
            Button("Get unlimited with Pro") { wanted = .uploads }
        } message: { Text("You get \(Plan.freeUploads) more tomorrow.") }
        .proSheet($wanted)
        .confirmationDialog("Add notes from", isPresented: $choosing) {
            Button("Photos") { photos = true }
            Button("Files") { files = true }
        }
        .fileImporter(isPresented: $files, allowedContentTypes: [.pdf, .image, .plainText], allowsMultipleSelection: true) { result in
            switch result {
            case .success(let urls):
                guard let first = urls.first else { return }
                read(named: first.deletingPathExtension().lastPathComponent) { urls.map(NotesReader.Source.file) }
            case .failure: problem = "That file couldn't be opened."
            }
        }
        .photosPicker(isPresented: $photos, selection: $picked, maxSelectionCount: 30, selectionBehavior: .ordered, matching: .images)
        .onChange(of: picked) {
            guard !picked.isEmpty else { return }
            let items = picked
            picked = []
            read(named: "Notes \(Date().formatted(.dateTime.month(.abbreviated).day()))") {
                var data: [NotesReader.Source] = []
                for item in items { if let d = try await item.loadTransferable(type: Data.self) { data.append(.photo(d)) } }
                return data
            }
        }
        .alert("Name these notes", isPresented: $naming) {
            TextField("Name", text: $name)
            Button("Save", action: save)
            Button("Cancel", role: .cancel) { text = "" }
        } message: { Text("For example, the class and chapter.") }
        .onDisappear { reading?.cancel(); reading = nil }
    }

    private func read(named suggestion: String, _ sources: @escaping () async throws -> [NotesReader.Source]) {
        reading = Task {
            do {
                let sources = try await sources()
                let found = try await Task.detached(priority: .userInitiated) { try await NotesReader.text(from: sources) }.value
                guard !Task.isCancelled else { return }
                reading = nil
                guard AnswerCheck.words(found).count >= StudyNotes.minWords else { throw NotesError.noText }
                (text, name, naming) = (found, suggestion, true)
            } catch {
                guard !Task.isCancelled else { return }
                reading = nil
                problem = (error as? NotesError)?.errorDescription ?? "Those couldn't be read. If it's a PDF with a password, remove it first."
            }
        }
    }

    private func save() {
        let usesExtra = !store.plan.isPro && uploadsToday >= Plan.freeUploads
        do {
            let new = try model.addNotes(name: name, text: text)
            if usesExtra { extra = max(0, extra - 1) }
            added(new)
        } catch { problem = error.localizedDescription }
        text = ""
    }
}

struct NotesRow: View {
    let material: StudyNotes
    var body: some View {
        NavigationLink(value: LearnRoute.topic(material.name)) {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(material.name).fontWeight(.semibold).lineLimit(1)
                    Spacer()
                    Text("\(material.covered) of \(material.parts.count) parts").font(.subheadline).monospacedDigit().foregroundStyle(Theme.dim)
                    Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Theme.dim).accessibilityHidden(true)
                }
                Bar(value: Double(material.covered) / Double(max(1, material.parts.count)))
            }
            .padding(.vertical, 6).contentShape(Rectangle())
        }
        .buttonStyle(Press())
    }
}

/// The text Holdfast read, to study from or to check that it was read right.
struct NotesPage: View {
    @EnvironmentObject private var model: Model
    let name: String
    var body: some View {
        PageBody {
            if let material = model.notes.named(name) {
                ForEach(Array(material.parts.enumerated()), id: \.offset) { i, part in
                    Card(material.parts.count > 1 ? "Part \(i + 1)" : nil) { Text(part).lineSpacing(4).textSelection(.enabled) }
                }
            }
        }
        .navigationTitle(name).navigationBarTitleDisplayMode(.inline)
    }
}

#if DEBUG
/// Runs the reader on a typed page, a scanned page and a photo, so CI can prove it works.
struct NotesReaderCheck: View {
    @State private var result = "Reading"
    var body: some View {
        ScrollView { Text(result).padding().accessibilityIdentifier("result") }
            .task {
                let page = CGRect(x: 0, y: 0, width: 612, height: 792)
                func draw(_ s: String) { (s as NSString).draw(in: page.insetBy(dx: 50, dy: 60), withAttributes: [.font: UIFont.systemFont(ofSize: 22)]) }
                let filler = " A cell stores energy in a molecule called ATP and spends it when it needs to move or grow."
                func image(_ s: String) -> UIImage {
                    UIGraphicsImageRenderer(size: page.size).image { c in UIColor.white.setFill(); c.fill(page); draw(s) }
                }
                let data = UIGraphicsPDFRenderer(bounds: page).pdfData { c in
                    c.beginPage(); draw("TYPED page about mitochondria." + filler)
                    c.beginPage(); image("SCANNED page about ribosomes." + filler).draw(in: page)
                }
                let url = FileManager.default.temporaryDirectory.appendingPathComponent("check.pdf")
                do {
                    try data.write(to: url)
                    result = try await NotesReader.text(from: [.file(url), .photo(image("PHOTO about membranes." + filler).pngData()!)])
                } catch { result = "FAILED \(error)" }
            }
    }
}
#endif
