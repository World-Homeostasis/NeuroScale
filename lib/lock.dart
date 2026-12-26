part of 'main.dart';

class PasswordGate extends StatefulWidget {
  final Directory dir;
  final Widget? content;
  const PasswordGate(this.dir, {this.content, super.key});
  @override
  State<PasswordGate> createState() => _PasswordGateState();
}

class _PasswordGateState extends State<PasswordGate>
    with WidgetsBindingObserver {
  late final file = File('${widget.dir.path}/neuroscale.secure');
  late final setup = !file.existsSync();
  String pass = '', again = '', err = '';
  bool working = false;
  late bool locked = widget.content == null;
  DateTime? background;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (widget.content == null || locked) return;
    if (state == AppLifecycleState.paused) {
      background = DateTime.now();
    }
    if (state == AppLifecycleState.resumed && background != null) {
      if (DateTime.now().difference(background!).inSeconds >= 60) {
        FocusManager.instance.primaryFocus?.unfocus();
        setState(() => locked = true);
      }
      background = null;
    }
  }

  Future<void> enter() async {
    if (working) return;
    if (pass.runes.length < 4 ||
        pass.trim().isEmpty ||
        (setup && pass != again)) {
      setState(() => err = '请填写至少 4 位密码，首次设置需两次一致');
      return;
    }
    setState(() {
      working = true;
      err = '';
    });
    try {
      await Future<void>.delayed(const Duration(milliseconds: 60));
      if (widget.content == null) {
        db = await unlockDatabase(
          widget.dir,
          pass,
          jsonDecode(await rootBundle.loadString('assets/demo.scale.json')),
        );
        await seedScales(db);
        appDir = widget.dir;
        await launch();
      } else {
        final checkDb = keyed(file, pass);
        try {
          await checkDb.rows('SELECT 1');
        } finally {
          await checkDb.close();
        }
        if (mounted) {
          setState(() {
            locked = false;
            pass = again = '';
          });
        }
      }
    } catch (_) {
      if (mounted) setState(() => err = '解锁或迁移失败，请检查密码、文件与剩余空间');
    } finally {
      if (mounted) setState(() => working = false);
    }
  }

  @override
  Widget build(BuildContext context) => Stack(
    children: [
      if (widget.content != null)
        Offstage(
          offstage: locked,
          child: ExcludeFocus(excluding: locked, child: widget.content!),
        ),
      if (locked)
        Scaffold(
          body: SafeArea(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(24),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 460),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Icon(Icons.lock_outline, size: 48),
                      Text(
                        'NeuroScale',
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.headlineMedium,
                      ),
                      const DemoNotice(),
                      Text(
                        setup
                            ? '首次使用，设置本机密码。可用 4 位数字，较长密码更安全。请记牢，遗失无法找回。'
                            : '请输入本机密码',
                      ),
                      TextField(
                        obscureText: true,
                        enableSuggestions: false,
                        autocorrect: false,
                        enabled: !working,
                        decoration: const InputDecoration(
                          labelText: '本机密码（至少 4 位）',
                        ),
                        onChanged: (v) => pass = v,
                      ),
                      if (setup)
                        TextField(
                          obscureText: true,
                          enableSuggestions: false,
                          autocorrect: false,
                          enabled: !working,
                          decoration: const InputDecoration(labelText: '再次输入'),
                          onChanged: (v) => again = v,
                        ),
                      Text(err),
                      FilledButton(
                        onPressed: working ? null : enter,
                        child: Text(
                          working
                              ? '请稍候…'
                              : setup
                              ? '设置并进入'
                              : '解锁',
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
    ],
  );
}
