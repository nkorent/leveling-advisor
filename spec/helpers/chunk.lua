-- Compiles a Lua file once per process and hands out a fresh function each call.
-- A spec builds a new addon for every test, and re-parsing the ~70 addon files is
-- most of the cost of that; the dumped bytecode loads far faster. The function is
-- fresh because callers setfenv it, which would otherwise leak between tests.
local dumps = {}

return function(path)
  local bytes = dumps[path]
  if not bytes then
    bytes = string.dump(assert(loadfile(path)))
    dumps[path] = bytes
  end
  return assert(loadstring(bytes, "@" .. path))
end
