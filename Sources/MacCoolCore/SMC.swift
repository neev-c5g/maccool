import CSMC
import Foundation

public protocol SMCAccess: AnyObject {
    func value(_ key: String) -> Double?
    func write(_ key: String, _ value: Double) throws
}

public enum SMCError: LocalizedError {
    case unavailable
    case unknownKey(String)
    case unsupportedType(String)
    case writeFailed(String, Int32)

    public var errorDescription: String? {
        switch self {
        case .unavailable: return "이 맥의 SMC에 연결할 수 없습니다."
        case .unknownKey(let key): return "이 맥에는 \(key) 항목이 없습니다."
        case .unsupportedType(let key): return "\(key) 항목의 형식을 지원하지 않습니다."
        case .writeFailed(let key, let code): return "\(key) 값을 쓰지 못했습니다 (코드 \(code))."
        }
    }
}

/// Reads and writes AppleSMC keys. Not thread-safe: use each instance from one queue.
public final class SMC: SMCAccess {
    private var connection: io_connect_t = 0
    private var infoCache: [String: CSMCValue] = [:]

    private static let float = fourCC("flt ")
    private static let uint8 = fourCC("ui8 ")

    public init() throws {
        guard csmc_open(&connection) == 0 else { throw SMCError.unavailable }
    }

    deinit { csmc_close(connection) }

    public func value(_ key: String) -> Double? {
        guard var value = info(key), csmc_read(connection, fourCC(key), &value) == 0 else { return nil }
        switch value.type {
        case Self.float:
            let number = withUnsafeBytes(of: value.bytes) { $0.loadUnaligned(as: Float.self) }
            return number.isFinite ? Double(number) : nil
        case Self.uint8:
            return Double(value.bytes.0)
        default:
            return nil
        }
    }

    public func write(_ key: String, _ number: Double) throws {
        guard var value = info(key) else { throw SMCError.unknownKey(key) }
        switch value.type {
        case Self.float:
            withUnsafeMutableBytes(of: &value.bytes) { $0.storeBytes(of: Float(number), as: Float.self) }
        case Self.uint8:
            value.bytes.0 = UInt8(clamping: Int(number))
        default:
            throw SMCError.unsupportedType(key)
        }
        let result = csmc_write(connection, fourCC(key), &value)
        guard result == 0 else { throw SMCError.writeFailed(key, result) }
    }

    /// Every key in the SMC. Slow (thousands of calls): call once and keep the result.
    public func allKeys() -> [String] {
        var count = CSMCValue()
        guard csmc_key_info(connection, fourCC("#KEY"), &count) == 0,
              csmc_read(connection, fourCC("#KEY"), &count) == 0 else { return [] }
        let total = UInt32(count.bytes.0) << 24 | UInt32(count.bytes.1) << 16
            | UInt32(count.bytes.2) << 8 | UInt32(count.bytes.3)
        return (0..<min(total, 10_000)).compactMap { index in
            var key: UInt32 = 0
            guard csmc_key_at(connection, index, &key) == 0 else { return nil }
            let bytes = [24, 16, 8, 0].map { UInt8(truncatingIfNeeded: key >> UInt32($0)) }
            return String(bytes: bytes, encoding: .ascii)
        }
    }

    private func info(_ key: String) -> CSMCValue? {
        if let cached = infoCache[key] { return cached }
        var value = CSMCValue()
        guard key.utf8.count == 4, csmc_key_info(connection, fourCC(key), &value) == 0 else { return nil }
        infoCache[key] = value
        return value
    }
}

private func fourCC(_ string: String) -> UInt32 {
    string.utf8.reduce(0) { $0 << 8 | UInt32($1) }
}
