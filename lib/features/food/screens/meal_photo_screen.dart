import '../../../core/widgets/cyber_ui.dart';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import 'package:bio_cyber_os/l10n/app_localizations.dart';
import 'package:bio_cyber_os/l10n/context_l10n.dart';

import '../../../core/macro_display.dart';
import '../../../core/theme/app_colors.dart';
import '../services/meal_photo_service.dart';

const _bg = Color(0xFF070B12);
const _cyan = Color(0xFF00E5E8);
const _dim = Color(0xFF88CCFF);

/// What the user confirmed: foods with final weights, eaten now or planned.
typedef MealPhotoResult = ({List<MealItem> items, bool eaten});

String mealPhotoErrorText(AppLocalizations l, Object e) {
  final error = e is MealPhotoException ? e.error : MealPhotoError.failed;
  return switch (error) {
    MealPhotoError.notConfigured => l.mealPhotoErrNotConfigured,
    MealPhotoError.dailyLimit => l.mealPhotoErrDailyLimit,
    MealPhotoError.totalLimit => l.mealPhotoErrTotalLimit,
    MealPhotoError.signIn => l.mealPhotoErrSignIn,
    MealPhotoError.noRuler => l.mealPhotoErrNoRuler,
    MealPhotoError.busy => l.mealPhotoErrBusy,
    MealPhotoError.failed => l.mealPhotoErrFailed,
  };
}

double? _parse(String s) => double.tryParse(s.trim().replaceAll(',', '.'));
String _fmt(double v) =>
    v == v.roundToDouble() ? v.toInt().toString() : v.toStringAsFixed(1);

TextStyle _mono(Color c, double size, {bool bold = false}) => TextStyle(
  color: c,

  fontSize: size,
  height: 1.35,
  fontWeight: bold ? FontWeight.w800 : null,
);

InputDecoration _box(String label, {String? suffix}) => InputDecoration(
  labelText: label,
  suffixText: suffix,
  isDense: true,
  labelStyle: _mono(_dim, 12),
  enabledBorder: const OutlineInputBorder(
    borderRadius: BorderRadius.zero,
    borderSide: BorderSide(color: _cyan),
  ),
  focusedBorder: const OutlineInputBorder(
    borderRadius: BorderRadius.zero,
    borderSide: BorderSide(color: _cyan, width: 1.5),
  ),
);

class _ActionButton extends StatelessWidget {
  const _ActionButton(
    this.label,
    this.icon,
    this.onPressed, {
    this.color = _cyan,
  });

  final String label;
  final IconData icon;
  final VoidCallback? onPressed;
  final Color color;

  @override
  Widget build(BuildContext context) => CyberButton(
    label: label,
    icon: icon,
    onPressed: onPressed,
    primary: color == AppColors.cyberGold || icon == Icons.event,
  );
}

/// Shared photo handling of the two screens below.
mixin _PhotoTask<T extends StatefulWidget> on State<T> {
  final _picker = ImagePicker();
  Uint8List? photo;
  bool busy = false;
  String? error;

  Future<void> takePhoto(
    ImageSource source,
    double maxSide,
    Future<void> Function(Uint8List bytes) analyze,
  ) => _run(() async {
    final file = await _picker.pickImage(
      source: source,
      maxWidth: maxSide,
      maxHeight: maxSide,
      imageQuality: 88,
      requestFullMetadata: false,
    );
    if (file == null) return;
    final bytes = await file.readAsBytes();
    if (!mounted) return;
    setState(() => photo = bytes);
    await analyze(bytes);
  });

  Future<void> _run(Future<void> Function() task) async {
    final l = context.l10n;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await task();
    } catch (e) {
      debugPrint('Photo analysis failed: $e');
      if (mounted) setState(() => error = mealPhotoErrorText(l, e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Widget photoArea() => AspectRatio(
    aspectRatio: 4 / 3,
    child: DecoratedBox(
      decoration: BoxDecoration(border: Border.all(color: _cyan)),
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (photo != null) Image.memory(photo!, fit: BoxFit.contain),
          if (busy)
            ColoredBox(
              color: const Color(0x99050510),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const CircularProgressIndicator(color: AppColors.cyberGold),
                  const SizedBox(height: 12),
                  Text(context.l10n.mealPhotoWorking, style: _mono(_cyan, 12)),
                ],
              ),
            ),
        ],
      ),
    ),
  );

  Widget sourceButtons(void Function(ImageSource) onPick) => Row(
    children: [
      Expanded(
        child: _ActionButton(
          context.l10n.photoFromCamera,
          Icons.photo_camera,
          busy ? null : () => onPick(ImageSource.camera),
          color: AppColors.cyberGold,
        ),
      ),
      const SizedBox(width: 10),
      Expanded(
        child: _ActionButton(
          context.l10n.photoFromGallery,
          Icons.photo_library,
          busy ? null : () => onPick(ImageSource.gallery),
        ),
      ),
    ],
  );

  Widget errorText() => Padding(
    padding: const EdgeInsets.only(top: 12),
    child: Text(error!, style: _mono(Colors.redAccent, 13)),
  );
}

class MealPhotoScreen extends StatefulWidget {
  const MealPhotoScreen({
    super.key,
    required this.canLogAsEaten,
    @visibleForTesting this.initialResult,
    @visibleForTesting this.initialPhoto,
  });

  /// False for a future day, where food can only be planned.
  final bool canLogAsEaten;

  /// Shows this result without a photo and without a server.
  final MealAnalysis? initialResult;
  final Uint8List? initialPhoto;

  @override
  State<MealPhotoScreen> createState() => _MealPhotoScreenState();
}

class _EditableItem {
  _EditableItem(this.item)
    : grams = TextEditingController(text: _fmt(item.grams.roundToDouble()));

  final MealItem item;
  final TextEditingController grams;
  late bool selected = canSave;

  bool get canSave => item.check != NutritionCheck.impossible;
  double get weight => _parse(grams.text) ?? 0;
  bool get weightOk => weight > 0 && weight <= MealItem.maxGrams;
  bool get chosen => selected && canSave && weightOk;
}

class _MealPhotoScreenState extends State<MealPhotoScreen> with _PhotoTask {
  HandSize? _hand;
  List<_EditableItem>? _items;
  String _scale = 'none';
  MealPhotoModel _model = MealPhotoModel.haiku;

  /// The model that produced the result on screen.
  MealPhotoModel? _usedModel;

  @override
  void initState() {
    super.initState();
    photo = widget.initialPhoto;
    _loadModel();
    final initial = widget.initialResult;
    if (initial == null) {
      _loadHand();
    } else {
      _show(initial);
    }
  }

  @override
  void dispose() {
    _clearItems();
    super.dispose();
  }

  void _clearItems() {
    for (final i in _items ?? const <_EditableItem>[]) {
      i.grams.dispose();
    }
    _items = null;
  }

  Future<void> _loadHand() async {
    final hand = await MealPhotoService.loadHand();
    if (mounted) setState(() => _hand = hand);
  }

  Future<void> _loadModel() async {
    final model = await MealPhotoService.loadModel();
    if (mounted) setState(() => _model = model);
  }

  void _chooseModel(MealPhotoModel model) {
    setState(() => _model = model);
    MealPhotoService.saveModel(model);
  }

  Future<void> _calibrate() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(builder: (_) => HandCalibrationScreen(initial: _hand)),
    );
    await _loadHand();
  }

  Future<void> _pick(ImageSource source) => takePhoto(source, 1600, _analyze);

  Future<void> _analyze(Uint8List bytes) async {
    final model = _model;
    setState(() {
      _clearItems();
      _usedModel = null;
    });
    final res = await MealPhotoService.analyzeMeal(
      bytes,
      locale: Localizations.localeOf(context).languageCode,
      model: model,
      hand: _hand,
    );
    if (!mounted) return;
    setState(() {
      _show(res);
      _usedModel = model;
    });
  }

  String _modelName(AppLocalizations l, MealPhotoModel m) => switch (m) {
    MealPhotoModel.haiku => l.photoModelHaiku,
    MealPhotoModel.opus => l.photoModelOpus,
  };

  void _show(MealAnalysis res) {
    _items = res.items.map(_EditableItem.new).toList();
    _scale = res.scaleReference;
  }

  void _finish(bool eaten) {
    final chosen = [
      for (final i in _items!)
        if (i.chosen) i.item.withGrams(i.weight),
    ];
    Navigator.of(context).pop<MealPhotoResult>((items: chosen, eaten: eaten));
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final items = _items;
    final chosen = items?.where((i) => i.chosen).toList() ?? const [];
    final kcal = chosen.fold<double>(
      0,
      (sum, i) => sum + i.item.kcal * i.weight / 100,
    );

    return Scaffold(
      backgroundColor: _bg,
      appBar: AppBar(title: Text(l.mealPhotoTitle)),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (photo == null && !busy)
              Text(l.mealPhotoHint, style: _mono(_cyan, 13))
            else
              photoArea(),
            const SizedBox(height: 14),
            DropdownButtonFormField<MealPhotoModel>(
              // A new key shows the saved choice once it has been read.
              key: ValueKey(_model),
              initialValue: _model,
              isExpanded: true,
              dropdownColor: _bg,
              decoration: _box(l.photoModelLabel),
              items: [
                for (final m in MealPhotoModel.values)
                  DropdownMenuItem(
                    value: m,
                    child: Text(_modelName(l, m), style: _mono(_cyan, 14)),
                  ),
              ],
              onChanged: busy ? null : (m) => _chooseModel(m ?? _model),
            ),
            const SizedBox(height: 12),
            sourceButtons(_pick),
            if (photo != null && _usedModel != _model) ...[
              const SizedBox(height: 10),
              _ActionButton(
                l.photoAnalyzeAgain,
                Icons.refresh,
                busy ? null : () => _run(() => _analyze(photo!)),
              ),
            ],
            const SizedBox(height: 10),
            _ActionButton(
              _hand == null ? l.handCalibrateOptional : l.handCalibrated,
              _hand == null ? Icons.straighten : Icons.check,
              busy ? null : _calibrate,
              color: _dim,
            ),
            if (error != null) errorText(),
            if (items != null && items.isEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 16),
                child: Text(l.mealPhotoNoFood, style: _mono(_cyan, 13)),
              ),
            if (items != null && items.isNotEmpty) ...[
              const SizedBox(height: 16),
              if (_usedModel != null)
                Text(
                  l.photoModelUsed(_modelName(l, _usedModel!)),
                  style: _mono(_dim, 12),
                ),
              Text(switch (_scale) {
                'ruler' => l.mealPhotoScaleRuler,
                'hand' => l.mealPhotoScaleHand,
                'tableware' => l.mealPhotoScaleTableware,
                _ => l.mealPhotoScaleNone,
              }, style: _mono(_dim, 12)),
              const SizedBox(height: 8),
              for (final i in items) _itemTile(l, i),
              const SizedBox(height: 8),
              Text(
                l.mealPhotoTotal(kcal.round().toString()),
                style: _mono(AppColors.cyberGold, 15, bold: true),
              ),
              const SizedBox(height: 4),
              CyberStatusChip(
                label: l.aiEstimateNote,
                color: Colors.amber,
                icon: Icons.info_outline,
              ),
              const SizedBox(height: 12),
              if (widget.canLogAsEaten) ...[
                _ActionButton(
                  l.mealPhotoLogEaten,
                  Icons.check,
                  busy || chosen.isEmpty ? null : () => _finish(true),
                  color: AppColors.cyberGold,
                ),
                const SizedBox(height: 10),
              ],
              _ActionButton(
                l.mealPhotoLogPlan,
                Icons.event,
                busy || chosen.isEmpty ? null : () => _finish(false),
              ),
            ],
            const SizedBox(height: 18),
            Text(l.photoPrivacyNote, style: _mono(Colors.white54, 11)),
          ],
        ),
      ),
    );
  }

  Widget _itemTile(AppLocalizations l, _EditableItem i) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: CyberProductCard(
      child: Row(
        children: [
          Checkbox(
            value: i.selected,
            activeColor: _cyan,
            checkColor: Colors.black,
            onChanged: i.canSave
                ? (v) => setState(() => i.selected = v ?? false)
                : null,
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(i.item.name, style: _mono(_cyan, 14, bold: true)),
                if (i.canSave) ...[
                  Text(
                    l.mealPhotoItemDetails(
                      (i.item.kcal * i.weight / 100).round().toString(),
                      i.item.gramsMin.round().toString(),
                      i.item.gramsMax.round().toString(),
                    ),
                    style: _mono(_dim, 11),
                  ),
                  Text(
                    l.mealPhotoPer100(
                      MacroDisplay.macroLine(
                        i.item.protein,
                        i.item.carbs,
                        i.item.fat,
                        i.item.kcal,
                        estimated: true,
                      ),
                    ),
                    style: _mono(Colors.white54, 11),
                  ),
                ],
                if (i.item.check == NutritionCheck.doubtful)
                  Text(
                    l.mealPhotoDoubtful,
                    style: _mono(Colors.orangeAccent, 11),
                  ),
                if (!i.canSave)
                  Text(
                    l.mealPhotoImpossible,
                    style: _mono(Colors.redAccent, 11),
                  ),
                if (i.weight > MealItem.maxGrams)
                  Text(l.mealPhotoTooHeavy, style: _mono(Colors.redAccent, 11)),
              ],
            ),
          ),
          const SizedBox(width: 8),
          SizedBox(
            width: 92,
            child: TextField(
              controller: i.grams,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              style: _mono(_cyan, 15),
              decoration: _box(
                cyberTr(context, 'Weight', 'Тегло'),
                suffix: 'g',
              ),
              onChanged: (_) => setState(() {}),
            ),
          ),
        ],
      ),
    ),
  );
}

/// Optional: a photo of the hand beside a ruler, so later photos have a scale.
class HandCalibrationScreen extends StatefulWidget {
  const HandCalibrationScreen({super.key, this.initial});

  final HandSize? initial;

  @override
  State<HandCalibrationScreen> createState() => _HandCalibrationScreenState();
}

class _HandCalibrationScreenState extends State<HandCalibrationScreen>
    with _PhotoTask {
  late final Map<String, TextEditingController> _fields = {
    for (final k in HandSize.keys) k: TextEditingController(),
  };
  late bool _showFields = widget.initial != null;

  @override
  void initState() {
    super.initState();
    if (widget.initial != null) _fill(widget.initial!);
  }

  @override
  void dispose() {
    for (final c in _fields.values) {
      c.dispose();
    }
    super.dispose();
  }

  void _fill(HandSize hand) {
    for (final k in HandSize.keys) {
      final v = hand.values[k];
      _fields[k]!.text = v == null ? '' : _fmt(v);
    }
  }

  Future<void> _pick(ImageSource source) =>
      takePhoto(source, 2400, (bytes) async {
        final hand = await MealPhotoService.measureHand(bytes);
        if (!mounted) return;
        setState(() {
          _fill(hand);
          _showFields = true;
        });
      });

  Future<void> _save() async {
    final l = context.l10n;
    final values = <String, dynamic>{};
    for (final MapEntry(:key, value: field) in _fields.entries) {
      if (field.text.trim().isEmpty) continue;
      final v = _parse(field.text);
      if (v == null || !HandSize.isValid(key, v)) {
        final (min, max) = HandSize.limits[key]!;
        setState(
          () => error = l.handValueOutOfRange(
            _label(l, key),
            _fmt(min),
            _fmt(max),
          ),
        );
        return;
      }
      values[key] = v;
    }
    await MealPhotoService.saveHand(HandSize.fromJson(values));
    if (mounted) Navigator.of(context).pop();
  }

  String _label(AppLocalizations l, String key) => switch (key) {
    'middle_finger_length_cm' => l.handMiddleLength,
    'index_finger_length_cm' => l.handIndexLength,
    'index_finger_width_cm' => l.handIndexWidth,
    'thumb_nail_width_cm' => l.handThumbNail,
    _ => l.handKnuckles,
  };

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return Scaffold(
      backgroundColor: _bg,
      appBar: AppBar(title: Text(l.handTitle)),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Text(l.handHint, style: _mono(_cyan, 13)),
            const SizedBox(height: 14),
            if (photo != null || busy) ...[
              photoArea(),
              const SizedBox(height: 14),
            ],
            sourceButtons(_pick),
            if (error != null) errorText(),
            if (_showFields) ...[
              const SizedBox(height: 18),
              Text(l.handCheckValues, style: _mono(_dim, 12)),
              for (final k in HandSize.keys)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: TextField(
                    controller: _fields[k],
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    style: _mono(_cyan, 15),
                    decoration: _box(_label(l, k), suffix: 'cm'),
                  ),
                ),
              const SizedBox(height: 16),
              _ActionButton(
                l.save,
                Icons.check,
                busy ? null : _save,
                color: AppColors.cyberGold,
              ),
            ],
            const SizedBox(height: 18),
            Text(l.photoPrivacyNote, style: _mono(Colors.white54, 11)),
          ],
        ),
      ),
    );
  }
}
