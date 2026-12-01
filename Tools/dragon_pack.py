"""Power of the Dragon Father pictures (02.12.26, Warlockk2023's first batch) into waffel.icons.lod.

    python Tools/dragon_pack.py <in waffel.icons.lod> <out waffel.icons.lod>

Art/DragonFather/*.png (cyan 0,252,252 background) go in under their file names: icons dfsword,
dfshield, dfcrown, dfboots, dfglove, dfneck, dfeyeq (Quiet Eye: the yellow eye), dfeyes (Still Eye: the orange slit-pupil eye, as on its HoMM 3 card); paperdoll pictures dfcrownv1-v5 and
dfbootsv1, v2, v4, v5 (minotaurs wear no boots, as Ranger Boots' 7item117 has no v3).
"""
import sys, os, glob
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from PIL import Image
from robe_pack import to_blob, pack

ART = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'Art', 'DragonFather')
new = {}
for f in sorted(glob.glob(os.path.join(ART, '*.png'))):
    name = os.path.splitext(os.path.basename(f))[0].lower()
    new[name] = to_blob(Image.open(f), name)
pack(sys.argv[1], sys.argv[2], new)
print(len(new), 'pictures:', ' '.join(new))
