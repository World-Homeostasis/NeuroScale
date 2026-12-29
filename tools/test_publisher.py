from publisher import *
with tempfile.TemporaryDirectory() as temp:
    p=Path(temp)/'draft'
    shutil.copytree(ROOT,p,ignore=shutil.ignore_patterns('.git','.local','_site','__pycache__'))
    d=read(p/'examples/demo.json')
    d['scale_id']='fiction'
    def change(mode,n):
        d['version']=n
        stage(p,[(mode,d,{'changelog':'演示'})])
        return v.load('index.json')['scales']
    change('新增',1);change('更新',2)
    try:change('更新',2)
    except ValueError:pass
    else:raise AssertionError('duplicate')
    items=change('下架',2)
    assert all(x['withdrawn'] for x in items if x['scale_id']=='fiction')
    assert not change('恢复',3)[-1]['withdrawn']
    assert read(p/'scales/fiction/1.json')['version']==1
print('Publish, update, collision, withdraw and restore passed')

