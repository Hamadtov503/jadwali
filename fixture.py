import json,sys,os,uuid,datetime as D
d=sys.argv[1]; os.makedirs(d,exist_ok=True)
C=[("أول متوسط","blue"),("ثاني متوسط","green"),("ثالث متوسط","orange"),("رابع أ","purple")]
cs=[dict(id=str(uuid.uuid4()).upper(),name=n,color=c) for n,c in C]
t=D.date.today(); sun=t-D.timedelta(days=(t.weekday()+1)%7)
items=[];prep={};rec=[]
for k,(w,p) in enumerate([(0,1),(0,3),(0,5),(0,7),(1,1),(1,3),(1,4),(1,7),(2,2),(2,5),(2,6),(3,1),(3,4),(3,6),(4,2),(4,3),(4,7)]):
    c=cs[k%4]; key=f"{sun+D.timedelta(days=w)}-{p}"
    items.append(dict(id=str(uuid.uuid4()).upper(),subject="اللغة الإنجليزية",weekday=w,start=0,end=0,room="",teacher="",color=c["color"],period=p,classID=c["id"],className=c["name"]))
    prep[key]= k<9 and k!=2
    if k<5: rec.append(key)
json.dump(dict(items=items,isExample=False,rev=9,settings=dict(classes=cs,subjects=["اللغة الإنجليزية"])),open(d+"/classes.json","w"))
json.dump(dict(lessons=[],prepared=prep,recorded=rec),open(d+"/madrasati.json","w"))
