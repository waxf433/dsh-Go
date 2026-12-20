import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:image/image.dart' as image;
import 'package:xml/xml.dart';
import 'package:xml/xml_events.dart';

import 'pet_name_alias.dart';
import 'pet_pack_validator.dart';

part 'shimeji_pet_source.dart';

class ShimejiPetConversion {
  const ShimejiPetConversion(this.validated, this.warnings, this.mappedActionCount, this.unmappedActionNames);

  final ValidatedPetPack validated;
  final List<String> warnings;
  final int mappedActionCount;
  final List<String> unmappedActionNames;
}

/// Imports Shimeji-ee, single-role folders, and the XML/PNG subset of .mascot
/// ZIPs. Only static artwork and declarative tracks enter the schema-1 pack.
abstract final class ShimejiPetConverter {
  static bool hasManifest(PetArchive archive) => archive.fileNames.any(_isShimejiEntry);

  static ShimejiPetConversion convertArchive(
    Uint8List zip, {
    PetValidationProfile profile = PetValidationProfile.local,
  }) => convert(PetArchive.read(zip), profile: profile);

  static ShimejiPetConversion convert(PetArchive archive, {PetValidationProfile profile = PetValidationProfile.local}) {
    final source = _ShimejiSource(archive);
    final warnings = <String>{};
    final tracks = _readTracks(source, warnings);
    final byKind = <String, List<String>>{};
    final bindings = <String, (String, int)>{};
    void bind(String action, String aliases) {
      final key = aliases.toLowerCase().replaceAll(RegExp(r'[ _-]'), '');
      for (final MapEntry(key: kind, value: names) in _commonNames.entries) {
        final rank = names.indexOf(key);
        if (rank != -1 && (bindings[action] == null || rank < bindings[action]!.$2)) {
          bindings[action] = (kind, rank);
        }
      }
    }

    for (final track in tracks.keys) {
      bind(track, track);
    }
    if (source.behaviors case final file?) {
      final root = source.xml(file);
      for (final behavior in root.descendantElements.where((element) => element._tag == 'behavior')) {
        final name = behavior._attr('Name');
        final action = behavior._attr('Action') ?? name;
        if (name != null && action != null && tracks.containsKey(action)) bind(action, name);
      }
      warnings.add('behavior-rules-not-imported');
    }
    for (final MapEntry(key: action, value: (kind, _)) in bindings.entries) {
      (byKind[kind] ??= []).add(action);
    }
    String? first(String kind) => byKind[kind]?.reduce((a, b) => bindings[a]!.$2 <= bindings[b]!.$2 ? a : b);
    final idle = first('idle') ?? tracks.keys.first;
    if (first('idle') == null && source.actions != null) warnings.add('first-action-used-for-idle');
    final roam = first('walk') ?? first('run');
    final unmapped = List<String>.unmodifiable(tracks.keys.where((name) => !bindings.containsKey(name)));
    final idleExtras = {for (final name in unmapped) name, ...?byKind['idle']}..remove(idle);
    if (unmapped.any((name) => name != idle)) warnings.add('unmapped-actions-in-idle-pool');

    final metadata = _readMetadata(source);
    for (final field in ['author', 'license', 'source']) {
      if (!metadata.containsKey(field)) warnings.add('missing-$field');
    }
    final atlas = _makeAtlas(source, tracks);
    final warningList = List<String>.unmodifiable(warnings);
    const sheet = 'shimeji.png';
    final box = {'x': 0, 'y': 0, 'w': atlas.width, 'h': atlas.height};
    final animationJson = {
      for (final MapEntry(key: name, value: track) in tracks.entries)
        name: {
          'sheet': sheet,
          'frameW': atlas.width,
          'frameH': atlas.height,
          'cols': atlas.cols,
          'box': box,
          'loop': track.loop,
          'frames': [
            for (final pose in track.poses) {'i': atlas.cells[pose.art], 'ms': pose.ms},
          ],
        },
    };
    // Ignore ZIP timestamps, file order and discarded programs in the ID.
    final identity = sha256.convert(
      utf8.encode(
        jsonEncode(
          [
            sha256.convert(atlas.png).toString(),
            metadata,
            animationJson,
            bindings,
          ].map((value) => identical(value, bindings) ? bindings.map((k, v) => MapEntry(k, v.$1)) : value).toList(),
        ),
      ),
    );
    final id = 'shimeji-${identity.toString().substring(0, 20)}';
    final json = <String, Object?>{
      'schema': 1,
      'id': id,
      'name': metadata['name'] ?? source.name ?? 'Shimeji',
      for (final field in ['author', 'license', 'source', 'description']) field: ?metadata[field],
      'canvas': {'w': atlas.width, 'h': atlas.height},
      'anchor': {'x': atlas.anchorX, 'baseline': atlas.baseline},
      'contentBox': box,
      'pixelArt': true,
      'scale': 1,
      'animations': animationJson,
      'states': {
        'idle': [idle],
        if (first('sleep') case final sleep?) 'sleeping': [sleep],
        if (first('run') case final run?) 'working': [run],
      },
      'reactions': {
        'drag': ?first('drag'),
        'throw': ?first('throw'),
        'fall': ?first('fall'),
        'land': ?first('land'),
        if (first('poke') case final poke?) ...{'tapLeft': poke, 'tapRight': poke},
      },
      if (roam != null) 'roam': {'anim': roam, 'faces': _walkingFacing(tracks[roam]!)},
      'idlePool': [
        for (final name in idleExtras) {'anim': name, 'ms': tracks[name]!.duration, 'weight': 1},
      ],
      'timings': {
        'playMs': {for (final MapEntry(key: name, value: track) in tracks.entries) name: track.duration},
      },
      'shimejiImport': {
        'sourceId': ?metadata['id'],
        'mappedActionCount': bindings.length,
        'unmappedActionNames': unmapped,
        'warnings': warningList,
      },
    };
    final checked = PetPackValidator.validateParts(json, {sheet: atlas.png}, profile: profile);
    return ShimejiPetConversion(
      ValidatedPetPack(
        json: checked.json,
        pack: checked.pack,
        sheets: checked.sheets,
        dropped: List.unmodifiable(archive.fileNames.difference(source.used).toList()..sort()),
      ),
      warningList,
      bindings.length,
      unmapped,
    );
  }
}

const _commonNames = {
  'idle': ['idle', 'stand', 'standing', 'rest', 'resting', 'standup', '待机', '站立'],
  'walk': ['walk', 'walking', 'walkleft', 'walkright', 'walkalongworkareafloor', '行走', '歩く'],
  'run': ['run', 'running', 'runleft', 'runright', 'runalongworkareafloor', 'dash', '奔跑', '走る'],
  'sleep': ['sleep', 'sleeping', 'nap', 'napping', '睡觉', '睡眠', '寝る'],
  'drag': ['drag', 'dragged', 'dragging', 'pinched', 'resisting', '被拖拽'],
  'throw': ['throw', 'thrown', 'throwing', '被扔'],
  'fall': ['fall', 'falling', 'drop', '下落', '落下'],
  'land': ['land', 'landing', 'landed', 'bounce', 'bouncing', '落地'],
  'poke': ['poke', 'poked', 'poking', 'click', 'clicked', 'tap', 'tapped', 'petting', '戳'],
};

String _walkingFacing(_Track track) {
  final name = track.action.toLowerCase().replaceAll(RegExp(r'[ _-]'), '');
  if (name == 'walkright' || name == 'runright') return 'right';
  if (name == 'walkleft' || name == 'runleft') return 'left';
  final velocity = track.poses.map((pose) => pose.velocityX).where((x) => x != 0).firstOrNull;
  return velocity == null ? 'front' : (velocity < 0 ? 'left' : 'right');
}

typedef _Art = ({String path, int? x, int? y});
typedef _Pose = ({_Art art, int ms, int velocityX});

class _Track {
  const _Track(this.action, this.poses, this.loop);

  final String action;
  final List<_Pose> poses;
  final bool loop;
  int get duration => poses.fold(0, (total, pose) => total + pose.ms);
}

const _sourceSideCap = 512;
const _sourcePngCap = 1 << 20;

typedef _Atlas = ({Uint8List png, Map<_Art, int> cells, int width, int height, int cols, int anchorX, int baseline});

_Atlas _makeAtlas(_ShimejiSource source, Map<String, _Track> tracks) {
  final art = {
    for (final track in tracks.values)
      for (final pose in track.poses) pose.art,
  };
  final decoded = <String, image.Image>{};
  final cells = <_Art, int>{};
  final offsets = <_Art, (int, int)>{};
  var left = 0, right = 0, top = 0, bottom = 0, decodedPixels = 0;
  for (final entry in art) {
    final sprite = decoded.putIfAbsent(entry.path, () {
      final png = source.read(entry.path, maxBytes: _sourcePngCap);
      final size = pngSize(png);
      if (size == null) throw PetValidationException('png-header', entry.path);
      final (w, h) = size;
      if (w <= 0 || h <= 0 || w > _sourceSideCap || h > _sourceSideCap) {
        throw PetValidationException('sheet-decoded-size', entry.path);
      }
      decodedPixels += w * h;
      if (decodedPixels > petSheetDecodedCap ~/ 4) throw const PetValidationException('shimeji-frame-limit');
      return decodePetPng(png, path: entry.path).convert(format: image.Format.uint8, numChannels: 4);
    });
    final x = entry.x ?? sprite.width ~/ 2;
    final y = entry.y ?? sprite.height;
    cells[entry] = cells.length;
    offsets[entry] = (x, y);
    left = math.max(left, x);
    right = math.max(right, sprite.width - x);
    top = math.max(top, y);
    bottom = math.max(bottom, sprite.height - y);
  }
  final width = left + right, height = top + bottom;
  final maxCols = math.min(cells.length, petSheetSideCap ~/ width);
  var cols = 0, rows = 0;
  var best = petSheetSideCap + 1;
  for (var candidate = 1; candidate <= maxCols; candidate++) {
    final rowCount = (cells.length + candidate - 1) ~/ candidate;
    final sheetW = candidate * width, sheetH = rowCount * height;
    final longest = math.max(sheetW, sheetH);
    if (longest < best && sheetW * sheetH <= petSheetDecodedCap ~/ 4) {
      cols = candidate;
      rows = rowCount;
      best = longest;
    }
  }
  if (cols == 0) throw const PetValidationException('sheet-decoded-size');
  final atlas = image.Image(width: cols * width, height: rows * height, numChannels: 4);
  for (final MapEntry(key: entry, value: index) in cells.entries) {
    final (x, y) = offsets[entry]!;
    image.compositeImage(
      atlas,
      decoded[entry.path]!,
      dstX: (index % cols) * width + left - x,
      dstY: (index ~/ cols) * height + top - y,
      blend: image.BlendMode.direct,
    );
  }
  final png = image.encodePng(atlas, level: 6, singleFrame: true);
  return (png: png, cells: cells, width: width, height: height, cols: cols, anchorX: left, baseline: top);
}
