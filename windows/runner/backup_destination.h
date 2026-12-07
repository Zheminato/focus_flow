#ifndef RUNNER_BACKUP_DESTINATION_H_
#define RUNNER_BACKUP_DESTINATION_H_

#include <flutter/binary_messenger.h>
#include <windows.h>

void RegisterBackupDestination(flutter::BinaryMessenger* messenger, HWND owner);

#endif
