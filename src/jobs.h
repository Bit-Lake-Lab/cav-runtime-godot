// Work off the game's thread. A Job is one call of the runtime on a thread of its own; what it
// has to say comes back as Events, delivered on the main thread (jobs.cpp).
//
// A Session is what a CavRuntime object opens: its configuration and, once a job needed it, the
// open runtime. The runtime locks its data folder, so objects with the same folder and
// configuration share one (Core).
//
// SPDX-License-Identifier: Apache-2.0
#pragma once

#include <atomic>
#include <condition_variable>
#include <functional>
#include <memory>
#include <mutex>
#include <string>
#include <vector>

#include "godot_api.h"
#include "runtime_library.h"

struct Failure {
	std::string code, message;
};

struct Core;

struct Session {
	std::string data_dir, source, preinstalled; // as Godot names them, user:// resolved
	std::string config; // cavs_mesh_open's
	bool catalog_only = false;

	std::mutex open_mutex; // held while the runtime opens: never taken on the main thread
	std::shared_ptr<Core> core;
	std::atomic<bool> closing{ false }; // close() was called: it lets go of the core shortly

	std::mutex mutex;
	std::condition_variable changed;
	int jobs = 0; // running, the closing one not counted
};

struct Job {
	uint64_t id = 0;
	std::shared_ptr<Session> session;
	std::atomic<bool> cancelled{ false };
	/// The call has a callback that can stop it. One without is left to end by itself, unheard.
	bool stoppable = false;
	std::string tail; // of a character cut between two pieces of text
};

struct Event {
	enum Kind { Progress, Text, Finish } kind = Finish;
	uint64_t job = 0;
	std::string text; // Progress: JSON. Text: whole characters. Finish: the result's JSON
	gd::Var result;
	Failure failure; // Finish: code empty when it went well
};

/// Runs in the job's thread. Returns the result's JSON; fills `failure` when there is none.
using Work = std::function<std::string(CavsMesh *, Job &, Failure &)>;

namespace jobs {

void start(); // main thread, when the extension loads
void stop(); // main thread, when it unloads: cancels everything and waits for the threads

/// `work` null: only opens the runtime.
void run(std::shared_ptr<Job> job, Work work);
/// Drops the session's hold on the runtime once its other jobs ended; `job` may be null.
void close(std::shared_ptr<Session> session, std::shared_ptr<Job> job);

/// From any thread; dropped once stopping.
void post(Event e);
/// Who gets the events, on the main thread, in order.
void on_events(void (*deliver)(std::vector<Event>));

int callback(const char *json, void *job); // cavs_mesh_on_event
int text_callback(const char *text, void *job); // cavs_mesh_on_text

} // namespace jobs
