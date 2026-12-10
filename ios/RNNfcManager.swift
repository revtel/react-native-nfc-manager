import CoreNFC
import Foundation

@objc(RNNfcManager)
public class RNNfcManager: NSObject {
    static var runtimeSession: NFCNDEFReaderSession?
    static var runtimeTagSession: NFCTagReaderSession?
    static var runtimeSessionDelegateProxy: NSObject?
    static var runtimeTechRequestTypes: [String]?
    static var runtimeTechRequestCallback: RNNfcResponseSenderBlock?
    static var runtimeSessionInvalidationCallback: RNNfcResponseSenderBlock?
    // When the held session began, so a session that ended can be told from one still starting.
    static var runtimeSessionBeganAt: Date?

    static func resetSessionsState() {
        runtimeSession = nil
        runtimeTagSession = nil
        runtimeSessionBeganAt = nil
        runtimeSessionDelegateProxy = nil
    }

    static func resetRequestState() {
        runtimeTechRequestTypes = nil
        runtimeTechRequestCallback = nil
    }

    static func beginSessionInvalidation(
        callback: @escaping RNNfcResponseSenderBlock
    ) -> Bool {
        guard runtimeSessionInvalidationCallback == nil else {
            callback(["Duplicated registration", NSNull()])
            return false
        }

        runtimeSessionInvalidationCallback = callback
        return true
    }

    static func takeSessionInvalidationCallback() -> RNNfcResponseSenderBlock? {
        let callback = runtimeSessionInvalidationCallback
        runtimeSessionInvalidationCallback = nil
        return callback
    }

    static func isCurrentTagSession(_ session: NFCTagReaderSession) -> Bool {
        return runtimeTagSession === session
    }

    static func isCurrentNdefSession(_ session: NFCNDEFReaderSession) -> Bool {
        return runtimeSession === session
    }

    static func pendingTechnologyRequestTypes(for session: NFCTagReaderSession) -> [String]? {
        guard isCurrentTagSession(session), runtimeTechRequestCallback != nil else {
            return nil
        }
        return runtimeTechRequestTypes
    }

    static func takeTechnologyRequestCallback(
        for session: NFCTagReaderSession
    ) -> RNNfcResponseSenderBlock? {
        guard isCurrentTagSession(session) else {
            return nil
        }

        let callback = runtimeTechRequestCallback
        runtimeTechRequestCallback = nil
        return callback
    }

    @objc(isTagSessionSupported)
    public static func isTagSessionSupported() -> Bool {
        if #available(iOS 13.0, *) {
            return true
        }
        return false
    }

    @objc(isIso15693Supported)
    public static func isIso15693Supported() -> Bool {
        if #available(iOS 14.0, *) {
            return true
        }
        return false
    }

    static func forwardWithTagSessionSupport(
        _ isSupported: Bool,
        callback: @escaping RNNfcResponseSenderBlock,
        operation: @escaping (NFCTagReaderSession) -> Void
    ) {
        forwardWithTagSessionSupport(
            isSupported,
            callback: callback,
            noSessionMessage: "Not even registered",
            operation: operation
        )
    }

    static func forwardWithTagSessionSupport(
        _ isSupported: Bool,
        callback: @escaping RNNfcResponseSenderBlock,
        noSessionMessage: String,
        operation: @escaping (NFCTagReaderSession) -> Void
    ) {
        if !isSupported {
            callback(["Not support in this device", NSNull()])
            return
        }

        guard let tagSession = runtimeTagSession else {
            callback([noSessionMessage, NSNull()])
            return
        }

        guard tagSession.connectedTag != nil else {
            callback(["Not connected", NSNull()])
            return
        }

        operation(tagSession)
    }
}

public extension RNNfcManager {
    @objc(convertNdefMessage:)
    static func convertNdefMessage(_ message: NFCNDEFMessage) -> NSArray {
        return message.records.map { record in
            [
                "id": RNNfcSwiftUtil.numberArray(from: record.identifier),
                "payload": RNNfcSwiftUtil.numberArray(from: record.payload),
                "type": RNNfcSwiftUtil.numberArray(from: record.type),
                "tnf": NSNumber(value: Int(record.typeNameFormat.rawValue)),
            ]
        } as NSArray
    }

    @objc(getTagFromTagSession:readNdef:callback:)
    static func getTag(
        from tagSession: NFCTagReaderSession?,
        readNdef: Bool,
        callback: @escaping RNNfcResponseSenderBlock
    ) {
        guard let tagSession else {
            callback(["No session available", NSNull()])
            return
        }

        guard let connectedTag = tagSession.connectedTag else {
            callback([NSNull(), [:]])
            return
        }

        var tagInfo = rnTag(from: connectedTag)
        guard readNdef else {
            callback([NSNull(), tagInfo])
            return
        }

        guard let ndefTag = ndefTagHandle(from: connectedTag) else {
            callback([NSNull(), tagInfo])
            return
        }

        ndefTag.readNDEF { ndefMessage, _ in
            if let ndefMessage {
                tagInfo["ndefMessage"] = convertNdefMessage(ndefMessage)
            }
            callback([NSNull(), tagInfo])
        }
    }

    @objc(getTagWithReadNdef:callback:)
    static func getTag(
        readNdef: Bool,
        callback: @escaping RNNfcResponseSenderBlock
    ) {
        if #available(iOS 13.0, *) {
            getTag(from: runtimeTagSession, readNdef: readNdef, callback: callback)
            return
        }

        callback(["Not support in this device", NSNull()])
    }

    private static func rnTechName(for tag: NFCTag) -> String {
        switch tag {
        case .miFare:
            return "mifare"
        case .feliCa:
            return "felica"
        case .iso15693:
            return "iso15693"
        case .iso7816:
            return "IsoDep"
        @unknown default:
            return "unknown"
        }
    }

    private static func rnTag(from tag: NFCTag) -> [String: Any] {
        var tagInfo: [String: Any] = ["tech": rnTechName(for: tag)]

        switch tag {
        case .miFare(let mifareTag):
            tagInfo["id"] = RNNfcSwiftUtil.hexString(from: mifareTag.identifier)
        case .iso7816(let iso7816Tag):
            tagInfo["id"] = RNNfcSwiftUtil.hexString(from: iso7816Tag.identifier)
            tagInfo["initialSelectedAID"] = iso7816Tag.initialSelectedAID
            if let historicalBytes = iso7816Tag.historicalBytes {
                tagInfo["historicalBytes"] = RNNfcSwiftUtil.numberArray(from: historicalBytes)
            }
            if let applicationData = iso7816Tag.applicationData {
                tagInfo["applicationData"] = RNNfcSwiftUtil.numberArray(from: applicationData)
            }
        case .iso15693(let iso15693Tag):
            tagInfo["id"] = RNNfcSwiftUtil.hexString(from: iso15693Tag.identifier)
            tagInfo["icManufacturerCode"] = NSNumber(value: Int(iso15693Tag.icManufacturerCode))
            tagInfo["icSerialNumber"] = RNNfcSwiftUtil.numberArray(from: iso15693Tag.icSerialNumber)
        case .feliCa(let felicaTag):
            tagInfo["idm"] = RNNfcSwiftUtil.hexString(from: felicaTag.currentIDm)
            tagInfo["systemCode"] = RNNfcSwiftUtil.hexString(from: felicaTag.currentSystemCode)
        @unknown default:
            break
        }

        return tagInfo
    }

    private static func ndefTagHandle(from tag: NFCTag) -> NFCNDEFTag? {
        switch tag {
        case .miFare(let mifareTag):
            return mifareTag
        case .iso7816(let iso7816Tag):
            return iso7816Tag
        case .feliCa(let felicaTag):
            return felicaTag
        case .iso15693(let iso15693Tag):
            return iso15693Tag
        @unknown default:
            return nil
        }
    }
}

public extension RNNfcManager {
    @objc(resetRuntimeState)
    static func resetRuntimeState() {
        resetSessionsState()
        resetRequestState()
        runtimeSessionInvalidationCallback = nil
    }

    @objc(invalidateRuntimeState)
    static func invalidateRuntimeState() {
        var invalidatedSession = false

        if #available(iOS 11.0, *), let ndefSession = runtimeSession {
            ndefSession.invalidate()
            invalidatedSession = true
        }

        if #available(iOS 13.0, *), let tagSession = runtimeTagSession {
            tagSession.invalidate()
            invalidatedSession = true
        }

        if !invalidatedSession {
            resetRuntimeState()
        }
    }

    @objc(isSupported:callback:)
    static func isSupported(
        _ tech: String,
        callback: @escaping RNNfcResponseSenderBlock
    ) {
        if tech.isEmpty || tech == "Ndef" {
            if #available(iOS 11.0, *) {
                callback([NSNull(), NFCNDEFReaderSession.readingAvailable ? NSNumber(value: true) : NSNumber(value: false)])
                return
            }
        } else if tech == "mifare" || tech == "felica" || tech == "iso15693" || tech == "IsoDep" {
            if #available(iOS 13.0, *) {
                callback([NSNull(), NFCTagReaderSession.readingAvailable ? NSNumber(value: true) : NSNumber(value: false)])
                return
            }
        }

        callback([NSNull(), NSNumber(value: false)])
    }

    @objc(startWithCallback:)
    static func start(
        callback: @escaping RNNfcResponseSenderBlock
    ) {
        if #available(iOS 11.0, *) {
            if NFCNDEFReaderSession.readingAvailable {
                NSLog("NfcManager initialized")
                callback([])
                return
            }
        }

        callback(["Not support in this device", NSNull()])
    }

    @objc(createSessionDelegateProxy)
    static func createSessionDelegateProxy() -> NSObject {
        return RNNfcSessionDelegateProxy()
    }

    @objc(ensureNoActiveSessionForCallback:)
    static func ensureNoActiveSession(
        for callback: @escaping RNNfcResponseSenderBlock
    ) -> Bool {
        if runtimeSession == nil && runtimeTagSession == nil {
            return true
        }

        if releaseStaleSession() {
            return true
        }

        callback(["Duplicated registration", NSNull()])
        return false
    }

    // CoreNFC sometimes ends a session without calling didInvalidateWithError. The state above then holds that
    // session forever: every request and cancel answers "Duplicated registration" until the app is killed. A
    // session that is not ready this long after it began has ended: settle whatever still waits on it, forget it,
    // and let the new request start. One still starting, or still ready, is left alone.
    static let staleSessionGraceSeconds: TimeInterval = 3

    static func releaseStaleSession() -> Bool {
        let heldReady: Bool
        if let tagSession = runtimeTagSession {
            heldReady = tagSession.isReady
        } else if let ndefSession = runtimeSession {
            heldReady = ndefSession.isReady
        } else {
            return true
        }
        guard !heldReady,
              let beganAt = runtimeSessionBeganAt,
              Date().timeIntervalSince(beganAt) > staleSessionGraceSeconds else {
            return false
        }

        NSLog("NfcManager releasing a session that ended without invalidating")
        let staleTagSession = runtimeTagSession
        let staleNdefSession = runtimeSession
        let techRequestCallback = runtimeTechRequestCallback
        let invalidationCallback = takeSessionInvalidationCallback()
        resetSessionsState()
        resetRequestState()
        techRequestCallback?(["Session released", NSNull()])
        invalidationCallback?([])
        // The delegate checks isCurrent*Session, so a late callback from these sessions now does nothing.
        staleTagSession?.invalidate()
        staleNdefSession?.invalidate()
        return true
    }

    @objc(createAndBeginTagSessionWithTechs:options:callback:)
    static func createAndBeginTagSession(
        with techs: [String],
        options: NSDictionary,
        callback: @escaping RNNfcResponseSenderBlock
    ) {
        if #available(iOS 13.0, *) {
            if !ensureNoActiveSession(for: callback) {
                return
            }

            var pollFlags: NFCTagReaderSession.PollingOption = [.iso14443, .iso15693]
            if techs.contains("felica") {
                pollFlags.insert(.iso18092)
            }

            let delegate = RNNfcSessionDelegateProxy()
            guard let tagSession = NFCTagReaderSession(pollingOption: pollFlags, delegate: delegate, queue: .main) else {
                callback(["Failed to create NFC session", NSNull()])
                return
            }
            if let alertMessage = options["alertMessage"] as? String {
                tagSession.alertMessage = alertMessage
            }

            runtimeSessionDelegateProxy = delegate
            runtimeTagSession = tagSession
            runtimeSessionBeganAt = Date()
            runtimeTechRequestTypes = techs
            runtimeTechRequestCallback = callback

            tagSession.begin()
            return
        }

        callback(["Not support in this device", NSNull()])
    }

    @objc(createAndBeginNdefSessionWithOptions:callback:)
    static func createAndBeginNdefSession(
        with options: NSDictionary,
        callback: @escaping RNNfcResponseSenderBlock
    ) {
        if #available(iOS 11.0, *) {
            if !ensureNoActiveSession(for: callback) {
                return
            }

            let invalidateAfterFirstRead = options["invalidateAfterFirstRead"] as? Bool ?? false
            let delegate = RNNfcSessionDelegateProxy()
            let ndefSession = NFCNDEFReaderSession(delegate: delegate, queue: .main, invalidateAfterFirstRead: invalidateAfterFirstRead)

            if let alertMessage = options["alertMessage"] as? String {
                ndefSession.alertMessage = alertMessage
            }

            runtimeSessionDelegateProxy = delegate
            runtimeSession = ndefSession
            runtimeSessionBeganAt = Date()

            ndefSession.begin()
            callback([])
            return
        }

        callback(["Not support in this device", NSNull()])
    }

    @objc(requireTagSessionRegisteredWithCallback:noSessionMessage:)
    static func requireTagSessionRegistered(
        callback: @escaping RNNfcResponseSenderBlock,
        noSessionMessage: String
    ) -> NFCTagReaderSession? {
        guard let tagSession = runtimeTagSession else {
            callback([noSessionMessage, NSNull()])
            return nil
        }

        return tagSession
    }

    @objc(requireNdefSessionRegisteredWithCallback:noSessionMessage:)
    static func requireNdefSessionRegistered(
        callback: @escaping RNNfcResponseSenderBlock,
        noSessionMessage: String
    ) -> NFCNDEFReaderSession? {
        guard let ndefSession = runtimeSession else {
            callback([noSessionMessage, NSNull()])
            return nil
        }

        return ndefSession
    }

    @objc(invalidateActiveSessionWithCallback:)
    static func invalidateActiveSession(
        callback: @escaping RNNfcResponseSenderBlock
    ) {
        if let ndefSession = runtimeSession {
            guard beginSessionInvalidation(callback: callback) else {
                return
            }
            ndefSession.invalidate()
            return
        }

        if #available(iOS 13.0, *), let tagSession = runtimeTagSession {
            guard beginSessionInvalidation(callback: callback) else {
                return
            }
            tagSession.invalidate()
            return
        }

        callback(["No active session", NSNull()])
    }

    @objc(invalidateSessionWithCallback:)
    static func invalidateSession(
        callback: @escaping RNNfcResponseSenderBlock
    ) {
        if #available(iOS 11.0, *) {
            invalidateActiveSession(callback: callback)
            return
        }

        callback(["Not support in this device", NSNull()])
    }

    @objc(invalidateActiveSessionWithErrorMessage:callback:)
    static func invalidateActiveSession(
        withErrorMessage errorMessage: String,
        callback: @escaping RNNfcResponseSenderBlock
    ) {
        if let ndefSession = runtimeSession {
            guard beginSessionInvalidation(callback: callback) else {
                return
            }
            ndefSession.invalidate(errorMessage: errorMessage)
            return
        }

        if #available(iOS 13.0, *), let tagSession = runtimeTagSession {
            guard beginSessionInvalidation(callback: callback) else {
                return
            }
            tagSession.invalidate(errorMessage: errorMessage)
            return
        }

        callback(["No active session", NSNull()])
    }

    @objc(invalidateSessionWithErrorMessage:callback:)
    static func invalidateSession(
        withErrorMessage errorMessage: String,
        callback: @escaping RNNfcResponseSenderBlock
    ) {
        if #available(iOS 11.0, *) {
            invalidateActiveSession(withErrorMessage: errorMessage, callback: callback)
            return
        }

        callback(["Not support in this device", NSNull()])
    }

    @objc(restartTechnologyRequestWithCallback:)
    static func restartTechnologyRequest(
        callback: @escaping RNNfcResponseSenderBlock
    ) {
        if #available(iOS 13.0, *) {
            guard let tagSession = requireTagSessionRegistered(
                callback: callback,
                noSessionMessage: "No active registration"
            ) else {
                return
            }

            guard runtimeTechRequestCallback == nil else {
                callback(["Duplicated registration", NSNull()])
                return
            }

            NSLog("NfcManager restarting polling")
            tagSession.restartPolling()
            runtimeTechRequestCallback = callback
            return
        }

        callback(["Not support in this device", NSNull()])
    }

    @objc(cancelTechnologyRequestWithCallback:)
    static func cancelTechnologyRequest(
        callback: @escaping RNNfcResponseSenderBlock
    ) {
        if #available(iOS 13.0, *) {
            guard let tagSession = requireTagSessionRegistered(
                callback: callback,
                noSessionMessage: "Not even registered"
            ) else {
                return
            }

            guard beginSessionInvalidation(callback: callback) else {
                return
            }
            tagSession.invalidate()
            return
        }

        callback(["Not support in this device", NSNull()])
    }

    @objc(unregisterTagEventWithCallback:)
    static func unregisterTagEvent(
        callback: @escaping RNNfcResponseSenderBlock
    ) {
        if #available(iOS 11.0, *) {
            guard let ndefSession = requireNdefSessionRegistered(
                callback: callback,
                noSessionMessage: "Not even registered"
            ) else {
                return
            }

            guard beginSessionInvalidation(callback: callback) else {
                return
            }
            ndefSession.invalidate()
            return
        }

        callback(["Not support in this device", NSNull()])
    }

    @objc(setAlertMessage:callback:)
    static func setAlertMessage(
        _ alertMessage: String,
        callback: @escaping RNNfcResponseSenderBlock
    ) {
        if #available(iOS 11.0, *) {
            if let ndefSession = runtimeSession {
                ndefSession.alertMessage = alertMessage
                callback([])
                return
            }

            if #available(iOS 13.0, *), let tagSession = runtimeTagSession {
                tagSession.alertMessage = alertMessage
                callback([])
                return
            }

            callback(["Not even registered", NSNull()])
            return
        }

        callback(["Not support in this device", NSNull()])
    }

    @objc(isSessionAvailableWithCallback:)
    static func isSessionAvailable(
        callback: @escaping RNNfcResponseSenderBlock
    ) {
        if #available(iOS 11.0, *) {
            callback([NSNull(), runtimeSession != nil ? NSNumber(value: true) : NSNumber(value: false)])
            return
        }

        callback(["Not support in this device", NSNull()])
    }

    @objc(isTagSessionAvailableWithCallback:)
    static func isTagSessionAvailable(
        callback: @escaping RNNfcResponseSenderBlock
    ) {
        if #available(iOS 11.0, *) {
            callback([NSNull(), runtimeTagSession != nil ? NSNumber(value: true) : NSNumber(value: false)])
            return
        }

        callback(["Not support in this device", NSNull()])
    }

    @objc(getNdefMessageWithCallback:)
    static func getNdefMessage(
        callback: @escaping RNNfcResponseSenderBlock
    ) {
        if #available(iOS 13.0, *) {
            getNdefMessage(from: runtimeTagSession, callback: callback)
            return
        }

        callback(["Not support in this device", NSNull()])
    }

    @objc(writeNdefMessage:options:callback:)
    static func writeNdefMessage(
        _ bytes: [NSNumber],
        options _: NSDictionary,
        callback: @escaping RNNfcResponseSenderBlock
    ) {
        if #available(iOS 13.0, *) {
            writeNdefMessage(bytes, to: runtimeTagSession, callback: callback)
            return
        }

        callback(["Not support in this device", NSNull()])
    }

    @objc(makeReadOnlyWithCallback:)
    static func makeReadOnly(
        callback: @escaping RNNfcResponseSenderBlock
    ) {
        if #available(iOS 13.0, *) {
            makeTagReadOnly(from: runtimeTagSession, callback: callback)
            return
        }

        callback(["Not support in this device", NSNull()])
    }

    @objc(queryNdefStatusWithCallback:)
    static func queryNdefStatus(
        callback: @escaping RNNfcResponseSenderBlock
    ) {
        if #available(iOS 13.0, *) {
            queryNdefStatus(from: runtimeTagSession, callback: callback)
            return
        }

        callback(["Not support in this device", NSNull()])
    }
}
