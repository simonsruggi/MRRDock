# Linux image for MCP directories (Glama): the server starts and answers introspection with
# the same tool definitions the app ships. Real tool calls need the macOS app: see README.
FROM swift:6.0-jammy AS build
WORKDIR /src
COPY MRRDock/MCP/MCPServer.swift MRRDock/MCP/MRRDockCatalog.swift glama/main.swift ./
RUN swiftc -O MCPServer.swift MRRDockCatalog.swift main.swift -o /mrrdock-mcp

FROM swift:6.0-jammy-slim
COPY --from=build /mrrdock-mcp /usr/local/bin/mrrdock-mcp
ENTRYPOINT ["/usr/local/bin/mrrdock-mcp"]
