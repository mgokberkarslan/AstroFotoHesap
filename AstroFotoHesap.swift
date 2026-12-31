// AstroFotoHesap.swift
// Astrofotoğrafçılık & manzara için Alan Derinliği (DoF), Hiperfokal Mesafe,
// Sonsuz Odakta Ön Plan Netliği ve Yıldız İzi Önleme (NPF / 500 Kuralı) hesaplayıcı.
//
// Tek dosya, harici kütüphane yok (yalnızca macOS sistem çerçeveleri: SwiftUI + AppKit + WebKit).
// "Nasıl ölçülür?" animasyonunun sayfası (HTML) bu dosyadaki guideHTML metnidir.
//
// Doğrudan çalıştırma:   swift AstroFotoHesap.swift
// Derleyip çalıştırma:   swiftc -O -swift-version 5 AstroFotoHesap.swift -o AstroFotoHesap && ./AstroFotoHesap

import SwiftUI
import AppKit
import Foundation
import WebKit
import Combine

// MARK: - Renk & Tema

extension Color {
    init(hex: UInt32, alpha: Double = 1) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255,
                  opacity: alpha)
    }
}

struct Theme {
    let bg: Color
    let panel: Color
    let card: Color
    let field: Color
    let border: Color
    let text: Color
    let secondary: Color
    let accent: Color
    let onAccent: Color
    let sharp: Color
    let blur: Color
    let warn: Color
    let danger: Color
    let ok: Color

    /// Standart karanlık mod (#121212)
    static let dark = Theme(
        bg: Color(hex: 0x121212), panel: Color(hex: 0x181818), card: Color(hex: 0x1E1E1E),
        field: Color(hex: 0x272727), border: Color(hex: 0x303030), text: Color(hex: 0xE8E8E8),
        secondary: Color(hex: 0x9A9A9A), accent: Color(hex: 0x5AB8F5), onAccent: Color(hex: 0x0B0B0B),
        sharp: Color(hex: 0x43A047), blur: Color(hex: 0x2A2A2A), warn: Color(hex: 0xFFB74D),
        danger: Color(hex: 0xEF5350), ok: Color(hex: 0x66BB6A))

    /// Gece görüş modu: tüm metin ve vurgular kırmızı tonlarında (karanlık adaptasyonunu korur)
    static let night = Theme(
        bg: Color(hex: 0x0A0000), panel: Color(hex: 0x100202), card: Color(hex: 0x150303),
        field: Color(hex: 0x1F0505), border: Color(hex: 0x3A0B0B), text: Color(hex: 0xE84545),
        secondary: Color(hex: 0xC23838), accent: Color(hex: 0xFF2E2E), onAccent: Color(hex: 0x0A0000),
        sharp: Color(hex: 0xA51515), blur: Color(hex: 0x240606), warn: Color(hex: 0xFF4A2A),
        danger: Color(hex: 0xFF2020), ok: Color(hex: 0xC02424))
}

// MARK: - Sabit Veriler

struct SensorPreset: Identifiable {
    let id: String
    let name: String
    let w: Double      // mm
    let h: Double      // mm
    let px: Double     // yatay piksel
    let py: Double     // dikey piksel
    let crop: Double
}

let sensorPresets: [SensorPreset] = [
    SensorPreset(id: "sony-apsc-24", name: "Sony APS-C 24 MP", w: 23.5, h: 15.6, px: 6000, py: 4000, crop: 1.5),
    SensorPreset(id: "sony-apsc-26", name: "Sony APS-C 26 MP", w: 23.3, h: 15.5, px: 6192, py: 4128, crop: 1.5),
    SensorPreset(id: "canon-apsc-24", name: "Canon APS-C 24 MP", w: 22.3, h: 14.9, px: 6000, py: 4000, crop: 1.6),
    SensorPreset(id: "ff-24", name: "Full Frame 24 MP", w: 35.9, h: 24.0, px: 6000, py: 4000, crop: 1.0),
    SensorPreset(id: "ff-33", name: "Full Frame 33 MP", w: 35.9, h: 23.9, px: 7008, py: 4672, crop: 1.0),
    SensorPreset(id: "ff-61", name: "Full Frame 61 MP", w: 35.7, h: 23.8, px: 9504, py: 6336, crop: 1.0),
    SensorPreset(id: "mft-20", name: "Micro 4/3 20 MP", w: 17.3, h: 13.0, px: 5184, py: 3888, crop: 2.0),
]

let quickFocals: [Double] = [12, 13, 16, 24, 35, 50]
let quickApertures: [Double] = [1.4, 1.8, 2.0, 2.8, 3.5, 4.0, 5.6, 8.0, 11]

struct ShutterStop {
    let seconds: Double
    let label: String
}

/// 1/3 EV adımlı standart kamera enstantane değerleri (uzundan kısaya)
let shutterStops: [ShutterStop] = {
    let longs: [Double] = [30, 25, 20, 15, 13, 10, 8, 6, 5, 4, 3.2, 2.5, 2, 1.6, 1.3, 1, 0.8, 0.6, 0.5, 0.4, 0.3]
    var stops = longs.map { s -> ShutterStop in
        let label = s == s.rounded() ? String(format: "%.0f sn", s) : String(format: "%.1f sn", s)
        return ShutterStop(seconds: s, label: label)
    }
    let fractions: [Double] = [4, 5, 6, 8, 10, 13, 15, 20, 25, 30, 40, 50, 60, 80, 100, 125, 160, 200, 250, 320, 400, 500]
    stops += fractions.map { ShutterStop(seconds: 1 / $0, label: "1/\(Int($0)) sn") }
    return stops
}()

/// Hesaplanan süreyi AŞMAYAN en yakın standart enstantane (yıldız izi oluşmaması için güvenli taraf).
func recommendShutter(_ t: Double) -> String {
    guard t.isFinite, t > 0 else { return "—" }
    if t > 30 { return String(format: "30 sn (veya Bulb ile %.0f sn)", floor(t)) }
    if let s = shutterStops.first(where: { $0.seconds <= t + 1e-9 }) { return s.label }
    return shutterStops.last!.label
}

// MARK: - Biçimlendirme

func fmtM(_ m: Double) -> String {
    if m.isNaN { return "—" }
    if !m.isFinite { return "∞" }
    if m < 0.01 { return String(format: "%.1f mm", m * 1000) }
    if m < 1 { return String(format: "%.1f cm", m * 100) }
    if m < 10 { return String(format: "%.2f m", m) }
    if m < 100 { return String(format: "%.1f m", m) }
    if m < 10_000 { return String(format: "%.0f m", m) }
    return String(format: "%.1f km", m / 1000)
}

func fmtS(_ s: Double) -> String {
    guard s.isFinite else { return "—" }
    return String(format: "%.1f sn", s)
}

func fmtNum(_ v: Double, _ decimals: Int) -> String {
    var s = String(format: "%.\(decimals)f", v)
    if s.contains(".") {
        while s.hasSuffix("0") { s.removeLast() }
        if s.hasSuffix(".") { s.removeLast() }
    }
    return s
}

// MARK: - Hesaplama Motoru

/// Ön planın yıldızlarla birlikte tek karede net olup olamayacağı
enum ForegroundStatus {
    case sharpAtInfinity    // yıldızlara (∞) odakta ön plan da net
    case sharpAtHyperfocal  // yalnızca hiperfokale odaklanırsa ikisi de net kabul edilir
    case needsStacking      // tek karede mümkün değil
}

/// Çekilen gökyüzü bölgesi; merkez deklinasyonunun mutlak değeriyle (derece)
enum SkyRegion: String, CaseIterable {
    case unsure = "Herhangi bir bölge (en güvenli)"
    case orion = "Orion"
    case milkyWayCore = "Samanyolu merkezi"
    case pole = "Kutup Yıldızı çevresi"
    case aimed = "Konum ve açıyla hesapla"

    var centerDeclination: Double {
        switch self {
        case .unsure, .orion, .aimed: return 0
        case .milkyWayCore: return 29
        case .pole: return 90
        }
    }
}

func compassName(_ deg: Double) -> String {
    let names = ["kuzey", "kuzeydoğu", "doğu", "güneydoğu", "güney", "güneybatı", "batı", "kuzeybatı"]
    return names[Int((deg / 45).rounded()) % 8]
}

enum ResultLevel { case good, caution, bad }

struct ResultLine: Identifiable {
    let text: String
    let level: ResultLevel
    var id: String { text }
}

final class Calc: ObservableObject {
    // Sensör
    @Published var presetID: String = "sony-apsc-24" { didSet { saveEquipment() } }
    @Published var sensorW: Double = 23.5 { didSet { saveEquipment() } }
    @Published var sensorH: Double = 15.6 { didSet { saveEquipment() } }
    @Published var pxW: Double = 6000 { didSet { saveEquipment() } }
    @Published var pxH: Double = 4000 { didSet { saveEquipment() } }
    @Published var crop: Double = 1.5 { didSet { saveEquipment() } }
    // Optik
    @Published var focal: Double = 16 { didSet { saveEquipment() } }
    @Published var aperture: Double = 2.8 { didSet { saveEquipment() } }
    @Published var focusDist: Double = 5.0          // metre
    @Published var focusAtInfinity: Bool = true     // lens yıldızlara (∞) odaklı; focusDist kullanılmaz
    // Modlar
    @Published var pixelMode: Bool = false          // false: Standart, true: Piksel / Yıldız keskinliği
    @Published var hasForeground: Bool = false      // kapalıyken nesne hiçbir hesaba ve görünüme girmez
    @Published var foregroundDist: Double = 3.0     // metre
    @Published var skyRegion: SkyRegion = .unsure
    // Yalnızca "Konum ve açıyla hesapla" seçiliyken kullanılır
    @Published var latitude: Double = 39 + 56.0 / 60 { didSet { UserDefaults.standard.set(latitude, forKey: Self.latitudeKey) } }
    @Published var aimAzimuth: Double = 0           // pusula: 0 = kuzey, 90 = doğu
    @Published var aimAltitude: Double = 20         // kameranın ufuktan açısı
    @Published var nightVision: Bool = false
    @Published var showFormulas: Bool = false
    @Published var showDetails: Bool = false        // sağ panel "Ayrıntılar"

    var theme: Theme { nightVision ? .night : .dark }

    // Yalnızca ekipman hatırlanır; çekim ayarları her açılışta varsayılana döner.
    private static let equipmentKey = "equipment"
    private static let latitudeKey = "latitude"

    init() {
        let d = UserDefaults.standard
        if let l = d.object(forKey: Self.latitudeKey) as? Double, abs(l) <= 90 { latitude = l }
        guard let e = d.dictionary(forKey: Self.equipmentKey) else { return }
        func num(_ k: String, _ range: ClosedRange<Double>) -> Double? {
            guard let v = e[k] as? Double, range.contains(v) else { return nil }
            return v
        }
        if let f = num("focal", 4...800) { focal = f }
        if let a = num("aperture", 0.7...64) { aperture = a }
        let id = e["preset"] as? String
        if let p = sensorPresets.first(where: { $0.id == id }) {
            apply(p)
        } else if id == "custom",
                  let w = num("sensorW", 1...60), let h = num("sensorH", 1...60),
                  let x = num("pxW", 100...20000), let y = num("pxH", 100...20000), let c = num("crop", 0.5...6) {
            presetID = "custom"
            sensorW = w; sensorH = h; pxW = x; pxH = y; crop = c
        }
    }

    private func saveEquipment() {
        UserDefaults.standard.set(["preset": presetID, "sensorW": sensorW, "sensorH": sensorH, "pxW": pxW, "pxH": pxH,
                                   "crop": crop, "focal": focal, "aperture": aperture] as [String: Any],
                                  forKey: Self.equipmentKey)
    }

    func apply(_ p: SensorPreset) {
        presetID = p.id
        sensorW = p.w; sensorH = p.h
        pxW = p.px; pxH = p.py
        crop = p.crop
    }

    /// Sensör alanları elle değiştiğinde ön ayarı "Özel" yapar; istenirse crop factor'ü köşegenden yeniden hesaplar.
    func markCustom(recomputeCrop: Bool) {
        presetID = "custom"
        if recomputeCrop {
            let diag = (sensorW * sensorW + sensorH * sensorH).squareRoot()
            if diag > 0 { crop = ((43.27 / diag) * 100).rounded() / 100 }
        }
    }

    // Piksel boyutu p (µm) = (sensör_genişliği_mm / yatay_piksel) * 1000
    var pitch: Double { pxW > 0 ? (sensorW / pxW) * 1000 : 0 }
    var megapixels: Double { pxW * pxH / 1_000_000 }
    var isFullFrame: Bool { crop >= 0.9 && crop < 1.15 }

    // Bulanıklık çemberi (CoC)
    var cocStandard: Double {
        if isFullFrame { return 0.030 }
        if abs(crop - 1.5) < 0.08 { return 0.019 }
        return ((0.029 / crop) * 1000).rounded() / 1000
    }
    var cocPixel: Double { (pitch * 2) / 1000 }
    var coc: Double { pixelMode ? cocPixel : cocStandard }

    // Hiperfokal: H_mm = f² / (N·c) + f
    func hyperfocalMM(c: Double) -> Double {
        guard c > 0, aperture > 0 else { return .infinity }
        return (focal * focal) / (aperture * c) + focal
    }
    var hMM: Double { hyperfocalMM(c: coc) }
    var hyperfocalM: Double { hMM / 1000 }
    var hyperNearM: Double { (hMM / 2) / 1000 }
    /// Sonsuza (yıldızlara) odaklandığında ön plan netlik başlangıcı
    var starFocusNearM: Double { hMM / 1000 }

    /// "Hiperfokale Ayarla" değeri: cm'ye YUKARI yuvarlanır; aşağı yuvarlansa s < H olur ve sonsuz netlikten çıkardı.
    var hyperfocalFocusM: Double { min(10000, max(0.25, (hyperfocalM * 100).rounded(.up) / 100)) }

    // Manuel odak mesafesine göre sınırlar (s ≤ f fiziksel olarak odaklanamaz → NaN)
    var focusValid: Bool { focusAtInfinity || focusDist * 1000 > focal }
    var focusLabel: String { focusAtInfinity ? "∞" : fmtM(focusDist) }
    var nearLimitM: Double {
        if focusAtInfinity { return starFocusNearM }
        guard focusValid else { return .nan }
        let s = focusDist * 1000
        return (s * (hMM - focal) / (hMM + s - 2 * focal)) / 1000
    }
    var farLimitM: Double {
        if focusAtInfinity { return .infinity }
        guard focusValid else { return .nan }
        let s = focusDist * 1000
        if s >= hMM { return .infinity }
        return (s * (hMM - focal) / (hMM - s)) / 1000
    }
    var dofTotalM: Double { farLimitM - nearLimitM }
    var foregroundInManualFocus: Bool { foregroundDist >= nearLimitM && foregroundDist <= farLimitM }

    // Pozlama süreleri
    var t500: Double { 500 / (focal * crop) }
    /// Kadrajın köşegen görüş açısının yarısı (derece)
    var halfFieldOfView: Double {
        atan((sensorW * sensorW + sensorH * sensorH).squareRoot() / 2 / focal) * 180 / .pi
    }
    // Enlem, pusulada yazdığı gibi derece ve dakika olarak girilir
    private var latitudeMinutesTotal: Int { Int((abs(latitude) * 60).rounded()) }
    var latitudeDegrees: Int { latitudeMinutesTotal / 60 }
    var latitudeMinutes: Int { latitudeMinutesTotal % 60 }
    var latitudeIsSouth: Bool { latitude.sign == .minus }
    func setLatitude(degrees: Int? = nil, minutes: Int? = nil, south: Bool? = nil) {
        let v = min(90, Double(degrees ?? latitudeDegrees) + Double(minutes ?? latitudeMinutes) / 60)
        latitude = (south ?? latitudeIsSouth) ? -v : v
    }

    /// Kameranın baktığı noktanın deklinasyonu: sin δ = sin φ·sin h + cos φ·cos h·cos A
    var aimDeclination: Double {
        let r = Double.pi / 180
        let x = sin(latitude * r) * sin(aimAltitude * r) + cos(latitude * r) * cos(aimAltitude * r) * cos(aimAzimuth * r)
        return asin(min(1, max(-1, x))) / r
    }
    /// Hesapta kullanılan δ. Kadrajın gök ekvatoruna en yakın köşesi alınır; en hızlı kayan yıldızlar oradadır.
    var effectiveDeclination: Double {
        let center = skyRegion == .aimed ? abs(aimDeclination) : skyRegion.centerDeclination
        return min(85, max(0, center - halfFieldOfView))
    }
    var tNPF: Double {
        let cosD = cos(effectiveDeclination * .pi / 180)
        return ((16.856 * aperture) + (0.0997 * focal) + (13.713 * pitch)) / (focal * cosD)
    }
    var tPinpoint: Double { tNPF * 0.8 }

    // Uyarılar
    var foregroundStatus: ForegroundStatus {
        if foregroundDist >= starFocusNearM { return .sharpAtInfinity }
        if foregroundDist >= hyperNearM { return .sharpAtHyperfocal }
        return .needsStacking
    }
    func setFocus(_ d: Double) {
        focusAtInfinity = d.isInfinite
        if d.isFinite { focusDist = d }
    }

    /// Seçilen odağın nesne ve yıldızlar için sonucu
    var focusResults: [ResultLine] {
        guard focusValid else {
            return [ResultLine(text: "Odakladığın mesafe (\(fmtM(focusDist))) lensin odak uzaklığından (\(fmtNum(focal, 1)) mm) büyük olmalı.", level: .bad)]
        }
        var out: [ResultLine] = []
        let stacking = hasForeground && foregroundStatus == .needsStacking
        if hasForeground {
            let name = "En yakın nesne (\(fmtM(foregroundDist)))"
            if foregroundInManualFocus {
                out.append(ResultLine(text: "\(name) net.", level: .good))
            } else if foregroundDist < nearLimitM {
                let tip = foregroundStatus == .sharpAtHyperfocal ? " “En geniş net alan”ı dene." : ""
                out.append(ResultLine(text: "\(name) bulanık: netlik \(fmtM(nearLimitM))'de başlıyor.\(tip)", level: .bad))
            } else {
                out.append(ResultLine(text: "\(name) bulanık: netlik \(fmtM(farLimitM))'de bitiyor.", level: .bad))
            }
        }
        if farLimitM.isFinite {
            out.append(ResultLine(text: "Yıldızlar bulanık: netlik \(fmtM(farLimitM))'de bitiyor. Net olmaları için en az \(fmtM(hyperfocalFocusM))'ye odakla.", level: .bad))
        } else {
            out.append(ResultLine(text: focusAtInfinity ? "Yıldızlar en keskin halinde." : "Yıldızlar net sayılır, yıldızlara odaklarsan daha keskin olur.", level: .good))
        }
        if stacking {
            out.append(ResultLine(text: "Bu nesne ve yıldızlar tek karede birlikte net olmaz: 2 kare çek ya da nesneden en az \(fmtM(hyperNearM)) uzakta dur.", level: .caution))
        }
        return out
    }

    /// Çubuğun orta noktası (m): yalnızca lens ve sensöre bağlı, 1-2-5 dizisine yuvarlanmış.
    /// Diyafram ve netlik seçimi değişince ölçek sabit kalır, çizgiler hareket eder.
    var barMidScale: Double {
        let raw = focal * focal / (2.8 * cocStandard) / 1000
        let base = pow(10, floor(log10(raw)))
        return [1, 2, 5, 10].map { $0 * base }.min { abs(log($0 / raw)) < abs(log($1 / raw)) }!
    }

    /// Airy diski çapının (2.44·λ·N, λ = 0.55 µm) aktif bulanıklık çemberine eşit olduğu diyafram
    var diffractionLimitN: Double { coc * 1000 / (2.44 * 0.55) }
    var diffractionWarning: Bool { aperture > diffractionLimitN }
}

// MARK: - Temel Bileşenler

struct Chip: View {
    @EnvironmentObject var m: Calc
    let label: String
    let selected: Bool
    var fullWidth: Bool = false
    let action: () -> Void

    var body: some View {
        let t = m.theme
        Button(action: action) {
            Text(label)
                .font(.system(size: 12, weight: .semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
                .frame(maxWidth: fullWidth ? .infinity : nil)
                .frame(minWidth: 40)
                .foregroundColor(selected ? t.onAccent : t.text)
                .background(RoundedRectangle(cornerRadius: 6).fill(selected ? t.accent : t.field))
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(selected ? t.accent : t.border, lineWidth: 1))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

struct ThemedSlider: View {
    @EnvironmentObject var m: Calc
    let fraction: Double
    let onChange: (Double) -> Void

    var body: some View {
        let t = m.theme
        GeometryReader { g in
            let w = g.size.width
            let knob: CGFloat = 14
            let x = CGFloat(min(max(fraction.isFinite ? fraction : 0, 0), 1)) * (w - knob)
            ZStack(alignment: .leading) {
                Capsule().fill(t.field).frame(height: 4)
                Capsule().fill(t.accent).frame(width: x + knob / 2, height: 4)
                Circle()
                    .fill(t.accent)
                    .frame(width: knob, height: knob)
                    .overlay(Circle().stroke(t.bg, lineWidth: 2))
                    .offset(x: x)
            }
            .frame(width: w, height: g.size.height)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0).onChanged { v in
                    let f = (v.location.x - knob / 2) / max(w - knob, 1)
                    onChange(Double(min(max(f, 0), 1)))
                }
            )
        }
        .frame(height: 18)
    }
}

struct LinearSlider: View {
    let value: Double
    let range: ClosedRange<Double>
    let step: Double
    let onChange: (Double) -> Void

    var body: some View {
        let span = range.upperBound - range.lowerBound
        ThemedSlider(fraction: (value - range.lowerBound) / span) { f in
            var v = range.lowerBound + f * span
            v = (v / step).rounded() * step
            onChange(min(max(v, range.lowerBound), range.upperBound))
        }
    }
}

struct LogSlider: View {
    let value: Double
    let range: ClosedRange<Double>
    let onChange: (Double) -> Void

    var body: some View {
        let lo = range.lowerBound, hi = range.upperBound
        ThemedSlider(fraction: log(max(value, lo) / lo) / log(hi / lo)) { f in
            var v = lo * pow(hi / lo, f)
            v = v < 10 ? (v * 100).rounded() / 100 : (v * 10).rounded() / 10
            onChange(min(max(v, lo), hi))
        }
    }
}

final class TextBuffer: ObservableObject {
    @Published var text: String = ""
}

struct NumberField: View {
    @EnvironmentObject var m: Calc
    let value: Double
    let range: ClosedRange<Double>
    let decimals: Int
    let unit: String
    let onChange: (Double) -> Void

    // Not: @State yerine küçük bir ObservableObject kullanılıyor; böylece yalnızca
    // Command Line Tools kurulu sistemlerde de (SwiftUI makro eklentisi olmadan) derlenir.
    @StateObject private var buffer = TextBuffer()
    @FocusState private var focused: Bool

    private var text: String {
        get { buffer.text }
        nonmutating set { buffer.text = newValue }
    }

    var body: some View {
        let t = m.theme
        HStack(spacing: 4) {
            TextField("", text: $buffer.text)
                .textFieldStyle(.plain)
                .focused($focused)
                .focusEffectDisabled()
                .multilineTextAlignment(.trailing)
                .foregroundColor(t.text)
                .font(.system(size: 13, weight: .semibold, design: .monospaced))
                .onSubmit { commit(final: true) }
            if !unit.isEmpty {
                Text(unit).font(.system(size: 11)).foregroundColor(t.secondary)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(RoundedRectangle(cornerRadius: 6).fill(t.field))
        .overlay(RoundedRectangle(cornerRadius: 6).stroke(focused ? t.accent : t.border, lineWidth: 1))
        .onAppear { text = fmtNum(value, decimals) }
        .onChange(of: value) { _, newValue in
            // Odaktayken de dışarıdan (düğme, kaydırıcı) gelen değeri yaz; yoksa odak çıkışında eski metin geri uygulanır.
            // Kullanıcının kendi yazdığı metin zaten bu değere eşitse dokunma.
            if !focused || parse() != newValue { text = fmtNum(newValue, decimals) }
        }
        .onChange(of: buffer.text) { _, _ in
            if focused { commit(final: false) }
        }
        .onChange(of: focused) { _, isFocused in
            if !isFocused { commit(final: true) }
        }
    }

    private func parse() -> Double? {
        Double(text.replacingOccurrences(of: ",", with: ".").trimmingCharacters(in: .whitespaces))
    }

    private func commit(final: Bool) {
        if let v = parse(), range.contains(v), v != value { onChange(v) }
        if final {
            let v = parse().map { min(max($0, range.lowerBound), range.upperBound) } ?? value
            if v != value { onChange(v) }
            text = fmtNum(v, decimals)
        }
    }
}

final class OpenFlag: ObservableObject {
    @Published var isOpen: Bool = false
}

struct DropdownOption: Identifiable {
    let id: String
    let label: String
    let selected: Bool
    let action: () -> Void
}

/// Temalı açılır kutu. Sistem menüsü yerine popover: gece modunda beyaz sistem menüsü göz adaptasyonunu bozardı.
struct Dropdown: View {
    @EnvironmentObject var m: Calc
    let label: String
    let options: [DropdownOption]
    var fullWidth: Bool = false
    @StateObject private var flag = OpenFlag()

    var body: some View {
        let t = m.theme
        Button { flag.isOpen.toggle() } label: {
            HStack(spacing: 6) {
                Text(label).font(.system(size: 12, weight: .semibold)).lineLimit(1)
                if fullWidth { Spacer(minLength: 4) }
                Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold)).foregroundColor(t.secondary)
            }
            .foregroundColor(t.text)
            .padding(.horizontal, 9)
            .padding(.vertical, 6)
            .frame(maxWidth: fullWidth ? .infinity : nil)
            .background(RoundedRectangle(cornerRadius: 6).fill(t.field))
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(flag.isOpen ? t.accent : t.border, lineWidth: 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .popover(isPresented: $flag.isOpen, arrowEdge: .bottom) {
            VStack(spacing: 2) {
                ForEach(options) { o in
                    Button { o.action(); flag.isOpen = false } label: {
                        HStack(spacing: 8) {
                            Text(o.label).font(.system(size: 12, weight: .semibold))
                            Spacer(minLength: 12)
                            Image(systemName: "checkmark").font(.system(size: 10, weight: .bold))
                                .opacity(o.selected ? 1 : 0)
                        }
                        .foregroundColor(o.selected ? t.onAccent : t.text)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 6)
                        .background(RoundedRectangle(cornerRadius: 5).fill(o.selected ? t.accent : Color.clear))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(6)
            .frame(minWidth: fullWidth ? 310 : 110)
            .background(t.card)
        }
    }
}

struct Card<Content: View>: View {
    @EnvironmentObject var m: Calc
    let title: String?
    let spacing: CGFloat
    let content: Content

    init(_ title: String? = nil, spacing: CGFloat = 12, @ViewBuilder content: () -> Content) {
        self.title = title
        self.spacing = spacing
        self.content = content()
    }

    var body: some View {
        let t = m.theme
        VStack(alignment: .leading, spacing: spacing) {
            if let title { Text(title).font(.system(size: 14, weight: .bold)).foregroundColor(t.text) }
            content
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 12).fill(t.card))
    }
}

/// Tıklayınca açılan/kapanan başlık
struct DisclosureHeader: View {
    @EnvironmentObject var m: Calc
    let title: String
    let isOpen: Bool
    let action: () -> Void

    var body: some View {
        let t = m.theme
        Button(action: action) {
            HStack(spacing: 7) {
                Image(systemName: isOpen ? "chevron.down" : "chevron.right")
                    .font(.system(size: 10, weight: .bold)).frame(width: 12, alignment: .leading)
                Text(title).font(.system(size: 12.5, weight: .semibold))
                Spacer(minLength: 6)
            }
            .foregroundColor(t.secondary)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// Yan yana iki seçenek
struct Segmented: View {
    @EnvironmentObject var m: Calc
    let left: String
    let right: String
    let isRight: Bool
    let onSelect: (Bool) -> Void

    var body: some View {
        HStack(spacing: 2) {
            part(left, selected: !isRight) { onSelect(false) }
            part(right, selected: isRight) { onSelect(true) }
        }
        .padding(2)
        .background(RoundedRectangle(cornerRadius: 8).fill(m.theme.field))
    }

    private func part(_ label: String, selected: Bool, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(label).font(.system(size: 12, weight: .semibold)).lineLimit(1)
                .foregroundColor(selected ? m.theme.onAccent : m.theme.text)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .frame(maxWidth: .infinity)
                .background(RoundedRectangle(cornerRadius: 6).fill(selected ? m.theme.accent : Color.clear))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Kontrol Paneli

struct SensorPicker: View {
    @EnvironmentObject var m: Calc
    @StateObject private var sizes = OpenFlag()

    private var isCustom: Bool { m.presetID == "custom" }
    private var currentName: String { sensorPresets.first { $0.id == m.presetID }?.name ?? "Özel" }
    private var options: [DropdownOption] {
        sensorPresets.map { p in
            DropdownOption(id: p.id, label: p.name, selected: m.presetID == p.id) { m.apply(p) }
        } + [DropdownOption(id: "custom", label: "Özel (elle gir)", selected: isCustom) { m.presetID = "custom" }]
    }

    var body: some View {
        HStack(spacing: 6) {
            Dropdown(label: currentName, options: options, fullWidth: true)
            if isCustom {
                Chip(label: "Ölçüler…", selected: sizes.isOpen) { sizes.isOpen.toggle() }
                    .popover(isPresented: $sizes.isOpen, arrowEdge: .bottom) { sizeFields }
            }
        }
    }

    /// "Özel" sensör ölçüleri
    private var sizeFields: some View {
        VStack(spacing: 8) {
            pair("Boyut (G × Y)") {
                NumberField(value: m.sensorW, range: 1...60, decimals: 2, unit: "mm") {
                    m.sensorW = $0; m.markCustom(recomputeCrop: true)
                }
                NumberField(value: m.sensorH, range: 1...60, decimals: 2, unit: "mm") {
                    m.sensorH = $0; m.markCustom(recomputeCrop: true)
                }
            }
            pair("Piksel (G × Y)") {
                NumberField(value: m.pxW, range: 100...20000, decimals: 0, unit: "px") {
                    m.pxW = $0.rounded(); m.markCustom(recomputeCrop: false)
                }
                NumberField(value: m.pxH, range: 100...20000, decimals: 0, unit: "px") {
                    m.pxH = $0.rounded(); m.markCustom(recomputeCrop: false)
                }
            }
            pair("Crop factor") {
                NumberField(value: m.crop, range: 0.5...6, decimals: 2, unit: "×") {
                    m.crop = $0; m.markCustom(recomputeCrop: false)
                }
            }
        }
        .padding(12)
        .frame(width: 330)
        .background(m.theme.card)
    }

    private func pair<V: View>(_ label: String, @ViewBuilder _ fields: () -> V) -> some View {
        HStack(spacing: 6) {
            Text(label).font(.system(size: 12)).foregroundColor(m.theme.secondary)
            Spacer(minLength: 4)
            HStack(spacing: 6) { fields() }.frame(width: 206)
        }
    }
}

struct Caption: ViewModifier {
    @EnvironmentObject var m: Calc
    func body(content: Content) -> some View {
        content.font(.system(size: 11)).foregroundColor(m.theme.secondary)
            .lineLimit(1).minimumScaleFactor(0.85)
    }
}

/// Ayar adı ve yanında, üzerine gelince açıklamayı gösteren "i" simgesi
struct SettingLabel: View {
    @EnvironmentObject var m: Calc
    let title: String
    let info: String?
    init(_ title: String, info: String? = nil) {
        self.title = title
        self.info = info
    }
    var body: some View {
        HStack(spacing: 5) {
            Text(title).font(.system(size: 12.5)).foregroundColor(m.theme.text)
            if let info { InfoDot(text: info) }
        }
    }
}

/// İmleç simgenin üzerinde kısa süre durunca açar; üzerinden geçip giderken açılmaz.
final class HoverFlag: ObservableObject {
    @Published var isOpen: Bool = false
    private var pending: DispatchWorkItem?
    private let delay: TimeInterval = 0.25

    func hover(_ inside: Bool) {
        pending?.cancel()
        pending = nil
        guard inside else { isOpen = false; return }
        let work = DispatchWorkItem { [weak self] in self?.isOpen = true }
        pending = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }
}

struct InfoDot: View {
    @EnvironmentObject var m: Calc
    let text: String
    @StateObject private var flag = HoverFlag()

    var body: some View {
        let t = m.theme
        Button { flag.isOpen = true } label: {
            Image(systemName: "info.circle")
                .font(.system(size: 12, weight: .medium))
                .foregroundColor(flag.isOpen ? t.accent : t.secondary)
                .padding(3)
                .contentShape(Rectangle())
        }
            .buttonStyle(.plain)
            .onHover { flag.hover($0) }
            .accessibilityLabel(text)
            .popover(isPresented: $flag.isOpen, arrowEdge: .trailing) {
                Text(text)
                    .font(.system(size: 12)).foregroundColor(t.text)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(width: 230, alignment: .leading)
                    .padding(12)
                    .background(t.card)
            }
    }
}

/// Etiket + sayı kutusu (+ isteğe bağlı açılır kutu) ve altında kaydırıcı
struct ControlRow<Field: View, Slider: View>: View {
    @EnvironmentObject var m: Calc
    let label: String
    let hint: String?
    let field: Field
    let slider: Slider

    init(_ label: String, hint: String? = nil, @ViewBuilder field: () -> Field, @ViewBuilder slider: () -> Slider) {
        self.label = label
        self.hint = hint
        self.field = field()
        self.slider = slider()
    }

    var body: some View {
        VStack(spacing: 6) {
            HStack(spacing: 6) {
                SettingLabel(label, info: hint)
                Spacer(minLength: 6)
                field
            }
            slider
        }
    }
}

struct EquipmentCard: View {
    @EnvironmentObject var m: Calc
    var body: some View {
        Card("Ekipman") {
            SensorPicker()
            ControlRow("Lens (mm)") {
                NumberField(value: m.focal, range: 4...800, decimals: 1, unit: "mm") { m.focal = $0 }.frame(width: 84)
                Dropdown(label: "Seç", options: quickFocals.map { v in
                    DropdownOption(id: "\(v)", label: "\(Int(v)) mm", selected: abs(m.focal - v) < 0.001) { m.focal = v }
                })
            } slider: {
                LinearSlider(value: m.focal, range: 8...200, step: 1) { m.focal = $0 }
            }
            ControlRow("Diyafram (f/)") {
                NumberField(value: m.aperture, range: 0.7...64, decimals: 1, unit: "") { m.aperture = $0 }.frame(width: 84)
                Dropdown(label: "Seç", options: quickApertures.map { v in
                    DropdownOption(id: "\(v)", label: "f/" + fmtNum(v, 1), selected: abs(m.aperture - v) < 0.001) { m.aperture = v }
                })
            } slider: {
                LinearSlider(value: m.aperture, range: 1.0...22, step: 0.1) { m.aperture = $0 }
            }
        }
    }
}

struct ShootingCard: View {
    @EnvironmentObject var m: Calc
    var body: some View {
        Card("Çekim") {
            VStack(alignment: .leading, spacing: 5) {
                SettingLabel("Fotoğraf nerede görülecek?", info: "Baskı ve yakınlaştırma, netliği daha sıkı ölçer.")
                Segmented(left: "Sosyal medya", right: "Baskı ve yakınlaştırma", isRight: m.pixelMode) { m.pixelMode = $0 }
            }
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Button { foregroundBinding.wrappedValue.toggle() } label: {
                        Text("Ön plan nesnesi").font(.system(size: 12.5)).foregroundColor(m.theme.text)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityHidden(true)
                    Toggle("Ön plan nesnesi", isOn: foregroundBinding)
                        .toggleStyle(.checkbox).labelsHidden().tint(m.theme.accent)
                }
                if m.hasForeground {
                    ControlRow("En yakın nesnenin uzaklığı", hint: "Net çıkmasını istediğin en yakın şey: kaya, ağaç, kişi.") {
                        NumberField(value: m.foregroundDist, range: 0.1...10000, decimals: 2, unit: "m") { m.foregroundDist = $0 }.frame(width: 110)
                    } slider: {
                        LogSlider(value: m.foregroundDist, range: 0.2...100) { m.foregroundDist = $0 }
                    }
                }
            }
            ControlRow("Odakladığın mesafe",
                       hint: "Lensi kaç metreye odakladın? Sağdaki sonuç buna göre hesaplanır. Kaydırıcının en sağı yıldızlardır (∞).") {
                if m.focusAtInfinity {
                    Button { m.focusAtInfinity = false } label: {
                        Text("∞").font(.system(size: 15, weight: .semibold)).foregroundColor(m.theme.text)
                            .padding(.horizontal, 8)
                            .frame(width: 110, height: 26, alignment: .trailing)
                            .background(RoundedRectangle(cornerRadius: 6).fill(m.theme.field))
                            .overlay(RoundedRectangle(cornerRadius: 6).stroke(m.theme.border, lineWidth: 1))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("Mesafe yazmak için tıkla")
                    .accessibilityLabel("Odak yıldızlarda. Mesafe yazmak için tıkla")
                } else {
                    NumberField(value: m.focusDist, range: 0.25...10000, decimals: 2, unit: "m") { m.setFocus($0) }.frame(width: 110)
                }
            } slider: {
                LogSlider(value: m.focusAtInfinity ? 300 : m.focusDist, range: 0.25...300) { m.setFocus($0 >= 300 ? .infinity : $0) }
            }
            VStack(alignment: .leading, spacing: 6) {
                SettingLabel("Şuraya odakla:", info:
                    "Yıldızlar (∞): En keskin yıldız için.\n\nEn geniş net alan: Sonsuz da net kalırken yakını olabildiğince net tutar (hiperfokal)."
                    + (m.hasForeground ? "\n\nEn yakın nesne: Odağı, girdiğin nesnenin uzaklığına getirir." : ""))
                HStack(spacing: 6) {
                    Chip(label: "Yıldızlar (∞)", selected: false, fullWidth: true) { m.setFocus(.infinity) }
                    Chip(label: "En geniş net alan", selected: false, fullWidth: true) { m.setFocus(m.hyperfocalFocusM) }
                }
                if m.hasForeground {
                    Chip(label: "En yakın nesne", selected: false, fullWidth: true) { m.setFocus(max(0.25, m.foregroundDist)) }
                }
            }
            SkyRegionSetting()
        }
    }

    private var foregroundBinding: Binding<Bool> {
        Binding(get: { m.hasForeground },
                set: { on in withAnimation(.easeInOut(duration: 0.2)) { m.hasForeground = on } })
    }

}

/// Gökyüzü bölgesi; "Konum ve açıyla hesapla" seçilince ölçüm kutuları altında açılır. Sonucu sağdaki Süre kartındadır.
struct SkyRegionSetting: View {
    @EnvironmentObject var m: Calc

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                SettingLabel("Çektiğin gökyüzü bölgesi",
                             info: "Kutup Yıldızı'na yakın yıldızlar daha yavaş kayar, daha uzun pozlayabilirsin.")
                Spacer(minLength: 6)
                if m.skyRegion == .aimed { guideButton }
            }
            .frame(height: 18)
            Dropdown(label: m.skyRegion.rawValue, options: SkyRegion.allCases.map { r in
                DropdownOption(id: r.rawValue, label: r.rawValue, selected: m.skyRegion == r) { m.skyRegion = r }
            }, fullWidth: true)
        }
        if m.skyRegion == .aimed {
            VStack(spacing: 8) {
                HStack(spacing: 6) {
                    SettingLabel("Koordinat", info: "iPhone Pusula: 41° 4' 3\" K için 41 ve 4.\n\nGoogle Maps: Tam kısım ilk kutuya. Ondalık × 60 ikinci kutuya.")
                    Spacer(minLength: 6)
                    NumberField(value: Double(m.latitudeDegrees), range: 0...90, decimals: 0, unit: "°") { m.setLatitude(degrees: Int($0)) }.frame(width: 58)
                    NumberField(value: Double(m.latitudeMinutes), range: 0...59, decimals: 0, unit: "'") { m.setLatitude(minutes: Int($0)) }.frame(width: 58)
                    Dropdown(label: m.latitudeIsSouth ? "G" : "K", options: [
                        DropdownOption(id: "K", label: "Kuzey (K)", selected: !m.latitudeIsSouth) { m.setLatitude(south: false) },
                        DropdownOption(id: "G", label: "Güney (G)", selected: m.latitudeIsSouth) { m.setLatitude(south: true) }
                    ]).fixedSize()
                }
                HStack(spacing: 4) {
                    SettingLabel("Yön (\(compassName(m.aimAzimuth)))", info: "Kameranın baktığı yön, pusulada okuduğun derece. 0 kuzey, 90 doğu, 180 güney, 270 batı.").fixedSize()
                    NumberField(value: m.aimAzimuth, range: 0...360, decimals: 0, unit: "°") { m.aimAzimuth = $0 }.frame(width: 58)
                    Spacer(minLength: 0)
                    SettingLabel("Açı", info: "Kameran ufuktan kaç derece yukarı bakıyor? Telefonun uzun kenarını lense paralel tutup su terazisinden oku. 0 ufuk, 90 tam tepe.\n\nEkrandaki iki çizgi:\n• Kısa kenarlara bakıyorsa sayıyı aynen gir.\n• Uzun kenarlara bakıyorsa 90'dan çıkar.\n\nEksi işaretini yazma.").fixedSize()
                    NumberField(value: m.aimAltitude, range: 0...90, decimals: 0, unit: "°") { m.aimAltitude = $0 }.frame(width: 58)
                }
            }
        }
    }

    private var guideButton: some View {
        Button { GuideWindow.shared.show(m) } label: {
            Label("Nasıl ölçülür?", systemImage: "play.circle.fill")
                .font(.system(size: 11, weight: .semibold)).foregroundColor(m.theme.text)
                .padding(.horizontal, 7).frame(height: 20)
                .background(RoundedRectangle(cornerRadius: 5).fill(m.theme.field))
                .overlay(RoundedRectangle(cornerRadius: 5).stroke(m.theme.border, lineWidth: 1))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

struct ControlsPanel: View {
    var body: some View {
        VStack(spacing: 12) {
            EquipmentCard()
            ShootingCard()
        }
    }
}

// MARK: - Sonuç Kartları

struct AnswerColumn: View {
    @EnvironmentObject var m: Calc
    let question: String
    let value: String
    let note: String
    var noteSize: CGFloat = 11.5
    var body: some View {
        let t = m.theme
        VStack(alignment: .leading, spacing: 4) {
            Text(question).font(.system(size: 12.5, weight: .semibold)).foregroundColor(t.secondary)
            Text(value)
                .font(.system(size: 32, weight: .bold, design: .rounded))
                .foregroundColor(t.accent)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .frame(height: 40)
            Text(note).font(.system(size: noteSize)).foregroundColor(t.secondary).lineLimit(1).minimumScaleFactor(0.85)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct StatusLine: View {
    @EnvironmentObject var m: Calc
    let text: String
    let level: ResultLevel
    var symbol: String? = nil

    var body: some View {
        let t = m.theme
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            switch level {
            case .good: Image(systemName: symbol ?? "checkmark.circle.fill").foregroundColor(t.ok)
            case .caution: Image(systemName: symbol ?? "exclamationmark.circle.fill").foregroundColor(t.warn)
            case .bad: Image(systemName: symbol ?? "xmark.octagon.fill").foregroundColor(t.danger)
            }
            Text(text).foregroundColor(t.text).fixedSize(horizontal: false, vertical: true)
        }
        .font(.system(size: 12.5, weight: .medium))
    }
}

/// 1. hesap: yıldızlar çizgiye dönüşmeden kaç saniye?
struct ExposureCard: View {
    @EnvironmentObject var m: Calc
    var body: some View {
        Card("Süre") {
            HStack(alignment: .center, spacing: 20) {
                AnswerColumn(question: "Kaç saniye?",
                             value: m.tNPF > 30 ? "30 sn" : recommendShutter(m.tNPF),
                             note: m.tNPF > 30 ? "Bulb ile en çok \(fmtS(m.tNPF))" : "en çok \(fmtS(m.tNPF))",
                             noteSize: 15)
                    .frame(width: 236)
                VStack(alignment: .leading, spacing: 8) {
                    Text("Daha uzun pozlarsan yıldızlar çizgiye dönüşmeye başlar. Fotoğraf karanlıksa süreyi değil ISO'yu artır.")
                    if let regionNote { Text(regionNote) }
                }
                .font(.system(size: 12.5)).foregroundColor(m.theme.secondary)
                .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    /// Seçilen gökyüzü bölgesinin süreyi nasıl etkilediği
    private var regionNote: String? {
        switch m.skyRegion {
        case .unsure: return nil
        case .orion: return "Orion, yıldızların en hızlı kaydığı bölgede durur."
        case .milkyWayCore: return "Samanyolu merkezi biraz daha yavaş kayar, ama geniş açıda köşeye hızlı yıldızlar da girdiği için süre uzamayabilir."
        case .pole: return "Kutup Yıldızı kadrajın ortasına yakınken geçerlidir. Başka yöne çevirirsen bu süre fazla uzun gelir."
        case .aimed:
            let north = m.latitude >= 0, away = 90 - abs(m.aimDeclination)
            let pole = "\(north ? "Kutup Yıldızı kuzeyde" : "Gökyüzünün sabit noktası güneyde"), ufuktan \(fmtNum(abs(m.latitude), 0))° yukarıda."
            let camera = away > 89.5 ? "en hızlı kayan bölgeye bakıyor" : "\((m.aimDeclination >= 0) == north ? "bu noktadan" : "öteki sabit noktadan") \(fmtNum(away, 0))° uzağa bakıyor"
            return "\(pole) Kameran \(camera)."
        }
    }
}

/// 2. hesap: seçilen odakta neresi net?
struct FocusCard: View {
    @EnvironmentObject var m: Calc
    var body: some View {
        Card("Odak") {
            HStack(alignment: .top, spacing: 20) {
                AnswerColumn(question: "Odakladığın mesafe", value: m.focusLabel, note: m.focusAtInfinity ? "yıldızlar" : "soldan değiştirebilirsin")
                    .frame(width: 236)
                AnswerColumn(question: "Neresi net?",
                             value: m.focusValid ? "\(fmtM(m.nearLimitM)) → \(fmtM(m.farLimitM))" : "—",
                             note: m.farLimitM.isInfinite ? "\(fmtM(m.nearLimitM))'den sonsuza kadar" : "bu iki mesafenin arası")
            }
            if m.focusValid { FocusBar() }
            VStack(alignment: .leading, spacing: 8) {
                ForEach(m.focusResults) { StatusLine(text: $0.text, level: $0.level) }
                if m.diffractionWarning {
                    StatusLine(text: "Kırınım: yaklaşık f/\(fmtNum(m.diffractionLimitN, 1)) sonrasında keskinlik düşmeye başlar.",
                               level: .caution, symbol: "aqi.medium")
                }
            }
        }
    }
}

struct KVRow: View {
    @EnvironmentObject var m: Calc
    let key: String
    let value: String
    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(key).font(.system(size: 12)).foregroundColor(m.theme.secondary)
            Spacer(minLength: 6)
            Text(value).font(.system(size: 12, weight: .semibold, design: .monospaced)).foregroundColor(m.theme.text)
        }
        .lineLimit(1)
    }
}

struct DetailsCard: View {
    @EnvironmentObject var m: Calc
    var body: some View {
        Card {
            DisclosureHeader(title: "Ayrıntılar", isOpen: false) { m.showDetails.toggle() }
        }
        .popover(isPresented: $m.showDetails, arrowEdge: .top) { details }
    }

    /// Üste açılır; sağ paneli uzatıp kaydırma gerektirmez
    private var details: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 28) {
                group("Pozlama") {
                    KVRow(key: "NPF", value: fmtS(m.tNPF))
                    KVRow(key: "Tam nokta (NPF × 0.8)", value: fmtS(m.tPinpoint))
                    KVRow(key: "500 kuralı", value: fmtS(m.t500))
                }
                group("Hiperfokal (H)") {
                    KVRow(key: "Sosyal medya", value: fmtM(m.hyperfocalMM(c: m.cocStandard) / 1000))
                    KVRow(key: "Baskı ve yakınlaştırma", value: fmtM(m.hyperfocalMM(c: m.cocPixel) / 1000))
                    KVRow(key: "Aktif c", value: String(format: "%.4f mm", m.coc))
                }
                group("Odakladığın mesafe (\(m.focusLabel))") {
                    KVRow(key: "Yakın sınır", value: fmtM(m.nearLimitM))
                    KVRow(key: "Uzak sınır", value: fmtM(m.farLimitM))
                    KVRow(key: "Alan derinliği", value: fmtM(m.dofTotalM))
                }
            }
            Text("Sensör: \(fmtNum(m.sensorW, 2)) × \(fmtNum(m.sensorH, 2)) mm · "
                 + String(format: "%.1f MP · piksel %.2f µm · crop ", m.megapixels, m.pitch)
                 + "\(fmtNum(m.crop, 2))×").modifier(Caption())
        }
        .padding(16)
        .frame(width: 760)
        .background(m.theme.card)
    }

    private func group<V: View>(_ title: String, @ViewBuilder _ rows: () -> V) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(title).font(.system(size: 12, weight: .bold)).foregroundColor(m.theme.text)
            rows()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - Görsel Alan Derinliği Çubuğu

struct BarMarker {
    let pos: Double      // metre (∞ olabilir)
    let label: String
    let color: Color
}

struct PlacedMarker {
    let x: CGFloat
    let cx: CGFloat
    let row: Int
    let marker: BarMarker
}

struct DoFBar: View {
    @EnvironmentObject var m: Calc
    let near: Double
    let far: Double
    /// Çubuğun ortasına düşen mesafe (m). Netlik sonucuna bağlı değildir; bağlı olsaydı çizgiler hep aynı yerde kalırdı.
    let midScale: Double
    let markers: [BarMarker]

    private let rows = 3
    private let rowH: CGFloat = 17
    private let barH: CGFloat = 24
    private let rulerH: CGFloat = 24
    private let labeledTicks: [Double] = [0.1, 0.2, 0.4, 0.6, 1, 2, 4, 10]
    private let minorTicks: [Double] = [0.05, 0.15, 0.3, 0.5, 0.8, 1.2, 1.4, 1.6, 1.8, 2.5, 3, 3.5, 5, 6, 8, 20]

    /// Doğrusal olmayan ölçek: x = d / (d + K)  →  0 m = 0, K = 0.5, ∞ = 1
    private func xf(_ d: Double) -> Double {
        if !d.isFinite { return 1 }
        let dd = max(0, d)
        return dd / (dd + max(midScale, 1e-6))
    }

    private func estWidth(_ s: String) -> CGFloat { CGFloat(s.count) * 6.3 + 12 }

    /// Birbirine çok yakın net sınırların etiketleri tek etikette birleşir
    private var allMarkers: [BarMarker] {
        let c = m.theme.text
        if far.isFinite && xf(far) - xf(near) < 0.1 {
            return markers + [BarMarker(pos: (near + far) / 2, label: "\(fmtM(near)) – \(fmtM(far))", color: c)]
        }
        var out = markers + [BarMarker(pos: near, label: fmtM(near), color: c)]
        if far.isFinite { out.append(BarMarker(pos: far, label: fmtM(far), color: c)) }
        return out
    }

    private func layout(_ ms: [BarMarker], _ w: CGFloat) -> [PlacedMarker] {
        var ends = Array(repeating: -CGFloat.infinity, count: rows)
        var out: [PlacedMarker] = []
        for mk in ms.sorted(by: { xf($0.pos) < xf($1.pos) }) {
            let x = CGFloat(xf(mk.pos)) * w
            let half = estWidth(mk.label) / 2
            let cx = min(max(x, half), w - half)
            let row = (0..<rows).first { cx - half > ends[$0] + 4 } ?? rows - 1
            ends[row] = cx + half
            out.append(PlacedMarker(x: x, cx: cx, row: row, marker: mk))
        }
        return out
    }

    private func tickLabel(_ d: Double) -> String { d >= 1000 ? "\(fmtNum(d / 1000, 1)) km" : "\(fmtNum(d, 2)) m" }

    var body: some View {
        let t = m.theme
        let topH = CGFloat(rows) * rowH + 6
        let barBottom = topH + barH
        GeometryReader { g in
            let w = g.size.width
            let x1 = CGFloat(xf(near)) * w
            let x2 = CGFloat(xf(far)) * w
            let placed = layout(allMarkers, w)

            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: 6)
                    .fill(t.blur)
                    .frame(width: w, height: barH)
                    .offset(y: topH)
                RoundedRectangle(cornerRadius: 4)
                    .fill(LinearGradient(colors: [t.sharp.opacity(0.65), t.sharp, t.sharp.opacity(0.85)],
                                         startPoint: .leading, endPoint: .trailing))
                    .frame(width: max(3, x2 - x1), height: barH)
                    .offset(x: x1, y: topH)
                Text("NET")
                    .font(.system(size: 10, weight: .heavy))
                    .foregroundColor(t.bg.opacity(0.85))
                    .position(x: (x1 + x2) / 2, y: topH + barH / 2)
                    .opacity(x2 - x1 > 34 ? 1 : 0)

                // Cetvel
                ForEach(minorTicks, id: \.self) { k in
                    Rectangle().fill(t.secondary.opacity(0.5))
                        .frame(width: 1, height: 4)
                        .position(x: CGFloat(xf(k * midScale)) * w, y: barBottom + 4)
                }
                ForEach(labeledTicks, id: \.self) { k in
                    let x = CGFloat(xf(k * midScale)) * w
                    Rectangle().fill(t.secondary)
                        .frame(width: 1, height: 7)
                        .position(x: x, y: barBottom + 5.5)
                    Text(tickLabel(k * midScale))
                        .font(.system(size: 10, weight: .medium)).foregroundColor(t.secondary)
                        .fixedSize()
                        .position(x: x, y: barBottom + 17)
                }

                ForEach(Array(placed.enumerated()), id: \.offset) { _, p in
                    let y0 = topH - 6 - rowH * CGFloat(p.row)
                    Rectangle().fill(p.marker.color)
                        .frame(width: 2, height: barBottom - y0)
                        .position(x: min(max(p.x, 1), w - 1), y: (y0 + barBottom) / 2)
                }
                ForEach(Array(placed.enumerated()), id: \.offset) { _, p in
                    markerLabel(p.marker, t)
                        .position(x: p.cx, y: topH - 6 - rowH * (CGFloat(p.row) + 0.5))
                }
            }
        }
        .frame(height: barBottom + rulerH)
    }

    private func markerLabel(_ mk: BarMarker, _ t: Theme) -> some View {
        Text(mk.label)
            .font(.system(size: 10.5, weight: .bold))
            .foregroundColor(mk.color)
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 4)
            .padding(.vertical, 1)
            .background(RoundedRectangle(cornerRadius: 4).fill(t.card))
            .overlay(RoundedRectangle(cornerRadius: 4).stroke(mk.color.opacity(0.5), lineWidth: 1))
    }
}

struct FocusBar: View {
    @EnvironmentObject var m: Calc
    var body: some View {
        let t = m.theme
        var markers = [BarMarker(pos: m.focusAtInfinity ? .infinity : m.focusDist, label: "Odak \(m.focusLabel)", color: t.accent)]
        if m.hasForeground {
            markers.append(BarMarker(pos: m.foregroundDist, label: "En yakın nesne \(fmtM(m.foregroundDist))",
                                     color: m.foregroundInManualFocus ? t.ok : t.danger))
        }
        return VStack(alignment: .leading, spacing: 6) {
            DoFBar(near: m.nearLimitM, far: m.farLimitM, midScale: m.barMidScale, markers: markers)
            HStack {
                Text("Kamera")
                Spacer()
                Text("Yıldızlar (∞)")
            }
            .font(.system(size: 11)).foregroundColor(t.secondary)
        }
    }
}

struct FormulaFooter: View {
    @EnvironmentObject var m: Calc
    var body: some View {
        let t = m.theme
        VStack(alignment: .leading, spacing: 4) {
            Text("KULLANILAN FORMÜLLER").font(.system(size: 10.5, weight: .bold)).tracking(0.8).foregroundColor(t.secondary)
            Group {
                Text("H = f² / (N·c) + f    ·    Yakın = s·(H − f) / (H + s − 2f)    ·    Uzak = s·(H − f) / (H − s)  (s ≥ H ise ∞)")
                Text("500 Kuralı = 500 / (f · crop)    ·    NPF = (16.856·N + 0.0997·f + 13.713·p) / (f · cos δ)    ·    Pinpoint = NPF × 0.8")
                Text("Çubuk ölçeği: x = d / (d + K)    ·    K = çubuğun ortasındaki mesafe, lense göre sabit")
                Text("p = (sensör genişliği / yatay piksel) × 1000 µm    ·    Piksel modu c = 2·p / 1000 mm")
            }
            .font(.system(size: 10.5, design: .monospaced))
            .foregroundColor(t.secondary)
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(14)
        .background(t.card)
    }
}

struct ResultsPanel: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ExposureCard()
            FocusCard()
            DetailsCard()
        }
    }
}

// MARK: - Ana Görünüm

struct IconButton: View {
    @EnvironmentObject var m: Calc
    let symbol: String
    let label: String
    let active: Bool
    let action: () -> Void
    var body: some View {
        let t = m.theme
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 11, weight: .semibold))
                .foregroundColor(active ? t.onAccent : t.text)
                .frame(width: 22, height: 22)
                .background(Circle().fill(active ? t.accent : t.field))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(label)
        .accessibilityLabel(label)
    }
}

/// Pencere düğmeleriyle aynı satırda durur; soldaki boşluk o düğmelerin yeridir.
struct HeaderBar: View {
    @EnvironmentObject var m: Calc
    var body: some View {
        let t = m.theme
        HStack(spacing: 10) {
            Text("Astro Foto Hesap").font(.system(size: 14, weight: .bold)).foregroundColor(t.text)
            Spacer()
            IconButton(symbol: "function", label: "Formüller", active: m.showFormulas) { m.showFormulas.toggle() }
                .popover(isPresented: $m.showFormulas, arrowEdge: .bottom) { FormulaFooter().fixedSize() }
            IconButton(symbol: m.nightVision ? "eye.fill" : "eye", label: "Gece görüş modu (⇧⌘N)", active: m.nightVision) {
                m.nightVision.toggle()
            }
        }
        .padding(.leading, 82)
        .padding(.trailing, 12)
        .frame(height: 33)
        .background(t.panel)
    }
}

struct ContentView: View {
    @EnvironmentObject var m: Calc
    var body: some View {
        let t = m.theme
        VStack(spacing: 0) {
            HeaderBar()
            HStack(spacing: 0) {
                ScrollView { ControlsPanel().padding(12) }
                    .frame(width: 370)
                ScrollView { ResultsPanel().padding([.vertical, .trailing], 12) }
                    .frame(maxWidth: .infinity)
            }
        }
        .ignoresSafeArea(edges: .top)      // başlık, pencere düğmelerinin satırına çıkar
        .background(t.bg.ignoresSafeArea())
        .frame(minWidth: 1120, minHeight: 720)
        .animation(.easeInOut(duration: 0.2), value: m.nightVision)
    }
}

// MARK: - Uygulama Başlatma (AppKit)

/// Ölçümün nasıl yapılacağını gösteren animasyon; guideHTML sayfasını açar, internet gerekmez.
final class GuideWindow: NSObject, WKNavigationDelegate {
    static let shared = GuideWindow()

    private(set) var window: NSWindow?
    private(set) var web: WKWebView?
    private var night = false
    private var watch: AnyCancellable?

    func show(_ m: Calc) {
        if window == nil {
            let v = WKWebView(frame: NSRect(x: 0, y: 0, width: 980, height: 660))
            v.navigationDelegate = self
            v.setValue(false, forKey: "drawsBackground")         // yüklenirken beyaz parlamasın
            let w = NSWindow(contentRect: v.frame, styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
            w.title = "Nasıl ölçülür?"
            w.isReleasedWhenClosed = false
            w.appearance = NSAppearance(named: .darkAqua)
            w.contentMinSize = NSSize(width: 800, height: 560)
            w.contentView = v
            w.center()
            window = w; web = v
            watch = m.$nightVision.sink { [weak self] on in self?.night = on; self?.applyNight() }
        }
        web?.loadHTMLString(guideHTML, baseURL: nil)   // her açılışta baştan
        window?.makeKeyAndOrderFront(nil)
        window?.makeFirstResponder(web)
    }

    func close() { window?.close() }

    private func applyNight() {
        window?.backgroundColor = night ? NSColor(red: 0.04, green: 0, blue: 0, alpha: 1) : NSColor(red: 0.04, green: 0.06, blue: 0.11, alpha: 1)
        web?.evaluateJavaScript("document.documentElement.classList.toggle('night', \(night))")
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { applyNight() }
}

// MARK: - "Nasıl ölçülür?" sayfası

let guideHTML = #"""
<!DOCTYPE html>
<html lang="tr">
<head>
<meta charset="utf-8">
<title>Yıldız çekiminde süre bulma</title>
<meta name="viewport" content="width=device-width,initial-scale=1">
<style>
*{box-sizing:border-box;min-width:0}
html,body{height:100%}
body{margin:0;background:#0a0f1c;color:#eef1f6;color-scheme:dark;font:17px/1.45 -apple-system,system-ui,"Segoe UI",sans-serif;display:flex;flex-direction:column;align-items:center;padding:20px 20px 18px;gap:12px}
header{text-align:center;min-height:96px}
#no{color:#9fadc6;font-size:15px;margin:0}
h1{font-size:clamp(23px,3vw,33px);line-height:1.15;margin:2px 0 6px}
#p{margin:0;color:#cdd5e3;font-size:18px}
main{flex:1;min-height:0;width:100%;max-width:1120px;display:grid;grid-template-columns:minmax(0,1fr) 270px;gap:24px;align-items:center}
svg{width:100%;height:100%;max-height:100%;display:block}
#app{background:#1e1e1e;border-radius:14px;padding:16px;font-size:15px}
#app h2{font-size:15px;margin:0 0 12px;color:#a9a9a9;font-weight:600}
.r{display:flex;justify-content:space-between;align-items:center;gap:8px;margin-bottom:10px;min-height:38px}
.f{display:flex;gap:6px}
.f span{background:#2a2a2a;border:2px solid #3a3a3a;border-radius:7px;min-width:54px;padding:4px 8px;text-align:right;font-weight:700;font-variant-numeric:tabular-nums;min-height:36px}
.f span.on{border-color:#ffd27a;color:#ffd27a}
#res{font-size:25px;font-weight:800;color:#74b5f2;min-height:36px;margin-top:4px}
footer{display:flex;gap:10px;align-items:center}
button{font:600 17px/1 inherit;font-family:inherit;border:0;border-radius:10px;min-height:48px;padding:0 24px;background:#1f2a45;color:inherit;cursor:pointer}
#next{background:#ff7d61;color:#1a0904;min-width:130px}
button:disabled{opacity:.35;cursor:default}
button:focus-visible{outline:2px solid #fff;outline-offset:2px}
/* Uygulamanın gece görüş modu: yalnızca kırmızı */
html.night body::after{content:"";position:fixed;inset:0;background:#ff2a18;mix-blend-mode:multiply;pointer-events:none}
@media(max-width:760px){body{height:auto;min-height:100%}main{grid-template-columns:minmax(0,1fr);gap:12px}svg{height:auto}#app{width:100%;max-width:340px;margin:auto}#p{font-size:16px}}
</style>
</head>
<body>
<header aria-live="polite"><p id="no"></p><h1 id="h"></h1><p id="p"></p></header>
<main>
  <svg id="s" viewBox="0 0 640 400" role="img" aria-labelledby="h p"></svg>
  <section id="app" aria-label="Uygulamadaki kutular">
    <h2>Konum ve açıyla hesapla (örnek sayılar)</h2>
    <div class="r">Koordinat <div class="f"><span id="a1"></span><span id="a2"></span></div></div>
    <div class="r">Yön <div class="f"><span id="a3"></span></div></div>
    <div class="r">Açı <div class="f"><span id="a4"></span></div></div>
    <div id="res"></div>
  </section>
</main>
<footer><button id="prev">Geri</button><button id="next">İleri</button></footer>
<script>
{
const $=i=>document.getElementById(i), s=$('s'), Y='#ffd27a', K='#ff7d61', G='#7ddc8a', B='#7cc0ff';
const e=(x,a,b)=>{x=Math.max(0,Math.min(1,(x-a)/(b-a)));return x*x*(3-2*x)};
const T=(x,y,t,c='#eef1f6',z=17,a='middle')=>`<text x="${x}" y="${y}" fill="${c}" font-size="${z}" font-weight="700" text-anchor="${a}">${t}</text>`;
const arrow=(x1,y1,x2,y2,c,w=4)=>{const a=Math.atan2(y2-y1,x2-x1),p=d=>`${x2-15*Math.cos(a+d)},${y2-15*Math.sin(a+d)}`;return `<path d="M${x1} ${y1}L${x2} ${y2}M${p(.5)}L${x2} ${y2}L${p(-.5)}" fill="none" stroke="${c}" stroke-width="${w}" stroke-linecap="round" stroke-linejoin="round"/>`};
const sky='<rect width="640" height="400" rx="14" fill="#111a31"/>'+[[60,50],[130,110],[210,40],[300,90],[395,45],[470,120],[540,60],[600,150],[350,150],[85,190],[575,30]].map(([x,y],i)=>`<circle cx="${x}" cy="${y}" r="${1.4+i%3*.7}" fill="#dfe8fb"/>`).join('');
const floor='<path d="M0 352H640V386a14 14 0 0 1-14 14H14a14 14 0 0 1-14-14z" fill="#1d2a27"/>';

// Telefon, dik, merkez (0,0), 120x244. in: ekran içeriği
const phone=inn=>`<rect x="-66" y="-66" width="5" height="26" rx="2" fill="#8d98ad"/><rect x="-66" y="-32" width="5" height="26" rx="2" fill="#8d98ad"/><rect x="61" y="-52" width="5" height="42" rx="2" fill="#8d98ad"/>
<rect x="-62" y="-124" width="124" height="248" rx="20" fill="#5d687d"/><rect x="-57" y="-119" width="114" height="238" rx="16" fill="#05070c"/><rect x="-17" y="-112" width="34" height="10" rx="5" fill="#39435a"/><rect x="-10" y="119" width="20" height="5" rx="2" fill="#0a0f1c"/>${inn}`;
// Kamera yandan, lens sağa; üst yüzeyi y=-34
const camSide='<rect x="-30" y="-34" width="52" height="70" rx="7" fill="#3a4358"/><rect x="-35" y="-22" width="6" height="42" rx="2" fill="#74b5f2"/><rect x="22" y="-25" width="46" height="52" rx="5" fill="#59647b"/><rect x="66" y="-21" width="6" height="44" rx="3" fill="#a9d2ff"/>';
const tripod=(x,y)=>`<path d="M${x} ${y}V${y+24}M${x} ${y+20}L${x-52} 362M${x} ${y+20}L${x+52} 362M${x} ${y+20}V356" stroke="#8791a5" stroke-width="7" stroke-linecap="round" fill="none"/>`;
const rot=(x,y,a,c)=>`<g transform="translate(${x} ${y}) rotate(${a})">${c}</g>`;

// Su terazisi ekranı: sayı yere göre düz durur, iki çizgi telefona sabittir. a: telefonun dönüşü, yan: çizgiler kısa kenara bakar
const level=(a,txt,yan,c,z)=>(yan?`<path d="M0 -74V-56M0 56V74" stroke="${c}" stroke-width="5" stroke-linecap="round"/>`:`<path d="M-52 0H-38M38 0H52" stroke="${c}" stroke-width="5" stroke-linecap="round"/>`)+`<g transform="rotate(${-a})">${T(0,z/3,txt,'#eef1f6',z)}</g>`;

const SC=[
{h:'Kamerayı çekeceğin yere çevir',p:'Tripoda kur, kadrajı ayarla ve sabitle.',d:5,f:[],
 draw:t=>{const a=20*e(t,.6,2.4);return sky+floor+tripod(250,262)+rot(250,226,-a,camSide+(t>2.4?arrow(90,0,250,0,K):''))+(t>2.4?T(520,95,'Çekeceğin yer',K):'')}},
{h:'Koordinatını yaz',p:'iPhone’da Pusula’yı aç. Alttaki ilk iki sayıyı uygulamaya yaz. Bunu bir kez yapman yeterli.',d:6,f:[1,2],at:[1.6,2.8],
 draw:t=>{const o=t>1.2?1:0,o2=t>2.4?1:0;return '<g transform="translate(300 200) scale(1.45)">'+phone(`<circle cy="-28" r="42" fill="none" stroke="#39435a" stroke-width="3"/><path d="M0 -76V-60" stroke="${K}" stroke-width="4"/>`+T(0,-21,'40° KD','#eef1f6',22)
  +`<text x="0" y="68" text-anchor="middle" font-size="16" font-weight="700"><tspan fill="${o?Y:'#eef1f6'}">41°</tspan> <tspan fill="${o2?Y:'#eef1f6'}">4'</tspan> <tspan fill="#76819a">3" K</tspan></text>`+T(0,90,`38° 35' 26" D`,'#4d5870',12))+'</g>'
  +(o?arrow(442,298,402,298,Y)+T(450,292,'Bu iki sayı',Y,18,'start')+T(450,314,'41 ve 4',Y,18,'start'):'')}},
{h:'Kameranın yönünü ölç',p:'Kamerayı oynatma. Telefonu yatır, selfie kamerası lensle aynı yöne baksın. Pusulada kaç yazıyorsa onu gir.',d:8,f:[3],at:[5],
 draw:t=>{const a=40+75*(1-e(t,1.2,3.8)),ok=t>3.8,n=Math.round(a);
  return '<rect width="640" height="400" rx="14" fill="#1d2a27"/>'+T(320,30,'Yukarıdan görünüş','#9fb3ad',15)+arrow(45,95,45,50,'#9fb3ad',3)+T(45,115,'Kuzey','#9fb3ad',14)
  +rot(165,255,40,'<rect x="-75" y="-24" width="150" height="56" rx="10" fill="#3a4358"/><rect x="-34" y="-72" width="68" height="50" rx="6" fill="#59647b"/><rect x="-30" y="-78" width="60" height="7" rx="3" fill="#a9d2ff"/>'+T(0,12,'Kamera')+T(0,-42,'Lens')+arrow(0,-92,0,-180,K,5))
  +rot(430,220,a,phone(`<circle cy="-20" r="44" fill="none" stroke="#39435a" stroke-width="3"/>`+T(0,-10,n+'°',ok?Y:'#eef1f6',30)+T(0,62,'Pusula','#76819a',14))+arrow(0,-134,0,-174,ok?G:K,5))
  +(ok?T(395,68,'Aynı yön',G,20)+T(572,150,'Selfie',G,15,'start')+T(572,169,'kamerası',G,15,'start')+T(318,362,'Şarj girişi','#9fb3ad',15,'end'):'')}},
{h:'Kameranın açısını ölç',p:'Ölçüm uygulamasında su terazisini aç. Telefonu yan çevir, kilit düğmesi altta kalsın, kameranın üstüne koy.',d:8,f:[4],at:[5],
 draw:t=>{const a=20,dy=-95*(1-e(t,.8,2.6)),n=Math.round(20*e(t,2.6,3.8)),ok=t>3.8;
  // telefon dikken üstü sağa gelecek şekilde 90° saat yönünde döner: ön kamera sağda, kilit düğmesi altta
  return sky+floor+`<path d="M230 ${240}H560" stroke="#8b97ad" stroke-width="2" stroke-dasharray="6 7"/>`+T(556,262,'ufuk','#8b97ad',15,'end')+tripod(230,276)
  +rot(230,240,-a,camSide+`<g transform="translate(44 ${-34-49+dy}) rotate(90) scale(.74)">${phone(level(90-a,(n?'−':'')+n+'°',true,'#eef1f6',34))}</g>`)
  +(ok?`<path d="M470 240A240 240 0 0 0 ${230+240*Math.cos(20*Math.PI/180)} ${240-240*Math.sin(20*Math.PI/180)}" fill="none" stroke="${Y}" stroke-width="5"/>`+T(500,205,'20°',Y,26):'')
  +T(40,40,'Ekran sana baksın','#cdd5e3',16,'start')+(ok?T(400,60,'Selfie kamerası',G,16,'start')+T(400,81,'lens tarafında',G,16,'start'):'')}},
{h:'Ekrandaki iki çizgiye bak',p:'Çizgiler hangi kenara bakıyor? Eksi işareti varsa yazma.',d:8,f:[],
 draw:t=>{const l=t>.8,q=t>3,edge=(yan,c)=>yan?`<path d="M-42 -121H42M-42 121H42" stroke="${c}" stroke-width="9" stroke-linecap="round"/>`:`<path d="M-60 -98V98M60 -98V98" stroke="${c}" stroke-width="9" stroke-linecap="round"/>`;
  return sky+'<path d="M320 40V360" stroke="#2c3a5e" stroke-width="2"/>'
  +rot(160,160,75,phone(level(75,'−15°',true,l?G:'#eef1f6',34))+(l?edge(true,G):''))
  +rot(480,160,15,phone(level(15,'15°',false,q?K:'#eef1f6',30))+(q?edge(false,K):''))
  +(l?T(160,318,'Kısa kenarlara bakıyor',G,17)+T(160,350,'Aynen yaz: 15',Y,21):'')
  +(q?T(480,318,'Uzun kenarlara bakıyor',K,17)+T(480,350,'90 − 15 = 75 yaz',Y,21):'')}},
{h:'Süreyi oku, kamerana gir',p:'Uygulamadaki süreyi geçme. 6.5 saniye yazıyorsa kameranda 6 saniyeyi seç.',d:6,f:[],
 draw:t=>{const ok=t>1.4;return sky+`<g transform="translate(320 215)"><rect x="-190" y="-105" width="380" height="225" rx="22" fill="#3a4358"/><rect x="110" y="-122" width="54" height="20" rx="6" fill="#59647b"/><rect x="-45" y="-128" width="80" height="26" rx="6" fill="#2b3346"/><rect x="-168" y="-82" width="258" height="178" rx="8" fill="#05070c"/><circle cx="140" cy="10" r="30" fill="#59647b"/><circle cx="140" cy="10" r="12" fill="#3a4358"/><circle cx="140" cy="-52" r="9" fill="#59647b"/><circle cx="140" cy="72" r="9" fill="#59647b"/>
  ${[[-130,-50],[-60,-20],[10,-55],[50,5],[-100,20],[-20,30]].map(([x,y])=>`<circle cx="${x}" cy="${y}" r="2" fill="#dfe8fb"/>`).join('')}${T(-100,82,ok?'6"':'30"',ok?Y:'#eef1f6',30)}${T(0,80,'f/2.8','#9fadc6',18)}</g>`+(ok?T(320,378,'Hazırsın, çekebilirsin',G,20):'')}}];

const VAL=[,'41°',"4'",'40°','20°'];
let i=0,t=0;
const still=matchMedia('(prefers-reduced-motion: reduce)').matches;
function show(){const c=SC[i];$('no').textContent=`Adım ${i+1} / ${SC.length}`;$('h').textContent=c.h;$('p').textContent=c.p;$('prev').disabled=i===0;$('next').textContent=i===SC.length-1?'Baştan':'İleri';t=still?99:0;frame()}
function frame(){const c=SC[i],u=still?99:t%c.d;s.innerHTML=c.draw(u);
  for(let k=1;k<5;k++){const own=SC.findIndex(x=>x.f.includes(k)),j=SC[own].f.indexOf(k),on=own<i||own===i&&u>SC[own].at[j],el=$('a'+k);el.textContent=on?VAL[k]:'';el.className=own===i&&on?'on':''}
  $('res').textContent=i===SC.length-1?'En çok 6.5 sn':''}
const go=n=>{i=(n+SC.length)%SC.length;show()};
$('next').onclick=()=>go(i+1);$('prev').onclick=()=>go(i-1);
addEventListener('keydown',ev=>{if(ev.key==='ArrowRight')go(i+1);if(ev.key==='ArrowLeft'&&i)go(i-1)});
show();window.demo={go,set:v=>{t=v;frame()}};
let last=performance.now();
const loop=now=>{const d=Math.min(.1,Math.max(0,(now-last)/1000));last=now;if(!still&&!window.demo.hold){t+=d;frame()}requestAnimationFrame(loop)};requestAnimationFrame(loop);
}
</script>
</body>
</html>
"""#

// MARK: - Uygulama

final class AppDelegate: NSObject, NSApplicationDelegate {
    var window: NSWindow?
    let model = Calc()

    func applicationDidFinishLaunching(_ notification: Notification) {
        buildMenu()

        let hosting = NSHostingView(rootView: ContentView().environmentObject(model))
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1200, height: 800),
                         styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                         backing: .buffered, defer: false)
        w.title = "Astro Foto Hesap"
        w.titleVisibility = .hidden
        w.titlebarAppearsTransparent = true
        w.appearance = NSAppearance(named: .darkAqua)
        w.backgroundColor = NSColor(red: 0x12 / 255, green: 0x12 / 255, blue: 0x12 / 255, alpha: 1)
        w.contentView = hosting
        w.center()
        forgetFilledFrame("AstroFotoHesapMain")
        w.setFrameAutosaveName("AstroFotoHesapMain")
        w.makeKeyAndOrderFront(nil)
        window = w
        NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: w, queue: .main) { _ in
            GuideWindow.shared.close()      // ana pencere kapanınca uygulama da kapanabilsin
        }

        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    /// Pencere ekranı kaplamış halde kapatıldıysa o boyutu unutur; diğer boyut ve konumlar hatırlanır.
    /// Kayıt biçimi: "x y genişlik yükseklik ekranX ekranY ekranGenişlik ekranYükseklik ..."
    private func forgetFilledFrame(_ name: String) {
        guard let saved = UserDefaults.standard.string(forKey: "NSWindow Frame \(name)") else { return }
        let n = saved.split(separator: " ").prefix(8).compactMap { Double($0) }
        if n.count == 8, n[2] > n[6] * 0.9, n[3] > n[7] * 0.85 { NSWindow.removeFrame(usingName: name) }
    }

    private func buildMenu() {
        let main = NSMenu()

        let appItem = NSMenuItem()
        main.addItem(appItem)
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "Astro Foto Hesap Hakkında",
                        action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Astro Foto Hesap'ı Gizle", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        appMenu.addItem(withTitle: "Astro Foto Hesap'tan Çık", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu

        let editItem = NSMenuItem()
        main.addItem(editItem)
        let editMenu = NSMenu(title: "Düzen")
        editMenu.addItem(withTitle: "Geri Al", action: Selector(("undo:")), keyEquivalent: "z")
        editMenu.addItem(withTitle: "Yinele", action: Selector(("redo:")), keyEquivalent: "Z")
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: "Kes", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "Kopyala", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "Yapıştır", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "Tümünü Seç", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu = editMenu

        let viewItem = NSMenuItem()
        main.addItem(viewItem)
        let viewMenu = NSMenu(title: "Görünüm")
        let night = NSMenuItem(title: "Gece Görüş Modu", action: #selector(toggleNight), keyEquivalent: "n")
        night.keyEquivalentModifierMask = [.command, .shift]
        night.target = self
        viewMenu.addItem(night)
        viewItem.submenu = viewMenu

        let winItem = NSMenuItem()
        main.addItem(winItem)
        let winMenu = NSMenu(title: "Pencere")
        winMenu.addItem(withTitle: "Küçült", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        winMenu.addItem(withTitle: "Kapat", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        winItem.submenu = winMenu

        NSApp.mainMenu = main
    }

    @objc private func toggleNight() { model.nightVision.toggle() }
}

let app = NSApplication.shared
app.setActivationPolicy(.regular)
let delegate = AppDelegate()
app.delegate = delegate
app.run()
