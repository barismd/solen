import SwiftUI

/// Stands in for a page that could not be opened.
struct Failure: View {
    @ObservedObject var tab: Tab
    @State private var asking = false

    var body: some View {
        GeometryReader { room in
            ScrollView {
                VStack(spacing: 14) {
                    Image(systemName: symbol).font(.system(size: 44)).foregroundStyle(.secondary).frame(height: 60)
                    Text(title).font(.title2.bold())
                    Text(reason).foregroundStyle(.secondary)
                    Button(L("Try Again")) { tab.page?.reload() }.barButton(prominent: true).controlSize(.large).buttonBorderShape(.capsule).padding(.top, 10)
                    if tab.canAcceptCertificate { Button(L("Open Anyway")) { asking = true }.foregroundStyle(.secondary).frame(minHeight: 44) }
                    Text(verbatim: "\(tab.host)  \(tab.failure)").font(.footnote.monospacedDigit()).foregroundStyle(.tertiary).textSelection(.enabled)
                }
                .multilineTextAlignment(.center)
                .padding(28)
                .frame(maxWidth: 480)
                // In the middle where there is room, else it scrolls.
                .frame(maxWidth: .infinity, minHeight: room.size.height)
            }
            .bouncesOnlyIfNeeded()
        }
        .background(Color(.systemBackground))
        .alert(L("Open Anyway?"), isPresented: $asking) {
            Button(L("Cancel"), role: .cancel) {}
            Button(L("Open Anyway"), role: .destructive) { tab.page?.acceptCertificate?() }
        } message: {
            Text(L("Someone may be impersonating this website. Do not enter passwords or other personal information there."))
        }
    }

    // Chromium's numbers, see net/base/net_error_list.h.
    private var symbol: String {
        switch tab.failure {
        case -106: "wifi.slash"
        case -219 ... -200: "lock.slash"
        default: sign("exclamationmark.magnifyingglass", or: "magnifyingglass")
        }
    }

    private var title: String {
        switch tab.failure {
        case -106: L("You are offline")
        case -219 ... -200: L("This connection is not private")
        default: L("This page cannot be opened")
        }
    }

    private var reason: String {
        switch tab.failure {
        case -106: L("Connect to a network and try again.")
        case -219 ... -200: L("The website’s certificate is not valid, so others could read or change what you send.")
        case -811 ... -800, -137, -105: L("There is no website with this address. Check the spelling.")
        case -118, -7: L("The website took too long to answer.")
        case -310: L("The website redirected too many times. Deleting its cookies may help.")
        case -379: L("The website answered with an error.")
        case -22 ... -20, -27: L("The page was blocked.")
        default: L("The website did not answer.")
        }
    }
}
