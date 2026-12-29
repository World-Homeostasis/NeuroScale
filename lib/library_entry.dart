part of 'main.dart';

extension _LibraryEntry on _HomeState {
  Future<void> openCenter() async {
    await registry.load();
    if (!mounted) return;
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => CenterPage(registry)),
    );
    group = '全部';
    disease = null;
    query = '';
    await reload();
  }

  Widget acquisition() => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 32),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Icon(
          Icons.library_books_outlined,
          size: 48,
          color: Theme.of(context).colorScheme.primary,
        ),
        const SizedBox(height: 18),
        Text(
          scales.isEmpty ? '添加第一份量表' : '所有量表已停用',
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.titleLarge,
        ),
        const SizedBox(height: 8),
        const Text(
          '导入或创建后即可离线评分。打开量表中心可手动获取在线量表。',
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 24),
        if (scales.isNotEmpty)
          FilledButton(
            onPressed: () => refresh(() {
              group = '已停用';
              query = '';
              disease = null;
            }),
            child: const Text('查看并恢复量表'),
          ),
        FilledButton.tonalIcon(
          onPressed: () => guard(() => manage(load: true)),
          icon: const Icon(Icons.file_open_outlined),
          label: const Text('从本地导入'),
        ),
        OutlinedButton.icon(
          onPressed: () => guard(openCenter),
          icon: const Icon(Icons.cloud_download_outlined),
          label: const Text('量表中心'),
        ),
        TextButton.icon(
          onPressed: () => guard(() => manage()),
          icon: const Icon(Icons.add),
          label: const Text('创建量表'),
        ),
      ],
    ),
  );

  // 单表继续原有逐题预览。多表统一核对后原子写入，不修改既有版本选择。
  Future<Json?> importSelected() async {
    final bytes = await files.invokeMethod<Uint8List>('open');
    if (bytes == null || !mounted) return null;
    final items = parseCollection(bytes);
    if (items.length == 1) return items.single;
    final selected = items.toSet();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, update) => AlertDialog(
          title: Text('选择量表（${selected.length}/${items.length}）'),
          content: SizedBox(
            width: 420,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  CheckboxListTile(
                    title: const Text('全选'),
                    value: selected.length == items.length,
                    onChanged: (yes) => update(() {
                      if (yes == true) {
                        selected.addAll(items);
                      } else {
                        selected.clear();
                      }
                    }),
                  ),
                  for (final d in items)
                    CheckboxListTile(
                      value: selected.contains(d),
                      title: Text('${titleOf(d)} · v${d["version"]}'),
                      subtitle: Text(
                        '${d["metadata"]["source"]}\n${d["license"]}',
                      ),
                      onChanged: (yes) => update(() {
                        if (yes == true) {
                          selected.add(d);
                        } else {
                          selected.remove(d);
                        }
                      }),
                    ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: selected.isEmpty
                  ? null
                  : () => Navigator.pop(ctx, true),
              child: const Text('确认导入'),
            ),
          ],
        ),
      ),
    );
    if (ok != true || !mounted) return null;
    final count = await db.installCollection(items.where(selected.contains));
    query = '';
    group = '全部';
    disease = null;
    await reload();
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('新增 $count 份定义，已存在 ${selected.length - count} 份'),
        ),
      );
    }
    return null;
  }
}
