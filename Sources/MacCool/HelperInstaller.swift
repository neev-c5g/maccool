import AppKit

/// Installs or removes the root helper through macOS's own administrator prompt.
/// The password goes to macOS; the app never sees it.
@MainActor
enum HelperInstaller {
    enum Outcome { case done, cancelled, failed(String) }

    static func install() -> Outcome {
        run("install-helper", argument: String(getuid()), prompt: "맥쿨이 팬 속도를 조절하는 도우미를 설치하려고 합니다.")
    }

    static func uninstall() -> Outcome {
        run("uninstall-helper", argument: nil, prompt: "맥쿨이 팬 도우미를 제거하려고 합니다.")
    }

    private static func run(_ script: String, argument: String?, prompt: String) -> Outcome {
        guard let path = Bundle.main.path(forResource: script, ofType: "sh") else {
            return .failed("앱 안에 설치 파일이 없습니다. 앱을 다시 빌드해 주세요.")
        }
        let command = "\"/bin/sh \" & quoted form of \(literal(path))" + (argument.map { " & \" \" & quoted form of \(literal($0))" } ?? "")
        let source = "do shell script (\(command)) with prompt \(literal(prompt)) with administrator privileges"
        var error: NSDictionary?
        NSApp.activate(ignoringOtherApps: true)
        NSAppleScript(source: source)?.executeAndReturnError(&error)
        guard let error else { return .done }
        if error[NSAppleScript.errorNumber] as? Int == userCanceledErr { return .cancelled }
        return .failed(error[NSAppleScript.errorMessage] as? String ?? "알 수 없는 오류")
    }

    private static func literal(_ string: String) -> String {
        "\"" + string.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
    }
}
