#pragma once

#include <amx/amx.h>

namespace mysqlcomponent::amx {

/**
 * @brief      The AMX functions of the server, from the table open.mp's Pawn component and SA-MP hand
 *             to plugins in the same order, so the component and the legacy plugin call scripts alike.
 */
enum Export {
	ExportExec = 7,
	ExportFindPublic = 9,
	ExportGetAddr = 13,
	ExportGetPublic = 15,
	ExportPush = 29,
	ExportPushArray = 30,
	ExportPushString = 31,
	ExportRegister = 33,
	ExportRelease = 34,
	ExportCount = 44
};

void use(void* const* table);
bool ready();

int Exec(AMX* amx, cell* result, int index);
int FindPublic(AMX* amx, const char* name, int* index);
int GetAddr(AMX* amx, cell address, cell** physical);
int GetPublic(AMX* amx, int index, char* name);
int Push(AMX* amx, cell value);
int PushArray(AMX* amx, cell* address, cell** physical, const cell* array, int cells);
int PushString(AMX* amx, cell* address, cell** physical, const char* text, int pack, int wide);
int Register(AMX* amx, const AMX_NATIVE_INFO* natives, int count);
int Release(AMX* amx, cell address);

}
