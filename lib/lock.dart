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
  final password = TextEditingController();
  final confirmation = TextEditingController();
  final passwordFocus = FocusNode();
  final confirmationFocus = FocusNode();
  String err = '';

  void clearField(TextEditingController controller, FocusNode focus) {
    controller.clear();
    setState(() => err = '');
    focus.requestFocus();
  }

  void retry(String message) {
    password.clear();
    confirmation.clear();
    setState(() {
      obscure = true;
      err = message;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && locked && !working) passwordFocus.requestFocus();
    });
  }

  bool working = false, obscure = true;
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
    password.dispose();
    confirmation.dispose();
    passwordFocus.dispose();
    confirmationFocus.dispose();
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
    final pass = password.text, again = confirmation.text;
    if (pass.runes.length < 4 ||
        pass.trim().isEmpty ||
        (setup && pass != again)) {
      retry(setup ? '请填写至少 4 位密码，两次输入须一致' : '密码至少 4 位，请重新输入');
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
            password.clear();
            confirmation.clear();
            obscure = true;
          });
        }
      }
    } catch (_) {
      if (mounted) retry('解锁或迁移失败，请检查密码、文件与剩余空间');
    } finally {
      if (mounted) setState(() => working = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    final pal = NeuroPalette.of(context);
    return Stack(
      children: [
        if (widget.content != null)
          Offstage(
            offstage: locked,
            child: ExcludeFocus(excluding: locked, child: widget.content!),
          ),
        if (locked)
          Scaffold(
            body: Container(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: pal.dark
                      ? [const Color(0xff101925), pal.bg]
                      : [const Color(0xffeaf1f9), pal.bg],
                ),
              ),
              child: SafeArea(
                child: Center(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 22,
                      vertical: 28,
                    ),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 420),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const BrandMark(size: 64),
                          const SizedBox(height: 16),
                          Text(
                            'NeuroScale',
                            style: TextStyle(
                              fontSize: 28,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -0.6,
                              color: c.onSurface,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            '离线加密量表工作台',
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w500,
                              color: c.onSurfaceVariant,
                            ),
                          ),
                          const SizedBox(height: 12),
                          const DemoNotice(),
                          const SizedBox(height: 20),
                          Container(
                            padding: const EdgeInsets.all(22),
                            decoration: BoxDecoration(
                              color: pal.surface,
                              borderRadius: BorderRadius.circular(24),
                              border: Border.all(color: pal.border),
                              boxShadow: pal.dark
                                  ? null
                                  : [
                                      BoxShadow(
                                        color: const Color(0xff142030)
                                            .withValues(alpha: .06),
                                        blurRadius: 24,
                                        offset: const Offset(0, 10),
                                      ),
                                    ],
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Row(
                                  children: [
                                    Icon(
                                      setup
                                          ? Icons.shield_outlined
                                          : Icons.lock_outline_rounded,
                                      size: 20,
                                      color: c.primary,
                                    ),
                                    const SizedBox(width: 8),
                                    Text(
                                      setup ? '设置本机密码' : '验证身份以解锁',
                                      style: TextStyle(
                                        fontSize: 16,
                                        fontWeight: FontWeight.w700,
                                        color: c.onSurface,
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  setup
                                      ? '首次使用，设置本机密码。可用 4 位数字，较长密码更安全。请记牢，遗失无法找回。'
                                      : '请输入本机密码以访问加密数据库',
                                  style: TextStyle(
                                    fontSize: 13,
                                    color: c.onSurfaceVariant,
                                    height: 1.45,
                                  ),
                                ),
                                const SizedBox(height: 18),
                                TextField(
                                  controller: password,
                                  focusNode: passwordFocus,
                                  obscureText: obscure,
                                  enableSuggestions: false,
                                  autocorrect: false,
                                  enabled: !working,
                                  textInputAction: setup
                                      ? TextInputAction.next
                                      : TextInputAction.done,
                                  onSubmitted: setup ? null : (_) => enter(),
                                  decoration: InputDecoration(
                                    labelText: '本机密码（至少 4 位）',
                                    prefixIcon: const Icon(
                                      Icons.key_rounded,
                                      size: 20,
                                    ),
                                    suffixIcon: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        IconButton(
                                          tooltip: '清空密码',
                                          icon: const Icon(
                                            Icons.clear_rounded,
                                            size: 20,
                                          ),
                                          onPressed: working
                                              ? null
                                              : () => clearField(
                                                  password,
                                                  passwordFocus,
                                                ),
                                        ),
                                        IconButton(
                                          tooltip: obscure ? '显示密码' : '隐藏密码',
                                          icon: Icon(
                                            obscure
                                                ? Icons.visibility_outlined
                                                : Icons.visibility_off_outlined,
                                            size: 20,
                                          ),
                                          onPressed: () => setState(
                                            () => obscure = !obscure,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  onChanged: (_) {
                                    if (err.isNotEmpty) {
                                      setState(() => err = '');
                                    }
                                  },
                                ),
                                if (setup) ...[
                                  const SizedBox(height: 12),
                                  TextField(
                                    controller: confirmation,
                                    focusNode: confirmationFocus,
                                    obscureText: obscure,
                                    enableSuggestions: false,
                                    autocorrect: false,
                                    enabled: !working,
                                    textInputAction: TextInputAction.done,
                                    onSubmitted: (_) => enter(),
                                    decoration: InputDecoration(
                                      labelText: '再次输入',
                                      suffixIcon: IconButton(
                                        tooltip: '清空确认密码',
                                        icon: const Icon(
                                          Icons.clear_rounded,
                                          size: 20,
                                        ),
                                        onPressed: working
                                            ? null
                                            : () => clearField(
                                                confirmation,
                                                confirmationFocus,
                                              ),
                                      ),
                                      prefixIcon: const Icon(
                                        Icons.verified_user_outlined,
                                        size: 20,
                                      ),
                                    ),
                                    onChanged: (_) {
                                      if (err.isNotEmpty) {
                                        setState(() => err = '');
                                      }
                                    },
                                  ),
                                ],
                                if (err.isNotEmpty) ...[
                                  const SizedBox(height: 12),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 12,
                                      vertical: 9,
                                    ),
                                    decoration: BoxDecoration(
                                      color: pal.dangerBg,
                                      borderRadius: BorderRadius.circular(12),
                                      border: Border.all(
                                        color: pal.danger.withValues(
                                          alpha: .28,
                                        ),
                                      ),
                                    ),
                                    child: Row(
                                      children: [
                                        Icon(
                                          Icons.error_outline_rounded,
                                          size: 17,
                                          color: pal.danger,
                                        ),
                                        const SizedBox(width: 8),
                                        Expanded(
                                          child: Text(
                                            err,
                                            style: TextStyle(
                                              color: pal.danger,
                                              fontSize: 12.5,
                                              fontWeight: FontWeight.w500,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                                const SizedBox(height: 18),
                                FilledButton(
                                  onPressed: working ? null : enter,
                                  child: Row(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      if (working) ...[
                                        SizedBox(
                                          width: 17,
                                          height: 17,
                                          child: CircularProgressIndicator(
                                            strokeWidth: 2,
                                            color: c.onPrimary,
                                          ),
                                        ),
                                        const SizedBox(width: 10),
                                      ],
                                      Text(
                                        working
                                            ? '请稍候…'
                                            : setup
                                            ? '设置并进入'
                                            : '解锁',
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 18),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(
                                Icons.enhanced_encryption_outlined,
                                size: 14,
                                color: c.onSurfaceVariant,
                              ),
                              const SizedBox(width: 5),
                              Text(
                                'SQLCipher 本地加密 · 离线运行',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: c.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
