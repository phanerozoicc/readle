/// A labeled action for the action rows of cards and the player pill. Plain data, so no card depends on a feature module.
public struct ReadleAction {
    public let title: String
    public let systemImage: String?
    public let action: () -> Void

    public init(_ title: String, systemImage: String? = nil, action: @escaping () -> Void) {
        self.title = title
        self.systemImage = systemImage
        self.action = action
    }
}
