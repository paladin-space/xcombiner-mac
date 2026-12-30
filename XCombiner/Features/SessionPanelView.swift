import AppKit
import SwiftUI

struct SessionPanelView: View {
    @Bindable var model: AppModel
    var width: CGFloat
    var availableWidth: CGFloat
    var leftWidth: CGFloat
    @State private var dragStartWidth: CGFloat?

    var body: some View {
        HStack(spacing: 0) {
            resizeHandle
            VStack(spacing: 0) {
                HStack(spacing: 0) {
                    panelTab("Files")
                    panelTab("Notes")
                    panelTab("Terminal")
                    RightPanelToggle(model: model, help: "Hide panel")
                        .padding(.trailing, 8)
                }
                .overlay(alignment: .bottom) { Rectangle().fill(Theme.stroke).frame(height: 1) }

                if model.rightPanelTab == "Notes" {
                    notes
                } else if model.rightPanelTab == "Terminal" {
                    TerminalPanelView(model: model)
                } else {
                    files
                }
            }
        }
        .frame(width: width)
        .background(Theme.sidebar)
        .overlay(alignment: .leading) { Rectangle().fill(Theme.stroke).frame(width: 1) }
    }

    private var resizeHandle: some View {
        Rectangle()
            .fill(Color.clear)
            .frame(width: 8)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 1)
                    .onChanged { value in
                        if dragStartWidth == nil {
                            dragStartWidth = width
                        }
                        let start = dragStartWidth ?? width
                        model.resizeRightPanel(
                            to: start - value.translation.width,
                            available: availableWidth,
                            leftWidth: leftWidth
                        )
                    }
                    .onEnded { _ in
                        dragStartWidth = nil
                    }
            )
            .onHover { hovering in
                if hovering {
                    NSCursor.resizeLeftRight.set()
                } else {
                    NSCursor.arrow.set()
                }
            }
    }

    private func panelTab(_ title: String) -> some View {
        Button {
            model.rightPanelTab = title
        } label: {
            Text(title)
                .font(.system(size: 13.5, weight: .semibold))
                .foregroundStyle(model.rightPanelTab == title ? Theme.text : Theme.muted)
                .frame(maxWidth: .infinity)
                .frame(height: 44)
                .overlay(alignment: .bottom) {
                    Rectangle()
                        .fill(model.rightPanelTab == title ? Theme.accent : Color.clear)
                        .frame(height: 2)
                }
        }
        .buttonStyle(.plain)
    }

    private var files: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 12) {
                Text("Changed by agents").font(.headline).foregroundStyle(Theme.text)
                if model.changedFiles.isEmpty {
                    Text("No files changed in this chat yet.")
                        .foregroundStyle(Theme.muted)
                } else {
                    ForEach(model.changedFiles) { file in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(file.name).font(.system(.body, design: .monospaced)).foregroundStyle(Theme.text)
                            Text(file.path).font(.caption).foregroundStyle(Theme.muted).lineLimit(1)
                        }
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Theme.card)
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                    }
                }
            }
            .padding(16)
        }
    }

    private var notes: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Notes").font(.headline).foregroundStyle(Theme.text)
                Spacer()
                Button(model.isSummarizingNotes ? "Summarizing…" : "Summarize") {
                    model.requestNotesSummary()
                }
                .buttonStyle(.plain)
                .foregroundStyle(model.canSummarizeNotes ? Theme.accent : Theme.muted)
                .disabled(!model.canSummarizeNotes)
                .help("Write a summary of this chat into Notes")
            }
            ZStack(alignment: .topLeading) {
                if model.notesText.isEmpty {
                    Text("Write anything you want to keep next to this chat…")
                        .foregroundStyle(Theme.muted)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 16)
                }
                TextEditor(text: $model.notesText)
                    .font(.body)
                    .scrollContentBackground(.hidden)
                    .padding(8)
                    .disabled(model.isSummarizingNotes)
                    .onChange(of: model.notesText) { _, _ in
                        model.saveNotes()
                    }
            }
            .background(Theme.card)
            .clipShape(RoundedRectangle(cornerRadius: 10))
        }
        .padding(16)
        .sheet(isPresented: $model.showNotesSummaryPreview) {
            notesSummaryPreview
        }
    }

    private var notesSummaryPreview: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Replace notes with this summary?")
                .font(.headline)
                .foregroundStyle(Theme.text)
            ScrollView {
                Text(model.notesSummaryDraft)
                    .font(.body)
                    .foregroundStyle(Theme.chatText)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .textSelection(.enabled)
            }
            .padding(12)
            .background(Theme.card)
            .clipShape(RoundedRectangle(cornerRadius: 10))
            HStack {
                Button("Discard") { model.discardNotesSummary() }
                Spacer()
                Button("Append") { model.applyNotesSummary(replacingExisting: false) }
                Button("Replace") { model.applyNotesSummary(replacingExisting: true) }
                    .buttonStyle(.borderedProminent)
            }
        }
        .padding(20)
        .frame(width: 420, height: 420)
        .background(Theme.window)
        .preferredColorScheme(.dark)
    }
}
