// SPDX-License-Identifier: Apache-2.0
#include "godot_api.h"

#include <cstring>
#include <deque>
#include <memory>

namespace gd {

Api api;

namespace {
constexpr int kTypes = GDEXTENSION_VARIANT_TYPE_VARIANT_MAX;
GDExtensionVariantFromTypeConstructorFunc from_type[kTypes];
GDExtensionTypeFromVariantConstructorFunc to_type[kTypes];
GDExtensionPtrDestructor destroy_type[kTypes];

// A String, for as long as the call that takes it.
struct Str {
	alignas(8) uint8_t d[8];
	Str(std::string_view s = {}) { api.string_new_with_utf8_chars_and_len(d, s.data() ? s.data() : "", (GDExtensionInt)s.size()); }
	~Str() { destroy_type[GDEXTENSION_VARIANT_TYPE_STRING](d); }
	Str(const Str &) = delete;
};

std::string utf8(GDExtensionConstStringPtr s) {
	std::string out((size_t)api.string_to_utf8_chars(s, nullptr, 0), '\0');
	api.string_to_utf8_chars(s, out.data(), (GDExtensionInt)out.size());
	return out;
}
} // namespace

bool init(GDExtensionInterfaceGetProcAddress get_proc, GDExtensionClassLibraryPtr library) {
	api.library = library;
#define X(type, name)               \
	api.name = (type)get_proc(#name); \
	if (!api.name) return false;
	GD_FUNCTIONS(X)
#undef X
	for (int t = 1; t < kTypes; t++) {
		from_type[t] = api.get_variant_from_type_constructor((GDExtensionVariantType)t);
		to_type[t] = api.get_variant_to_type_constructor((GDExtensionVariantType)t);
		destroy_type[t] = api.variant_get_ptr_destructor((GDExtensionVariantType)t); // null for plain types
	}
	return true;
}

Name::~Name() { destroy_type[GDEXTENSION_VARIANT_TYPE_STRING_NAME](d_); }

Var::Var(bool v) {
	GDExtensionBool b = v;
	from_type[GDEXTENSION_VARIANT_TYPE_BOOL](d_, &b);
}
Var::Var(int64_t v) { from_type[GDEXTENSION_VARIANT_TYPE_INT](d_, &v); }
Var::Var(double v) { from_type[GDEXTENSION_VARIANT_TYPE_FLOAT](d_, &v); }
Var::Var(std::string_view s) {
	Str t(s);
	from_type[GDEXTENSION_VARIANT_TYPE_STRING](d_, t.d);
}

Var Var::from_ptr(GDExtensionVariantType type, GDExtensionConstTypePtr p) {
	if (type == GDEXTENSION_VARIANT_TYPE_NIL) return copy_of(p);
	Var v;
	from_type[type](v.d_, const_cast<GDExtensionTypePtr>(p));
	return v;
}

Var Var::object(GDExtensionObjectPtr o) {
	Var v;
	from_type[GDEXTENSION_VARIANT_TYPE_OBJECT](v.d_, &o);
	return v;
}

Var Var::empty(GDExtensionVariantType type) {
	Var v;
	GDExtensionCallError e;
	api.variant_construct(type, v.d_, nullptr, 0, &e);
	return v;
}

Var Var::array(int64_t size) {
	Var v = empty(GDEXTENSION_VARIANT_TYPE_ARRAY);
	if (size) v.call("resize", { Var(size) });
	return v;
}

namespace {
// A packed array filled from memory: through the typed value, since a Variant's own bytes
// are not reachable.
template <class Index>
Var packed(GDExtensionVariantType type, Index index, const void *data, size_t count, size_t bytes) {
	Var v = Var::empty(type);
	if (!count) return v;
	v.call("resize", { Var((int64_t)count) });
	alignas(8) uint8_t t[16];
	to_type[type](t, v.ptr());
	memcpy(index(t, 0), data, bytes);
	Var out = Var::from_ptr(type, t);
	destroy_type[type](t);
	return out;
}
} // namespace

Var Var::bytes(const void *data, size_t size) {
	return packed(GDEXTENSION_VARIANT_TYPE_PACKED_BYTE_ARRAY, api.packed_byte_array_operator_index, data, size, size);
}
Var Var::floats(const std::vector<float> &v) {
	return packed(GDEXTENSION_VARIANT_TYPE_PACKED_FLOAT32_ARRAY, api.packed_float32_array_operator_index, v.data(), v.size(), v.size() * sizeof(float));
}

bool Var::to_bool() const {
	GDExtensionBool b = 0;
	to_type[GDEXTENSION_VARIANT_TYPE_BOOL](&b, const_cast<uint8_t *>(d_));
	return b;
}
int64_t Var::to_int() const {
	int64_t i = 0;
	to_type[GDEXTENSION_VARIANT_TYPE_INT](&i, const_cast<uint8_t *>(d_));
	return i;
}
double Var::to_float() const {
	double f = 0;
	to_type[GDEXTENSION_VARIANT_TYPE_FLOAT](&f, const_cast<uint8_t *>(d_));
	return f;
}
std::string Var::str() const {
	Str s;
	api.variant_stringify(d_, s.d);
	return utf8(s.d);
}
std::string Var::to_bytes() const {
	int64_t n = size();
	if (n <= 0) return {};
	alignas(8) uint8_t t[16];
	to_type[GDEXTENSION_VARIANT_TYPE_PACKED_BYTE_ARRAY](t, const_cast<uint8_t *>(d_));
	std::string out((const char *)api.packed_byte_array_operator_index_const(t, 0), (size_t)n);
	destroy_type[GDEXTENSION_VARIANT_TYPE_PACKED_BYTE_ARRAY](t);
	return out;
}

Var Var::call(const char *method, std::initializer_list<Var> args) const {
	GDExtensionConstVariantPtr p[8];
	size_t n = 0;
	for (const Var &a : args) p[n++] = a.d_;
	Var out;
	GDExtensionCallError e{};
	Name m(method);
	// Variant::call is not const, but the methods this addon calls through a const Var are.
	api.variant_call(const_cast<uint8_t *>(d_), m.ptr(), p, (GDExtensionInt)n, out.d_, &e);
	if (e.error != GDEXTENSION_CALL_OK) error(std::string("cannot call ") + method);
	return out;
}

Var Var::get(const Var &key) const {
	Var out;
	GDExtensionBool ok = 0;
	api.variant_get_keyed(d_, key.d_, out.d_, &ok);
	return ok ? out : Var();
}
Var Var::at(int64_t i) const {
	Var out;
	GDExtensionBool ok = 0, oob = 0;
	api.variant_get_indexed(d_, i, out.d_, &ok, &oob);
	return out;
}
void Var::set(const Var &key, const Var &value) {
	GDExtensionBool ok = 0;
	api.variant_set_keyed(d_, key.d_, value.d_, &ok);
}
void Var::set_at(int64_t i, const Var &value) {
	GDExtensionBool ok = 0, oob = 0;
	api.variant_set_indexed(d_, i, value.d_, &ok, &oob);
}

void Var::ret_ptr(GDExtensionVariantType type, GDExtensionTypePtr r) const {
	auto *self = const_cast<uint8_t *>(d_);
	if (type == GDEXTENSION_VARIANT_TYPE_NIL) { // a Variant
		api.variant_destroy(r);
		api.variant_new_copy(r, d_);
	} else if (type == GDEXTENSION_VARIANT_TYPE_OBJECT) { // a Ref<T>: this addon returns no plain object
		GDExtensionObjectPtr o = nullptr;
		if (!is_nil()) to_type[type](&o, self);
		api.ref_set_object(r, o);
	} else {
		if (destroy_type[type]) destroy_type[type](r);
		to_type[type](r, self);
	}
}

// ---- classes ------------------------------------------------------------------------------

namespace {

constexpr uint32_t kUsageDefault = 6; // PROPERTY_USAGE_DEFAULT
constexpr uint32_t kUsageEditor = 4;
constexpr uint32_t kUsageNilIsVariant = 1 << 17;
constexpr uint32_t kHintResourceType = 17; // what Godot expects of a Ref<T>

// GDExtensionPropertyInfo with the strings it points at.
struct Info {
	Name name, cls;
	Str hint;
	GDExtensionPropertyInfo raw;
	Info(const char *n, GDExtensionVariantType type, const char *c = nullptr, bool any = false, uint32_t usage = kUsageDefault) :
			name(n), cls(c ? c : ""), hint(c ? c : ""), raw{ type, name.ptr(), cls.ptr(), c ? kHintResourceType : 0, hint.d, usage | (any ? kUsageNilIsVariant : 0) } {}
};

// Arguments as `call` expects them: those given, converted, then the defaults.
bool gather(const Method &m, const GDExtensionConstVariantPtr *args, GDExtensionInt n, std::vector<Var> &out, GDExtensionCallError *e) {
	size_t want = m.args.size(), least = want - m.defaults.size();
	if ((size_t)n > want || (size_t)n < least) {
		e->error = (size_t)n > want ? GDEXTENSION_CALL_ERROR_TOO_MANY_ARGUMENTS : GDEXTENSION_CALL_ERROR_TOO_FEW_ARGUMENTS;
		e->expected = (int32_t)((size_t)n > want ? want : least);
		return false;
	}
	out.reserve(want);
	for (size_t i = 0; i < want; i++) {
		if (i >= (size_t)n) {
			out.push_back(m.defaults[i - least]);
			continue;
		}
		Var v = Var::copy_of(args[i]);
		GDExtensionVariantType t = m.args[i].type;
		if (t != GDEXTENSION_VARIANT_TYPE_NIL && !v.is(t)) {
			GDExtensionConstVariantPtr from = v.ptr();
			Var conv;
			GDExtensionCallError ce{};
			api.variant_construct(t, conv.ptr(), &from, 1, &ce);
			if (ce.error != GDEXTENSION_CALL_OK) {
				e->error = GDEXTENSION_CALL_ERROR_INVALID_ARGUMENT;
				e->argument = (int32_t)i;
				e->expected = t;
				return false;
			}
			v = std::move(conv);
		}
		out.push_back(std::move(v));
	}
	return true;
}

void call_variant(void *userdata, GDExtensionClassInstancePtr self, const GDExtensionConstVariantPtr *args, GDExtensionInt n, GDExtensionVariantPtr r, GDExtensionCallError *e) {
	const Method &m = *(const Method *)userdata;
	std::vector<Var> a;
	e->error = GDEXTENSION_CALL_OK;
	if (!gather(m, args, n, a, e)) return;
	Var out = m.call(self, a.data());
	api.variant_destroy(r);
	out.ret(r);
}

void call_ptr(void *userdata, GDExtensionClassInstancePtr self, const GDExtensionConstTypePtr *args, GDExtensionTypePtr r) {
	const Method &m = *(const Method *)userdata;
	std::vector<Var> a;
	a.reserve(m.args.size());
	for (size_t i = 0; i < m.args.size(); i++) a.push_back(Var::from_ptr(m.args[i].type, args[i]));
	Var out = m.call(self, a.data());
	if (r && (m.returns != GDEXTENSION_VARIANT_TYPE_NIL || m.returns_variant)) out.ret_ptr(m.returns, r);
}

GDExtensionObjectPtr create_instance(void *userdata) {
	const Class &c = *(const Class *)userdata;
	return construct(c, c.create());
}
void free_instance(void *userdata, GDExtensionClassInstancePtr p) { ((const Class *)userdata)->destroy(p); }

} // namespace

GDExtensionObjectPtr construct(const Class &c, void *instance) {
	Name parent(c.parent), name(c.name);
	GDExtensionObjectPtr o = api.classdb_construct_object(parent.ptr());
	api.object_set_instance(o, name.ptr(), instance);
	return o;
}

void register_class(const Class &c) {
	Name name(c.name), parent(c.parent);
	GDExtensionClassCreationInfo3 info{};
	info.is_abstract = c.abstract;
	info.is_exposed = c.exposed;
	info.create_instance_func = create_instance;
	info.free_instance_func = free_instance;
	info.class_userdata = const_cast<Class *>(&c);
	api.classdb_register_extension_class3(api.library, name.ptr(), parent.ptr(), &info);

	for (const Method &m : c.methods) {
		Name method(m.name);
		std::deque<Info> args;
		std::vector<GDExtensionPropertyInfo> raw;
		std::vector<GDExtensionClassMethodArgumentMetadata> meta(m.args.size(), GDEXTENSION_METHOD_ARGUMENT_METADATA_NONE);
		for (const Arg &a : m.args) raw.push_back(args.emplace_back(a.name, a.type, nullptr, a.type == GDEXTENSION_VARIANT_TYPE_NIL).raw);
		std::vector<GDExtensionVariantPtr> defaults;
		for (const Var &d : m.defaults) defaults.push_back(const_cast<Var &>(d).ptr());
		Info returns("", m.returns, m.returns_class, m.returns_variant);
		GDExtensionClassMethodInfo mi{};
		mi.name = method.ptr();
		mi.method_userdata = const_cast<Method *>(&m);
		mi.call_func = call_variant;
		mi.ptrcall_func = call_ptr;
		mi.method_flags = GDEXTENSION_METHOD_FLAGS_DEFAULT | (m.is_static ? GDEXTENSION_METHOD_FLAG_STATIC : 0);
		mi.has_return_value = m.returns != GDEXTENSION_VARIANT_TYPE_NIL || m.returns_variant;
		mi.return_value_info = &returns.raw;
		mi.argument_count = (uint32_t)raw.size();
		mi.arguments_info = raw.data();
		mi.arguments_metadata = meta.data();
		mi.default_argument_count = (uint32_t)defaults.size();
		mi.default_arguments = defaults.data();
		api.classdb_register_extension_class_method(api.library, name.ptr(), &mi);
	}
	for (const Property &p : c.properties) {
		Info info(p.name, p.type, nullptr, false, p.setter ? kUsageDefault : kUsageEditor);
		Name setter(p.setter ? p.setter : ""), getter(p.getter);
		api.classdb_register_extension_class_property(api.library, name.ptr(), &info.raw, setter.ptr(), getter.ptr());
	}
	for (const Signal &s : c.signals) {
		Name signal(s.name);
		std::deque<Info> args;
		std::vector<GDExtensionPropertyInfo> raw;
		for (const Arg &a : s.args) raw.push_back(args.emplace_back(a.name, a.type, a.type == GDEXTENSION_VARIANT_TYPE_OBJECT ? s.arg_class : nullptr).raw);
		api.classdb_register_extension_class_signal(api.library, name.ptr(), signal.ptr(), raw.data(), (GDExtensionInt)raw.size());
	}
}

void unregister_class(const Class &c) {
	Name name(c.name);
	api.classdb_unregister_extension_class(api.library, name.ptr());
}

Var call_static(const char *cls, const char *method, int64_t hash, GDExtensionVariantType returns, std::initializer_list<Var> args) {
	Name c(cls), m(method);
	GDExtensionMethodBindPtr bind = api.classdb_get_method_bind(c.ptr(), m.ptr(), hash);
	if (!bind) {
		error(std::string("this Godot has no ") + cls + "." + method);
		return Var();
	}
	// Zeroed memory is an empty value of every type used here.
	struct Slot {
		alignas(8) uint8_t d[16] = {};
	} values[4], result;
	GDExtensionConstTypePtr p[4];
	size_t n = 0;
	for (const Var &a : args) {
		to_type[a.type()](values[n].d, const_cast<GDExtensionVariantPtr>(a.ptr()));
		p[n] = values[n].d;
		n++;
	}
	api.object_method_bind_ptrcall(bind, nullptr, p, result.d);
	n = 0;
	for (const Var &a : args) {
		if (destroy_type[a.type()]) destroy_type[a.type()](values[n].d);
		n++;
	}
	Var out = Var::from_ptr(returns, result.d);
	if (destroy_type[returns]) destroy_type[returns](result.d);
	return out;
}

void error(const std::string &message) { api.print_error(message.c_str(), "cav_runtime", "cav_runtime", 0, false); }

} // namespace gd
