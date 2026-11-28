import Foundation

struct LuCIApplication: Identifiable, Equatable {
    enum Category: String, CaseIterable {
        case services, vpn, network
    }

    let id: String
    let title: String
    let category: Category
    let readOnly: Bool
    let order: Int

    var configurationSuggestion: String? {
        let prefix = category.rawValue + "/"
        guard id.hasPrefix(prefix) else { return nil }
        let name = String(id.dropFirst(prefix.count))
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_-")
        guard !name.isEmpty, name.utf8.count <= 255, name.unicodeScalars.allSatisfy({ allowed.contains($0) }) else { return nil }
        return name
    }

    static func parseMenu(_ data: Data) throws -> [LuCIApplication] {
        let root = try JSONDecoder().decode(MenuNode.self, from: data)
        guard let admin = root.children?["admin"] else { throw RPCError.invalidResponse }
        return Category.allCases.flatMap { category in
            let categoryNode = admin.children?[category.rawValue]
            guard categoryNode?.satisfied != false else { return [LuCIApplication]() }
            return (categoryNode?.children ?? [:]).compactMap { key, node -> LuCIApplication? in
                guard node.satisfied != false, let title = node.title, !title.isEmpty else { return nil }
                return LuCIApplication(id: "\(category.rawValue)/\(key)", title: title, category: category,
                                       readOnly: node.readonly == true, order: node.order ?? 9999)
            }
        }.sorted {
            if $0.order != $1.order { return $0.order < $1.order }
            return $0.title.localizedStandardCompare($1.title) == .orderedAscending
        }
    }
}

private struct MenuNode: Decodable {
    let title: String?
    let order: Int?
    let satisfied: Bool?
    let readonly: Bool?
    let children: [String: MenuNode]?

    enum CodingKeys: String, CodingKey { case title, order, satisfied, readonly, children }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        title = try container.decodeIfPresent(String.self, forKey: .title)
        if let number = try? container.decode(Int.self, forKey: .order) {
            order = number
        } else if let string = try? container.decode(String.self, forKey: .order) {
            order = Int(string)
        } else {
            order = nil
        }
        satisfied = try container.decodeIfPresent(Bool.self, forKey: .satisfied)
        readonly = try container.decodeIfPresent(Bool.self, forKey: .readonly)
        children = try container.decodeIfPresent([String: MenuNode].self, forKey: .children)
    }
}
