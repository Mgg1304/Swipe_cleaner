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

const _order = OrderOption(type: OrderOptionType.createDate, asc: false);

FilterOptionGroup _allFilter() => FilterOptionGroup(orders: [_order]);

FilterOptionGroup _rangeFilter(DateTime min, DateTime max) => FilterOptionGroup(
      orders: [_order],
      createTimeCond: DateTimeCond(min: min, max: max),
    );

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
  static const _keptKey = 'kept_v2'; // entradas "yyyy-MM|id"
  static const _legacyKey = 'kept_ids'; // ids guardados sin mes (versión anterior)
  static const _pageSize = 100; // fotos que se cargan cada vez en "Todas"
  static const _prefetchAt = 50; // cuando quedan estas, se cargan las siguientes

  // Galería
  AssetPathEntity? allPath;
  int totalAll = 0;

  // Meses: solo se conoce cuántas fotos tiene cada uno; las fotos de un mes
  // se cargan al entrar en él y se guardan en caché.
  List<String> monthKeys = [];
  final Map<String, int> monthCounts = {};
  final Map<String, List<AssetEntity>> monthCache = {};
  bool monthsLoading = false;

  // Estado global (se mantiene al cambiar de mes o de modo).
  final Map<String, String> kept = {}; // id de foto conservada -> mes ('' si aún no se sabe)
  final Map<String, AssetEntity> toDelete = {}; // marcadas para eliminar
  bool includeKept = false; // incluir fotos ya revisadas al empezar una revisión
  bool byMonth = true; // modo de la pantalla de inicio: mes a mes o todas

  // Revisión en curso.
  bool reviewing = false;
  bool loadingReview = false;
  String? month; // null + reviewing = todas las fotos
  List<AssetEntity> photos = [];
  final List<_Decision> history = [];
  int index = 0;
  int _openToken = 0; // invalida cargas en curso al salir o cambiar de revisión

  // Carga por páginas del modo "Todas".
  int allOffset = 0;
  final Set<String> rawLoadedIds = {};
  bool allExhausted = false;
  bool loadingMore = false;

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
    kept.clear();
    for (final id in prefs.getStringList(_legacyKey) ?? <String>[]) {
      kept[id] = '';
    }
    for (final e in prefs.getStringList(_keptKey) ?? <String>[]) {
      final i = e.indexOf('|');
      if (i > 0) kept[e.substring(i + 1)] = e.substring(0, i);
    }

    final albums = await PhotoManager.getAssetPathList(
      type: RequestType.image,
      onlyAll: true,
      filterOption: _allFilter(),
    );
    final path = albums.isEmpty ? null : albums.first;
    final total = path == null ? 0 : await path.assetCountAsync;
    setState(() {
      allPath = path;
      totalAll = total;
      toDelete.clear();
      monthCache.clear();
      monthKeys = [];
      monthCounts.clear();
      reviewing = false;
      loadingReview = false;
      month = null;
      photos = [];
      index = 0;
      history.clear();
      _openToken++;
      loading = false;
    });
    _migrateLegacy(); // en segundo plano
    _loadMonths(); // en segundo plano
  }

  Future<int> _count(DateTime min, DateTime max) async {
    final paths = await PhotoManager.getAssetPathList(
      type: RequestType.image,
      onlyAll: true,
      filterOption: _rangeFilter(min, max),
    );
    if (paths.isEmpty) return 0;
    return paths.first.assetCountAsync;
  }

  /// Averigua qué meses tienen fotos y cuántas, sin cargar las fotos.
  Future<void> _loadMonths() async {
    final path = allPath;
    if (path == null || totalAll == 0) {
      if (mounted) setState(() => monthsLoading = false);
      return;
    }
    setState(() => monthsLoading = true);
    const ms = Duration(milliseconds: 1);
    try {
      final newest =
          (await path.getAssetListRange(start: 0, end: 1)).first.createDateTime;
      final oldest = (await path.getAssetListRange(
        start: totalAll - 1,
        end: totalAll,
      ))
          .first
          .createDateTime;
      final firstYear = math.min(oldest.year, newest.year);
      final lastYear = math.max(DateTime.now().year, newest.year);

      // 1) años con fotos
      final years = <int>[
        for (var y = firstYear; y <= lastYear; y++) y,
      ];
      final yearCounts = await Future.wait(
        years.map((y) => _count(DateTime(y), DateTime(y + 1).subtract(ms))),
      );
      final activeYears = <int>[
        for (var i = 0; i < years.length; i++)
          if (yearCounts[i] > 0) years[i],
      ];

      // 2) meses con fotos dentro de esos años
      final entries = await Future.wait([
        for (final y in activeYears)
          for (var m = 1; m <= 12; m++)
            _count(DateTime(y, m), DateTime(y, m + 1).subtract(ms)).then(
              (c) => MapEntry('$y-${m.toString().padLeft(2, '0')}', c),
            ),
      ]);
      final counts = <String, int>{
        for (final e in entries)
          if (e.value > 0) e.key: e.value,
      };
      if (!mounted) return;
      setState(() {
        monthCounts
          ..clear()
          ..addAll(counts);
        monthKeys = counts.keys.toList()..sort((a, b) => b.compareTo(a));
        monthsLoading = false;
      });
    } catch (_) {
      if (mounted) setState(() => monthsLoading = false);
    }
  }

  /// Carga todas las fotos de un mes (solo al entrar en él).
  Future<List<AssetEntity>> _fetchMonth(String key) async {
    final p = key.split('-');
    final y = int.parse(p[0]);
    final m = int.parse(p[1]);
    final paths = await PhotoManager.getAssetPathList(
      type: RequestType.image,
      onlyAll: true,
      filterOption: _rangeFilter(
        DateTime(y, m),
        DateTime(y, m + 1).subtract(const Duration(milliseconds: 1)),
      ),
    );
    if (paths.isEmpty) return [];
    final total = await paths.first.assetCountAsync;
    final list = List.of(
      await paths.first.getAssetListRange(start: 0, end: total),
    );
    list.sort((a, b) => b.createDateTime.compareTo(a.createDateTime));
    return list;
  }

  /// Foto aún sin revisar: ni conservada ni marcada para eliminar.
  bool _isPending(AssetEntity a) =>
      !kept.containsKey(a.id) && !toDelete.containsKey(a.id);

  Future<void> _saveKept() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(
      _keptKey,
      [
        for (final e in kept.entries)
          if (e.value.isNotEmpty) '${e.value}|${e.key}',
      ],
    );
    await prefs.setStringList(
      _legacyKey,
      [
        for (final e in kept.entries)
          if (e.value.isEmpty) e.key,
      ],
    );
  }

  /// Averigua el mes de las fotos conservadas en versiones anteriores
  /// (que solo guardaban el id) para poder contarlas por mes.
  Future<void> _migrateLegacy() async {
    final ids = [
      for (final e in kept.entries)
        if (e.value.isEmpty) e.key,
    ];
    if (ids.isEmpty) return;
    for (var i = 0; i < ids.length; i += 25) {
      final chunk = ids.sublist(i, math.min(i + 25, ids.length));
      final assets = await Future.wait(
        chunk.map((id) => AssetEntity.fromId(id)),
      );
      if (!mounted) return;
      setState(() {
        for (var j = 0; j < chunk.length; j++) {
          final a = assets[j];
          if (a != null && kept.containsKey(chunk[j])) {
            kept[chunk[j]] = _monthKey(a);
          }
        }
      });
    }
    _saveKept();
  }

  /// Al cargar un mes: completa el mes de fotos antiguas y descarta
  /// conservadas que ya no existen en la galería.
  void _reconcileMonth(String key, List<AssetEntity> list) {
    final ids = list.map((a) => a.id).toSet();
    var changed = false;
    if (list.length == (monthCounts[key] ?? -1)) {
      kept.removeWhere((id, m) {
        final gone = m == key && !ids.contains(id);
        if (gone) changed = true;
        return gone;
      });
    }
    for (final a in list) {
      if (kept[a.id] == '') {
        kept[a.id] = key;
        changed = true;
      }
    }
    if (changed) _saveKept();
  }

  void _noPhotosMessage() {
    final msg = includeKept
        ? 'No hay fotos que revisar.'
        : 'Ya está todo revisado. Activa «Incluir fotos ya revisadas» para volver a verlas.';
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  void _startReview(String? key) {
    reviewing = true;
    loadingReview = true;
    month = key;
    photos = [];
    index = 0;
    history.clear();
    drag = Offset.zero;
    dur = Duration.zero;
  }

  Future<void> _openMonth(String key) async {
    final token = ++_openToken;
    final cached = monthCache[key];
    setState(() {
      _startReview(key);
      loadingReview = cached == null;
    });
    final list = cached ?? await _fetchMonth(key);
    if (token != _openToken || !mounted) return;
    monthCache[key] = list;
    _reconcileMonth(key, list);
    final scope =
        includeKept ? List.of(list) : list.where(_isPending).toList();
    if (scope.isEmpty) {
      _noPhotosMessage();
      _backToHome();
      return;
    }
    setState(() {
      photos = scope;
      loadingReview = false;
    });
  }

  Future<void> _openAll() async {
    final token = ++_openToken;
    setState(() {
      _startReview(null);
      allOffset = 0;
      rawLoadedIds.clear();
      allExhausted = false;
      loadingMore = false;
    });
    await _loadMoreAll(token);
    if (token != _openToken || !mounted) return;
    if (photos.isEmpty) {
      _noPhotosMessage();
      _backToHome();
      return;
    }
    setState(() => loadingReview = false);
  }

  /// Carga la siguiente tanda de ~100 fotos del modo "Todas".
  Future<void> _loadMoreAll(int token) async {
    final path = allPath;
    if (path == null || loadingMore || allExhausted) return;
    loadingMore = true;
    var added = 0;
    try {
      while (!allExhausted && added < _pageSize) {
        final batch = await path.getAssetListRange(
          start: allOffset,
          end: allOffset + _pageSize,
        );
        if (token != _openToken) return;
        allOffset += batch.length;
        if (batch.length < _pageSize) allExhausted = true;
        for (final a in batch) {
          rawLoadedIds.add(a.id);
          if (kept[a.id] == '') kept[a.id] = _monthKey(a);
        }
        final fresh = (includeKept ? batch : batch.where(_isPending)).toList();
        photos.addAll(fresh);
        added += fresh.length;
      }
    } finally {
      if (token == _openToken) loadingMore = false;
    }
    if (mounted && token == _openToken) setState(() {});
  }

  void _maybePrefetch() {
    if (reviewing && month == null && photos.length - index <= _prefetchAt) {
      _loadMoreAll(_openToken);
    }
  }

  void _backToHome() {
    if (busy) return;
    _openToken++;
    setState(() {
      reviewing = false;
      loadingReview = false;
      loadingMore = false;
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
      _Decision(asset, kept.containsKey(asset.id), toDelete.containsKey(asset.id)),
    );
    if (delete) {
      kept.remove(asset.id);
      toDelete[asset.id] = asset;
    } else {
      toDelete.remove(asset.id);
      kept[asset.id] = _monthKey(asset);
    }
    _saveKept();
    setState(() {
      dur = Duration.zero;
      drag = Offset.zero;
      index++;
    });
    busy = false;
    _maybePrefetch();
  }

  void _undo() {
    if (busy || history.isEmpty) return;
    final last = history.removeLast();
    final id = last.asset.id;
    kept.remove(id);
    toDelete.remove(id);
    if (last.wasKept) kept[id] = _monthKey(last.asset);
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
    final deletedAssets =
        toDelete.values.where((a) => deleted.contains(a.id)).toList();
    final removedBefore =
        photos.take(index).where((a) => deleted.contains(a.id)).length;
    final rawRemoved = deleted.where(rawLoadedIds.contains).length;
    setState(() {
      toDelete.removeWhere((id, _) => deleted.contains(id));
      for (final id in deleted) {
        kept.remove(id);
      }
      photos.removeWhere((a) => deleted.contains(a.id));
      history.removeWhere((d) => deleted.contains(d.asset.id));
      index = (index - removedBefore).clamp(0, photos.length);
      // Ajustes de la carga por páginas y de los meses.
      allOffset = math.max(0, allOffset - rawRemoved);
      rawLoadedIds.removeAll(deleted);
      totalAll = math.max(0, totalAll - deleted.length);
      for (final list in monthCache.values) {
        list.removeWhere((a) => deleted.contains(a.id));
      }
      for (final a in deletedAssets) {
        final k = _monthKey(a);
        final left = (monthCounts[k] ?? 0) - 1;
        if (left <= 0) {
          monthCounts.remove(k);
          monthKeys.remove(k);
          monthCache.remove(k);
        } else {
          monthCounts[k] = left;
        }
      }
    });
    _saveKept();
    _maybePrefetch();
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
    final remaining = math.max(0, photos.length - index);
    final plus = (month == null && !allExhausted) ? '+' : '';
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
            if (reviewing && !loading && !denied && !loadingReview)
              Padding(
                padding: const EdgeInsets.only(right: 16),
                child: Center(child: Text('$remaining$plus restantes')),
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
    if (allPath == null || totalAll == 0) {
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

  String _fotos(int n) => n == 1 ? '1 foto' : '$n fotos';

  Widget _monthList() {
    if (monthsLoading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (monthKeys.isEmpty) {
      return const Center(child: Text('No hay fotos en la galería'));
    }

    // Conservadas y marcadas para eliminar por mes, sin abrir los meses.
    final keptBy = <String, int>{};
    for (final m in kept.values) {
      if (m.isNotEmpty) keptBy[m] = (keptBy[m] ?? 0) + 1;
    }
    final queuedBy = <String, int>{};
    for (final a in toDelete.values) {
      final k = _monthKey(a);
      queuedBy[k] = (queuedBy[k] ?? 0) + 1;
    }

    return ListView.builder(
      itemCount: monthKeys.length,
      itemBuilder: (context, i) {
        final key = monthKeys[i];
        final cached = monthCache[key];
        final total = monthCounts[key] ?? 0;
        final keptCount = keptBy[key] ?? 0;
        final pending = math.max(0, total - keptCount - (queuedBy[key] ?? 0));
        final done = pending == 0;
        return ListTile(
          leading: ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: SizedBox(
              width: 56,
              height: 56,
              child: (cached != null && cached.isNotEmpty)
                  ? AssetEntityImage(
                      cached.first,
                      isOriginal: false,
                      thumbnailSize: const ThumbnailSize.square(150),
                      fit: BoxFit.cover,
                    )
                  : const ColoredBox(
                      color: Colors.white10,
                      child: Icon(Icons.calendar_month),
                    ),
            ),
          ),
          title: Text(_monthLabel(key)),
          subtitle: Text(
            done
                ? 'Revisado · ${_fotos(total)}'
                : '$pending por revisar de $total',
          ),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (keptCount > 0) ...[
                const Icon(Icons.favorite, size: 16, color: Colors.greenAccent),
                const SizedBox(width: 4),
                Text('$keptCount'),
                const SizedBox(width: 10),
              ],
              done
                  ? const Icon(Icons.check_circle, color: Colors.greenAccent)
                  : const Icon(Icons.chevron_right),
            ],
          ),
          onTap: () => _openMonth(key),
        );
      },
    );
  }

  Widget _allPanel() {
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
            const SizedBox(height: 8),
            Text(
              '$totalAll fotos en la galería',
              style: const TextStyle(color: Colors.white54),
            ),
            const SizedBox(height: 24),
            FilledButton.icon(
              style: FilledButton.styleFrom(
                minimumSize: const Size(220, 52),
              ),
              onPressed: _openAll,
              icon: const Icon(Icons.swipe),
              label: const Text('Empezar a revisar'),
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
    if (loadingReview) return const Center(child: CircularProgressIndicator());
    final finished = index >= photos.length;
    // En "Todas" puede que se estén cargando más fotos.
    final waiting = finished && month == null && !allExhausted;
    if (waiting && !loadingMore) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _loadMoreAll(_openToken);
      });
    }
    return Column(
      children: [
        Expanded(
          child: waiting
              ? const Center(child: CircularProgressIndicator())
              : finished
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
    if (kept.containsKey(a.id)) {
      return _chip('Conservada', Colors.greenAccent);
    }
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
