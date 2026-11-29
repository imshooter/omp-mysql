#include "amx.hpp"

namespace mysqlcomponent::amx {

namespace {

using ExecFunction = int(AMXAPI*)(AMX*, cell*, int);
using FindPublicFunction = int(AMXAPI*)(AMX*, const char*, int*);
using GetAddrFunction = int(AMXAPI*)(AMX*, cell, cell**);
using GetPublicFunction = int(AMXAPI*)(AMX*, int, char*);
using PushFunction = int(AMXAPI*)(AMX*, cell);
using PushArrayFunction = int(AMXAPI*)(AMX*, cell*, cell**, const cell*, int);
using PushStringFunction = int(AMXAPI*)(AMX*, cell*, cell**, const char*, int, int);
using RegisterFunction = int(AMXAPI*)(AMX*, const AMX_NATIVE_INFO*, int);
using ReleaseFunction = int(AMXAPI*)(AMX*, cell);

void* const* functions = nullptr;

template <typename Function>
Function entry(Export index) {
	return reinterpret_cast<Function>(functions[index]);
}

}

void use(void* const* table) {
	functions = table;
}

bool ready() {
	return functions != nullptr;
}

int Exec(AMX* amx, cell* result, int index) {
	return entry<ExecFunction>(ExportExec)(amx, result, index);
}

int FindPublic(AMX* amx, const char* name, int* index) {
	return entry<FindPublicFunction>(ExportFindPublic)(amx, name, index);
}

int GetAddr(AMX* amx, cell address, cell** physical) {
	return entry<GetAddrFunction>(ExportGetAddr)(amx, address, physical);
}

int GetPublic(AMX* amx, int index, char* name) {
	return entry<GetPublicFunction>(ExportGetPublic)(amx, index, name);
}

int Push(AMX* amx, cell value) {
	return entry<PushFunction>(ExportPush)(amx, value);
}

int PushArray(AMX* amx, cell* address, cell** physical, const cell* array, int cells) {
	return entry<PushArrayFunction>(ExportPushArray)(amx, address, physical, array, cells);
}

int PushString(AMX* amx, cell* address, cell** physical, const char* text, int pack, int wide) {
	return entry<PushStringFunction>(ExportPushString)(amx, address, physical, text, pack, wide);
}

int Register(AMX* amx, const AMX_NATIVE_INFO* natives, int count) {
	return entry<RegisterFunction>(ExportRegister)(amx, natives, count);
}

int Release(AMX* amx, cell address) {
	return entry<ReleaseFunction>(ExportRelease)(amx, address);
}

}
