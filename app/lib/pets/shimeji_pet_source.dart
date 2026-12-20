part of 'shimeji_pet_converter.dart';

final _numberedFrame = RegExp(r'^shime[0-9]+\.png$', caseSensitive: false);

bool _isShimejiEntry(String path) {
  final parts = path.toLowerCase().split('/');
  return (parts.length <= 4 && const {'actions.xml', 'behaviors.xml'}.contains(parts.last)) ||
      (parts.length <= 4 && _numberedFrame.hasMatch(parts.last));
}

class _ShimejiSource {
  _ShimejiSource(this.archive) : names = {for (final path in archive.fileNames) petNameAlias(path): path} {
    final directories = <String, List<String>>{};
    for (final path in archive.fileNames) {
      final parts = path.split('/');
      if (parts.length > 4 || !parts.last.toLowerCase().endsWith('.png') || parts.first == '__MACOSX') continue;
      final dir = path.substring(0, path.length - parts.last.length);
      (directories[dir] ??= []).add(path);
    }

    // Configuration scope, in order: role-local config, role-local .mascot,
    // EE's shared conf/{role,}, then a .mascot root plus img/.
    final roles = <(String, String, List<String>)>[];
    for (final MapEntry(key: dir, value: images) in directories.entries) {
      final parts = dir.isEmpty ? const <String>[] : dir.substring(0, dir.length - 1).split('/');
      final img = parts.indexWhere((name) => name.toLowerCase() == 'img');
      if ((img == -1 && parts.length > 1) || img > 1 || (img >= 0 && parts.length - img > 2)) continue;
      final parent = parts.isEmpty ? '' : '${parts.take(parts.length - 1).join('/')}${parts.length > 1 ? '/' : ''}';
      final roleName = parts.isEmpty || parts.last.toLowerCase() == 'img' ? null : parts.last;
      final prefix = img == -1 ? dir : '${parts.take(img).join('/')}${img == 0 ? '' : '/'}';
      final search = <String>{
        '${dir}conf/',
        dir,
        if (img >= 0 && roleName != null) '${prefix}conf/$roleName/',
        '${prefix}conf/',
        prefix,
        if (img == -1 && parts.isNotEmpty) '${parent}conf/',
        if (img == -1 && parts.isNotEmpty) parent,
      };
      final config = search
          .where((folder) => file('${folder}actions.xml') != null || file('${folder}behaviors.xml') != null)
          .firstOrNull;
      if (config == null && !images.any((path) => _numberedFrame.hasMatch(path.split('/').last))) continue;
      roles.add((dir, config ?? dir, images));
    }
    // A skin preview next to img/ is not a second role. Still reject two
    // separate img/<role>/ directories instead of choosing by ZIP order.
    roles.removeWhere((role) => roles.any((other) => other.$1.startsWith('${role.$1}img/') && role != other));
    if (roles.length != 1) throw PetValidationException(roles.isEmpty ? 'shimeji-manifest' : 'shimeji-role');
    final (dir, config, images) = roles.single;
    imageDir = dir;
    configDir = config;
    pngs = images.toSet();
    actions = file('${config}actions.xml');
    behaviors = file('${config}behaviors.xml');
    if (actions == null && behaviors != null) throw const PetValidationException('shimeji-manifest');
    final role = dir.isEmpty ? null : _cleanText(dir.substring(0, dir.length - 1).split('/').last);
    name = role?.toLowerCase() == 'img' ? null : role;
  }

  final PetArchive archive;
  final Map<String, String> names;
  final used = <String>{};
  late final Set<String> pngs;
  late final String imageDir, configDir;
  late final String? actions, behaviors, name;

  String? file(String path) => names[petNameAlias(path)];

  Uint8List read(String path, {required int maxBytes}) {
    used.add(path);
    return archive.readFile(path, maxBytes: maxBytes);
  }

  String imagePath(String authored) {
    final value = authored.startsWith('/') ? authored.substring(1) : authored;
    final parts = value.split('/');
    if (value.length > 256 ||
        value.contains(RegExp(r'[\\:%?#\x00-\x1f\x7f]')) ||
        parts.any((part) => part.isEmpty || part == '.' || part == '..') ||
        !parts.last.toLowerCase().endsWith('.png')) {
      throw const PetValidationException('shimeji-frame-reference');
    }
    // A leading slash is relative to the role in Shimeji-ee, never to the
    // filesystem. Only one of the selected role's indexed PNGs can be read.
    final path = file('$imageDir$value') ?? file(value);
    if (!pngs.contains(path)) throw const PetValidationException('sheet-missing');
    return path!;
  }

  XmlElement xml(String path) {
    try {
      final text = utf8.decode(read(path, maxBytes: petJsonCap));
      // Reject DTDs before reading any declaration; nothing here can resolve
      // entities, namespaces, stylesheets, Java classes or external files.
      if (text.contains('<!DOCTYPE') || text.contains('<!ENTITY')) {
        throw PetValidationException('shimeji-xml-unsupported', path);
      }
      var depth = 0, elements = 0;
      for (final event in parseEvents(text, validateNesting: true, validateDocument: true)) {
        if (event is XmlStartElementEvent) {
          if (++elements > 10000 || depth >= 32) throw PetValidationException('shimeji-xml-limit', path);
          if (!event.isSelfClosing) depth++;
        } else if (event is XmlEndElementEvent) {
          depth--;
        } else if (event is XmlDoctypeEvent || event is XmlProcessingEvent) {
          throw PetValidationException('shimeji-xml-unsupported', path);
        }
      }
      return XmlDocument.parse(text).rootElement;
    } on XmlException {
      throw PetValidationException('shimeji-xml', path);
    } on FormatException {
      throw PetValidationException('shimeji-xml', path);
    }
  }
}

extension on XmlElement {
  String get _tag => name.local.toLowerCase();

  String? _attr(String key) {
    for (final attr in attributes) {
      if (attr.name.prefix == null && attr.name.local.toLowerCase() == key.toLowerCase()) return attr.value;
    }
    return null;
  }
}

String? _cleanText(String? value, {int max = 256}) {
  final text = value?.trim();
  return text == null ||
          text.isEmpty ||
          text.runes.length > max ||
          text.contains(RegExp(r'[\x00-\x08\x0b\x0c\x0e-\x1f\x7f]'))
      ? null
      : text;
}

const _metadataFields = {
  'id': 'id',
  'name': 'name',
  'displayname': 'name',
  'author': 'author',
  'creator': 'author',
  'license': 'license',
  'source': 'source',
  'description': 'description',
};

Map<String, String> _readMetadata(_ShimejiSource source) {
  final values = <String, String>{};
  void add(String key, Object? raw) {
    final field = _metadataFields[key.toLowerCase()];
    if (field != null && raw is String) {
      final text = _cleanText(raw, max: field == 'description' ? 2048 : 256);
      if (text != null) values[field] = text;
    }
  }

  final conf = source.configDir;
  final package = conf.replaceFirst(RegExp(r'conf/(?:[^/]+/)?$', caseSensitive: false), '');
  final folders = <String>{package, conf, source.imageDir};
  for (final dir in folders) {
    if (source.file('${dir}info.xml') case final path?) {
      final root = source.xml(path);
      for (final element in [root, ...root.descendantElements]) {
        add(element._tag, element.innerText);
        for (final attr in element.attributes) {
          if (attr.name.prefix == null) add(attr.name.local, attr.value);
        }
      }
    }
    if (source.file('${dir}metadata.json') case final path?) {
      final data = decodePetJson(source.read(path, maxBytes: petJsonCap));
      if (data is! Map<String, Object?>) throw PetValidationException('shimeji-metadata', path);
      data.forEach(add);
    }
  }
  return values;
}

Map<String, _Track> _readTracks(_ShimejiSource source, Set<String> warnings) {
  final file = source.actions;
  if (file == null) {
    final ordered = source.pngs.where((p) => _numberedFrame.hasMatch(p.split('/').last)).toList()
      ..sort((a, b) => a.length == b.length ? a.compareTo(b) : a.length.compareTo(b.length));
    final path = ordered.first;
    warnings.add('no-authored-actions');
    return {
      'Idle': _Track('Idle', [(art: (path: path, x: null, y: null), ms: 1000, velocityX: 0)], true),
    };
  }

  final root = source.xml(file);
  final actions = <String, XmlElement>{};
  final variants = <String, List<_Track>>{};
  var authoredFrames = 0;
  for (final action in root.descendantElements.where((element) => element._tag == 'action')) {
    final name = action._attr('Name');
    if (name == null) continue;
    if (_cleanText(name) != name || actions.containsKey(name)) throw const PetValidationException('shimeji-action');
    if (actions.length >= 192) throw const PetValidationException('shimeji-action-limit');
    actions[name] = action;
    if (action._attr('Class') != null || action._attr('Condition') != null) warnings.add('behavior-rules-not-imported');
    final children = action.childElements.toList();
    final direct = children.where(_isPose).toList();
    final groups = [
      if (direct.isNotEmpty) (action, direct),
      for (final el in children.where((el) => el._tag == 'animation')) (el, el.childElements.where(_isPose).toList()),
    ];
    for (final (animation, frames) in groups) {
      if (frames.isEmpty) continue;
      authoredFrames += frames.length;
      if (frames.length > 512 || authoredFrames > 4096) throw const PetValidationException('shimeji-frame-limit');
      if (animation._attr('Condition') != null) warnings.add('behavior-rules-not-imported');
      final type = action._attr('Type')?.toLowerCase();
      final fallbackLoop = switch (type) {
        'animate' || 'sequence' || 'select' => false,
        'move' || 'stay' => true,
        _ => const {
          'idle',
          'walk',
          'run',
          'sleep',
          'drag',
        }.any((kind) => _commonNames[kind]!.contains(name.toLowerCase())),
      };
      final loop = _loop(animation._attr('Loop') ?? action._attr('Loop'), fallbackLoop, warnings);
      (variants[name] ??= []).add(_Track(name, [for (final frame in frames) _readPose(frame, source)], loop));
    }
  }

  // Keep static Sequence and ActionReference ordering without running conditions,
  // durations expressed as code, action classes or desktop movement programs.
  final resolved = <String, _Track?>{
    for (final MapEntry(key: name, value: options) in variants.entries) name: options.first,
  };
  final visiting = <String>{};
  var work = 0;
  late final _Track? Function(String) resolve;
  List<_Pose> flatten(XmlElement node) {
    if (++work > 16384 || visiting.length > 32) throw const PetValidationException('shimeji-action-limit');
    final tag = node._tag;
    if (node._attr('Condition') != null || node._attr('Duration') != null) warnings.add('behavior-rules-not-imported');
    if (tag == 'actionreference' || tag == 'actionref') {
      final name = node._attr('Name');
      if (name == null || !actions.containsKey(name)) {
        warnings.add('unresolved-local-action-references');
        return [];
      }
      return resolve(name)?.poses ?? [];
    }
    final poses = <_Pose>[];
    final select = node._attr('Type')?.toLowerCase() == 'select';
    for (final child in node.childElements) {
      if (!const {'action', 'actionref', 'actionreference'}.contains(child._tag)) continue;
      poses.addAll(flatten(child));
      if (poses.length > 512) throw const PetValidationException('shimeji-frame-limit');
      if (select && poses.isNotEmpty) break;
    }
    return poses;
  }

  resolve = (name) {
    if (resolved.containsKey(name)) return resolved[name];
    if (!visiting.add(name)) throw const PetValidationException('shimeji-action');
    final action = actions[name]!;
    final poses = flatten(action);
    visiting.remove(name);
    return resolved[name] = poses.isEmpty ? null : _Track(name, poses, _loop(action._attr('Loop'), false, warnings));
  };

  final tracks = <String, _Track>{};
  var outputFrames = 0;
  void add(String name, _Track track) {
    outputFrames += track.poses.length;
    if (tracks.length >= 192 || outputFrames > 4096) throw const PetValidationException('shimeji-frame-limit');
    tracks[name] = track;
  }

  for (final name in actions.keys) {
    final track = resolve(name);
    if (track == null) continue;
    add(name, track);
    for (final (index, option) in (variants[name] ?? const <_Track>[]).skip(1).indexed) {
      var key = '$name ${index + 2}';
      while (actions.containsKey(key) || tracks.containsKey(key)) {
        key = '$key-';
      }
      add(key, option);
    }
  }
  if (tracks.isEmpty) throw const PetValidationException('shimeji-action');
  return tracks;
}

bool _isPose(XmlElement element) => element._tag == 'pose' || element._tag == 'frame';

bool _loop(String? raw, bool fallback, Set<String> warnings) {
  switch (raw?.trim().toLowerCase()) {
    case 'true' || '1':
      return true;
    case 'false' || '0':
      return false;
    case null:
      return fallback;
    default:
      warnings.add('behavior-rules-not-imported');
      return fallback;
  }
}

_Pose _readPose(XmlElement element, _ShimejiSource source) {
  final name = element._attr('Image') ?? element._attr('Src');
  if (name == null) throw const PetValidationException('shimeji-frame');
  final path = source.imagePath(name);
  final explicitMs = element._attr('DurationMs') ?? element._attr('Ms');
  final raw = explicitMs ?? element._attr('Duration') ?? '1';
  final duration = int.tryParse(raw, radix: 10);
  // Standard EE and Shijima both clock a Pose's Duration at 25 Hz.
  final factor = explicitMs == null ? 40 : 1;
  if (duration == null || duration <= 0 || duration > 0x7fffffff ~/ 4096 ~/ factor) {
    throw const PetValidationException('shimeji-frame');
  }
  final anchor = element._attr('ImageAnchor')?.split(',');
  int? x, y;
  if (anchor != null) {
    if (anchor.length != 2) throw const PetValidationException('shimeji-frame');
    x = int.tryParse(anchor[0].trim(), radix: 10);
    y = int.tryParse(anchor[1].trim(), radix: 10);
    if (x == null ||
        y == null ||
        x < -_sourceSideCap ||
        x > _sourceSideCap ||
        y < -_sourceSideCap ||
        y > _sourceSideCap) {
      throw const PetValidationException('shimeji-frame');
    }
  }
  final velocity = element._attr('Velocity')?.split(',').firstOrNull;
  return (art: (path: path, x: x, y: y), ms: duration * factor, velocityX: int.tryParse(velocity?.trim() ?? '') ?? 0);
}
