// The CAV Runtime's C API (include/cavs_mesh.h), found in the runtime library beside this one.
//
// SPDX-License-Identifier: Apache-2.0
#pragma once

#include <string>

#include "cavs_mesh.h"

#define CAV_RUNTIME_FUNCTIONS(X)                                                                  \
	X(cavs_mesh_open)                                                                               \
	X(cavs_mesh_close)                                                                              \
	X(cavs_mesh_free_string)                                                                        \
	X(cavs_mesh_version)                                                                            \
	X(cavs_mesh_ensure_progress)                                                                    \
	X(cavs_mesh_chat_stream)                                                                        \
	X(cavs_mesh_chat_or_escalate)                                                                   \
	X(cavs_mesh_infer)                                                                              \
	X(cavs_mesh_embed)                                                                              \
	X(cavs_mesh_transcribe)                                                                         \
	X(cavs_mesh_speak)                                                                              \
	X(cavs_mesh_segment)                                                                            \
	X(cavs_mesh_catalog)                                                                            \
	X(cavs_mesh_sources_catalog)                                                                    \
	X(cavs_mesh_license)                                                                            \
	X(cavs_mesh_read_file)                                                                          \
	X(cavs_mesh_installed)                                                                          \
	X(cavs_mesh_remove)                                                                             \
	X(cavs_mesh_unload)                                                                             \
	X(cavs_mesh_session_reset)                                                                      \
	X(cavs_mesh_device_info)

struct RuntimeLibrary {
#define X(name) decltype(&::name) name = nullptr;
	CAV_RUNTIME_FUNCTIONS(X)
	X(cavs_mesh_decide) // null: a runtime before 0.10.0
#undef X
	std::string error; // why it could not be loaded; empty when it was
};

/// Loads the library the first time, from any thread. $CAV_RUNTIME_LIBRARY names another copy.
const RuntimeLibrary &runtime_library();

/// Keeps this addon's own library mapped until the process ends, for a thread still in it.
void pin_this_library();
