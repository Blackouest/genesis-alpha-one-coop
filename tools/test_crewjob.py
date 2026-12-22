"""Self-check of crewjob.lua's message and matching (needs lupa): python -I tools/test_crewjob.py"""
import lupa, pathlib
L = lupa.LuaRuntime()
M = L.execute((pathlib.Path(__file__).parent.parent / 'mod/CoopProbe/Scripts/crewjob.lua').read_text(encoding='utf-8'))
e = M.parse("cjob|-4260,-280,-640,0,-200000;-10307,-100,-")
assert e[1].x == -4260 and e[1].key == "-640,0,-200000" and e[2].key is None
for bad in ["cjob|1,2", "cjob|1,2,abc", "nope|1,2,-"]:
    assert M.parse(bad) is None, bad
spots = L.eval("{ { x = -10200, y = 6 }, { x = -4220, y = -359 } }")
m = M.match(e, spots)
assert m[1] == 2 and m[2] == 1
assert M.jobs_of("-4260,-280,-640,0,-200000;-1,2,-") == "-640,0,-200000;-"
assert M.jobs_of("1,2,-640,0,-200000") != M.jobs_of("1,2,-1728,192,-200000")
print("crewjob.lua self-check ok")
