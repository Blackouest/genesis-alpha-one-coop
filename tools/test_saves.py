"""Self-check of saves.lua's game list (needs lupa): python -I tools/test_saves.py"""
import lupa, tempfile, pathlib, os
d = tempfile.mkdtemp().replace('\\', '/') + '/'
L = lupa.LuaRuntime()
L.execute("GT_loop=function() end")
M = L.execute((pathlib.Path(__file__).parent.parent / 'mod/CoopProbe/Scripts/saves.lua').read_text(encoding='utf-8'))
M.base = d
log = L.eval("function() end")
def put(x): open(d + 'Savegame2.sav', 'wb').write(x)
def get(n): return open(d + n, 'rb').read()
put(b'A'); M.sync(log)
assert get('CoopSave_1.sav') == b'A' and M.read().current == 1
M.new_game(log); put(b'B'); M.sync(log)
assert get('CoopSave_2.sav') == b'B' and get('CoopSave_1.sav') == b'A' and len(M.read().slots) == 2
assert M.use(log, 1) and get('Savegame2.sav') == b'A' and M.read().current == 1
os.remove(d + 'Savegame2.sav'); M.sync(log)
idx = M.read()
assert idx.current == 0 and len(idx.slots) == 1 and idx.slots[1].n == 2
open(d + 'CoopSaves.txt', 'w').write('current|2\n2|22/12 13:00|Mon vaisseau')
assert M.read().slots[1].name == 'Mon vaisseau'
print('saves.lua self-check ok')
