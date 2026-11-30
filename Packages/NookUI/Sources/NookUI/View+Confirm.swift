// Licensed under GPL-3.0. See LICENSE.
//
//  View+Confirm.swift
//  NookUI
//
//  FORK: the confirmation before something that cannot be undone. SwiftUI's confirmationDialog is drawn as clear glass
//  on macOS 26, and over a busy page the words and the red button could not be read. This is Vega's own dialog:
//  a solid panel, Cancel the default so Return never deletes.
//

import SwiftUI

public extension View {
    /// Asks before `action` runs. `isPresented` is set to true to ask and is put back to false when it is answered.
    func nookConfirm(_ title: @escaping @autoclosure () -> String, message: @escaping @autoclosure () -> String,
                     confirm: String, isPresented: Binding<Bool>, destructive: Bool = true,
                     action: @escaping () -> Void) -> some View {
        vegaDialog(title(), message: message(), isPresented: isPresented) {
            [VegaDialogButton("Cancel"), VegaDialogButton(confirm, destructive: destructive, action: action)]
        }
    }
}
