import SwiftUI
import AppKit
import NokcanduCore

// MARK: - Recent activity

/// Toolbar bell: the last messages Nokcandu showed, so ones that faded can still be read.
struct ActivityButton: View {
    @EnvironmentObject var model: AppModel
    @State private var shown = false

    var body: some View {
        Button { shown.toggle(); model.unseenErrors = 0 } label: {
            Image(systemName: "bell")
                .overlay(alignment: .topTrailing) {
                    if model.unseenErrors > 0 { Circle().fill(.red).frame(width: 7, height: 7).offset(x: 3, y: -2) }
                }
        }
        .accessibilityLabel(model.unseenErrors > 0 ? "Recent activity, \(model.unseenErrors) problem\(model.unseenErrors == 1 ? "" : "s")" : "Recent activity")
        .help(model.unseenErrors > 0 ? "Recent activity — \(model.unseenErrors) problem\(model.unseenErrors == 1 ? "" : "s")" : "Recent activity")
        .popover(isPresented: $shown, arrowEdge: .bottom) {
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text("Recent Activity").font(.headline)
                    Spacer()
                    if !model.activity.isEmpty { Button("Clear") { model.activity.removeAll() }.buttonStyle(.link) }
                }
                .padding(12)
                Divider()
                if model.activity.isEmpty {
                    Text("Nothing yet. Messages about profiles, streams and updates appear here.")
                        .font(.callout).foregroundStyle(.secondary).padding(12).frame(width: 360, alignment: .leading)
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 10) {
                            ForEach(model.activity) { a in
                                HStack(alignment: .top, spacing: 8) {
                                    Image(systemName: a.isError ? "exclamationmark.triangle.fill" : "info.circle")
                                        .foregroundStyle(a.isError ? .orange : .secondary)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(a.text).font(.callout).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                                        Text(a.date.formatted(date: .omitted, time: .shortened)).font(.caption2).foregroundStyle(.secondary)
                                    }
                                    Spacer(minLength: 0)
                                }
                                .accessibilityElement(children: .combine)
                            }
                        }
                        .padding(12)
                    }
                    .frame(width: 380, height: min(420, CGFloat(model.activity.count) * 64 + 24))
                }
            }
        }
    }
}
