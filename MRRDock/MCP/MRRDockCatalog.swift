import Foundation

/// Name, instructions and tool schemas of the MRRDock MCP server. Foundation only: the app
/// and the Linux introspection build in glama/ both compile this file.
enum MRRDockCatalog {
    static let serverName = "mrrdock"
    static let instructions = "MRR, ARR, revenue and subscriptions from the revenue platforms connected in MRRDock (Stripe, RevenueCat, Paddle, Lemon Squeezy, Polar, Dodo Payments, Gumroad). Amounts are in the app's display currency. Read-only."

    static let mrr = MCPToolSpec(
        name: "get_mrr",
        description: "Current MRR, ARR, revenue of the last 28 days, active subscriptions and trials, in total and per connected platform, fetched live from the providers. Includes the change against 30 days ago when the history reaches that far.",
        inputSchema: ["type": "object", "properties": [String: Any]()]
    )

    static let history = MCPToolSpec(
        name: "get_mrr_history",
        description: "Daily total MRR recorded by MRRDock, oldest first: one value per day, the last reading of that day.",
        inputSchema: [
            "type": "object",
            "properties": ["days": ["type": "integer", "minimum": 1, "maximum": 730, "default": 90]],
        ]
    )

    static let all = [mrr, history]
}
