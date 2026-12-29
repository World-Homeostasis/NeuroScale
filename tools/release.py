"""Public, local ARM64 pre-release. No signing material is read by this script."""
from pathlib import Path
import os,hashlib,subprocess,re,shutil,json
from tkinter import Tk,simpledialog,messagebox
root=Path(__file__).resolve().parents[1]
os.chdir(root)
repo='World-Homeostasis/NeuroScale'
expected='f4bd75118f6516ba0187622a71ac77d03f510198fb207063fd7c7b21c13cc960'
def run(*args,read=False):
    p=subprocess.run([shutil.which(str(args[0])) or args[0],*args[1:]],check=True,stdout=subprocess.PIPE if read else None)
    return p.stdout.decode('utf8','replace').strip() if read else ''
def guard():
    if run('git','remote','get-url','--push','origin',read=True)!='https://github.com/'+repo+'.git':raise ValueError('远程地址不匹配')
    if run('gh','api','repos/'+repo,'--jq','.private',read=True)!='false':raise ValueError('仓库不是公开状态')
    if run('git','branch','--show-current',read=True)!='main' or run('git','status','--porcelain',read=True):raise ValueError('请先保存并提交本次开发改动，确认 main 工作区干净')
    run('git','fetch','origin','main')
    run('git','merge-base','--is-ancestor','origin/main','HEAD')
def package(version):
    apk=root/'build/app/outputs/flutter-apk/app-release.apk'
    sdk=Path(os.getenv('ANDROID_HOME') or Path(os.environ['LOCALAPPDATA'])/'Android/Sdk')
    os.environ.setdefault('JAVA_HOME','C:/Program Files/Android/Android Studio/jbr')
    tools=sdk/'build-tools/36.0.0'
    if expected not in run(tools/'apksigner.bat','verify','--print-certs',apk,read=True):raise ValueError('签名不匹配，停止发布')
    name,code=version.split('+')
    info=run(tools/'aapt.exe','dump','badging',apk,read=True)
    if f"versionCode='{code}' versionName='{name}'" not in info or "name='org.neuroscale.neuroscale'" not in info:raise ValueError('APK 版本或包名错误')
    out=root.parent/f'NeuroScale-{name}-arm64-test.apk'
    shutil.copyfile(apk,out);digest=hashlib.sha256(out.read_bytes()).hexdigest()
    return out,digest
def publish(version,notes,files):
    apk,digest=files
    if hashlib.sha256(apk.read_bytes()).hexdigest()!=digest:raise ValueError('APK 已改变')
    guard()
    if __package__:
        from .delta import build_patches
    else:
        from delta import build_patches
    patches=build_patches(version,apk,repo,run)
    tag='v'+version
    run('git','tag',tag)
    run('git','push','--atomic','origin','main','refs/tags/'+tag)
    run('gh','release','create',tag,apk,*patches,'--repo',repo,'--verify-tag','--prerelease','--title','NeuroScale '+version+' · ARM64 内测','--notes',notes+'\nAndroid 10+ ARM64 · Release 签名 · 仅限虚构数据验证，不用于临床。\n\n**APK SHA-256**\n\n    '+digest)
    # Publish the small anonymous feed only after the APK upload succeeds.
    remote=json.loads(run('gh','release','view',tag,'--repo',repo,'--json','assets,isDraft',read=True))
    if remote['isDraft']:raise ValueError('发布仍是草稿')
    assets=[]
    for path in [apk,*patches]:
        item=next(a for a in remote['assets'] if a['name']==path.name)
        checksum='sha256:'+hashlib.sha256(path.read_bytes()).hexdigest()
        if item['digest']!=checksum or item['size']!=path.stat().st_size or item['state']!='uploaded':
            raise ValueError('发布文件校验失败 '+path.name)
        assets.append(dict(name=path.name,state='uploaded',size=item['size'],digest=checksum,
            browser_download_url=f'https://github.com/{repo}/releases/download/{tag.replace("+","%2B")}/{path.name}'))
    feed = [dict(tag_name=tag,draft=False,assets=assets)]
    Path('update.json').write_text(json.dumps(feed,indent=2)+'\n',encoding='utf8')
    run('git','add','update.json')
    run('git','commit','-m','Publish update feed for '+tag,'--','update.json')
    run('git','push','origin','main')
def main():
    w=Tk();w.withdraw();guard()
    pub=Path('pubspec.yaml');reg=Path('lib/registry.dart');log=Path('CHANGELOG.md')
    old=re.search(r'(?m)^version: (\d+\.\d+\.\d+)\+(\d+)',pub.read_text(encoding='utf8'))
    current=old[1];a,b,c=map(int,current.split('.'))
    name=simpledialog.askstring('公开内测版','新版本号',initialvalue=f'{a}.{b}.{c+1}')
    if not name:return
    if not re.fullmatch(r'\d+\.\d+\.\d+',name) or tuple(map(int,name.split('.')))<=(a,b,c):raise ValueError('版本号必须递增')
    notes=simpledialog.askstring('本次更新','填写公开发布说明')
    if not notes:return
    version=name+'+'+str(int(old[2])+1)
    if not messagebox.askyesno('确认公开预发布',version+'\n'+notes+'\n检查、测试、构建、验签后自动发布到公开仓库？'):return
    before={p:p.read_bytes() for p in [pub,reg,log]}
    try:
        pub.write_text(pub.read_text(encoding='utf8').replace(old[0],'version: '+version),encoding='utf8')
        reg.write_text(reg.read_text(encoding='utf8').replace("const appVersion = '"+current+"'","const appVersion = '"+name+"'"),encoding='utf8')
        if "const appVersion = '"+name+"'" not in reg.read_text(encoding='utf8'):raise ValueError('版本写入失败')
        log.write_text('# '+version+'\n\n'+notes+'\n\n'+log.read_text(encoding='utf8'),encoding='utf8')
        run('flutter','pub','get');run('dart','analyze');run('flutter','test','--no-pub')
        run('flutter','build','apk','--release','--target-platform','android-arm64','--no-pub')
        files=package(version)
    except Exception:
        for p,data in before.items():p.write_bytes(data)
        raise
    run('git','commit','-m','Prepare '+version,'--',pub,reg,log)
    publish(version,notes,files)
    messagebox.showinfo('完成','已发布公开预览版')
if __name__=='__main__':
    try:main()
    except Exception as e:messagebox.showerror('发布停止',str(e));raise

