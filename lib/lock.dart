// 同一入口处理首次开库和后台返回，后者保留页面与数据库连接。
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
  late final access = widget.content == null
      ? AppLock(widget.dir)
      : deviceLock!;
  bool get setup => access.fresh;
  bool loading = false, enroll = false;
  String? startupError;
  Future<void> initialize() async {
    try {
      await access.load();
      if (!mounted) return;
      setState(() {
        loading = false;
        startupError = null;
      });
      if (!setup && !access.enabled) await enter(skip: true);
    } catch (_) {
      if (mounted) {
        setState(() {
          loading = false;
          startupError = '无法读取设备密钥，请检查设备安全设置后重试';
        });
      }
    }
  }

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
    if (widget.content == null && access.file.existsSync()) {
      loading = true;
      initialize();
    }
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

  // 遮住已有界面时只需重新认证，不能重复迁移或重建路由。
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (widget.content == null || locked || !access.enabled) return;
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

  Future<void> enter({bool skip = false, bool bio = false}) async {
    if (working) return;
    final pass = password.text, again = confirmation.text;
    if (!skip &&
        !bio &&
        (pass.runes.length < 4 ||
            pass.trim().isEmpty ||
            (setup && pass != again))) {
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
        // 练习定义参与旧库兼容，其他预置在开库成功后补齐。
        db = await access.open(
          jsonDecode(await rootBundle.loadString('assets/demo.scale.json')),
          skip || bio ? null : pass,
          useBio: bio,
          enroll: setup && !skip && enroll,
        );
        try {
          await seedScales(db);
          appDir = widget.dir;
          deviceLock = access;
          await launch();
        } catch (_) {
          await db.close();
          rethrow;
        }
      } else {
        await access.verify(pass, useBio: bio);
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
      if (mounted) {
        if (skip) {
          setState(() => startupError = '无法打开本机数据库，请检查设备存储后重试');
        } else {
          retry(
            bio || (setup && enroll)
                ? '未能使用生物识别，请使用密码或检查系统录入'
                : '解锁或迁移失败，请检查密码、文件与剩余空间',
          );
        }
      }
    } finally {
      if (mounted) setState(() => working = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    final pal = NeuroPalette.of(context);
    if (loading || (working && !access.enabled && !setup)) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (startupError != null) {
      return Scaffold(
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(startupError!),
              TextButton(
                onPressed: () {
                  setState(() {
                    loading = true;
                    startupError = null;
                  });
                  initialize();
                },
                child: const Text('重试'),
              ),
            ],
          ),
        ),
      );
    }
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
                            '离线量表',
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w500,
                              color: c.onSurfaceVariant,
                            ),
                          ),
                          const SizedBox(height: 12),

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
                                      setup ? '开启开屏锁' : '验证身份以解锁',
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
                                      ? '首次使用，开启开屏锁。可用 4 位数字，较长密码更安全。请记牢，遗失无法找回。'
                                      : '请输入本机密码',
                                  style: TextStyle(
                                    fontSize: 13,
                                    color: c.onSurfaceVariant,
                                    height: 1.45,
                                  ),
                                ),
                                if (setup)
                                  TextButton(
                                    onPressed: working
                                        ? null
                                        : () => enter(skip: true),
                                    child: const Text('暂不开启，直接进入'),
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
                                if (setup)
                                  Material(
                                    color: Colors.transparent,
                                    child: CheckboxListTile(
                                      contentPadding: EdgeInsets.zero,
                                      title: const Text('启用指纹 / 生物识别'),
                                      value: enroll,
                                      onChanged: working
                                          ? null
                                          : (v) => setState(
                                              () => enroll = v == true,
                                            ),
                                    ),
                                  ),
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
                                if (!setup && access.biometric)
                                  OutlinedButton.icon(
                                    onPressed: working
                                        ? null
                                        : () => enter(bio: true),
                                    icon: const Icon(Icons.fingerprint),
                                    label: const Text('指纹 / 生物识别解锁'),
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
