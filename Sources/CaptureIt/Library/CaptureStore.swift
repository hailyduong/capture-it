import AppKit
import CoreGraphics
import Foundation
import Observation

@MainActor
@Observable
public final class CaptureStore {
    private struct StoredMetadata: Codable {
        let id: UUID
        let createdAt: Date
        let title: String
        let annotations: [Annotation]
        let effects: ImageEffects?
    }

    public private(set) var documents: [CaptureDocument] = []
    public var activeDocumentID: UUID?

    private let storageDirectory: URL

    public init(storageDirectory: URL? = nil) {
        if let storageDirectory {
            self.storageDirectory = storageDirectory
        } else {
            let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
            self.storageDirectory = appSupport.appendingPathComponent("CaptureIt/Captures", isDirectory: true)
        }
        try? FileManager.default.createDirectory(at: self.storageDirectory, withIntermediateDirectories: true)
        loadFromDisk()
    }

    public var activeDocument: CaptureDocument? {
        guard let id = activeDocumentID else { return documents.first }
        return documents.first { $0.id == id } ?? documents.first
    }

    @discardableResult
    public func addCapture(image: CGImage, title: String = "Capture") -> CaptureDocument {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss"
        let stampedTitle = "\(title) \(formatter.string(from: Date()))"
        let doc = CaptureDocument(title: stampedTitle, baseImage: image)
        documents.insert(doc, at: 0)
        activeDocumentID = doc.id
        persist(document: doc)
        trimIfNeeded()
        return doc
    }

    public func persist(document: CaptureDocument) {
        let docDir = storageDirectory.appendingPathComponent(document.id.uuidString, isDirectory: true)
        try? FileManager.default.createDirectory(at: docDir, withIntermediateDirectories: true)

        let imageURL = docDir.appendingPathComponent("base.png")
        let rep = NSBitmapImageRep(cgImage: document.baseImage)
        if let pngData = rep.representation(using: .png, properties: [:]) {
            try? pngData.write(to: imageURL, options: .atomic)
        }

        let meta = StoredMetadata(
            id: document.id,
            createdAt: document.createdAt,
            title: document.title,
            annotations: document.annotations,
            effects: document.effects
        )
        let metaURL = docDir.appendingPathComponent("metadata.json")
        if let jsonData = try? JSONEncoder().encode(meta) {
            try? jsonData.write(to: metaURL, options: .atomic)
        }
    }

    public func deleteDocument(id: UUID) {
        documents.removeAll { $0.id == id }
        let docDir = storageDirectory.appendingPathComponent(id.uuidString, isDirectory: true)
        try? FileManager.default.removeItem(at: docDir)
        if activeDocumentID == id {
            activeDocumentID = documents.first?.id
        }
    }

    public func fileURL(for id: UUID) -> URL {
        storageDirectory.appendingPathComponent(id.uuidString, isDirectory: true).appendingPathComponent("base.png")
    }

    private func loadFromDisk() {
        guard let entries = try? FileManager.default.contentsOfDirectory(
            at: storageDirectory,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: .skipsHiddenFiles
        ) else { return }

        var loaded: [CaptureDocument] = []
        for entry in entries {
            let metaURL = entry.appendingPathComponent("metadata.json")
            let imageURL = entry.appendingPathComponent("base.png")
            guard let metaData = try? Data(contentsOf: metaURL),
                  let meta = try? JSONDecoder().decode(StoredMetadata.self, from: metaData),
                  let nsImage = NSImage(contentsOf: imageURL),
                  let cgImage = nsImage.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
                continue
            }
            let doc = CaptureDocument(
                id: meta.id,
                createdAt: meta.createdAt,
                title: meta.title,
                baseImage: cgImage,
                annotations: meta.annotations,
                effects: meta.effects ?? ImageEffects()
            )
            loaded.append(doc)
        }

        documents = loaded.sorted { $0.createdAt > $1.createdAt }
        activeDocumentID = documents.first?.id
    }

    private func trimIfNeeded(maxCount: Int = 30) {
        while documents.count > maxCount {
            let removed = documents.removeLast()
            let docDir = storageDirectory.appendingPathComponent(removed.id.uuidString, isDirectory: true)
            try? FileManager.default.removeItem(at: docDir)
        }
    }
}
