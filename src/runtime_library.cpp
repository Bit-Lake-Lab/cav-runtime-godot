// SPDX-License-Identifier: Apache-2.0
#include "runtime_library.h"

#include <cstdlib>
#include <mutex>

#ifdef _WIN32
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#else
#include <dlfcn.h>
#endif

namespace {

RuntimeLibrary &lib = *new RuntimeLibrary;

#ifdef CAV_RUNTIME_LINKED // iOS: the runtime is a static library inside this one

void load() {
#define X(name) lib.name = &::name;
	CAV_RUNTIME_FUNCTIONS(X)
#ifdef CAV_RUNTIME_HAS_DECIDE
	X(cavs_mesh_decide)
#endif
#undef X
}

#else

#ifdef _WIN32
constexpr const char *kLibrary = "mesh_ffi.dll";

std::wstring wide(const std::string &s) {
	std::wstring w((size_t)MultiByteToWideChar(CP_UTF8, 0, s.data(), (int)s.size(), nullptr, 0), L'\0');
	MultiByteToWideChar(CP_UTF8, 0, s.data(), (int)s.size(), w.data(), (int)w.size());
	return w;
}
std::string narrow(const std::wstring &w) {
	std::string s((size_t)WideCharToMultiByte(CP_UTF8, 0, w.data(), (int)w.size(), nullptr, 0, nullptr, nullptr), '\0');
	WideCharToMultiByte(CP_UTF8, 0, w.data(), (int)w.size(), s.data(), (int)s.size(), nullptr, nullptr);
	return s;
}
std::string env(const char *name) {
	const wchar_t *v = _wgetenv(wide(name).c_str());
	return v ? narrow(v) : std::string();
}
std::string this_folder() {
	HMODULE self = nullptr;
	GetModuleHandleExW(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS | GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT, (LPCWSTR)(void *)&this_folder, &self);
	std::wstring path(32768, L'\0');
	path.resize(GetModuleFileNameW(self, path.data(), (DWORD)path.size()));
	std::string s = narrow(path);
	return s.substr(0, s.find_last_of("\\/") + 1);
}
void *open(const std::string &path, std::string &why) {
	HMODULE m = LoadLibraryExW(wide(path).c_str(), nullptr, LOAD_WITH_ALTERED_SEARCH_PATH);
	if (!m) why = path + ": error " + std::to_string(GetLastError());
	return (void *)m;
}
void *symbol(void *m, const char *name) { return (void *)GetProcAddress((HMODULE)m, name); }
#else
#ifdef __APPLE__
constexpr const char *kLibrary = "libmesh_ffi.dylib";
#else
constexpr const char *kLibrary = "libmesh_ffi.so";
#endif

std::string env(const char *name) {
	const char *v = getenv(name);
	return v ? v : "";
}
std::string this_folder() {
	Dl_info info{};
	if (!dladdr((void *)&this_folder, &info) || !info.dli_fname) return {};
	std::string s = info.dli_fname;
	return s.substr(0, s.find_last_of('/') + 1);
}
void *open(const std::string &path, std::string &why) {
	void *m = dlopen(path.c_str(), RTLD_NOW | RTLD_LOCAL);
	if (!m) why = dlerror();
	return m;
}
void *symbol(void *m, const char *name) { return dlsym(m, name); }
#endif

void load() {
	std::string why;
	void *m = nullptr;
	if (std::string named = env("CAV_RUNTIME_LIBRARY"); !named.empty()) {
		m = open(named, why);
	} else {
		m = open(this_folder() + kLibrary, why);
#ifdef __ANDROID__
		// In an APK that does not unpack its libraries there is no folder: the linker finds it.
		if (!m) m = open(kLibrary, why);
#endif
	}
	if (!m) {
		lib.error = "cannot load the CAV Runtime library for this platform: " + why;
		return;
	}
#define X(name)                                                     \
	lib.name = (decltype(lib.name))symbol(m, #name);                  \
	if (!lib.name) lib.error = "the CAV Runtime library has no " #name;
	CAV_RUNTIME_FUNCTIONS(X)
#undef X
	lib.cavs_mesh_decide = (decltype(lib.cavs_mesh_decide))symbol(m, "cavs_mesh_decide");
}

#endif

} // namespace

const RuntimeLibrary &runtime_library() {
	static std::once_flag once;
	std::call_once(once, load);
	return lib;
}

void pin_this_library() {
#ifdef _WIN32
	HMODULE self = nullptr;
	GetModuleHandleExW(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS | GET_MODULE_HANDLE_EX_FLAG_PIN, (LPCWSTR)(void *)&pin_this_library, &self);
#else
	Dl_info info{};
	if (dladdr((void *)&pin_this_library, &info) && info.dli_fname) dlopen(info.dli_fname, RTLD_NOW | RTLD_NODELETE);
#endif
}
