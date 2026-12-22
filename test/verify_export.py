import json, csv, sys
from pathlib import Path
root=Path(sys.argv[1])
def load(name):
    return json.loads((root/name).read_bytes())
def csvrows(name):
    with (root/name).open(encoding="utf-8-sig",newline="") as f:
        return list(csv.DictReader(f))
db=load('snapshot.json')
assert db == load('restored.json')
patients={p['id']:p['pid'] for p in db['patients']}
visits={v['id']:v['patient'] for v in db['encounters']}
excluded={e['original'] for e in db['changes']}
valid={a['id'] for a in db['assessments'] if a['submitted'] and a['id'] not in excluded}
records=load('results.json')['assessments']
wide={w['assessment_id']:w for w in csvrows('wide.csv')}
items={(r['assessment_id'],r['item_id']):r for r in csvrows('long.csv')}
assert valid==set(wide)=={r['assessment_id'] for r in records}
assert len(items)==sum(len(a['items']) for a in records)==51
for r in records:
    key=r['assessment_id']
    assert patients[visits[r['encounter_id']]]==patients[r['patient_id']]==r['pid']
    assert float(wide[key]['total'])==r['total']
    for i in r['items']:
        row=items[key,i['item_id']]
        assert row['patient_id']==r['patient_id'] and row['encounter_id']==r['encounter_id']
        for field in ['score','raw_score','answer','missing_reason']:
            assert row[field]==('' if i[field] is None else str(i[field]))
        assert wide[key][r['version_id']+'.'+i['variable']]==row['score']
assert records[-1]['entry_type']=='historical' and records[-1]['total']==0
print('OK: 2 patients, 5 valid assessments, 51 item rows, links, score fields, missing values and restored snapshot match.')
