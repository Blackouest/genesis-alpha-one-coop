"""Self-check of prod.lua's message format (needs lupa): python -I tools/test_prod.py"""
import lupa, pathlib
L = lupa.LuaRuntime()
M = L.execute((pathlib.Path(__file__).parent.parent / 'mod/CoopProbe/Scripts/prod.lua').read_text(encoding='utf-8'))
it = L.eval("{ Category = 3, ItemId = 12, Tier = 0, Amount = -1 }")
msg = M.encode("clone", "-1152,384,0", it)
assert msg == "prod|clone|-1152,384,0|3|12|0|-1", msg
kind, key, back = M.decode(msg)
assert kind == "clone" and key == "-1152,384,0" and back.ItemId == 12 and back.Amount == -1
for bad in ["prod|boom|1,2,3|1|1|1|1", "prod|clone|1,2|1|1|1|1", "prod|clone|1,2,3|300|1|1|1", "prod|clone|1,2,3|1|x|1|1"]:
    assert M.decode(bad) is None, bad
print("prod.lua self-check ok")
