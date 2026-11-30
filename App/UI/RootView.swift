import PhotosUI
import SwiftUI
import UIKit

struct RootView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Group {
            if model.hasOnboarded {
                HomeView()
            } else {
                OnboardingView()
            }
        }
        .tint(Theme.indigo)
    }
}

/// Scan, reading, results, and the no-text state share one navigation stack, so the loading
/// state is drawn in the layout the results will use and nothing swaps after it paints.
struct HomeView: View {
    @Environment(AppModel.self) private var model
    @State private var photoItem: PhotosPickerItem?
    @State private var showCamera = false
    @State private var sheet: HomeSheet?
    @State private var profileAtOpen: AllergyProfile?

    private enum HomeSheet: String, Identifiable {
        case sent, profile, packs
        var id: String { rawValue }
    }

    private var title: String {
        guard model.scanState == .done else { return "Scan a menu" }
        return model.rows.count == 1 ? "1 dish" : "\(model.rows.count) dishes"
    }

    var body: some View {
        NavigationStack {
            Group {
                switch model.scanState {
                case .idle:
                    ScanScreen(photoItem: $photoItem, header: header, takePhoto: { showCamera = true },
                               editAllergies: { sheet = .profile })
                case .reading:
                    ReadingScreen(header: header)
                case .done:
                    ResultsList(showPacks: { sheet = .packs }, showSent: { sheet = .sent })
                case .failed(let message):
                    FailureScreen(message: message, header: header)
                }
            }
            .background(Backdrop())
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.large)
            // The bar is the system's: glass buttons, and rows soften as they scroll under it.
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { sheet = .profile } label: { Label("My allergies", systemImage: "allergens") }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { sheet = .sent } label: { Label("What was sent", systemImage: "paperplane") }
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if model.scanState == .done { scanAgainBar }
            }
        }
        .onChange(of: sheet) { old, new in
            // Allergies edited over the results: check the same menu again for the new profile.
            if new == .profile { profileAtOpen = model.profile }
            if old == .profile, new == nil, profileAtOpen != model.profile { model.recheck() }
        }
        .sheet(item: $sheet) { which in
            switch which {
            case .sent: SentSheet()
            case .packs: PacksView()
            case .profile:
                NavigationStack {
                    OnboardingView(isEditing: true) { sheet = nil }
                        .navigationTitle("My allergies")
                        .navigationBarTitleDisplayMode(.inline)
                }
            }
        }
        .fullScreenCover(isPresented: $showCamera) {
            CameraPicker { image in
                showCamera = false
                if let cg = image?.normalizedCGImage { model.scan(image: cg) }
            }
            .ignoresSafeArea()
        }
        .onChange(of: photoItem) { _, item in
            guard let item else { return }
            Task {
                if let data = try? await item.loadTransferable(type: Data.self),
                   let ui = UIImage(data: data), let cg = ui.normalizedCGImage {
                    model.scan(image: cg)
                } else {
                    model.scanState = .failed("That photo could not be opened. Try another one.")
                }
                photoItem = nil
            }
        }
        .task {
            // Screenshot states (DEBUG `-PlatecardDemo`).
            switch model.demo {
            case "picker": sheet = .profile
            case "packs": sheet = .packs
            case "sent": sheet = .sent
            case "tour":
                // The screen recording: rest on the scan screen, then scan the sample menu.
                try? await Task.sleep(for: .seconds(2.5))
                model.scanSample()
            default: break
            }
        }
    }

    private var header: StatusHeader {
        StatusHeader(showPacks: { sheet = .packs }, showSent: { sheet = .sent })
    }

    /// One primary action, in the glass dock the rows scroll under.
    private var scanAgainBar: some View {
        Button("Scan another menu") {
            model.scanState = .idle
            model.rows = []
        }
        .buttonStyle(PrimaryButtonStyle())
        .bottomBar()
    }
}

/// Top row on every home state: which dish list is in use and where dish names are matched,
/// then the calm offline note and any notice sent through Remote Config.
struct StatusHeader: View {
    @Environment(AppModel.self) private var model
    let showPacks: () -> Void
    let showSent: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { listChip; Spacer(minLength: 0); badge }
                VStack(alignment: .leading, spacing: 8) { listChip; badge }
            }
            if !model.online {
                // Not red: offline is a supported state.
                NoteRow(symbol: "wifi.slash", text: "Offline. Still working: your dish lists are on this phone.")
            }
            if !model.settings.warningBanner.isEmpty {
                NoteRow(symbol: "exclamationmark.triangle", text: model.settings.warningBanner,
                        fill: Theme.askTint, textColor: Theme.askInk)
            }
        }
    }

    private var listChip: some View {
        Button(action: showPacks) {
            HStack(spacing: 6) {
                Image(systemName: "globe")
                Text("\(model.pack?.country ?? "Dish") list")
                Image(systemName: "chevron.down").font(.caption2.weight(.bold)).foregroundStyle(Theme.ink2)
            }
            .font(.footnote.weight(.semibold))
            .foregroundStyle(Theme.ink)
            .padding(.horizontal, 12).padding(.vertical, 8)
            .background(Theme.rice, in: Theme.tile())
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .accessibilityLabel("Dish list: \(model.pack?.country ?? "none")")
        .accessibilityHint("Shows the dish lists on this phone")
    }

    private var badge: some View {
        RouteBadge(route: model.log.lastRoute ?? model.badgeRoute, working: !model.refining.isEmpty, action: showSent)
    }
}

// MARK: Scan

/// Home. With a camera the first button opens it; on the simulator (no camera) the same frame
/// holds the photo and sample buttons, so there is never a black box.
private struct ScanScreen: View {
    @Environment(AppModel.self) private var model
    @Binding var photoItem: PhotosPickerItem?
    let header: StatusHeader
    let takePhoto: () -> Void
    let editAllergies: () -> Void

    private var hasCamera: Bool { UIImagePickerController.isSourceTypeAvailable(.camera) }

    var body: some View {
        GeometryReader { geo in
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    header
                    VStack(spacing: 12) {
                        Image(systemName: "camera.viewfinder").font(.largeTitle).foregroundStyle(Theme.ink2)
                            .padding(.bottom, 4)
                            .accessibilityHidden(true)
                        if hasCamera {
                            Button(action: takePhoto) { Label("Take a photo", systemImage: "camera.viewfinder") }
                                .buttonStyle(PrimaryButtonStyle())
                        }
                        PhotosPicker(selection: $photoItem, matching: .images) {
                            Label("Choose a photo", systemImage: "photo.on.rectangle")
                        }
                        .buttonStyle(hasCamera ? AnyButtonStyle(SecondaryButtonStyle()) : AnyButtonStyle(PrimaryButtonStyle()))
                        Button { model.scanSample() } label: { Label("Try a sample menu", systemImage: "menucard") }
                            .buttonStyle(SecondaryButtonStyle())
                    }
                    .padding(.horizontal, 28).padding(.vertical, 36)
                    .frame(maxWidth: .infinity, minHeight: max(300, geo.size.height * 0.5))
                    .background(Theme.rice, in: Theme.tile())
                    .overlay { CornerBrackets().stroke(Theme.edge, style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round)).padding(14) }

                    Label("The photo is read on this phone. It is never uploaded.", systemImage: "lock.fill")
                        .font(.footnote).foregroundStyle(Theme.ink2)
                        .fixedSize(horizontal: false, vertical: true)
                    Hairline()
                    checkingFor
                }
                .padding(.horizontal, Theme.margin).padding(.top, 4).padding(.bottom, 24)
            }
        }
    }

    /// The allergies this scan will check, with a way to change them.
    private var checkingFor: some View {
        Button(action: editAllergies) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Checking for").font(.footnote.weight(.semibold)).foregroundStyle(Theme.ink2)
                    Text(model.profile.allergens.sorted().map(\.tileName).joined(separator: ", ")
                         + (model.profile.severe ? ", and traces" : ""))
                        .font(.body).foregroundStyle(Theme.ink)
                }
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Text("Change").font(.body.weight(.semibold)).foregroundStyle(Theme.indigo)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .accessibilityHint("Opens My allergies")
    }
}

/// Four viewfinder corners.
private struct CornerBrackets: Shape {
    var arm: CGFloat = 22
    var corner: CGFloat = 8

    func path(in r: CGRect) -> Path {
        var p = Path()
        // Each corner: an arm in, a rounded turn, an arm out.
        p.move(to: CGPoint(x: r.minX, y: r.minY + arm))
        p.addArc(tangent1End: CGPoint(x: r.minX, y: r.minY), tangent2End: CGPoint(x: r.minX + arm, y: r.minY), radius: corner)
        p.addLine(to: CGPoint(x: r.minX + arm, y: r.minY))
        p.move(to: CGPoint(x: r.maxX - arm, y: r.minY))
        p.addArc(tangent1End: CGPoint(x: r.maxX, y: r.minY), tangent2End: CGPoint(x: r.maxX, y: r.minY + arm), radius: corner)
        p.addLine(to: CGPoint(x: r.maxX, y: r.minY + arm))
        p.move(to: CGPoint(x: r.maxX, y: r.maxY - arm))
        p.addArc(tangent1End: CGPoint(x: r.maxX, y: r.maxY), tangent2End: CGPoint(x: r.maxX - arm, y: r.maxY), radius: corner)
        p.addLine(to: CGPoint(x: r.maxX - arm, y: r.maxY))
        p.move(to: CGPoint(x: r.minX + arm, y: r.maxY))
        p.addArc(tangent1End: CGPoint(x: r.minX, y: r.maxY), tangent2End: CGPoint(x: r.minX, y: r.maxY - arm), radius: corner)
        p.addLine(to: CGPoint(x: r.minX, y: r.maxY - arm))
        return p
    }
}

/// Lets one call site pick between two button styles.
private struct AnyButtonStyle: ButtonStyle {
    private let make: (Configuration) -> AnyView
    init<S: ButtonStyle>(_ style: S) { make = { AnyView(style.makeBody(configuration: $0)) } }
    func makeBody(configuration: Configuration) -> some View { make(configuration) }
}

// MARK: Reading

/// Six skeleton rows in the results layout, under the line that says what is happening. One
/// band of light sweeps across all six while the menu is read.
private struct ReadingScreen: View {
    let header: StatusHeader

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: 12) {
                    header
                    HStack(spacing: 10) {
                        ProgressView().tint(Theme.ink2)
                        Text("Reading the menu on this phone…").font(.footnote.weight(.semibold)).foregroundStyle(Theme.ink)
                    }
                    .frame(minHeight: 44)
                    .accessibilityElement(children: .combine)
                }
                .padding(.horizontal, Theme.margin).padding(.top, 4).padding(.bottom, 12)
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(0..<6, id: \.self) { index in
                        Hairline().padding(.leading, 72)
                        SkeletonRow(nameWidth: [0.46, 0.38, 0.42, 0.34, 0.30, 0.50][index])
                    }
                    Hairline()
                }
                .modifier(Shimmer())
            }
        }
        .scrollDisabled(true)
    }
}

private struct SkeletonRow: View {
    let nameWidth: CGFloat

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Circle().fill(Theme.rice).frame(width: 40, height: 40)
            VStack(alignment: .leading, spacing: 8) {
                bar(nameWidth, height: 20)
                bar(nameWidth * 0.8, height: 14)
                bar(0.9, height: 14)
            }
        }
        .padding(.horizontal, Theme.margin).padding(.vertical, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityHidden(true)
    }

    private func bar(_ fraction: CGFloat, height: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: 4, style: .continuous).fill(Theme.rice)
            .frame(height: height)
            .containerRelativeFrame(.horizontal, alignment: .leading) { width, _ in (width - 92) * fraction }
    }
}

// MARK: No text found

/// A calm, themed state: what happened, what to try, and one button.
private struct FailureScreen: View {
    @Environment(AppModel.self) private var model
    let message: String
    let header: StatusHeader

    /// The first sentence is the headline; the rest says what to try.
    private var parts: (title: String, detail: String) {
        guard let dot = message.range(of: ". ") else { return (message, "") }
        return (String(message[..<dot.lowerBound]) + ".", String(message[dot.upperBound...]))
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                header
                VStack(alignment: .leading, spacing: 8) {
                    Image(systemName: "text.magnifyingglass").font(.largeTitle).foregroundStyle(Theme.ink2)
                        .padding(.bottom, 4)
                        .accessibilityHidden(true)
                    Text(parts.title).font(.title2.bold()).foregroundStyle(Theme.ink)
                    if !parts.detail.isEmpty { Text(parts.detail).font(.body).foregroundStyle(Theme.ink2) }
                }
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 16)
                Button("Take another photo") { model.scanState = .idle }
                    .buttonStyle(PrimaryButtonStyle())
                Button { model.scanSample() } label: { Label("Try a sample menu", systemImage: "menucard") }
                    .buttonStyle(SecondaryButtonStyle())
            }
            .padding(.horizontal, Theme.margin).padding(.top, 4).padding(.bottom, 24)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

extension UIImage {
    /// Redraws the image upright so Vision sees the text the way the user does.
    var normalizedCGImage: CGImage? {
        if imageOrientation == .up { return cgImage }
        let renderer = UIGraphicsImageRenderer(size: size, format: { let f = UIGraphicsImageRendererFormat(); f.scale = 1; return f }())
        return renderer.image { _ in draw(in: CGRect(origin: .zero, size: size)) }.cgImage
    }
}

/// The system camera. It opens full screen from "Take a photo".
struct CameraPicker: UIViewControllerRepresentable {
    let onFinish: (UIImage?) -> Void
    func makeUIViewController(context: Context) -> UIImagePickerController {
        let c = UIImagePickerController()
        c.sourceType = .camera
        c.delegate = context.coordinator
        return c
    }
    func updateUIViewController(_ c: UIImagePickerController, context: Context) {}
    func makeCoordinator() -> Coordinator { Coordinator(onFinish: onFinish) }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let onFinish: (UIImage?) -> Void
        init(onFinish: @escaping (UIImage?) -> Void) { self.onFinish = onFinish }
        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            onFinish((info[.originalImage] as? UIImage))
        }
        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { onFinish(nil) }
    }
}
