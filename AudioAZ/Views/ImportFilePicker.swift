import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct ImportFilePicker: UIViewControllerRepresentable {
    let contentTypes: [UTType]
    let onCompletion: ([URL]?) -> Void

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: contentTypes, asCopy: false)
        picker.delegate = context.coordinator
        picker.allowsMultipleSelection = true
        ImportLog.shared.record("Native file picker created; openInPlace=true")
        return picker
    }

    func updateUIViewController(_ picker: UIDocumentPickerViewController, context: Context) {}

    func makeCoordinator() -> Coordinator {
        Coordinator(onCompletion: onCompletion)
    }

    @MainActor
    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        private let onCompletion: ([URL]?) -> Void

        init(onCompletion: @escaping ([URL]?) -> Void) {
            self.onCompletion = onCompletion
        }

        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            ImportLog.shared.record("File picker selection callback entered; count=\(urls.count)")
            onCompletion(urls)
        }

        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
            ImportLog.shared.record("File picker cancellation callback entered")
            onCompletion(nil)
        }
    }
}
