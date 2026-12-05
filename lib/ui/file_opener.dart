import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../core/library/file_library.dart';
import '../core/library/ready_files.dart';
import '../core/models/receiver_database.dart';
import '../plugins/registry.dart';
import '../plugins/sunplus/sunplus_flash_dump.dart';
import 'channel_editor_screen.dart';
import 'editor_tools.dart';
import 'theme.dart';
import 'widgets.dart';

/// Bumped whenever "My files" changes, so open screens reload their lists.
final ValueNotifier<int> libraryRevision = ValueNotifier(0);

void notifyLibraryChanged() => libraryRevision.value++;

/// Formats whose layout was not checked on real files yet (the editor shows a
/// warning). Empty since the LG and Samsung files were verified.
const Set<String> experimentalFormats = {};

/// Lets the user pick a file; returns its name and bytes.
Future<(String, Uint8List)?> pickChannelFile(BuildContext context) async {
  final file = await FilePicker.pickFile();
  if (file == null) return null;
  try {
    return (file.name, await file.readAsBytes());
  } catch (e) {
    if (context.mounted) showAppSnack(context, 'تعذر قراءة الملف: $e');
    return null;
  }
}

/// Opens the share sheet for [bytes] under [name] (save to the phone, a USB
/// stick through a file manager, Drive, WhatsApp...).
Future<void> shareFileBytes(BuildContext context, String name, Uint8List bytes) async {
  try {
    final dir = Directory('${(await getTemporaryDirectory()).path}/export');
    await dir.create(recursive: true);
    final f = File('${dir.path}/${name.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_')}');
    await f.writeAsBytes(bytes, flush: true);
    await SharePlus.instance.share(ShareParams(files: [XFile(f.path)]));
  } catch (err) {
    if (context.mounted) showAppSnack(context, 'مش قادرين نشارك الملف: $err');
  }
}

/// Parses [bytes] and opens the editor. A copy is kept in "My files" when
/// [saveKind] is given. Files the app cannot edit get an explanation and can
/// still be shared or saved as they are.
Future<void> openChannelBytes(
  BuildContext context,
  String name,
  Uint8List bytes, {
  String? saveKind = 'opened',
  EditorTool? initialTool,
}) async {
  final plugin = pluginForBytes(bytes);
  if (plugin == null && SunplusFlashDump.looks(bytes)) {
    return _openFlashDump(context, name, bytes, saveKind: saveKind);
  }
  ReceiverDatabase? db;
  Object? error;
  if (plugin != null) {
    try {
      db = plugin.parse(bytes, fileName: name);
    } catch (e) {
      error = e;
    }
  }
  if (plugin == null || db == null) {
    if (context.mounted) {
      await showFileReport(
        context,
        name,
        inspectFile(bytes),
        error: error,
        onShare: () => shareFileBytes(context, name, bytes),
      );
    }
    return;
  }
  if (saveKind != null) {
    try {
      await FileLibrary.instance.save(
        name,
        bytes,
        formatLabel: db.formatLabel,
        tv: db.tvChannels.length,
        radio: db.radioChannels.length,
        kind: saveKind,
      );
      notifyLibraryChanged();
    } catch (_) {
      // Keeping a copy is a convenience; editing works without it.
    }
  }
  if (!context.mounted) return;
  await Navigator.of(context).push(MaterialPageRoute(
    builder: (_) => ChannelEditorScreen(plugin: plugin, db: db!, initialTool: initialTool),
  ));
}

/// A full flash read of a Sunplus receiver: its channel list is taken out as
/// a normal db15 file (the dump itself is never changed).
Future<void> _openFlashDump(BuildContext context, String name, Uint8List bytes, {String? saveKind}) async {
  Uint8List db15;
  try {
    db15 = SunplusFlashDump.toDb15(bytes);
  } on FormatException catch (e) {
    await showFileReport(context, name, inspectFile(bytes),
        error: e.message, onShare: () => shareFileBytes(context, name, bytes));
    return;
  }
  if (!context.mounted) return;
  final go = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      icon: const Icon(Icons.memory_rounded, color: AppTheme.violet, size: 40),
      title: const Text('نسخة فلاش كاملة'),
      content: const Text(
        'الملف ده قراية كاملة لفلاش رسيفر صن بلص (فيها السوفت كله). '
        'طلّعنا منها قايمة القنوات في ملف قنوات عادي (db15) تقدر تعدّله وتحمّله من قايمة USB.\n\n'
        'ماتكتبش نسخة الفلاش نفسها على الرسيفر، وخلّي معاك الأصلية.',
        style: TextStyle(height: 1.6),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('افتح القنوات')),
      ],
    ),
  );
  if (go != true || !context.mounted) return;
  final base = name.contains('.') ? name.substring(0, name.lastIndexOf('.')) : name;
  await openChannelBytes(context, '${base}_channels.bin', db15, saveKind: saveKind);
}

/// "Merge files": pick the first file, then the editor asks for the second.
Future<void> pickAndMerge(BuildContext context) async {
  final picked = await pickChannelFile(context);
  if (picked == null || !context.mounted) return;
  await openChannelBytes(context, picked.$1, picked.$2, initialTool: EditorTool.merge);
}

/// Pick + open in one step.
Future<void> pickAndOpen(BuildContext context) async {
  final picked = await pickChannelFile(context);
  if (picked == null || !context.mounted) return;
  await openChannelBytes(context, picked.$1, picked.$2);
}

/// Pick a file and only say what it is.
Future<void> pickAndInspect(BuildContext context) async {
  final picked = await pickChannelFile(context);
  if (picked == null || !context.mounted) return;
  final report = inspectFile(picked.$2);
  // A file published in «ready files» is named exactly (needs the internet).
  String? match;
  try {
    final sha = sha256.convert(picked.$2).toString();
    final files = await ReadyFilesCatalog.fetchAll().timeout(const Duration(seconds: 10));
    for (final f in files) {
      if (f.sha == sha) {
        match = f.path.startsWith('receiver_files/')
            ? 'الملف ده نفس ملف «${f.title}» من «ملفات جاهزة» لريسيفر ${f.group}'
            : 'الملف ده نفس ملف «${f.title}» من «ملفات جاهزة»، مجموعة: ${f.group}';
        break;
      }
    }
  } catch (_) {}
  if (!context.mounted) return;
  await showFileReport(
    context,
    picked.$1,
    report,
    match: match,
    onOpen: report.supported ? () => openChannelBytes(context, picked.$1, picked.$2) : null,
  );
}

/// Bottom sheet describing what a file is.
Future<void> showFileReport(
  BuildContext context,
  String name,
  FileReport report, {
  Object? error,
  String? match,
  VoidCallback? onOpen,
  VoidCallback? onShare,
}) {
  final color = report.supported ? AppTheme.green : AppTheme.amber;
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (ctx) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              width: 72,
              height: 72,
              alignment: Alignment.center,
              margin: const EdgeInsets.only(bottom: 14),
              decoration: BoxDecoration(gradient: AppTheme.toolGradient(color), shape: BoxShape.circle),
              child: Icon(
                report.supported ? Icons.verified_rounded : Icons.help_outline_rounded,
                color: Colors.white,
                size: 38,
              ),
            ),
            Text(
              report.supported ? 'ملف مدعوم ✓' : 'الملف ده مش هينفع يتفتح',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: color),
            ),
            const SizedBox(height: 4),
            Text(
              name,
              textAlign: TextAlign.center,
              textDirection: TextDirection.ltr,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: Theme.of(ctx).hintColor),
            ),
            const SizedBox(height: 16),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(report.title, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
                    const SizedBox(height: 6),
                    Text(report.detail, style: const TextStyle(height: 1.6)),
                    if (match != null) ...[
                      const SizedBox(height: 8),
                      Text(match, style: const TextStyle(color: AppTheme.green, fontWeight: FontWeight.w700)),
                    ],
                    if (error != null && report.supported) ...[
                      const SizedBox(height: 6),
                      Text('$error', style: const TextStyle(color: AppTheme.rose, fontSize: 12)),
                    ],
                  ],
                ),
              ),
            ),
            if (onOpen != null) ...[
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: () {
                  Navigator.pop(ctx);
                  onOpen();
                },
                icon: const Icon(Icons.edit_note_rounded),
                label: const Text('افتحه وعدّل'),
              ),
            ],
            if (onShare != null) ...[
              const SizedBox(height: 16),
              Text(
                'التطبيق مش بيعدّل الملف ده، بس تقدر تحفظه زي ما هو وتحمّله على الرسيفر.',
                textAlign: TextAlign.center,
                style: TextStyle(color: Theme.of(ctx).hintColor, height: 1.5),
              ),
              const SizedBox(height: 10),
              FilledButton.tonalIcon(
                onPressed: () {
                  Navigator.pop(ctx);
                  onShare();
                },
                icon: const Icon(Icons.ios_share_rounded),
                label: const Text('احفظه أو شاركه زي ما هو'),
              ),
            ],
          ],
        ),
      ),
    ),
  );
}
