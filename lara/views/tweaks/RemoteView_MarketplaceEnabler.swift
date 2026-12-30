//
//  RemoteView_MarketplaceEnabler.swift
//  Sequential daemon runner snippet for lara-f2/lara/views/tweaks/RemoteView.swift
//
//  Replaces concurrent rcinitDaemon dispatch with sequential execution to avoid
//  libkrw / ANE F2 contention on iPhone14,3 (iOS 27.0.1 / 24A446).
//

import SwiftUI

struct MarketplaceEnablerSection: View {
    @ObservedObject var mgr: laramgr

    @State private var running = false
    @State private var statusText = "Idle"
    @State private var regionFailed = false
    @State private var errorDetail: String? = nil

    private let maxAttempts = 3

    var body: some View {
        Section {
            Button {
                runEligibilityStep(attempt: 1)
            } label: {
                HStack {
                    Text(running && statusText.hasPrefix("amsaccountsd")
                         ? "Running: \(statusText)"
                         : "1. Force Marketplace Eligibility (amsaccountsd)")
                    Spacer()
                    if let state = mgr.eligibilitystate {
                        Image(systemName: state ? "checkmark.circle" : "xmark.circle")
                            .foregroundColor(state ? .green : .red)
                    }
                }
            }
            .disabled(running || (mgr.eligibilitystate ?? false))

            Button {
                runRegionSpoofSequential()
            } label: {
                HStack {
                    Text(running && !statusText.hasPrefix("amsaccountsd")
                         ? "Running: \(statusText)"
                         : "2. Spoof EU Region (managedappdistributiond -> appstorecomponentsd)")
                    Spacer()
                    if !running && mgr.eu1progress + mgr.eu2progress == 2 {
                        Image(systemName: "checkmark.circle")
                            .foregroundColor(.green)
                    } else if !running && regionFailed {
                        Image(systemName: "xmark.circle")
                            .foregroundColor(.red)
                    }
                }
            }
            .disabled(running || (mgr.eu1progress + mgr.eu2progress == 2))
        } footer: {
            if let errorDetail {
                Text("\(errorDetail) — Tap to retry.")
                    .foregroundColor(.red)
            } else {
                Text("Requires SpringBoard RemoteCall initialized. Runs daemons sequentially with automatic retries.")
            }
        }
        .laraCardRow()
        .disabled(isdebugged() || mgr.rcrunning || !mgr.rcready)
    }

    private func wakeAndInitDaemon(serviceName: String,
                                   process: String,
                                   noSynthetic: Bool = false,
                                   completion: @escaping (RemoteCall?) -> Void) {
        let startInit = {
            if noSynthetic {
                rc_set_next_init_no_synthetic(1)
            }
            mgr.rcinitDaemon(serviceName: serviceName,
                             process: process,
                             migbypass: false,
                             completion: completion)
        }
        if let sbProc = mgr.sbProc {
            DispatchQueue.global(qos: .userInitiated).async {
                wake_up_daemon(sbProc, serviceName, nil)
                usleep(350_000)
                DispatchQueue.main.async {
                    startInit()
                }
            }
        } else {
            startInit()
        }
    }

    private func runEligibilityStep(attempt: Int) {
        running = true
        errorDetail = nil
        statusText = attempt > 1 ? "amsaccountsd (\(attempt)/\(maxAttempts))" : "amsaccountsd"

        wakeAndInitDaemon(serviceName: "com.apple.xpc.amsaccountsd",
                          process: "amsaccountsd",
                          noSynthetic: attempt > 1) { proc in
            guard let proc else {
                mgr.logmsg("[MarketplaceEnabler] amsaccountsd RemoteCall init failed (attempt \(attempt)/\(maxAttempts))")
                if attempt < maxAttempts {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                        runEligibilityStep(attempt: attempt + 1)
                    }
                } else {
                    DispatchQueue.main.async {
                        mgr.eligibilitystate = false
                        errorDetail = "amsaccountsd init failed"
                        running = false
                        statusText = "Idle"
                    }
                }
                return
            }

            let ret = me_force_marketplace_eligibility(proc)
            let ok = (ret == 0)
            mgr.logmsg("[MarketplaceEnabler] me_force_marketplace_eligibility() -> \(ret)")
            proc.destroy()

            DispatchQueue.main.async {
                mgr.eligibilitystate = ok
                if !ok {
                    errorDetail = "amsaccountsd returned \(ret)"
                }
                running = false
                statusText = "Idle"
            }
        }
    }

    private func runRegionSpoofSequential() {
        running = true
        regionFailed = false
        errorDetail = nil
        mgr.eu1progress = 0.0
        mgr.eu2progress = 0.0
        runManagedAppDistributionStep(attempt: 1)
    }

    private func runManagedAppDistributionStep(attempt: Int) {
        statusText = attempt > 1
            ? "managedappdistributiond (\(attempt)/\(maxAttempts))"
            : "managedappdistributiond"

        wakeAndInitDaemon(serviceName: "com.apple.managedappdistributiond.xpc",
                          process: "managedappdistributiond",
                          noSynthetic: true) { proc1 in
            guard let proc1 else {
                mgr.logmsg("[MarketplaceEnabler] managedappdistributiond RemoteCall init failed (attempt \(attempt)/\(maxAttempts))")
                if attempt < maxAttempts {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                        runManagedAppDistributionStep(attempt: attempt + 1)
                    }
                } else {
                    DispatchQueue.main.async {
                        regionFailed = true
                        errorDetail = "managedappdistributiond init failed"
                        running = false
                        statusText = "Idle"
                    }
                }
                return
            }

            let ok1 = me_override_marketplace_country_code(proc1) { progress in
                DispatchQueue.main.async {
                    mgr.eu1progress = progress
                }
            }
            mgr.logmsg("[MarketplaceEnabler] managedappdistributiond override -> \(ok1 ? "OK" : "FAIL")")
            proc1.destroy()

            if !ok1 {
                DispatchQueue.main.async {
                    regionFailed = true
                    errorDetail = "managedappdistributiond override failed"
                    running = false
                    statusText = "Idle"
                }
                return
            }

            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                runAppStoreComponentsStep(attempt: 1)
            }
        }
    }

    private func runAppStoreComponentsStep(attempt: Int) {
        statusText = attempt > 1
            ? "appstorecomponentsd (\(attempt)/\(maxAttempts))"
            : "appstorecomponentsd"

        wakeAndInitDaemon(serviceName: "com.apple.appstorecomponentsd.xpc",
                          process: "appstorecomponentsd",
                          noSynthetic: true) { proc2 in
            guard let proc2 else {
                mgr.logmsg("[MarketplaceEnabler] appstorecomponentsd RemoteCall init failed (attempt \(attempt)/\(maxAttempts))")
                if attempt < maxAttempts {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) {
                        runAppStoreComponentsStep(attempt: attempt + 1)
                    }
                } else {
                    DispatchQueue.main.async {
                        regionFailed = true
                        errorDetail = "appstorecomponentsd init failed"
                        running = false
                        statusText = "Idle"
                    }
                }
                return
            }

            let ok2 = me_override_marketplace_country_code(proc2) { progress in
                DispatchQueue.main.async {
                    mgr.eu2progress = progress
                }
            }
            mgr.logmsg("[MarketplaceEnabler] appstorecomponentsd override -> \(ok2 ? "OK" : "FAIL")")
            proc2.destroy()

            DispatchQueue.main.async {
                if !ok2 {
                    regionFailed = true
                    errorDetail = "appstorecomponentsd override failed"
                }
                running = false
                statusText = "Idle"
            }
        }
    }
}


struct MarketplaceEnablerView: View {
    @ObservedObject var mgr: laramgr

    var body: some View {
        List {
            MarketplaceEnablerSection(mgr: mgr)
        }
        .laraScreen()
        .navigationTitle("Marketplace Enabler")
    }
}
