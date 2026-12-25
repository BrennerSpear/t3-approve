import CryptoKit
import Foundation
import LocalAuthentication

struct Vault: Codable {
    let wrappedKey, peer, ciphertext: Data
    typealias HardwareKey = SecureEnclave.P256.KeyAgreement.PrivateKey

    static func file(_ target: Target) -> URL {
        URL.applicationSupportDirectory.appending(path: "T3 Approve/\(target.id).json")
    }

    private static func binding(_ target: Target) -> Data {
        Data("\(target.id)\0\(target.login)".utf8)
    }

    static func derive(_ secret: SharedSecret, _ target: Target) -> SymmetricKey {
        secret.hkdfDerivedSymmetricKey(using: SHA256.self, salt: Data("T3 Approve v2".utf8),
            sharedInfo: binding(target), outputByteCount: 32)
    }

    static func enroll(_ password: Data, for target: Target) throws {
        guard let acl = SecAccessControlCreateWithFlags(nil, kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
                [.privateKeyUsage, .biometryCurrentSet], nil) else { throw Failure("Touch ID unavailable.") }
        let key = try HardwareKey(accessControl: acl)
        let ephemeral = P256.KeyAgreement.PrivateKey()
        let shared = try ephemeral.sharedSecretFromKeyAgreement(with: key.publicKey)
        let sealed = try AES.GCM.seal(password, using: derive(shared, target), authenticating: binding(target))
        guard let data = sealed.combined else { throw Failure("Could not encrypt password.") }
        let record = Vault(wrappedKey: key.dataRepresentation, peer: ephemeral.publicKey.x963Representation, ciphertext: data)
        let url = file(target)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: url.deletingLastPathComponent().path)
        try JSONEncoder().encode(record).write(to: url, options: [.atomic])
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }

    static func unlock(_ target: Target) throws -> Data {
        let context = LAContext()
        context.localizedFallbackTitle = ""
        context.localizedReason = "approve this command on \(target.name)"
        defer { context.invalidate() }
        let record = try JSONDecoder().decode(Self.self, from: Data(contentsOf: file(target)))
        let key = try HardwareKey(dataRepresentation: record.wrappedKey, authenticationContext: context)
        let peer = try P256.KeyAgreement.PublicKey(x963Representation: record.peer)
        let shared = try key.sharedSecretFromKeyAgreement(with: peer)
        return try AES.GCM.open(AES.GCM.SealedBox(combined: record.ciphertext), using: derive(shared, target),
                                authenticating: binding(target))
    }
}
