#ifndef RUNNER_FOCUSFLOW_MCP_SETTINGS_H_
#define RUNNER_FOCUSFLOW_MCP_SETTINGS_H_

#include <flutter/binary_messenger.h>

// Registers app-internal Windows access to the per-profile MCP preference and
// credentials. This channel is never exposed through the MCP tool registry.
void RegisterFocusFlowMcpSettings(flutter::BinaryMessenger* messenger);

#endif  // RUNNER_FOCUSFLOW_MCP_SETTINGS_H_
