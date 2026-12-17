"""Syntax-check the mod's Lua files with an embedded Lua 5.4 (pip install lupa).
Usage: python3 -I tools/check_lua.py mod/CoopProbe/Scripts"""
import sys, pathlib
import lupa.lua54 as l
rt = l.LuaRuntime()
check = rt.eval("function(src, name) local f, err = load(src, name); return err end")
bad = 0
for p in sorted(pathlib.Path(sys.argv[1]).glob("*.lua")):
    err = check(p.read_text(encoding="utf-8"), "@" + p.name)
    if err:
        bad += 1; print("FAIL", err)
print(f"{'ok' if not bad else str(bad) + ' failing'}")
sys.exit(1 if bad else 0)
