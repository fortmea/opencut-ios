import Foundation

/// A colour look-up table read from an Adobe/Resolve `.cube` file. Pure: parsing and resampling
/// only; Core Image applies the result.
struct CubeLUT: Sendable, Equatable {
    var title: String?
    /// Grid size: points per axis for a 3D table, entries for a 1D table.
    var size: Int
    var is3D: Bool
    var domainMin: [Float] = [0, 0, 0]
    var domainMax: [Float] = [1, 1, 1]
    /// RGB triples. 3D: red varies fastest, then green, then blue (the order Core Image expects).
    var values: [Float]

    static let maxSize3D = 65
    static let maxSize1D = 65536
    /// Grid size used when a 1D table is expanded to a 3D one.
    static let expandedSize = 33

    enum ParseError: Error, Equatable, LocalizedError {
        case empty
        case missingSize
        case invalidSize(Int)
        case wrongCount(expected: Int, found: Int)
        case invalidNumber(line: Int)

        var errorDescription: String? {
            switch self {
            case .empty: "O arquivo .cube está vazio."
            case .missingSize: "O arquivo .cube não tem o tamanho da tabela."
            case .invalidSize: "O tamanho da tabela .cube não é suportado."
            case .wrongCount: "O arquivo .cube está incompleto."
            case .invalidNumber: "O arquivo .cube tem um número inválido."
            }
        }
    }

    static func parse(_ text: String) throws -> CubeLUT {
        var title: String?
        var size1D: Int?
        var size3D: Int?
        var domainMin: [Float] = [0, 0, 0]
        var domainMax: [Float] = [1, 1, 1]
        var values: [Float] = []
        var sawContent = false

        let lines = text.split(whereSeparator: \.isNewline)
        for (number, raw) in lines.enumerated() {
            var line = Substring(raw)
            if let hash = line.firstIndex(of: "#") { line = line[line.startIndex ..< hash] }
            line = line.drop { $0.isWhitespace || $0 == "\u{FEFF}" }
            guard !line.isEmpty else { continue }
            sawContent = true
            let parts = line.split(whereSeparator: { $0 == " " || $0 == "\t" }).map(String.init)
            guard let keyword = parts.first else { continue }
            switch keyword.uppercased() {
            case "TITLE":
                let rest = line.dropFirst(keyword.count).trimmingCharacters(in: .whitespaces)
                title = rest.trimmingCharacters(in: CharacterSet(charactersIn: "\""))
            case "LUT_1D_SIZE":
                guard parts.count > 1, let n = Int(parts[1]) else { throw ParseError.invalidNumber(line: number + 1) }
                size1D = n
            case "LUT_3D_SIZE":
                guard parts.count > 1, let n = Int(parts[1]) else { throw ParseError.invalidNumber(line: number + 1) }
                size3D = n
            case "DOMAIN_MIN", "DOMAIN_MAX":
                guard parts.count >= 4, let a = Float(parts[1]), let b = Float(parts[2]), let c = Float(parts[3]) else {
                    throw ParseError.invalidNumber(line: number + 1)
                }
                if keyword.uppercased() == "DOMAIN_MIN" { domainMin = [a, b, c] } else { domainMax = [a, b, c] }
            case "LUT_1D_INPUT_RANGE", "LUT_3D_INPUT_RANGE":
                guard parts.count >= 3, let a = Float(parts[1]), let b = Float(parts[2]) else {
                    throw ParseError.invalidNumber(line: number + 1)
                }
                domainMin = [a, a, a]
                domainMax = [b, b, b]
            default:
                guard parts.count >= 3, let r = Float(parts[0]), let g = Float(parts[1]), let b = Float(parts[2]),
                      r.isFinite, g.isFinite, b.isFinite
                else { throw ParseError.invalidNumber(line: number + 1) }
                values += [r, g, b]
            }
        }
        guard sawContent else { throw ParseError.empty }

        let is3D: Bool
        let size: Int
        if let n = size3D {
            guard (2 ... maxSize3D).contains(n) else { throw ParseError.invalidSize(n) }
            is3D = true
            size = n
        } else if let n = size1D {
            guard (2 ... maxSize1D).contains(n) else { throw ParseError.invalidSize(n) }
            is3D = false
            size = n
        } else {
            throw ParseError.missingSize
        }
        let entries = is3D ? size * size * size : size
        guard values.count == entries * 3 else { throw ParseError.wrongCount(expected: entries, found: values.count / 3) }
        for axis in 0 ..< 3 where !(domainMax[axis] > domainMin[axis]) { throw ParseError.invalidSize(0) }
        return CubeLUT(title: title, size: size, is3D: is3D, domainMin: domainMin, domainMax: domainMax, values: values)
    }

    /// Edge length of the cube handed to Core Image.
    var cubeSize: Int { is3D ? size : Self.expandedSize }

    private func normalised(_ value: Float, axis: Int) -> Float {
        min(1, max(0, (value - domainMin[axis]) / (domainMax[axis] - domainMin[axis])))
    }

    /// One channel of a 1D table at `t` in 0...1, linearly interpolated.
    private func sample1D(_ t: Float, channel: Int) -> Float {
        let position = min(1, max(0, t)) * Float(size - 1)
        let low = Int(position.rounded(.down))
        let high = min(size - 1, low + 1)
        let fraction = position - Float(low)
        let a = values[low * 3 + channel]
        let b = values[high * 3 + channel]
        return normalised(a + (b - a) * fraction, axis: channel)
    }

    /// RGBA float data (alpha 1) in the layout of `CIColorCubeWithColorSpace`. A 1D table is
    /// expanded by sampling it per channel. Output values are mapped from the file's domain to 0...1.
    func cubeData() -> Data {
        let n = cubeSize
        var out = [Float](repeating: 1, count: n * n * n * 4)
        if is3D {
            for i in 0 ..< n * n * n {
                for c in 0 ..< 3 { out[i * 4 + c] = normalised(values[i * 3 + c], axis: c) }
            }
        } else {
            var index = 0
            for b in 0 ..< n {
                for g in 0 ..< n {
                    for r in 0 ..< n {
                        out[index * 4] = sample1D(Float(r) / Float(n - 1), channel: 0)
                        out[index * 4 + 1] = sample1D(Float(g) / Float(n - 1), channel: 1)
                        out[index * 4 + 2] = sample1D(Float(b) / Float(n - 1), channel: 2)
                        index += 1
                    }
                }
            }
        }
        return out.withUnsafeBufferPointer { Data(buffer: $0) }
    }
}

/// A look imported by the user, stored in the project's media folder.
struct ImportedLUT: Codable, Sendable, Hashable, Identifiable {
    /// File name inside the project's media folder.
    var id: String
    var name: String

    /// Prefix of a `FilterSetting.id` that refers to an imported look.
    static let filterPrefix = "lut:"
    var filterID: String { Self.filterPrefix + id }

    static func fileName(of filterID: String) -> String? {
        filterID.hasPrefix(filterPrefix) ? String(filterID.dropFirst(filterPrefix.count)) : nil
    }
}

// MARK: - Managing imported looks

extension Project {
    /// Removes an imported look and takes it off every clip that used it (main track and overlays).
    /// The file stays on disk until the unused-media cleanup, so undo can bring the look back.
    mutating func removeLUT(_ id: String) {
        let filterID = ImportedLUT.filterPrefix + id
        luts = luts?.filter { $0.id != id }
        if luts?.isEmpty == true { luts = nil }
        for index in clips.indices where clips[index].filter?.id == filterID { clips[index].filter = nil }
        for index in overlays.indices {
            if var clip = overlays[index].clip, clip.filter?.id == filterID {
                clip.filter = nil
                overlays[index].clip = clip
            }
        }
    }

    /// Adds looks that are not in the project yet (same id means the same file, so no duplicates).
    mutating func registerLUTs(_ more: [ImportedLUT]) {
        var list = luts ?? []
        for lut in more where !list.contains(where: { $0.id == lut.id }) { list.append(lut) }
        luts = list.isEmpty ? nil : list
    }
}

extension ClipboardContent {
    /// Ids (file names) of the imported looks the content's clip uses.
    var lutIDs: [String] {
        let clip: Clip? = switch self {
        case .clip(let clip): clip
        case .overlay(let item): item.clip
        case .audio: nil
        }
        return clip?.filter.flatMap { ImportedLUT.fileName(of: $0.id) }.map { [$0] } ?? []
    }
}
