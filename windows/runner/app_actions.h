#ifndef RUNNER_APP_ACTIONS_H_
#define RUNNER_APP_ACTIONS_H_

#include <map>
#include <optional>
#include <string>
#include <vector>

// Same ID as the installer's Start Menu shortcut (windows/installer), so the
// taskbar groups the window with its pinned shortcut.
inline constexpr wchar_t kAppUserModelId[] = L"com.zarz.mornye";

// Passed by the uninstaller, which cannot remove the Jump List itself.
inline constexpr char kRemoveJumpListArgument[] = "--remove-jump-list";

// Whether |id| is one of AppAction's (lib/services/app_actions.dart).
bool IsAppAction(const std::string& id);

// Whether the action opens a page, so the window has to come forward.
bool AppActionOpensPage(const std::string& id);

// The action a Jump List task starts the program with. Only when it is the
// sole argument: a web link is the first one, whatever it carries.
std::optional<std::string> AppActionArgument(
    const std::vector<std::string>& arguments);

// Lists the actions as tasks in the Jump List, under |titles| by id. COM
// must be initialized, also for removing the list.
void PublishJumpList(const std::map<std::string, std::wstring>& titles);
void RemoveJumpList();

#endif  // RUNNER_APP_ACTIONS_H_
