"""Self-check of guests.lua's file format (needs lupa): python -I tools/test_guests.py"""
import lupa, tempfile, pathlib
d = tempfile.mkdtemp().replace('\\', '/')
L = lupa.LuaRuntime()
L.execute("COOP_BASE='%s/'; GT_loop=function() end" % d)
M = L.execute((pathlib.Path(__file__).parent.parent / 'mod/CoopProbe/Scripts/guests.lua').read_text(encoding='utf-8'))
open(d + '/guests_save.txt', 'w').write('gabc|Hopkins|7|1|2|-1|55.0\nbad line\n')
t = M.load()
r = t['gabc']
assert r.name == 'Hopkins' and r.clone == 7 and r.female and r.tier == 2 and r.ability == -1 and r.hp == 55.0
assert t['bad'] is None
L.execute("""
local M = ...
local pawn = { CurrentName = 'Fa|ber', PlayerIsFemale = false, PlayerCloneTier = 1, PlayerCloneID = 4, AlienAbilityID = 3, Health = 80, IsDead = false, IsValid = function() return true end }
M.ids.x = { id = 'gnew', pc = { IsValid = function() return true end, Pawn = pawn } }
M.save(print)
""", M)
t = M.load()
assert t['gnew'].name == 'Faber' and t['gnew'].clone == 4 and t['gnew'].ability == 3 and t['gnew'].hp == 80 and t['gabc'].name == 'Hopkins'
print('guests.lua self-check ok')
