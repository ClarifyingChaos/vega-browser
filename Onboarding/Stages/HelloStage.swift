// Licensed under GPL-3.0. See LICENSE.
//
//  HelloStage.swift
//  Nook
//
//  Created by Maciek Bagiński on 19/02/2026.
//

import SwiftUI
import NookDesign

struct HelloStage: View {

    var body: some View {
        VStack(spacing: 24){
            Text("Say Hi to Vega")
                .font(NookDesign.Font.ui(22, .semibold))
                .foregroundStyle(.white)
            Image("nook-logo-1024")
                .resizable()
                .scaledToFit()
                .frame(width: 128 ,height: 128)
            Text("Your new open-source browser.")
                .font(NookDesign.Font.ui(14, .semibold))
                .foregroundStyle(.white)
        }
    }
}
