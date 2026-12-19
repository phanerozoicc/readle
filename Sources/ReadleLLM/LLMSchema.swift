/// A JSON Schema node, limited to what OpenAI-compatible servers accept for structured output.
/// Every object is strict: all of its properties are required and additional properties are forbidden.
public struct LLMSchema: Sendable, Equatable {
    private indirect enum Kind: Sendable, Equatable {
        case string, integer, boolean
        case enumeration([String])
        case array(LLMSchema)
        case object([String: LLMSchema])
    }

    private let kind: Kind
    private let isNullable: Bool
    private let description: String?

    private init(_ kind: Kind, isNullable: Bool = false, description: String? = nil) {
        self.kind = kind
        self.isNullable = isNullable
        self.description = description
    }

    public static let string = LLMSchema(.string)
    public static let integer = LLMSchema(.integer)
    public static let boolean = LLMSchema(.boolean)

    /// A string that must be one of `values`.
    public static func enumeration(_ values: [String]) -> LLMSchema {
        LLMSchema(.enumeration(values))
    }

    public static func array(of item: LLMSchema) -> LLMSchema {
        LLMSchema(.array(item))
    }

    public static func object(_ properties: [String: LLMSchema]) -> LLMSchema {
        LLMSchema(.object(properties))
    }

    /// The same value, or JSON `null`.
    public func nullable() -> LLMSchema {
        LLMSchema(kind, isNullable: true, description: description)
    }

    public func described(_ text: String) -> LLMSchema {
        LLMSchema(kind, isNullable: isNullable, description: text)
    }
}

extension RawRepresentable where RawValue == String, Self: CaseIterable {
    /// A schema that accepts exactly the cases of this enum, so the wire values and the Swift cases cannot drift.
    public static var caseSchema: LLMSchema {
        .enumeration(allCases.map(\.rawValue))
    }
}

/// The named root schema a request attaches as its `json_schema` response format.
public struct LLMOutputSchema: Sendable, Equatable {
    public var name: String
    public var structure: LLMSchema

    /// - Parameter name: Letters, digits, hyphens, and underscores only.
    public init(name: String, structure: LLMSchema) {
        self.name = name
        self.structure = structure
    }
}

extension LLMSchema: Encodable {
    private enum CodingKeys: String, CodingKey {
        case type, description
        case values = "enum"
        case items, properties, required, additionalProperties
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        if isNullable {
            try container.encode([baseType, "null"], forKey: .type)
        } else {
            try container.encode(baseType, forKey: .type)
        }
        try container.encodeIfPresent(description, forKey: .description)
        switch kind {
        case .string, .integer, .boolean:
            break
        case .enumeration(let values):
            try container.encode(values, forKey: .values)
        case .array(let item):
            try container.encode(item, forKey: .items)
        case .object(let properties):
            try container.encode(properties, forKey: .properties)
            try container.encode(properties.keys.sorted(), forKey: .required)
            try container.encode(false, forKey: .additionalProperties)
        }
    }

    private var baseType: String {
        switch kind {
        case .string, .enumeration: "string"
        case .integer: "integer"
        case .boolean: "boolean"
        case .array: "array"
        case .object: "object"
        }
    }
}

extension LLMOutputSchema: Encodable {
    private enum CodingKeys: String, CodingKey {
        case name, strict, schema
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(name, forKey: .name)
        try container.encode(true, forKey: .strict)
        try container.encode(structure, forKey: .schema)
    }
}
