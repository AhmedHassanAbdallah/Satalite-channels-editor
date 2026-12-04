import 'package:flutter/material.dart';

import '../core/library/daily_check.dart';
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
    WidgetsBinding.instance.addPostFrameCallback((_) => _openFromNotification());
  }

  @override
  void dispose() {
    DailyCheck.openTab.removeListener(_openFromNotification);
    super.dispose();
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
