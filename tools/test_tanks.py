"""Self-check of tanks.lua's message (needs lupa): python -I tools/test_tanks.py"""
import lupa, pathlib
L = lupa.LuaRuntime()
M = L.execute((pathlib.Path(__file__).parent.parent / 'mod/CoopProbe/Scripts/tanks.lua').read_text(encoding='utf-8'))
t = M.parse("rtk|2,1,3,120,0,Ana Ruiz;-1,0,0,0,0,")
assert t[1].CloneID == 2 and t[1].IsFemale is True and t[1].CloneTier == 3 and t[1].Experience == 120 and t[1].Name == "Ana Ruiz"
assert t[2].CloneID == -1 and t[2].IsFemale is False and t[2].Name == ""
for bad in ["rtk|", "rtk|2,1,3", "rtk|x,1,3,1,0,a", "nope|2,1,3,1,0,a", "rtk|" + ";".join(["-1,0,0,0,0,"] * 17)]:
    assert M.parse(bad) is None, bad
assert M.clean("a|b;c,d\ne") == "a b c d e"
assert len(M.clean("x" * 80)) == 40
assert M.parse("rtk|5,0,1,0,2," + M.clean("Jo;|,n")).__getitem__(1).Name == "Jo   n"
print("tanks.lua self-check ok")
