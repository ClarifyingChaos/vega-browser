// Licensed under GPL-3.0. See LICENSE.
//
//  ClearTabsDialog.swift
//  Nook
//
//  Clear Today: which of the space's tabs to close.
//

import SwiftUI
import NookDesign
import NookTabsCore
import NookUI

struct ClearTabsDialog: View {
    struct Choice: Identifiable {
        let id: String
        let symbol: String
        let title: String
        let note: String
        let ids: [UUID]
    }

    /// `ids` are the space's unpinned tabs in order; `selected` is the one in front, when it is among them.
    static func choices(ids: [UUID], selected: UUID?, hasFolders: Bool) -> [Choice] {
        func count(_ n: Int) -> String { named(n, hasFolders) }
        var list = [Choice(id: "all", symbol: "rectangle.stack", title: "Close all", note: count(ids.count), ids: ids)]
        guard let selected, let at = ids.firstIndex(of: selected) else { return list }
        let others = ids.filter { $0 != selected }, below = Array(ids[(at + 1)...])
        if !others.isEmpty { list.append(Choice(id: "others", symbol: "pin", title: "Close others", note: "Keep this one", ids: others)) }
        if !below.isEmpty, below.count < others.count {
            list.append(Choice(id: "below", symbol: "chevron.down", title: "Close below", note: count(below.count), ids: below))
        }
        return list
    }

    /// Folders go too, and are not tabs.
    static func named(_ n: Int, _ hasFolders: Bool) -> String {
        let noun = hasFolders ? "item" : "tab"
        return n == 1 ? "1 \(noun)" : "\(n) \(noun)s"
    }

    let choices: [Choice]
    let hasFolders: Bool
    let onClose: (_ ids: [UUID], _ dontAsk: Bool) -> Void
    let onCancel: () -> Void

    @State private var chosen = "all"
    @State private var dontAsk = false

    init(choices: [Choice], hasFolders: Bool, onClose: @escaping ([UUID], Bool) -> Void, onCancel: @escaping () -> Void) {
        self.choices = choices
        self.hasFolders = hasFolders
        self.onClose = onClose
        self.onCancel = onCancel
    }

    private var ids: [UUID] { choices.first { $0.id == chosen }?.ids ?? [] }

    var body: some View {
        DialogCard {
            VegaDialogLayout("Close \(Self.named(ids.count, hasFolders))?", "Kept in Archive \(Archive.retentionDays) days", symbol: "trash", destructive: true) {
                VStack(spacing: NookDesign.Spacing.xs) {
                    ForEach(choices) { row($0) }
                }
                .padding(NookDesign.Spacing.xs)
                .background(NookDesign.Radius.shape(NookDesign.Tab.folderRadius).fill(NookDesign.Surface.lift))
                // "All" every time is the one answer worth remembering.
                Toggle("Don\u{2019}t ask", isOn: $dontAsk)
                    .toggleStyle(.vegaCheckbox)
                    .disabled(chosen != "all")
            } buttons: {
                Button("Cancel", action: onCancel).buttonStyle(.vegaDialogMain).keyboardShortcut(.defaultAction).vegaEscape(onCancel)
                Button("Close \(ids.count)", role: .destructive) { onClose(ids, dontAsk) }
            }
        }
    }

    private func row(_ choice: Choice) -> some View {
        let on = chosen == choice.id
        return Button { chosen = choice.id; if choice.id != "all" { dontAsk = false } } label: {
            HStack(spacing: 10) {
                NookSymbol(choice.symbol, size: 16)
                    .frame(width: 32, height: 32)
                    .background(NookDesign.Radius.shape(NookDesign.Tab.radius).fill(NookDesign.Surface.field))
                VStack(alignment: .leading, spacing: 1) {
                    Text(choice.title).font(NookDesign.Font.body)
                    Text(choice.note).font(NookDesign.Font.secondary).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                Circle()
                    .strokeBorder(on ? AnyShapeStyle(NookDesign.Surface.accent) : AnyShapeStyle(.secondary), lineWidth: on ? 5 : 1.5)
                    .background(Circle().fill(on ? Color.white : .clear))
                    .frame(width: 16, height: 16)
            }
            .padding(.leading, NookDesign.Spacing.sm)
            .padding(.trailing, 10)
            .frame(minHeight: 48)
            .background(NookDesign.Radius.shape(NookDesign.Tab.radius).fill(on ? NookDesign.Surface.selection : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}
