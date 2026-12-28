// The little of the GDExtension C API this addon needs: a Variant that owns itself, and class
// registration from tables. Built against the 4.3 interface, which every later 4.x keeps.
//
// SPDX-License-Identifier: Apache-2.0
#pragma once

#include <cstdint>
#include <string>
#include <string_view>
#include <utility>
#include <vector>

#include "gdextension_interface.h"

namespace gd {

// Every interface function used, loaded once in init(). X(type, name)
#define GD_FUNCTIONS(X)                                                                        \
	X(GDExtensionInterfacePrintError, print_error)                                               \
	X(GDExtensionInterfacePrintWarning, print_warning)                                           \
	X(GDExtensionInterfaceVariantNewCopy, variant_new_copy)                                      \
	X(GDExtensionInterfaceVariantNewNil, variant_new_nil)                                        \
	X(GDExtensionInterfaceVariantDestroy, variant_destroy)                                       \
	X(GDExtensionInterfaceVariantCall, variant_call)                                             \
	X(GDExtensionInterfaceVariantConstruct, variant_construct)                                   \
	X(GDExtensionInterfaceVariantSetKeyed, variant_set_keyed)                                    \
	X(GDExtensionInterfaceVariantGetKeyed, variant_get_keyed)                                    \
	X(GDExtensionInterfaceVariantSetIndexed, variant_set_indexed)                                \
	X(GDExtensionInterfaceVariantGetIndexed, variant_get_indexed)                                \
	X(GDExtensionInterfaceVariantGetType, variant_get_type)                                      \
	X(GDExtensionInterfaceVariantStringify, variant_stringify)                                   \
	X(GDExtensionInterfaceGetVariantFromTypeConstructor, get_variant_from_type_constructor)      \
	X(GDExtensionInterfaceGetVariantToTypeConstructor, get_variant_to_type_constructor)          \
	X(GDExtensionInterfaceVariantGetPtrDestructor, variant_get_ptr_destructor)                   \
	X(GDExtensionInterfaceStringNewWithUtf8CharsAndLen, string_new_with_utf8_chars_and_len)      \
	X(GDExtensionInterfaceStringToUtf8Chars, string_to_utf8_chars)                               \
	X(GDExtensionInterfaceStringNameNewWithUtf8Chars, string_name_new_with_utf8_chars)           \
	X(GDExtensionInterfacePackedByteArrayOperatorIndex, packed_byte_array_operator_index)        \
	X(GDExtensionInterfacePackedByteArrayOperatorIndexConst, packed_byte_array_operator_index_const) \
	X(GDExtensionInterfacePackedFloat32ArrayOperatorIndex, packed_float32_array_operator_index)  \
	X(GDExtensionInterfaceGlobalGetSingleton, global_get_singleton)                              \
	X(GDExtensionInterfaceObjectMethodBindPtrcall, object_method_bind_ptrcall)                   \
	X(GDExtensionInterfaceObjectDestroy, object_destroy)                                         \
	X(GDExtensionInterfaceObjectSetInstance, object_set_instance)                                \
	X(GDExtensionInterfaceRefSetObject, ref_set_object)                                          \
	X(GDExtensionInterfaceClassdbConstructObject, classdb_construct_object)                      \
	X(GDExtensionInterfaceClassdbGetMethodBind, classdb_get_method_bind)                         \
	X(GDExtensionInterfaceClassdbRegisterExtensionClass3, classdb_register_extension_class3)     \
	X(GDExtensionInterfaceClassdbRegisterExtensionClassMethod, classdb_register_extension_class_method) \
	X(GDExtensionInterfaceClassdbRegisterExtensionClassProperty, classdb_register_extension_class_property) \
	X(GDExtensionInterfaceClassdbRegisterExtensionClassSignal, classdb_register_extension_class_signal) \
	X(GDExtensionInterfaceClassdbUnregisterExtensionClass, classdb_unregister_extension_class)   \
	X(GDExtensionInterfaceGetLibraryPath, get_library_path)                                      \
	X(GDExtensionsInterfaceEditorHelpLoadXmlFromUtf8CharsAndLen, editor_help_load_xml_from_utf8_chars_and_len)

struct Api {
#define X(type, name) type name = nullptr;
	GD_FUNCTIONS(X)
#undef X
	GDExtensionClassLibraryPtr library = nullptr;
};
extern Api api;

/// Loads the interface; false when this Godot lacks a function (older than 4.3).
bool init(GDExtensionInterfaceGetProcAddress get_proc, GDExtensionClassLibraryPtr library);

/// A StringName for as long as the call that takes it.
class Name {
public:
	explicit Name(const char *s) { api.string_name_new_with_utf8_chars(d_, s); }
	~Name();
	Name(const Name &) = delete;
	Name &operator=(const Name &) = delete;
	GDExtensionStringNamePtr ptr() { return d_; }

private:
	alignas(8) uint8_t d_[8];
};

/// A Variant. Sized for double-precision builds of Godot too.
class Var {
public:
	Var() { api.variant_new_nil(d_); }
	Var(bool v);
	Var(int64_t v);
	Var(double v);
	Var(std::string_view s);
	Var(const std::string &s) : Var(std::string_view(s)) {}
	Var(const char *s) : Var(std::string_view(s)) {}
	Var(const Var &o) { api.variant_new_copy(d_, o.d_); }
	Var(Var &&o) noexcept : Var() { std::swap(d_, o.d_); }
	Var &operator=(Var o) noexcept {
		std::swap(d_, o.d_);
		return *this;
	}
	~Var() { api.variant_destroy(d_); }

	static Var copy_of(GDExtensionConstVariantPtr p) {
		Var v;
		api.variant_destroy(v.d_);
		api.variant_new_copy(v.d_, p);
		return v;
	}
	/// From a value as ptrcall passes it (`type` NIL: a Variant).
	static Var from_ptr(GDExtensionVariantType type, GDExtensionConstTypePtr p);
	/// An object; for a RefCounted this holds a reference.
	static Var object(GDExtensionObjectPtr o);
	static Var empty(GDExtensionVariantType type);
	static Var dict() { return empty(GDEXTENSION_VARIANT_TYPE_DICTIONARY); }
	static Var array(int64_t size = 0);
	static Var bytes(const void *data, size_t size);
	static Var floats(const std::vector<float> &v);

	GDExtensionVariantType type() const { return api.variant_get_type(d_); }
	bool is(GDExtensionVariantType t) const { return type() == t; }
	bool is_nil() const { return is(GDEXTENSION_VARIANT_TYPE_NIL); }
	bool is_text() const { return is(GDEXTENSION_VARIANT_TYPE_STRING) || is(GDEXTENSION_VARIANT_TYPE_STRING_NAME) || is(GDEXTENSION_VARIANT_TYPE_NODE_PATH); }
	bool is_dict() const { return is(GDEXTENSION_VARIANT_TYPE_DICTIONARY); }
	bool to_bool() const;
	int64_t to_int() const;
	double to_float() const;
	std::string str() const; // any type, as str() gives it
	std::string to_bytes() const; // a PackedByteArray's

	Var call(const char *method, std::initializer_list<Var> args = {}) const;
	int64_t size() const { return call("size").to_int(); }
	Var get(const Var &key) const; // nil when it is not there
	Var at(int64_t i) const;
	void set(const Var &key, const Var &value);
	void set_at(int64_t i, const Var &value);

	/// Moves out to a Variant Godot hands over uninitialised, or as a ptrcall result.
	void ret(GDExtensionUninitializedVariantPtr r) const { api.variant_new_copy(r, d_); }
	void ret_ptr(GDExtensionVariantType type, GDExtensionTypePtr r) const;

	GDExtensionConstVariantPtr ptr() const { return d_; }
	GDExtensionVariantPtr ptr() { return d_; }

private:
	alignas(8) uint8_t d_[40];
};

struct Arg {
	const char *name;
	GDExtensionVariantType type; // NIL: any Variant
};

/// A bound method: `call` gets every argument, defaults filled in, of the declared types.
struct Method {
	const char *name;
	Var (*call)(void *self, const Var *args);
	GDExtensionVariantType returns; // NIL: nothing
	const char *returns_class; // for OBJECT
	std::vector<Arg> args;
	std::vector<Var> defaults; // of the last arguments
	bool is_static = false;
	bool returns_variant = false;
};

struct Property {
	const char *name;
	GDExtensionVariantType type;
	const char *setter; // null: read only
	const char *getter;
};

struct Signal {
	const char *name;
	std::vector<Arg> args;
	const char *arg_class = nullptr; // of an OBJECT argument
};

struct Class {
	const char *name;
	const char *parent;
	bool abstract;
	bool exposed;
	void *(*create)();
	void (*destroy)(void *);
	std::vector<Method> methods;
	std::vector<Property> properties;
	std::vector<Signal> signals;
};

/// Registers a class. `c` must live until unregister_class(), and is best never destroyed: a
/// static's destructor runs after the engine is gone, or after this library is.
void register_class(const Class &c);
void unregister_class(const Class &c);
/// A new object of `c` around `instance`.
GDExtensionObjectPtr construct(const Class &c, void *instance);

/// Calls a static method of an engine class (`hash` from extension_api.json).
Var call_static(const char *cls, const char *method, int64_t hash, GDExtensionVariantType returns, std::initializer_list<Var> args);

void error(const std::string &message);

} // namespace gd
