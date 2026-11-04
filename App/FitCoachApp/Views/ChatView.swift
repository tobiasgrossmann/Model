import SwiftUI

struct ChatView: View {
    @EnvironmentObject var vm: ChatViewModel
    @EnvironmentObject var downloader: ModelDownloader

    private var modelReady: Bool {
        downloader.state == .ready
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 12) {
                            ForEach(vm.messages) { msg in
                                MessageBubble(message: msg) {
                                    vm.selectedReference = $0
                                }
                            }
                            if vm.isLoading {
                                LiveBubble(
                                    status: vm.liveStatus,
                                    thinking: vm.liveThinking,
                                    answer: vm.liveAnswer
                                )
                                .id("live")
                            }
                        }
                        .padding()
                    }
                    .onChange(of: vm.messages.count) { _, _ in
                        if let lastId = vm.messages.last?.id {
                            withAnimation {
                                proxy.scrollTo(lastId, anchor: .bottom)
                            }
                        }
                    }
                    .onChange(of: vm.liveAnswer) { _, _ in
                        proxy.scrollTo("live", anchor: .bottom)
                    }
                    .onChange(of: vm.liveThinking) { _, _ in
                        proxy.scrollTo("live", anchor: .bottom)
                    }
                    .onChange(of: vm.isLoading) { _, loading in
                        if loading {
                            proxy.scrollTo("live", anchor: .bottom)
                        }
                    }
                }

                if !modelReady {
                    ModelDownloadGate()
                }

                HStack(spacing: 8) {
                    TextField("Ask about training, nutrition, recovery...", text: $vm.input, axis: .vertical)
                        .lineLimit(1...4)
                        .textFieldStyle(.roundedBorder)
                        .textInputAutocapitalization(.sentences)
                        .autocorrectionDisabled(false)
                        .disabled(!modelReady)

                    Button("Send") {
                        vm.send()
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(!modelReady || vm.input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                .padding()
                .background(.thinMaterial)
            }
            .navigationTitle("FitCoach")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    LogoBadge()
                }
            }
            .sheet(item: $vm.selectedReference) { _ in
                DocumentViewer(
                    title: vm.selectedReference?.title ?? "Reference",
                    markdown: vm.markdownForSelectedReference()
                )
            }
        }
    }
}

/// Shown while the on-device model is still being downloaded (or when the
/// download failed). The chat input stays disabled until the model is ready.
private struct ModelDownloadGate: View {
    @EnvironmentObject var downloader: ModelDownloader

    var body: some View {
        VStack(spacing: 10) {
            switch downloader.state {
            case .downloading:
                ProgressView()
                Text("Downloading local model… \(Int(downloader.progress * 100))%")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                if downloader.totalBytes > 0 {
                    ProgressView(value: downloader.progress)
                        .tint(.orange)
                }
                Text("Free space: \(downloader.freeSpaceText)")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                Text("Estimated model size: ~\(downloader.requiredSpaceText)")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            case .failed(let message):
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                Text("Model download failed")
                    .font(.footnote.weight(.semibold))
                Text(message)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                if downloader.canResume {
                    Text("A partial download was saved and will resume automatically.")
                        .font(.caption2)
                        .foregroundStyle(.orange)
                }
                if let retryStatus = downloader.retryStatusText {
                    Text(retryStatus)
                        .font(.caption2)
                        .foregroundStyle(.orange)
                }
                if downloader.updateAvailable {
                    Text("A newer model version is available.")
                        .font(.caption2)
                        .foregroundStyle(.orange)
                }
                Text("Free space: \(downloader.freeSpaceText)")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                if downloader.updateAvailable {
                    HStack(spacing: 8) {
                        Button("Update now") {
                            downloader.updateNow()
                        }
                        .buttonStyle(.borderedProminent)

                        Button("Keep current") {
                            downloader.keepCurrentModel()
                        }
                        .buttonStyle(.bordered)
                    }
                }
            case .idle:
                ProgressView()
                Text("Preparing local model…")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            case .ready:
                EmptyView()
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
        .padding(.horizontal)
        .background(.orange.opacity(0.08), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .padding(.horizontal)
        .padding(.bottom, 8)
    }
}

private struct MessageBubble: View {
    let message: ChatMessage
    let onOpenRef: (ChatReference) -> Void

    var body: some View {
        VStack(alignment: message.role == .user ? .trailing : .leading, spacing: 8) {
            HStack {
                if message.role == .user { Spacer() }
                VStack(alignment: .leading, spacing: 8) {
                    if let thinking = message.thinking, !thinking.isEmpty {
                        DisclosureGroup("Show reasoning") {
                            Text(thinking)
                                .font(.footnote)
                                .italic()
                                .foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .font(.footnote)
                    }
                    Text(message.content)
                }
                .padding(12)
                .background(message.role == .user ? Color.accentColor : Color.gray.opacity(0.15))
                .foregroundStyle(message.role == .user ? .white : .primary)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                if message.role != .user { Spacer() }
            }

            if !message.references.isEmpty && message.role == .assistant {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(message.references, id: \.self) { ref in
                            Button(ref.fileName) {
                                onOpenRef(ref)
                            }
                            .buttonStyle(.bordered)
                            .font(.caption)
                        }
                    }
                }
            }
        }
        .id(message.id)
    }
}

private struct LiveBubble: View {
    let status: String
    let thinking: String
    let answer: String

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    ProgressView()
                    Text(status.isEmpty ? "Working…" : status)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                if !thinking.isEmpty {
                    Text(thinking)
                        .font(.footnote)
                        .italic()
                        .foregroundStyle(.secondary)
                }
                if !answer.isEmpty {
                    Text(answer)
                }
            }
            .padding(12)
            .background(Color.gray.opacity(0.15))
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            Spacer()
        }
    }
}

private struct LogoBadge: View {
    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "bolt.heart.fill")
                .foregroundStyle(.orange)
        }
    }
}
