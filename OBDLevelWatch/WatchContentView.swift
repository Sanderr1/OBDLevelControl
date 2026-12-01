import Foundation
import SwiftUI

struct WatchContentView: View {
    @EnvironmentObject private var session: WatchSession
    @EnvironmentObject private var transport: OBDelevenTransport
    @EnvironmentObject private var service: LevelControlService
    @Environment(\.scenePhase) private var scenePhase

    @State private var pendingMove: Move?
    @State private var showMenu = false

    private enum Move: String, Identifiable {
        case slam
        case normal

        var id: String { rawValue }
    }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            content(now: context.date)
        }
        .background(Color.black.ignoresSafeArea())
        .onAppear { session.start() }
        .onDisappear { session.stop() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                session.start()
            } else {
                session.stop()
            }
        }
        .alert(item: $pendingMove) { move in
            switch move {
            case .slam:
                return Alert(
                    title: Text("Sänk bilen?"),
                    message: Text("Nivåregleringen stängs av och bilen sänks. Kör inte medan den sänks."),
                    primaryButton: .destructive(Text("SÄNK")) {
                        Task { await session.slam() }
                    },
                    secondaryButton: .cancel(Text("Avbryt"))
                )
            case .normal:
                return Alert(
                    title: Text("Höj bilen?"),
                    message: Text("Nivåregleringen sätts på och bilen höjs mot sparad normalhöjd."),
                    primaryButton: .default(Text("HÖJ")) {
                        Task { await session.normal() }
                    },
                    secondaryButton: .cancel(Text("Avbryt"))
                )
            }
        }
        .sheet(isPresented: $showMenu) {
            watchMenu
        }
    }

    /// watchOS has no `Menu`, so the two secondary actions live in a sheet.
    private var watchMenu: some View {
        ScrollView {
            VStack(spacing: 8) {
                Button {
                    showMenu = false
                    session.retry()
                } label: {
                    Label("Läs nu", systemImage: "arrow.clockwise")
                        .font(.system(size: 13, weight: .semibold))
                        .frame(maxWidth: .infinity, minHeight: 38)
                }
                .buttonStyle(.bordered)

                Button {
                    showMenu = false
                    Task { await session.saveNormalHeight() }
                } label: {
                    Label("Spara normalhöjd", systemImage: "square.and.arrow.down")
                        .font(.system(size: 13, weight: .semibold))
                        .frame(maxWidth: .infinity, minHeight: 38)
                }
                .buttonStyle(.bordered)

                Button("Stäng") {
                    showMenu = false
                }
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.secondary)

                Text(AppInfo.build)
                    .font(.system(size: 9, weight: .medium))
                    .foregroundStyle(.secondary.opacity(0.6))
            }
            .padding(.horizontal, 4)
        }
        .background(Color.black.ignoresSafeArea())
    }

    private func content(now: Date) -> some View {
        let age = session.lastGoodRead.map { now.timeIntervalSince($0) }
        let stale = age.map { $0 > 8 } ?? true
        let canMove = transport.ready && service.ecuOpen && !service.busy

        return ScrollView {
            VStack(spacing: 5) {
                header(now: now, age: age)
                grid(stale: stale)
                buttons(canMove: canMove)

                Text(statusLine(now: now))
                    .font(.system(size: 9.5, weight: .medium))
                    .foregroundStyle(service.busy ? Color.primary : Color.secondary)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .minimumScaleFactor(0.7)
                    .frame(maxWidth: .infinity, minHeight: 18)
            }
            .padding(.horizontal, 2)
            .padding(.bottom, 4)
        }
    }

    // MARK: - Header

    private func header(now: Date, age: TimeInterval?) -> some View {
        HStack(spacing: 5) {
            Circle()
                .fill(statusColor(now: now))
                .frame(width: 7, height: 7)

            Text(statusTitle(now: now))
                .font(.system(size: 10, weight: .heavy))
                .tracking(0.4)
                .foregroundStyle(statusColor(now: now))

            Spacer(minLength: 2)

            Text(ageText(age))
                .font(.system(size: 10, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(ageColor(age))

            Button {
                showMenu = true
            } label: {
                Image(systemName: "ellipsis.circle")
                    .font(.system(size: 13, weight: .bold))
                    .frame(width: 24, height: 24)
            }
            .buttonStyle(.plain)
            .foregroundStyle(Color.secondary)
        }
    }

    private func statusTitle(now: Date) -> String {
        if !transport.ready { return "OFFLINE" }
        if !service.ecuOpen { return "ANSLUTER" }
        if service.busy { return "ARBETAR" }
        guard let last = session.lastGoodRead else { return "VÄNTAR" }
        if now.timeIntervalSince(last) > 8 { return "FÖRÅLDRAT" }
        return "LIVE"
    }

    private func statusColor(now: Date) -> Color {
        if !transport.ready { return .gray }
        if !service.ecuOpen { return .yellow }
        if service.busy { return .cyan }
        guard let last = session.lastGoodRead else { return .yellow }
        if now.timeIntervalSince(last) > 8 { return .orange }
        return .green
    }

    private func ageText(_ age: TimeInterval?) -> String {
        guard let age else { return "–" }
        if age < 2 { return "nu" }
        if age < 60 { return "\(Int(age)) s" }
        return "\(Int(age / 60)) min"
    }

    private func ageColor(_ age: TimeInterval?) -> Color {
        guard let age else { return .gray }
        if age <= 8 { return .green }
        if age <= 20 { return .orange }
        return .red
    }

    // MARK: - Heights

    private func grid(stale: Bool) -> some View {
        VStack(spacing: 4) {
            HStack(spacing: 4) {
                tile(index: 0, stale: stale)
                tile(index: 1, stale: stale)
            }
            HStack(spacing: 4) {
                tile(index: 2, stale: stale)
                tile(index: 3, stale: stale)
            }
        }
    }

    private func tile(index: Int, stale: Bool) -> some View {
        let slot = WheelSlot.allCases[index]
        let value = index < service.readings.count ? service.readings[index].value : nil

        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 3) {
                Text(slot.shortTitle)
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(Color.secondary)
                Spacer(minLength: 0)
                if stale, value != nil {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 8, weight: .bold))
                        .foregroundStyle(Color.orange)
                }
            }

            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(value.map { String(format: "%.0f", $0) } ?? "–")
                    .font(.system(size: 23, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .minimumScaleFactor(0.7)
                    .foregroundStyle(value == nil
                                     ? Color.secondary
                                     : (stale ? Color.orange : Color.primary))
                Text("mm")
                    .font(.system(size: 8, weight: .medium))
                    .foregroundStyle(Color.secondary)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .padding(.horizontal, 7)
        .padding(.vertical, 3)
        .background(Color.white.opacity(stale ? 0.05 : 0.09),
                    in: RoundedRectangle(cornerRadius: 9))
    }

    // MARK: - Controls

    @ViewBuilder
    private func buttons(canMove: Bool) -> some View {
        // While a move is running the two move buttons are disabled anyway;
        // replacing them with STOPPA keeps the abort control on screen
        // instead of below the fold.
        if service.canStop {
            Button {
                session.stopMove()
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "stop.fill")
                        .font(.system(size: 12, weight: .heavy))
                    Text("STOPPA")
                        .font(.system(size: 13, weight: .heavy))
                }
                .frame(maxWidth: .infinity, minHeight: 36)
            }
            .buttonStyle(.plain)
            .foregroundStyle(.white)
            .background(Color.red.opacity(0.82),
                        in: RoundedRectangle(cornerRadius: 11))
        } else {
            HStack(spacing: 6) {
                moveButton(title: "SÄNK",
                           icon: "arrow.down",
                           tint: .red,
                           enabled: canMove) {
                    pendingMove = .slam
                }
                moveButton(title: "HÖJ",
                           icon: "arrow.up",
                           tint: .green,
                           enabled: canMove) {
                    pendingMove = .normal
                }
            }
        }
    }

    private func moveButton(title: String,
                            icon: String,
                            tint: Color,
                            enabled: Bool,
                            action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 3) {
                Image(systemName: icon)
                    .font(.system(size: 12, weight: .heavy))
                Text(title)
                    .font(.system(size: 13, weight: .heavy))
            }
            .frame(maxWidth: .infinity, minHeight: 36)
        }
        .buttonStyle(.plain)
        .foregroundStyle(enabled ? Color.white : Color.gray)
        .background(tint.opacity(enabled ? 0.82 : 0.18),
                    in: RoundedRectangle(cornerRadius: 11))
        .disabled(!enabled)
    }

    // MARK: - Status

    private func statusLine(now: Date) -> String {
        if !transport.ready {
            return "Söker OBDeleven-adapter…"
        }
        if !service.ecuOpen {
            return service.statusLine.isEmpty ? "Öppnar modul 34…" : service.statusLine
        }
        if service.busy {
            return service.statusLine.isEmpty ? "Arbetar…" : service.statusLine
        }
        if let error = session.lastError, !error.isEmpty {
            return error
        }
        if let notice = session.notice, !notice.isEmpty {
            return notice
        }
        if let last = session.lastGoodRead,
           now.timeIntervalSince(last) > 8 {
            return "Ingen färsk läsning – öppna appen igen"
        }
        if service.normalBaseline == nil {
            return "Spara normalhöjd i ⋯ innan HÖJ"
        }
        return "Redo"
    }
}
