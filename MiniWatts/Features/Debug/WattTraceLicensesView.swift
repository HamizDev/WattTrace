// SPDX-License-Identifier: Apache-2.0
import SwiftUI

struct WattTraceLicensesView: View {
    var body: some View {
        List {
            Section("WattTrace") {
                Link("Source code · GitHub", destination: URL(string: "https://github.com/HamizDev/WattTrace")!)
                NavigationLink("Apache License 2.0") {
                    BundledLicenseText(title: "Apache License 2.0", resource: "WattTrace-LICENSE")
                }
                NavigationLink("Copyright and third-party notices") {
                    BundledLicenseText(title: "Copyright and third-party notices", resource: "WattTrace-NOTICE")
                }
            }
            Section("Acknowledgements") {
                Link("MiniWatts · Apache-2.0", destination: URL(string: "https://github.com/ResistanceTo/MiniWatts")!)
                Link("ChargeSpeed · MIT", destination: URL(string: "https://github.com/gregsramblings/ios-charging-monitor")!)
                Link("Batsie", destination: URL(string: "https://github.com/leptos-null/Batsie")!)
                Link("BattLab · GPL-3.0", destination: URL(string: "https://github.com/huami1314/BattLab")!)
                Link("hotd0g · GPL-3.0", destination: URL(string: "https://github.com/lostfnm/hotd0g")!)
                Text("hotd0g by lostfnm: upstream reports iOS 15.0–27.3 RC compatibility. Research reference only; its code is not included in WattTrace.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Text("BattLab and Batsie are references only; no source from them is included. WattTrace's battery-health implementation does not include hotd0g.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .navigationTitle("Open-source licenses")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct BundledLicenseText: View {
    let title: LocalizedStringResource
    let resource: String

    var body: some View {
        ScrollView {
            if let url = Bundle.main.url(forResource: resource, withExtension: "txt"),
               let text = try? String(contentsOf: url, encoding: .utf8) {
                Text(verbatim: text)
                    .font(.system(.footnote, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding()
            } else {
                Text("License text is unavailable in this build. See LICENSE and NOTICE on GitHub.")
                    .padding()
            }
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
    }
}
