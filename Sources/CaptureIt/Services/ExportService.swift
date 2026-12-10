import AppKit
import ImageIO
import UniformTypeIdentifiers

public enum ExportFormat: String, CaseIterable, Sendable {
    case jpeg
    case png
    case heic

    public var displayName: String {
        switch self {
        case .jpeg: return "JPEG"
        case .png: return "PNG"
        case .heic: return "HEIC"
        }
    }

    public var utType: UTType {
        switch self {
        case .jpeg: return .jpeg
        case .png: return .png
        case .heic: return .heic
        }
    }

    public var fileExtension: String {
        switch self {
        case .jpeg: return "jpg"
        case .png: return "png"
        case .heic: return "heic"
        }
    }

    public static func from(fileExtension ext: String) -> ExportFormat? {
        switch ext.lowercased() {
        case "jpg", "jpeg":
            return .jpeg
        case "png":
            return .png
        case "heic", "heif":
            return .heic
        default:
            return nil
        }
    }
}

@MainActor
public enum ExportService {
    public static func renderImage(for document: CaptureDocument) -> CGImage? {
        AnnotationRenderer.renderFlattened(
            baseImage: document.baseImage,
            annotations: document.annotations,
            effects: document.effects
        )
    }

    @discardableResult
    public static func copyToClipboard(document: CaptureDocument, pasteboard: NSPasteboard = .general) -> Bool {
        guard let cgImage = renderImage(for: document) else { return false }
        return copyToClipboard(cgImage: cgImage, pasteboard: pasteboard)
    }

    @discardableResult
    public static func copyToClipboard(cgImage: CGImage, pasteboard: NSPasteboard = .general) -> Bool {
        guard let jpegData = encode(cgImage, format: .jpeg) else { return false }

        pasteboard.clearContents()
        return pasteboard.setData(jpegData, forType: NSPasteboard.PasteboardType(UTType.jpeg.identifier))
    }

    public static func encode(_ cgImage: CGImage, format: ExportFormat, jpegQuality: Double = 0.89) -> Data? {
        let clampedQuality = min(max(jpegQuality, 0.0), 1.0)
        switch format {
        case .png:
            let rep = NSBitmapImageRep(cgImage: cgImage)
            return rep.representation(using: .png, properties: [:])
        case .jpeg:
            let rep = NSBitmapImageRep(cgImage: cgImage)
            return rep.representation(using: .jpeg, properties: [.compressionFactor: clampedQuality])
        case .heic:
            return encodeWithImageIO(cgImage, utType: .heic, quality: clampedQuality)
        }
    }

    private static func encodeWithImageIO(_ cgImage: CGImage, utType: UTType, quality: Double? = nil) -> Data? {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(
            data as CFMutableData,
            utType.identifier as CFString,
            1,
            nil
        ) else {
            return nil
        }

        var properties: [CFString: Any] = [:]
        if let quality {
            properties[kCGImageDestinationLossyCompressionQuality] = quality
        }
        CGImageDestinationAddImage(destination, cgImage, properties as CFDictionary)
        guard CGImageDestinationFinalize(destination) else {
            return nil
        }
        return data as Data
    }

    public static func saveWithPanel(document: CaptureDocument, defaultFormat: ExportFormat = .jpeg) {
        guard let cgImage = renderImage(for: document) else { return }

        let panel = NSSavePanel()
        panel.allowedContentTypes = [defaultFormat.utType]
        panel.canCreateDirectories = true
        panel.isExtensionHidden = false
        panel.nameFieldStringValue = "\(sanitizedFilename(document.title)).\(defaultFormat.fileExtension)"

        let formatController = SavePanelFormatController(panel: panel, initialFormat: defaultFormat)
        panel.accessoryView = formatController.accessoryView

        if panel.runModal() == .OK, let url = panel.url {
            let format = ExportFormat.from(fileExtension: url.pathExtension) ?? formatController.selectedFormat
            guard let data = encode(cgImage, format: format) else {
                presentSaveError(message: "Failed to encode image as \(format.displayName).")
                return
            }
            do {
                try data.write(to: url, options: .atomic)
            } catch {
                presentSaveError(message: error.localizedDescription)
            }
        }
    }

    private static func presentSaveError(message: String) {
        let alert = NSAlert()
        alert.messageText = "Save Failed"
        alert.informativeText = message
        alert.alertStyle = .warning
        alert.addButton(withTitle: "OK")
        alert.runModal()
    }

    @discardableResult
    public static func quickSaveToDesktop(document: CaptureDocument) -> URL? {
        guard let cgImage = renderImage(for: document),
              let data = encode(cgImage, format: .png),
              let desktop = FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask).first else {
            return nil
        }
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd 'at' HH.mm.ss"
        let filename = "Capture It \(formatter.string(from: Date())).png"
        let url = desktop.appendingPathComponent(filename)
        do {
            try data.write(to: url, options: .atomic)
            return url
        } catch {
            return nil
        }
    }

    private static func sanitizedFilename(_ name: String) -> String {
        let invalid = CharacterSet(charactersIn: "/:\\?%*|\"<>")
        let cleaned = name.components(separatedBy: invalid).joined(separator: "-")
        return cleaned.isEmpty ? "Capture" : cleaned
    }
}

@MainActor
private final class SavePanelFormatController: NSObject {
    private weak var panel: NSSavePanel?
    private(set) var selectedFormat: ExportFormat
    private let popupButton: NSPopUpButton
    let accessoryView: NSView

    init(panel: NSSavePanel, initialFormat: ExportFormat) {
        self.panel = panel
        self.selectedFormat = initialFormat
        self.popupButton = NSPopUpButton(frame: .zero, pullsDown: false)

        let label = NSTextField(labelWithString: "Format:")
        label.font = NSFont.systemFont(ofSize: NSFont.systemFontSize)

        for format in ExportFormat.allCases {
            popupButton.addItem(withTitle: format.displayName)
        }
        if let initialIndex = ExportFormat.allCases.firstIndex(of: initialFormat) {
            popupButton.selectItem(at: initialIndex)
        }

        let stack = NSStackView(views: [label, popupButton])
        stack.orientation = .horizontal
        stack.alignment = .centerY
        stack.spacing = 8
        stack.edgeInsets = NSEdgeInsets(top: 10, left: 16, bottom: 10, right: 16)
        stack.frame = NSRect(origin: .zero, size: stack.fittingSize)
        self.accessoryView = stack

        super.init()

        popupButton.target = self
        popupButton.action = #selector(formatDidChange(_:))
    }

    @objc private func formatDidChange(_ sender: NSPopUpButton) {
        let index = sender.indexOfSelectedItem
        guard ExportFormat.allCases.indices.contains(index) else { return }
        let format = ExportFormat.allCases[index]
        selectedFormat = format

        guard let panel else { return }
        panel.allowedContentTypes = [format.utType]
        let currentName = panel.nameFieldStringValue
        let baseName = (currentName as NSString).deletingPathExtension
        let safeBase = baseName.isEmpty ? "Capture" : baseName
        panel.nameFieldStringValue = "\(safeBase).\(format.fileExtension)"
    }
}
