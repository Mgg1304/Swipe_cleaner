import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:photo_manager_image_provider/photo_manager_image_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() => runApp(const SwipeCleanerApp());

const _monthNames = [
  'Enero',
  'Febrero',
  'Marzo',
  'Abril',
  'Mayo',
  'Junio',
  'Julio',
  'Agosto',
  'Septiembre',
  'Octubre',
  'Noviembre',
  'Diciembre',
];

String _monthKey(AssetEntity a) {
  final d = a.createDateTime;
  return '${d.year}-${d.month.toString().padLeft(2, '0')}';
}

String _monthLabel(String key) {
  final p = key.split('-');
  return '${_monthNames[int.parse(p[1]) - 1]} ${p[0]}';
}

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

/// Decisión tomada sobre una foto, con su estado anterior para poder deshacerla.
class _Decision {
  _Decision(this.asset, this.wasKept, this.wasQueued);
  final AssetEntity asset;
  final bool wasKept;
  final bool wasQueued;
}

class CleanerPage extends StatefulWidget {
  const CleanerPage({super.key});

  @override
  State<CleanerPage> createState() => _CleanerPageState();
}

class _CleanerPageState extends State<CleanerPage> {
  static const _threshold = 110.0;
  static const _keptKey = 'kept_ids';

  // Toda la galería, ordenada de más reciente a más antigua, y agrupada por mes.
  List<AssetEntity> allPhotos = [];
  Map<String, List<AssetEntity>> groups = {};
  List<String> monthKeys = [];

  // Estado global (se mantiene al cambiar de mes o de modo).
  final Set<String> kept = {}; // fotos conservadas
  final Map<String, AssetEntity> toDelete = {}; // marcadas para eliminar
  bool includeKept = false; // incluir fotos ya revisadas al empezar una revisión
  bool byMonth = true; // modo de la pantalla de inicio: mes a mes o todas

  // Estado de la revisión en curso.
  bool reviewing = false;
  String? month; // null + reviewing = todas las fotos
  List<AssetEntity> photos = [];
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
      all = List.of(await albums.first.getAssetListRange(start: 0, end: total));
    }
    all.sort((a, b) => b.createDateTime.compareTo(a.createDateTime));
    setState(() {
      allPhotos = all;
      toDelete.clear();
      reviewing = false;
      month = null;
      photos = [];
      index = 0;
      history.clear();
      _regroup();
      loading = false;
    });
  }

  void _regroup() {
    final map = <String, List<AssetEntity>>{};
    for (final a in allPhotos) {
      (map[_monthKey(a)] ??= []).add(a);
    }
    groups = map;
    monthKeys = map.keys.toList()..sort((a, b) => b.compareTo(a));
  }

  /// Foto aún sin revisar: ni conservada ni marcada para eliminar.
  bool _isPending(AssetEntity a) =>
      !kept.contains(a.id) && !toDelete.containsKey(a.id);

  /// Fotos que se revisarán al abrir [key] (un mes) o todas si es null.
  List<AssetEntity> _scope(String? key) {
    final base = key == null ? allPhotos : (groups[key] ?? const <AssetEntity>[]);
    return includeKept ? List.of(base) : base.where(_isPending).toList();
  }

  Future<void> _saveKept() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_keptKey, kept.toList());
  }

  void _open(String? key) {
    final list = _scope(key);
    if (list.isEmpty) {
      final msg = includeKept
          ? 'No hay fotos que revisar.'
          : 'Ya está todo revisado. Activa «Incluir fotos ya revisadas» para volver a verlas.';
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
      return;
    }
    setState(() {
      reviewing = true;
      month = key;
      photos = list;
      index = 0;
      history.clear();
      drag = Offset.zero;
      dur = Duration.zero;
    });
  }

  void _backToHome() {
    if (busy) return;
    setState(() {
      reviewing = false;
      month = null;
      photos = [];
      index = 0;
      history.clear();
      drag = Offset.zero;
      dur = Duration.zero;
    });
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
    history.add(
      _Decision(asset, kept.contains(asset.id), toDelete.containsKey(asset.id)),
    );
    if (delete) {
      kept.remove(asset.id);
      toDelete[asset.id] = asset;
    } else {
      toDelete.remove(asset.id);
      kept.add(asset.id);
    }
    _saveKept();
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
    final id = last.asset.id;
    kept.remove(id);
    toDelete.remove(id);
    if (last.wasKept) kept.add(id);
    if (last.wasQueued) toDelete[id] = last.asset;
    _saveKept();
    setState(() {
      index--;
      drag = Offset.zero;
    });
  }

  Future<void> _confirmDelete() async {
    final ids = toDelete.keys.toList();
    if (ids.isEmpty) return;
    final deleted = (await PhotoManager.editor.deleteWithIds(ids)).toSet();
    if (deleted.isEmpty) return; // el usuario canceló el diálogo del sistema
    final removedBefore =
        photos.take(index).where((a) => deleted.contains(a.id)).length;
    setState(() {
      allPhotos.removeWhere((a) => deleted.contains(a.id));
      toDelete.removeWhere((id, _) => deleted.contains(id));
      kept.removeAll(deleted);
      photos.removeWhere((a) => deleted.contains(a.id));
      history.removeWhere((d) => deleted.contains(d.asset.id));
      index = (index - removedBefore).clamp(0, photos.length);
      _regroup();
    });
    _saveKept();
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('${deleted.length} fotos eliminadas')),
      );
    }
  }

  // ---------------------------------------------------------------- UI

  @override
  Widget build(BuildContext context) {
    final title = !reviewing
        ? 'Swipe Cleaner'
        : (month == null ? 'Todas las fotos' : _monthLabel(month!));
    return PopScope(
      canPop: !reviewing,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _backToHome();
      },
      child: Scaffold(
        appBar: AppBar(
          leading: reviewing
              ? IconButton(
                  icon: const Icon(Icons.arrow_back),
                  onPressed: _backToHome,
                )
              : null,
          title: Text(title),
          centerTitle: true,
          actions: [
            if (reviewing && !loading && !denied)
              Padding(
                padding: const EdgeInsets.only(right: 16),
                child: Center(
                  child:
                      Text('${math.max(0, photos.length - index)} restantes'),
                ),
              ),
          ],
        ),
        body: SafeArea(child: _body()),
      ),
    );
  }

  Widget _body() {
    if (loading) return const Center(child: CircularProgressIndicator());
    if (denied) return _deniedView();
    return reviewing ? _swipeView() : _homeView();
  }

  Widget _deniedView() {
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

  // ---- Pantalla de inicio: selector Mes a mes / Todas

  Widget _homeView() {
    if (allPhotos.isEmpty) {
      return Column(
        children: [
          const Expanded(
            child: Center(child: Text('No hay fotos en la galería')),
          ),
          _deleteBar(),
        ],
      );
    }
    return Column(
      children: [
        _modeToggle(),
        SwitchListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: 20),
          title: const Text('Incluir fotos ya revisadas'),
          subtitle: const Text(
            'Para volver a ver las que conservaste y cambiar de opinión',
          ),
          value: includeKept,
          onChanged: (v) => setState(() => includeKept = v),
        ),
        Expanded(child: byMonth ? _monthList() : _allPanel()),
        _deleteBar(),
        const SizedBox(height: 8),
      ],
    );
  }

  /// Dos botones: el modo activo va destacado y el otro apagado.
  Widget _modeToggle() {
    Widget option(String label, bool selected, VoidCallback onTap) {
      return Expanded(
        child: selected
            ? FilledButton(
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(46),
                ),
                onPressed: onTap,
                child: Text(label),
              )
            : TextButton(
                style: TextButton.styleFrom(
                  minimumSize: const Size.fromHeight(46),
                  foregroundColor: Colors.white38,
                ),
                onPressed: onTap,
                child: Text(label),
              ),
      );
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
      child: Container(
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(
          color: Colors.white10,
          borderRadius: BorderRadius.circular(30),
        ),
        child: Row(
          children: [
            option('Mes a mes', byMonth, () => setState(() => byMonth = true)),
            const SizedBox(width: 4),
            option('Todas', !byMonth, () => setState(() => byMonth = false)),
          ],
        ),
      ),
    );
  }

  Widget _monthList() {
    return ListView.builder(
      itemCount: monthKeys.length,
      itemBuilder: (context, i) {
        final key = monthKeys[i];
        final base = groups[key]!;
        final pending = base.where(_isPending).length;
        final keptCount = base.where((a) => kept.contains(a.id)).length;
        final parts = <String>[
          if (pending > 0) '$pending por revisar' else 'Revisado',
          if (keptCount > 0) '$keptCount conservadas',
        ];
        return ListTile(
          leading: ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: SizedBox(
              width: 56,
              height: 56,
              child: AssetEntityImage(
                base.first,
                isOriginal: false,
                thumbnailSize: const ThumbnailSize.square(150),
                fit: BoxFit.cover,
              ),
            ),
          ),
          title: Text(_monthLabel(key)),
          subtitle: Text(parts.join(' · ')),
          trailing: pending == 0
              ? const Icon(Icons.check_circle, color: Colors.greenAccent)
              : const Icon(Icons.chevron_right),
          onTap: () => _open(key),
        );
      },
    );
  }

  Widget _allPanel() {
    final count = _scope(null).length;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.photo_library_outlined,
                size: 64, color: Colors.white38),
            const SizedBox(height: 16),
            const Text(
              'Recorre toda tu galería, de la más reciente a la más antigua.',
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 24),
            FilledButton.icon(
              style: FilledButton.styleFrom(
                minimumSize: const Size(220, 52),
              ),
              onPressed: () => _open(null),
              icon: const Icon(Icons.swipe),
              label: Text('Revisar $count fotos'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _deleteBar() {
    if (toDelete.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
      child: FilledButton.icon(
        style: FilledButton.styleFrom(
          backgroundColor: Colors.red.shade700,
          minimumSize: const Size.fromHeight(48),
        ),
        onPressed: _confirmDelete,
        icon: const Icon(Icons.delete_forever),
        label: Text('Eliminar ${toDelete.length} fotos del móvil'),
      ),
    );
  }

  // ---- Pantalla de swipe

  Widget _swipeView() {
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
        _deleteBar(),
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
              month == null
                  ? '¡Has revisado todas las fotos!'
                  : '¡Has revisado ${_monthLabel(month!)}!',
              style: Theme.of(context).textTheme.titleLarge,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            Text(
              toDelete.isEmpty
                  ? 'No hay fotos pendientes de eliminar.'
                  : '${toDelete.length} fotos pendientes de eliminar.',
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 24),
            FilledButton.tonal(
              onPressed: _backToHome,
              child: const Text('Volver al inicio'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _topCard(AssetEntity asset) {
    final progress = (drag.dx.abs() / _threshold).clamp(0.0, 1.0);
    final deleting = drag.dx < 0;
    final badge = _statusBadge(asset);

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
        transform: Matrix4.translationValues(drag.dx, drag.dy, 0)
          ..rotateZ(drag.dx / 1200),
        transformAlignment: Alignment.bottomCenter,
        child: Stack(
          fit: StackFit.expand,
          children: [
            _photoCard(asset),
            if (badge != null)
              Positioned(
                bottom: 16,
                left: 0,
                right: 0,
                child: Center(child: badge),
              ),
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

  /// Etiqueta que indica el estado previo de la foto (solo si ya se revisó).
  Widget? _statusBadge(AssetEntity a) {
    if (kept.contains(a.id)) return _chip('Conservada', Colors.greenAccent);
    if (toDelete.containsKey(a.id)) {
      return _chip('Marcada para eliminar', Colors.redAccent);
    }
    return null;
  }

  Widget _chip(String text, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
      decoration: BoxDecoration(
        color: Colors.black87,
        border: Border.all(color: color),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        text,
        style: TextStyle(color: color, fontWeight: FontWeight.w600),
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
