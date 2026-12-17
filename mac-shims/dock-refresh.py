# Drop the Dock's cached data for one app tile so it re-reads the app's icon.
import plistlib, sys
src, out, url = sys.argv[1], sys.argv[2], sys.argv[3]
d = plistlib.load(open(src, 'rb'))
n = 0
for t in d.get('persistent-apps', []):
    td = t.get('tile-data', {})
    if td.get('file-data', {}).get('_CFURLString') == url:
        for k in ('book', 'dock-extra', 'file-mod-date', 'parent-mod-date'):
            td.pop(k, None)
        t.pop('GUID', None)
        n += 1
plistlib.dump(d, open(out, 'wb'))
print(n)
