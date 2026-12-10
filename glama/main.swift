import Foundation

// Linux build of the MCP server for directories such as Glama, which check that a server
// starts and lists its tools. The data lives in the macOS app, so tool calls point there.
let message = "MRRDock reads revenue data with the API keys stored in its macOS menu bar app and runs only on a Mac. Install it from https://github.com/simonsruggi/MRRDock and run `MRRDock --mcp` on that Mac."
let tools = MRRDockCatalog.all.map { MCPTool($0) { _ in throw MCPToolError(message) } }
MCPServer(name: MRRDockCatalog.serverName, instructions: MRRDockCatalog.instructions, tools: tools).run()
