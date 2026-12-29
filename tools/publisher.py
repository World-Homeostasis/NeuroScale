import copy,datetime,hashlib,json,os,queue,shutil,subprocess,tempfile,threading,time,webbrowser
from pathlib import Path
import tkinter as tk
from tkinter import ttk,messagebox,filedialog,simpledialog
import qrcode
import validator as v

ROOT=Path(__file__).resolve().parents[2]/'NeuroScale-Library'
v.R=ROOT
BASE='https://world-homeostasis.github.io/NeuroScale-Library/'
REMOTE='https://github.com/World-Homeostasis/NeuroScale-Library.git'
def call(*args,cwd=ROOT):
    p=subprocess.run(args,cwd=cwd,stdout=subprocess.PIPE,stderr=subprocess.PIPE,encoding='utf8',errors='replace',timeout=120,creationflags=getattr(subprocess,'CREATE_NO_WINDOW',0))
    if p.returncode: raise RuntimeError(p.stderr[-1400:] or p.stdout[-1400:])
    return p.stdout.strip()
def sync():
    call('gh','auth','status','-h','github.com')
    if call('git','remote','get-url','--push','origin')!=REMOTE or call('git','remote','get-url','origin')!=REMOTE or call('git','branch','--show-current')!='main' or call('git','status','--porcelain'):
        raise ValueError('工作目录不干净或仓库地址、分支错误。请先处理冲突。')
    call('git','fetch','origin','main')
    if call('git','rev-list','--count','origin/main..HEAD')!='0': raise ValueError('存在未推送提交，请检查。')
    call('git','merge','--ff-only','origin/main')
    return call('git','rev-parse','HEAD')
def read(path):
    v.R=ROOT
    raw=Path(path).read_bytes()
    v.check(len(raw)<=524288,'超过 512 KiB')
    d=json.loads(raw,object_pairs_hook=v.unique);v.validate(d)
    return d
def write(p,x):
    p.parent.mkdir(parents=True,exist_ok=True)
    p.write_bytes((json.dumps(x,ensure_ascii=False,indent=2,allow_nan=False)+'\n').encode())
def stage(root,changes):
    v.R=root
    r=v.load('registry.json');now=datetime.datetime.now(datetime.timezone.utc).isoformat()
    r['updated_at']=now;paths=['registry.json','index.json','CHANGELOG.md']
    for mode,d,m in changes:
        i=d['scale_id'];n=d['version'];k=f'{i}@{n}'
        latest=max([int(s.split('@')[1]) for s in r['entries'] if s.startswith(i+'@')],default=0)
        if mode=='下架':
            v.check(n==latest,'已有更新版本，请刷新后再操作')
            for key,entry in r['entries'].items():
                if key.startswith(i+'@'):entry.update(withdrawn=True,updated_at=now)
        else:
            v.validate(d);v.check(n>latest and k not in r['entries'],'版本冲突，请刷新后重新选择')
            path=f'scales/{i}/{n}.json';v.check(not (root/path).exists(),'版本已存在')
            paths.append(path);write(root/path,d)
            r['entries'][k]=dict(m,published_at=now)
        with (root/'CHANGELOG.md').open('a',encoding='utf8',newline='\n') as f:f.write(f"\n{now[:10]} · {mode} {k} · {m['changelog']}\n")
    write(root/'registry.json',r);v.build()
    return paths
def watch(sha):
    for _ in range(60):
        data=json.loads(call('gh','run','list','--commit',sha,'--workflow','pages.yml','--json','status,conclusion,url'))
        if data and data[0]['status']=='completed':
            if data[0]['conclusion']!='success':raise RuntimeError('部署失败 '+data[0]['url'])
            v.R=ROOT;v.build();v.verify();return '部署成功，线上目录和全部文件已核验'
        time.sleep(5)
    raise TimeoutError('已提交，部署仍未确认。请点击查看状态，不要重复发布。')
class App:
    def __init__(self,w):
        self.w=w;w.title('NeuroScale  ·  量表发布台');w.geometry('850x650')
        self.pending=[];self.busy=False;self.events=queue.Queue()
        self.msg=tk.StringVar(value='选择 JSON 可批量导入。发布前请逐项确认授权和内容。')
        ttk.Label(w,text='NeuroScale Library',font=('Segoe UI',19,'bold')).pack(anchor='w',padx=18,pady=12)
        menu=ttk.Frame(w);menu.pack(fill='x',padx=14)
        for text,fn in [('同步目录',self.update),('新增 / 更新',self.add),('下架',self.remove),('恢复所选版本',self.restore),('查看状态',lambda:webbrowser.open(REMOTE[:-4]+'/actions')),('在线量表库',lambda:webbrowser.open(BASE)),('复制地址',self.copy),('二维码',self.qr)]:
            ttk.Button(menu,text=text,command=lambda f=fn:self.guard(f)).pack(side='left',padx=2)
        self.list=tk.Listbox(w,height=9,font=('Microsoft YaHei UI',11),exportselection=False)
        self.list.pack(fill='x',padx=18,pady=10);self.list.bind('<<ListboxSelect>>',self.preview)
        self.text=tk.Text(w,wrap='word',height=13);self.text.pack(fill='both',expand=True,padx=18)
        tools=ttk.Frame(w);tools.pack(fill='x',padx=18,pady=8)
        for text,fn in [('查看待发布内容',self.review),('清空待发布',self.clear),('检查并发布',self.publish)]:
            ttk.Button(tools,text=text,command=lambda f=fn:self.guard(f)).pack(side='left',padx=3)
        ttk.Label(w,textvariable=self.msg,wraplength=800).pack(padx=18,pady=8,anchor='w')
        self.load();self.tick()
    def guard(self,fn):
        if self.busy:return
        try:fn()
        except Exception as e:messagebox.showerror('未完成',str(e))
    def background(self,fn,done):
        self.busy=True
        def worker():
            try:self.events.put((done,fn(),None))
            except Exception as e:self.events.put((done,None,e))
        threading.Thread(target=worker,daemon=True).start()
    def tick(self):
        try:
            cb,x,e=self.events.get_nowait();self.busy=False
            if e:self.msg.set('操作未确认，请先查看线上状态');messagebox.showerror('未完成',str(e))
            else:self.guard(lambda:cb(x))
        except queue.Empty:pass
        self.w.after(150,self.tick)
    def load(self):
        self.rows=json.loads((ROOT/'index.json').read_bytes())['scales'];self.list.delete(0,'end')
        for x in self.rows:self.list.insert('end',f"  {x['name']}    {x['scale_id']}    v{x['version']}    {'已下架' if x['withdrawn'] else '已发布'}")
    def update(self):
        self.msg.set('正在同步…');self.background(sync,lambda x:(self.load(),self.msg.set('已同步 '+x[:8])))
    def show(self,x):
        self.text.configure(state='normal');self.text.delete('1.0','end');self.text.insert('end',json.dumps(x,ensure_ascii=False,indent=2));self.text.configure(state='disabled')
    def preview(self,event):
        if self.list.curselection():self.show(self.rows[self.list.curselection()[0]])
    def selected(self):
        if not self.list.curselection():raise ValueError('请先选择一个已发布版本')
        x=self.rows[self.list.curselection()[0]]
        return read(ROOT/'scales'/x['scale_id']/f"{x['version']}.json")
    def add(self):
        for p in filedialog.askopenfilenames(filetypes=[('JSON','*.json')]):self.edit(read(p))
    def restore(self):self.edit(self.selected(),'恢复')
    def remove(self):self.edit(self.selected(),'下架')
    def edit(self,d,mode=None):
        i=d['scale_id'];old=max((x for x in self.rows if x['scale_id']==i),key=lambda x:x['version'],default={})
        if any(x[1]['scale_id']==i for x in self.pending):raise ValueError('本批已有相同量表 ID')
        mode=mode or ('更新' if old else '新增')
        if mode=='下架' and d['version']!=old['version']:raise ValueError('请选择最新版本，下架将隐藏全部版本')
        self.show(d);w=tk.Toplevel(self.w);w.title(f"{mode} · {i} · {len(d['items'])} 题");w.grab_set()
        vals={}
        fields={'更新说明':mode if mode!='更新' else ''}
        if mode!='下架':
            fields.update({'版本':max(old.get('version',0)+1,d['version']),'名称':d['metadata']['name'],'作者':d['author'],'分类':d['disease_category'],'出处':d['metadata']['source'],'授权声明':d['license'],'标签':','.join(old.get('tags',[])),'简介':old.get('description',''),'英文名':old.get('english_name',''),'最低版本':max([old.get('min_app','0.6.0'),'1.0.2' if 'rating_form' in d else '1.0.0'],key=lambda x:tuple(map(int,x.split('.')))) if d['schema_version']==2 else old.get('min_app','0.6.0')})
        for k,val in fields.items():
            ttk.Label(w,text=k).pack(anchor='w',padx=15);e=ttk.Entry(w,width=54);e.insert(0,str(val));e.pack(padx=15);vals[k]=e
        def save():
            v.R=ROOT
            a={k:e.get().strip() for k,e in vals.items()};m={'changelog':a['更新说明']};v.check(bool(m['changelog']),'请填写说明')
            if mode!='下架':
                d.update(version=int(a['版本']),author=a['作者'],disease_category=a['分类'],license=a['授权声明'])
                d['metadata'].update(name=a['名称'],source=a['出处']);v.validate(d)
                v.check(d['version']>old.get('version',0),'须高于最新版本')
                m.update(tags=[x.strip() for x in a['标签'].replace('，',',').split(',') if x.strip()],min_app=a['最低版本'])
                if a['简介']:m['description']=a['简介']
                if a['英文名']:m['english_name']=a['英文名']
            self.pending.append((mode,d,m));w.destroy();self.review()
        ttk.Button(w,text='检查并加入待发布',command=lambda:self.guard(save)).pack(pady=12);self.w.wait_window(w)
    def review(self):
        self.show(self.pending);self.msg.set(f'共 {len(self.pending)} 项待发布，请检查所有文本是否可公开。')
    def clear(self):self.pending.clear();self.review()
    def copy(self):self.w.clipboard_clear();self.w.clipboard_append(BASE+'index.json');self.msg.set('已复制订阅地址')
    def qr(self):
        p=filedialog.asksaveasfilename(defaultextension='.png',filetypes=[('PNG','*.png')])
        if p:qrcode.make(BASE+'index.json').save(p);os.startfile(p)
    def publish(self):
        if not self.pending:raise ValueError('请先加入待发布量表')
        self.review();self.msg.set('正在登录检查、同步和校验…')
        self.background(sync,self.ready)
    def ready(self,sha):
        self.load()
        with tempfile.TemporaryDirectory() as folder:
            tmp=Path(folder)/'draft'
            shutil.copytree(ROOT,tmp,ignore=shutil.ignore_patterns('.git','.local','_site','__pycache__'))
            paths=stage(tmp,self.pending)
            summary='\n'.join(f"{op} {d['metadata']['name']} v{d['version']} · {m['changelog']}" for op,d,m in self.pending)
            if not messagebox.askyesno('确认公开至 GitHub',summary+'\n\n'+'\n'.join(paths)+'\n\n已核对预览，拥有分发授权，不含患者资料、密钥或私人信息？'):self.msg.set('已取消，尚未提交');return
            if call('git','rev-parse','HEAD')!=sha or call('git','status','--porcelain'):raise ValueError('本地已变化，请重新同步')
            for p in paths:
                dest=ROOT/p;dest.parent.mkdir(parents=True,exist_ok=True);shutil.copyfile(tmp/p,dest)
        call('git','add','--',*paths);call('git','commit','-m','Publish reviewed scale changes','--',*paths)
        head=call('git','rev-parse','HEAD');self.pending.clear();self.load()
        self.msg.set('正在推送并等待 Pages 部署，请勿关闭窗口…')
        self.background(lambda:(call('git','push','origin','main'),watch(head))[1],self.msg.set)
if __name__=='__main__':
    root=tk.Tk();App(root);root.mainloop()


