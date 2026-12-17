# Builds run/new.plist: same list, only the test icon's switch changed.
import plistlib,sys,copy
on=sys.argv[1]=='on'
c=plistlib.load(open('run/current.plist','rb'));o=plistlib.loads(c['v']);n=copy.deepcopy(o)
hit=[i for i in range(0,len(n),2) if n[i]=={'bundle':{'_0':'test.menuhike.MHHide'}}]
assert len(hit)==1 and type(n[hit[0]+1]['isAllowed']) is bool
n[hit[0]+1]['isAllowed']=on
d=[i for i in range(len(n)) if n[i]!=o[i]];assert d in([],[hit[0]+1]);print('changed entries',d)
plistlib.dump(c,open('run/expected.plist','wb'),fmt=plistlib.FMT_BINARY)
plistlib.dump({'v':plistlib.dumps(n,fmt=plistlib.FMT_BINARY)},open('run/new.plist','wb'),fmt=plistlib.FMT_BINARY)
