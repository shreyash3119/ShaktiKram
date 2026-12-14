#!/usr/bin/env python3
"""Checks that every field the app sends for a table exists as a column on the server (the server refuses unknown
fields with `validation_failed: unknown or protected field(s)`). Run from the repository root:
    python3 backend/scripts/audit_app_fields.py
It reads backend/supabase/migrations/*.sql and the payload maps in application/lib. It lists fields that come from a
migration file that may not be applied yet. Heuristic: payloads built in unusual ways may be missed. Exit code 1 on a
mismatch."""
import re,glob,os,sys,json
mig=sorted(glob.glob('backend/supabase/migrations/*.sql'))
cols={}      # table -> {col: file}
def add(t,c,f): cols.setdefault(t,{}).setdefault(c,os.path.basename(f))
kw={'constraint','primary','unique','check','foreign'}
for f in mig:
    s=open(f).read()
    s=re.sub(r'--[^\n]*','',s)
    for m in re.finditer(r'create table (?:if not exists )?(?:public\.)?(\w+)\s*\((.*?)\n\)\s*;',s,re.S|re.I):
        t,body=m.group(1),m.group(2)
        depth=0;cur='';parts=[]
        for ch in body:
            if ch=='(':depth+=1
            if ch==')':depth-=1
            if ch==',' and depth==0: parts.append(cur);cur=''
            else: cur+=ch
        parts.append(cur)
        for p in parts:
            w=p.strip().split()
            if w and w[0].lower() not in kw: add(t,w[0].strip('"'),f)
    for m in re.finditer(r'alter table (?:only )?(?:public\.)?(\w+)(.*?);',s,re.S|re.I):
        for c in re.finditer(r'add column (?:if not exists )?(\w+)',m.group(2),re.I): add(m.group(1),c.group(1),f)
        for c in re.finditer(r'rename column (\w+) to (\w+)',m.group(2),re.I): add(m.group(1),c.group(2),f)
        for c in re.finditer(r'drop column (?:if exists )?(\w+)',m.group(2),re.I): cols.get(m.group(1),{}).pop(c.group(1),None)
# Flutter payload keys
app={}
protected={'rev','created_at','updated_at','device_id','deleted_at'}
for f in glob.glob('application/lib/**/*.dart',recursive=True):
    s=open(f).read()
    consts=dict(re.findall(r"(?:const|final)\s+(?:String\s+)?(_?\w+)\s*=\s*'(\w+)';",s))
    for m in re.finditer(r'(?:PendingChange\.(?:upsert|newVersion)|\.upsert|\.apply)\(\s*(\'?\w+\'?)\s*,\s*\{',s):
        ent=m.group(1).strip("'"); ent=consts.get(ent,ent)
        i=m.end(); depth=1; j=i
        while depth and j<len(s):
            if s[j]=='{':depth+=1
            elif s[j]=='}':depth-=1
            j+=1
        body=s[i:j-1]
        # top level keys
        d=0;top=''
        for ch in body:
            if ch in '{[(':d+=1
            if ch in '}])':d-=1
            top+=ch if d==0 or ch in '{[(}])' and d<=1 else ('' )
        # simpler: regex keys at depth 0
        d=0;k=[];buf=''
        for idx,ch in enumerate(body):
            if ch in '{[(':d+=1
            elif ch in '}])':d-=1
            elif d==0: buf+=ch
        keys=re.findall(r"(?:^|[{,\n)])\s*'(\w+)'\s*:",buf)
        app.setdefault(ent,{}).setdefault(os.path.relpath(f,'application/lib'),set()).update(keys)
    for m in re.finditer(r'PendingChange\.(?:upsert|newVersion)\(\s*(\w+)',s): pass
bad=0
for ent,files in sorted(app.items()):
    if ent not in cols: 
        print('ENTITY NOT A TABLE?',ent,list(files)[:2]); continue
    for f,keys in files.items():
        for k in sorted(keys):
            if k in protected or k not in cols[ent]:
                print('MISMATCH',ent,k,'<-',f); bad+=1
            elif cols[ent][k].startswith('20261211'):
                print('NEEDS PENDING MIGRATION',cols[ent][k],ent,k)
print('mismatches',bad)

sys.exit(1 if bad else 0)
