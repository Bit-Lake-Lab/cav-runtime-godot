// JSON to and from Variants. Godot's own JSON class is not used: it turns every number into a
// float (and writes 64 as 64.0, which the runtime refuses where it wants an integer).
//
// SPDX-License-Identifier: Apache-2.0
#pragma once

#include <string>
#include <string_view>

#include "godot_api.h"

/// Nil when `text` is not JSON. Whole numbers become ints.
gd::Var json_parse(std::string_view text);

/// Dictionaries, arrays (packed ones too), text, numbers, booleans and null; anything else is
/// written as its str(). Whole floats are written as integers. A PackedByteArray becomes base64.
std::string json_text(const gd::Var &v);

void json_quote(std::string_view s, std::string &out);
std::string base64_encode(std::string_view bytes);
std::string base64_decode(std::string_view text);
