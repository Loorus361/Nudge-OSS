import Foundation
@preconcurrency import CoreNFC

enum NFCScanError: LocalizedError, Sendable {
    case notSupported
    case cancelled
    case readFailed(String)

    var errorDescription: String? {
        switch self {
        case .notSupported:
            return "Dieses Gerät unterstützt kein NFC-Scannen."
        case .cancelled:
            return "NFC-Scan abgebrochen."
        case .readFailed(let message):
            return message
        }
    }
}

/// Reads any NFC tag (NTAG, MiFare, ISO15693, FeliCa, ISO7816) by its permanent hardware UID,
/// so even blank/empty stickers work immediately without formatting.
final class NFCScannerService: NSObject, @unchecked Sendable {
    private var session: NFCTagReaderSession?
    private var continuation: CheckedContinuation<String, Error>?

    static var isAvailable: Bool {
        NFCTagReaderSession.readingAvailable
    }

    @MainActor
    func scanTag(prompt: String = "Halte deinen NFC-Tag an die Oberkante deines iPhones.") async throws -> String {
        guard NFCTagReaderSession.readingAvailable else {
            throw NFCScanError.notSupported
        }

        return try await withCheckedThrowingContinuation { continuation in
            self.continuation = continuation
            // Note: Do NOT include .iso18092 (FeliCa) — it requires special FeliCa system codes
            // and otherwise fails with NFCError Code=2 "Missing required entitlement".
            let newSession = NFCTagReaderSession(
                pollingOption: [.iso14443, .iso15693],
                delegate: self,
                queue: nil
            )
            newSession?.alertMessage = prompt
            self.session = newSession
            newSession?.begin()
        }
    }

    private func finish(with result: Result<String, Error>) {
        guard let cont = continuation else { return }
        continuation = nil
        session = nil
        cont.resume(with: result)
    }

    private static func hexIdentifier(from data: Data) -> String {
        data.map { String(format: "%02X", $0) }.joined(separator: ":")
    }
}

extension NFCScannerService: NFCTagReaderSessionDelegate {
    func tagReaderSessionDidBecomeActive(_ session: NFCTagReaderSession) {}

    func tagReaderSession(_ session: NFCTagReaderSession, didInvalidateWithError error: Error) {
        let nsError = error as NSError
        if nsError.domain == NFCErrorDomain,
           nsError.code == NFCReaderError.readerSessionInvalidationErrorUserCanceled.rawValue {
            finish(with: .failure(NFCScanError.cancelled))
        } else if nsError.domain == NFCErrorDomain,
                  nsError.code == NFCReaderError.readerSessionInvalidationErrorFirstNDEFTagRead.rawValue {
            // Already handled
        } else {
            finish(with: .failure(NFCScanError.readFailed(error.localizedDescription)))
        }
    }

    func tagReaderSession(_ session: NFCTagReaderSession, didDetect tags: [NFCTag]) {
        guard let firstTag = tags.first else { return }

        session.connect(to: firstTag) { [weak self] error in
            if let error {
                session.invalidate(errorMessage: "Tag konnte nicht gelesen werden.")
                self?.finish(with: .failure(NFCScanError.readFailed(error.localizedDescription)))
                return
            }

            let tagID: String
            switch firstTag {
            case .miFare(let miFareTag):
                tagID = "MIFARE-" + Self.hexIdentifier(from: miFareTag.identifier)
            case .iso15693(let iso15693Tag):
                tagID = "ISO15693-" + Self.hexIdentifier(from: iso15693Tag.identifier)
            case .iso7816(let iso7816Tag):
                tagID = "ISO7816-" + Self.hexIdentifier(from: iso7816Tag.identifier)
            case .feliCa(let feliCaTag):
                tagID = "FELICA-" + Self.hexIdentifier(from: feliCaTag.currentIDm)
            @unknown default:
                tagID = "TAG-\(UUID().uuidString.prefix(8))"
            }

            session.alertMessage = "NFC-Tag erkannt!"
            session.invalidate()
            self?.finish(with: .success(tagID))
        }
    }
}
