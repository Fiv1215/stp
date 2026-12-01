import Foundation

/// STEP（ISO 10303-21）值类型。
indirect enum STEPValue {
    case reference(Int)
    case number(Double)
    case text(String)
    case enumeration(String)
    case list([STEPValue])
    case typed(String, [STEPValue])
    case empty
}

struct STEPEntity {
    let id: Int
    let type: String
    let values: [STEPValue]

    func raw(_ index: Int) -> STEPValue? {
        index < values.count ? values[index] : nil
    }

    func reference(_ index: Int) -> Int? {
        if case .reference(let id)? = raw(index) { return id }
        return nil
    }

    func references(_ index: Int) -> [Int] {
        switch raw(index) {
        case .list(let items)?:
            return items.compactMap {
                if case .reference(let id) = $0 { return id }
                return nil
            }
        case .reference(let id)?:
            return [id]
        default:
            return []
        }
    }

    func number(_ index: Int) -> Double? {
        if case .number(let value)? = raw(index) { return value }
        return nil
    }

    func numbers(_ index: Int) -> [Double] {
        if case .list(let items)? = raw(index) {
            return items.compactMap {
                if case .number(let value) = $0 { return value }
                return nil
            }
        }
        return []
    }

    func text(_ index: Int) -> String? {
        if case .text(let value)? = raw(index) { return value }
        return nil
    }

    func flag(_ index: Int, fallback: Bool = true) -> Bool {
        if case .enumeration(let value)? = raw(index) {
            return value == "T" || value == "TRUE"
        }
        return fallback
    }
}

/// 一个 STEP 文件的实体表。
final class STEPDocument {
    private(set) var entities: [Int: STEPEntity] = [:]
    private(set) var sortedIDs: [Int] = []
    private(set) var schema: String = ""

    private var bytes: [UInt8] = []
    private var cursor: Int = 0
    private var total: Int { bytes.count }

    init(data: Data) throws {
        bytes = [UInt8](data)
        parseDocument()
        sortedIDs = entities.keys.sorted()
    }

    // MARK: - 顶层

    private func parseDocument() {
        guard total > 0 else { return }
        while cursor < total {
            skipTrivia()
            guard cursor < total else { break }
            if bytes[cursor] == 0x23 { // '#'
                parseEntity()
            } else if matchKeyword("ENDSEC") {
                skipStatement()
            } else {
                skipStatement()
            }
        }
    }

    private func parseEntity() {
        cursor += 1 // '#'
        var id = 0
        var hasID = false
        while cursor < total, isDigit(bytes[cursor]) {
            id = id * 10 + Int(bytes[cursor] - 48)
            cursor += 1
            hasID = true
        }
        guard hasID else { skipStatement(); return }

        skipTrivia()
        if cursor < total, bytes[cursor] == 0x3D { cursor += 1 } // '='
        skipTrivia()

        var nameBytes: [UInt8] = []
        while cursor < total, isNameChar(bytes[cursor]) {
            nameBytes.append(bytes[cursor])
            cursor += 1
        }
        let type = String(decoding: nameBytes, as: UTF8.self).uppercased()
        skipTrivia()

        var values: [STEPValue] = []
        if cursor < total, bytes[cursor] == 0x28 { // '('
            cursor += 1
            values = parseValues()
        }

        if type == "FILE_SCHEMA" { schema = describe(values) }
        skipStatement()
        if !type.isEmpty {
            entities[id] = STEPEntity(id: id, type: type, values: values)
        }
    }

    private func describe(_ values: [STEPValue]) -> String {
        values.map { value in
            switch value {
            case .text(let text): return text
            case .list(let items): return items.map { describe([$0]) }.joined(separator: ",")
            default: return ""
            }
        }.joined(separator: " ")
    }

    // MARK: - 值解析

    private func parseValues() -> [STEPValue] {
        var result: [STEPValue] = []
        var previousCursor = -1
        while cursor < total {
            skipTrivia()
            guard cursor < total else { break }
            let byte = bytes[cursor]
            if byte == 0x29 { cursor += 1; break }        // ')'
            if byte == 0x2C { cursor += 1; continue }     // ','
            previousCursor = cursor
            if let value = parseValue() {
                result.append(value)
            }
            if cursor == previousCursor { cursor += 1 }   // 防死循环
        }
        return result
    }

    private func parseValue() -> STEPValue? {
        skipTrivia()
        guard cursor < total else { return nil }
        let byte = bytes[cursor]

        switch byte {
        case 0x23: // '#'
            cursor += 1
            var id = 0
            while cursor < total, isDigit(bytes[cursor]) {
                id = id * 10 + Int(bytes[cursor] - 48)
                cursor += 1
            }
            return .reference(id)

        case 0x27: // '\''
            cursor += 1
            var out: [UInt8] = []
            while cursor < total {
                if bytes[cursor] == 0x27 {
                    if cursor + 1 < total, bytes[cursor + 1] == 0x27 {
                        out.append(0x27)
                        cursor += 2
                        continue
                    }
                    cursor += 1
                    break
                }
                out.append(bytes[cursor])
                cursor += 1
            }
            return .text(String(decoding: out, as: UTF8.self))

        case 0x22: // '"' 二进制串，忽略内容
            cursor += 1
            while cursor < total, bytes[cursor] != 0x22 { cursor += 1 }
            if cursor < total { cursor += 1 }
            return .text("")

        case 0x28: // '('
            cursor += 1
            return .list(parseValues())

        case 0x24, 0x2A: // '$' / '*'
            cursor += 1
            return .empty

        case 0x2E: // '.T.' / '.PLANE.'
            cursor += 1
            var nameBytes: [UInt8] = []
            while cursor < total, bytes[cursor] != 0x2E {
                nameBytes.append(bytes[cursor])
                cursor += 1
            }
            if cursor < total { cursor += 1 }
            return .enumeration(String(decoding: nameBytes, as: UTF8.self).uppercased())

        default:
            if isDigit(byte) || byte == 0x2B || byte == 0x2D {
                return parseNumber()
            }
            if isAlpha(byte) || byte == 0x5F { // 带类型的值，如 LENGTH_MEASURE(1.)
                var nameBytes: [UInt8] = []
                while cursor < total, isNameChar(bytes[cursor]) {
                    nameBytes.append(bytes[cursor])
                    cursor += 1
                }
                let identifier = String(decoding: nameBytes, as: UTF8.self).uppercased()
                skipTrivia()
                if cursor < total, bytes[cursor] == 0x28 {
                    cursor += 1
                    return .typed(identifier, parseValues())
                }
                return .enumeration(identifier)
            }
            cursor += 1
            return nil
        }
    }

    private func parseNumber() -> STEPValue {
        var out: [UInt8] = []
        while cursor < total {
            let byte = bytes[cursor]
            if isDigit(byte) || byte == 0x2B || byte == 0x2D || byte == 0x2E
                || byte == 0x45 || byte == 0x65 { // + - . E e
                out.append(byte)
                cursor += 1
            } else {
                break
            }
        }
        let text = String(decoding: out, as: UTF8.self)
        return .number(Double(text) ?? 0)
    }

    // MARK: - 扫描辅助

    private func skipTrivia() {
        while cursor < total {
            let byte = bytes[cursor]
            if byte == 0x20 || byte == 0x0A || byte == 0x0D || byte == 0x09 {
                cursor += 1
            } else if byte == 0x2F, cursor + 1 < total, bytes[cursor + 1] == 0x2A { // /*
                cursor += 2
                while cursor + 1 < total, !(bytes[cursor] == 0x2A && bytes[cursor + 1] == 0x2F) {
                    cursor += 1
                }
                cursor = min(total, cursor + 2)
            } else {
                return
            }
        }
    }

    private func skipStatement() {
        while cursor < total {
            let byte = bytes[cursor]
            if byte == 0x27 { // 跳过字符串内的分号
                cursor += 1
                while cursor < total {
                    if bytes[cursor] == 0x27 {
                        if cursor + 1 < total, bytes[cursor + 1] == 0x27 { cursor += 2; continue }
                        cursor += 1
                        break
                    }
                    cursor += 1
                }
                continue
            }
            if byte == 0x3B { // ';'
                cursor += 1
                return
            }
            cursor += 1
        }
    }

    private func matchKeyword(_ keyword: String) -> Bool {
        let pattern = Array(keyword.utf8)
        guard cursor + pattern.count <= total else { return false }
        for offset in 0..<pattern.count where bytes[cursor + offset] != pattern[offset] {
            return false
        }
        return true
    }

    private func isDigit(_ byte: UInt8) -> Bool { byte >= 0x30 && byte <= 0x39 }
    private func isAlpha(_ byte: UInt8) -> Bool {
        (byte >= 0x41 && byte <= 0x5A) || (byte >= 0x61 && byte <= 0x7A)
    }
    private func isNameChar(_ byte: UInt8) -> Bool {
        isAlpha(byte) || isDigit(byte) || byte == 0x5F
    }
}
