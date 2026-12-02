import SwiftUI
import VisionKit
import AVFoundation

/// 扫码页面（二维码和条形码都可以）
struct ScannerSheet: View {
    let prompt: String
    let onCode: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var cameraGranted: Bool?

    var body: some View {
        NavigationStack {
            Group {
                if cameraGranted == nil {
                    ProgressView()
                } else if cameraGranted == true && DataScannerViewController.isSupported {
                    CodeScannerView(onCode: onCode)
                        .ignoresSafeArea()
                } else {
                    ContentUnavailableView(
                        "没法用相机扫码",
                        systemImage: "camera.badge.ellipsis",
                        description: Text("请到“设置 → 隐私与安全性 → 相机”里允许这个 App 使用相机。")
                    )
                }
            }
            .navigationTitle(prompt)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
            }
        }
        .task {
            cameraGranted = await AVCaptureDevice.requestAccess(for: .video)
        }
    }
}

struct CodeScannerView: UIViewControllerRepresentable {
    let onCode: (String) -> Void

    func makeUIViewController(context: Context) -> DataScannerViewController {
        let scanner = DataScannerViewController(
            recognizedDataTypes: [.barcode()],
            qualityLevel: .balanced,
            recognizesMultipleItems: false,
            isHighFrameRateTrackingEnabled: false,
            isHighlightingEnabled: true
        )
        scanner.delegate = context.coordinator
        return scanner
    }

    func updateUIViewController(_ scanner: DataScannerViewController, context: Context) {
        if !scanner.isScanning {
            try? scanner.startScanning()
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(onCode: onCode) }

    final class Coordinator: NSObject, DataScannerViewControllerDelegate {
        let onCode: (String) -> Void
        private var finished = false

        init(onCode: @escaping (String) -> Void) {
            self.onCode = onCode
        }

        func dataScanner(_ dataScanner: DataScannerViewController,
                         didAdd addedItems: [RecognizedItem],
                         allItems: [RecognizedItem]) {
            guard !finished else { return }
            for item in addedItems {
                if case .barcode(let barcode) = item,
                   let payload = barcode.payloadStringValue, !payload.isEmpty {
                    finished = true
                    dataScanner.stopScanning()
                    onCode(payload)
                    return
                }
            }
        }
    }
}
