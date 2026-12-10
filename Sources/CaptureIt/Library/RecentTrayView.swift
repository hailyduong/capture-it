import AppKit
import SwiftUI

struct RecentTrayView: View {
    let store: CaptureStore
    let onCopy: (CaptureDocument) -> Void

    var body: some View {
        VStack(spacing: 0) {
            Divider()
            HStack(spacing: 8) {
                Text("Recent Captures")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .padding(.leading, 12)

                Text("\(store.documents.count)")
                    .font(.caption2.monospacedDigit())
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Color.secondary.opacity(0.15), in: Capsule())

                Spacer()
            }
            .padding(.top, 6)
            .padding(.bottom, 4)

            if store.documents.isEmpty {
                HStack {
                    Spacer()
                    Text("No captures yet — use the Capture menu or ⌘⇧1 to snap a region.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                }
                .frame(height: 76)
            } else {
                ScrollView(.horizontal, showsIndicators: true) {
                    LazyHStack(spacing: 10) {
                        ForEach(store.documents) { doc in
                            TrayThumbnailItem(
                                document: doc,
                                isSelected: store.activeDocument?.id == doc.id,
                                onSelect: {
                                    store.activeDocumentID = doc.id
                                },
                                onCopy: {
                                    onCopy(doc)
                                },
                                onReveal: {
                                    let url = store.fileURL(for: doc.id)
                                    NSWorkspace.shared.activateFileViewerSelecting([url])
                                },
                                onDelete: {
                                    store.deleteDocument(id: doc.id)
                                }
                            )
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.bottom, 8)
                }
                .frame(height: 82)
            }
        }
        .background(Color(nsColor: .windowBackgroundColor))
    }
}

private struct TrayThumbnailItem: View {
    let document: CaptureDocument
    let isSelected: Bool
    let onSelect: () -> Void
    let onCopy: () -> Void
    let onReveal: () -> Void
    let onDelete: () -> Void

    var body: some View {
        Button(action: onSelect) {
            VStack(spacing: 3) {
                Image(decorative: document.baseImage, scale: 1.0)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .frame(width: 96, height: 54)
                    .clipped()
                    .clipShape(RoundedRectangle(cornerRadius: 5))
                    .overlay(
                        RoundedRectangle(cornerRadius: 5)
                            .stroke(isSelected ? Color.accentColor : Color.secondary.opacity(0.3), lineWidth: isSelected ? 2.5 : 1)
                    )

                Text(document.title)
                    .font(.system(size: 10))
                    .lineLimit(1)
                    .foregroundStyle(isSelected ? .primary : .secondary)
                    .frame(width: 96)
            }
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button("Copy Image") { onCopy() }
            Button("Reveal in Finder") { onReveal() }
            Divider()
            Button("Delete", role: .destructive) { onDelete() }
        }
    }
}
