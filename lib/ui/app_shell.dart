import 'package:flutter/material.dart';

import '../core/library/daily_check.dart';
import '../core/library/receiver_catalog.dart';
import 'home_screen.dart';
import 'library_screen.dart';
import 'more_screen.dart';
import 'ready_files_screen.dart';

/// Main screen with the bottom tabs: home, my files, ready files, more.
class AppShell extends StatefulWidget {
  const AppShell({super.key});

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  int _tab = 0;

  /// Ready files are fetched only when the tab is first opened.
  final Set<int> _visited = {0};

  @override
  void initState() {
    super.initState();
    DailyCheck.openTab.addListener(_openFromNotification);
    ReceiverCatalogNotice.pending.addListener(_receiverNotice);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _openFromNotification();
      _receiverNotice();
    });
  }

  @override
  void dispose() {
    DailyCheck.openTab.removeListener(_openFromNotification);
    ReceiverCatalogNotice.pending.removeListener(_receiverNotice);
    super.dispose();
  }

  /// New or replaced receiver files since the last visit (once a day).
  Future<void> _receiverNotice() async {
    final p = ReceiverCatalogNotice.pending.value;
    if (p == null || !mounted) return;
    ReceiverCatalogNotice.pending.value = null;
    final (diff, data) = p;
    final rows = diff.newest(data);
    final show = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('ملفات ريسيفرات جديدة'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(diff.summary(), style: const TextStyle(fontWeight: FontWeight.w700, height: 1.6)),
              for (final (receiver, what) in rows) ...[
                const SizedBox(height: 8),
                Text(receiver, style: const TextStyle(fontWeight: FontWeight.w800)),
                Text(what, style: TextStyle(color: Theme.of(ctx).hintColor, fontSize: 12.5)),
              ],
              if (diff.newFiles > rows.length)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text('و${diff.newFiles - rows.length} ملف تاني'),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('بعدين')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('اعرضها')),
        ],
      ),
    );
    if (show == true && mounted) {
      await ReceiverCatalogSeen.commit(diff);
      _go(2);
    }
  }

  /// A tap on the "new ready files" notification opens their tab.
  void _openFromNotification() {
    final tab = DailyCheck.openTab.value;
    if (tab == null || !mounted) return;
    DailyCheck.openTab.value = null;
    // An open editor stays open (it may hold unsaved edits); the tab is
    // waiting behind it.
    _go(tab);
  }

  void _go(int i) {
    setState(() {
      _tab = i;
      _visited.add(i);
    });
    // Asked once, when the user first looks at the ready files.
    if (i == 2) DailyCheck.askPermissionOnce();
  }

  @override
  Widget build(BuildContext context) {
    final pages = [
      SafeArea(child: HomeScreen(onGoToTab: _go)),
      const LibraryScreen(),
      _visited.contains(2) ? const ReadyFilesScreen() : const SizedBox.shrink(),
      const MoreScreen(),
    ];
    return PopScope(
      canPop: _tab == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _go(0);
      },
      child: Scaffold(
        body: IndexedStack(index: _tab, children: pages),
        bottomNavigationBar: NavigationBar(
          selectedIndex: _tab,
          onDestinationSelected: _go,
          destinations: const [
            NavigationDestination(
              icon: Icon(Icons.home_outlined),
              selectedIcon: Icon(Icons.home_rounded),
              label: 'الرئيسية',
            ),
            NavigationDestination(
              icon: Icon(Icons.folder_outlined),
              selectedIcon: Icon(Icons.folder_rounded),
              label: 'ملفاتي',
            ),
            NavigationDestination(
              icon: Icon(Icons.cloud_download_outlined),
              selectedIcon: Icon(Icons.cloud_download_rounded),
              label: 'ملفات جاهزة',
            ),
            NavigationDestination(
              icon: Icon(Icons.more_horiz_rounded),
              selectedIcon: Icon(Icons.apps_rounded),
              label: 'المزيد',
            ),
          ],
        ),
      ),
    );
  }
}
