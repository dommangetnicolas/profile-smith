import AppKit
import SwiftUI

struct ContentView: View {
    @EnvironmentObject private var store: AppStore

    var body: some View {
        VStack(spacing: 0) {
            HeaderView()
            Divider()
            HStack(alignment: .top, spacing: 0) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        SourceStep()
                        TargetStep()
                        OptionsStep()
                        QuirksNote()
                    }
                    .padding(20)
                }
                .frame(minWidth: 460, maxWidth: .infinity)
                Divider()
                VStack(spacing: 0) {
                    ScrollView {
                        PreviewStep()
                            .padding(20)
                    }
                    Divider()
                    LogView()
                        .frame(minHeight: 170, idealHeight: 220)
                }
                .frame(minWidth: 420, maxWidth: .infinity)
            }
        }
        .frame(minWidth: 940, minHeight: 680)
    }
}

// MARK: - Header

private struct HeaderView: View {
    @EnvironmentObject private var store: AppStore

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Image(systemName: "folder")
                    .foregroundStyle(.secondary)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Edge data folder").font(.caption).foregroundStyle(.secondary)
                    Text(store.userDataURL?.path ?? "Not found")
                        .font(.system(.callout, design: .monospaced))
                        .textSelection(.enabled)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                Spacer()
                if let url = store.userDataURL {
                    Button("Reveal") { store.reveal(url) }
                }
                Button("Choose…") { store.chooseUserDataFolder() }
                Button {
                    store.reload()
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .help("Reload profiles")
            }
            .disabled(store.isCloning)

            EdgeStatusBanner()

            if let error = store.loadError {
                Banner(kind: .error, text: error) {
                    Button("Choose Folder…") { store.chooseUserDataFolder() }
                }
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
    }
}

private struct EdgeStatusBanner: View {
    @EnvironmentObject private var store: AppStore

    var body: some View {
        if store.edgeRunning {
            Banner(kind: .warning, text: "Edge is running. Quit it to clone.") {
                Button {
                    store.quitEdge()
                } label: {
                    if store.quittingEdge {
                        ProgressView().controlSize(.small)
                    } else {
                        Text("Quit Edge")
                    }
                }
                .disabled(store.quittingEdge)
            }
        } else if store.userDataURL != nil {
            Label("Edge is closed", systemImage: "checkmark.circle.fill")
                .font(.callout)
                .foregroundStyle(.green)
        }
    }
}

// MARK: - Steps

private struct StepCard<Content: View>: View {
    var number: Int
    var title: String
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Text("\(number)")
                    .font(.system(size: 13, weight: .bold))
                    .frame(width: 24, height: 24)
                    .background(Circle().fill(Color.accentColor.opacity(0.15)))
                    .foregroundStyle(Color.accentColor)
                Text(title).font(.headline)
            }
            content
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 12).fill(Color(nsColor: .controlBackgroundColor)))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color(nsColor: .separatorColor)))
    }
}

private struct SourceStep: View {
    @EnvironmentObject private var store: AppStore

    var body: some View {
        StepCard(number: 1, title: "Source") {
            if store.profiles.isEmpty {
                Text("No profiles.").foregroundStyle(.secondary)
            } else {
                VStack(spacing: 6) {
                    ForEach(store.profiles) { profile in
                        ProfileRow(profile: profile, selected: store.sourceID == profile.id) {
                            store.sourceID = profile.id
                        }
                    }
                }
            }
        }
        .disabled(store.isCloning)
    }
}

private struct TargetStep: View {
    @EnvironmentObject private var store: AppStore

    var body: some View {
        StepCard(number: 2, title: "Target") {
            Picker("", selection: $store.targetMode) {
                ForEach(TargetMode.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            switch store.targetMode {
            case .newProfile:
                VStack(alignment: .leading, spacing: 8) {
                    TextField("Profile name", text: $store.newProfileName)
                        .textFieldStyle(.roundedBorder)
                    if let dir = store.nextDirectoryName, let base = store.userDataURL {
                        PathLine(label: "New folder", path: base.appendingPathComponent(dir).path)
                    }
                }
            case .existingProfile:
                VStack(alignment: .leading, spacing: 8) {
                    if store.targetCandidates.isEmpty {
                        Text("No other profile.")
                            .foregroundStyle(.secondary)
                    } else {
                        VStack(spacing: 6) {
                            ForEach(store.targetCandidates) { profile in
                                ProfileRow(profile: profile, selected: store.existingTargetID == profile.id) {
                                    store.existingTargetID = profile.id
                                }
                            }
                        }
                        Toggle("Rename it", isOn: $store.renameExisting)
                        if store.renameExisting {
                            TextField("New name", text: $store.existingRename)
                                .textFieldStyle(.roundedBorder)
                        }
                        Label("Current contents are backed up first.", systemImage: "archivebox")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
        }
        .disabled(store.isCloning)
    }
}

private struct OptionsStep: View {
    @EnvironmentObject private var store: AppStore

    var body: some View {
        StepCard(number: 3, title: "Leave out") {
            VStack(alignment: .leading, spacing: 10) {
                OptionToggle(isOn: $store.options.excludeCaches, title: "Caches", detail: "Recommended. Edge rebuilds them.")
                OptionToggle(isOn: $store.options.excludeSessions, title: "Open tabs", detail: nil)
                OptionToggle(isOn: $store.options.excludeHistory, title: "History", detail: nil)
            }
        }
        .disabled(store.isCloning)
    }
}

private struct OptionToggle: View {
    @Binding var isOn: Bool
    var title: String
    var detail: String?

    var body: some View {
        Toggle(isOn: $isOn) {
            HStack(spacing: 6) {
                Text(title)
                if let detail { Text(detail).font(.caption).foregroundStyle(.secondary) }
            }
        }
        .toggleStyle(.checkbox)
    }
}

private struct QuirksNote: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            bullet("Some sites may ask you to sign in again.")
            bullet("Same account with Sync on in both? They'll sync into each other.")
            bullet("The source is never changed, and everything is backed up first.")
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 12).fill(Color.secondary.opacity(0.08)))
    }

    private func bullet(_ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text("•")
            Text(text).fixedSize(horizontal: false, vertical: true)
        }
    }
}

// MARK: - Preview & clone

private struct PreviewStep: View {
    @EnvironmentObject private var store: AppStore
    @State private var confirming = false

    var body: some View {
        StepCard(number: 4, title: "Preview & clone") {
            HStack {
                Button {
                    store.makePlan()
                } label: {
                    Label(store.plan == nil ? "Preview" : "Refresh Preview", systemImage: "doc.text.magnifyingglass")
                }
                .disabled(store.previewBlocker != nil || store.isPlanning || store.isCloning)
                if store.isPlanning {
                    ProgressView().controlSize(.small)
                    Text("Measuring…").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
            }
            if let blocker = store.previewBlocker, store.plan == nil {
                Text(blocker).font(.caption).foregroundStyle(.secondary)
            }
            if let error = store.planError {
                Banner(kind: .error, text: error) { EmptyView() }
            }
            if let plan = store.plan {
                PlanSummary(plan: plan)
                Divider()
                Toggle("Dry run", isOn: $store.dryRun)
                    .toggleStyle(.checkbox)
                    .disabled(store.isCloning)
                HStack {
                    if store.isCloning {
                        Button("Cancel", role: .cancel) { store.cancelClone() }
                    } else {
                        Button {
                            if store.dryRun { store.runClone() } else { confirming = true }
                        } label: {
                            Label(store.dryRun ? "Dry Run" : "Clone", systemImage: store.dryRun ? "play" : "square.on.square")
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(store.cloneBlocker != nil)
                    }
                    if let blocker = store.cloneBlocker, !store.isCloning {
                        Text(blocker).font(.caption).foregroundStyle(.orange)
                    }
                    Spacer()
                }
                if let progress = store.progress, store.isCloning {
                    VStack(alignment: .leading, spacing: 4) {
                        ProgressView(value: progress.fraction)
                        Text("\(Format.bytes(progress.copiedBytes)) of \(Format.bytes(progress.totalBytes))  \(progress.currentPath)")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                }
                if let result = store.lastResult, !store.isCloning {
                    ResultSummary(result: result)
                }
            }
        }
        .alert(confirmTitle, isPresented: $confirming) {
            Button("Clone", role: .destructive) { store.runClone() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(confirmMessage)
        }
    }

    private var confirmTitle: String {
        guard let plan = store.plan else { return "Clone?" }
        return "Clone “\(plan.source.displayName)” into \(plan.target.directoryName)?"
    }

    private var confirmMessage: String {
        guard let plan = store.plan else { return "" }
        var text = "\(plan.fileCount) files, \(Format.bytes(plan.totalBytes))."
        if plan.targetBackupURL != nil { text += " The target's current contents are backed up first." }
        return text
    }
}

private struct PlanSummary: View {
    var plan: ClonePlan

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            PathLine(label: "From", path: plan.userDataURL.appendingPathComponent(plan.source.directoryName).path)
            PathLine(label: "To", path: plan.targetURL.path)

            Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 4) {
                row("Name", plan.displayName)
                row("Copy", "\(plan.fileCount) files, \(Format.bytes(plan.totalBytes))")
                if plan.excludedBytes > 0 { row("Skip", Format.bytes(plan.excludedBytes)) }
                if let backup = plan.targetBackupURL { row("Backup", backup.lastPathComponent) }
            }
            .font(.callout)

            if !plan.excludedFound.isEmpty {
                DisclosureGroup("Skipped folders") {
                    VStack(alignment: .leading, spacing: 2) {
                        ForEach(plan.excludedFound, id: \.path) { item in
                            HStack {
                                Text(item.path).font(.system(.caption, design: .monospaced))
                                Spacer()
                                Text(Format.bytes(item.bytes)).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                            }
                        }
                    }
                    .padding(.top, 4)
                }
                .font(.callout)
            }

            ForEach(plan.warnings, id: \.self) { warning in
                Label(warning, systemImage: "exclamationmark.triangle")
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func row(_ label: String, _ value: String) -> some View {
        GridRow {
            Text(label).foregroundStyle(.secondary)
            Text(value).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
        }
    }
}

private struct ResultSummary: View {
    @EnvironmentObject private var store: AppStore
    var result: CloneResult

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if result.dryRun {
                Label("Dry run done. Nothing written.", systemImage: "checkmark.seal")
                    .foregroundStyle(.blue)
            } else {
                Label("Cloned. Open Edge to use it.", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green)
                HStack {
                    Button("Show in Finder") { store.reveal(result.plan.targetURL) }
                    if result.plan.changesLocalState {
                        Button("Show Backup") { store.reveal(result.plan.localStateBackupURL) }
                    }
                }
                .controlSize(.small)
            }
            if !result.skipped.isEmpty {
                DisclosureGroup("\(result.skipped.count) skipped") {
                    VStack(alignment: .leading, spacing: 2) {
                        ForEach(Array(result.skipped.enumerated()), id: \.offset) { _, item in
                            Text("\(item.path): \(item.reason)")
                                .font(.system(.caption, design: .monospaced))
                                .textSelection(.enabled)
                        }
                    }
                }
                .font(.callout)
                .foregroundStyle(.orange)
            }
        }
        .font(.callout)
    }
}

// MARK: - Log

private struct LogView: View {
    @EnvironmentObject private var store: AppStore

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Log").font(.subheadline.weight(.semibold))
                Spacer()
                Button("Copy") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(store.logText, forType: .string)
                }
                .disabled(store.log.isEmpty)
                Button("Clear") { store.clearLog() }
                    .disabled(store.log.isEmpty || store.isCloning)
            }
            .controlSize(.small)
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 3) {
                        if store.log.isEmpty {
                            Text("Nothing yet.")
                                .foregroundStyle(.secondary)
                        }
                        ForEach(store.log) { entry in
                            HStack(alignment: .firstTextBaseline, spacing: 6) {
                                Image(systemName: icon(entry.level))
                                    .foregroundStyle(color(entry.level))
                                    .frame(width: 12)
                                Text(entry.message)
                                    .textSelection(.enabled)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            .id(entry.id)
                        }
                    }
                    .font(.system(.caption, design: .monospaced))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 14)
                    .padding(.bottom, 10)
                }
                .onChange(of: store.log.count) {
                    if let last = store.log.last { proxy.scrollTo(last.id, anchor: .bottom) }
                }
            }
        }
        .background(Color(nsColor: .textBackgroundColor).opacity(0.5))
    }

    private func icon(_ level: LogLevel) -> String {
        switch level {
        case .info: return "circle.fill"
        case .success: return "checkmark.circle.fill"
        case .warning: return "exclamationmark.triangle.fill"
        case .error: return "xmark.octagon.fill"
        }
    }

    private func color(_ level: LogLevel) -> Color {
        switch level {
        case .info: return .secondary.opacity(0.5)
        case .success: return .green
        case .warning: return .orange
        case .error: return .red
        }
    }
}

// MARK: - Shared pieces

struct ProfileRow: View {
    var profile: EdgeProfile
    var selected: Bool
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: selected ? "largecircle.fill.circle" : "circle")
                    .foregroundStyle(selected ? Color.accentColor : .secondary)
                ProfileAvatar(profile: profile)
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 6) {
                        Text(profile.displayName).fontWeight(.medium)
                        Text(profile.directoryName)
                            .font(.caption2.weight(.semibold))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(Capsule().fill(Color.secondary.opacity(0.15)))
                            .foregroundStyle(.secondary)
                    }
                    if let email = profile.email {
                        Text(email).font(.caption).foregroundStyle(.secondary)
                    }
                    Text(profile.path.path)
                        .font(.system(.caption2, design: .monospaced))
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    if !profile.existsOnDisk {
                        Text("Folder missing").font(.caption2).foregroundStyle(.red)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(8)
            .contentShape(Rectangle())
            .background(
                RoundedRectangle(cornerRadius: 8)
                    .fill(selected ? Color.accentColor.opacity(0.10) : Color.clear)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8)
                    .strokeBorder(selected ? Color.accentColor.opacity(0.5) : Color(nsColor: .separatorColor).opacity(0.6))
            )
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([profile.path]) }
                .disabled(!profile.existsOnDisk)
            Button("Copy Path") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(profile.path.path, forType: .string)
            }
        }
    }
}

struct ProfileAvatar: View {
    var profile: EdgeProfile
    var size: CGFloat = 32

    var body: some View {
        Group {
            if let url = profile.pictureURL, let image = NSImage(contentsOf: url) {
                Image(nsImage: image).resizable().scaledToFill()
            } else {
                ZStack {
                    Circle().fill(color.gradient)
                    Text(profile.initials)
                        .font(.system(size: size * 0.38, weight: .semibold))
                        .foregroundStyle(.white)
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
    }

    private var color: Color {
        let palette: [Color] = [.blue, .purple, .pink, .orange, .teal, .indigo, .green, .red]
        let hash = profile.directoryName.unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) & 0xFFFF }
        return palette[hash % palette.count]
    }
}

struct PathLine: View {
    var label: String
    var path: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(label).font(.caption).foregroundStyle(.secondary).frame(width: 70, alignment: .leading)
            Text(path)
                .font(.system(.caption, design: .monospaced))
                .textSelection(.enabled)
                .lineLimit(2)
                .truncationMode(.middle)
        }
    }
}

struct Banner<Actions: View>: View {
    enum Kind { case warning, error }
    var kind: Kind
    var text: String
    @ViewBuilder var actions: Actions

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            Image(systemName: kind == .warning ? "exclamationmark.triangle.fill" : "xmark.octagon.fill")
                .foregroundStyle(tint)
            Text(text).font(.callout).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            actions
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 10).fill(tint.opacity(0.12)))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(tint.opacity(0.35)))
    }

    private var tint: Color { kind == .warning ? .orange : .red }
}
