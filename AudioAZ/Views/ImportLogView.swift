import SwiftUI
import UIKit

struct ImportLogView: View {
    @State private var log = ""
    @State private var clearError: String?
    @State private var showsClearError = false

    var body: some View {
        Group {
            if log.isEmpty {
                ContentUnavailableView(
                    "No Import Logs",
                    systemImage: "list.bullet.rectangle",
                    description: Text("Try importing an audiobook, then return here to see what happened.")
                )
            } else {
                ScrollView {
                    Text(log)
                        .font(.system(.caption, design: .monospaced))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding()
                }
            }
        }
        .navigationTitle("Import Log")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button("Refresh", systemImage: "arrow.clockwise", action: refresh)
                    Button("Copy", systemImage: "doc.on.doc") {
                        UIPasteboard.general.string = log
                    }
                    .disabled(log.isEmpty)
                    ShareLink(item: log)
                        .disabled(log.isEmpty)
                    Button("Clear", systemImage: "trash", role: .destructive) {
                        do {
                            try ImportLog.shared.clear()
                            refresh()
                        } catch {
                            clearError = error.localizedDescription
                            showsClearError = true
                        }
                    }
                    .disabled(log.isEmpty)
                } label: {
                    Label("Log Actions", systemImage: "ellipsis.circle")
                }
            }
        }
        .onAppear(perform: refresh)
        .alert("Couldn't Clear Import Log", isPresented: $showsClearError) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(clearError ?? "")
        }
    }

    private func refresh() {
        log = ImportLog.shared.snapshot()
    }
}
