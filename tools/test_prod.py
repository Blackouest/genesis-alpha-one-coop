"""Self-check of prod.lua's message format (needs lupa): python -I tools/test_prod.py"""
import lupa, pathlib
L = lupa.LuaRuntime()
L.execute("GT_loop=function() end")
M = L.execute((pathlib.Path(__file__).parent.parent / 'mod/CoopProbe/Scripts/prod.lua').read_text(encoding='utf-8'))
it = L.eval("{ Category = 3, ItemId = 12, Tier = 0, Amount = -1 }")
msg = M.encode("clone", "-1152,384,0", it)
assert msg == "prod|clone|-1152,384,0|3|12|0|-1", msg
kind, key, back = M.decode(msg)
assert kind == "clone" and key == "-1152,384,0" and back.ItemId == 12 and back.Amount == -1
for bad in ["prod|boom|1,2,3|1|1|1|1", "prod|clone|1,2|1|1|1|1", "prod|clone|1,2,3|300|1|1|1", "prod|clone|1,2,3|1|x|1|1"]:
    assert M.decode(bad) is None, bad
assert M.encode("refine", "1,2,3", 7) == "prod|refine|1,2,3|7"
k, key, n = M.decode("prod|refine|1,2,3|7"); assert k == "refine" and n == 7
assert M.encode("gate", "1,2,3", True) == "prod|gate|1,2,3|"
k, key, v = M.decode("prod|gate|1,2,3|"); assert k == "gate" and v is True
for bad in ["prod|refine|1,2,3|", "prod|refine|1,2,3|x", "prod|gate|1,2,3|5", "prod|work|1,2,3|7"]:
    assert M.decode(bad) is None, bad
k, key, v = M.decode("prod|rescue|1,2,3|"); assert k == "rescue" and v is True
print("prod.lua self-check ok")
