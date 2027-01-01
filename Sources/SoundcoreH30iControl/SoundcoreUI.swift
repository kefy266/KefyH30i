import AppKit
import SwiftUI
import CoreAudio
import CoreGraphics

extension Color {
    init(hex: UInt32, opacity: Double = 1) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255,
                  opacity: opacity)
    }
}

/// Dark palette sampled from the official soundcore app screenshots.
private enum SCStyle {
    static let bg       = Color(hex: 0x07090E)
    static let card     = Color(hex: 0x14181F)
    static let cardSoft = Color(hex: 0x1C212B)
    static let navy     = Color(hex: 0x122238)
    static let line     = Color.white.opacity(0.08)
    static let blue     = Color(hex: 0x1B4CE8)
    static let blueDeep = Color(hex: 0x1030B0)
    static let cyan     = Color(hex: 0x12B8E8)
    static let text     = Color.white
    static let sub      = Color(hex: 0x8E98A8)
    static let warn     = Color(hex: 0xF0A63A)
}

private struct SCCard<Content: View>: View {
    var padding: CGFloat = 18
    @ViewBuilder var content: Content
    var body: some View {
        content
            .padding(padding)
            .background(SCStyle.card)
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous)
                .stroke(SCStyle.line, lineWidth: 1))
    }
}

// MARK: - Tabs

private enum SCTab: String, CaseIterable {
    case home = "Ana Sayfa"
    case sound = "Ses"
    case device = "Cihaz"

    var icon: String {
        switch self {
        case .home: return "house.fill"
        case .sound: return "slider.vertical.3"
        case .device: return "gearshape.fill"
        }
    }
}

private enum SoundSection: String, CaseIterable {
    case effects = "Ses Efektleri"
    case eq = "Ekolayzır"
}

private final class UIState: ObservableObject {
    @Published var tab: SCTab = .sound
    @Published var soundSection: SoundSection = .effects
}

// MARK: - Curated sound-effect cards

private struct CuratedCard: Identifiable {
    let id: UInt16
    let title: String
    let top: UInt32
    let bottom: UInt32
    let glow: UInt32
    let kind: Int
}

private enum CuratedEffects {
    /// Layout and card count match the official soundcore "Curated Sound Effects" grid.
    static let cards: [CuratedCard] = [
        CuratedCard(id: 0x0000, title: "soundcore Signature", top: 0x4A5566, bottom: 0x1B283A, glow: 0x9FB6CC, kind: 0),
        CuratedCard(id: 0x0005, title: "Net Vokal",             top: 0x394A5E, bottom: 0x142135, glow: 0x6FC5F0, kind: 1),
        CuratedCard(id: EQPresets.bassUpID, title: "Güçlü Bas", top: 0x162C52, bottom: 0x08172C, glow: 0x2A7BFF, kind: 2),
        CuratedCard(id: 0x000D, title: "Sakin ve Yumuşak",      top: 0xA96B45, bottom: 0x3B2220, glow: 0xFFB47A, kind: 3),
        CuratedCard(id: 0x0011, title: "Rock",                  top: 0x5A4A57, bottom: 0x201B2B, glow: 0xC48AD8, kind: 4),
        CuratedCard(id: 0x000B, title: "Caz",                   top: 0x2E4A72, bottom: 0x101D36, glow: 0x6FA6FF, kind: 5),
        CuratedCard(id: 0x000A, title: "Hip-Hop",               top: 0x6B3E52, bottom: 0x221424, glow: 0xE88BB4, kind: 6),
        CuratedCard(id: 0x0001, title: "Akustik",               top: 0x2B5C58, bottom: 0x102626, glow: 0x62D9C8, kind: 7),
    ]
}

private struct CardArt: View {
    let card: CuratedCard

    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(hex: card.top), Color(hex: card.bottom)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            Circle()
                .fill(RadialGradient(colors: [Color(hex: card.glow).opacity(0.55),
                                              Color(hex: card.glow).opacity(0)],
                                     center: .center, startRadius: 4, endRadius: 90))
                .frame(width: 180, height: 180)
                .offset(x: card.kind % 2 == 0 ? 38 : -34, y: -28)
            Circle()
                .fill(RadialGradient(colors: [Color(hex: card.glow).opacity(0.28),
                                              Color(hex: card.glow).opacity(0)],
                                     center: .center, startRadius: 2, endRadius: 70))
                .frame(width: 140, height: 140)
                .offset(x: card.kind % 2 == 0 ? -46 : 42, y: 36)
            // Subtle concentric wave motif, like the artwork in the soundcore app.
            ForEach(0..<3, id: \.self) { i in
                Circle()
                    .stroke(Color.white.opacity(0.10 - Double(i) * 0.025), lineWidth: 1)
                    .frame(width: 70 + CGFloat(i) * 44, height: 70 + CGFloat(i) * 44)
                    .offset(y: 6)
            }
            LinearGradient(colors: [Color.clear, Color.black.opacity(0.45)],
                           startPoint: .center, endPoint: .bottom)
        }
    }
}

// MARK: - Headphone illustration

private final class BoolBox: ObservableObject {
    @Published var value: Bool
    init(_ value: Bool) { self.value = value }
}

private struct HeadphoneArt: View {
    let connected: Bool
    @StateObject private var pulse = BoolBox(false)

    var body: some View {
        ZStack {
            Circle()
                .fill(RadialGradient(colors: [SCStyle.cyan.opacity(connected ? 0.24 : 0.05),
                                              SCStyle.cyan.opacity(0)],
                                     center: .center, startRadius: 6, endRadius: 98))
                .frame(width: 190, height: 190)
                .scaleEffect(pulse.value ? 1.06 : 0.94)
                .animation(.easeInOut(duration: 2.8).repeatForever(autoreverses: true), value: pulse.value)
            Path { p in
                p.addArc(center: CGPoint(x: 90, y: 92), radius: 58,
                         startAngle: .degrees(180), endAngle: .degrees(360), clockwise: false)
            }
            .stroke(LinearGradient(colors: [Color(hex: 0x3A404C), Color(hex: 0x70798A), Color(hex: 0x3A404C)],
                                   startPoint: .leading, endPoint: .trailing),
                    style: StrokeStyle(lineWidth: 13, lineCap: .round))
            .frame(width: 180, height: 180)
            Path { p in
                p.addArc(center: CGPoint(x: 90, y: 92), radius: 51,
                         startAngle: .degrees(198), endAngle: .degrees(342), clockwise: false)
            }
            .stroke(Color(hex: 0x1B2028), style: StrokeStyle(lineWidth: 5, lineCap: .round))
            .frame(width: 180, height: 180)
            HStack(spacing: 0) {
                earcup(flip: false)
                Spacer().frame(width: 104)
                earcup(flip: true)
            }
            .frame(width: 180, height: 180)
        }
        .frame(width: 190, height: 175)
        .onAppear { pulse.value = true }
    }

    private func earcup(flip: Bool) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(LinearGradient(colors: [Color(hex: 0x424956), Color(hex: 0x1B2029)],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
                .frame(width: 42, height: 70)
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color(hex: 0x262C36))
                .frame(width: 32, height: 58)
                .offset(x: flip ? -4 : 4)
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(SCStyle.cyan.opacity(connected ? 0.8 : 0.2), lineWidth: 1.5)
                .frame(width: 28, height: 54)
                .offset(x: flip ? -5 : 5)
            Circle()
                .fill(SCStyle.cyan.opacity(connected ? 0.95 : 0.25))
                .frame(width: 5, height: 5)
                .offset(x: flip ? -5 : 5)
                .shadow(color: SCStyle.cyan.opacity(connected ? 0.8 : 0), radius: 4)
        }
    }
}

// MARK: - Main view

struct ContentView: View {
    @ObservedObject var model: AppModel
    @ObservedObject var soundcore: SoundcoreController
    @StateObject private var ui = UIState()

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider().background(SCStyle.line)

            ScrollView {
                Group {
                    switch ui.tab {
                    case .home: homeTab
                    case .sound: soundTab
                    case .device: deviceTab
                    }
                }
                .padding(22)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(SCStyle.bg)

            Divider().background(SCStyle.line)
            tabBar
        }
        .background(SCStyle.bg)
        .foregroundColor(SCStyle.text)
        .frame(width: 900, height: 820)
        .preferredColorScheme(.dark)
    }

    private var header: some View {
        HStack(spacing: 12) {
            HStack(spacing: 0) {
                Text("soundcore")
                    .font(.system(size: 19, weight: .bold, design: .rounded))
                    .tracking(-0.6)
                Circle().fill(SCStyle.cyan).frame(width: 4, height: 4).offset(y: -7)
            }
            Text("|  H30i")
                .font(.system(size: 13, weight: .medium))
                .foregroundColor(SCStyle.sub)
            Spacer()
            if let b = model.info.battery {
                HStack(spacing: 6) {
                    Image(systemName: batteryIcon(b))
                        .foregroundColor(b <= 20 ? SCStyle.warn : SCStyle.cyan)
                    Text("\(b)%")
                        .font(.system(size: 12, weight: .semibold))
                }
                .padding(.horizontal, 11).padding(.vertical, 6)
                .background(SCStyle.cardSoft)
                .clipShape(Capsule())
            }
            HStack(spacing: 6) {
                Circle()
                    .fill(model.info.connected ? SCStyle.cyan : SCStyle.sub)
                    .frame(width: 7, height: 7)
                Text(model.info.connected ? "Bağlı" : "Bağlı değil")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(model.info.connected ? SCStyle.cyan : SCStyle.sub)
            }
            Button { model.refresh() } label: {
                Image(systemName: "arrow.clockwise").font(.system(size: 13))
            }
            .buttonStyle(.plain)
            .foregroundColor(SCStyle.sub)
            .help("Yenile")
        }
        .padding(.horizontal, 22).padding(.vertical, 14)
        .background(SCStyle.bg)
    }

    private var tabBar: some View {
        HStack(spacing: 0) {
            ForEach(SCTab.allCases, id: \.self) { t in
                Button { ui.tab = t } label: {
                    VStack(spacing: 4) {
                        Image(systemName: t.icon).font(.system(size: 17))
                        Text(t.rawValue).font(.system(size: 11, weight: .medium))
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                    .foregroundColor(ui.tab == t ? SCStyle.cyan : SCStyle.sub)
                }
                .buttonStyle(.plain)
            }
        }
        .background(SCStyle.card)
    }

    // MARK: Home

    private var homeTab: some View {
        VStack(spacing: 16) {
            // Hero banner, styled after the soundcore HearID banner
            ZStack(alignment: .leading) {
                LinearGradient(colors: [Color(hex: 0x2B3B78), Color(hex: 0x16294B), Color(hex: 0x101A2E)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                Circle()
                    .fill(RadialGradient(colors: [SCStyle.cyan.opacity(0.30), SCStyle.cyan.opacity(0)],
                                         center: .center, startRadius: 4, endRadius: 130))
                    .frame(width: 260, height: 260)
                    .offset(x: 620, y: -80)
                HStack {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("soundcore H30i")
                            .font(.system(size: 26, weight: .bold, design: .rounded))
                        Text("Your Sound, Expertly Crafted")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundColor(Color.white.opacity(0.78))
                        HStack(spacing: 8) {
                            if let b = model.info.battery {
                                metaPill("\(b)% Pil")
                            }
                            metaPill("FW \(model.info.firmware)")
                            if let r = model.info.rssi { metaPill("\(r) dBm") }
                        }
                        .padding(.top, 4)
                    }
                    Spacer()
                    HeadphoneArt(connected: model.info.connected)
                }
                .padding(22)
            }
            .frame(height: 204)
            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous)
                .stroke(Color.white.opacity(0.10), lineWidth: 1))

            HStack(spacing: 12) {
                actionTile(icon: "slider.vertical.3", title: "Ekolayzır",
                           subtitle: EQPresets.preset(for: soundcore.eq.presetID)?.name ?? "Özel") {
                    ui.tab = .sound
                    ui.soundSection = .eq
                }
                actionTile(icon: "bolt.fill", title: "BassUp",
                           subtitle: soundcore.bassUp ? "Açık" : "Kapalı", active: soundcore.bassUp) {
                    ui.tab = .sound
                    ui.soundSection = .effects
                }
                actionTile(icon: "backward.fill.2", title: "Medya", subtitle: "Oynat / Duraklat") {
                    model.mediaKey(16, label: "Oynat / Duraklat")
                }
                actionTile(icon: "hifispeaker.fill", title: "Ses Çıkışı",
                           subtitle: model.info.audioOutput) {
                    ui.tab = .device
                }
            }

            SCCard {
                VStack(alignment: .leading, spacing: 12) {
                    sectionTitle("MEDYA KONTROLÜ")
                    HStack(spacing: 12) {
                        mediaButton("backward.fill", label: "Önceki parça", code: 18, primary: false)
                        mediaButton("playpause.fill", label: "Oynat / Duraklat", code: 16, primary: true)
                        mediaButton("forward.fill", label: "Sonraki parça", code: 17, primary: false)
                        Spacer()
                        HStack(spacing: 10) {
                            Image(systemName: "speaker.fill").foregroundColor(SCStyle.sub)
                            Slider(value: Binding(get: { model.volume },
                                                  set: { model.setVolume($0) }), in: 0...1)
                                .tint(SCStyle.cyan)
                                .frame(width: 190)
                            Text("\(Int(model.volume * 100))%")
                                .font(.caption).foregroundColor(SCStyle.sub)
                                .frame(width: 36, alignment: .trailing)
                        }
                    }
                }
            }

            channelBanner
            statusBar
        }
    }

    // MARK: Sound

    private var soundTab: some View {
        VStack(spacing: 16) {
            Picker("", selection: $ui.soundSection) {
                ForEach(SoundSection.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .tint(SCStyle.blue)
            .labelsHidden()

            if ui.soundSection == .effects { effectsTab } else { eqTab }
            statusBar
        }
    }

    private var effectsTab: some View {
        VStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 12) {
                sectionTitle("CURATED SOUND EFFECTS")
                Text("Ses Profilleri")
                    .font(.system(size: 20, weight: .bold, design: .rounded))
                LazyVGrid(columns: [GridItem(.fixed(258), spacing: 14),
                                    GridItem(.fixed(258), spacing: 14),
                                    GridItem(.fixed(258), spacing: 14)], spacing: 14) {
                    ForEach(CuratedEffects.cards) { card in
                        curatedCard(card)
                    }
                    createCard
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            VStack(alignment: .leading, spacing: 12) {
                sectionTitle("SOUND ENHANCEMENT")
                soundEnhancementBanner
            }

            channelBanner
        }
    }

    private func curatedCard(_ card: CuratedCard) -> some View {
        let selected = soundcore.eq.presetID == card.id
        return ZStack(alignment: .bottomLeading) {
            CardArt(card: card)
            VStack(alignment: .leading, spacing: 10) {
                Text(card.title)
                    .font(.system(size: 15, weight: .semibold, design: .rounded))
                    .shadow(color: Color.black.opacity(0.4), radius: 4)
                Button {
                    if let preset = EQPresets.preset(for: card.id) {
                        soundcore.selectPreset(preset)
                    }
                } label: {
                    Text(selected ? "Uygulandı" : "Uygula")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(.white)
                        .padding(.horizontal, 16).padding(.vertical, 6)
                        .background(selected ? SCStyle.blue : Color.white.opacity(0.20))
                        .clipShape(Capsule())
                        .overlay(Capsule().stroke(Color.white.opacity(0.25), lineWidth: 1))
                }
                .buttonStyle(.plain)
            }
            .padding(14)
        }
        .frame(width: 258, height: 142)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous)
            .stroke(selected ? SCStyle.cyan : Color.white.opacity(0.08), lineWidth: selected ? 2 : 1))
    }

    private var createCard: some View {
        Button {
            soundcore.setCustomGain(soundcore.eq.gains[0], at: 0)
            ui.soundSection = .eq
        } label: {
            ZStack {
                LinearGradient(colors: [Color(hex: 0x172338), Color(hex: 0x0E1522)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                VStack(spacing: 8) {
                    Image(systemName: "plus")
                        .font(.system(size: 28, weight: .light))
                        .foregroundColor(SCStyle.cyan)
                    Text("Oluştur")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(Color.white.opacity(0.9))
                }
            }
            .frame(width: 258, height: 142)
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(Color.white.opacity(0.12), lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    private var soundEnhancementBanner: some View {
        HStack(spacing: 16) {
            ZStack {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(LinearGradient(colors: [SCStyle.blue, SCStyle.blueDeep],
                                         startPoint: .topLeading, endPoint: .bottomTrailing))
                    .frame(width: 52, height: 52)
                Image(systemName: "bolt.fill").font(.system(size: 22)).foregroundColor(.white)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text("BassUp")
                    .font(.system(size: 17, weight: .bold, design: .rounded))
                Text("Bas tepkisini güçlendirir, düşük frekansları canlandırır.")
                    .font(.caption)
                    .foregroundColor(Color.white.opacity(0.65))
            }
            Spacer()
            SCToggle(isOn: soundcore.bassUp) { soundcore.toggleBassUp() }
        }
        .padding(18)
        .background(LinearGradient(colors: [Color(hex: 0x1B3E9E), Color(hex: 0x122C72)],
                                   startPoint: .leading, endPoint: .trailing))
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous)
            .stroke(Color.white.opacity(0.10), lineWidth: 1))
    }

    private var eqTab: some View {
        VStack(spacing: 16) {
            SCCard {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        VStack(alignment: .leading, spacing: 3) {
                            sectionTitle("EQUALIZER")
                            Text(EQPresets.preset(for: soundcore.eq.presetID)?.name ?? "Özel EQ")
                                .font(.system(size: 20, weight: .bold, design: .rounded))
                                .foregroundColor(SCStyle.cyan)
                        }
                        Spacer()
                        Button("Sıfırla") { soundcore.selectPreset(EQPresets.list[0]) }
                            .buttonStyle(SCChipButton())
                    }
                    EQGraph(gains: soundcore.eq.gains).frame(height: 120)
                    EQBandSliders(gains: soundcore.eq.gains) { idx, val in
                        soundcore.setCustomGain(val, at: idx)
                    }
                    .frame(height: 185)
                }
            }

            SCCard {
                VStack(alignment: .leading, spacing: 12) {
                    sectionTitle("TÜM PROFİLLER  ·  \(EQPresets.list.count)")
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 10)], spacing: 10) {
                        ForEach(EQPresets.list) { p in
                            let selected = soundcore.eq.presetID == p.id
                            Button { soundcore.selectPreset(p) } label: {
                                HStack(spacing: 8) {
                                    Image(systemName: p.id == EQPresets.bassUpID ? "bolt.fill" : "music.note")
                                        .font(.caption)
                                        .foregroundColor(selected ? SCStyle.cyan : SCStyle.sub)
                                    Text(p.name)
                                        .font(.system(size: 12, weight: .medium))
                                        .lineLimit(1)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, 12).padding(.vertical, 9)
                                .background(selected ? SCStyle.blue.opacity(0.28) : SCStyle.cardSoft)
                                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .stroke(selected ? SCStyle.cyan : SCStyle.line,
                                            lineWidth: selected ? 1.5 : 1))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            channelBanner
        }
    }

    // MARK: Device

    private var deviceTab: some View {
        VStack(spacing: 16) {
            SCCard {
                VStack(alignment: .leading, spacing: 12) {
                    sectionTitle("KULAKLIK AYARLARI")
                    effectRow(icon: "bolt.fill", title: "BassUp",
                              subtitle: "Bas güçlendirme efekti",
                              isOn: soundcore.bassUp) { _ in soundcore.toggleBassUp() }
                    Divider().background(SCStyle.line)
                    effectRow(icon: "battery.25", title: "Düşük Pil Uyarısı",
                              subtitle: "Pil azaldığında sesli uyarı verir",
                              isOn: soundcore.lowBatteryPrompt) { soundcore.setLowBatteryPrompt($0) }
                    Divider().background(SCStyle.line)
                    effectRow(icon: "dot.radiowaves.left.and.right", title: "Çift Cihaz Bağlantısı",
                              subtitle: "İki cihaza aynı anda bağlanmayı etkinleştirir",
                              isOn: soundcore.dualConnection) { soundcore.setDualConnection($0) }
                }
            }

            SCCard {
                VStack(alignment: .leading, spacing: 12) {
                    sectionTitle("CİHAZ BİLGİLERİ")
                    infoRow("Adres", model.info.address)
                    infoRow("Firmware", model.info.firmware)
                    infoRow("RSSI", model.info.rssi.map { "\($0) dBm" } ?? "-")
                    infoRow("Çıkış", model.info.audioOutput)
                    infoRow("Giriş", model.info.audioInput)
                    infoRow("Servisler", model.info.services)
                    HStack(spacing: 10) {
                        Button(model.info.connected ? "Bağlantıyı Kes" : "Bağlan") { model.toggleConnection() }
                            .buttonStyle(SCPrimaryButton())
                            .disabled(model.isBusy)
                        Button("Kulaklığa Geç") { model.selectH30iOutput() }
                            .buttonStyle(SCChipButton())
                        Button("Mikrofon") { model.useAsInput() }
                            .buttonStyle(SCChipButton())
                        Spacer()
                        Button("Kopyala") { model.copyInfo() }
                            .buttonStyle(SCChipButton())
                    }
                    .padding(.top, 4)
                }
            }

            SCCard {
                VStack(alignment: .leading, spacing: 12) {
                    sectionTitle("SES ÇIKIŞI")
                    HStack {
                        Text("Hedef").foregroundColor(SCStyle.sub).frame(width: 48, alignment: .leading)
                        Picker("", selection: Binding(get: { model.selectedOutputID },
                                                      set: { model.setOutputDevice($0) })) {
                            ForEach(model.audioDevices.filter { $0.isOutput }) { Text($0.name).tag($0.id) }
                        }
                        .labelsHidden()
                        Spacer()
                    }
                    HStack(spacing: 10) {
                        Image(systemName: "speaker.fill").foregroundColor(SCStyle.sub)
                        Slider(value: Binding(get: { model.volume },
                                              set: { model.setVolume($0) }), in: 0...1)
                            .tint(SCStyle.cyan)
                        Text("\(Int(model.volume * 100))%")
                            .font(.caption).foregroundColor(SCStyle.sub).frame(width: 36, alignment: .trailing)
                    }
                    HStack(spacing: 10) {
                        Button("Bluetooth Ayarları") { model.openBluetoothSettings() }
                            .buttonStyle(SCChipButton())
                        Button("Ses Ayarları") { model.openSoundSettings() }
                            .buttonStyle(SCChipButton())
                        Button("SDP İncele") { model.inspectSDP() }
                            .buttonStyle(SCChipButton())
                    }
                    if model.showInspection {
                        ScrollView {
                            Text(model.inspectionText.isEmpty ? "Okunuyor..." : model.inspectionText)
                                .font(.system(.caption2, design: .monospaced))
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .frame(height: 120).padding(10)
                        .background(SCStyle.cardSoft)
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                    }
                }
            }
            statusBar
        }
    }

    // MARK: Shared

    private var channelBanner: some View {
        SCCard(padding: 14) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: soundcore.channelAvailable ? "checkmark.circle.fill" : "info.circle.fill")
                    .foregroundColor(soundcore.channelAvailable ? SCStyle.cyan : SCStyle.warn)
                VStack(alignment: .leading, spacing: 4) {
                    Text(soundcore.linkState)
                        .font(.system(size: 12, weight: .semibold))
                    if !soundcore.channelAvailable {
                        Text("macOS, H30i'nin özel RFCOMM 10 kontrol kanalını açmıyor. EQ ve efektler şimdilik yalnızca önizleme olarak çalışıyor; kulaklığa yazmak için kanalın açılması gerekir.")
                            .font(.caption2)
                            .foregroundColor(SCStyle.sub)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if !soundcore.lastCommand.isEmpty && soundcore.lastCommand != "-" {
                        Text(soundcore.lastCommand)
                            .font(.system(.caption2, design: .monospaced))
                            .foregroundColor(SCStyle.sub)
                            .lineLimit(1)
                    }
                }
                Spacer()
                Button("Yeniden Dene") { soundcore.connect { msg in model.status = msg } }
                    .buttonStyle(SCChipButton())
            }
        }
    }

    private var statusBar: some View {
        HStack(spacing: 8) {
            Circle().fill(SCStyle.cyan).frame(width: 5, height: 5)
            Text(model.status)
                .font(.caption)
                .foregroundColor(SCStyle.sub)
            Spacer()
        }
    }

    private func sectionTitle(_ s: String) -> some View {
        Text(s)
            .font(.system(size: 10, weight: .bold))
            .tracking(1.4)
            .foregroundColor(SCStyle.sub)
    }

    private func metaPill(_ s: String) -> some View {
        Text(s)
            .font(.system(size: 11, weight: .medium))
            .foregroundColor(Color.white.opacity(0.85))
            .padding(.horizontal, 10).padding(.vertical, 4)
            .background(Color.white.opacity(0.12))
            .clipShape(Capsule())
    }

    private func infoRow(_ k: String, _ v: String) -> some View {
        HStack(alignment: .top) {
            Text(k).foregroundColor(SCStyle.sub).frame(width: 82, alignment: .leading)
            Text(v).textSelection(.enabled)
            Spacer()
        }.font(.system(size: 12))
    }

    private func actionTile(icon: String, title: String, subtitle: String,
                            active: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 8) {
                ZStack {
                    Circle()
                        .fill(active ? SCStyle.blue : SCStyle.blue.opacity(0.24))
                        .frame(width: 38, height: 38)
                    Image(systemName: icon)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundColor(active ? .white : SCStyle.cyan)
                }
                Text(title)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(SCStyle.text)
                Text(subtitle)
                    .font(.caption2)
                    .foregroundColor(SCStyle.sub)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, minHeight: 118, alignment: .topLeading)
            .padding(14)
            .background(SCStyle.card)
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(active ? SCStyle.cyan.opacity(0.7) : SCStyle.line, lineWidth: 1))
        }.buttonStyle(.plain)
    }

    private func mediaButton(_ icon: String, label: String, code: CGKeyCode, primary: Bool) -> some View {
        Button { model.mediaKey(code, label: label) } label: {
            Image(systemName: icon)
                .font(.system(size: primary ? 17 : 15))
                .foregroundColor(primary ? .white : SCStyle.text)
                .frame(width: primary ? 46 : 40, height: primary ? 46 : 40)
                .background(primary ? SCStyle.blue : SCStyle.cardSoft)
                .clipShape(Circle())
        }
        .buttonStyle(.plain)
        .help(label)
    }

    private func effectRow(icon: String, title: String, subtitle: String,
                           isOn: Bool, toggle: @escaping (Bool) -> Void) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 18))
                .foregroundColor(isOn ? SCStyle.cyan : SCStyle.sub)
                .frame(width: 30)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 14, weight: .semibold))
                Text(subtitle).font(.caption).foregroundColor(SCStyle.sub)
            }
            Spacer()
            SCToggle(isOn: isOn) { toggle(!isOn) }
        }
    }

    private func batteryIcon(_ b: Int) -> String {
        switch b {
        case 0...10: return "battery.0"
        case 11...25: return "battery.25"
        case 26...50: return "battery.50"
        case 51...75: return "battery.75"
        default: return "battery.100"
        }
    }
}

// MARK: - EQ curve & vertical sliders

private struct EQGraph: View {
    let gains: [Int]

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            let mid = h / 2
            let amp = h / 2 - 12
            let pts = gains.enumerated().map { i, g in
                CGPoint(x: (CGFloat(i) + 0.5) / CGFloat(gains.count) * w,
                        y: mid - CGFloat(g) / 60 * amp)
            }
            let path = smoothPath(pts)
            let filled = Path { p in
                p.addPath(path)
                p.addLine(to: CGPoint(x: w, y: h))
                p.addLine(to: CGPoint(x: 0, y: h))
                p.closeSubpath()
            }
            ZStack {
                ForEach([-6, -3, 0, 3, 6], id: \.self) { db in
                    let y = mid - CGFloat(db * 10) / 60 * amp
                    Path { p in
                        p.move(to: CGPoint(x: 0, y: y))
                        p.addLine(to: CGPoint(x: w, y: y))
                    }
                    .stroke(Color.white.opacity(db == 0 ? 0.16 : 0.08),
                            style: StrokeStyle(lineWidth: 1, dash: db == 0 ? [] : [3, 4]))
                }
                filled.fill(LinearGradient(colors: [SCStyle.cyan.opacity(0.28), SCStyle.cyan.opacity(0.01)],
                                           startPoint: .top, endPoint: .bottom))
                path.stroke(LinearGradient(colors: [SCStyle.cyan, SCStyle.blue],
                                           startPoint: .leading, endPoint: .trailing),
                            style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
                ForEach(pts, id: \.x) { pt in
                    Circle().fill(SCStyle.card)
                        .frame(width: 8, height: 8)
                        .overlay(Circle().stroke(SCStyle.cyan, lineWidth: 2))
                        .position(pt)
                }
                Text("+6").font(.system(size: 9)).foregroundColor(SCStyle.sub).position(x: 12, y: 8)
                Text("0").font(.system(size: 9)).foregroundColor(SCStyle.sub).position(x: 12, y: mid)
                Text("-6").font(.system(size: 9)).foregroundColor(SCStyle.sub).position(x: 12, y: h - 8)
            }
        }
    }

    private func smoothPath(_ pts: [CGPoint]) -> Path {
        var path = Path()
        guard pts.count > 1 else { return path }
        path.move(to: pts[0])
        for i in 1..<pts.count {
            let prev = pts[i - 1]
            let cur = pts[i]
            let middle = CGPoint(x: (prev.x + cur.x) / 2, y: (prev.y + cur.y) / 2)
            path.addQuadCurve(to: middle, control: prev)
            if i == pts.count - 1 { path.addLine(to: cur) }
        }
        return path
    }
}

private struct EQBandSliders: View {
    let gains: [Int]
    let onChange: (Int, Int) -> Void

    var body: some View {
        HStack(spacing: 0) {
            ForEach(0..<gains.count, id: \.self) { i in
                EQBandColumn(index: i, gain: gains[i], onChange: onChange)
                    .frame(maxWidth: .infinity)
            }
        }
    }
}

private final class DragState: ObservableObject {
    var startGain: Int = 0
    var startY: CGFloat = 0
    var active = false
}

private struct EQBandColumn: View {
    let index: Int
    let gain: Int
    let onChange: (Int, Int) -> Void
    @StateObject private var drag = DragState()

    var body: some View {
        VStack(spacing: 6) {
            Text(gain == 0 ? "0" : String(format: "%+.1f", Double(gain) / 10))
                .font(.system(size: 10, weight: .medium, design: .rounded))
                .foregroundColor(gain == 0 ? SCStyle.sub : SCStyle.cyan)
                .frame(height: 14)

            GeometryReader { geo in
                let h = geo.size.height
                let frac = (CGFloat(gain) + 60) / 120
                let knobY = h - frac * h
                ZStack(alignment: .top) {
                    RoundedRectangle(cornerRadius: 5)
                        .fill(SCStyle.cardSoft)
                        .frame(width: 7)
                        .frame(height: h)
                    RoundedRectangle(cornerRadius: 5)
                        .fill(SCStyle.cyan)
                        .frame(width: 7)
                        .frame(height: max(3, h - knobY))
                        .offset(y: knobY)
                    Circle()
                        .fill(SCStyle.card)
                        .frame(width: 17, height: 17)
                        .overlay(Circle().stroke(SCStyle.cyan, lineWidth: 2.5))
                        .shadow(color: SCStyle.cyan.opacity(0.35), radius: 3)
                        .position(x: geo.size.width / 2, y: knobY)
                }
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0)
                    .onChanged { v in
                        if !drag.active {
                            drag.startGain = gain
                            drag.startY = v.startLocation.y
                            drag.active = true
                        }
                        let delta = (drag.startY - v.location.y) / h * 120
                        let val = Int((CGFloat(drag.startGain) + delta).rounded())
                        onChange(index, max(-60, min(60, val)))
                    }
                    .onEnded { _ in drag.active = false })
            }
            .frame(height: 125)

            Text(H30iEQ.frequencies[index])
                .font(.system(size: 10))
                .foregroundColor(SCStyle.sub)
        }
    }
}

// MARK: - Controls

private struct SCToggle: View {
    let isOn: Bool
    let action: () -> Void
    init(isOn: Bool, _ action: @escaping () -> Void) {
        self.isOn = isOn
        self.action = action
    }
    var body: some View {
        Button(action: action) {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(isOn ? SCStyle.blue : Color(hex: 0x353B46))
                .frame(width: 44, height: 26)
                .overlay(
                    Circle().fill(.white).frame(width: 20, height: 20)
                        .offset(x: isOn ? 10 : -10)
                        .shadow(color: Color.black.opacity(0.2), radius: 2)
                )
        }.buttonStyle(.plain)
        .animation(.easeInOut(duration: 0.18), value: isOn)
    }
}

private struct SCPrimaryButton: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: .semibold))
            .padding(.horizontal, 14).padding(.vertical, 8)
            .background(SCStyle.blue)
            .foregroundColor(.white)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .opacity(configuration.isPressed ? 0.8 : 1)
    }
}

private struct SCChipButton: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: .medium))
            .padding(.horizontal, 12).padding(.vertical, 7)
            .background(SCStyle.cardSoft)
            .foregroundColor(SCStyle.text)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(SCStyle.line, lineWidth: 1))
            .opacity(configuration.isPressed ? 0.7 : 1)
    }
}
