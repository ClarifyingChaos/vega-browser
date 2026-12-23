// Licensed under GPL-3.0. See LICENSE.
//
// Settings › General › Web engine › the sites set one by one in Site Controls: in Chromium while Vega uses WebKit,
// or kept in WebKit while Vega uses Chromium. Removing one makes it follow the setting again.

import NookDesign
import NookSettings
import NookUI
import SwiftUI

struct ChromiumSitesView: View {
    @Environment(NookSettingsService.self) private var settings

    var body: some View {
        let chromium = !settings.chromiumForAllSites
        let hosts = SitePreferences.shared.sites.filter { $0.value.chromium == chromium }.keys.sorted()
        Form {
            Section {
                if hosts.isEmpty {
                    Text("None. Site Controls set a site's engine.").foregroundStyle(.secondary)
                }
                ForEach(hosts, id: \.self) { host in
                    HStack {
                        Text(host).frame(maxWidth: .infinity, alignment: .leading)
                        Button("Remove") {
                            SitePreferences.shared.update(host) { $0.chromium = nil }
                            ChromiumEngine.shared.leaveSites()
                        }
                    }
                }
            } header: {
                Text(chromium ? "Sites in Chromium" : "Sites kept in WebKit")
            }
        }
        .formStyle(.vega)
    }
}
