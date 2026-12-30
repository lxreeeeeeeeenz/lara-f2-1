//
//  LogsView.swift
//  lara
//
//  Created by lunginspector on 5/3/26.
//

import SwiftUI

struct LogsView: View {
    @ObservedObject var logger: Logger

    private let nobullshitkey = "loggernobullshit"

    // Persisted, multi-session log files written by Logger.
    private let logsURL: URL = {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        return docs.appendingPathComponent("lara.log")
    }()
    private let prevLogsURL: URL = {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        return docs.appendingPathComponent("lara-prev.log")
    }()

    // Toggle between the live current-session view (logger.logs, reset each
    // launch) and the full persisted history read from disk (every session
    // since the last rotation / clear). The history mode is what survives a
    // respring, SIGKILL or relaunch.
    private enum Mode: Int { case session, history }
    @State private var mode: Mode = .session
    @State private var historyText: String = ""
    @State private var historyBytes: Int = 0

    // Cap what we render from disk so a multi-megabyte log cannot stall the UI.
    // We show the tail (most recent), which is what matters for diagnosis.
    private let historyTailBytes = 600_000

    var body: some View {
        NavigationStack {
            Group {
                if mode == .history {
                    historyBody
                } else {
                    sessionBody
                }
            }
            .laraScreen()
            .navigationTitle(L("Logs"))
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Picker("", selection: $mode) {
                        Text(L("Session")).tag(Mode.session)
                        Text(L("History")).tag(Mode.history)
                    }
                    .pickerStyle(.segmented)
                    .frame(maxWidth: 240)
                    .onChange(of: mode) { newValue in
                        if newValue == .history { loadHistory() }
                    }
                }
                ToolbarItemGroup(placement: .navigationBarTrailing) {
                    if mode == .history {
                        Button {
                            loadHistory()
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        } label: {
                            Image(systemName: "arrow.clockwise")
                                .foregroundStyle(.primary)
                        }
                        .tint(.primary)
                    }

                    ShareLink(items: shareItems) {
                        Image(systemName: "square.and.arrow.up")
                            .foregroundStyle(.primary)
                    }
                    .tint(.primary)

                    Button {
                        let text = (mode == .history)
                            ? historyText
                            : logger.logs.joined(separator: "\n\n")
                        UIPasteboard.general.string = text
                        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                    } label: {
                        Image(systemName: "doc.on.doc")
                            .foregroundStyle(.primary)
                    }
                    .tint(.primary)

                    Button {
                        globallogger.clear()
                        if mode == .history { loadHistory() }
                    } label: {
                        Image(systemName: "trash")
                            .foregroundStyle(.primary)
                    }
                    .tint(.primary)
                }
            }
        }
    }

    // MARK: - Current session (live, in-memory)

    @ViewBuilder
    private var sessionBody: some View {
        List {
            Section {
                if UserDefaults.standard.bool(forKey: nobullshitkey) {
                    let combined = logger.logs.joined(separator: "\n")
                    Text(combined)
                        .font(.system(size: 13, design: .monospaced))
                        .lineSpacing(1)
                        .onTapGesture {
                            UIPasteboard.general.string = combined
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        }
                } else {
                    ForEach(Array(logger.logs.enumerated()), id: \.offset) { _, log in
                        Text(log)
                            .font(.system(size: 13, design: .monospaced))
                            .lineSpacing(1)
                            .onTapGesture {
                                UIPasteboard.general.string = log
                                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            }
                    }
                }
            }
            .laraCardRow()
        }
    }

    // MARK: - Full history (persisted, all sessions)

    @ViewBuilder
    private var historyBody: some View {
        if historyText.isEmpty {
            VStack(spacing: 8) {
                Image(systemName: "doc.text.magnifyingglass")
                    .font(.largeTitle)
                    .foregroundColor(.secondary)
                Text(L("No saved logs yet"))
                    .foregroundColor(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollViewReader { proxy in
                ScrollView {
                    Text(historyText)
                        .font(.system(size: 12, design: .monospaced))
                        .lineSpacing(1)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .id("logtail")
                }
                .safeAreaInset(edge: .bottom) {
                    Text(historyFooter)
                        .font(.caption2)
                        .foregroundColor(.secondary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 4)
                        .background(.ultraThinMaterial)
                }
                .onAppear { proxy.scrollTo("logtail", anchor: .bottom) }
            }
        }
    }

    private var historyFooter: String {
        let kb = historyBytes / 1024
        if historyBytes > historyTailBytes {
            return LF("Showing last %d KB · total %d KB — use Share for full logs",
                      historyTailBytes / 1024, kb)
        }
        return LF("Total %d KB on disk (multiple sessions)", kb)
    }

    // MARK: - Loading / sharing

    private var shareItems: [URL] {
        var items: [URL] = []
        if FileManager.default.fileExists(atPath: logsURL.path) { items.append(logsURL) }
        if FileManager.default.fileExists(atPath: prevLogsURL.path) { items.append(prevLogsURL) }
        return items.isEmpty ? [logsURL] : items
    }

    private func loadHistory() {
        DispatchQueue.global(qos: .userInitiated).async {
            let text = readTail()
            DispatchQueue.main.async {
                self.historyText = text.tail
                self.historyBytes = text.total
            }
        }
    }

    // Read the previous + current log files and return the trailing portion so
    // a large file never blocks the UI. Total byte count is reported so the
    // footer can tell the user when the view is truncated.
    private func readTail() -> (tail: String, total: Int) {
        let fm = FileManager.default
        var total = 0
        var combined = Data()
        for url in [prevLogsURL, logsURL] {
            guard fm.fileExists(atPath: url.path),
                  let data = try? Data(contentsOf: url) else { continue }
            total += data.count
            combined.append(data)
        }
        if combined.isEmpty { return ("", 0) }
        var slice = combined
        if combined.count > historyTailBytes {
            slice = combined.suffix(historyTailBytes)
        }
        let text = String(decoding: slice, as: UTF8.self)
        return (text, total)
    }
}
