import SwiftUI

struct ChatView: View {
    @EnvironmentObject var vm: ChatViewModel
    @EnvironmentObject var downloader: ModelDownloader
    @EnvironmentObject var lang: LanguageSettings

    @State private var confirmNewChat = false

    private var modelReady: Bool {
        downloader.state == .ready
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 12) {
                            if vm.messages.isEmpty {
                                WelcomeHeader(enabled: modelReady && !vm.isLoading) { example in
                                    vm.input = example
                                    vm.send()
                                }
                            }
                            ForEach(vm.messages) { msg in
                                MessageBubble(message: msg) {
                                    vm.selectedReference = $0
                                }
                            }
                            if vm.isLoading {
                                LiveBubble(
                                    status: vm.liveStatus.isEmpty ? lang.t(.statusWorking) : vm.liveStatus,
                                    thinking: vm.liveThinking,
                                    answer: vm.liveAnswer
                                )
                                .id("live")
                            }
                        }
                        .padding()
                    }
                    .scrollDismissesKeyboard(.interactively)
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
                    TextField(lang.t(.chatPlaceholder), text: $vm.input, axis: .vertical)
                        .lineLimit(1...4)
                        .textFieldStyle(.roundedBorder)
                        .textInputAutocapitalization(.sentences)
                        .autocorrectionDisabled(false)
                        .disabled(!modelReady)

                    Button(lang.t(.chatSend)) {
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
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        confirmNewChat = true
                    } label: {
                        Label(lang.t(.chatNewChat), systemImage: "square.and.pencil")
                    }
                    .disabled(vm.messages.isEmpty || vm.isLoading)
                }
            }
            .confirmationDialog(
                lang.t(.chatNewChatTitle),
                isPresented: $confirmNewChat,
                titleVisibility: .visible
            ) {
                Button(lang.t(.chatNewChat), role: .destructive) {
                    vm.newChat()
                }
                Button(lang.t(.cancel), role: .cancel) {}
            } message: {
                Text(lang.t(.chatNewChatMessage))
            }
            .sheet(item: $vm.selectedReference) { _ in
                DocumentViewer(
                    title: vm.selectedReference?.title ?? lang.t(.referenceFallbackTitle),
                    markdown: vm.markdownForSelectedReference()
                )
            }
        }
    }
}

/// Welcome text and example questions, shown while the chat is empty. They
/// are not chat messages and never reach the model.
private struct WelcomeHeader: View {
    @EnvironmentObject var lang: LanguageSettings
    let enabled: Bool
    let onPick: (String) -> Void

    private let exampleKeys: [L10n.Key] = [.chatExample1, .chatExample2, .chatExample3]

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text(lang.t(.chatWelcome))
                    .padding(12)
                    .background(Color.gray.opacity(0.15))
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                Spacer(minLength: 0)
            }

            VStack(alignment: .leading, spacing: 8) {
                Text(lang.t(.chatExamplesTitle))
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.secondary)
                ForEach(exampleKeys, id: \.self) { key in
                    let example = lang.t(key)
                    Button {
                        onPick(example)
                    } label: {
                        Text(example)
                            .font(.subheadline)
                            .multilineTextAlignment(.leading)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(12)
                            .background(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .stroke(Color.accentColor.opacity(0.4), lineWidth: 1)
                            )
                    }
                    .buttonStyle(.plain)
                    .disabled(!enabled)
                }
            }
        }
    }
}

/// Shown while the on-device model is still being downloaded (or when the
/// download failed). The chat input stays disabled until the model is ready.
private struct ModelDownloadGate: View {
    @EnvironmentObject var downloader: ModelDownloader
    @EnvironmentObject var lang: LanguageSettings

    var body: some View {
        VStack(spacing: 10) {
            switch downloader.state {
            case .downloading:
                ProgressView()
                Text(lang.t(.dlDownloading, Int(downloader.progress * 100)))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                if downloader.totalBytes > 0 {
                    ProgressView(value: downloader.progress)
                        .tint(.orange)
                }
                Text(lang.t(.dlFreeSpace, downloader.freeSpaceText))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                Text(lang.t(.dlEstimatedSize, downloader.requiredSpaceText))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            case .failed(let message):
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                Text(lang.t(.dlFailedTitle))
                    .font(.footnote.weight(.semibold))
                Text(message)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                if downloader.canResume {
                    Text(lang.t(.dlPartialResume))
                        .font(.caption2)
                        .foregroundStyle(.orange)
                }
                if let retryStatus = downloader.retryStatusText {
                    Text(retryStatus)
                        .font(.caption2)
                        .foregroundStyle(.orange)
                }
                if downloader.updateAvailable {
                    Text(lang.t(.dlUpdateAvailable))
                        .font(.caption2)
                        .foregroundStyle(.orange)
                }
                Text(lang.t(.dlFreeSpace, downloader.freeSpaceText))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                if downloader.updateAvailable {
                    HStack(spacing: 8) {
                        Button(lang.t(.dlUpdateNow)) {
                            downloader.updateNow()
                        }
                        .buttonStyle(.borderedProminent)

                        Button(lang.t(.dlKeepCurrent)) {
                            downloader.keepCurrentModel()
                        }
                        .buttonStyle(.bordered)
                    }
                }
            case .idle:
                ProgressView()
                Text(lang.t(.dlPreparing))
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

/// Inline markdown (bold, italic, code, links) with line breaks preserved.
/// Falls back to plain text when parsing fails.
private func markdownText(_ source: String) -> Text {
    var options = AttributedString.MarkdownParsingOptions()
    options.interpretedSyntax = .inlineOnlyPreservingWhitespace
    if let attributed = try? AttributedString(markdown: source, options: options) {
        return Text(attributed)
    }
    return Text(source)
}

private struct MessageBubble: View {
    @EnvironmentObject var lang: LanguageSettings
    let message: ChatMessage
    let onOpenRef: (ChatReference) -> Void

    var body: some View {
        VStack(alignment: message.role == .user ? .trailing : .leading, spacing: 8) {
            HStack {
                if message.role == .user { Spacer() }
                VStack(alignment: .leading, spacing: 8) {
                    if let thinking = message.thinking, !thinking.isEmpty {
                        DisclosureGroup(lang.t(.showReasoning)) {
                            Text(thinking)
                                .font(.footnote)
                                .italic()
                                .foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .font(.footnote)
                    }
                    if message.role == .user {
                        Text(message.content)
                    } else {
                        markdownText(message.content)
                    }
                }
                .textSelection(.enabled)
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
                    Text(status)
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
