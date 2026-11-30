import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:photo_manager_image_provider/photo_manager_image_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() => runApp(const SwipeCleanerApp());

class SwipeCleanerApp extends StatelessWidget {
  const SwipeCleanerApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Swipe Cleaner',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        brightness: Brightness.dark,
        colorSchemeSeed: Colors.pinkAccent,
      ),
      home: const CleanerPage(),
    );
  }
}

class _Decision {
  _Decision(this.asset, this.delete);
  final AssetEntity asset;
  final bool delete;
}

class CleanerPage extends StatefulWidget {
  const CleanerPage({super.key});

  @override
  State<CleanerPage> createState() => _CleanerPageState();
}

class _CleanerPageState extends State<CleanerPage> {
  static const _threshold = 110.0;
  static const _keptKey = 'kept_ids';

  List<AssetEntity> photos = [];
  final Set<String> kept = {};
  final List<AssetEntity> toDelete = [];
  final List<_Decision> history = [];

  int index = 0;
  Offset drag = Offset.zero;
  Duration dur = Duration.zero;
  bool busy = false;
  bool loading = true;
  bool denied = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      loading = true;
      denied = false;
    });
    final perm = await PhotoManager.requestPermissionExtend(
      requestOption: const PermissionRequestOption(
        androidPermission: AndroidPermission(
          type: RequestType.image,
          mediaLocation: false,
        ),
      ),
    );
    if (!perm.hasAccess) {
      setState(() {
        loading = false;
        denied = true;
      });
      return;
    }
    final prefs = await SharedPreferences.getInstance();
    kept
      ..clear()
      ..addAll(prefs.getStringList(_keptKey) ?? []);

    final albums = await PhotoManager.getAssetPathList(
      type: RequestType.image,
      onlyAll: true,
    );
    var all = <AssetEntity>[];
    if (albums.isNotEmpty) {
      final total = await albums.first.assetCountAsync;
      all = await albums.first.getAssetListRange(start: 0, end: total);
    }
    setState(() {
      photos = all.where((a) => !kept.contains(a.id)).toList();
      index = 0;
      history.clear();
      toDelete.clear();
      loading = false;
    });
  }

  Future<void> _saveKept() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_keptKey, kept.toList());
  }

  Future<void> _decide(bool delete) async {
    if (busy || index >= photos.length) return;
    busy = true;
    setState(() {
      dur = const Duration(milliseconds: 220);
      drag = Offset(delete ? -700 : 700, drag.dy);
    });
    await Future.delayed(const Duration(milliseconds: 220));
    final asset = photos[index];
    history.add(_Decision(asset, delete));
    if (delete) {
      toDelete.add(asset);
    } else {
      kept.add(asset.id);
      _saveKept();
    }
    setState(() {
      dur = Duration.zero;
      drag = Offset.zero;
      index++;
    });
    busy = false;
  }

  void _undo() {
    if (busy || history.isEmpty) return;
    final last = history.removeLast();
    if (last.delete) {
      toDelete.remove(last.asset);
    } else {
      kept.remove(last.asset.id);
      _saveKept();
    }
    setState(() {
      index--;
      drag = Offset.zero;
    });
  }

  Future<void> _confirmDelete() async {
    final ids = toDelete.map((a) => a.id).toList();
    if (ids.isEmpty) return;
    final deleted = (await PhotoManager.editor.deleteWithIds(ids)).toSet();
    if (deleted.isEmpty) return; // el usuario canceló el diálogo del sistema
    setState(() {
      photos.removeWhere((a) => deleted.contains(a.id));
      toDelete.removeWhere((a) => deleted.contains(a.id));
      history.removeWhere((d) => d.delete && deleted.contains(d.asset.id));
      index = (index - deleted.length).clamp(0, photos.length);
    });
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('${deleted.length} fotos eliminadas')),
      );
    }
  }

  // ---------------------------------------------------------------- UI

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Swipe Cleaner'),
        centerTitle: true,
        actions: [
          if (!loading && !denied)
            Padding(
              padding: const EdgeInsets.only(right: 16),
              child: Center(
                child: Text('${math.max(0, photos.length - index)} restantes'),
              ),
            ),
        ],
      ),
      body: SafeArea(child: _body()),
    );
  }

  Widget _body() {
    if (loading) return const Center(child: CircularProgressIndicator());
    if (denied) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'Necesito acceso a tus fotos para poder limpiarlas.',
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: PhotoManager.openSetting,
                child: const Text('Abrir ajustes'),
              ),
              TextButton(onPressed: _load, child: const Text('Reintentar')),
            ],
          ),
        ),
      );
    }

    final finished = index >= photos.length;
    return Column(
      children: [
        Expanded(
          child: finished
              ? _finishedView()
              : Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      if (index + 1 < photos.length)
                        Transform.scale(
                          scale: 0.94,
                          child: _photoCard(photos[index + 1]),
                        ),
                      _topCard(photos[index]),
                    ],
                  ),
                ),
        ),
        if (toDelete.isNotEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: Colors.red.shade700,
                minimumSize: const Size.fromHeight(48),
              ),
              onPressed: _confirmDelete,
              icon: const Icon(Icons.delete_forever),
              label: Text('Eliminar ${toDelete.length} fotos del móvil'),
            ),
          ),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 16),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              _roundButton(Icons.close, Colors.redAccent, 64,
                  finished ? null : () => _decide(true)),
              _roundButton(Icons.undo, Colors.amber, 48,
                  history.isEmpty ? null : _undo),
              _roundButton(Icons.favorite, Colors.greenAccent, 64,
                  finished ? null : () => _decide(false)),
            ],
          ),
        ),
      ],
    );
  }

  Widget _finishedView() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.check_circle, size: 72, color: Colors.greenAccent),
            const SizedBox(height: 16),
            Text(
              photos.isEmpty ? 'No hay fotos que revisar' : '¡Has revisado todo!',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 8),
            Text(
              toDelete.isEmpty
                  ? 'No hay fotos pendientes de eliminar.'
                  : '${toDelete.length} fotos pendientes de eliminar.',
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }

  Widget _topCard(AssetEntity asset) {
    final progress = (drag.dx.abs() / _threshold).clamp(0.0, 1.0);
    final deleting = drag.dx < 0;

    return GestureDetector(
      onPanStart: (_) => setState(() => dur = Duration.zero),
      onPanUpdate: (d) => setState(() => drag += d.delta),
      onPanEnd: (_) {
        if (drag.dx <= -_threshold) {
          _decide(true);
        } else if (drag.dx >= _threshold) {
          _decide(false);
        } else {
          setState(() {
            dur = const Duration(milliseconds: 200);
            drag = Offset.zero;
          });
        }
      },
      child: AnimatedContainer(
        duration: dur,
        curve: Curves.easeOut,
        transform: Matrix4.identity()
          ..translate(drag.dx, drag.dy)
          ..rotateZ(drag.dx / 1200),
        transformAlignment: Alignment.bottomCenter,
        child: Stack(
          fit: StackFit.expand,
          children: [
            _photoCard(asset),
            Positioned(
              top: 24,
              left: deleting ? null : 20,
              right: deleting ? 20 : null,
              child: Opacity(
                opacity: progress,
                child: _stamp(
                  deleting ? 'ELIMINAR' : 'CONSERVAR',
                  deleting ? Colors.redAccent : Colors.greenAccent,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _photoCard(AssetEntity asset) {
    return Card(
      clipBehavior: Clip.antiAlias,
      color: Colors.black,
      elevation: 6,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      child: SizedBox.expand(
        child: AssetEntityImage(
          asset,
          isOriginal: false,
          thumbnailSize: const ThumbnailSize(1080, 1080),
          fit: BoxFit.contain,
        ),
      ),
    );
  }

  Widget _stamp(String text, Color color) {
    return Transform.rotate(
      angle: text == 'ELIMINAR' ? 0.25 : -0.25,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        decoration: BoxDecoration(
          border: Border.all(color: color, width: 4),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Text(
          text,
          style: TextStyle(
            color: color,
            fontSize: 28,
            fontWeight: FontWeight.w900,
          ),
        ),
      ),
    );
  }

  Widget _roundButton(
      IconData icon, Color color, double size, VoidCallback? onTap) {
    final enabled = onTap != null;
    return Material(
      color: Colors.grey.shade900,
      shape: const CircleBorder(),
      elevation: enabled ? 4 : 0,
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: SizedBox(
          width: size,
          height: size,
          child: Icon(icon,
              color: enabled ? color : Colors.grey.shade700, size: size * 0.5),
        ),
      ),
    );
  }
}
