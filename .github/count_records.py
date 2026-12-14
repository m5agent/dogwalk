"""Read this job's disposable Simulator data only. Emit aggregate counts, no row contents."""
import json
import pathlib
import sqlite3
import sys
root=pathlib.Path(sys.argv[1])
found=[]
for file in root.rglob('*.store'):
    try:
        db=sqlite3.connect(file.as_uri()+'?mode=ro', uri=True)
        tables={name for name, in db.execute("select name from sqlite_master where type='table'")}
        if 'ZWALKENTITY' not in tables: continue
        counts={t:db.execute('select count(*) from '+t).fetchone()[0]
                for t in ('ZDOGENTITY','ZWALKENTITY','ZWALKEVENTENTITY')}
        counts['events_linked_to_walk']=db.execute("select count(*) from ZWALKEVENTENTITY where ZWALKID is not null").fetchone()[0]
        counts['events_linked_to_dog']=db.execute("select count(*) from ZWALKEVENTENTITY where ZDOGID is not null").fetchone()[0]
        found.append(counts)
        db.close()
    except sqlite3.Error:
        pass
print(json.dumps(found))
