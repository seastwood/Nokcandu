// SPDX-License-Identifier: GPL-3.0-only
import Foundation
import Security

/// Who signed an app, for the updater: an update must come from the signer of the app that is running.
/// The download's SHA-256 (published by GitHub) and an intact signature say the file arrived as it was
/// uploaded; they don't say who made it. Without this check, a tampered release would have been installed.
public enum AppSigner {
    /// The certificate an app was signed with (its leaf certificate, DER), or nil for an ad-hoc signature
    /// (a development build), which names no signer.
    public static func certificate(of app: URL) -> Data? {
        var code: SecStaticCode?
        guard SecStaticCodeCreateWithPath(app as CFURL, [], &code) == errSecSuccess, let code else { return nil }
        var info: CFDictionary?
        guard SecCodeCopySigningInformation(code, SecCSFlags(rawValue: kSecCSSigningInformation), &info) == errSecSuccess,
              let certificates = (info as? [String: Any])?[kSecCodeInfoCertificates as String] as? [SecCertificate],
              let leaf = certificates.first else { return nil }
        return SecCertificateCopyData(leaf) as Data
    }

    public enum Verdict: Equatable { case sameSigner, developmentBuild, differentSigner, unsigned }
    /// `current`: the running app's certificate; `update`: the new app's.
    public static func verdict(current: Data?, update: Data?) -> Verdict {
        guard let current else { return .developmentBuild }        // nothing to compare with: as before
        guard let update else { return .unsigned }
        return current == update ? .sameSigner : .differentSigner
    }

    /// The Apple Developer team whose Developer ID builds may update this app (Info.plist NokcanduTrustedTeamID,
    /// written at build time from NOKCANDU_TEAM_ID). A self-signed release that names it lets the first Developer ID
    /// release update it in place, and Developer ID releases keep updating across certificate renewals.
    public static var trustedTeamID: String? {
        (Bundle.main.object(forInfoDictionaryKey: "NokcanduTrustedTeamID") as? String).flatMap(validTeam)
    }
    static func validTeam(_ s: String) -> String? {
        let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.count == 10 && t.allSatisfy { $0.isASCII && ($0.isUppercase || $0.isNumber) } ? t : nil
    }
    /// Signed with Developer ID by `team` and notarized by Apple.
    public static func requirement(team: String) -> String {
        "anchor apple generic and certificate 1[field.1.2.840.113635.100.6.2.6] and certificate leaf[field.1.2.840.113635.100.6.1.13] and certificate leaf[subject.OU] = \"\(team)\" and notarized"
    }
    public static func isTrustedDeveloperID(_ app: URL, team: String) -> Bool {
        var code: SecStaticCode?, req: SecRequirement?
        guard SecStaticCodeCreateWithPath(app as CFURL, [], &code) == errSecSuccess, let code,
              SecRequirementCreateWithString(requirement(team: team) as CFString, [], &req) == errSecSuccess, let req else { return false }
        return SecStaticCodeCheckValidity(code, SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSStrictValidate), req) == errSecSuccess
    }

    /// Throws unless `update` may replace `current`.
    public static func check(update: URL, current: URL) throws {
        if let team = trustedTeamID, isTrustedDeveloperID(update, team: team) { return }
        switch verdict(current: certificate(of: current), update: certificate(of: update)) {
        case .sameSigner, .developmentBuild: return
        case .unsigned:
            throw NokError("This update isn't signed by Nokcandu's signer (it names no signer at all), so it wasn't installed. If you trust it, download it from the Releases page and replace the app yourself.")
        case .differentSigner:
            throw NokError("This update is signed by someone other than the signer of the Nokcandu you're running, so it wasn't installed. If Nokcandu announced a change of signing, download the new version from the Releases page and replace the app yourself.")
        }
    }

    /// Throws unless the addon at `addon` (a bundle or library) may be loaded into `app`: its signature must be intact
    /// and come from the app's own signer. That is the app's Developer ID team (any certificate of it, across
    /// renewals), else the same signing certificate. Not the app's designated requirement, which names the app's own
    /// identifier. A development build (ad-hoc, no certificate) has nothing to compare with and accepts any intact
    /// signature, as the updater does; macOS applies no library validation to such builds either.
    public static func checkAddon(_ addon: URL, app: URL) throws {
        var code: SecStaticCode?
        guard SecStaticCodeCreateWithPath(addon as CFURL, [], &code) == errSecSuccess, let code,
              SecStaticCodeCheckValidity(code, SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSStrictValidate), nil) == errSecSuccess
        else { throw NokError("\(addon.lastPathComponent) isn't signed, or was changed after it was signed, so it wasn't loaded. Reinstall Nokcandu.") }
        if let team = trustedTeamID {
            var req: SecRequirement?
            if SecRequirementCreateWithString(addonRequirement(team: team) as CFString, [], &req) == errSecSuccess, let req,
               SecStaticCodeCheckValidity(code, SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSStrictValidate), req) == errSecSuccess { return }
        }
        switch verdict(current: certificate(of: app), update: certificate(of: addon)) {
        case .sameSigner, .developmentBuild: return
        case .unsigned, .differentSigner:
            throw NokError("\(addon.lastPathComponent) isn't signed by the signer of the Nokcandu you're running, so it wasn't loaded. Reinstall Nokcandu.")
        }
    }
    /// Signed with Developer ID by `team`. Nested code isn't notarized on its own (the app's ticket covers it), so
    /// unlike `requirement(team:)` this doesn't ask for it.
    public static func addonRequirement(team: String) -> String {
        "anchor apple generic and certificate 1[field.1.2.840.113635.100.6.2.6] and certificate leaf[field.1.2.840.113635.100.6.1.13] and certificate leaf[subject.OU] = \"\(team)\""
    }
}
