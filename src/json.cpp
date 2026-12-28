// SPDX-License-Identifier: Apache-2.0
#include "json.h"

#include <cmath>
#include <cstdio>
#include <cstdlib>
#include <vector>

using gd::Var;

namespace {

constexpr int kMaxDepth = 200;

struct Parser {
	const char *p, *end;
	bool ok = true;

	void space() {
		while (p < end && (*p == ' ' || *p == '\n' || *p == '\r' || *p == '\t')) p++;
	}
	bool take(char c) {
		space();
		if (p < end && *p == c) {
			p++;
			return true;
		}
		return false;
	}
	Var fail() {
		ok = false;
		return Var();
	}
	bool word(std::string_view w) {
		if ((size_t)(end - p) < w.size() || std::string_view(p, w.size()) != w) return false;
		p += w.size();
		return true;
	}
	unsigned hex4() {
		unsigned u = 0;
		for (int i = 0; i < 4; i++, p++) {
			char c = p < end ? *p : 'x';
			int d = c >= '0' && c <= '9' ? c - '0' : c >= 'a' && c <= 'f' ? c - 'a' + 10 : c >= 'A' && c <= 'F' ? c - 'A' + 10 : -1;
			if (d < 0) {
				ok = false;
				return 0;
			}
			u = u * 16 + (unsigned)d;
		}
		return u;
	}
	static void utf8(unsigned u, std::string &s) {
		if (u < 0x80) {
			s += (char)u;
		} else if (u < 0x800) {
			s += (char)(0xC0 | u >> 6);
			s += (char)(0x80 | (u & 63));
		} else if (u < 0x10000) {
			s += (char)(0xE0 | u >> 12);
			s += (char)(0x80 | (u >> 6 & 63));
			s += (char)(0x80 | (u & 63));
		} else {
			s += (char)(0xF0 | u >> 18);
			s += (char)(0x80 | (u >> 12 & 63));
			s += (char)(0x80 | (u >> 6 & 63));
			s += (char)(0x80 | (u & 63));
		}
	}
	std::string string() { // after the opening quote
		std::string s;
		while (ok) {
			const char *from = p;
			while (p < end && *p != '"' && *p != '\\') p++;
			s.append(from, p);
			if (p >= end) break;
			if (*p++ == '"') return s;
			if (p >= end) break;
			switch (char c = *p++) {
				case 'n': s += '\n'; break;
				case 't': s += '\t'; break;
				case 'r': s += '\r'; break;
				case 'b': s += '\b'; break;
				case 'f': s += '\f'; break;
				case 'u': {
					unsigned u = hex4();
					if (u >= 0xD800 && u < 0xDC00 && word("\\u")) {
						unsigned low = hex4();
						u = low >= 0xDC00 && low < 0xE000 ? 0x10000 + ((u - 0xD800) << 10) + (low - 0xDC00) : 0xFFFD;
					} else if (u >= 0xD800 && u < 0xE000) {
						u = 0xFFFD;
					}
					utf8(u, s);
					break;
				}
				default: s += c;
			}
		}
		ok = false;
		return s;
	}
	Var number() {
		const char *from = p;
		bool whole = true;
		while (p < end && ((*p >= '0' && *p <= '9') || *p == '-' || *p == '+' || *p == '.' || *p == 'e' || *p == 'E')) {
			if (*p == '.' || *p == 'e' || *p == 'E') whole = false;
			p++;
		}
		if (p == from) return fail();
		std::string s(from, p);
		if (whole && s.size() < 19) return Var((int64_t)strtoll(s.c_str(), nullptr, 10));
		return Var(strtod(s.c_str(), nullptr));
	}
	Var value(int depth) {
		space();
		if (p >= end || depth > kMaxDepth) return fail();
		switch (*p) {
			case '{': {
				p++;
				Var d = Var::dict();
				if (take('}')) return d;
				do {
					if (!take('"')) return fail();
					Var key(string());
					if (!take(':')) return fail();
					d.set(key, value(depth + 1));
				} while (ok && take(','));
				return ok && take('}') ? d : fail();
			}
			case '[': {
				p++;
				if (take(']')) return Var::array();
				std::vector<Var> items;
				do items.push_back(value(depth + 1));
				while (ok && take(','));
				if (!ok || !take(']')) return fail();
				Var a = Var::array((int64_t)items.size());
				for (size_t i = 0; i < items.size(); i++) a.set_at((int64_t)i, items[i]);
				return a;
			}
			case '"': p++; return Var(string());
			case 't': return word("true") ? Var(true) : fail();
			case 'f': return word("false") ? Var(false) : fail();
			case 'n': return word("null") ? Var() : fail();
			default: return number();
		}
	}
};

void write(const Var &v, std::string &out, int depth) {
	char buf[40];
	if (depth > kMaxDepth) { // a container that holds itself
		out += "null";
		return;
	}
	switch (v.type()) {
		case GDEXTENSION_VARIANT_TYPE_NIL: out += "null"; break;
		case GDEXTENSION_VARIANT_TYPE_BOOL: out += v.to_bool() ? "true" : "false"; break;
		case GDEXTENSION_VARIANT_TYPE_INT: out += std::to_string(v.to_int()); break;
		case GDEXTENSION_VARIANT_TYPE_FLOAT: {
			double f = v.to_float();
			if (!std::isfinite(f)) out += "null";
			else if (f == std::floor(f) && std::fabs(f) < 1e15) out += std::to_string((int64_t)f);
			else {
				// printf writes the decimal separator of the locale.
				snprintf(buf, sizeof buf, "%.17g", f);
				for (char *c = buf; *c; c++)
					if (*c == ',') *c = '.';
				out += buf;
			}
			break;
		}
		case GDEXTENSION_VARIANT_TYPE_DICTIONARY: {
			Var keys = v.call("keys");
			out += '{';
			for (int64_t i = 0, n = keys.size(); i < n; i++) {
				Var key = keys.at(i);
				if (i) out += ',';
				json_quote(key.str(), out);
				out += ':';
				write(v.get(key), out, depth + 1);
			}
			out += '}';
			break;
		}
		case GDEXTENSION_VARIANT_TYPE_PACKED_BYTE_ARRAY:
			out += '"';
			out += base64_encode(v.to_bytes());
			out += '"';
			break;
		case GDEXTENSION_VARIANT_TYPE_ARRAY:
		case GDEXTENSION_VARIANT_TYPE_PACKED_INT32_ARRAY:
		case GDEXTENSION_VARIANT_TYPE_PACKED_INT64_ARRAY:
		case GDEXTENSION_VARIANT_TYPE_PACKED_FLOAT32_ARRAY:
		case GDEXTENSION_VARIANT_TYPE_PACKED_FLOAT64_ARRAY:
		case GDEXTENSION_VARIANT_TYPE_PACKED_STRING_ARRAY:
			out += '[';
			for (int64_t i = 0, n = v.size(); i < n; i++) {
				if (i) out += ',';
				write(v.at(i), out, depth + 1);
			}
			out += ']';
			break;
		default: json_quote(v.str(), out);
	}
}

constexpr char kB64[] = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";

} // namespace

Var json_parse(std::string_view text) {
	Parser p{ text.data(), text.data() + text.size() };
	Var v = p.value(0);
	p.space();
	return p.ok && p.p == p.end ? v : Var();
}

std::string json_text(const Var &v) {
	std::string out;
	write(v, out, 0);
	return out;
}

void json_quote(std::string_view s, std::string &out) {
	out += '"';
	for (unsigned char c : s) {
		if (c == '"' || c == '\\') {
			out += '\\';
			out += (char)c;
		} else if (c == '\n') {
			out += "\\n";
		} else if (c < 0x20) {
			char buf[8];
			snprintf(buf, sizeof buf, "\\u%04x", c);
			out += buf;
		} else {
			out += (char)c;
		}
	}
	out += '"';
}

std::string base64_encode(std::string_view s) {
	std::string out;
	out.reserve((s.size() + 2) / 3 * 4);
	for (size_t i = 0; i < s.size(); i += 3) {
		size_t n = s.size() - i;
		unsigned u = (unsigned)(uint8_t)s[i] << 16 | (n > 1 ? (unsigned)(uint8_t)s[i + 1] << 8 : 0) | (n > 2 ? (unsigned)(uint8_t)s[i + 2] : 0);
		out += kB64[u >> 18];
		out += kB64[u >> 12 & 63];
		out += n > 1 ? kB64[u >> 6 & 63] : '=';
		out += n > 2 ? kB64[u & 63] : '=';
	}
	return out;
}

std::string base64_decode(std::string_view s) {
	std::string out;
	out.reserve(s.size() / 4 * 3);
	unsigned u = 0;
	int bits = 0;
	for (char c : s) {
		int d = c >= 'A' && c <= 'Z' ? c - 'A' : c >= 'a' && c <= 'z' ? c - 'a' + 26 : c >= '0' && c <= '9' ? c - '0' + 52 : c == '+' ? 62 : c == '/' ? 63 : -1;
		if (d < 0) continue;
		u = u << 6 | (unsigned)d;
		if ((bits += 6) >= 8) out += (char)(u >> (bits -= 8) & 255);
	}
	return out;
}
