// SPDX-License-Identifier: Apache-2.0
#include "jobs.h"

#include <algorithm>
#include <chrono>
#include <map>
#include <set>
#include <shared_mutex>
#include <vector>

#include "json.h"

#ifdef _WIN32
#include <process.h>
#include <windows.h>
#else
#include <pthread.h>
#endif

using gd::Var;

// ---- threads --------------------------------------------------------------------------------

namespace {

// std::thread gives 512 KB of stack on macOS and iOS; models are computed on the calling thread.
constexpr size_t kStack = 8 << 20;

#ifdef _WIN32
using Thread = HANDLE;
unsigned __stdcall enter(void *p) {
	std::unique_ptr<std::function<void()>> f((std::function<void()> *)p);
	(*f)();
	return 0;
}
bool spawn(Thread &t, std::function<void()> f) {
	auto *p = new std::function<void()>(std::move(f));
	t = (HANDLE)_beginthreadex(nullptr, kStack, enter, p, STACK_SIZE_PARAM_IS_A_RESERVATION, nullptr);
	if (!t) delete p;
	return t != nullptr;
}
void join(Thread t) {
	WaitForSingleObject(t, INFINITE);
	CloseHandle(t);
}
#else
using Thread = pthread_t;
void *enter(void *p) {
	std::unique_ptr<std::function<void()>> f((std::function<void()> *)p);
	(*f)();
	return nullptr;
}
bool spawn(Thread &t, std::function<void()> f) {
	auto *p = new std::function<void()>(std::move(f));
	pthread_attr_t attr;
	pthread_attr_init(&attr);
	pthread_attr_setstacksize(&attr, kStack);
	int e = pthread_create(&t, &attr, enter, p);
	pthread_attr_destroy(&attr);
	if (e) delete p;
	return e == 0;
}
void join(Thread t) { pthread_join(t, nullptr); }
#endif

// Everything the threads share. Never destroyed: a thread may outlive the extension (see stop()).
struct State {
	std::mutex mutex; // the members down to `queue`
	std::condition_variable idle;
	std::map<uint64_t, Thread> threads;
	std::vector<uint64_t> ended; // threads that only need joining
	size_t live = 0;
	uint64_t next_thread = 0;
	std::map<uint64_t, std::weak_ptr<Job>> running;

	// Held shared by a thread while it uses Godot's API, so that stop() can end that.
	std::shared_mutex gate;
	bool down = true;

	std::mutex queue_mutex;
	std::vector<Event> queue;
	bool scheduled = false;
	GDExtensionObjectPtr dispatcher = nullptr;
};
State &state = *new State;

void dispatch();

struct Dispatcher {};
const gd::Class &dispatcher_class() {
	static const gd::Class &c = *new gd::Class{ "CavDispatcher", "Object", false, false,
		[]() -> void * { return new Dispatcher; }, [](void *p) { delete (Dispatcher *)p; },
		{ { "drain", [](void *, const Var *) { dispatch(); return Var(); }, GDEXTENSION_VARIANT_TYPE_NIL, nullptr, {}, {} } },
		{}, {} };
	return c;
}

void reap() {
	std::vector<Thread> done;
	{
		std::lock_guard lock(state.mutex);
		for (uint64_t id : state.ended) {
			done.push_back(state.threads[id]);
			state.threads.erase(id);
		}
		state.ended.clear();
	}
	for (Thread t : done) join(t);
}

bool launch(std::function<void()> f) {
	reap();
	std::lock_guard lock(state.mutex);
	uint64_t id = ++state.next_thread;
	Thread t;
	if (!spawn(t, [id, f = std::move(f)]() mutable {
				f();
				f = nullptr; // what it held goes before the thread counts as ended
				std::lock_guard lock(state.mutex);
				state.ended.push_back(id);
				state.live--;
				state.idle.notify_all();
			}))
		return false;
	state.threads[id] = t;
	state.live++;
	return true;
}

std::string take_string(char *s) {
	std::string out = s ? s : "";
	if (s) runtime_library().cavs_mesh_free_string(s);
	return out;
}

} // namespace

// ---- the open runtimes ------------------------------------------------------------------------

namespace {
struct Folder { // one entry a data folder in use; absent once its runtime closed
	std::string config;
	std::weak_ptr<Core> core;
};
std::mutex &folders_mutex = *new std::mutex;
std::condition_variable &folders_changed = *new std::condition_variable;
std::map<std::string, Folder> &folders = *new std::map<std::string, Folder>;
} // namespace

struct Core {
	std::string folder;
	CavsMesh *mesh = nullptr;
	std::vector<std::weak_ptr<Session>> holders; // folders_mutex
	~Core() {
		if (mesh) runtime_library().cavs_mesh_close(mesh);
		std::lock_guard lock(folders_mutex);
		folders.erase(folder);
		folders_changed.notify_all();
	}
};

namespace {

using Files = std::vector<std::string>;

/// Runs `f`, which uses Godot's API, unless the engine is going away.
template <class F>
bool with_godot(F f) {
	std::shared_lock gate(state.gate);
	if (state.down) return false;
	f();
	return true;
}

void list_files(const std::string &root, const std::string &sub, Files &out) {
	const std::string dir = sub.empty() ? root : root + "/" + sub;
	Var files = gd::call_static("DirAccess", "get_files_at", 3538744774, GDEXTENSION_VARIANT_TYPE_PACKED_STRING_ARRAY, { Var(dir) });
	for (int64_t i = 0, n = files.size(); i < n; i++) {
		std::string name = files.at(i).str();
		if (name == "LOCK" || name == "in-use") continue; // the locks of whoever prepared it
		out.push_back(sub.empty() ? name : sub + "/" + name);
	}
	Var dirs = gd::call_static("DirAccess", "get_directories_at", 3538744774, GDEXTENSION_VARIANT_TYPE_PACKED_STRING_ARRAY, { Var(dir) });
	for (int64_t i = 0, n = dirs.size(); i < n; i++) {
		std::string name = dirs.at(i).str();
		list_files(root, sub.empty() ? name : sub + "/" + name, out);
	}
}

bool make_dir(const std::string &path) {
	return gd::call_static("DirAccess", "make_dir_recursive_absolute", 166001499, GDEXTENSION_VARIANT_TYPE_INT, { Var(path) }).to_int() == 0;
}
bool has_file(const std::string &path) {
	return gd::call_static("FileAccess", "file_exists", 2323990056, GDEXTENSION_VARIANT_TYPE_BOOL, { Var(path) }).to_bool();
}
bool has_dir(const std::string &path) {
	return gd::call_static("DirAccess", "dir_exists_absolute", 2323990056, GDEXTENSION_VARIANT_TYPE_BOOL, { Var(path) }).to_bool();
}

/// The data folder: on the first run, a copy of the one shipped with the game. Its cache/ has models
/// of the catalog and its source/ the game's own (a CAVS DB repository): each is copied
/// if this machine lacks it, so an update of the game may bring the other. Godot's file API
/// copies it, since that reads the game's .pck and an APK's assets as well as folders.
bool prepare_folders(const Session &s, Job &job, Failure &failure) {
	Files files;
	bool copy = false, nothing = false;
	with_godot([&] {
		if (s.preinstalled.empty()) return;
		const bool cache = !has_dir(s.data_dir + "/cache");
		const bool source = s.catalog_only && !has_file(s.data_dir + "/source/superblock.json");
		if (!cache && !source) return;
		list_files(s.preinstalled, "", files);
		nothing = files.empty();
		files.erase(std::remove_if(files.begin(), files.end(), [&](const std::string &f) {
			return f.compare(0, 7, "source/") == 0 ? !source : !cache;
		}), files.end());
		copy = !files.empty();
	});
	if (nothing) {
		failure = { "MESH-E-NOT-FOUND", "no preinstalled models in " + s.preinstalled + " (in an exported game, add the folder to the export preset's non-resource filter)" };
		return false;
	}
	const std::string partial = s.data_dir + ".partial";
	std::set<std::string> made;
	for (size_t i = 0; i < files.size(); i++) {
		if (job.cancelled) {
			failure = { "MESH-E-CANCELLED", "cancelled" };
			return false;
		}
		bool ok = false;
		with_godot([&] {
			const std::string to = partial + "/" + files[i], dir = to.substr(0, to.find_last_of('/'));
			if (made.insert(dir).second) make_dir(dir);
			ok = gd::call_static("DirAccess", "copy_absolute", 1063198817, GDEXTENSION_VARIANT_TYPE_INT, { Var(s.preinstalled + "/" + files[i]), Var(to), Var((int64_t)-1) }).to_int() == 0;
		});
		if (!ok) {
			failure = { "MESH-E-NO-SPACE", "cannot copy " + files[i] + " of the preinstalled models to " + s.data_dir };
			return false;
		}
		Event e;
		e.kind = Event::Progress;
		e.job = job.id;
		e.text = "{\"phase\":\"preinstall\",\"done\":" + std::to_string(i + 1) + ",\"total\":" + std::to_string(files.size()) + "}";
		jobs::post(std::move(e));
	}
	with_godot([&] {
		// Renamed only when whole, so that a copy cut short starts over.
		if (copy && !has_dir(s.data_dir)) {
			gd::call_static("DirAccess", "rename_absolute", 852856452, GDEXTENSION_VARIANT_TYPE_INT, { Var(partial), Var(s.data_dir) });
		} else if (copy) {
			for (const char *part : { "/cache", "/source" }) {
				if (!has_dir(partial + part)) continue;
				// An empty source/ stands in for none; only an empty folder is removed.
				gd::call_static("DirAccess", "remove_absolute", 166001499, GDEXTENSION_VARIANT_TYPE_INT, { Var(s.data_dir + part) });
				gd::call_static("DirAccess", "rename_absolute", 852856452, GDEXTENSION_VARIANT_TYPE_INT, { Var(partial + part), Var(s.data_dir + part) });
			}
		}
		make_dir(s.catalog_only ? s.source : s.data_dir);
	});
	return true;
}

/// With folders_mutex held: whether a session has the runtime open and is not closing it.
bool in_use(const Core &core) {
	return std::any_of(core.holders.begin(), core.holders.end(), [](const std::weak_ptr<Session> &w) {
		auto s = w.lock();
		return s && !s->closing;
	});
}

std::shared_ptr<Core> open_core(const std::shared_ptr<Session> &session, Job &job, Failure &failure) {
	const Session &s = *session;
	const RuntimeLibrary &lib = runtime_library();
	if (!lib.error.empty()) {
		failure = { "MESH-E-NO-RUNTIME", lib.error };
		return nullptr;
	}
	{
		// Let go only with the mutex free: it may be the last hold, and ~Core takes the mutex.
		std::shared_ptr<Core> open;
		std::unique_lock lock(folders_mutex);
		for (;;) {
			auto at = folders.find(s.data_dir);
			if (at == folders.end()) break;
			open = at->second.core.lock();
			if (open && at->second.config == s.config) {
				auto &h = open->holders;
				h.erase(std::remove_if(h.begin(), h.end(), [](const std::weak_ptr<Session> &w) { return w.expired(); }), h.end());
				h.push_back(session);
				return open;
			}
			if (open && in_use(*open)) {
				failure = { "MESH-E-INVALID", s.data_dir + " is open with other settings: close that CavRuntime first, or use CavRuntime.shared()" };
				return nullptr;
			}
			// Another thread is opening or closing it.
			if (job.cancelled) {
				failure = { "MESH-E-CANCELLED", "cancelled" };
				return nullptr;
			}
			if (open) {
				lock.unlock();
				open.reset();
				lock.lock();
				at = folders.find(s.data_dir);
				if (at == folders.end()) break;
			}
			folders_changed.wait_for(lock, std::chrono::milliseconds(100));
		}
		folders[s.data_dir].config = s.config;
	}
	auto core = std::make_shared<Core>(); // from here on, its destructor clears the entry
	core->folder = s.data_dir;
	if (!prepare_folders(s, job, failure)) return nullptr;
	char *err = nullptr;
	core->mesh = lib.cavs_mesh_open(s.config.c_str(), &err);
	if (!core->mesh) {
		failure = { "", take_string(err) };
		return nullptr;
	}
	std::lock_guard lock(folders_mutex);
	core->holders.push_back(session);
	folders[s.data_dir].core = core;
	folders_changed.notify_all();
	return core;
}

/// {"error": {"message", "code"}} into a Failure that has only the JSON, or nothing.
void explain(Failure &f) {
	if (!f.code.empty()) return;
	Var e = json_parse(f.message);
	Var body = e.is_dict() ? e.get("error") : Var();
	if (body.is_dict()) {
		f.code = body.get("code").str();
		f.message = body.get("message").str();
	}
	if (f.code.empty()) f.code = "MESH-E-UNKNOWN";
	if (f.message.empty()) f.message = "the runtime failed";
}

void finish(const Job &job, std::string json, Failure failure) {
	with_godot([&] {
		Event e;
		e.job = job.id;
		e.failure = std::move(failure);
		if (json.empty()) {
			explain(e.failure);
		} else {
			e.result = json_parse(json);
			e.text = std::move(json);
		}
		// Posted without the gate held twice: post() takes it itself.
		std::lock_guard lock(state.queue_mutex);
		state.queue.push_back(std::move(e));
	});
	jobs::post(Event{ Event::Progress, 0, {}, {}, {} }); // only wakes the main thread
}

} // namespace

// ---- jobs -------------------------------------------------------------------------------------

void jobs::start() {
	gd::register_class(dispatcher_class());
	state.dispatcher = gd::construct(dispatcher_class(), new Dispatcher);
	std::unique_lock gate(state.gate);
	state.down = false;
}

void jobs::stop() {
	{
		std::unique_lock gate(state.gate);
		state.down = true;
	}
	std::unique_lock lock(state.mutex);
	for (auto &[id, weak] : state.running)
		if (auto job = weak.lock()) job->cancelled = true;
	// A call that cannot be stopped (loading a model, a request to the network) may take
	// longer than a player waits for a game to close. The process ends with it.
	const bool ended = state.idle.wait_for(lock, std::chrono::seconds(5), [] { return state.live == 0; });
	lock.unlock();
	if (ended) reap();
	else pin_this_library();
	{
		std::lock_guard queue(state.queue_mutex);
		state.queue.clear();
	}
	gd::api.object_destroy(state.dispatcher);
	state.dispatcher = nullptr;
	gd::unregister_class(dispatcher_class());
}

void jobs::run(std::shared_ptr<Job> job, Work work) {
	{
		std::lock_guard lock(job->session->mutex);
		job->session->jobs++;
	}
	{
		std::lock_guard lock(state.mutex);
		state.running[job->id] = job;
	}
	const bool started = launch([job, work = std::move(work)] {
		Session &s = *job->session;
		Failure failure;
		std::string json;
		{
			std::shared_ptr<Core> core;
			{
				// Held while opening: the session's other jobs wait for the same runtime.
				std::lock_guard lock(s.open_mutex);
				if (!s.core) s.core = open_core(job->session, *job, failure);
				core = s.core;
			}
			if (core) {
				if (job->cancelled) failure = { "MESH-E-CANCELLED", "cancelled" };
				else json = work ? work(core->mesh, *job, failure) : "{\"open\":true}";
			}
		}
		{
			std::lock_guard lock(state.mutex);
			state.running.erase(job->id);
		}
		{
			std::lock_guard lock(s.mutex);
			s.jobs--;
			s.changed.notify_all();
		}
		finish(*job, std::move(json), std::move(failure));
	});
	if (!started) {
		{
			std::lock_guard lock(job->session->mutex);
			job->session->jobs--;
		}
		finish(*job, "", { "MESH-E-INTERNAL", "cannot start a thread" });
	}
}

void jobs::close(std::shared_ptr<Session> session, std::shared_ptr<Job> job) {
	session->closing = true;
	launch([session = std::move(session), job]() mutable {
		{
			std::unique_lock lock(session->mutex);
			session->changed.wait(lock, [&] { return session->jobs == 0; });
		}
		session->core.reset(); // closes the runtime, unless another CavRuntime shares it
		if (job) finish(*job, "{\"closed\":true}", {});
	});
}

// ---- events -----------------------------------------------------------------------------------

void jobs::post(Event e) {
	with_godot([&] {
		std::lock_guard lock(state.queue_mutex);
		if (e.job) {
			// A download reports far more often than a frame is drawn: the last of a phase will do.
			if (e.kind == Event::Progress && !state.queue.empty()) {
				Event &last = state.queue.back();
				size_t same = e.text.find("\"done\"");
				if (last.kind == Event::Progress && last.job == e.job && same != std::string::npos && last.text.compare(0, same, e.text, 0, same) == 0) {
					last.text = std::move(e.text);
					return;
				}
			}
			state.queue.push_back(std::move(e));
		}
		if (state.scheduled || state.queue.empty()) return;
		state.scheduled = true;
		Var::object(state.dispatcher).call("call_deferred", { Var("drain") });
	});
}

namespace {
void (*deliver)(std::vector<Event>) = nullptr;

void dispatch() {
	reap();
	std::vector<Event> events;
	{
		std::lock_guard lock(state.queue_mutex);
		state.scheduled = false;
		events.swap(state.queue);
	}
	deliver(std::move(events));
}
} // namespace

void jobs::on_events(void (*f)(std::vector<Event>)) { deliver = f; }

int jobs::callback(const char *json, void *p) {
	Job &job = *(Job *)p;
	if (job.cancelled) return 0;
	Event e;
	e.kind = Event::Progress;
	e.job = job.id;
	e.text = json ? json : "";
	post(std::move(e));
	return 1;
}

int jobs::text_callback(const char *text, void *p) {
	Job &job = *(Job *)p;
	if (job.cancelled) return 0;
	job.tail += text ? text : "";
	// Up to the last whole character.
	size_t end = job.tail.size(), lead = end;
	while (lead > 0 && end - lead < 4 && ((uint8_t)job.tail[lead - 1] & 0xC0) == 0x80) lead--;
	if (lead > 0) {
		const uint8_t c = (uint8_t)job.tail[lead - 1];
		const size_t need = c >= 0xF0 ? 4 : c >= 0xE0 ? 3 : c >= 0xC0 ? 2 : 1;
		if (need > 1 && end - (lead - 1) < need) end = lead - 1;
	}
	if (!end) return 1;
	Event e;
	e.kind = Event::Text;
	e.job = job.id;
	e.text = job.tail.substr(0, end);
	job.tail.erase(0, end);
	post(std::move(e));
	return 1;
}
