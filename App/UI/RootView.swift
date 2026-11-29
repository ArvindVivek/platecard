import PhotosUI
import SwiftUI
import UIKit

struct RootView: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        if model.hasOnboarded {
            HomeView()
        } else {
            OnboardingView()
        }
    }
}

struct HomeView: View {
    @Environment(AppModel.self) private var model
    @State private var photoItem: PhotosPickerItem?
    @State private var showCamera = false
    @State private var showSent = false
    @State private var showProfile = false
    @State private var showPacks = false

    var body: some View {
        @Bindable var model = model
        NavigationStack {
            Group {
                switch model.scanState {
                case .idle: start
                case .reading: reading
                case .done: ResultsList()
                case .failed(let message): failure(message)
                }
            }
            .navigationTitle(model.scanState == .done ? "Menu" : "Platecard")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { showProfile = true } label: { Label("My allergies", systemImage: "person.crop.circle") }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showSent = true } label: { Label("What was sent", systemImage: "paperplane") }
                }
            }
            .safeAreaInset(edge: .top) { header }
            .safeAreaInset(edge: .bottom) { if model.scanState != .idle { scanBar } }
        }
        .sheet(isPresented: $showSent) { SentSheet() }
        .sheet(isPresented: $showProfile) { NavigationStack { OnboardingView(isEditing: true) { showProfile = false }.navigationTitle("My allergies") } }
        .sheet(isPresented: $showPacks) { PacksView() }
        .fullScreenCover(isPresented: $showCamera) {
            CameraPicker { image in
                showCamera = false
                if let cg = image?.cgImage { model.scan(image: cg) }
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
                    model.scanState = .failed("Could not open that photo. Try another one.")
                }
                photoItem = nil
            }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                RouteBadge(route: model.log.lastRoute ?? model.badgeRoute, online: model.online)
                Spacer()
                Button { showPacks = true } label: {
                    Label(model.pack?.country ?? "Pack", systemImage: "globe")
                        .font(.caption.weight(.semibold))
                }
                .buttonStyle(.bordered).controlSize(.small)
            }
            if !model.settings.warningBanner.isEmpty {
                Label(model.settings.warningBanner, systemImage: "exclamationmark.triangle.fill")
                    .font(.footnote).foregroundStyle(.primary)
                    .padding(8).frame(maxWidth: .infinity, alignment: .leading)
                    .background(Theme.ask.opacity(0.25), in: RoundedRectangle(cornerRadius: 10))
            }
        }
        .padding(.horizontal).padding(.vertical, 8)
        .background(.bar)
    }

    private var start: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Scan a menu").font(.largeTitle.bold())
                    Text("Platecard checks every dish against your allergies and gives you the questions to ask, in \(model.pack?.country == "Spain" ? "Spanish" : "Japanese").")
                        .font(.body).foregroundStyle(.secondary)
                }
                VStack(spacing: 12) {
                    if UIImagePickerController.isSourceTypeAvailable(.camera) {
                        bigButton("Take a photo", "camera.fill", prominent: true) { showCamera = true }
                    }
                    PhotosPicker(selection: $photoItem, matching: .images) {
                        BigLabel(title: "Choose a photo", symbol: "photo.on.rectangle",
                                 prominent: !UIImagePickerController.isSourceTypeAvailable(.camera))
                    }
                    .buttonStyle(.plain)
                    bigButton("Try the sample menu", "menucard", prominent: false) { model.scanSample() }
                }
                allergySummary
                Text("Platecard never says a dish is safe. The best it says is \u{201C}\(model.settings.verdictCopyNone)\u{201D}.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            .padding(20)
        }
    }

    private var allergySummary: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Checking for").font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
            Text(model.profile.allergens.sorted().map(\.englishName).joined(separator: ", ")
                 + (model.profile.severe ? " (severe)" : ""))
                .font(.body.weight(.medium))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 14))
    }

    private var reading: some View {
        VStack(spacing: 14) {
            ProgressView().controlSize(.large)
            Text("Reading the menu on this phone…").font(.headline)
            Text("The photo never leaves your phone.").font(.footnote).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func failure(_ message: String) -> some View {
        ContentUnavailableView {
            Label("Could not read the menu", systemImage: "doc.text.magnifyingglass")
        } description: {
            Text(message)
        } actions: {
            Button("Try the sample menu") { model.scanSample() }.buttonStyle(.borderedProminent)
            Button("Start over") { model.scanState = .idle }
        }
    }

    private var scanBar: some View {
        HStack(spacing: 12) {
            PhotosPicker(selection: $photoItem, matching: .images) {
                Label("New photo", systemImage: "photo").frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            Button { model.scanState = .idle; model.rows = [] } label: {
                Label("Done", systemImage: "checkmark").frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
        }
        .padding(.horizontal).padding(.vertical, 8)
        .background(.bar)
    }

    private func bigButton(_ title: String, _ symbol: String, prominent: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) { BigLabel(title: title, symbol: symbol, prominent: prominent) }.buttonStyle(.plain)
    }
}

private struct BigLabel: View {
    let title: String
    let symbol: String
    let prominent: Bool
    var body: some View {
        Label(title, systemImage: symbol)
            .font(.headline)
            .frame(maxWidth: .infinity, minHeight: 56)
            .background(prominent ? Theme.brand : Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 16))
            .foregroundStyle(prominent ? Color.white : Color.primary)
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
