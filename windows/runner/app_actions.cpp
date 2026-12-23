#include "app_actions.h"

#include <objbase.h>
#include <propsys.h>
#include <shlobj.h>
#include <shobjidl.h>
#include <windows.h>
#include <wrl/client.h>

namespace {

using Microsoft::WRL::ComPtr;

constexpr const char* kAppActions[] = {"shuffle", "loved", "recognize",
                                       "search"};
constexpr char kActionPrefix[] = "--action=";

// System.Title, the name a task shows.
constexpr PROPERTYKEY kTitleKey = {
    {0xF29F85E0,
     0x4FF9,
     0x1068,
     {0xAB, 0x91, 0x08, 0x00, 0x2B, 0x27, 0xB3, 0xD9}},
    2};

bool AddTask(IObjectCollection* tasks, const wchar_t* executable,
             const std::string& id, const std::wstring& title) {
  const std::string action = kActionPrefix + id;
  const std::wstring arguments(action.begin(), action.end());
  ComPtr<IShellLinkW> link;
  if (FAILED(::CoCreateInstance(CLSID_ShellLink, nullptr, CLSCTX_INPROC_SERVER,
                                IID_PPV_ARGS(&link))) ||
      FAILED(link->SetPath(executable)) ||
      FAILED(link->SetArguments(arguments.c_str())) ||
      FAILED(link->SetIconLocation(executable, 0))) {
    return false;
  }
  ComPtr<IPropertyStore> properties;
  if (FAILED(link.As(&properties))) return false;
  // The store copies the text, so there is nothing to clear.
  PROPVARIANT value = {};
  value.vt = VT_LPWSTR;
  value.pwszVal = const_cast<wchar_t*>(title.c_str());
  return SUCCEEDED(properties->SetValue(kTitleKey, value)) &&
         SUCCEEDED(properties->Commit()) &&
         SUCCEEDED(tasks->AddObject(link.Get()));
}

}  // namespace

bool IsAppAction(const std::string& id) {
  for (const char* action : kAppActions) {
    if (id == action) return true;
  }
  return false;
}

bool AppActionOpensPage(const std::string& id) {
  return id == "search" || id == "recognize";
}

std::optional<std::string> AppActionArgument(
    const std::vector<std::string>& arguments) {
  if (arguments.size() != 1 || arguments[0].rfind(kActionPrefix, 0) != 0) {
    return std::nullopt;
  }
  std::string id = arguments[0].substr(sizeof(kActionPrefix) - 1);
  if (!IsAppAction(id)) return std::nullopt;
  return id;
}

void PublishJumpList(const std::map<std::string, std::wstring>& titles) {
  wchar_t executable[MAX_PATH];
  const DWORD length = ::GetModuleFileNameW(nullptr, executable, MAX_PATH);
  if (length == 0 || length == MAX_PATH) return;
  ComPtr<ICustomDestinationList> list;
  ComPtr<IObjectCollection> tasks;
  if (FAILED(::CoCreateInstance(CLSID_DestinationList, nullptr,
                                CLSCTX_INPROC_SERVER, IID_PPV_ARGS(&list))) ||
      FAILED(::CoCreateInstance(CLSID_EnumerableObjectCollection, nullptr,
                                CLSCTX_INPROC_SERVER, IID_PPV_ARGS(&tasks))) ||
      FAILED(list->SetAppID(kAppUserModelId))) {
    return;
  }
  UINT slots = 0;
  ComPtr<IObjectArray> removed;
  if (FAILED(list->BeginList(&slots, IID_PPV_ARGS(&removed)))) return;
  bool added = false;
  for (const char* action : kAppActions) {
    const auto title = titles.find(action);
    if (title == titles.end() || title->second.empty()) continue;
    added |= AddTask(tasks.Get(), executable, action, title->second);
  }
  if (!added || FAILED(list->AddUserTasks(tasks.Get()))) {
    list->AbortList();
    return;
  }
  // A list of its own loses the recent files unless it asks for them. This
  // fails when the person turned them off, which is fine.
  list->AppendKnownCategory(KDC_RECENT);
  list->CommitList();
}

void RemoveJumpList() {
  ComPtr<ICustomDestinationList> list;
  if (SUCCEEDED(::CoCreateInstance(CLSID_DestinationList, nullptr,
                                   CLSCTX_INPROC_SERVER,
                                   IID_PPV_ARGS(&list)))) {
    list->DeleteList(kAppUserModelId);
  }
}
