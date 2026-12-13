/* pobengine: runs a Lua script on Path of Building's own lua51.dll (PoB's LuaJIT build understands
 * PoB's extra syntax such as += and continue, which stock LuaJIT does not).
 * usage: pobengine.exe "<PoB folder>" "<script.lua>" [args...]
 * The DLL is loaded at runtime by name lookup of the plain Lua C API only, so any PoB update keeps working.
 * Extra globals for the script: HostSleep(ms), HostAlive(pid) -> bool.
 */
#ifdef _WIN32
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#else
#include <dlfcn.h>
#include <unistd.h>
#include <signal.h>
#include <time.h>
#endif
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

typedef struct lua_State lua_State;
typedef int (*lua_CFunction)(lua_State *L);
typedef double lua_Number;
#define LUA_GLOBALSINDEX (-10002)

static lua_State *(*p_luaL_newstate)(void);
static void (*p_luaL_openlibs)(lua_State *);
static int (*p_luaL_loadfile)(lua_State *, const char *);
static int (*p_lua_pcall)(lua_State *, int, int, int);
static const char *(*p_lua_tolstring)(lua_State *, int, size_t *);
static void (*p_lua_settop)(lua_State *, int);
static void (*p_lua_pushstring)(lua_State *, const char *);
static void (*p_lua_setfield)(lua_State *, int, const char *);
static void (*p_lua_createtable)(lua_State *, int, int);
static void (*p_lua_rawseti)(lua_State *, int, int);
static void (*p_lua_pushcclosure)(lua_State *, lua_CFunction, int);
static lua_Number (*p_lua_tonumber)(lua_State *, int);
static void (*p_lua_pushboolean)(lua_State *, int);
static int (*p_lua_gettop)(lua_State *);

static int host_sleep(lua_State *L) {
	int ms = (int)p_lua_tonumber(L, 1);
	if (ms < 0) ms = 0;
#ifdef _WIN32
	Sleep((DWORD)ms);
#else
	struct timespec ts = { ms / 1000, (long)(ms % 1000) * 1000000L };
	nanosleep(&ts, NULL);
#endif
	return 0;
}

static int host_alive(lua_State *L) {
	unsigned long pid = (unsigned long)p_lua_tonumber(L, 1);
	int alive = 0;
#ifdef _WIN32
	HANDLE h = OpenProcess(SYNCHRONIZE, FALSE, (DWORD)pid);
	if (h) { alive = WaitForSingleObject(h, 0) == WAIT_TIMEOUT; CloseHandle(h); }
#else
	alive = (kill((pid_t)pid, 0) == 0);
#endif
	p_lua_pushboolean(L, alive);
	return 1;
}

static void fail(const char *msg, const char *detail) {
	fprintf(stderr, "pobengine: %s %s\n", msg, detail ? detail : "");
#ifdef _WIN32
	/* also leave a note next to the exe, since it normally runs hidden */
	char p[MAX_PATH]; DWORD n = GetModuleFileNameA(NULL, p, MAX_PATH);
	if (n > 0 && n < MAX_PATH - 20) {
		char *s = strrchr(p, '\\'); if (s) strcpy(s + 1, "pobengine-error.txt");
		FILE *f = fopen(p, "w"); if (f) { fprintf(f, "%s %s\n", msg, detail ? detail : ""); fclose(f); }
	}
#endif
	exit(1);
}

#ifdef _WIN32
static char *utf8(const wchar_t *w) {
	int n = WideCharToMultiByte(CP_UTF8, 0, w, -1, NULL, 0, NULL, NULL);
	char *s = (char *)malloc(n);
	WideCharToMultiByte(CP_UTF8, 0, w, -1, s, n, NULL, NULL);
	return s;
}
#define LOAD(name) do { *(void **)&p_##name = (void *)GetProcAddress(dll, #name); if (!p_##name) fail("lua51.dll lacks", #name); } while (0)
int wmain(int argc, wchar_t **wargv) {
	if (argc < 3) fail("usage:", "pobengine.exe <PoB folder> <script.lua> [args]");
	const wchar_t *pobdir = wargv[1];
	if (!SetCurrentDirectoryW(pobdir)) fail("can't open PoB folder", utf8(pobdir));
	SetDllDirectoryW(pobdir); /* lets lua51.dll find vcruntime140.dll, and C modules find lua51.dll */
	wchar_t dllpath[MAX_PATH * 2];
	_snwprintf(dllpath, MAX_PATH * 2, L"%s\\lua51.dll", pobdir);
	HMODULE dll = LoadLibraryW(dllpath);
	if (!dll) fail("can't load lua51.dll from the PoB folder", utf8(pobdir));
	char **argv = (char **)malloc(sizeof(char *) * argc);
	for (int i = 0; i < argc; i++) argv[i] = utf8(wargv[i]);
#else
#define LOAD(name) do { *(void **)&p_##name = dlsym(dll, #name); if (!p_##name) fail("lua lib lacks", #name); } while (0)
int main(int argc, char **argv) {
	if (argc < 3) fail("usage:", "pobengine <PoB folder> <script.lua> [args]");
	if (chdir(argv[1]) != 0) fail("can't open PoB folder", argv[1]);
	const char *lib = getenv("POBENGINE_LUALIB");
	void *dll = dlopen(lib ? lib : "libluajit-5.1.so.2", RTLD_NOW | RTLD_GLOBAL);
	if (!dll) fail("can't load lua library", dlerror());
#endif
	LOAD(luaL_newstate); LOAD(luaL_openlibs); LOAD(luaL_loadfile); LOAD(lua_pcall);
	LOAD(lua_tolstring); LOAD(lua_settop); LOAD(lua_pushstring); LOAD(lua_setfield);
	LOAD(lua_createtable); LOAD(lua_rawseti); LOAD(lua_pushcclosure); LOAD(lua_tonumber);
	LOAD(lua_pushboolean); LOAD(lua_gettop);

	lua_State *L = p_luaL_newstate();
	if (!L) fail("luaL_newstate failed", NULL);
	p_luaL_openlibs(L);
	p_lua_pushcclosure(L, host_sleep, 0); p_lua_setfield(L, LUA_GLOBALSINDEX, "HostSleep");
	p_lua_pushcclosure(L, host_alive, 0); p_lua_setfield(L, LUA_GLOBALSINDEX, "HostAlive");
	/* arg table like the standalone interpreter: arg[0] = script, arg[1..] = extra args */
	p_lua_createtable(L, argc, 0);
	for (int i = 2; i < argc; i++) { p_lua_pushstring(L, argv[i]); p_lua_rawseti(L, -2, i - 2); }
	p_lua_setfield(L, LUA_GLOBALSINDEX, "arg");
	if (p_luaL_loadfile(L, argv[2]) != 0) fail("can't load script:", p_lua_tolstring(L, -1, NULL));
	if (p_lua_pcall(L, 0, 0, 0) != 0) fail("script error:", p_lua_tolstring(L, -1, NULL));
	return 0;
}
