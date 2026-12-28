// CavRuntime and CavTask, the classes scripts see. Their documentation is in doc_classes/.
//
// SPDX-License-Identifier: Apache-2.0
#include <map>
#include <memory>

#include "doc_data.gen.h"
#include "jobs.h"
#include "json.h"

using gd::Var;

namespace {

constexpr auto NIL = GDEXTENSION_VARIANT_TYPE_NIL;
constexpr auto BOOL = GDEXTENSION_VARIANT_TYPE_BOOL;
constexpr auto FLOAT = GDEXTENSION_VARIANT_TYPE_FLOAT;
constexpr auto STRING = GDEXTENSION_VARIANT_TYPE_STRING;
constexpr auto DICT = GDEXTENSION_VARIANT_TYPE_DICTIONARY;
constexpr auto ARRAY = GDEXTENSION_VARIANT_TYPE_ARRAY;
constexpr auto OBJECT = GDEXTENSION_VARIANT_TYPE_OBJECT;
constexpr auto BYTES = GDEXTENSION_VARIANT_TYPE_PACKED_BYTE_ARRAY;
constexpr auto STRINGS = GDEXTENSION_VARIANT_TYPE_PACKED_STRING_ARRAY;

constexpr const char *kCatalog = "https://cavchat-api.bitlakelab.com/v1/models/catalog";

// ---- CavTask ----------------------------------------------------------------------------------

enum class Kind { Plain, Ensure, Chat };

struct Task {
	Kind kind = Kind::Plain;
	std::shared_ptr<Job> job;
	std::string model;
	bool done = false, cancelled = false;
	Failure failure;
	Var result;
	std::string json, text;
};

/// The tasks under way, by job id, each held by the Var so that it lives until it finishes.
struct Running {
	Var object;
	Task *task;
};
std::map<uint64_t, Running> &running = *new std::map<uint64_t, Running>;

Task &task(void *p) { return *(Task *)p; }

/// result.choices[0].message, or nil.
Var message_of(const Var &result) {
	Var choices = result.is_dict() ? result.get("choices") : Var();
	if (!choices.is(ARRAY) || !choices.size()) return Var();
	Var m = choices.at(0).get("message");
	return m.is_dict() ? m : Var();
}

Var task_cancel(void *p, const Var *) {
	Task &t = task(p);
	if (t.done || t.job->cancelled.exchange(true)) return Var();
	if (!t.job->stoppable) {
		// The call ends when it ends; nobody hears of it.
		Event e;
		e.job = t.job->id;
		e.failure = { "MESH-E-CANCELLED", "cancelled" };
		jobs::post(std::move(e));
	}
	return Var();
}

Var task_tool_calls(void *p, const Var *) {
	Var out = Var::array(), message = message_of(task(p).result);
	Var calls = message.is_dict() ? message.get("tool_calls") : Var();
	if (!calls.is(ARRAY)) return out;
	const int64_t n = calls.size();
	out = Var::array(n);
	for (int64_t i = 0; i < n; i++) {
		Var call = calls.at(i), fn = call.get("function"), one = Var::dict();
		Var args = json_parse(fn.get("arguments").str());
		one.set("id", call.get("id"));
		one.set("name", fn.get("name"));
		one.set("arguments", args.is_dict() ? args : Var::dict());
		out.set_at(i, one);
	}
	return out;
}

Var task_embeddings(void *p, const Var *) {
	const Var &r = task(p).result;
	Var data = r.is_dict() ? r.get("data") : Var();
	if (!data.is(ARRAY)) return Var::array();
	const int64_t n = data.size();
	Var out = Var::array(n);
	for (int64_t i = 0; i < n; i++) {
		Var e = data.at(i).get("embedding");
		std::vector<float> v((size_t)(e.is(ARRAY) ? e.size() : 0));
		for (size_t k = 0; k < v.size(); k++) v[k] = (float)e.at((int64_t)k).to_float();
		out.set_at(i, Var::floats(v));
	}
	return out;
}

Var task_audio(void *p, const Var *) {
	const Var &r = task(p).result;
	Var audio = r.is_dict() ? r.get("audio") : Var();
	std::string wav = audio.is_dict() ? base64_decode(audio.get("data").str()) : std::string();
	return Var::bytes(wav.data(), wav.size());
}

const gd::Class &task_class() {
	static const gd::Class &c = *new gd::Class{ "CavTask", "RefCounted", true, true,
		[]() -> void * { return new Task; }, [](void *p) { delete (Task *)p; },
		{
				{ "cancel", task_cancel, NIL, nullptr, {}, {} },
				{ "is_done", [](void *p, const Var *) { return Var(task(p).done); }, BOOL, nullptr, {}, {} },
				{ "is_ok", [](void *p, const Var *) { return Var(task(p).done && task(p).failure.code.empty()); }, BOOL, nullptr, {}, {} },
				{ "is_cancelled", [](void *p, const Var *) { return Var(task(p).cancelled); }, BOOL, nullptr, {}, {} },
				{ "get_model", [](void *p, const Var *) { return Var(task(p).model); }, STRING, nullptr, {}, {} },
				{ "get_error_code", [](void *p, const Var *) { return Var(task(p).failure.code); }, STRING, nullptr, {}, {} },
				{ "get_error_message", [](void *p, const Var *) { return Var(task(p).failure.message); }, STRING, nullptr, {}, {} },
				{ "get_result", [](void *p, const Var *) { return task(p).result.is_dict() ? task(p).result : Var::dict(); }, DICT, nullptr, {}, {} },
				{ "get_json", [](void *p, const Var *) { return Var(task(p).json); }, STRING, nullptr, {}, {} },
				{ "get_text", [](void *p, const Var *) { return Var(task(p).text); }, STRING, nullptr, {}, {} },
				{ "get_answers", [](void *p, const Var *) {
						Var a = task(p).result.is_dict() ? task(p).result.get("answers") : Var();
						return a.is_dict() ? a : Var::dict();
					}, DICT, nullptr, {}, {} },
				{ "get_tool_calls", task_tool_calls, ARRAY, nullptr, {}, {} },
				{ "get_embeddings", task_embeddings, ARRAY, nullptr, {}, {} },
				{ "get_audio", task_audio, BYTES, nullptr, {}, {} },
		},
		{
				{ "model", STRING, nullptr, "get_model" },
				{ "error_code", STRING, nullptr, "get_error_code" },
				{ "error_message", STRING, nullptr, "get_error_message" },
				{ "result", DICT, nullptr, "get_result" },
				{ "json", STRING, nullptr, "get_json" },
				{ "text", STRING, nullptr, "get_text" },
				{ "answers", DICT, nullptr, "get_answers" },
				{ "tool_calls", ARRAY, nullptr, "get_tool_calls" },
				{ "embeddings", ARRAY, nullptr, "get_embeddings" },
				{ "audio", BYTES, nullptr, "get_audio" },
		},
		{
				{ "progress", { { "event", DICT } } },
				{ "text_received", { { "piece", STRING } } },
				{ "finished", { { "task", OBJECT } }, "CavTask" },
		} };
	return c;
}

void deliver(Event &e) {
	auto at = running.find(e.job);
	if (at == running.end()) return; // cancelled, and its call has only now ended
	Var object = at->second.object;
	Task &t = *at->second.task;
	if (e.kind == Event::Progress) {
		object.call("emit_signal", { Var("progress"), json_parse(e.text) });
		return;
	}
	if (e.kind == Event::Text) {
		t.text += e.text;
		object.call("emit_signal", { Var("text_received"), Var(e.text) });
		return;
	}
	running.erase(at);
	t.done = true;
	t.failure = std::move(e.failure);
	t.result = std::move(e.result);
	t.json = std::move(e.text);
	if (t.failure.code == "MESH-E-NOT-FOUND" && t.job->session->catalog_only && !t.model.empty())
		t.failure.message = "'" + t.model + (t.kind == Kind::Ensure ? "' is not in the catalog" : "' is not loaded: ensure() it first");
	t.cancelled = t.failure.code == "MESH-E-CANCELLED";
	if (t.result.is_dict()) {
		Var message = message_of(t.result), text = message.is_dict() ? message.get("content") : t.result.get("text");
		if (text.is_text()) t.text = text.str();
		if (message.is_dict()) t.cancelled = t.result.get("choices").at(0).get("finish_reason").str() == "cancelled";
	}
	object.call("emit_signal", { Var("finished"), object });
	// Its signals are over. A handler that captured the task would keep it alive for ever.
	for (const char *signal : { "progress", "text_received", "finished" }) {
		Var connections = object.call("get_signal_connection_list", { Var(signal) });
		for (int64_t i = 0, n = connections.size(); i < n; i++)
			object.call("disconnect", { Var(signal), connections.at(i).get("callable") });
	}
}

/// A new task for `job`, listed as running.
Var new_task(std::shared_ptr<Session> session, const std::string &model, Kind kind, std::shared_ptr<Job> &job) {
	static uint64_t ids = 0;
	auto *t = new Task;
	t->model = model;
	t->job = std::make_shared<Job>();
	t->job->id = ++ids;
	t->job->session = session;
	t->kind = kind;
	t->job->stoppable = kind != Kind::Plain;
	Var object = Var::object(gd::construct(task_class(), t));
	running[t->job->id] = { object, t };
	job = t->job;
	return object;
}

/// A new task, running `work` in `session`.
Var start(std::shared_ptr<Session> session, const std::string &model, Kind kind, Work work) {
	std::shared_ptr<Job> job;
	Var object = new_task(std::move(session), model, kind, job);
	jobs::run(job, std::move(work));
	return object;
}

// ---- CavRuntime -------------------------------------------------------------------------------

struct Runtime {
	std::string data_dir = "user://cav_runtime", catalog = kCatalog, source, token, gateway, gateway_token, preinstalled;
	Var requires_ = Var::empty(STRINGS);
	std::shared_ptr<Session> session; // from the first call to close()
};

Runtime &runtime(void *p) { return *(Runtime *)p; }

/// user:// and res:// as folders of this machine; anything else as it is.
std::string real_path(const std::string &path) {
	if (path.compare(0, 7, "user://") != 0 && path.compare(0, 6, "res://") != 0) return path;
	gd::Name name("ProjectSettings");
	std::string s = Var::object(gd::api.global_get_singleton(name.ptr())).call("globalize_path", { Var(path) }).str();
	while (s.size() > 1 && s.back() == '/') s.pop_back();
	return s;
}

std::shared_ptr<Session> session_of(Runtime &r) {
	if (r.session) return r.session;
	auto s = std::make_shared<Session>();
	s->data_dir = real_path(r.data_dir);
	// The runtime needs a CAVS DB source; with none, an empty folder stands in and models come
	// from the catalog alone.
	s->catalog_only = r.source.empty();
	s->source = s->catalog_only ? s->data_dir + "/source" : real_path(r.source);
	s->preinstalled = r.preinstalled;
	Var c = Var::dict();
	c.set("data_dir", s->data_dir);
	c.set("source", s->source);
	if (!r.catalog.empty()) c.set("catalog", real_path(r.catalog));
	if (!r.token.empty()) c.set("cavs_token", r.token);
	if (r.requires_.size()) c.set("requires", r.requires_);
	if (!r.gateway.empty()) c.set("gateway", r.gateway);
	if (!r.gateway_token.empty()) c.set("gateway_token", r.gateway_token);
	s->config = json_text(c);
	return r.session = s;
}

std::string checked(char *result, char *err, Failure &f) {
	const RuntimeLibrary &lib = runtime_library();
	std::string out = result ? result : "", why = err ? err : "";
	lib.cavs_mesh_free_string(result);
	lib.cavs_mesh_free_string(err);
	if (!result) f = { "", why };
	return out;
}

Var with_nothing(Runtime &r, decltype(RuntimeLibrary::cavs_mesh_installed) RuntimeLibrary::*fn) {
	return start(session_of(r), "", Kind::Plain, [fn](CavsMesh *m, Job &, Failure &f) {
		char *err = nullptr, *out = (runtime_library().*fn)(m, &err);
		return checked(out, err, f);
	});
}
Var with_text(Runtime &r, const Var &text, bool is_model, decltype(RuntimeLibrary::cavs_mesh_remove) RuntimeLibrary::*fn) {
	return start(session_of(r), is_model ? text.str() : "", Kind::Plain, [fn, a = text.str()](CavsMesh *m, Job &, Failure &f) {
		char *err = nullptr, *out = (runtime_library().*fn)(m, a.c_str(), &err);
		return checked(out, err, f);
	});
}
Var with_request(Runtime &r, const char *call, const Var &model, std::string request, decltype(RuntimeLibrary::cavs_mesh_embed) RuntimeLibrary::*fn) {
	return start(session_of(r), model.str(), Kind::Plain, [fn, name = std::string(call), a = model.str(), request = std::move(request)](CavsMesh *m, Job &, Failure &f) {
		const RuntimeLibrary &lib = runtime_library();
		if (!(lib.*fn)) {
			f = { "MESH-E-UNSUPPORTED", "the CAV Runtime library " + std::string(lib.cavs_mesh_version()) + " has no " + name + "(): it needs 0.10.0 or later" };
			return std::string();
		}
		char *err = nullptr, *out = (lib.*fn)(m, a.c_str(), request.c_str(), &err);
		return checked(out, err, f);
	});
}

void merge(Var &into, const Var &from) {
	Var keys = from.call("keys");
	for (int64_t i = 0, n = keys.size(); i < n; i++) into.set(keys.at(i), from.get(keys.at(i)));
}

std::string data_url(const std::string &bytes) {
	const char *type = bytes.compare(0, 3, "\xFF\xD8\xFF") == 0 ? "jpeg" : bytes.compare(0, 4, "RIFF") == 0 ? "webp" : "png";
	return std::string("data:image/") + type + ";base64," + base64_encode(bytes);
}
/// An Image, the bytes of a PNG, JPEG or WebP file, or a data URL.
std::string image_url(const Var &image) {
	if (image.is(OBJECT)) return data_url(image.call("save_png_to_buffer").to_bytes());
	if (image.is(BYTES)) return data_url(image.to_bytes());
	return image.str();
}

Var one_message(const Var &role, const Var &content) {
	Var m = Var::dict();
	m.set("role", role);
	m.set("content", content);
	return m;
}

/// What chat() takes: a question, a list of messages or a whole request.
Var chat_request(const Var &messages, const Var &options) {
	Var r = Var::dict();
	if (messages.is_dict() && !messages.get("messages").is_nil()) {
		merge(r, messages);
	} else {
		Var list = messages;
		if (!list.is(ARRAY)) {
			list = Var::array(1);
			list.set_at(0, messages.is_dict() ? messages : one_message("user", messages));
		}
		r.set("messages", list);
	}
	merge(r, options);
	return r;
}

Var rt_ensure(void *p, const Var *a) {
	return start(session_of(runtime(p)), a[0].str(), Kind::Ensure, [model = a[0].str(), options = json_text(a[1])](CavsMesh *m, Job &job, Failure &f) {
		char *err = nullptr, *out = runtime_library().cavs_mesh_ensure_progress(m, model.c_str(), options.c_str(), jobs::callback, &job, &err);
		return checked(out, err, f);
	});
}

Var rt_chat(void *p, const Var *a) {
	return start(session_of(runtime(p)), a[0].str(), Kind::Chat, [model = a[0].str(), request = json_text(chat_request(a[1], a[2]))](CavsMesh *m, Job &job, Failure &f) {
		char *err = nullptr, *out = runtime_library().cavs_mesh_chat_stream(m, model.c_str(), request.c_str(), jobs::text_callback, &job, &err);
		return checked(out, err, f);
	});
}

Var rt_chat_or_escalate(void *p, const Var *a) {
	return start(session_of(runtime(p)), a[0].str(), Kind::Plain,
			[local = a[0].str(), remote = a[1].str(), request = json_text(chat_request(a[2], Var::dict())), threshold = (float)a[3].to_float()](CavsMesh *m, Job &, Failure &f) {
				char *err = nullptr, *out = runtime_library().cavs_mesh_chat_or_escalate(m, local.c_str(), remote.c_str(), request.c_str(), threshold, &err);
				return checked(out, err, f);
			});
}

Var rt_decide(void *p, const Var *a) {
	Var r = Var::dict();
	r.set("state", a[1]);
	r.set("questions", a[2]);
	if (const int64_t n = a[3].size()) {
		Var images = Var::array(n);
		for (int64_t i = 0; i < n; i++) images.set_at(i, image_url(a[3].at(i)));
		r.set("images", images);
	}
	return with_request(runtime(p), "decide", a[0], json_text(r), &RuntimeLibrary::cavs_mesh_decide);
}

Var rt_embed(void *p, const Var *a) {
	Var r = Var::dict();
	r.set("input", a[1]);
	return with_request(runtime(p), "embed", a[0], json_text(r), &RuntimeLibrary::cavs_mesh_embed);
}

Var rt_transcribe(void *p, const Var *a) {
	Var r = Var::dict(), audio = Var::dict();
	audio.set("data", a[1]); // written as base64
	r.set("audio", audio);
	merge(r, a[2]);
	return with_request(runtime(p), "transcribe", a[0], json_text(r), &RuntimeLibrary::cavs_mesh_transcribe);
}

Var rt_speak(void *p, const Var *a) {
	Var r = Var::dict();
	r.set("input", a[1]);
	if (!a[2].str().empty()) r.set("voice", a[2]);
	r.set("speed", a[3]);
	return with_request(runtime(p), "speak", a[0], json_text(r), &RuntimeLibrary::cavs_mesh_speak);
}

Var rt_open(void *p, const Var *) { return start(session_of(runtime(p)), "", Kind::Plain, nullptr); }

Var rt_close(void *p, const Var *) {
	Runtime &r = runtime(p);
	auto session = r.session ? std::move(r.session) : std::make_shared<Session>();
	r.session = nullptr;
	std::vector<Var> mine;
	for (auto &[id, one] : running)
		if (one.task->job->session == session) mine.push_back(one.object);
	for (Var &v : mine) v.call("cancel");
	std::shared_ptr<Job> job;
	Var object = new_task(session, "", Kind::Plain, job);
	jobs::close(session, job);
	return object;
}

void destroy_runtime(void *p) {
	Runtime &r = runtime(p);
	if (r.session) jobs::close(std::move(r.session), nullptr); // when its tasks end
	delete &r;
}

Var *shared = nullptr;

template <std::string Runtime::*Field>
Var get_field(void *p, const Var *) { return runtime(p).*Field; }
template <std::string Runtime::*Field>
Var set_field(void *p, const Var *a) {
	if (runtime(p).session) gd::error("CavRuntime is open: its settings change after close()");
	else runtime(p).*Field = a[0].str();
	return Var();
}

#define FIELD(name)                                                          \
	{ "get_" #name, get_field<&Runtime::name>, STRING, nullptr, {}, {} },      \
	{ "set_" #name, set_field<&Runtime::name>, NIL, nullptr, { { #name, STRING } }, {} }

const gd::Class &runtime_class() {
	static const gd::Class &c = *new gd::Class{ "CavRuntime", "RefCounted", false, true,
		[]() -> void * { return new Runtime; }, destroy_runtime,
		{
				FIELD(data_dir), FIELD(catalog), FIELD(source), FIELD(token), FIELD(gateway), FIELD(gateway_token), FIELD(preinstalled),
				{ "get_requires", [](void *p, const Var *) { return runtime(p).requires_; }, STRINGS, nullptr, {}, {} },
				{ "set_requires", [](void *p, const Var *a) {
						if (runtime(p).session) gd::error("CavRuntime is open: its settings change after close()");
						else runtime(p).requires_ = a[0];
						return Var();
					}, NIL, nullptr, { { "requires", STRINGS } }, {} },
				{ "shared", [](void *, const Var *) {
						if (!shared) shared = new Var(Var::object(gd::construct(runtime_class(), new Runtime)));
						return *shared;
					}, OBJECT, "CavRuntime", {}, {}, true },
				{ "is_available", [](void *, const Var *) { return Var(runtime_library().error.empty()); }, BOOL, nullptr, {}, {}, true },
				{ "get_runtime_version", [](void *, const Var *) {
						return Var(runtime_library().error.empty() ? runtime_library().cavs_mesh_version() : "");
					}, STRING, nullptr, {}, {}, true },
				{ "get_sdk_version", [](void *, const Var *) { return Var(CAV_GODOT_VERSION); }, STRING, nullptr, {}, {}, true },
				{ "can_decide", [](void *, const Var *) { return Var(runtime_library().cavs_mesh_decide != nullptr); }, BOOL, nullptr, {}, {}, true },
				{ "image_part", [](void *, const Var *a) {
						Var url = Var::dict(), part = Var::dict();
						url.set("url", image_url(a[0]));
						part.set("type", "image_url");
						part.set("image_url", url);
						return part;
					}, DICT, nullptr, { { "image", NIL } }, {}, true },
				{ "audio_part", [](void *, const Var *a) {
						Var audio = Var::dict(), part = Var::dict();
						audio.set("data", base64_encode(a[0].to_bytes()));
						audio.set("format", "wav");
						part.set("type", "input_audio");
						part.set("input_audio", audio);
						return part;
					}, DICT, nullptr, { { "wav", BYTES } }, {}, true },
				{ "open", rt_open, OBJECT, "CavTask", {}, {} },
				{ "close", rt_close, OBJECT, "CavTask", {}, {} },
				{ "ensure", rt_ensure, OBJECT, "CavTask", { { "model", STRING }, { "options", DICT } }, { Var::dict() } },
				{ "list_catalog", [](void *p, const Var *) { return with_nothing(runtime(p), &RuntimeLibrary::cavs_mesh_sources_catalog); }, OBJECT, "CavTask", {}, {} },
				{ "list_source", [](void *p, const Var *) { return with_nothing(runtime(p), &RuntimeLibrary::cavs_mesh_catalog); }, OBJECT, "CavTask", {}, {} },
				{ "list_installed", [](void *p, const Var *) { return with_nothing(runtime(p), &RuntimeLibrary::cavs_mesh_installed); }, OBJECT, "CavTask", {}, {} },
				{ "device_info", [](void *p, const Var *) { return with_nothing(runtime(p), &RuntimeLibrary::cavs_mesh_device_info); }, OBJECT, "CavTask", {}, {} },
				{ "license", [](void *p, const Var *a) { return with_text(runtime(p), a[0], true, &RuntimeLibrary::cavs_mesh_license); }, OBJECT, "CavTask", { { "model", STRING } }, {} },
				{ "read_file", [](void *p, const Var *a) { return with_text(runtime(p), a[0], false, &RuntimeLibrary::cavs_mesh_read_file); }, OBJECT, "CavTask", { { "key", STRING } }, {} },
				{ "remove", [](void *p, const Var *a) { return with_text(runtime(p), a[0], true, &RuntimeLibrary::cavs_mesh_remove); }, OBJECT, "CavTask", { { "model", STRING } }, {} },
				{ "unload", [](void *p, const Var *a) { return with_text(runtime(p), a[0], true, &RuntimeLibrary::cavs_mesh_unload); }, OBJECT, "CavTask", { { "model", STRING } }, {} },
				{ "reset_session", [](void *p, const Var *a) { return with_text(runtime(p), a[0], false, &RuntimeLibrary::cavs_mesh_session_reset); }, OBJECT, "CavTask", { { "session", STRING } }, {} },
				{ "chat", rt_chat, OBJECT, "CavTask", { { "model", STRING }, { "messages", NIL }, { "options", DICT } }, { Var::dict() } },
				{ "chat_or_escalate", rt_chat_or_escalate, OBJECT, "CavTask", { { "local", STRING }, { "remote", STRING }, { "messages", NIL }, { "threshold", FLOAT } }, { Var(0.5) } },
				{ "decide", rt_decide, OBJECT, "CavTask", { { "model", STRING }, { "state", NIL }, { "questions", DICT }, { "images", ARRAY } }, { Var::array() } },
				{ "embed", rt_embed, OBJECT, "CavTask", { { "model", STRING }, { "input", NIL } }, {} },
				{ "transcribe", rt_transcribe, OBJECT, "CavTask", { { "model", STRING }, { "wav", BYTES }, { "options", DICT } }, { Var::dict() } },
				{ "speak", rt_speak, OBJECT, "CavTask", { { "model", STRING }, { "text", STRING }, { "voice", STRING }, { "speed", FLOAT } }, { Var(""), Var(1.0) } },
				{ "segment", [](void *p, const Var *a) { return with_request(runtime(p), "segment", a[0], json_text(a[1]), &RuntimeLibrary::cavs_mesh_segment); }, OBJECT, "CavTask", { { "model", STRING }, { "request", DICT } }, {} },
				{ "infer", [](void *p, const Var *a) { return with_request(runtime(p), "infer", a[0], json_text(a[1]), &RuntimeLibrary::cavs_mesh_infer); }, OBJECT, "CavTask", { { "model", STRING }, { "inputs", DICT } }, {} },
		},
		{
				{ "data_dir", STRING, "set_data_dir", "get_data_dir" },
				{ "catalog", STRING, "set_catalog", "get_catalog" },
				{ "source", STRING, "set_source", "get_source" },
				{ "token", STRING, "set_token", "get_token" },
				{ "requires", STRINGS, "set_requires", "get_requires" },
				{ "gateway", STRING, "set_gateway", "get_gateway" },
				{ "gateway_token", STRING, "set_gateway_token", "get_gateway_token" },
				{ "preinstalled", STRING, "set_preinstalled", "get_preinstalled" },
		},
		{} };
	return c;
}

// ---- the extension ----------------------------------------------------------------------------

void initialize(void *, GDExtensionInitializationLevel level) {
	if (level == GDEXTENSION_INITIALIZATION_SCENE) {
		jobs::on_events([](std::vector<Event> events) {
			for (Event &e : events) deliver(e);
		});
		jobs::start();
		gd::register_class(task_class());
		gd::register_class(runtime_class());
	} else if (level == GDEXTENSION_INITIALIZATION_EDITOR) {
		gd::api.editor_help_load_xml_from_utf8_chars_and_len(kDocs, (GDExtensionInt)sizeof(kDocs) - 1);
	}
}

void deinitialize(void *, GDExtensionInitializationLevel level) {
	if (level != GDEXTENSION_INITIALIZATION_SCENE) return;
	running.clear();
	delete shared;
	shared = nullptr;
	jobs::stop();
	gd::unregister_class(runtime_class());
	gd::unregister_class(task_class());
}

} // namespace

extern "C"
#ifdef _WIN32
		__declspec(dllexport)
#else
		__attribute__((visibility("default")))
#endif
		GDExtensionBool cav_runtime_init(GDExtensionInterfaceGetProcAddress get_proc, GDExtensionClassLibraryPtr library, GDExtensionInitialization *init) {
	if (!gd::init(get_proc, library)) return false;
	init->minimum_initialization_level = GDEXTENSION_INITIALIZATION_SCENE;
	init->initialize = initialize;
	init->deinitialize = deinitialize;
	return true;
}
