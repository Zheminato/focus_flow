# Local FocusFlow MCP

Configure the token and launch FocusFlow as described in [the user guide](../../docs/USAGE.md#mcp).
Set FOCUSFLOW_MCP_TOKEN_FILE to the absolute path of the matching token file
in the trusted client's environment (not in a public config). Local HTTP
clients use the Bearer authorization header and the port/path defined in
lib/features/mcp/local_task_mcp.dart.

For clients using stdio, start dart run tool/mcp/focusflow_stdio.dart in the
source project after resolving dependencies. It bridges JSON-RPC over stdin
and stdout to the local server. Inspect tools/list for the available methods.
Export requires local confirmation; restore is available only from the GUI.
