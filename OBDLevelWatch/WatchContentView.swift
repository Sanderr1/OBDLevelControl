import Foundation
import SwiftUI

struct WatchContentView: View {
    @EnvironmentObject private var session: WatchSession
    @EnvironmentObject private var transport: OBDelevenTransport
    @EnvironmentObject private var service: LevelControlService
    @Environment(\.scenePhase) private var scenePhase

    @State private var pendingMove: Move?
    @State private var showMenu = false
    @State private var page = 0

    private enum Move: String, Identifiable {
        case slam
        case normal

        var id: String { rawValue }
    }

    var body: some View {
        ZStack {
            background
            layout
        }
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

    // MARK: - Layout

    private var layout: some View {
        VStack(spacing: 6) {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                let age = session.lastGoodRead.map { context.date.timeIntervalSince($0) }
                header(now: context.date, age: age)
            }

            TabView(selection: $page) {
                heightsPage()
                    .tag(0)
                controlsPage()
                    .tag(1)
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            pageBar
        }
        .padding(.horizontal, 3)
        .padding(.top, 1)
        .padding(.bottom, 2)
    }

    private var background: some View {
        ZStack {
            Color(red: 0.015, green: 0.025, blue: 0.055)

            RadialGradient(colors: [Color(red: 0.08, green: 0.52, blue: 0.86).opacity(0.42), .clear],
                           center: .topLeading,
                           startRadius: 2,
                           endRadius: 210)

            RadialGradient(colors: [Color(red: 0.48, green: 0.16, blue: 0.82).opacity(0.28), .clear],
                           center: .bottomTrailing,
                           startRadius: 2,
                           endRadius: 190)

            LinearGradient(colors: [.white.opacity(0.035), .clear],
                           startPoint: .top,
                           endPoint: .center)
        }
        .ignoresSafeArea()
    }

    // MARK: - Header

    private func header(now: Date, age: TimeInterval?) -> some View {
        HStack(spacing: 5) {
            Circle()
                .fill(statusColor(now: now))
                .frame(width: 6, height: 6)

            Text(statusTitle(now: now))
                .font(.system(size: 9.5, weight: .heavy))
                .tracking(0.5)
                .foregroundStyle(statusColor(now: now))

            Spacer(minLength: 2)

            Text(ageText(age))
                .font(.system(size: 9.5, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(ageColor(age))

            if service.canStop {
                Button {
                    session.stopMove()
                } label: {
                    Image(systemName: "stop.fill")
                        .font(.system(size: 9, weight: .heavy))
                        .frame(width: 22, height: 22)
                        .foregroundStyle(.white)
                        .background(Color.red.opacity(0.85), in: Circle())
                }
                .buttonStyle(.plain)
            } else {
                Button {
                    showMenu = true
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 12, weight: .bold))
                        .frame(width: 22, height: 22)
                        .foregroundStyle(.white.opacity(0.55))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .glassCard(cornerRadius: 14, tint: statusColor(now: now))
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

    private var pageBar: some View {
        HStack(spacing: 6) {
            Text(page == 0 ? "HÖJDER" : "KONTROLL")
                .font(.system(size: 8, weight: .heavy))
                .tracking(1.2)
                .foregroundStyle(.white.opacity(0.42))

            Spacer(minLength: 2)

            HStack(spacing: 4) {
                Capsule()
                    .fill(.white.opacity(page == 0 ? 0.9 : 0.22))
                    .frame(width: page == 0 ? 12 : 5, height: 4)
                Capsule()
                    .fill(.white.opacity(page == 1 ? 0.9 : 0.22))
                    .frame(width: page == 1 ? 12 : 5, height: 4)
            }
            .animation(.easeInOut(duration: 0.2), value: page)
        }
        .padding(.horizontal, 9)
        .frame(height: 10)
    }

    // MARK: - Heights page

    private func heightsPage() -> some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let stale = session.lastGoodRead
                .map { context.date.timeIntervalSince($0) > 8 } ?? true

            GeometryReader { geo in
                let gap: CGFloat = 5
                let row = max(0, (geo.size.height - gap) / 2)

                VStack(spacing: gap) {
                    HStack(spacing: gap) {
                        heightTile(index: 0, stale: stale)
                        heightTile(index: 1, stale: stale)
                    }
                    .frame(height: row)

                    HStack(spacing: gap) {
                        heightTile(index: 2, stale: stale)
                        heightTile(index: 3, stale: stale)
                    }
                    .frame(height: row)
                }
            }
        }
        .padding(.horizontal, 1)
    }

    private func heightTile(index: Int, stale: Bool) -> some View {
        let slot = WheelSlot.allCases[index]
        let value = index < service.readings.count ? service.readings[index].value : nil

        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 3) {
                Text(slot.shortTitle)
                    .font(.system(size: 8.5, weight: .bold))
                    .tracking(0.5)
                    .foregroundStyle(.white.opacity(0.55))

                Spacer(minLength: 0)

                if stale, value != nil {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 8, weight: .bold))
                        .foregroundStyle(.orange)
                }
            }

            Spacer(minLength: 0)

            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(value.map { String(format: "%.0f", $0) } ?? "–")
                    .font(.system(size: 28, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.55)
                    .foregroundStyle(value == nil
                                     ? Color.white.opacity(0.35)
                                     : (stale ? Color.orange : Color.white))

                Text("mm")
                    .font(.system(size: 7.5, weight: .medium))
                    .foregroundStyle(.white.opacity(0.45))
            }

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .glassCard(cornerRadius: 17, tint: stale ? .orange : .cyan)
    }

    // MARK: - Controls page

    private func controlsPage() -> some View {
        let canMove = transport.ready && service.ecuOpen && !service.busy

        return ScrollView {
            VStack(spacing: 6) {
                if service.canStop {
                    stopButton
                } else {
                    HStack(spacing: 6) {
                        actionButton(title: "SÄNK",
                                     subtitle: "Slam",
                                     icon: "arrow.down",
                                     tint: .red,
                                     enabled: canMove) {
                            pendingMove = .slam
                        }

                        actionButton(title: "HÖJ",
                                     subtitle: "Normal",
                                     icon: "arrow.up",
                                     tint: .green,
                                     enabled: canMove) {
                            pendingMove = .normal
                        }
                    }
                }

                levelRow(enabled: canMove)

                TimelineView(.periodic(from: .now, by: 1)) { context in
                    Text(statusLine(now: context.date))
                        .font(.system(size: 9, weight: .medium))
                        .foregroundStyle(service.busy ? Color.white : Color.white.opacity(0.55))
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                        .minimumScaleFactor(0.7)
                        .frame(maxWidth: .infinity, minHeight: 20)
                }
            }
            .padding(.horizontal, 1)
            .padding(.vertical, 1)
        }
        .scrollIndicators(.hidden)
    }

    private func actionButton(title: String,
                              subtitle: String,
                              icon: String,
                              tint: Color,
                              enabled: Bool,
                              action: @escaping () -> Void) -> some View {
        let colors: [Color] = enabled
            ? [tint.opacity(0.96), tint.opacity(0.55)]
            : [.white.opacity(0.12), .white.opacity(0.05)]

        return Button(action: action) {
            VStack(spacing: 1) {
                Image(systemName: icon)
                    .font(.system(size: 15, weight: .heavy))
                Text(title)
                    .font(.system(size: 15, weight: .heavy, design: .rounded))
                Text(subtitle)
                    .font(.system(size: 7.5, weight: .semibold))
                    .opacity(0.72)
            }
            .frame(maxWidth: .infinity, minHeight: 54)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(enabled ? Color.white : Color.white.opacity(0.35))
        .background(LinearGradient(colors: colors,
                                   startPoint: .topLeading,
                                   endPoint: .bottomTrailing),
                    in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(LinearGradient(colors: [.white.opacity(0.42), .white.opacity(0.05)],
                                             startPoint: .topLeading,
                                             endPoint: .bottomTrailing),
                              lineWidth: 0.8)
        }
        .shadow(color: tint.opacity(enabled ? 0.36 : 0), radius: 8, y: 4)
        .disabled(!enabled)
    }

    private var stopButton: some View {
        Button {
            session.stopMove()
        } label: {
            HStack(spacing: 5) {
                Image(systemName: "stop.fill")
                    .font(.system(size: 13, weight: .heavy))
                Text("STOPPA")
                    .font(.system(size: 15, weight: .heavy, design: .rounded))
            }
            .frame(maxWidth: .infinity, minHeight: 54)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(.white)
        .background(LinearGradient(colors: [Color.red.opacity(0.96), Color.red.opacity(0.55)],
                                   startPoint: .topLeading,
                                   endPoint: .bottomTrailing),
                    in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(LinearGradient(colors: [.white.opacity(0.42), .white.opacity(0.05)],
                                             startPoint: .topLeading,
                                             endPoint: .bottomTrailing),
                              lineWidth: 0.8)
        }
        .shadow(color: Color.red.opacity(0.36), radius: 8, y: 4)
    }

    private func levelRow(enabled: Bool) -> some View {
        let on = service.levelControlEnabled
        let tint: Color = on ? .green : .orange

        return HStack(spacing: 7) {
            ZStack {
                Circle()
                    .fill(tint.opacity(0.18))
                    .frame(width: 27, height: 27)
                Image(systemName: "car.fill")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(tint)
            }

            VStack(alignment: .leading, spacing: 0) {
                Text("Nivåreglering")
                    .font(.system(size: 10.5, weight: .semibold))
                Text(on ? "På" : "Av – kör inte")
                    .font(.system(size: 8, weight: .medium))
                    .foregroundStyle(on ? Color.white.opacity(0.5) : Color.orange)
            }

            Spacer(minLength: 2)

            Toggle("Nivåreglering", isOn: levelControlBinding)
                .labelsHidden()
                .tint(tint)
                .scaleEffect(0.82)
                .disabled(!enabled)
        }
        .padding(.horizontal, 8)
        .frame(height: 42)
        .glassCard(cornerRadius: 15, tint: tint)
        .opacity(enabled ? 1 : 0.5)
    }

    private var levelControlBinding: Binding<Bool> {
        Binding(
            get: { service.levelControlEnabled },
            set: { on in
                Task { await session.setLevelControl(on) }
            }
        )
    }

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

    // MARK: - Secondary menu

    /// watchOS has no `Menu`, so the two secondary actions live in a sheet.
    private var watchMenu: some View {
        ZStack {
            background

            ScrollView {
                VStack(spacing: 7) {
                    Text("KONTROLL")
                        .font(.system(size: 8, weight: .heavy))
                        .tracking(1.4)
                        .foregroundStyle(.white.opacity(0.4))
                        .padding(.bottom, 2)

                    menuButton("Läs nu", icon: "arrow.clockwise") {
                        session.retry()
                    }

                    menuButton("Spara normalhöjd", icon: "square.and.arrow.down") {
                        Task { await session.saveNormalHeight() }
                    }

                    Button("Stäng") {
                        showMenu = false
                    }
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.55))
                    .padding(.top, 2)

                    Text(AppInfo.build)
                        .font(.system(size: 8, weight: .medium))
                        .foregroundStyle(.white.opacity(0.28))
                }
                .padding(.horizontal, 5)
                .padding(.vertical, 6)
            }
        }
    }

    private func menuButton(_ title: String,
                            icon: String,
                            action: @escaping () -> Void) -> some View {
        Button {
            showMenu = false
            action()
        } label: {
            HStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.system(size: 12, weight: .semibold))
                Text(title)
                    .font(.system(size: 12, weight: .semibold))
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10)
            .frame(maxWidth: .infinity, minHeight: 38)
            .foregroundStyle(.white)
            .contentShape(Rectangle())
            .glassCard(cornerRadius: 14)
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Glass

/// A watchOS-friendly Liquid Glass approximation: translucent material,
/// a faint tint, a specular top-left border and a soft drop shadow.
private struct GlassCardModifier: ViewModifier {
    let cornerRadius: CGFloat
    var tint: Color = .white

    func body(content: Content) -> some View {
        content
            .background {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(.ultraThinMaterial)
                    .overlay {
                        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                            .fill(LinearGradient(colors: [tint.opacity(0.14), .clear],
                                                 startPoint: .topLeading,
                                                 endPoint: .bottomTrailing))
                    }
            }
            .overlay {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(LinearGradient(colors: [.white.opacity(0.34), .white.opacity(0.04)],
                                                 startPoint: .topLeading,
                                                 endPoint: .bottomTrailing),
                                  lineWidth: 0.8)
            }
            .shadow(color: .black.opacity(0.35), radius: 6, x: 0, y: 3)
    }
}

private extension View {
    func glassCard(cornerRadius: CGFloat, tint: Color = .white) -> some View {
        modifier(GlassCardModifier(cornerRadius: cornerRadius, tint: tint))
    }
}
