import Foundation
import Security

/// What an app's code signature says it owns.
public struct CodeInfo: Sendable, Equatable {
    public let appGroups: Set<String>

    public init(appGroups: Set<String> = []) {
        self.appGroups = appGroups
    }

    public static func read(_ url: URL) -> CodeInfo {
        var code: SecStaticCode?
        var info: CFDictionary?

        guard SecStaticCodeCreateWithPath(url as CFURL, [], &code) == errSecSuccess,
              let code,
              SecCodeCopySigningInformation(
                  code, SecCSFlags(rawValue: kSecCSSigningInformation), &info
              ) == errSecSuccess,
              let dictionary = info as? [String: Any] else {
            return CodeInfo()
        }

        let entitlements = dictionary[kSecCodeInfoEntitlementsDict as String] as? [String: Any]

        return CodeInfo(
            appGroups: Set(entitlements?["com.apple.security.application-groups"] as? [String] ?? [])
        )
    }
}
