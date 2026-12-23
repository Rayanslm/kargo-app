import SwiftUI
import AVFoundation

struct BarcodeScannerView: View {
    @Environment(\.dismiss) private var dismiss
    let onCodeScanned: (String) -> Void

    @State private var erreur: String?
    @State private var torcheActive = false

    var body: some View {
        NavigationStack {
            ZStack {
                if let erreur {
                    ContentUnavailableView(
                        "Scanner indisponible",
                        systemImage: "camera.metering.unknown",
                        description: Text(erreur)
                    )
                } else {
                    ScannerRepresentable(torcheActive: torcheActive) { code in
                        onCodeScanned(code)
                        dismiss()
                    } onError: { msg in
                        erreur = msg
                    }
                    .ignoresSafeArea()

                    VStack {
                        Spacer()
                        RoundedRectangle(cornerRadius: KargoRayon.secondaire, style: .continuous)
                            .stroke(.white.opacity(0.9), lineWidth: 2.5)
                            .frame(width: 280, height: 150)
                        Spacer()
                        HStack(spacing: 12) {
                            Text("Place le code-barres ou QR code dans le cadre")
                                .font(.caption.weight(.medium))
                                .foregroundStyle(.white)
                                .lineLimit(2)
                                .multilineTextAlignment(.leading)

                            Button {
                                torcheActive.toggle()
                            } label: {
                                Image(systemName: torcheActive ? "flashlight.on.fill" : "flashlight.off.fill")
                                    .font(.body.weight(.semibold))
                                    .foregroundStyle(torcheActive ? .yellow : .white)
                                    .frame(width: 38, height: 38)
                            }
                            .accessibilityLabel(torcheActive ? "Éteindre la lampe" : "Allumer la lampe")
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .glassEffect(.regular, in: .capsule)
                        .padding(.horizontal, 20)
                        .padding(.bottom, 32)
                    }
                }
            }
            .navigationTitle("Scanner un code")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Fermer") { dismiss() }
                }
            }
        }
    }
}

private struct ScannerRepresentable: UIViewControllerRepresentable {
    let torcheActive: Bool
    let onScan: (String) -> Void
    let onError: (String) -> Void

    func makeUIViewController(context: Context) -> ScannerVC {
        let vc = ScannerVC()
        vc.onScan = onScan
        vc.onError = onError
        return vc
    }

    func updateUIViewController(_ uiViewController: ScannerVC, context: Context) {
        uiViewController.definirTorche(torcheActive)
    }
}

private final class ScannerVC: UIViewController, AVCaptureMetadataOutputObjectsDelegate {
    var onScan: ((String) -> Void)?
    var onError: ((String) -> Void)?

    private let session = AVCaptureSession()
    private let sessionQueue = DispatchQueue(label: "com.rayanslm.kargo.scanner")
    private var previewLayer: AVCaptureVideoPreviewLayer?
    private var alreadyScanned = false
    private var captureDevice: AVCaptureDevice?

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black

        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            configure()
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
                DispatchQueue.main.async {
                    if granted { self?.configure() }
                    else { self?.signalerErreur("Autorise la caméra dans Réglages iOS › Kargo.") }
                }
            }
        default:
            signalerErreur("Autorise la caméra dans Réglages iOS › Kargo.")
        }
    }

    private func signalerErreur(_ msg: String) {
        DispatchQueue.main.async { [weak self] in
            self?.onError?(msg)
        }
    }

    private func configure() {
        let preview = AVCaptureVideoPreviewLayer(session: session)
        preview.frame = view.layer.bounds
        preview.videoGravity = .resizeAspectFill
        view.layer.addSublayer(preview)
        previewLayer = preview

        sessionQueue.async { [weak self] in
            guard let self else { return }
            self.session.beginConfiguration()
            var configured = false
            defer {
                self.session.commitConfiguration()
                if configured && !self.session.isRunning {
                    self.session.startRunning()
                }
            }
            guard let device = AVCaptureDevice.default(for: .video),
                  let input = try? AVCaptureDeviceInput(device: device),
                  self.session.canAddInput(input) else {
                self.signalerErreur("Aucune caméra disponible sur cet appareil.")
                return
            }
            self.captureDevice = device
            self.session.addInput(input)

            let output = AVCaptureMetadataOutput()
            guard self.session.canAddOutput(output) else {
                self.signalerErreur("Impossible de lire les codes-barres.")
                return
            }
            self.session.addOutput(output)
            output.setMetadataObjectsDelegate(self, queue: .main)
            let souhaites: [AVMetadataObject.ObjectType] = [.qr, .code128, .code39, .ean13, .ean8, .pdf417, .dataMatrix]
            let disponibles = Set(output.availableMetadataObjectTypes)
            let compatibles = souhaites.filter { disponibles.contains($0) }
            if !compatibles.isEmpty {
                output.metadataObjectTypes = compatibles
            }
            configured = true
        }
    }

    func definirTorche(_ active: Bool) {
        guard let device = captureDevice, device.hasTorch else { return }
        sessionQueue.async {
            do {
                try device.lockForConfiguration()
                device.torchMode = active ? .on : .off
                device.unlockForConfiguration()
            } catch {
                // ignore si la torche n'est pas disponible
            }
        }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        previewLayer?.frame = view.layer.bounds
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        definirTorche(false)
        sessionQueue.async { [weak self] in
            guard let self, self.session.isRunning else { return }
            self.session.stopRunning()
        }
    }

    func metadataOutput(_ output: AVCaptureMetadataOutput, didOutput metadataObjects: [AVMetadataObject], from connection: AVCaptureConnection) {
        guard !alreadyScanned,
              let obj = metadataObjects.first as? AVMetadataMachineReadableCodeObject,
              let value = obj.stringValue, !value.isEmpty else { return }
        alreadyScanned = true
        let gen = UINotificationFeedbackGenerator()
        gen.notificationOccurred(.success)
        sessionQueue.async { [weak self] in
            guard let self, self.session.isRunning else { return }
            self.session.stopRunning()
        }
        onScan?(value)
    }
}
