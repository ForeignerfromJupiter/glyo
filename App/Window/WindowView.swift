import DeviceKit
import SwiftUI
import WindowLogic

/// The main window: the mouse behind everything, and on it either the names round the whole mouse or the page of one part.
struct WindowView: View {
    let model: WindowModel
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast

    private var calm: Bool {
        #if DEBUG
        reduceMotion || UserDefaults.standard.bool(forKey: "GlyoCalm")
        #else
        reduceMotion
        #endif
    }

    private var isStrong: Bool {
        #if DEBUG
        contrast == .increased || UserDefaults.standard.bool(forKey: "GlyoStrong")
        #else
        contrast == .increased
        #endif
    }

    var body: some View {
        let theme = WindowTheme(dark: colorScheme == .dark, strong: isStrong)
        ZStack(alignment: .topLeading) {
            theme.page
            let showsPage = model.geometry != nil && (model.page.standsAlone || model.part != nil)
            StageScroll(scrolls: model.isSmall, height: showsPage ? model.stageHeight : max(WindowSize.stage.height, model.stageHeight)) { stage(theme, showsPage: showsPage) }
            if let geometry = model.geometry {
                // Another button for the ring moves the mouse, not its page.
                let page = showsPage ? "\(model.page.standsAlone ? "" : model.part?.kind.rawValue ?? "") \(model.page)" : ""
                PageScroll(page: page) {
                    if showsPage {
                        PageHolder(part: model.part, isDeeper: model.isDeeper)
                            .id(page)
                            .transition(PageMove(from: calm ? 0 : model.slide, delay: calm ? 0 : model.slideDelay))
                    }
                }
                .allowsHitTesting(showsPage)
                .accessibilityHidden(!showsPage)
                if showsPage {
                    PointedName(geometry: geometry)
                    NextControl(geometry: geometry)
                        .offset(x: 20, y: model.stageHeight - 54)
                        .transition(.opacity.animation(.easeOut(duration: 0.12)))
                }
            }
            TopBar()
            BottomStrip().offset(y: model.stageHeight)
        }
        .frame(width: model.width, height: model.room.height, alignment: .topLeading)
        .overlayPreferenceValue(WordFrameKey.self, alignment: .topLeading) { WordListOverlay(anchor: $0) }
        .overlayPreferenceValue(PopupFrameKey.self, alignment: .topLeading) { PopupOverlay(anchor: $0) }
        .modifier(Sideways(isOn: model.room.width < model.width))
        .coordinateSpace(.named("window"))
        .alert("That didn’t work", isPresented: Binding(get: { model.problem != nil }, set: { if !$0 { model.problem = nil } })) {
            Button("OK") {}
        } message: { Text(model.problem ?? "") }
        .environment(\.windowTheme, theme)
        .environment(\.windowIsCalm, calm)
        .environment(model)
        // The window draws its own line round what has the keyboard.
        .focusEffectDisabled()
        .ignoresSafeArea()
        .onChange(of: model.live.lastPressed?.at) {
            // Only with the pointer over this window. Anywhere else the press is for the app you're in.
            if let button = model.live.lastPressed?.button, model.takesPresses() { model.pressed(button) }
        }
        .onChange(of: model.mice.map(\.id)) { model.devicesChanged() }
        // The same mice, but the one you see fell asleep and another one stands there.
        .onChange(of: model.device?.id) { model.devicesChanged() }
    }

    /// The mouse, and round it the names or what Glyo has to say.
    private func stage(_ theme: WindowTheme, showsPage: Bool) -> some View {
        ZStack(alignment: .topLeading) {
            if let geometry = model.geometry {
                MouseStage(geometry: geometry, theme: theme, scene: scene(geometry, theme), select: model.go) { model.restingPart = $0 }
                    .frame(width: WindowSize.stage.width, height: WindowSize.stage.height)
                    .accessibilityHidden(true)
                let showsNames = model.isHome && model.homeState == nil
                HomeNames(geometry: geometry)
                    .opacity(showsNames ? 1 : 0)
                    .animation(calm ? .easeOut(duration: 0.18) : showsNames ? .easeOut(duration: 0.18).delay(0.1) : .easeOut(duration: 0.09), value: showsNames)
                    .allowsHitTesting(showsNames)
                    .accessibilityHidden(!showsNames)
            } else {
                MouseOutline()
                if model.homeState == nil { NoMouseView() }
            }
            if let state = model.homeState { HomeState(out: state).transition(.opacity.animation(.easeOut(duration: 0.18))) }
            if model.isHome, let unread = model.store.unread { UnreadNote(unread: unread).transition(.opacity.animation(.easeOut(duration: 0.18))) }
        }
    }

    private var arrows: MouseStage.Arrows? {
        guard case .moves = model.page else { return nil }
        return model.restingMove.map { .only($0) } ?? .all
    }

    private func scene(_ geometry: MouseGeometry, _ theme: WindowTheme) -> MouseStage.Scene {
        MouseStage.Scene(
            pictures: "\(model.device?.id ?? "") \(geometry.id)|\(theme.dark)", open: model.open, isAside: (model.page.standsAlone && model.open == nil) || model.homeState != nil,
            filled: Set(geometry.parts.filter { model.summary($0).isFilled }.map(\.kind)),
            next: model.restingOn, pressed: model.pressedParts,
            numbered: Set((geometry.part(.sideButtons)?.buttons ?? []).filter { button in
                button.number.map(model.isReallyLit) ?? false
            }.compactMap { Int($0.spot.dropFirst(4)) }),
            picked: geometry.part(.sideButtons)?.buttons.first { $0.number != nil && $0.number == model.pickedButton }?.spot,
            pulses: model.pulses, arrows: arrows, calm: calm)
    }
}

/// The name of the part you point at, beside its dot. Beside the whole mouse every name is there already.
private struct PointedName: View {
    @Environment(\.windowTheme) private var theme
    @Environment(WindowModel.self) private var model
    let geometry: MouseGeometry

    var body: some View {
        if let open = model.open, let kind = model.restingPart, kind != open, let part = geometry.part(kind), let dot = geometry.dots[kind] {
            let spot = geometry.camera(for: open).point(dot), isRight = spot.x < 250
            Text(PartSummary.title(of: part)).font(.window13Bold).foregroundStyle(theme.text).lineLimit(1)
                .padding(.horizontal, 10)
                .frame(height: 26)
                .background(windowShape(8).fill(theme.panel))
                .overlay(windowShape(8).strokeBorder(theme.edge, lineWidth: 0.75))
                .fixedSize()
                .frame(width: 0, height: 26, alignment: isRight ? .leading : .trailing)
                .offset(x: spot.x + (isRight ? 20 : -20), y: spot.y - 13)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }
}

private struct WindowIsCalmKey: EnvironmentKey { static let defaultValue = false }
extension EnvironmentValues {
    /// Reduce Motion: things fade, nothing travels.
    var windowIsCalm: Bool {
        get { self[WindowIsCalmKey.self] }
        set { self[WindowIsCalmKey.self] = newValue }
    }
}

/// The old page is gone at once; the new one comes from the side the part came from, and works right away.
struct PageMove: Transition {
    let from: Double
    let delay: Double

    func body(content: Content, phase: TransitionPhase) -> some View {
        content
            .animation(phase == .didDisappear ? .easeOut(duration: 0.08) : .easeOut(duration: 0.16).delay(0.05 + delay)) {
                $0.opacity(phase.isIdentity ? 1 : 0)
            }
            .animation(.timingCurve(0.22, 0.8, 0.3, 1, duration: 0.28).delay(delay)) {
                $0.offset(x: phase == .willAppear ? from : 0)
            }
            .allowsHitTesting(phase != .didDisappear)
    }
}

/// On a screen the window doesn't fit, the whole mouse scrolls under the top bar. A page does its own scrolling, and the
/// mouse beside it stays.
private struct StageScroll<Content: View>: View {
    @Environment(\.windowTheme) private var theme
    @Environment(WindowModel.self) private var model
    let scrolls: Bool
    let height: Double
    @ViewBuilder let content: Content

    var body: some View {
        if scrolls {
            ScrollView(.vertical) {
                content.frame(width: model.width, height: height, alignment: .topLeading).frame(maxWidth: .infinity, alignment: .topLeading)
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollIndicatorsFlash(onAppear: true)
            .frame(width: model.width, height: model.stageHeight)
            // Under the top bar the whole mouse fades out. Beside a page nothing moves, so there it's as always.
            .overlay(alignment: .top) {
                if model.isHome { LinearGradient(colors: [theme.page, theme.page.opacity(0)], startPoint: .init(x: 0.5, y: 0.8), endPoint: .bottom).frame(height: 60) }
            }
        } else {
            content
        }
    }
}

/// Narrower still, with the Dock at the side: then all of it scrolls sideways.
private struct Sideways: ViewModifier {
    let isOn: Bool
    func body(content: Content) -> some View {
        if isOn { ScrollView(.horizontal) { content }.scrollIndicatorsFlash(onAppear: true) } else { content }
    }
}

/// Where the pages stand, one after the other. Everything fits, until a button has very many jobs.
///
/// One for all of them, and there on the whole mouse too: from macOS 26 on, every scroll view that leaves a window leaves
/// 30 KB of AppKit's in memory (the soft edge under the title bar, also where there is none).
struct PageScroll<Content: View>: View {
    @Environment(WindowModel.self) private var model
    /// Another page starts at its top.
    let page: String
    @ViewBuilder let content: Content

    private static var top: Double { 62 }

    var body: some View {
        ScrollViewReader { reader in
            ScrollView(.vertical) {
                ZStack(alignment: .topLeading) {
                    Color.clear.frame(height: 0).id("top")
                    content
                }
                .frame(maxWidth: .infinity, alignment: .topLeading)
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollIndicatorsFlash(trigger: model.isSmall ? page : "")
            .frame(width: WindowSize.columnWidth + PageHolder.edge + 16, height: model.stageHeight - Self.top + PageHolder.edge)
            .offset(x: WindowSize.column - PageHolder.edge, y: Self.top - PageHolder.edge)
            .onChange(of: page) {
                var now = Transaction()
                now.disablesAnimations = true
                withTransaction(now) { reader.scrollTo("top", anchor: .top) }
            }
        }
    }
}

/// Which page belongs to a part.
struct PageHolder: View {
    @Environment(WindowModel.self) private var model
    /// Nil on the page of a ring that no button opens.
    let part: MousePart?
    /// A page behind another one has its way back above the title.
    let isDeeper: Bool

    var body: some View {
        page.frame(width: WindowSize.columnWidth, alignment: .leading).frame(maxWidth: .infinity, alignment: .leading).padding(Self.edge)
            .padding(.top, isDeeper ? 0 : 16)
    }

    /// Room for the keyboard's line around what stands at the edge.
    static let edge = 6.0

    private var page: some View {
        Group {
            switch model.page {
            case .wheelMore: WheelMorePage()
            case .looks: LooksPage()
            case let .button(n): if let part { ButtonPage(part: part, number: n) }
            case let .pick(place, nil): JobPicker(place: place)
            case let .pick(place, group?): JobGroupPage(place: place, group: group)
            case let .moves(n): MovesPage(number: n)
            case let .scroll(n): ScrollJobPage(number: n)
            case let .partner(n): PartnerPage(number: n)
            case .turnThumb: TurnThumbPage()
            case .ring: RingPage()
            case let .ringGroup(i): RingGroupPage(slot: i)
            case let .ringApps(place): RingAppsPage(place: place)
            case let .ringJobs(place, group): RingJobsPage(place: place, group: group)
            case let .ringFills(i): RingFillsPage(slot: i)
            case .tryPage: TryPage()
            case .search: SearchPage()
            case .check: CheckPage()
            case .numbers: NumbersPage()
            case .record: RecordPage()
            case .setup: SetupPage()
            case .shapes: ShapesPage()
            case .part: if let part { first(part) }
            }
        }
    }

    @ViewBuilder
    private func first(_ part: MousePart) -> some View {
        switch part.kind {
        case .wheel: WheelPage()
        case .thumbWheel: ThumbWheelPage(part: part)
        case .pointer: PointerPage()
        case .forward, .back, .thumbButton, .rightForward, .rightBack, .behindWheel:
            if let n = part.buttons.first?.number { ButtonPage(part: part, number: n) } else { PartPage(part: part) }
        default: PartPage(part: part)
        }
    }
}

/// Title, one line about it, then the things to change.
struct PageColumn<Content: View>: View {
    @Environment(\.windowTheme) private var theme
    var back: (title: String, action: () -> Void)?
    let title: String
    var detail: String?
    var gap = 14.0
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: gap) {
            VStack(alignment: .leading, spacing: 3) {
                if let back {
                    Button(action: back.action) {
                        HStack(spacing: 4) {
                            Image(systemName: "chevron.left").font(.system(size: 10, weight: .bold))
                            Text(back.title).font(.window13Bold)
                        }
                        .foregroundStyle(theme.text)
                    }
                    .buttonStyle(.bare)
                    .accessibilityLabel("Back to \(back.title)")
                }
                Text(title).font(.system(size: 26, weight: .bold)).foregroundStyle(theme.text).accessibilityAddTraits(.isHeader)
                if let detail {
                    Text(detail).font(.system(size: 14)).foregroundStyle(theme.softText).fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.bottom, 2)
            content
        }
    }
}

/// Where a mouse would be.
private struct MouseOutline: View {
    @Environment(\.windowTheme) private var theme
    var body: some View {
        // Made here, not while drawing: SwiftUI may draw on another thread.
        let line = MouseArt.make(.productivity).silhouette
        Canvas { context, _ in
            context.translateBy(x: 52, y: 56)
            context.scaleBy(x: 1.4, y: 1.4)
            context.stroke(line, with: .color(theme.softText.opacity(0.7)),
                           style: StrokeStyle(lineWidth: 1.4, lineCap: .round, dash: [5, 6]))
        }
        .frame(width: WindowSize.column, height: WindowSize.stage.height)
        .accessibilityHidden(true)
    }
}

/// Nothing to change without a mouse, so it says what to do.
struct NoMouseView: View {
    var body: some View {
        StatePanel(icon: "computermouse", title: "Connect a mouse", text: "Plug in its cable or receiver, or pair it with Bluetooth. It appears here by itself. Your buttons and scrolling are still saved.") {
            PushButton(title: "Open Bluetooth Settings…", isMain: true, height: 36) {
                if let url = URL(string: "x-apple.systempreferences:com.apple.BluetoothSettings") { NSWorkspace.shared.open(url) }
            }
        }
    }
}
