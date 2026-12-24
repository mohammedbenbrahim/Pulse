import SwiftUI

struct ClipboardPickerView: View {
    @ObservedObject var service: ClipboardHistoryService
    let close: () -> Void

    private var filtered: [String] {
        guard !service.searchQuery.isEmpty else { return service.entries }
        return service.entries.filter { $0.localizedCaseInsensitiveContains(service.searchQuery) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("Clipboard History", systemImage: "doc.on.clipboard")
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                Spacer()
                Button("Clear") { service.clear() }.buttonStyle(.plain).foregroundStyle(.white.opacity(0.55))
            }
            HStack(spacing: 7) {
                Image(systemName: "magnifyingglass").foregroundStyle(.white.opacity(0.45))
                TextField("Search", text: Binding(get: { service.searchQuery }, set: { service.searchQuery = $0 })).textFieldStyle(.plain)
            }
            .padding(8)
            .background(Color.black.opacity(0.22), in: Capsule())
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 4) {
                    ForEach(Array(filtered.enumerated()), id: \.offset) { _, value in
                        Button {
                            service.copy(value)
                            close()
                        } label: {
                            Text(value.replacingOccurrences(of: "\n", with: " ↵ "))
                                .lineLimit(2)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(8)
                                .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 8))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .pulseGlass(cornerRadius: 18, interactive: true)
        .preferredColorScheme(.dark)
    }
}
