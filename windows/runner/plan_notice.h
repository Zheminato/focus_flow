#ifndef RUNNER_PLAN_NOTICE_H_
#define RUNNER_PLAN_NOTICE_H_

#include <windows.h>
#include <shellapi.h>
#include <flutter/encodable_value.h>
#include <flutter/method_channel.h>

class PlanNotice {
 public:
  PlanNotice(HWND host, flutter::BinaryMessenger* messenger);
  ~PlanNotice();
  bool HostMessage(UINT message, WPARAM wparam, LPARAM lparam);
 private:
  bool Show(const flutter::EncodableValue* request);
  void Clear();
  HWND host_;
  bool visible_ = false;
  flutter::EncodableValue target_;
  flutter::MethodChannel<flutter::EncodableValue> channel_;
};
#endif
