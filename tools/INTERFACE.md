# Tooling contract (Node 24, ES modules, zero dependencies)

- `tools/luau/index.mjs` exports
  - `parse(source, filename) -> AST` (throws `LuauSyntaxError` with line/column)
  - `lint(ast, { filename, globals }) -> [{ line, column, severity, rule, message }]`
  - `createVM({ globals }) -> vm`, one VM per simulated machine (server, or one client)
    - `vm.compile(source, chunkname) -> LuaFunction`
    - `vm.run(fn, args[]) -> thread` starts a coroutine and runs until it yields or ends
    - `vm.resume(thread, args[]) -> { status: "yielded"|"dead"|"error", values, error }`
    - `vm.call(fn, args[]) -> results[]` for calls that must not yield (metamethods, callbacks from host code)
- Values: nil = `undefined`; boolean, number, string = JS primitives; tables = `LuaTable` (`get(k)`, `set(k, v)`, `length()`, iteration `entries()`),
  functions = `LuaFunction`. Host functions: `hostFn(name, (args, vm, thread) => results[] | single value)`; to yield from host code return `YIELD`
  after storing the thread; it is later continued with `vm.resume(thread, values)`.
- Host objects (Instance, Vector3, CFrame, signals, enums) are JS classes extending `Userdata` with
  `luaIndex(key, vm)`, `luaNewIndex(key, value, vm)`, `luaTypeName` (what `typeof` returns), `luaToString()`,
  and optional `luaAdd/luaSub/luaMul/luaDiv/luaUnm/luaEq/luaLt/luaLe/luaLen/luaCall(a, b)`, `luaIter()`.
- VM details worth knowing
  - `createVM({ globals, clock, time, onHostError })`: `clock()` feeds `os.clock`, `time()` feeds `os.time`/`os.date`; `onHostError(jsError, luaError)` sees JS bugs that a Luau `pcall` would swallow.
    The standard library (`math`, `string`, `type`, `typeof`, ...) is frozen and compiled in directly, so `globals` cannot override it; `print` and `warn` can be.
  - `vm.compile(source, chunkname, env)`: `env` is an optional object of globals only this chunk sees, e.g. `{ script }`.
  - `vm.run` returns a thread with `status` ("suspended", "dead"), `values` and `error` (a `LuaError` with `value` and `traceback`). `vm.createThread(fn)` makes one without starting it.
  - `nativeFn(name, (a, b) => value)` is the fast `hostFn`: positional arguments; return one bare value, or an array for zero or several results.
  - Host functions that return `YIELD` need a name the compiler knows can yield: `Wait`, `WaitForChild`, `wait`, `Invoke*`, `*Async`, `require`. Others are learned the first time they fail.
  - Throw Luau errors from host code with `throwError(message)`; it adds the current Luau line. `luaCall(args, vm, thread)` works like a `hostFn` body; `luaIter()` returns a JS iterable of `[key, value]` arrays.
- `tools/roblox/index.mjs` exports `createTestGlobals(vm) -> { globals, run(fn, args) -> results[], failures() -> string[], dispose() }` for `tools/test.mjs`.
  `run` drives virtual time until the thread ends and throws its `LuaError`; `failures()` drains errors of other threads. All but `globals` are optional.
  Tests also have `expectError(fn, text?)`, and `expectEq` compares tables by content.
- `tools/roblox/index.mjs` exports `createWorld()`: a server DataModel plus N client DataModels joined by simulated remotes and one virtual clock.
- Commands
  - `node tools/check.mjs [paths]` parse + lint + unknown class/property/enum/service checks; exit 1 on errors
  - `node tools/test.mjs [filter]` runs `tests/*.test.luau` and `tests/*.test.mjs`
  - `node tools/build.mjs` writes `SoundHunter.rbxlx` from `default.project.json`
  - `node tools/preview.mjs` runs the real client UI in the simulator and writes `preview/*.html`
