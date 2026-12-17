import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct ImportFilePicker: UIViewControllerRepresentable {
    @Binding var isPresented: Bool
    let contentTypes: [UTType]
    let onCompletion: (Outcome) -> Void

    enum Outcome {
        case selected([URL])
        case cancelled
        case unavailable
    }

    func makeUIViewController(context: Context) -> Presenter {
        Presenter()
    }

    func updateUIViewController(_ presenter: Presenter, context: Context) {
        guard isPresented else { return }
        presenter.requestPicker(contentTypes: contentTypes) { result in
            isPresented = false
            onCompletion(result)
        }
    }

    @MainActor
    final class Presenter: UIViewController, UIDocumentPickerDelegate, UIAdaptivePresentationControllerDelegate {
        private var completion: ((Outcome) -> Void)?
        private var activePicker: UIDocumentPickerViewController?

        func requestPicker(contentTypes: [UTType], completion: @escaping (Outcome) -> Void) {
            guard self.completion == nil, activePicker == nil else { return }
            self.completion = completion
            Task { @MainActor in
                guard viewIfLoaded?.window != nil,
                      presentedViewController == nil,
                      !isBeingDismissed else {
                    ImportLog.shared.record("Native file picker presentation unavailable")
                    finish(.unavailable, afterDismissing: nil)
                    return
                }

                let picker = UIDocumentPickerViewController(forOpeningContentTypes: contentTypes, asCopy: true)
                picker.delegate = self
                picker.allowsMultipleSelection = false
                picker.presentationController?.delegate = self
                activePicker = picker
                let types = contentTypes.map(\.identifier).joined(separator: ",")
                ImportLog.shared.record("Native file picker created; asCopy=true singleSelection=true types=\(types)")
                present(picker, animated: true) {
                    picker.presentationController?.delegate = self
                    ImportLog.shared.record("Native file picker appeared; delegateAttached=\(picker.delegate === self)")
                }
            }
        }

        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            guard controller === activePicker else { return }
            ImportLog.shared.record("File picker selection callback entered; count=\(urls.count)")
            finish(.selected(urls), afterDismissing: controller)
        }

        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
            guard controller === activePicker else { return }
            ImportLog.shared.record("File picker cancellation callback entered")
            finish(.cancelled, afterDismissing: controller)
        }

        func presentationControllerDidDismiss(_ presentationController: UIPresentationController) {
            guard presentationController.presentedViewController === activePicker else { return }
            ImportLog.shared.record("File picker dismissed interactively")
            finish(.cancelled, afterDismissing: nil)
        }

        private func finish(_ result: Outcome, afterDismissing picker: UIDocumentPickerViewController?) {
            guard let completion else { return }
            self.completion = nil
            let deliver = {
                self.activePicker = nil
                ImportLog.shared.record("Native file picker closed; delivering result to Library")
                completion(result)
            }
            if let picker, picker.presentingViewController != nil {
                if let transition = picker.transitionCoordinator,
                   transition.animate(alongsideTransition: nil, completion: { _ in deliver() }) {
                    return
                }
                picker.dismiss(animated: true, completion: deliver)
            } else {
                deliver()
            }
        }
    }
}
