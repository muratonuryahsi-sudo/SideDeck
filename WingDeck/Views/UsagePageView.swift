//
//  UsagePageView.swift
//  WingDeck
//
//  AI-Seite: verbleibende Limits und Reset-Countdown je Tool.
//

import SwiftUI

struct UsagePageView: View {
    @Environment(UsageStore.self) private var store
    let orientation: Orientation

    var body: some View {
        // Countdown jede Minute neu zeichnen, auch ohne neue Daten.
        TimelineView(.periodic(from: .now, by: 30)) { context in
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    HStack {
                        Text("Verbleibend").font(.headline).foregroundStyle(.secondary)
                        Spacer()
                        if store.isRefreshing { ProgressView().controlSize(.small) }
                        Button {
                            Task { await store.refresh(force: true) }
                        } label: {
                            Label("Aktualisieren", systemImage: "arrow.clockwise")
                        }
                        .controlSize(.large)
                    }

                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 16),
                                             count: orientation == .portrait ? 1 : 2),
                              spacing: 16) {
                        ForEach(store.sources) { source in
                            SourceCard(source: source, now: context.date)
                        }
                    }
                }
            }
        }
        .task { await store.refresh(force: false) }
    }
}

private struct SourceCard: View {
    let source: UsageStore.Source
    let now: Date

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            ForEach(source.usages) { usage in
                VStack(alignment: .leading, spacing: 10) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(usage.name).font(.title3.bold())
                        Spacer()
                        if let detail = usage.detail {
                            Text(detail).font(.callout).foregroundStyle(.secondary)
                        }
                    }
                    if usage.meters.isEmpty {
                        Text("Keine Limits gemeldet").font(.callout).foregroundStyle(.secondary)
                    }
                    ForEach(usage.meters, id: \.title) { meter in
                        MeterRow(meter: meter, now: now)
                    }
                    if let updated = usage.updatedAt {
                        Text("Stand: \(UsageMeter.countdown(to: now, from: updated)) alt")
                            .font(.caption)
                            .foregroundStyle(now.timeIntervalSince(updated) > 3600 ? .orange : .secondary)
                    }
                }
            }
            if source.usages.isEmpty && source.error == nil {
                Text(source.id).font(.title3.bold())
                ProgressView().controlSize(.small)
            }
            if let error = source.error {
                if source.usages.isEmpty { Text(source.id).font(.title3.bold()) }
                Label(error, systemImage: "exclamationmark.triangle.fill")
                    .font(.callout)
                    .foregroundStyle(.orange)
                    .textSelection(.enabled)
                // Angezeigte Werte stammen dann aus einem früheren Abruf.
                if !source.usages.isEmpty, let fetched = source.fetchedAt {
                    Text("Werte vom letzten erfolgreichen Abruf vor \(UsageMeter.countdown(to: now, from: fetched))")
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 20))
    }
}

private struct MeterRow: View {
    let meter: UsageMeter
    let now: Date

    var body: some View {
        let used = meter.effectiveUsed(at: now)
        let remaining = 1 - used
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(meter.title).font(.callout.weight(.semibold))
                Spacer()
                Text("\(Int((remaining * 100).rounded())) %")
                    .font(.title3.monospacedDigit().bold())
                    .foregroundStyle(color(for: remaining))
            }
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.1))
                    Capsule().fill(color(for: remaining)).frame(width: proxy.size.width * remaining)
                }
            }
            .frame(height: 10)
            if let reset = meter.resetsAt {
                Text(reset <= now ? "Zurückgesetzt" : "Reset in \(UsageMeter.countdown(to: reset, from: now))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func color(for remaining: Double) -> Color {
        switch remaining {
        case ..<0.15: .red
        case ..<0.4: .orange
        default: .green
        }
    }
}
