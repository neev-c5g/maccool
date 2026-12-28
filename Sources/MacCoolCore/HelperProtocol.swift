import Foundation

public enum HelperInfo {
    public static let label = "com.maccool.helper"
    /// Raise this whenever the helper changes, so the app offers to update the installed one.
    public static let version = 2
    public static let toolPath = "/Library/PrivilegedHelperTools/\(label)"
}

@objc public protocol HelperProtocol {
    func version(reply: @escaping (Int) -> Void)
    /// Replies with an error message, or nil, and whether another app had changed the fans.
    func setFanTargets(_ rpm: [Double], reply: @escaping (String?, Bool) -> Void)
    func restoreAutomatic(reply: @escaping (String?) -> Void)
}
