import SwiftUI
import Combine
import AVFoundation

// MARK: - Palette
// #0A0A0A fond | #141414 secondaire | #1C1C1C card | #2E2E2E bordure
// #F5F5F5 texte | #8A8A8A gris moyen | #444 tertiaire | #FFF accent

// MARK: - Ambient Sound

enum AmbientSound: String, CaseIterable, Identifiable {
    case rain  = "Pluie"
    case sea   = "Mer"
    case night = "Nuit"

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .rain:  return "cloud.rain.fill"
        case .sea:   return "water.waves"
        case .night: return "moon.stars.fill"
        }
    }

    var fileName: String {
        switch self {
        case .rain:  return "rain"
        case .sea:   return "sea"
        case .night: return "night"
        }
    }
}

// MARK: - Sound Engine
// Génère un son de notification moderne synthétisé avec AVAudioEngine.
// Pas besoin de fichier .mp3 — 100% code pur.

final class SoundEngine {
    static let shared = SoundEngine()

    private let engine   = AVAudioEngine()
    private let mainMixer: AVAudioMixerNode

    private var ambientPlayer: AVAudioPlayerNode?
    private var ambientEQ: AVAudioUnitEQ?
    private(set) var currentAmbient: AmbientSound?

    private init() {
        mainMixer = engine.mainMixerNode
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
        try? AVAudioSession.sharedInstance().setActive(true)
        try? engine.start()
    }

    // MARK: Ambient

    func toggleAmbient(_ sound: AmbientSound) {
        if currentAmbient == sound {
            stopAmbient()
        } else {
            stopAmbient()
            playAmbient(sound)
        }
    }

    func stopAmbient() {
        guard let player = ambientPlayer else { return }
        let eq = ambientEQ
        ambientPlayer = nil
        ambientEQ = nil
        currentAmbient = nil

        // Fade-out progressif sur 0.5s
        let steps = 20
        let interval = 0.5 / Double(steps)
        let startVolume = player.volume
        for i in 1...steps {
            DispatchQueue.main.asyncAfter(deadline: .now() + interval * Double(i)) { [weak self] in
                player.volume = startVolume * Float(1.0 - Double(i) / Double(steps))
                if i == steps {
                    player.stop()
                    self?.engine.detach(player)
                    if let eq { self?.engine.detach(eq) }
                }
            }
        }
    }

    private func playAmbient(_ sound: AmbientSound) {
        // Essayer de charger un fichier audio (rain.mp3, sea.mp3, night.mp3)
        if let fileBuffer = loadAudioFile(named: sound.fileName) {
            playBuffer(fileBuffer, sound: sound)
        } else {
            // Fallback : son synthétisé
            playGeneratedBuffer(sound: sound)
        }
    }

    private func loadAudioFile(named name: String) -> AVAudioPCMBuffer? {
        guard let url = Bundle.main.url(forResource: name, withExtension: "mp3") ??
                        Bundle.main.url(forResource: name, withExtension: "wav"),
              let file = try? AVAudioFile(forReading: url)
        else { return nil }

        let frameCount = AVAudioFrameCount(file.length)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: frameCount)
        else { return nil }
        try? file.read(into: buffer)
        return buffer
    }

    private func playBuffer(_ buffer: AVAudioPCMBuffer, sound: AmbientSound) {
        let player = AVAudioPlayerNode()
        engine.attach(player)
        engine.connect(player, to: mainMixer, format: buffer.format)

        player.scheduleBuffer(buffer, at: nil, options: .loops)
        player.volume = 0.35
        player.play()

        ambientPlayer = player
        ambientEQ = nil
        currentAmbient = sound
    }

    private func playGeneratedBuffer(sound: AmbientSound) {
        let sampleRate: Double = 44100
        let duration: Double = 4.0
        let frameCount = AVAudioFrameCount(sampleRate * duration)
        guard let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1),
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frameCount)
        else { return }
        buffer.frameLength = frameCount
        let data = buffer.floatChannelData![0]

        switch sound {
        case .rain:  fillRain(data, count: Int(frameCount), sampleRate: Float(sampleRate))
        case .sea:   fillSea(data, count: Int(frameCount), sampleRate: Float(sampleRate))
        case .night: fillNight(data, count: Int(frameCount), sampleRate: Float(sampleRate))
        }

        let fade = Int(sampleRate * 0.05)
        for i in 0..<fade {
            let env = Float(i) / Float(fade)
            data[i] *= env
            data[Int(frameCount) - 1 - i] *= env
        }

        let player = AVAudioPlayerNode()
        engine.attach(player)

        let eq = AVAudioUnitEQ(numberOfBands: 1)
        eq.bands[0].filterType = .lowPass
        eq.bands[0].frequency = sound == .night ? 6000 : 3000
        eq.bands[0].bandwidth = 1.0
        eq.bands[0].bypass = false
        engine.attach(eq)

        engine.connect(player, to: eq, format: format)
        engine.connect(eq, to: mainMixer, format: format)

        player.scheduleBuffer(buffer, at: nil, options: .loops)
        player.volume = 0.35
        player.play()

        ambientPlayer = player
        ambientEQ = eq
        currentAmbient = sound
    }

    private func fillRain(_ data: UnsafeMutablePointer<Float>, count: Int, sampleRate: Float) {
        for i in 0..<count {
            let noise = Float.random(in: -1...1)
            let mod = 0.7 + 0.3 * sin(2 * .pi * 0.15 * Float(i) / sampleRate)
            data[i] = noise * 0.12 * mod
        }
    }

    private func fillSea(_ data: UnsafeMutablePointer<Float>, count: Int, sampleRate: Float) {
        for i in 0..<count {
            let t = Float(i) / sampleRate
            let noise = Float.random(in: -1...1)
            let wave = 0.5 + 0.5 * sin(2 * .pi * 0.25 * t)
            let rumble = 0.3 * sin(2 * .pi * 55 * t)
            data[i] = (noise * 0.08 * wave + rumble * 0.04 * wave)
        }
    }

    private func fillNight(_ data: UnsafeMutablePointer<Float>, count: Int, sampleRate: Float) {
        for i in 0..<count {
            let t = Float(i) / sampleRate
            let noise = Float.random(in: -1...1) * 0.03
            let chirpRate: Float = 12.0
            let chirpEnv = max(0, sin(2 * .pi * chirpRate * t))
            let chirp = sin(2 * .pi * 4200 * t) * chirpEnv * 0.06
            let chirp2Env = max(0, sin(2 * .pi * 9.0 * t + 1.8))
            let chirp2 = sin(2 * .pi * 3800 * t) * chirp2Env * 0.04
            data[i] = noise + chirp + chirp2
        }
    }

    /// Joue une mélodie "ding" moderne : 3 notes ascendantes en sine wave.
    func playCompletionChime() {
        // Notes (Hz) + délai (s) + durée (s) + volume
        let notes: [(freq: Float, delay: Double, dur: Double, vol: Float)] = [
            (523.25, 0.00, 0.35, 0.55),   // C5
            (659.25, 0.18, 0.35, 0.50),   // E5
            (783.99, 0.36, 0.55, 0.60),   // G5
            (1046.5, 0.55, 0.80, 0.45),   // C6
        ]
        for note in notes {
            DispatchQueue.main.asyncAfter(deadline: .now() + note.delay) {
                self.playTone(frequency: note.freq, duration: note.dur, volume: note.vol)
            }
        }
    }

    private func playTone(frequency: Float, duration: Double, volume: Float) {
        let sampleRate: Double = 44100
        let frameCount = AVAudioFrameCount(sampleRate * duration)
        guard let buffer = AVAudioPCMBuffer(
            pcmFormat: AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1)!,
            frameCapacity: frameCount
        ) else { return }

        buffer.frameLength = frameCount
        let data = buffer.floatChannelData![0]
        let attackFrames  = Int(sampleRate * 0.008)
        let releaseFrames = Int(sampleRate * duration * 0.45)

        for i in 0..<Int(frameCount) {
            let t        = Float(i) / Float(sampleRate)
            let sine     = sin(2 * .pi * frequency * t)
            // Harmonique légère pour un son plus chaud
            let harmonic = 0.18 * sin(4 * .pi * frequency * t)
            var envelope: Float = 1.0
            if i < attackFrames {
                envelope = Float(i) / Float(attackFrames)
            } else {
                let releaseStart = Int(frameCount) - releaseFrames
                if i > releaseStart {
                    envelope = 1.0 - Float(i - releaseStart) / Float(releaseFrames)
                }
            }
            data[i] = (sine + harmonic) * envelope * volume * 0.6
        }

        let player = AVAudioPlayerNode()
        engine.attach(player)

        let eq = AVAudioUnitEQ(numberOfBands: 1)
        eq.bands[0].filterType  = .highShelf
        eq.bands[0].frequency   = 4000
        eq.bands[0].gain        = 3
        eq.bands[0].bypass      = false
        engine.attach(eq)

        engine.connect(player, to: eq,        format: buffer.format)
        engine.connect(eq,     to: mainMixer, format: buffer.format)

        player.scheduleBuffer(buffer, completionHandler: {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                player.stop()
                self.engine.detach(player)
                self.engine.detach(eq)
            }
        })
        player.play()
    }
}

// MARK: - UserDefaults keys

private enum PrefKey {
    static let focusMin      = "pomo_focusMin"
    static let shortMin      = "pomo_shortMin"
    static let longMin       = "pomo_longMin"
    static let themeColor    = "pomo_themeColor"
}

// MARK: - Theme Colors

enum ThemeColor: String, CaseIterable, Identifiable {
    case white   = "Blanc"
    case red     = "Rouge"
    case orange  = "Orange"
    case yellow  = "Jaune"
    case green   = "Vert"
    case mint    = "Menthe"
    case blue    = "Bleu"
    case purple  = "Violet"
    case pink    = "Rose"

    var id: String { rawValue }

    var color: Color {
        switch self {
        case .white:  return Color(white: 0.95)
        case .red:    return Color(red: 0.95, green: 0.30, blue: 0.30)
        case .orange: return Color(red: 0.95, green: 0.60, blue: 0.20)
        case .yellow: return Color(red: 0.95, green: 0.85, blue: 0.25)
        case .green:  return Color(red: 0.30, green: 0.85, blue: 0.45)
        case .mint:   return Color(red: 0.30, green: 0.85, blue: 0.75)
        case .blue:   return Color(red: 0.35, green: 0.55, blue: 0.95)
        case .purple: return Color(red: 0.65, green: 0.40, blue: 0.95)
        case .pink:   return Color(red: 0.95, green: 0.40, blue: 0.65)
        }
    }
}

// MARK: - Models

enum TimerMode: String, CaseIterable, Identifiable {
    case focus      = "Focus"
    case shortBreak = "Pause courte"
    case longBreak  = "Pause longue"

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .focus:      return "flame.fill"
        case .shortBreak: return "leaf.fill"
        case .longBreak:  return "moon.stars.fill"
        }
    }

    var accentBrightness: Double {
        switch self {
        case .focus:      return 1.00
        case .shortBreak: return 0.72
        case .longBreak:  return 0.52
        }
    }

    var accentColor: Color { Color(white: accentBrightness) }
}

// MARK: - ViewModel

class PomodoroViewModel: ObservableObject {
    @Published var mode: TimerMode = .focus
    @Published var timeRemaining: TimeInterval = 25 * 60
    @Published var isRunning: Bool = false
    @Published var completedPomodoros: Int = 0
    @Published var progress: Double = 0.0
    @Published var showCompletionEffect: Bool = false
    @Published var completedMode: TimerMode = .focus
    @Published var activeAmbient: AmbientSound? = nil

    // Persistés dans UserDefaults
    @Published var focusMinutes: Int {
        didSet { UserDefaults.standard.set(focusMinutes, forKey: PrefKey.focusMin) }
    }
    @Published var shortBreakMinutes: Int {
        didSet { UserDefaults.standard.set(shortBreakMinutes, forKey: PrefKey.shortMin) }
    }
    @Published var longBreakMinutes: Int {
        didSet { UserDefaults.standard.set(longBreakMinutes, forKey: PrefKey.longMin) }
    }
    @Published var themeColor: ThemeColor {
        didSet { UserDefaults.standard.set(themeColor.rawValue, forKey: PrefKey.themeColor) }
    }

    private var timer: AnyCancellable?
    private var startTime: Date?
    private var accumulatedTime: TimeInterval = 0

    init() {
        let ud = UserDefaults.standard
        focusMinutes      = ud.integer(forKey: PrefKey.focusMin)  .nonZero ?? 25
        shortBreakMinutes = ud.integer(forKey: PrefKey.shortMin)  .nonZero ?? 5
        longBreakMinutes  = ud.integer(forKey: PrefKey.longMin)   .nonZero ?? 15
        themeColor        = ThemeColor(rawValue: ud.string(forKey: PrefKey.themeColor) ?? "") ?? .white
        timeRemaining     = TimeInterval(focusMinutes * 60)
    }

    /// Couleur d'accent adaptée au mode (pleine intensité en focus, atténuée pour les pauses)
    func accentColor(for m: TimerMode) -> Color {
        let base = themeColor.color
        switch m {
        case .focus:      return base
        case .shortBreak: return base.opacity(0.72)
        case .longBreak:  return base.opacity(0.52)
        }
    }

    func duration(for m: TimerMode) -> TimeInterval {
        switch m {
        case .focus:      return TimeInterval(focusMinutes      * 60)
        case .shortBreak: return TimeInterval(shortBreakMinutes * 60)
        case .longBreak:  return TimeInterval(longBreakMinutes  * 60)
        }
    }

    var timeString: String {
        String(format: "%02d:%02d", Int(timeRemaining) / 60, Int(timeRemaining) % 60)
    }

    var displayMinutes: Int { Int(timeRemaining) / 60 }
    var displaySeconds: Int { Int(timeRemaining) % 60 }

    func toggleAmbient(_ sound: AmbientSound) {
        SoundEngine.shared.toggleAmbient(sound)
        activeAmbient = SoundEngine.shared.currentAmbient
    }

    func switchMode(_ newMode: TimerMode) {
        stopTimer(); mode = newMode
        timeRemaining = duration(for: newMode); accumulatedTime = 0; progress = 0.0
    }

    func applyDurationChange() {
        if !isRunning {
            timeRemaining = duration(for: mode); accumulatedTime = 0; progress = 0.0
        }
    }

    func toggleTimer() { isRunning ? pauseTimer() : startTimer() }

    func startTimer() {
        isRunning = true; startTime = Date()
        timer = Timer.publish(every: 0.1, on: .main, in: .common)
            .autoconnect().sink { [weak self] _ in self?.tick() }
    }

    func pauseTimer() {
        accumulatedTime += Date().timeIntervalSince(startTime ?? Date())
        startTime = nil; isRunning = false; timer?.cancel(); timer = nil
    }

    func resetTimer() {
        stopTimer(); timeRemaining = duration(for: mode); accumulatedTime = 0; progress = 0.0
    }

    private func stopTimer() {
        isRunning = false; timer?.cancel(); timer = nil; startTime = nil
    }

    private func tick() {
        let elapsed   = accumulatedTime + Date().timeIntervalSince(startTime ?? Date())
        let total     = duration(for: mode)
        timeRemaining = max(0, total - elapsed)
        progress      = min(1.0, elapsed / total)
        if timeRemaining == 0 { completeSession() }
    }

    private func completeSession() {
        stopTimer()
        completedMode = mode
        if mode == .focus { completedPomodoros += 1 }
        // 🔔 Son de complétion moderne
        SoundEngine.shared.playCompletionChime()
        showCompletionEffect = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 3.0) {
            self.showCompletionEffect = false
            self.resetTimer()
        }
    }
}

// Petit helper pour UserDefaults
private extension Int {
    var nonZero: Int? { self == 0 ? nil : self }
}

// MARK: - Flip Clock

private let flipCardWidth: CGFloat = 76
private let flipCardHeight: CGFloat = 120
private let flipFontSize: CGFloat = 80
private let flipCorner: CGFloat = 12

/// Half-card that clips either the top or bottom of a digit
struct FlipHalf: View {
    let digit: String
    let isTop: Bool

    var body: some View {
        Text(digit)
            .font(.system(size: flipFontSize, weight: .medium, design: .monospaced))
            .foregroundColor(Color(white: 0.94))
            .frame(width: flipCardWidth, height: flipCardHeight)
            .background(Color(white: 0.09))
            .clipped()
            // Offset the text so we only see the relevant half
            .offset(y: isTop ? flipCardHeight * 0.25 : -flipCardHeight * 0.25)
            .frame(width: flipCardWidth, height: flipCardHeight / 2)
            .clipped()
            .overlay(
                // Subtle gradient for depth
                LinearGradient(
                    colors: isTop
                        ? [Color.clear, Color.black.opacity(0.15)]
                        : [Color.black.opacity(0.2), Color.clear],
                    startPoint: .top, endPoint: .bottom
                )
            )
            .clipShape(
                UnevenRoundedRectangle(
                    topLeadingRadius: isTop ? flipCorner : 0,
                    bottomLeadingRadius: isTop ? 0 : flipCorner,
                    bottomTrailingRadius: isTop ? 0 : flipCorner,
                    topTrailingRadius: isTop ? flipCorner : 0
                )
            )
            .overlay(
                UnevenRoundedRectangle(
                    topLeadingRadius: isTop ? flipCorner : 0,
                    bottomLeadingRadius: isTop ? 0 : flipCorner,
                    bottomTrailingRadius: isTop ? 0 : flipCorner,
                    topTrailingRadius: isTop ? flipCorner : 0
                )
                .stroke(Color(white: 0.16), lineWidth: 1)
            )
    }
}

/// A single digit card with flip animation
struct FlipDigitView: View {
    let digit: String

    @State private var currentDigit: String = ""
    @State private var previousDigit: String = ""
    @State private var animatingTop: Bool = false
    @State private var animatingBottom: Bool = false

    var body: some View {
        VStack(spacing: 1.5) {
            // TOP HALF
            ZStack {
                // New digit (revealed underneath)
                FlipHalf(digit: currentDigit, isTop: true)

                // Old digit flipping away (top flap falls down)
                FlipHalf(digit: previousDigit, isTop: true)
                    .rotation3DEffect(
                        .degrees(animatingTop ? -90 : 0),
                        axis: (x: 1, y: 0, z: 0),
                        anchor: .bottom,
                        perspective: 0.4
                    )
                    .opacity(animatingTop ? 0 : 1)
            }

            // BOTTOM HALF
            ZStack {
                // Old digit (static behind)
                FlipHalf(digit: previousDigit, isTop: false)

                // New digit flipping in (bottom flap rises up)
                FlipHalf(digit: currentDigit, isTop: false)
                    .rotation3DEffect(
                        .degrees(animatingBottom ? 0 : 90),
                        axis: (x: 1, y: 0, z: 0),
                        anchor: .top,
                        perspective: 0.4
                    )
                    .opacity(animatingBottom ? 1 : 0)
            }
        }
        .frame(width: flipCardWidth, height: flipCardHeight)
        .onAppear {
            currentDigit = digit
            previousDigit = digit
        }
        .onChange(of: digit) { oldValue, newValue in
            previousDigit = oldValue
            currentDigit = newValue
            animatingTop = false
            animatingBottom = false

            // Phase 1: top flap falls
            withAnimation(.easeIn(duration: 0.2)) {
                animatingTop = true
            }
            // Phase 2: bottom flap rises
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                withAnimation(.easeOut(duration: 0.2)) {
                    animatingBottom = true
                }
            }
        }
    }
}

struct FlipClockView: View {
    let minutes: Int
    let seconds: Int
    let progress: Double
    let accent: Color
    let mode: TimerMode

    private var minTens: String { String(minutes / 10) }
    private var minOnes: String { String(minutes % 10) }
    private var secTens: String { String(seconds / 10) }
    private var secOnes: String { String(seconds % 10) }

    // Base width of the digit row
    private var baseWidth: CGFloat { flipCardWidth * 4 + 6 * 3 + 8 * 2 + 4 * 2 }

    var body: some View {
        GeometryReader { geo in
            let scale = min(geo.size.width / (baseWidth + 40), 1.5)
            VStack(spacing: 16) {
                // Mode icon
                Image(systemName: mode.icon)
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundColor(accent.opacity(0.7))
                    .animation(.easeInOut(duration: 0.4), value: mode)

                // Digits
                HStack(spacing: 6) {
                    FlipDigitView(digit: minTens)
                    FlipDigitView(digit: minOnes)

                    VStack(spacing: 14) {
                        Circle().fill(Color(white: 0.35)).frame(width: 8, height: 8)
                        Circle().fill(Color(white: 0.35)).frame(width: 8, height: 8)
                    }
                    .padding(.horizontal, 4)

                    FlipDigitView(digit: secTens)
                    FlipDigitView(digit: secOnes)
                }

                // Mode label
                Text(mode.rawValue.uppercased())
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .foregroundColor(Color(white: 0.28)).kerning(2)

                // Progress bar
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 2)
                        .fill(Color(white: 0.1))
                        .frame(height: 3)

                    GeometryReader { barGeo in
                        RoundedRectangle(cornerRadius: 2)
                            .fill(
                                LinearGradient(colors: [Color(white: 0.35), accent],
                                               startPoint: .leading, endPoint: .trailing)
                            )
                            .frame(width: barGeo.size.width * progress, height: 3)
                            .animation(.easeInOut(duration: 0.25), value: progress)
                    }
                    .frame(height: 3)
                }
                .frame(width: baseWidth)
                .padding(.top, 4)
            }
            .scaleEffect(scale)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

// MARK: - Mode Pill

struct ModePillButton: View {
    let mode: TimerMode; let isSelected: Bool; let accent: Color; let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: mode.icon).font(.system(size: 11, weight: .semibold))
                Text(mode.rawValue).font(.system(size: 13, weight: .semibold))
            }
            .foregroundColor(isSelected ? Color(white: 0.0) : Color(white: 0.55))
            .padding(.horizontal, 16).padding(.vertical, 9)
            .background(Capsule().fill(isSelected ? accent : Color(white: 0.1)))
            .overlay(Capsule().stroke(Color(white: isSelected ? 0 : 0.18), lineWidth: 1))
        }
        .buttonStyle(.plain)
        .scaleEffect(isSelected ? 1.04 : 1.0)
        .animation(.spring(response: 0.3, dampingFraction: 0.7), value: isSelected)
    }
}

// MARK: - Session Dots

struct SessionDots: View {
    let count: Int
    let accent: Color
    var body: some View {
        HStack(spacing: 7) {
            ForEach(0..<8, id: \.self) { i in
                let filled = i < count % 9
                Circle()
                    .fill(filled ? accent : Color(white: 0.18))
                    .frame(width: 7, height: 7)
                    .scaleEffect(filled ? 1.2 : 1.0)
                    .animation(.spring(response: 0.4).delay(Double(i) * 0.04), value: count)
            }
        }
    }
}

// MARK: - Control Button

struct ControlButton: View {
    let icon: String; let size: CGFloat; let isFilled: Bool; var accent: Color? = nil; let action: () -> Void
    @State private var pressed = false

    var body: some View {
        Button(action: {
            withAnimation(.spring(response: 0.18, dampingFraction: 0.5)) { pressed = true }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.14) { pressed = false }
            action()
        }) {
            ZStack {
                if isFilled, let accent {
                    Circle().fill(accent)
                        .frame(width: size, height: size)
                        .shadow(color: accent.opacity(0.35), radius: 20, y: 6)
                        .shadow(color: accent.opacity(0.12), radius: 4, y: 2)
                } else if isFilled {
                    Circle().fill(Color(white: 0.96))
                        .frame(width: size, height: size)
                        .shadow(color: .white.opacity(0.25), radius: 20, y: 6)
                        .shadow(color: .white.opacity(0.08), radius: 4, y: 2)
                } else {
                    Circle().fill(Color(white: 0.1))
                        .frame(width: size, height: size)
                        .overlay(Circle().stroke(Color(white: 0.2), lineWidth: 1))
                }
                Image(systemName: icon)
                    .font(.system(size: size * 0.36, weight: .bold))
                    .foregroundColor(isFilled ? Color(white: 0.05) : Color(white: 0.6))
            }
        }
        .buttonStyle(.plain).scaleEffect(pressed ? 0.88 : 1.0)
    }
}

// MARK: - Completion Overlay

struct CompletionOverlay: View {
    let mode: TimerMode
    let accent: Color
    let completedPomodoros: Int

    @State private var scale: CGFloat = 0.2
    @State private var opacity: Double = 0
    @State private var ringScale: CGFloat = 0.6
    @State private var wave1: CGFloat = 1.0
    @State private var wave2: CGFloat = 1.0

    private var isLongBreakTime: Bool {
        mode == .focus && completedPomodoros % 4 == 0 && completedPomodoros > 0
    }

    private var title: String {
        if isLongBreakTime { return "4 focus complétés !" }
        switch mode {
        case .focus:      return "Focus terminé"
        case .shortBreak: return "Pause terminée"
        case .longBreak:  return "Longue pause terminée"
        }
    }

    private var subtitle: String {
        if isLongBreakTime { return "Tu l'as bien mérité, fais une longue pause !" }
        switch mode {
        case .focus:      return "Bien joué, prends une pause !"
        case .shortBreak: return "C'est reparti, on se concentre !"
        case .longBreak:  return "Rechargé à bloc, go !"
        }
    }

    private var icon: String {
        if isLongBreakTime { return "trophy.fill" }
        switch mode {
        case .focus:      return "checkmark"
        case .shortBreak: return "leaf.fill"
        case .longBreak:  return "moon.stars.fill"
        }
    }

    var body: some View {
        ZStack {
            Rectangle().fill(.ultraThinMaterial).ignoresSafeArea()
                .overlay(Color(white: 0.0).opacity(0.45).ignoresSafeArea())

            // Ondes d'expansion
            Circle()
                .stroke(accent.opacity(0.7), lineWidth: 1.2)
                .frame(width: 180, height: 180)
                .scaleEffect(wave1).opacity(opacity * (2.0 - wave1) * 0.3)
            Circle()
                .stroke(accent.opacity(0.5), lineWidth: 0.8)
                .frame(width: 180, height: 180)
                .scaleEffect(wave2).opacity(opacity * (2.5 - wave2) * 0.2)

            VStack(spacing: 18) {
                ZStack {
                    Circle().fill(accent)
                        .frame(width: 90, height: 90)
                        .shadow(color: accent.opacity(0.45), radius: 32)
                    Image(systemName: icon)
                        .font(.system(size: 36, weight: .bold))
                        .foregroundColor(Color(white: 0.05))
                }
                VStack(spacing: 6) {
                    Text(title)
                        .font(.system(size: 22, weight: .bold, design: .rounded))
                        .foregroundColor(Color(white: 0.95))
                    Text(subtitle)
                        .font(.system(size: 15)).foregroundColor(Color(white: 0.45))
                }
            }
            .scaleEffect(scale).opacity(opacity)
        }
        .onAppear {
            withAnimation(.spring(response: 0.55, dampingFraction: 0.65)) {
                scale = 1.0; opacity = 1.0
            }
            withAnimation(.easeOut(duration: 1.4)) { wave1 = 2.2 }
            withAnimation(.easeOut(duration: 1.8).delay(0.3)) { wave2 = 2.8 }
        }
    }
}

// MARK: - Duration Stepper Row

struct DurationStepperRow: View {
    let mode: TimerMode; let accent: Color; @Binding var minutes: Int; let onChanged: () -> Void

    var body: some View {
        HStack(spacing: 0) {
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10).fill(Color(white: 0.1))
                        .frame(width: 36, height: 36)
                        .overlay(RoundedRectangle(cornerRadius: 10)
                            .stroke(Color(white: 0.2), lineWidth: 1))
                    Image(systemName: mode.icon)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(accent)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(mode.rawValue)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(Color(white: 0.85))
                    Text("\(minutes) min")
                        .font(.system(size: 11, weight: .medium, design: .monospaced))
                        .foregroundColor(Color(white: 0.4))
                }
            }
            Spacer()
            HStack(spacing: 6) {
                stepBtn(icon: "minus", enabled: minutes > 1) {
                    if minutes > 1 { minutes -= 1; onChanged() }
                }
                Text("\(minutes)")
                    .font(.system(size: 17, weight: .bold, design: .monospaced))
                    .foregroundColor(Color(white: 0.92)).frame(width: 32)
                    .contentTransition(.numericText())
                    .animation(.easeInOut(duration: 0.12), value: minutes)
                stepBtn(icon: "plus", enabled: minutes < 99) {
                    if minutes < 99 { minutes += 1; onChanged() }
                }
            }
        }
        .padding(.horizontal, 18).padding(.vertical, 14)
        .background(
            RoundedRectangle(cornerRadius: 16).fill(Color(white: 0.07))
                .overlay(RoundedRectangle(cornerRadius: 16)
                    .stroke(Color(white: 0.14), lineWidth: 1))
        )
    }

    @ViewBuilder
    private func stepBtn(icon: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 13, weight: .bold))
                .foregroundColor(enabled ? Color(white: 0.7) : Color(white: 0.25))
                .frame(width: 34, height: 34)
                .background(Color(white: 0.1))
                .clipShape(Circle())
                .overlay(Circle().stroke(Color(white: 0.2), lineWidth: 1))
        }.buttonStyle(.plain)
    }
}

// MARK: - Settings Sheet

struct SettingsSheet: View {
    @ObservedObject var vm: PomodoroViewModel
    @Binding var isPresented: Bool

    @State private var focusMin: Int  = 25
    @State private var shortMin: Int  = 5
    @State private var longMin:  Int  = 15
    @State private var selectedTheme: ThemeColor = .white
    @State private var didChange      = false
    @State private var activeMode: TimerMode = .focus

    var body: some View {
        ZStack {
            Color(white: 0.05).ignoresSafeArea()

            VStack(spacing: 0) {
                // Handle
                RoundedRectangle(cornerRadius: 3).fill(Color(white: 0.22))
                    .frame(width: 38, height: 4).padding(.top, 14).padding(.bottom, 20)

                // Header
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("MINUTEURS")
                            .font(.system(size: 10, weight: .heavy, design: .monospaced))
                            .foregroundColor(Color(white: 0.35)).kerning(3)
                        Text("Personnaliser")
                            .font(.system(size: 22, weight: .bold, design: .rounded))
                            .foregroundColor(Color(white: 0.92))
                    }
                    Spacer()
                    Button { isPresented = false } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundColor(Color(white: 0.5))
                            .frame(width: 34, height: 34)
                            .background(Color(white: 0.1)).clipShape(Circle())
                            .overlay(Circle().stroke(Color(white: 0.18), lineWidth: 1))
                    }.buttonStyle(.plain)
                }
                .padding(.horizontal, 24).padding(.bottom, 22)

                // Mode tab
                HStack(spacing: 0) {
                    ForEach(TimerMode.allCases) { m in
                        Button {
                            withAnimation(.spring(response: 0.3, dampingFraction: 0.75)) {
                                activeMode = m
                            }
                        } label: {
                            VStack(spacing: 4) {
                                Image(systemName: m.icon).font(.system(size: 13, weight: .semibold))
                                Text(m.rawValue).font(.system(size: 11, weight: .semibold))
                                    .lineLimit(1).minimumScaleFactor(0.7)
                            }
                            .foregroundColor(activeMode == m ? Color(white: 0.05) : Color(white: 0.45))
                            .frame(maxWidth: .infinity).padding(.vertical, 10)
                            .background(
                                RoundedRectangle(cornerRadius: 11)
                                    .fill(activeMode == m ? vm.accentColor(for: m) : Color.clear)
                            )
                        }.buttonStyle(.plain)
                    }
                }
                .padding(5)
                .background(RoundedRectangle(cornerRadius: 16).fill(Color(white: 0.1))
                    .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color(white: 0.16), lineWidth: 1)))
                .padding(.horizontal, 24).padding(.bottom, 20)

                ScrollView(showsIndicators: false) {
                    VStack(spacing: 16) {

                        // Preview
                        ZStack {
                            RoundedRectangle(cornerRadius: 24).fill(Color(white: 0.08))
                                .overlay(RoundedRectangle(cornerRadius: 24)
                                    .stroke(Color(white: 0.15), lineWidth: 1))
                            Circle().fill(vm.accentColor(for: activeMode).opacity(0.06))
                                .frame(width: 180, height: 180).blur(radius: 30)
                            VStack(spacing: 8) {
                                Image(systemName: activeMode.icon)
                                    .font(.system(size: 24, weight: .semibold))
                                    .foregroundColor(vm.accentColor(for: activeMode))
                                Text(previewTime)
                                    .font(.system(size: 56, weight: .thin, design: .monospaced))
                                    .foregroundColor(Color(white: 0.94))
                                    .contentTransition(.numericText())
                                    .animation(.easeInOut(duration: 0.12), value: previewTime)
                                Text(activeMode.rawValue.uppercased())
                                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                                    .foregroundColor(Color(white: 0.3)).kerning(2)
                            }
                        }
                        .frame(height: 170)
                        .animation(.easeInOut(duration: 0.3), value: activeMode)

                        // Slider
                        VStack(alignment: .leading, spacing: 10) {
                            HStack {
                                Text("Réglage rapide")
                                    .font(.system(size: 12, weight: .medium))
                                    .foregroundColor(Color(white: 0.38))
                                Spacer()
                                Text("\(currentMinutes) min")
                                    .font(.system(size: 13, weight: .bold, design: .monospaced))
                                    .foregroundColor(vm.accentColor(for: activeMode))
                                    .contentTransition(.numericText())
                                    .animation(.easeInOut(duration: 0.12), value: currentMinutes)
                            }
                            Slider(value: Binding(
                                get: { Double(currentMinutes) },
                                set: { updateActive(Int($0)); didChange = true }
                            ), in: activeMode == .focus ? 1...120 : 1...60, step: 1)
                            .tint(vm.accentColor(for: activeMode))
                        }
                        .padding(.horizontal, 20).padding(.vertical, 16)
                        .background(RoundedRectangle(cornerRadius: 16).fill(Color(white: 0.07))
                            .overlay(RoundedRectangle(cornerRadius: 16)
                                .stroke(Color(white: 0.13), lineWidth: 1)))

                        // Séparateur
                        HStack {
                            Rectangle().fill(Color(white: 0.13)).frame(height: 1)
                            Text("TOUS LES MODES")
                                .font(.system(size: 9, weight: .heavy, design: .monospaced))
                                .foregroundColor(Color(white: 0.28)).kerning(2).fixedSize()
                            Rectangle().fill(Color(white: 0.13)).frame(height: 1)
                        }

                        // Steppers
                        VStack(spacing: 10) {
                            DurationStepperRow(mode: .focus,      accent: vm.accentColor(for: .focus),      minutes: $focusMin) { didChange = true }
                            DurationStepperRow(mode: .shortBreak, accent: vm.accentColor(for: .shortBreak), minutes: $shortMin) { didChange = true }
                            DurationStepperRow(mode: .longBreak,  accent: vm.accentColor(for: .longBreak),  minutes: $longMin)  { didChange = true }
                        }

                        // Séparateur couleur
                        HStack {
                            Rectangle().fill(Color(white: 0.13)).frame(height: 1)
                            Text("COULEUR D'ACCENT")
                                .font(.system(size: 9, weight: .heavy, design: .monospaced))
                                .foregroundColor(Color(white: 0.28)).kerning(2).fixedSize()
                            Rectangle().fill(Color(white: 0.13)).frame(height: 1)
                        }

                        // Sélecteur de couleur
                        VStack(alignment: .leading, spacing: 12) {
                            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 5), spacing: 12) {
                                ForEach(ThemeColor.allCases) { theme in
                                    Button {
                                        withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) {
                                            selectedTheme = theme
                                            didChange = true
                                        }
                                    } label: {
                                        ZStack {
                                            Circle().fill(theme.color)
                                                .frame(width: 40, height: 40)
                                                .shadow(color: selectedTheme == theme ? theme.color.opacity(0.5) : .clear, radius: 8)
                                            if selectedTheme == theme {
                                                Circle().stroke(Color(white: 0.95), lineWidth: 2.5)
                                                    .frame(width: 48, height: 48)
                                                Image(systemName: "checkmark")
                                                    .font(.system(size: 14, weight: .bold))
                                                    .foregroundColor(theme == .white || theme == .yellow ? Color(white: 0.1) : .white)
                                            }
                                        }
                                    }
                                    .buttonStyle(.plain)
                                }
                            }

                            if selectedTheme != .white {
                                Text(selectedTheme.rawValue)
                                    .font(.system(size: 12, weight: .medium))
                                    .foregroundColor(Color(white: 0.4))
                                    .frame(maxWidth: .infinity, alignment: .center)
                            }
                        }
                        .padding(.horizontal, 20).padding(.vertical, 18)
                        .background(RoundedRectangle(cornerRadius: 16).fill(Color(white: 0.07))
                            .overlay(RoundedRectangle(cornerRadius: 16)
                                .stroke(Color(white: 0.13), lineWidth: 1)))

                        Spacer().frame(height: 8)
                    }
                    .padding(.horizontal, 24)
                }

                // Apply
                Button {
                    vm.focusMinutes      = focusMin
                    vm.shortBreakMinutes = shortMin
                    vm.longBreakMinutes  = longMin
                    vm.themeColor        = selectedTheme
                    vm.applyDurationChange()
                    isPresented = false
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: didChange ? "checkmark.circle.fill" : "xmark.circle.fill")
                            .font(.system(size: 17))
                        Text(didChange ? "Appliquer" : "Fermer")
                            .font(.system(size: 16, weight: .semibold))
                    }
                    .foregroundColor(didChange ? Color(white: 0.06) : Color(white: 0.55))
                    .frame(maxWidth: .infinity).padding(.vertical, 16)
                    .background(RoundedRectangle(cornerRadius: 16)
                        .fill(didChange ? Color(white: 0.94) : Color(white: 0.1)))
                    .overlay(RoundedRectangle(cornerRadius: 16)
                        .stroke(Color(white: didChange ? 0 : 0.18), lineWidth: 1))
                    .shadow(color: didChange ? Color.white.opacity(0.2) : .clear, radius: 12, y: 4)
                    .animation(.easeInOut(duration: 0.25), value: didChange)
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 24).padding(.vertical, 20)
            }
        }
        .onAppear {
            focusMin      = vm.focusMinutes
            shortMin      = vm.shortBreakMinutes
            longMin       = vm.longBreakMinutes
            selectedTheme = vm.themeColor
        }
        .preferredColorScheme(.dark)
    }

    private var previewTime: String { String(format: "%02d:00", currentMinutes) }

    private var currentMinutes: Int {
        switch activeMode {
        case .focus:      return focusMin
        case .shortBreak: return shortMin
        case .longBreak:  return longMin
        }
    }

    private func updateActive(_ v: Int) {
        switch activeMode {
        case .focus:      focusMin = v
        case .shortBreak: shortMin = v
        case .longBreak:  longMin  = v
        }
    }
}

// MARK: - Main View

struct ContentView: View {
    @StateObject private var vm = PomodoroViewModel()
    @State private var showSettings = false

    var body: some View {
        ZStack {
            Color(white: 0.04).ignoresSafeArea()

            GeometryReader { geo in
                ZStack {
                    Circle().fill(vm.accentColor(for: vm.mode).opacity(0.04))
                        .frame(width: 500, height: 500).blur(radius: 100)
                        .offset(x: -60, y: -100)
                    Circle().fill(Color(white: 0.08))
                        .frame(width: 350, height: 350).blur(radius: 80)
                        .offset(x: geo.size.width * 0.4, y: geo.size.height * 0.55)
                }
            }
            .ignoresSafeArea()
            .animation(.easeInOut(duration: 1.0), value: vm.mode)

            VStack(spacing: 0) {

                // Header
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("POMODORO")
                            .font(.system(size: 10, weight: .heavy, design: .monospaced))
                            .foregroundColor(Color(white: 0.3)).kerning(4)
                        Text("Flow Timer")
                            .font(.system(size: 22, weight: .bold, design: .rounded))
                            .foregroundColor(Color(white: 0.92))
                    }
                    Spacer()
                    HStack(spacing: 6) {
                        Circle()
                            .fill(vm.isRunning ? Color(white: 0.85) : Color(white: 0.22))
                            .frame(width: 6, height: 6)
                            .shadow(color: vm.isRunning ? .white.opacity(0.6) : .clear, radius: 4)
                        Text(vm.isRunning ? "En cours" : "Pause")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundColor(Color(white: vm.isRunning ? 0.5 : 0.28))
                    }
                    .animation(.easeInOut(duration: 0.3), value: vm.isRunning)
                    .padding(.trailing, 12)

                    Button { showSettings = true } label: {
                        Image(systemName: "slider.horizontal.3")
                            .font(.system(size: 15, weight: .medium))
                            .foregroundColor(Color(white: 0.55))
                            .frame(width: 38, height: 38)
                            .background(Color(white: 0.1)).clipShape(Circle())
                            .overlay(Circle().stroke(Color(white: 0.18), lineWidth: 1))
                    }.buttonStyle(.plain)
                }
                .padding(.horizontal, 28).padding(.top, 24).padding(.bottom, 28)

                // Mode pills
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(TimerMode.allCases) { mode in
                            ModePillButton(mode: mode, isSelected: vm.mode == mode, accent: vm.accentColor(for: mode)) {
                                vm.switchMode(mode)
                            }
                        }
                    }.padding(.horizontal, 28)
                }.padding(.bottom, 20)

                Spacer()

                // Flip clock
                FlipClockView(
                    minutes: vm.displayMinutes,
                    seconds: vm.displaySeconds,
                    progress: vm.progress,
                    accent: vm.accentColor(for: vm.mode),
                    mode: vm.mode
                )
                .animation(.easeInOut(duration: 0.5), value: vm.mode)

                Spacer()

                // Controls
                HStack(spacing: 26) {
                    ControlButton(icon: "arrow.counterclockwise", size: 52, isFilled: false) {
                        vm.resetTimer()
                    }
                    ControlButton(
                        icon: vm.isRunning ? "pause.fill" : "play.fill",
                        size: 76, isFilled: true, accent: vm.accentColor(for: vm.mode)
                    ) { vm.toggleTimer() }

                    ControlButton(icon: "forward.end.fill", size: 52, isFilled: false) {
                        let modes = TimerMode.allCases
                        let idx = modes.firstIndex(where: { $0 == vm.mode }) ?? 0
                        vm.switchMode(modes[(idx + 1) % modes.count])
                    }
                }

                Spacer().frame(height: 28)

                // Ambient sounds
                HStack(spacing: 10) {
                    ForEach(AmbientSound.allCases) { sound in
                        let isActive = vm.activeAmbient == sound
                        Button {
                            withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) {
                                vm.toggleAmbient(sound)
                            }
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: sound.icon)
                                    .font(.system(size: 11, weight: .semibold))
                                Text(sound.rawValue)
                                    .font(.system(size: 11, weight: .semibold))
                            }
                            .foregroundColor(isActive ? Color(white: 0.05) : Color(white: 0.45))
                            .padding(.horizontal, 12).padding(.vertical, 7)
                            .background(
                                Capsule().fill(isActive ? vm.accentColor(for: vm.mode) : Color(white: 0.1))
                            )
                            .overlay(
                                Capsule().stroke(Color(white: isActive ? 0 : 0.18), lineWidth: 1)
                            )
                        }
                        .buttonStyle(.plain)
                        .scaleEffect(isActive ? 1.05 : 1.0)
                    }
                }

                Spacer().frame(height: 20)

                // Session counter
                VStack(spacing: 10) {
                    Text("Sessions complétées")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(Color(white: 0.28))
                    SessionDots(count: vm.completedPomodoros, accent: vm.accentColor(for: vm.mode))
                    Text("\(vm.completedPomodoros) pomodoro\(vm.completedPomodoros != 1 ? "s" : "")")
                        .font(.system(size: 13, weight: .semibold, design: .rounded))
                        .foregroundColor(Color(white: 0.5))
                }.padding(.bottom, 36)
            }

            if vm.showCompletionEffect {
                CompletionOverlay(mode: vm.completedMode, accent: vm.accentColor(for: vm.completedMode), completedPomodoros: vm.completedPomodoros).transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.35), value: vm.showCompletionEffect)
        .preferredColorScheme(.dark)
        .sheet(isPresented: $showSettings) {
            SettingsSheet(vm: vm, isPresented: $showSettings)
                .presentationDetents([.large])
                .presentationDragIndicator(.hidden)
                .presentationBackground(Color(white: 0.05))
        }
    }
}

// MARK: - Entry Point

@main
struct PomodoroApp: App {
    var body: some Scene {
        WindowGroup { ContentView() }
    }
}
