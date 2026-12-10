//
//  SystemStatsProvider.swift
//  SideDeck
//

import AppKit
import Observation

/// Fragt den `SystemSampler` periodisch ab und stellt die letzte Messung für die UI bereit.
@Observable
final class SystemStatsProvider {
    private(set) var snapshot: SystemSnapshot?

    @ObservationIgnored private let sampler = SystemSampler()
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var mountObservers: [NSObjectProtocol] = []

    func start(interval: Duration = .seconds(2)) {
        guard task == nil else { return }

        // Platte an- oder abgesteckt: Volumes sofort neu einlesen statt auf den nächsten Zyklus zu warten.
        let center = NSWorkspace.shared.notificationCenter
        mountObservers = [NSWorkspace.didMountNotification, NSWorkspace.didUnmountNotification].map { name in
            center.addObserver(forName: name, object: nil, queue: .main) { [sampler] _ in
                Task { await sampler.invalidateVolumes() }
            }
        }

        task = Task { [weak self, sampler] in
            while !Task.isCancelled {
                let snapshot = await sampler.sample()
                guard let self else { return }
                self.snapshot = snapshot
                try? await Task.sleep(for: interval)
            }
        }
    }

    func stop() {
        task?.cancel()
        task = nil
        mountObservers.forEach(NSWorkspace.shared.notificationCenter.removeObserver)
        mountObservers = []
    }
}
